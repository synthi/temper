// Engine_Temper
// Two-channel texture processor for norns:
//   - a "wet" channel of real-time effects (reverb / delay / slip)
//   - an always-listening micro-looper (env / tape / stretch)
// and one global CLOCK: the virtual sample rate of every buffer process.
//
// Every delay line and loop is a buffer whose write and read heads advance
// `rate` virtual samples per real sample (rate = clock / 64 kHz). Lowering the
// rate therefore slows everything already stored (pitch drops in harmonised
// steps), lengthens loops/delays, and decimates new material (stair-step
// aliasing), all from the same mechanism.
//
// The Lua side owns musical mapping: it sends ready-to-use values (frames,
// feedback amounts, gains) with the generic setters below.
//
// Commands
//   all  key value   set a control on every synth (rate, classic, width, ...)
//   wet  key value   set a wet-channel control (kept across mode changes)
//   loop key value   set a looper control
//   mix  key value   set a mixer control (gains)
//   src  key value   set an input control (jack, miso)
//   file key value   set a file-player control (level, play, speed, t_restart)
//   wet_mode i       0 reverb, 1 delay, 2 slip (crossfades to a new synth)
//   file_load s      load an audio file (mono or stereo) as an input source
//   file_clear       unload the file
//   loop_clear       zero the micro-loop buffer
//
// Polls (updated ~30 Hz): tm_pos, tm_gate, tm_ring, tm_in, tm_wet, tm_loop,
// tm_listen

