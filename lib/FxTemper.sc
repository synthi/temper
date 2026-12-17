// FxTemper: temper as an effect for the norns fx mod, so any script can put the wet
// channel and the micro-looper on its output (insert) or on send a / send b. The Lua side is
// lib/mod.lua; the SYSTEM > MODS page is lib/mod_menu.lua. Three frameworks:
//   vehka/fx (the rack): a native FxUnit named \temper (*rackUnit), nothing else below applies
//   sixolet/fx and the sonocircuit fork: the v1 plugin interface, duck-typed (the rest)
//
// norns compiles every .sc under dust/code, enabled mod or not. A class that inherits from
// FxBase, or names FxSetup in its code, would break SuperCollider for everyone who runs the
// temper script without the fx mod installed. So this class names neither: it looks them up at
// runtime and registers only if they're there.
//
// The sound is Engine_Temper's: the same class methods build the looper and the wet modes.
// Differences from the engine, all because a unit is a single synth:
//   - all three wet modes run at once, each on its own buffer; the mode crossfades between
//     them, and a mode that isn't selected gets no input and no feedback, so it empties
//   - the loop feeds the wet channel and the listen signal through LocalIn (one block late)
//   - the controls are the Lua params' raw values (knobs 0..1, options 1-based, switches 0/1),
//     mapped to engine units here (*map, the SC twin of lib/dsp.lua: test/sc/test_map.scd
//     checks the two agree), and ramping runs in the synth (*ramp)
//   - MIX is the fx mod's dry/wet; DRY KILL and the file/jack sources don't exist
//
// Buffers: the loop (64000 frames) and wet buffers (2 x 131072, 262144), stereo, about 4.5 MB.
// LocalBuf would take that from scsynth's real-time pool, which every unit shares and norns
// leaves at the default 8 MB, so sclang allocates them once the server runs and hands their
// numbers to the synth as controls. One set, so one copy of the effect.
//
// Telemetry for the mods page: while it's open, the page sets the tele control, and the synth
// sends its state 30 times a second; *relay forwards it to matron as /fx_temper/tele.

