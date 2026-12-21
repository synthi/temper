(
var work = thisProcess.argv[0];
var outPath = work +/+ "beh.wav";
var o = ServerOptions.new;
var s;
o.sampleRate = 48000; o.memSize = 65536; o.protocol = \tcp;
s = Server(\tcptest, NetAddr("127.0.0.1", 58123), o); Server.default = s;
s.waitForBoot({
	Routine({
		var inB, outB, xg, ig, ctx, eng, src, recBuf, rec, mark;
		mark = { |label| ("M " ++ label ++ " " ++ (Main.elapsedTime - ~t0).round(0.001)).postln };
		inB = [Bus.audio(s, 1), Bus.audio(s, 1)];
		outB = Bus.audio(s, 2);
		ig = Group.new(s); xg = Group.after(ig);
		SynthDef(\beh_in, { |l, r, gate = 1, freq = 440|
			var sig = SinOsc.ar(freq) * 0.3 * Lag.kr(gate, 0.005);
			Out.ar(l, sig); Out.ar(r, sig);
		}).add;
		SynthDef(\beh_rec, { |in, buf| DiskOut.ar(buf, In.ar(in, 2)) }).add;
		s.sync;
		src = Synth(\beh_in, [\l, inB[0], \r, inB[1], \gate, 0], ig);
		ctx = (server: s, xg: xg, in_b: inB, out_b: outB);
		eng = Engine_Temper.new(ctx, {});
		while { eng.ready.not } { 0.05.wait };
		recBuf = Buffer.alloc(s, 65536, 2); s.sync;
		recBuf.write(outPath, "wav", "float", 0, 0, true); s.sync;
		eng.cmd(\all, \rate, 1.0);
		eng.cmd(\mix, \dryGain, 0); eng.cmd(\mix, \wetGain, 1); eng.cmd(\mix, \loopGain, 1);
		eng.cmd(\mix, \listenDry, 1); eng.cmd(\mix, \listenWet, 0);
		eng.cmd(\loop, \mode, 1); eng.cmd(\loop, \loopLen, 64000);
		eng.cmd(\wet, \timeFrames, 9600); eng.cmd(\wet, \fb, 0.5);
		eng.cmd(\wet_mode, 1);
		0.3.wait;
		rec = Synth.tail(s, \beh_rec, [\in, outB, \buf, recBuf]);
		~t0 = Main.elapsedTime;
		// A: delay, input on 0..1s, freeze at 0.9, input off 1.0 -> held forever
		eng.cmd(\wet, \active, 1);
		src.set(\gate, 1);
		0.9.wait; eng.cmd(\wet, \freeze, 1); mark.("freeze");
		0.1.wait; src.set(\gate, 0); mark.("input off");
		5.0.wait; // 1.0 .. 6.0 frozen
		eng.cmd(\wet, \freeze, 0); eng.cmd(\wet, \active, 0); eng.cmd(\wet, \trails, 0); mark.("wet off");
		1.0.wait; // 6..7 wet gone (trails off)
		// B: looper listens to 2 s of 440 Hz then engages; input stops
		src.set(\gate, 1); mark.("listen 440");
		2.0.wait;
		eng.cmd(\loop, \engaged, 1); src.set(\gate, 0); mark.("loop engaged");
		4.0.wait; // 9..13 loop plays at rate 1 (period 1.333s, but content is a continuous sine)
		eng.cmd(\all, \rate, 0.5); mark.("rate 0.5");
		3.0.wait; // 13..16 same loop an octave down
		eng.cmd(\all, \rate, 1.0); eng.cmd(\loop, \engaged, 0); mark.("loop off");
		// C: loop period: listen to a 0.25 s burst, then engage; expect repeats every loopLen/48000 s
		src.set(\gate, 1); 0.25.wait; src.set(\gate, 0);
		0.8.wait;
		eng.cmd(\loop, \engaged, 1); mark.("burst loop engaged");
		5.0.wait;
		// D (22.05..): reverb, smear 0.7, freeze -> infinite pad
		eng.cmd(\loop, \engaged, 0); eng.cmd(\wet, \trails, 1);
		eng.cmd(\wet, \timeFrames, 20000); eng.cmd(\wet, \fb, 0.8); eng.cmd(\wet, \smear, 0.7);
		eng.cmd(\wet_mode, 0); 0.3.wait; eng.cmd(\wet, \active, 1); mark.("reverb");
		src.set(\gate, 1); 1.0.wait; eng.cmd(\wet, \freeze, 1); 0.05.wait; src.set(\gate, 0); mark.("reverb frozen");
		5.0.wait;
		// E: slip frozen
		eng.cmd(\wet, \freeze, 0); eng.cmd(\wet, \slipSpeed, 1.5); eng.cmd(\wet, \timeFrames, 8000);
		eng.cmd(\wet_mode, 2); 0.3.wait; mark.("slip");
		src.set(\gate, 1); 1.0.wait; eng.cmd(\wet, \freeze, 1); 0.05.wait; src.set(\gate, 0); mark.("slip frozen");
		4.0.wait;
		// F: delay TIME turned like a knob (40 steps over 1.2 s) on a steady sine, no feedback.
		// The repeats must not flutter while it turns, and must land on the final time
		eng.cmd(\wet, \freeze, 0); eng.cmd(\wet, \fb, 0); eng.cmd(\wet, \timeFrames, 9600);
		eng.cmd(\wet_mode, 1); 0.3.wait; src.set(\gate, 1); 0.7.wait; mark.("delay steady");
		0.5.wait; mark.("delay turn");
		40.do { |i| eng.cmd(\wet, \timeFrames, 9600 + (i + 1 * 120)); 0.03.wait };
		mark.("delay turned");
		1.0.wait; src.set(\gate, 0); mark.("delay input off");
		0.8.wait;
		// G: stretch mode on a looped 440 Hz sine, LENGTH (stretchSlice) stepped like a knob:
		// no clicks (a grain mid-way must not jump to another spot in the loop)
		eng.cmd(\wet, \active, 0); eng.cmd(\wet, \trails, 0);
		eng.cmd(\loop, \stretchProg, 0.5); eng.cmd(\loop, \stretchSlice, 3000);
		src.set(\gate, 1); 1.6.wait;
		eng.cmd(\loop, \engaged, 1); eng.cmd(\loop, \mode, 2); src.set(\gate, 0);
		0.6.wait; mark.("stretch steady");
		0.8.wait; mark.("stretch turn");
		40.do { |i| eng.cmd(\loop, \stretchSlice, 3000 + (i + 1 * 150)); 0.03.wait };
		mark.("stretch turned");
		0.3.wait;
		rec.free; s.sync; recBuf.close; recBuf.free;
		eng.free; 0.5.wait;
		"M DONE".postln; 0.exit;
	}).play;
});
)