Engine_Temper : CroneEngine {
	classvar <loopFrames = 64000;   // 1.33 s at the top clock, 42 s at 2 kHz
	classvar <wetFrames = 131072;
	classvar <slipFrames = 262144;

	var grp;
	var srcBus, wetBus, loopBus, listenBus;
	var loopBuf, wetBufs, fileBuf;
	var srcSynth, fileSynth, loopSynth, wetSynth, mixSynth;
	var wetMode = 1; // delay, the script's default (tm_wet_mode 2)
	var wetArgs, loopArgs, mixArgs, srcArgs, fileArgs, allArgs;
	var meters, loopMeterFunc, mixMeterFunc;

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	wetDefName { arg m;
		^[\temper_reverb, \temper_delay, \temper_slip][m.clip(0, 2)];
	}

	wetSynthArgs {
		^[\out, wetBus, \inBus, srcBus, \loopBus, loopBus, \buf, wetBufs[wetMode]]
			++ allArgs.asKeyValuePairs ++ wetArgs.asKeyValuePairs;
	}

	//================================================================ shared DSP
	// The sound lives in these class methods, so the engine's SynthDefs and the
	// fx mod unit (lib/FxTemper.sc) build the same graph. `c` is an Event of
	// control-rate values in engine units (the names of the SynthDef args).

	// select between two stereo signals without relying on nested-array expansion
	*sel2 { arg which, a, b;
		^[Select.ar(which, [a[0], b[0]]), Select.ar(which, [a[1], b[1]])]
	}

	// feedback-path safety: exactly unity below ~0.7 (so infinite feedback / freeze
	// holds without decaying), soft-compressed above, bounded at ~1.4
	*tame { arg x; ^(x * 0.7).softclip / 0.7 }

	// the wet channel's input: source and loop, gated by the channel and freeze.
	// Returns (input, keep, frz): keep is 1 while the channel (or its trails) plays
	*wetFront { arg src, loop, c;
		var act = Lag.kr(c[\active], 0.03);
		var keep = Lag.kr(max(c[\active], c[\trails]), 0.05);
		var frz = Lag.kr(c[\freeze], 0.02);
		var input = ((src * c[\inGain].lag(0.03)) + (loop * c[\loopGain].lag(0.03))) * act * (1 - frz);
		^(input: input, keep: keep, frz: frz)
	}

	//---------------------------------------------------------------- micro-looper
	// dry: what overdub records; listen: what the bypassed looper records.
	// c: rate engaged dub mode loopLen tapeSpeed tapeFrac chopHz envSlice envThresh
	//    stretchSlice stretchProg fadeFb noDub classic loopSpread width
	// Returns (sig, writeRel, len, gate, ringHead, frames)
	*looper { arg dry, listen, buf, c;
		var rate = c[\rate], engaged = c[\engaged], dub = c[\dub], mode = c[\mode];
		var envSlice = c[\envSlice], stretchSlice = c[\stretchSlice], stretchProg = c[\stretchProg];
		var width = c[\width], loopSpread = c[\loopSpread], classic = c[\classic], noDub = c[\noDub];
		var frames = BufFrames.kr(buf);
		var sr = SampleRate.ir;
		var interp = 2 - (rate < 0.99);
		// a step at one sample: K2A ramps across a control block, and the ring head kept
		// recording through that ramp after the loop start had latched, which moved the
		// recorded seam away from the playback seam (a click on every pass, all modes)
		var eng = K2A.ar(engaged) > 0.999;
		var rise = HPZ1.ar(eng) > 0;
		var len = c[\loopLen].clip(256, frames);
		// ring head: advances only while listening (bypassed)
		var ringHead = Phasor.ar(0, rate * (1 - eng), 0, frames);
		var loopStart = Latch.ar(ringHead - len, rise);
		var mLag = Lag.kr(mode, 0.03);
		var rd, envSig, tapeSig, stSig, sig, outGain;
		var amp, gate, gateA, gRise, gX, envO, envSliceStart, envS, fl, per, xs, slice;
		var tapeLen, tapeO, tapeFwd, tapeRev, chop;
		var stP, gFreq, gPh, dir, panLfo;
		var writeRel, writeAbs, wPos, existing, keep, playVal, writeVal;

		// read the loop at a position relative to the loop start, with a
		// short fade at the seam of a region of length `l`
		rd = { arg rel, l;
			var p = rel.wrap(0, l);
			var seam = min(1, min(p, l - p) / 96);
			BufRd.ar(2, buf, (loopStart + p).wrap(0, frames), 1, interp) * seam
		};

		// ---- ENV: repeat the current slice while the input is above threshold
		amp = Amplitude.kr(Mix(dry) * 0.5, 0.002, 0.08);
		gate = Schmidt.kr(amp, c[\envThresh] * 0.6, c[\envThresh]);
		gateA = K2A.ar(gate) > 0.999; // one-sample step, as eng
		gRise = HPZ1.ar(gateA) > 0;
		// into and out of the slice: an 8 ms equal-power crossfade
		gX = Slew.ar(gateA, 125, 125) * 0.5pi;
		envO = Phasor.ar(rise, rate * (1 - gateA), 0, len);
		envSliceStart = Latch.ar(envO - envSlice, gRise);
		// the slice repeats like a sample loop: over its last `fl` frames it crossfades into
		// its own start, so a repeat never dips to silence (64-sample fades to zero on every
		// pass buzzed at the slice rate)
		fl = min(envSlice * 0.25, 480);
		per = envSlice - fl;
		envS = Phasor.ar(gRise, rate, 0, per);
		xs = ((envS - (per - fl)) / fl).clip(0, 1) * 0.5pi;
		slice = (rd.(envSliceStart + fl + envS, len) * xs.cos) + (rd.(envSliceStart + envS - per + fl, len) * xs.sin);
		envSig = (rd.(envO, len) * gX.cos) + (slice * gX.sin);
		panLfo = SinOsc.kr((rate * sr / envSlice * 0.125).clip(0.2, 6)) * width * A2K.kr(gX.sin);
		envSig = this.sel2(loopSpread, envSig, Balance2.ar(envSig[0], envSig[1], panLfo));

		// ---- TAPE: speed/direction in octaves, shrinkable length
		tapeLen = (len * c[\tapeFrac]).clip(256, len);
		tapeO = Phasor.ar(rise, rate * c[\tapeSpeed], 0, tapeLen);
		tapeFwd = rd.(tapeO, tapeLen);
		tapeRev = rd.(tapeLen - tapeO, tapeLen);
		// SPREAD: right channel forward, left channel reversed
		tapeSig = this.sel2(loopSpread, tapeFwd, [tapeRev[0], tapeFwd[1]]);
		// CLASSIC: LENGTH chops instead of shortening
		chop = Lag.ar(LFPulse.ar(c[\chopHz].max(0.01), 0, 0.5), 0.002);
		tapeSig = tapeSig * Select.ar(c[\chopHz] > 0, [DC.ar(1), chop]);

		// ---- STRETCH: grains of `stretchSlice` read at normal speed from a
		// progression head that moves at `stretchProg` (1 = no effect, 0 = frozen)
		// Two grains half a cycle apart, on one continuous phase: a LENGTH change alters
		// only how often grains start. Each grain keeps its start and direction and reads
		// at normal speed, and its envelope follows the phase, so nothing jumps mid-grain
		// (reading start + ramp * slice clicked on every LENGTH step)
		stP = Phasor.ar(rise, rate * stretchProg, 0, len);
		gFreq = (rate * sr / stretchSlice).max(0.05);
		dir = 1 - (2 * (stretchProg < 0));
		gPh = Phasor.ar(rise, gFreq / sr, 0, 1);
		stSig = [0, 0.5].collect({ arg off;
			var p = (gPh + off).wrap(0, 1);
			var tr = p < Delay1.ar(p); // the phase wrapped: a new grain
			var start = Latch.ar(stP, tr);
			var d = Latch.ar(K2A.ar(dir), tr);
			rd.(start + (Sweep.ar(tr, rate * sr) * d), len) * (p * pi).sin.squared
		}).sum;
		panLfo = SinOsc.kr(0.03 + (stretchProg.abs * 0.4 * rate)) * width;
		stSig = this.sel2(loopSpread, stSig, Balance2.ar(stSig[0], stSig[1], panLfo));

		sig = [0, 1].collect({ arg ch;
			SelectX.ar(mLag, [envSig[ch], tapeSig[ch], stSig[ch]])
		});

		// ---- writing: ring while listening, overdub/keep at the playhead while engaged
		writeRel = Select.ar(mode.round, [
			Select.ar(gateA, [envO, envSliceStart + fl + envS]),
			tapeO,
			stP
		]).wrap(0, len);
		writeAbs = (loopStart + writeRel).wrap(0, frames);
		wPos = Select.ar(eng, [ringHead, writeAbs]);
		existing = BufRd.ar(2, buf, wPos, 1, 1);
		keep = Select.kr(dub, [1, Select.kr(noDub, [c[\fadeFb], 0])]);
		playVal = (existing * keep) + (dry * dub);
		// CLASSIC: loops slowly wear out
		playVal = this.sel2(classic, playVal,
			(((playVal * 0.9996) + WhiteNoise.ar(0.0003.dup)) * 1.1).softclip / 1.1);
		writeVal = this.sel2(eng, listen, playVal);
		BufWr.ar(writeVal, buf, wPos, 1);

		// fades in from the engage sample, when the read heads restart at the loop start
		outGain = Lag.ar(eng, 0.01) * (1 - Lag.kr(classic * noDub * dub, 0.01));
		^(sig: sig * outGain, writeRel: writeRel, len: len, gate: gate, ringHead: ringHead, frames: frames)
	}

	//---------------------------------------------------------------- wet: reverb
	// a dense cluster of buffer taps; MODIFY (smear) diffuses the cluster
	// through allpasses inside the feedback loop, from multi-tap to reverb.
	// c: rate frz hold classic timeFrames fb smear wetSpread width toneHz
	// (hold scales the feedback: the channel's keep)
	*reverb { arg input, buf, c;
		var rate = c[\rate], frz = c[\frz], classic = c[\classic], width = c[\width];
		var frames = BufFrames.kr(buf);
		var sr = SampleRate.ir;
		var ph = Phasor.ar(0, rate, 0, frames);
		var size = Lag.kr(c[\timeFrames], 0.15);
		var sizeSec = size / (rate.max(0.01) * sr);
		var ratios = [0.071, 0.137, 0.203, 0.291, 0.373, 0.461, 0.577, 0.709, 0.853, 1.0];
		var taps, avg, fbTap, smearChain, fbCore, outDiff, fbAmt, wet, spreadWet, sm;

		// output taps: the "cluster", gently modulated (MKII) or static (CLASSIC)
		taps = ratios.collect({ arg r, i;
			var m = 1 + (SinOsc.kr(0.13 + (i * 0.071), i) * 0.0035 * (1 - classic));
			BufRd.ar(2, buf, (ph - (size * r * m) - 64).wrap(0, frames), 1, 2)
				* (1 - (i * 0.045))
		});
		avg = taps.sum / ratios.size;

		// MODIFY (smear) = allpass feedback amount. An allpass chain has unity gain at
		// every frequency, so the recirculation stays exact at freeze (an infinite pad)
		sm = c[\smear].lag(0.05);
		smearChain = { arg x;
			[0.0131, 0.0217, 0.0293, 0.0371].do({ arg t;
				var dt = (t * (0.4 + (sizeSec * 1.5))).clip(0.001, 0.24);
				x = AllpassL.ar(x, 0.25, [dt, dt * 1.07], (sm * 3 * sizeSec.clip(0.1, 1.5)) + 0.0001);
			});
			x
		};

		// recirculate only the longest tap: a single delay is flat, so `fb` alone sets the decay
		fbTap = BufRd.ar(2, buf, (ph - size - 64).wrap(0, frames), 1, 2);
		fbCore = smearChain.(fbTap);

		fbAmt = ((c[\fb] * (1 - frz)) + frz) * c[\hold];
		BufWr.ar(this.tame(input + (fbCore * fbAmt)), buf, ph, 1);

		// output: from clean multi-tap (smear 0) to the diffused cluster (smear 1)
		outDiff = smearChain.(avg) * 3;
		wet = XFade2.ar(taps.sum / ratios.size.sqrt, outDiff, (sm * 2) - 1);
		// SPREAD: scatter the taps across the stereo field
		spreadWet = taps.collect({ arg t, i;
			Pan2.ar(t.sum * 0.5, (i.odd.if(1, -1)) * width * (0.35 + (0.65 * i / ratios.size)))
		}).sum / ratios.size.sqrt;
		spreadWet = XFade2.ar(spreadWet, outDiff, (sm * 2) - 1);
		wet = this.sel2(c[\wetSpread], wet, spreadWet);
		// CLASSIC: resonant, ringy trails. Kept out of the feedback loop, where the
		// comb's gain would push the loop past unity at high decay settings
		wet = wet + (CombC.ar(wet, 0.05, [0.0073, 0.0079], 0.4) * 0.12 * classic);
		^LPF.ar(wet, c[\toneHz].lag(0.05).clip(500, 20000))
	}

	// The clean delay's two read heads. A head reads one fixed time; a TIME change
	// loads the idle head and crossfades to it, so nothing bends in pitch. It waits for
	// the knob to rest (SETTLE s without a change), or MAXWAIT s into a long turn, and
	// one crossfade (FADE s, raised cosine) finishes before the next may start.
	// Swapping on a fixed clock instead (12 Hz, before 2026-12-21) put a flutter on the
	// repeats whenever TIME moved.
	*delayHeads { arg buf, ph, timeFrames, interp;
		var settle = 0.05, maxWait = 0.3, fade = 0.08;
		var frames = BufFrames.kr(buf);
		var state = LocalIn.kr(2); // [the time the heard head plays, seconds since the last swap]
		var moved = HPZ1.kr(timeFrames).abs > 0;
		var still = Sweep.kr(moved, 1);
		var differs = (timeFrames - state[0]).abs > 0.5;
		var swap = differs * (state[1] > fade) * ((still > settle) + (state[1] > maxWait) > 0);
		var tog = ToggleFF.kr(swap);
		var dA = Latch.kr(timeFrames, tog);
		var dB = Latch.kr(timeFrames, 1 - tog);
		var x = Slew.kr(tog, 1 / fade, 1 / fade);
		var xf = 0.5 - (0.5 * cos(pi * x));
		var tapA = BufRd.ar(2, buf, (ph - dA).wrap(0, frames), 1, interp);
		var tapB = BufRd.ar(2, buf, (ph - dB).wrap(0, frames), 1, interp);
		LocalOut.kr([Select.kr(tog, [dB, dA]), Sweep.kr(swap, 1)]);
		^(tapA * xf) + (tapB * (1 - xf))
	}

	//---------------------------------------------------------------- wet: delay
	// clean delay; TIME changes crossfade between two read heads (no pitch
	// bends) unless CLASSIC, where a single lagged head bends.
	// c: rate frz hold classic timeFrames fb wetSpread width toneHz
	*delay { arg input, buf, c;
		var rate = c[\rate], frz = c[\frz], timeFrames = c[\timeFrames], width = c[\width];
		var frames = BufFrames.kr(buf);
		var interp = 2 - (rate < 0.99);
		var ph = Phasor.ar(0, rate, 0, frames);
		var bend = BufRd.ar(2, buf, (ph - Lag.kr(timeFrames, 0.4)).wrap(0, frames), 1, 2);
		var dly = this.sel2(c[\classic], this.delayHeads(buf, ph, timeFrames, interp), bend);
		// SPREAD: ping-pong (feedback swaps channels; width pushes input to one side)
		var fbIn = this.sel2(c[\wetSpread], dly, [dly[1], dly[0]]);
		var spIn = this.sel2(c[\wetSpread], input, [input[0] + (input[1] * width), input[1] * (1 - width)]);
		var fbAmt = ((c[\fb] * (1 - frz)) + frz) * c[\hold];

		BufWr.ar(this.tame(spIn + (fbIn * fbAmt)), buf, ph, 1);
		^LPF.ar(dly, c[\toneHz].lag(0.05).clip(500, 20000))
	}

	//---------------------------------------------------------------- wet: slip
	// continuous auto-sampler: two overlapping windows re-grab the input every
	// `timeFrames` and play it back at a signed, semitone-stepped speed.
	// c: rate hardFrz classic timeFrames slipSpeed wetSpread width toneHz
	*slip { arg input, buf, c;
		var rate = c[\rate], hardFrz = c[\hardFrz], classic = c[\classic];
		var frames = BufFrames.kr(buf);
		var sr = SampleRate.ir;
		var interp = Select.kr(classic, [2 - (rate < 0.99), 1]);
		var ph = Phasor.ar(0, rate * (1 - hardFrz), 0, frames);
		var win = c[\timeFrames].clip(256, frames * 0.45); // reverse 2x reads back two windows
		var gFreq = (rate * sr / win).max(0.05);
		var existing = BufRd.ar(2, buf, ph, 1, 1);
		var sig, panned;

		BufWr.ar(input + (existing * hardFrz), buf, ph, 1);

		sig = [0, 0.5].collect({ arg p;
			var tr = Impulse.ar(gFreq, p);
			var ramp = Sweep.ar(tr, gFreq).clip(0, 1);
			var w = Latch.ar(K2A.ar(win), tr);
			var sp = Latch.ar(K2A.ar(c[\slipSpeed]), tr);
			// forward grains start far enough back not to overtake the write head;
			// when frozen the head stops, so the whole window must lie in the past
			var fwdBack = Select.ar(K2A.ar(hardFrz), [(w * (sp - 1).max(0)) + 64, (w * sp) + 64]);
			var start = Latch.ar(ph, tr) - Select.ar(sp > 0, [DC.ar(64), fwdBack]);
			var e = (ramp * pi).sin.squared;
			// CLASSIC: harder window edges, uneven and aliased
			e = Select.ar(classic, [e, (e * 3).clip(0, 1)]);
			BufRd.ar(2, buf, (start + (ramp * w * sp)).wrap(0, frames), 1, interp) * e
		}).sum;

		// SPREAD: smooth auto-pan at a speed set by TIME (and CLOCK)
		panned = Pan2.ar(sig.sum * 0.5, SinOsc.kr((gFreq * 0.25).clip(0.05, 4)) * c[\width]);
		sig = this.sel2(c[\wetSpread], sig, panned);
		^LPF.ar(sig, c[\toneHz].lag(0.05).clip(500, 20000))
	}

	// the effect paths' output stage: only these are limited, so the dry
	// signal stays latency-free
	*fxOut { arg sig;
		^Limiter.ar(LeakDC.ar(sig), 0.95, 0.002)
	}

	//================================================================ engine

	alloc {
		var s = context.server;
		var wetDef;

		meters = Array.fill(7, 0);
		wetArgs = Dictionary.new;
		loopArgs = Dictionary.new;
		mixArgs = Dictionary.new;
		srcArgs = Dictionary.new;
		fileArgs = Dictionary.new;
		allArgs = Dictionary.new;

		//---------------------------------------------------------------- input
		SynthDef(\temper_src, {
			arg out = 0, inL = 0, inR = 1, jack = 1, miso = 0;
			var l = In.ar(inL);
			var r = In.ar(inR);
			Out.ar(out, [l, Select.ar(miso, [r, l])] * jack.lag(0.03));
		}).send(s);

		SynthDef(\temper_file2, {
			arg out = 0, buf = 0, level = 1, play = 0, speed = 1, t_restart = 0;
			var g = Lag.kr(play, 0.03);
			var sig = PlayBuf.ar(2, buf, BufRateScale.kr(buf) * speed * (g > 0.001), t_restart, 0, 1);
			Out.ar(out, sig * level.lag(0.03) * g);
		}).send(s);

		SynthDef(\temper_file1, {
			arg out = 0, buf = 0, level = 1, play = 0, speed = 1, t_restart = 0;
			var g = Lag.kr(play, 0.03);
			var sig = PlayBuf.ar(1, buf, BufRateScale.kr(buf) * speed * (g > 0.001), t_restart, 0, 1);
			Out.ar(out, (sig * level.lag(0.03) * g).dup);
		}).send(s);

		//---------------------------------------------------------------- micro-looper
		SynthDef(\temper_looper, {
			arg out = 0, inBus = 0, listenBus = 0, buf = 0, rate = 1,
			engaged = 0, dub = 0, mode = 1, loopLen = 64000,
			tapeSpeed = 1, tapeFrac = 1, chopHz = 0,
			envSlice = 4000, envThresh = 0.05,
			stretchSlice = 4000, stretchProg = 1,
			fadeFb = 1, noDub = 0, classic = 0, loopSpread = 0, width = 0.5;
			var lp = Engine_Temper.looper(In.ar(inBus, 2), InFeedback.ar(listenBus, 2), buf, (
				rate: rate, engaged: engaged, dub: dub, mode: mode, loopLen: loopLen,
				tapeSpeed: tapeSpeed, tapeFrac: tapeFrac, chopHz: chopHz,
				envSlice: envSlice, envThresh: envThresh,
				stretchSlice: stretchSlice, stretchProg: stretchProg,
				fadeFb: fadeFb, noDub: noDub, classic: classic, loopSpread: loopSpread, width: width
			));
			Out.ar(out, lp[\sig]);
			SendReply.kr(Impulse.kr(30), '/temper/loop', [
				A2K.kr(lp[\writeRel]) / lp[\len],
				lp[\gate],
				A2K.kr(lp[\ringHead]) / lp[\frames]
			]);
		}).send(s);

		//---------------------------------------------------------------- wet channel
		// one SynthDef per mode around the shared cores; switching modes fades the
		// old synth out (gate) while the new one starts
		wetDef = { arg name, core, extra;
			SynthDef(name, {
				arg out = 0, inBus = 0, loopBus = 0, buf = 0, gate = 1, rate = 1,
				active = 0, freeze = 0, inGain = 1, loopGain = 0, trails = 1,
				toneHz = 19000, wetSpread = 0, width = 0.5, classic = 0,
				timeFrames = 16000, fb = 0.6, smear = 0.5, slipSpeed = 1;
				var env = EnvGen.kr(Env.asr(0.05, 1, 0.15), gate, doneAction: 2);
				var c = (active: active, trails: trails, freeze: freeze, inGain: inGain, loopGain: loopGain);
				var w = Engine_Temper.wetFront(In.ar(inBus, 2), In.ar(loopBus, 2), c);
				var wet = core.(w[\input], buf, (
					rate: rate, frz: w[\frz], hardFrz: freeze > 0.5, hold: w[\keep],
					classic: classic, timeFrames: timeFrames, fb: fb, smear: smear,
					slipSpeed: slipSpeed, wetSpread: wetSpread, width: width, toneHz: toneHz
				));
				Out.ar(out, wet * w[\keep] * env);
			}, metadata: extra).send(s);
		};
		wetDef.(\temper_reverb, { arg i, b, c; Engine_Temper.reverb(i, b, c) });
		wetDef.(\temper_delay, { arg i, b, c; Engine_Temper.delay(i, b, c) });
		wetDef.(\temper_slip, { arg i, b, c; Engine_Temper.slip(i, b, c) });


		//---------------------------------------------------------------- mixer
		SynthDef(\temper_mix, {
			arg out = 0, srcBus = 0, wetBus = 0, loopBus = 0, listenBus = 0,
			dryGain = 1, wetGain = 1, loopGain = 1, listenDry = 1, listenWet = 0,
			hiss = 0, level = 1;
			var src = In.ar(srcBus, 2);
			var wet = In.ar(wetBus, 2);
			var loop = In.ar(loopBus, 2);
			var listen = (src * listenDry.lag(0.03)) + (wet * listenWet.lag(0.03));
			var fx, sig;
			Out.ar(listenBus, listen);
			// limit only the effect paths: the dry signal stays latency-free
			fx = (wet * wetGain.lag(0.03)) + (loop * loopGain.lag(0.03)) + PinkNoise.ar(hiss.lag(0.1).dup);
			fx = Engine_Temper.fxOut(fx);
			sig = (src * dryGain.lag(0.03)) + fx;
			SendReply.kr(Impulse.kr(30), '/temper/mix', [
				Amplitude.kr(Mix(src) * 0.5, 0.01, 0.2),
				Amplitude.kr(Mix(wet) * 0.5, 0.01, 0.2),
				Amplitude.kr(Mix(loop) * 0.5, 0.01, 0.2),
				Amplitude.kr(Mix(listen) * 0.5, 0.01, 0.2)
			]);
			Out.ar(out, sig * level.lag(0.03));
		}).send(s);

		//---------------------------------------------------------------- resources
		srcBus = Bus.audio(s, 2);
		wetBus = Bus.audio(s, 2);
		loopBus = Bus.audio(s, 2);
		listenBus = Bus.audio(s, 2);
		loopBuf = Buffer.alloc(s, loopFrames, 2);
		wetBufs = [
			Buffer.alloc(s, wetFrames, 2),
			Buffer.alloc(s, wetFrames, 2),
			Buffer.alloc(s, slipFrames, 2)
		];
		s.sync;

		grp = Group.new(context.xg);
		srcSynth = Synth(\temper_src, [
			\out, srcBus, \inL, context.in_b[0].index, \inR, context.in_b[1].index
		], grp, \addToTail);
		loopSynth = Synth(\temper_looper, [
			\out, loopBus, \inBus, srcBus, \listenBus, listenBus, \buf, loopBuf
		], grp, \addToTail);
		wetSynth = Synth(this.wetDefName(wetMode), this.wetSynthArgs, grp, \addToTail);
		mixSynth = Synth(\temper_mix, [
			\out, context.out_b, \srcBus, srcBus, \wetBus, wetBus,
			\loopBus, loopBus, \listenBus, listenBus
		], grp, \addToTail);

		loopMeterFunc = OSCFunc({ arg msg;
			meters[0] = msg[3]; meters[1] = msg[4]; meters[2] = msg[5];
		}, '/temper/loop', s.addr);
		mixMeterFunc = OSCFunc({ arg msg;
			meters[3] = msg[3]; meters[4] = msg[4]; meters[5] = msg[5]; meters[6] = msg[6];
		}, '/temper/mix', s.addr);

		[\tm_pos, \tm_gate, \tm_ring, \tm_in, \tm_wet, \tm_loop, \tm_listen].do({ arg name, i;
			this.addPoll(name, { meters[i] });
		});

		//---------------------------------------------------------------- commands
		this.addCommand(\all, "sf", { arg msg;
			var k = msg[1].asSymbol;
			allArgs[k] = msg[2];
			grp.set(k, msg[2]);
		});
		this.addCommand(\wet, "sf", { arg msg;
			var k = msg[1].asSymbol;
			wetArgs[k] = msg[2];
			wetSynth.set(k, msg[2]);
		});
		this.addCommand(\loop, "sf", { arg msg;
			var k = msg[1].asSymbol;
			loopArgs[k] = msg[2];
			loopSynth.set(k, msg[2]);
		});
		this.addCommand(\mix, "sf", { arg msg;
			var k = msg[1].asSymbol;
			mixArgs[k] = msg[2];
			mixSynth.set(k, msg[2]);
		});
		this.addCommand(\src, "sf", { arg msg;
			var k = msg[1].asSymbol;
			srcArgs[k] = msg[2];
			srcSynth.set(k, msg[2]);
		});
		this.addCommand(\file, "sf", { arg msg;
			var k = msg[1].asSymbol;
			// t_restart is a trigger: don't keep it for future synths
			if(k != \t_restart, { fileArgs[k] = msg[2] });
			if(fileSynth.notNil, { fileSynth.set(k, msg[2]) });
		});
		this.addCommand(\wet_mode, "i", { arg msg;
			var m = msg[1].asInteger.clip(0, 2);
			var old;
			if(m != wetMode, {
				old = wetSynth;
				wetMode = m;
				wetBufs[m].zero;
				wetSynth = Synth(this.wetDefName(m), this.wetSynthArgs, old, \addAfter);
				old.set(\gate, 0);
			});
		});
		this.addCommand(\file_load, "s", { arg msg;
			this.loadFile(msg[1].asString);
		});
		this.addCommand(\file_clear, "", { arg msg;
			this.clearFile;
		});
		this.addCommand(\loop_clear, "", { arg msg;
			loopBuf.zero;
		});
	}

	loadFile { arg path;
		var sf = SoundFile.openRead(path);
		var nch;
		if(sf.isNil, {
			("Engine_Temper: cannot open " ++ path).postln;
			^this;
		});
		nch = sf.numChannels;
		sf.close;
		Buffer.readChannel(context.server, path,
			channels: if(nch > 1, { [0, 1] }, { [0] }),
			action: { arg b;
				this.clearFile;
				fileBuf = b;
				fileSynth = Synth(if(nch > 1, { \temper_file2 }, { \temper_file1 }),
					[\out, srcBus, \buf, b] ++ fileArgs.asKeyValuePairs,
					srcSynth, \addAfter);
			}
		);
	}

	clearFile {
		if(fileSynth.notNil, { fileSynth.free; fileSynth = nil });
		if(fileBuf.notNil, { fileBuf.free; fileBuf = nil });
	}

	free {
		if(loopMeterFunc.notNil, { loopMeterFunc.free });
		if(mixMeterFunc.notNil, { mixMeterFunc.free });
		// freeing the group frees every synth in it, including fading wet synths
		if(grp.notNil, { grp.free });
		if(fileBuf.notNil, { fileBuf.free });
		if(loopBuf.notNil, { loopBuf.free });
		if(wetBufs.notNil, { wetBufs.do({ arg b; b.free }) });
		[srcBus, wetBus, loopBus, listenBus].do({ arg b; if(b.notNil, { b.free }) });
	}
}
