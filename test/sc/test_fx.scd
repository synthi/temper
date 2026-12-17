// The fx mod unit (FxTemper.unit) rendered offline the way the rack runs it: in place on the
// main bus, taking the Lua params' raw values. Writes <dir>/fx.wav (the unit's output only:
// the fx mod adds the dry signal) and prints the segment marks for fx_checks.py.
// usage: sclang -l <conf> test_fx.scd <dir>
var dir = thisProcess.argv[0];
var fails = 0;
var check = { arg what, ok; ("% %".format(if(ok) { "OK  " } { "FAIL" }, what)).postln; if(ok.not) { fails = fails + 1 } };
var def = SynthDef(\fxTemperTest, { arg fx_bus = 0; ReplaceOut.ar(fx_bus, FxTemper.unit(In.ar(fx_bus, 2))) });
// mode 0: pulsed tones, 1: a steady 440 Hz sine
var src = SynthDef(\src, { arg out = 0, mode = 0, gate = 1;
	var env = Decay2.ar(Impulse.ar(1.5), 0.01, 0.5);
	var pulsed = SinOsc.ar([330, 495]) * (0.1 + (env * 0.3));
	var sine = SinOsc.ar(440).dup * 0.3;
	Out.ar(out, Select.ar(mode, [pulsed, sine]) * Lag.kr(gate, 0.01));
});
var bufs = [Engine_Temper.loopFrames, Engine_Temper.wetFrames, Engine_Temper.wetFrames, Engine_Temper.slipFrames];
var set = { arg t, args; [t, ['/n_set', 1001] ++ args] };
var score, opts;

check.("def builds: % UGens".format(def.children.size), def.children.size > 100);
check.("telemetry: SendReply in the unit", def.children.any { arg u; u.isKindOf(SendReply) });
check.("every Lua param is a control", FxTemper.rackDefaults.keys.every { arg k; def.allControlNames.any { arg c; c.name == k } });
def.writeDefFile(dir); src.writeDefFile(dir);
score = Score([
	[0.0, ['/d_load', dir +/+ "fxTemperTest.scsyndef"]],
	[0.0, ['/d_load', dir +/+ "src.scsyndef"]]]
	++ bufs.collect { arg f, i; [0.0, ['/b_alloc', i, f, 2]] } ++ [
	[0.01, ['/s_new', \src, 1000, 0, 0]],
	[0.01, ['/s_new', \fxTemperTest, 1001, 3, 1000, \loopBuf, 0, \revBuf, 1, \dlyBuf, 2, \slipBuf, 3,
		\wet_time, 0.6, \wet_modify, 0.5]],
	// A: reverb, then frozen with the input gone
	set.(3.0, [\freeze, 1]),
	[3.2, ['/n_set', 1000, \gate, 0]],
	// B: delay, then slip
	set.(7.0, [\freeze, 0, \wet_mode, 2, \wet_modify, 0.6]),
	[7.0, ['/n_set', 1000, \gate, 1]],
	set.(9.0, [\wet_mode, 3, \wet_modify, 0.8]),
	// C: wet off without trails, the looper listening to a steady 440 Hz
	set.(11.0, [\wet_on, 0, \trails, 0]),
	[11.0, ['/n_set', 1000, \mode, 1]],
	// D: engage the loop and stop the input; then CLOCK 32 kHz = rate 0.5
	set.(13.6, [\loop_on, 1]),
	[13.6, ['/n_set', 1000, \gate, 0]],
	set.(15.5, [\clock, 0.8]),
	// E: everything at once: ramps on clock and time, classic, spread, loop into the wet
	set.(18.0, [\wet_on, 1, \trails, 1, \wet_mode, 1, \routing, 2, \classic, 1, \spread, 1,
		\rt_clock, 1, \rt_time, 1, \ramp_period, 1, \ramp_wave, 5, \dub, 1, \sync, 3]),
	[18.0, ['/n_set', 1000, \gate, 1, \mode, 0]],
	set.(20.0, [\bounce, 0, \wet_on, 0, \loop_on, 0, \dub, 0, \sync, 2, \loop_mode, 3]),
	set.(20.5, [\wet_on, 1, \loop_on, 1, \wet_mode, 2, \wet_modify, 1]),
	[22.0, ['/c_get', 0]]
]);
opts = ServerOptions.new.numOutputBusChannels_(2).numInputBusChannels_(2).sampleRate_(48000);
score.recordNRT(dir +/+ "fx.osc", dir +/+ "fx.wav", nil, 48000, "WAV", "float", opts, "", 22,
	{ "FX CHECKS %".format(if(fails == 0) { "PASSED" } { "FAILED: " ++ fails }).postln; "RENDER DONE".postln; 0.exit });
