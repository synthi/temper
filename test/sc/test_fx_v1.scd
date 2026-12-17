// FxTemper compiled beside a v1 fx framework (sixolet/fx or the sonocircuit fork): it registered
// with FxSetup, the slots build the right nodes in the right groups, and /set values are stored.
// No audio server is needed: the nodes are only objects here.
// usage: sclang -l <conf> test_fx_v1.scd <fork|original>
var variant = thisProcess.argv[0] ? "fork";
var fails = 0;
var check = { arg what, ok; ("% %".format(if(ok) { "OK  " } { "FAIL" }, what)).postln; if(ok.not) { fails = fails + 1 } };
var fx;
fork {
	// the fork has no getter for the plugin list
	fx = FxSetup.classVars[FxSetup.classVarNames.indexOf(\plugins)].detect { arg p; p.class == FxTemper };
	check.("registered with FxSetup (" ++ variant ++ ")", fx.notNil);
	if(variant == "fork") { FxSetup.alloc };
	FxSetup.dynamicInit;
	0.2.wait;
	fx.addSynthdefs;
	fx.listenOSC;
	check.("v1 def: \\fxTemper", SynthDescLib.global[\fxTemper].notNil);
	check.("buffers handed to the synth", fx.params[\slipBuf].notNil);
	fx.handleSlot(\insert);
	check.("insert: effect in the insert group", fx.syn.notNil and: { fx.syn.group == FxSetup.insertGroup });
	fx.handleSlot(\sendA);
	check.("send a: replacer freed", fx.replacer.isNil);
	NetAddr.localAddr.sendMsg("/fx_temper/set", "wet_time", 0.25);
	NetAddr.localAddr.sendMsg("/fx_temper/slot", "none");
	0.3.wait;
	check.("/set stores wet_time", fx.params[\wet_time].equalWithPrecision(0.25, 1e-6));
	check.("/slot none frees the effect", fx.syn.isNil and: { fx.slot == \none });
	"FX V1 CHECKS %".format(if(fails == 0) { "PASSED" } { "FAILED: " ++ fails }).postln;
	0.exit;
};
