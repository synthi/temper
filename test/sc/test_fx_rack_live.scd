// The rack's wet-mode node, live: FxTemper compiled beside the vehka/fx rack (v2), on a real
// server. The rack runs only the unit; FxTemper starts the selected wet mode's node after it,
// swaps it when the mode changes, pauses it with the unit, and frees it and its buses when the
// unit ends. Checks the node tree and the sound at each step.
// usage: sclang -l <conf> test_fx_rack_live.scd
(
var o = ServerOptions.new;
var s, fails = 0;
var check = { arg what, ok; ("% %".format(if(ok) { "OK  " } { "FAIL" }, what)).postln; if(ok.not) { fails = fails + 1 } };
o.sampleRate = 48000; o.memSize = 65536; o.protocol = \tcp;
o.numOutputBusChannels = 2; o.numInputBusChannels = 2;
s = Server(\tcplive, NetAddr("127.0.0.1", 58123), o); Server.default = s;
s.waitForBoot({
	Routine({
		var rack = \FxRack.asClass, unit = \FxUnit.asClass.all[\temper];
		var tree, names, temperNodes, wetNodes, level, offs = List.new, ons = List.new, meter, levelBus;
		var unitNode, sounds;
		// the node tree, depth-first, as [id, name] pairs (synths only)
		tree = {
			var cond = Condition.new, reply;
			OSCFunc({ arg msg; reply = msg; cond.unhang }, '/g_queryTree.reply').oneShot;
			s.sendMsg('/g_queryTree', 0, 0);
			cond.hang;
			{
				var a = reply.drop(2), i = 0, walk, out = List.new;
				var next = { var v = a[i]; i = i + 1; v };
				walk = { var id = next.(), n = next.();
					if(n >= 0) { n.do { walk.() } } { out.add([id, next.()]) } };
				walk.();
				out
			}.value
		};
		names = { tree.().collect(_[1]) };
		temperNodes = { tree.().select { arg x; x[1] == \fxu_temper }.collect(_[0]) };
		wetNodes = { tree.().select { arg x; x[1].asString.beginsWith("fxTemperWet") } };
		// the main bus's level, through a meter at the very tail
		levelBus = Bus.control(s, 1);
		SynthDef(\liveSrc, { arg out = 0;
			var env = Decay2.ar(Impulse.ar(2), 0.005, 0.25);
			Out.ar(out, (SinOsc.ar(440) * env * 0.3).dup);
		}).add;
		SynthDef(\liveMeter, { arg in = 0, out = 0;
			Out.kr(out, Amplitude.kr(Mix(In.ar(in, 2)) * 0.5, 0.01, 1));
		}).add;
		OSCFunc({ arg msg; offs.add(msg[1]) }, '/n_off');
		OSCFunc({ arg msg; ons.add(msg[1]) }, '/n_on');
		s.sync;
		rack.ensure;
		while { rack.ready.not } { 0.1.wait };
		s.sync;
		check.("buffers allocated for the rack", \FxTemper.asClass.bufs.notNil);
		Synth.head(s, \liveSrc, [\out, 0]);
		meter = Synth.tail(s, \liveMeter, [\in, 0, \out, levelBus]);
		// the meter's value (waits for the server's answer)
		level = { var v, c = Condition.new; levelBus.get { arg x; v = x; c.unhang }; c.hang; v };
		// the source pulses at 2 Hz, so take the peak over a little more than one pulse
		sounds = { arg what; var v = 0;
			12.do { v = max(v, level.()); 0.05.wait };
			check.("% (peak %)".format(what, v.round(0.0001)), v > 0.01) };

		// 1. place temper: the unit, then the reverb's node right after it
		unit.set(\mix, 1);
		unit.set(\wet_mode, 1); // start from reverb (the default is delay)
		rack.place(\insert, 1, \temper);
		0.6.wait;
		unitNode = temperNodes.();
		check.("one temper unit node", unitNode.size == 1);
		unitNode = unitNode[0];
		check.("one wet node, reverb, right after the unit: " ++ names.(),
			{ var t = tree.(), i = t.detectIndex { arg x; x[0] == unitNode };
				i.notNil and: { t[i + 1] !? { arg x; x[1] == \fxTemperWet0 } ? false } }.value
			and: { wetNodes.().size == 1 });
		1.5.wait;
		sounds.("wet sounds at mix 1");

		// 2. mode switch: delay replaces reverb; the old node frees itself 0.3 s later
		// the new node starts once the unit's reply reaches the language (about 0.1 s here)
		unit.set(\wet_mode, 2);
		~both = false;
		15.do { if(~both.not) { 0.02.wait; ~both = wetNodes.().collect(_[1]).asSet == Set[\fxTemperWet0, \fxTemperWet1] } };
		check.("during the switch both modes run", ~both);
		0.6.wait;
		check.("after the switch only the delay runs: " ++ wetNodes.(), wetNodes.().collect(_[1]) == [\fxTemperWet1]);
		1.0.wait;
		sounds.("delay sounds");
		// switching back before the old one is gone revives it: no duplicates
		unit.set(\wet_mode, 3);
		0.05.wait;
		unit.set(\wet_mode, 2);
		0.1.wait;
		check.("a quick switch back keeps one delay node: " ++ wetNodes.(), wetNodes.().count { arg x; x[1] == \fxTemperWet1 } == 1);
		0.6.wait;
		check.("and the slip node is gone again: " ++ wetNodes.(), wetNodes.().collect(_[1]) == [\fxTemperWet1]);

		// 3. bypass: the rack pauses the unit after its tail; the wet node pauses with it
		unit.set(\bypass, 1);
		((rack.fade * 2) + unit.tail + 0.6).wait;
		check.("bypass pauses the unit", offs.includes(unitNode));
		check.("and its wet node", offs.includes(wetNodes.()[0][0]));
		unit.set(\bypass, 0);
		0.5.wait;
		check.("un-bypass resumes both", ons.includes(unitNode) and: { ons.includes(wetNodes.()[0][0]) });
		1.0.wait;
		sounds.("and it sounds again");

		// 4. another slot: the old unit fades out (its tail), the new one gets its own node and buses
		rack.place(\insert, 3, \temper);
		0.5.wait;
		check.("while the old one rings out: two units, two wet nodes: " ++ names.(),
			(temperNodes.().size == 2) and: { wetNodes.().size == 2 });
		(unit.tail + (rack.fade * 2) + 0.8).wait;
		check.("then one unit and one wet node: " ++ names.(),
			(temperNodes.().size == 1) and: { wetNodes.().size == 1 } and: { temperNodes.()[0] != unitNode });
		check.("the new unit's wet node follows it",
			{ var t = tree.(), u = temperNodes.()[0], i = t.detectIndex { arg x; x[0] == u };
				t[i + 1] !? { arg x; x[1] == \fxTemperWet1 } ? false }.value);

		// 5. remove: everything of temper goes, and its buses are given back
		rack.place(\insert, 3, nil);
		(unit.tail + (rack.fade * 2) + 0.8).wait;
		check.("removed: no unit, no wet node: " ++ names.(), temperNodes.().isEmpty and: { wetNodes.().isEmpty });
		"LIVE CHECKS %".format(if(fails == 0) { "PASSED" } { "FAILED: " ++ fails }).postln;
		s.quit;
		0.exit;
	}).play;
});
)
