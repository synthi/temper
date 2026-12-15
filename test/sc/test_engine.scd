(
var work = thisProcess.argv[0];
var outPath = work +/+ "out.wav";
var filePath = work +/+ "tone.wav";
var o = ServerOptions.new;
var s;
o.sampleRate = 48000; o.numOutputBusChannels = 2; o.numInputBusChannels = 2; o.memSize = 65536; o.protocol = \tcp;
s = Server(\tcptest, NetAddr("127.0.0.1", 58123), o); Server.default = s;
s.waitForBoot({
	Routine({
		var inB, outB, xg, ig, ctx, eng, testSyn, recBuf, recSyn, baseNodes, step, log, polls;
		log = { |msg| ("T " ++ msg).postln };
		s.sync;
		baseNodes = s.numSynths;
		inB = [Bus.audio(s, 1), Bus.audio(s, 1)];
		outB = Bus.audio(s, 2);
		ig = Group.new(s);
		xg = Group.after(ig);
		// test input: plucked notes every 0.6 s, stereo-ish
		SynthDef(\test_in, { |l, r|
			var trig = Impulse.kr(1/0.6);
			var f = TChoose.kr(trig, [220, 330, 440, 550, 660]);
			var sig = Pluck.ar(WhiteNoise.ar(0.4), trig, 0.02, 1/f, 1.5, 0.3);
			Out.ar(l, sig); Out.ar(r, sig * 0.8);
		}).add;
		SynthDef(\test_rec, { |in, buf| DiskOut.ar(buf, In.ar(in, 2)) }).add;
		s.sync;
		testSyn = Synth(\test_in, [\l, inB[0], \r, inB[1]], ig);
		ctx = (server: s, xg: xg, in_b: inB, out_b: outB);
		eng = Engine_Temper.new(ctx, { log.("engine ready") });
		while { eng.ready.not } { 0.05.wait };
		recBuf = Buffer.alloc(s, 65536, 2);
		s.sync;
		recBuf.write(outPath, "wav", "float", 0, 0, true);
		s.sync;
		recSyn = Synth.tail(s, \test_rec, [\in, outB, \buf, recBuf]);
		log.("nodes after alloc: " ++ s.numSynths);

		step = { |t, label, f| f.value; log.(label); t.wait };
		// initial values like the Lua side sends
		eng.cmd(\all, \rate, 1.0);
		eng.cmd(\mix, \dryGain, 1); eng.cmd(\mix, \wetGain, 1); eng.cmd(\mix, \loopGain, 1);
		eng.cmd(\mix, \listenDry, 1); eng.cmd(\mix, \listenWet, 1);
		eng.cmd(\wet, \timeFrames, 20000); eng.cmd(\wet, \fb, 0.7); eng.cmd(\wet, \smear, 0.6);
		eng.cmd(\loop, \mode, 1); eng.cmd(\loop, \loopLen, 64000);

		step.(1.5, "dry only (segment 0)", {});
		step.(1.5, "reverb on (1)", { eng.cmd(\wet, \active, 1) });
		step.(1.5, "reverb clock 0.5 (2)", { eng.cmd(\all, \rate, 0.5) });
		step.(1.5, "delay (3)", { eng.cmd(\all, \rate, 1); eng.cmd(\wet, \fb, 0.6); eng.cmd(\wet, \timeFrames, 12000); eng.cmd(\wet_mode, 1) });
		step.(1.5, "delay freeze inf (4)", { eng.cmd(\wet, \freeze, 1) });
		step.(1.5, "slip reverse (5)", { eng.cmd(\wet, \freeze, 0); eng.cmd(\wet, \slipSpeed, -1.5); eng.cmd(\wet, \timeFrames, 6000); eng.cmd(\wet_mode, 2) });
		step.(1.5, "slip frozen (6)", { eng.cmd(\wet, \freeze, 1) });
		step.(1.5, "loop tape engaged (7)", { eng.cmd(\wet, \freeze, 0); eng.cmd(\wet, \active, 0); eng.cmd(\loop, \engaged, 1) });
		step.(1.5, "tape 2x reverse half (8)", { eng.cmd(\loop, \tapeSpeed, -2); eng.cmd(\loop, \tapeFrac, 0.5) });
		step.(1.5, "env mode (9)", { eng.cmd(\loop, \mode, 0); eng.cmd(\loop, \envThresh, 0.01); eng.cmd(\loop, \envSlice, 3000) });
		step.(1.5, "stretch slow (10)", { eng.cmd(\loop, \mode, 2); eng.cmd(\loop, \stretchProg, 0.2); eng.cmd(\loop, \stretchSlice, 6000) });
		step.(1.5, "overdub (11)", { eng.cmd(\loop, \mode, 1); eng.cmd(\loop, \tapeSpeed, 1); eng.cmd(\loop, \tapeFrac, 1); eng.cmd(\loop, \dub, 1); eng.cmd(\loop, \fadeFb, 0.8) });
		step.(1.5, "classic + spread + loop through reverb (12)", {
			eng.cmd(\loop, \dub, 0); eng.cmd(\all, \classic, 1); eng.cmd(\wet, \wetSpread, 1); eng.cmd(\loop, \loopSpread, 1);
			eng.cmd(\wet_mode, 0); eng.cmd(\wet, \active, 1); eng.cmd(\wet, \inGain, 0); eng.cmd(\wet, \loopGain, 1); eng.cmd(\mix, \loopGain, 0);
			eng.cmd(\loop, \chopHz, 6) });
		step.(1.5, "clock 2k (13)", { eng.cmd(\all, \rate, 2/64) });
		step.(1.5, "file source (14)", {
			eng.cmd(\all, \rate, 1); eng.cmd(\all, \classic, 0); eng.cmd(\loop, \engaged, 0);
			eng.cmd(\wet, \inGain, 1); eng.cmd(\wet, \loopGain, 0); eng.cmd(\mix, \loopGain, 1);
			eng.cmd(\src, \jack, 0); eng.cmd(\file, \play, 1); eng.cmd(\file, \level, 1);
			eng.cmd(\file_load, filePath) });
		step.(1.5, "file restart + clear loop + dry kill (15)", { eng.cmd(\file, \t_restart, 1); eng.cmd(\loop_clear); eng.cmd(\mix, \dryGain, 0) });
		polls = eng.polls.keys.asArray.sort.collect { |k| k -> eng.polls[k].value };
		log.("polls " ++ polls);
		log.("nodes before free: " ++ s.numSynths);
		recSyn.free; s.sync; recBuf.close; recBuf.free;
		eng.free;
		1.wait;
		s.sync;
		testSyn.free; 0.2.wait; s.sync;
		log.("nodes after free: " ++ s.numSynths ++ " (baseline " ++ baseNodes ++ ")");
		log.("DONE");
		0.5.wait;
		0.exit;
	}).play;
});
)
