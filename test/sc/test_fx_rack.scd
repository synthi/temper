// FxTemper compiled beside the vehka/fx rack (v2): temper must be a native FxUnit (not a v1
// legacy plugin) with no auto params (Lua declares them), and its def must run in the rack's
// wrapper. NRT-renders a pulsed tone through the wrapped def in place on bus 0 at dry/wet 0.5:
// the dry half must come through, and the wet half must add the reverb. The reverb runs in a
// node of its own after the unit (FxTemper.wetDefs), wired here as *rackSays wires it live.
// usage: sclang -l <conf> test_fx_rack.scd <dir>
var dir = thisProcess.argv[0];
var fails = 0;
var check = { arg what, ok; ("% %".format(if(ok) { "OK  " } { "FAIL" }, what)).postln; if(ok.not) { fails = fails + 1 } };
var unit = FxUnit.all[\temper];
var def, src, score, opts;
check.("native unit \\temper registered", unit.notNil and: { unit.isLegacy.not });
check.("no v1 legacy unit", FxUnit.all[\fx_temper].isNil);
check.("no auto params from the SC side", unit.notNil and: { unit.specs.isEmpty });
check.("one instance (one set of buffers)", unit.notNil and: { unit.opts[\instances] == 1 });
unit.set(\loopBuf, 0); unit.set(\revBuf, 1); unit.set(\dlyBuf, 2); unit.set(\slipBuf, 3);
check.("buffer numbers kept for the node's start", unit.params[\slipBuf] == 3);
def = unit.buildDef;
check.("def builds: " ++ def.name, def.notNil);
src = SynthDef(\src, { arg out = 0, gate = 1;
	var env = Decay2.ar(Impulse.ar(1.0), 0.01, 0.4);
	Out.ar(out, (SinOsc.ar(440) * env * 0.4).dup * gate);
});
def.writeDefFile(dir); src.writeDefFile(dir);
FxTemper.wetDefs.do { arg d; d.writeDefFile(dir) };
check.("one wet def per mode", FxTemper.wetDefs.collect { arg d; d.name.asSymbol } == [\fxTemperWet0, \fxTemperWet1, \fxTemperWet2]);
score = Score([
	[0.0, ['/d_load', dir +/+ def.name ++ ".scsyndef"]],
	[0.0, ['/d_load', dir +/+ "src.scsyndef"]],
	[0.0, ['/d_load', dir +/+ "fxTemperWet0.scsyndef"]],
	[0.0, ['/b_alloc', 0, Engine_Temper.loopFrames, 2]],
	[0.0, ['/b_alloc', 1, Engine_Temper.wetFrames, 2]],
	[0.0, ['/b_alloc', 2, Engine_Temper.wetFrames, 2]],
	[0.0, ['/b_alloc', 3, Engine_Temper.slipFrames, 2]],
	[0.01, ['/s_new', \src, 1000, 0, 0, \out, 0]],
	[0.01, ['/s_new', def.name, 1001, 3, 1000, \fx_bus, 0, \fx_mix, 0.5,
		\tmIn, 16, \tmLoop, 18, \tmWet, 20, \tmCtl, 100] ++ unit.params.asPairs],
	[0.01, ['/s_new', \fxTemperWet0, 1002, 3, 1001,
		\tmIn, 16, \tmLoop, 18, \tmWet, 20, \tmCtl, 100, \buf, 1]],
	[2.0, ['/n_set', 1000, \gate, 0]],
	[4.0, ['/c_get', 0]]
]);
opts = ServerOptions.new.numOutputBusChannels_(2).numInputBusChannels_(2).sampleRate_(48000);
score.recordNRT(dir +/+ "fx_rack.osc", dir +/+ "fx_rack.wav", nil, 48000, "WAV", "float", opts, "", 4,
	{ "FX RACK CHECKS %".format(if(fails == 0) { "PASSED" } { "FAILED: " ++ fails }).postln; "RENDER DONE".postln; 0.exit });
