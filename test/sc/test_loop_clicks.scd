// The micro-looper alone, offline: 2 s of a 440 Hz sine recorded while listening, then the
// loop engaged for 7 s (several passes). Optional plucks keep opening env mode's gate.
// loop_clicks.py then looks for clicks (sample-to-sample jumps) in the loop's output.
// usage: sclang -l <conf> test_loop_clicks.scd <dir> <mode 0 env|1 tape|2 stretch> <stretchProg> <plucks 0|1> <envSlice>
var a = thisProcess.argv;
var dir = a[0], mode = a[1].asInteger, prog = a[2].asFloat, plucks = a[3].asInteger, slice = a[4].asFloat;
var def = SynthDef(\loopClicks, { arg engaged = 0, gate = 1, pl = 0;
	var pluck = Decay2.ar(Impulse.ar(1.7), 0.003, 0.25) * SinOsc.ar(660) * 0.5 * pl;
	var src = ((SinOsc.ar(440) * 0.3 * Lag.kr(gate, 0.005)) + pluck).dup;
	var lp = Engine_Temper.looper(src, src, 0, (
		rate: \rate.kr(1), engaged: engaged, dub: \dub.kr(0), mode: \mode.kr(mode), loopLen: \loopLen.kr(64000),
		tapeSpeed: \tapeSpeed.kr(1), tapeFrac: \tapeFrac.kr(1), chopHz: \chopHz.kr(0),
		envSlice: \envSlice.kr(slice), envThresh: \envThresh.kr(0.05),
		stretchSlice: \stretchSlice.kr(3000), stretchProg: \stretchProg.kr(prog),
		fadeFb: \fadeFb.kr(1), noDub: \noDub.kr(0), classic: \classic.kr(0),
		loopSpread: \loopSpread.kr(0), width: \width.kr(0.5)));
	Out.ar(0, lp[\sig]);
});
var score;
def.writeDefFile(dir);
score = Score([
	[0.0, ['/d_load', dir +/+ "loopClicks.scsyndef"]],
	[0.0, ['/b_alloc', 0, 64000, 2]],
	[0.01, ['/s_new', \loopClicks, 1001, 0, 0]],
	[2.0, ['/n_set', 1001, \engaged, 1, \gate, 0, \pl, plucks]],
	[9.0, ['/c_get', 0]]
]);
score.recordNRT(dir +/+ "loop_clicks.osc", dir +/+ "loop_clicks.wav", nil, 48000, "WAV", "float",
	ServerOptions.new.numOutputBusChannels_(2).sampleRate_(48000), "", 9, { "RENDER DONE".postln; 0.exit });