FxTemper {
	classvar setup, relay, <bufs;
	classvar <rackDefaults;
	var <syn, <slot, <params, <replacer, <drywet;

	*new {
		^super.new.init;
	}

	init {
		slot = \none;
		drywet = 1;
		params = rackDefaults.copy;
	}

	*initClass {
		var rack = \FxUnit.asClass;
		// the Lua params' defaults (lib/mod.lua DECL), as the synth's control defaults
		rackDefaults = (
			clock: 1, smooth: 0, routing: 1, balance: 0.5,
			wet_on: 1, wet_mode: 1, wet_time: 0.5, wet_modify: 0.5, freeze: 0, tone: 1, width: 0.5,
			trails: 1,
			loop_on: 0, loop_mode: 2, loop_length: 1, loop_modify: 0.6875, dub: 0, fade: 1, direct: 0,
			loop_half: 0, nodub: 0,
			ramp_period: 4, ramp_wave: 1, bounce: 1, sweep: 1,
			rt_time: 0, rt_wmod: 0, rt_clock: 0, rt_lmod: 0, rt_length: 0,
			spread: 0, spread_solo: 1, sync: 1, miso: 0, classic: 0
		);
		// vehka/fx (the rack): a native unit. Its FxSetup is a v1 shim; don't register there too.
		if(rack.notNil) {
			Class.initClassTree(rack);
			if(\FxRack.asClass.notNil) { Class.initClassTree(\FxRack.asClass) };
			rack.register(\temper, { arg in; this.rackUnit(in) }, (title: "temper", tail: 2, instances: 1));
			StartUp.add {
				this.relay;
				// the rack builds itself when first asked for; then the server runs
				\FxRack.asClass.do { this.allocBufs(\FxRack.asClass.server, rack.all[\temper]) };
			};
			^this
		};
		setup = \FxSetup.asClass;
		if(setup.notNil) {
			// FxSetup.initClass resets its plugin list, so it must run before we register
			Class.initClassTree(setup);
			setup.register(this.new);
			StartUp.add { this.relay };
		};
	}

	// the buffers, once per server; their numbers go to the unit as controls
	*allocBufs { arg server, unit;
		if(bufs.isNil or: { bufs[0].server != server } or: { server.serverRunning.not }) {
			bufs = [
				Buffer.alloc(server, Engine_Temper.loopFrames, 2),
				Buffer.alloc(server, Engine_Temper.wetFrames, 2),
				Buffer.alloc(server, Engine_Temper.wetFrames, 2),
				Buffer.alloc(server, Engine_Temper.slipFrames, 2)
			];
		};
		if(unit.notNil) {
			[\loopBuf, \revBuf, \dlyBuf, \slipBuf].do { arg k, i; unit.set(k, bufs[i].bufnum) };
		};
		^bufs
	}

	*bufArgs {
		^if(bufs.isNil) { [] } {
			[\loopBuf, \revBuf, \dlyBuf, \slipBuf].collect { arg k, i; [k, bufs[i].bufnum] }.flatten
		}
	}

	// server -> matron, for the mods page
	*relay {
		var matron = NetAddr("127.0.0.1", 10111);
		relay.free;
		relay = OSCFunc({ arg msg;
			matron.sendMsg('/fx_temper/tele', *msg.drop(3));
		}, '/temper_tele').fix;
	}

	//================================================================ mapping
	// The SC twin of lib/dsp.lua. Each function takes Floats (for the parity test) or UGens
	// (in the synth). Comparisons of Floats give Booleans, of UGens 0/1 signals: sel and pick
	// handle both.

	*isUGen { arg ...xs; ^xs.any { arg x; x.isKindOf(UGen) } }

	// b where c is true (or 1), else a
	*sel { arg c, a, b;
		if(this.isUGen(c, a, b)) { ^Select.kr(c, [a, b]) };
		if(c.isKindOf(Boolean)) { c = c.binaryValue };
		^if(c > 0.5) { b } { a }
	}

	*pick { arg list, i;
		^if(this.isUGen(i)) { Select.kr(i.clip(0, list.size - 1), list) } { list.clipAt(i.asInteger) }
	}

	*map {
		^(
			clockSteps: [2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64],
			tapeSpeeds: [-4, -2, -1, -0.5, 0.5, 1, 2, 4],
			syncDivs: [16, 12, 8, 6, 4, 3, 2, 1.5, 1]
		)
	}

	*clockKhz { arg v, smooth;
		v = v.clip(0, 1);
		^this.sel(smooth, this.pick(this.map[\clockSteps], (v * 10).round), 2 * (32 ** v))
	}

	*reverbSize { arg t; ^1200 * (50 ** t.clip(0, 1)) }
	*reverbFb { arg t; ^0.35 + (0.6 * t.clip(0, 1)) }
	*delayFrames { arg t; ^1280 * (50 ** t.clip(0, 1)) }
	*delayFb { arg m; m = m.clip(0, 1); ^this.sel(m >= 0.97, m * 0.98 / 0.97, 1) }
	*slipFrames { arg t; ^960 * (100 ** t.clip(0, 1)) }

	*slipSpeed { arg m;
		var c = (m.clip(0, 1) * 2) - 1;
		var a = c.abs;
		var semis = (-12 + (24 * (a - 0.04) / 0.96)).round;
		var sp = this.sel(c > 0, -1, 1) * (2 ** (semis / 12));
		^this.sel(a < 0.04, sp, 1)
	}

	*syncFrames { arg t, loopLen;
		^loopLen / this.pick(this.map[\syncDivs], (t.clip(0, 1) * 8).round)
	}

	*loopLen { arg sync, time, half;
		^this.sel((sync - 2).abs < 0.5,
			this.sel(half, Engine_Temper.loopFrames, Engine_Temper.loopFrames / 2),
			this.delayFrames(time).clip(2000, Engine_Temper.loopFrames))
	}

	*tapeSpeed { arg m; ^this.pick(this.map[\tapeSpeeds], (m.clip(0, 1) * 8).floor) }
	*tapeFrac { arg l; ^2 ** (-6 * (1 - l.clip(0, 1))) }
	*chopHz { arg l, loopHz;
		l = l.clip(0, 1);
		^this.sel(l >= 0.97, loopHz * (2 ** (1 + ((1 - l) * 5.99).floor)), 0)
	}
	*envSlice { arg l; ^200 * (160 ** l.clip(0, 1)) }
	*envThresh { arg m; ^0.5 * (0.004 ** m.clip(0, 1)) }
	*stretchSlice { arg l; ^300 * (100 ** l.clip(0, 1)) }
	*stretchProg { arg m; ^(m.clip(0, 1) * 2) - 1 }
	*fadeFb { arg f; ^0.3 + (0.7 * f.clip(0, 1)) }
	*toneHz { arg t; ^1200 * (16 ** t.clip(0, 1)) }
	*hiss { arg rate, classic; ^0.004 * ((1 - rate) ** 2) * classic }

	// the ramp's waveform at phase p, with random endpoints a, b
	*wave { arg shape, p, a, b;
		var x, list;
		p = p.wrap(0, 1);
		x = 0.5 - (0.5 * cos(pi * p));
		list = [
			1 - ((p * 2) - 1).abs,
			this.sel(p < 0.5, 0, 1),
			0.5 - (0.5 * cos(2pi * p)),
			this.sel(p < 0.5, b, a),
			a + ((b - a) * x)
		];
		^this.pick(list, (shape - 1).round)
	}

	// the knob's modulated value. sweep 1 = bottom (knob = max), 2 = top (knob = min)
	*rampValue { arg knob, v, sweep, bounce;
		var top = sweep > 1.5;
		^this.sel(bounce,
			this.sel(top, knob * v, 1 - ((1 - knob) * v)),
			this.sel(top, knob * v, knob + ((1 - knob) * v)))
	}

	//================================================================ the effect

	// the params as controls, by their Lua ids
	*controls {
		var c = ();
		rackDefaults.keysValuesDo { arg k, v; c[k] = NamedControl.kr(k, v) };
		^c
	}

	// ramping: one LFO (bounce) or a one-shot ramp each time the effect turns on from fully
	// off, as the script's ramp_tick. Returns (value, phase)
	*ramp { arg p;
		var period = p[\ramp_period].max(0.05);
		var ph = Phasor.kr(0, ControlDur.ir / period, 0, 1);
		var wrap = HPZ1.kr(ph) < 0;
		var b = TRand.kr(0, 1, wrap);
		var a = Latch.kr(Delay1.kr(b), wrap);
		var anyOn = max(max(p[\wet_on], p[\loop_on]), max(p[\freeze], p[\dub])) > 0.5;
		var rise = (anyOn - Delay1.kr(anyOn)) > 0;
		var shot = Sweep.kr(rise, 1 / period).clip(0, 1);
		var armed = SetResetFF.kr(rise, 0);
		var once = Select.kr(armed, [1, shot]);
		var bounce = p[\bounce] > 0.5;
		^(
			value: Select.kr(bounce, [once, this.wave(p[\ramp_wave], ph, a, b)]),
			phase: Select.kr(bounce, [once, ph])
		)
	}

	// the whole effect: stereo in, the effect paths out (the fx mod adds the dry signal)
	*unit { arg in;
		var p = this.controls;
		var sr = SampleRate.ir;
		var r = this.ramp(p);
		var mod = { arg knob, flag; Select.kr(flag > 0.5, [knob, this.rampValue(knob, r[\value], p[\sweep], p[\bounce])]) };
		var time = mod.(p[\wet_time], p[\rt_time]);
		var wmod = mod.(p[\wet_modify], p[\rt_wmod]);
		var clk = mod.(p[\clock], p[\rt_clock]);
		var lmod = mod.(p[\loop_modify], p[\rt_lmod]);
		var length = mod.(p[\loop_length], p[\rt_length]);
		var rate = this.clockKhz(clk, p[\smooth] > 0.5) / 64;
		var classic = p[\classic] > 0.5;
		var wetOn = max(p[\wet_on], p[\freeze]) > 0.5;
		var engaged = max(p[\loop_on], p[\dub]) > 0.5;
		var spread = p[\spread] > 0.5;
		var wetSpread = spread * ((p[\spread_solo] - 3).abs > 0.5);
		var loopSpread = spread * ((p[\spread_solo] - 2).abs > 0.5);
		var loopLen = this.loopLen(p[\sync], time, p[\loop_half] > 0.5);
		var synced = (p[\sync] - 3).abs < 0.5;
		var sync = this.syncFrames(time, loopLen);
		var routing = p[\routing];
		var both = wetOn * engaged;
		var intoWet = both * (routing > 1.5);
		var wetLvl = min(1, 2 * (1 - p[\balance]));
		var loopLvl = min(1, 2 * p[\balance]);
		var mode = (p[\wet_mode] - 1).round.clip(0, 2);
		var wbufs = [\revBuf, \dlyBuf, \slipBuf].collect { arg k; NamedControl.kr(k, -1) };
		var toneHz = this.toneHz(p[\tone]);
		var src, listen, lp, front, wet, ws, fx, loopHz;

		src = [in[0], Select.ar(p[\miso] > 0.5, [in[1], in[0]])];
		listen = LocalIn.ar(2);

		loopHz = rate * sr / loopLen;
		lp = Engine_Temper.looper(src, listen, NamedControl.kr(\loopBuf, -1), (
			rate: rate, engaged: engaged, dub: p[\dub] > 0.5, mode: (p[\loop_mode] - 1).round.clip(0, 2),
			loopLen: loopLen,
			tapeSpeed: this.tapeSpeed(lmod),
			tapeFrac: Select.kr(classic, [this.tapeFrac(length), 1]),
			chopHz: Select.kr(classic, [0, this.chopHz(length, loopHz)]),
			envSlice: this.envSlice(length), envThresh: this.envThresh(lmod),
			stretchSlice: this.stretchSlice(length), stretchProg: this.stretchProg(lmod),
			fadeFb: this.fadeFb(p[\fade]), noDub: p[\nodub] > 0.5, classic: classic,
			loopSpread: loopSpread, width: p[\width]
		));

		// the wet channel: each mode gets input and feedback only while it's the selected one
		wet = [
			[{ arg i, b, c; Engine_Temper.reverb(i, b, c) },
				Select.kr(synced, [this.reverbSize(time), sync.clip(600, 60000)]), this.reverbFb(time)],
			[{ arg i, b, c; Engine_Temper.delay(i, b, c) },
				Select.kr(synced, [this.delayFrames(time), sync.clip(256, 128000)]), this.delayFb(wmod)],
			[{ arg i, b, c; Engine_Temper.slip(i, b, c) },
				Select.kr(synced, [this.slipFrames(time), sync.clip(256, 96000)]), 0]
		].collect { arg m, i;
			var sel = (mode - i).abs < 0.5;
			var w = Engine_Temper.wetFront(src, lp[\sig], (
				active: wetOn * sel, trails: p[\trails] * sel, freeze: p[\freeze] * sel,
				inGain: 1 - (both * (routing > 2.5)), loopGain: intoWet
			));
			var out = m[0].(w[\input], wbufs[i], (
				rate: rate, frz: w[\frz], hardFrz: (p[\freeze] * sel) > 0.5, hold: w[\keep],
				classic: classic, timeFrames: m[1], fb: m[2], smear: wmod.clip(0, 1),
				slipSpeed: this.slipSpeed(wmod), wetSpread: wetSpread, width: p[\width], toneHz: toneHz
			));
			out * w[\keep]
		}.sum;

		// what the bypassed looper records: what you hear, minus the loop
		LocalOut.ar(src + (wet * wetLvl));

		fx = (wet * wetLvl) + (lp[\sig] * loopLvl * Select.kr(intoWet, [1, p[\direct]]))
			+ PinkNoise.ar(this.hiss(rate, classic).lag(0.1).dup);
		fx = Engine_Temper.fxOut(fx);

		SendReply.kr(Impulse.kr(30) * (\tele.kr(0) > 0), '/temper_tele', [
			A2K.kr(lp[\writeRel]) / lp[\len],
			lp[\gate],
			A2K.kr(lp[\ringHead]) / lp[\frames],
			Amplitude.kr(Mix(src) * 0.5, 0.01, 0.2),
			Amplitude.kr(Mix(wet) * 0.5, 0.01, 0.2),
			Amplitude.kr(Mix(lp[\sig]) * 0.5, 0.01, 0.2),
			Amplitude.kr(Mix(src + (wet * wetLvl)) * 0.5, 0.01, 0.2),
			r[\phase], r[\value], rate
		]);
		^fx
	}

	// the rack's unit: it supplies the I/O, dry/wet (MIX), bypass and fades
	*rackUnit { arg in; ^this.unit(in) }

	//================================================================ v1 plugin interface

	subPath { ^"/fx_temper" }
	symbol { ^\fxTemper }

	addSynthdefs {
		var s = Server.default;
		SynthDef(\fxTemper, { arg inBus, outBus;
			Out.ar(outBus, FxTemper.unit(In.ar(inBus, 2)));
		}).add;
		// called once the server runs
		FxTemper.allocBufs(s, nil);
		FxTemper.bufArgs.pairsDo { arg k, v; params[k] = v };
	}

	// the fork has a single send group; the original has one per send
	sendGroup { arg which;
		if(setup.respondsTo(\sendGroup)) { ^setup.sendGroup };
		^if(which == \sendA) { ~sendAGroup } { ~sendBGroup };
	}

	handleSlot { arg newSlot;
		var forked = setup.respondsTo(\sendGroup);
		var group, bus;
		if(newSlot == slot) { ^this };
		// after a script change the fx groups (and our nodes) are already gone: freeing a stale
		// node only posts a FAILURE /n_free line, as it does for FxBase
		if(syn.notNil) { syn.free; syn = nil };
		if(replacer.notNil) { replacer.free; replacer = nil };
		switch(newSlot)
		{ \sendA } { group = this.sendGroup(\sendA); bus = ~sendA }
		{ \sendB } { group = this.sendGroup(\sendB); bus = ~sendB }
		{ \insert } {
			group = setup.insertGroup;
			if(group.notNil) {
				if(forked) {
					syn = Synth.new(this.symbol, [\inBus, Server.default.outputBus, \outBus, setup.wet]
						++ params.asPairs, group, \addToTail);
					replacer = Synth.new(\FxReplacer, [\inBus, setup.wet,
						\outBus, Server.default.outputBus, \drywet, drywet], group, \addToTail);
				} {
					replacer = Synth.new(\replacer, [\in, setup.wet,
						\out, Server.default.outputBus, \drywet, drywet], group, \addToTail);
					syn = Synth.new(this.symbol, [\inBus, Server.default.outputBus, \outBus, setup.wet]
						++ params.asPairs, group, \addToHead);
				};
			};
			group = nil; // done
		};
		if(group.notNil and: { bus.notNil }) {
			syn = Synth.new(this.symbol, [\inBus, bus, \outBus, Server.default.outputBus]
				++ params.asPairs, group);
		};
		slot = newSlot;
		"fx_temper: slot %\n".postf(slot);
	}

	listenOSC {
		OSCFunc.new({ arg msg;
			this.handleSlot(msg[1].asSymbol);
		}, this.subPath ++ "/slot");

		OSCFunc.new({ arg msg;
			var key = msg[1].asSymbol, value = msg[2].asFloat;
			if(key == \drywet) {
				drywet = value;
				if(replacer.notNil) { replacer.set(\drywet, value) };
			} {
				params[key] = value;
				if(syn.notNil) { syn.set(key, value) };
			};
		}, this.subPath ++ "/set");
	}
}
