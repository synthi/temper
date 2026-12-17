// FxTemper's mapping (the SC twin of lib/dsp.lua) evaluated on Floats over a grid of knob
// positions; test/test_map.lua compares every line with lib/dsp.lua.
// usage: sclang -l <conf> test_map.scd <out file>
var f = File(thisProcess.argv[0], "w");
var line = { arg name, args, val; f.write("% % = %\n".format(name, args.collect(_.asString).join(" "), val.asFloat.asStringPrec(17))) };
var knobs = (0..100) / 100 ++ [0.04, 0.96, 0.97, 0.969, 0.521, 0.479, 0.6875, 0.999];
knobs.do { arg v;
	[0, 1].do { arg sm; line.("clock_khz", [v, sm], FxTemper.clockKhz(v, sm)) };
	line.("reverb_size", [v], FxTemper.reverbSize(v));
	line.("reverb_fb", [v], FxTemper.reverbFb(v));
	line.("delay_frames", [v], FxTemper.delayFrames(v));
	line.("delay_fb", [v], FxTemper.delayFb(v));
	line.("slip_frames", [v], FxTemper.slipFrames(v));
	line.("slip_speed", [v], FxTemper.slipSpeed(v));
	line.("tape_speed", [v], FxTemper.tapeSpeed(v));
	line.("tape_frac", [v], FxTemper.tapeFrac(v));
	line.("chop_hz", [v, 0.75], FxTemper.chopHz(v, 0.75));
	line.("env_slice", [v], FxTemper.envSlice(v));
	line.("env_thresh", [v], FxTemper.envThresh(v));
	line.("stretch_slice", [v], FxTemper.stretchSlice(v));
	line.("stretch_prog", [v], FxTemper.stretchProg(v));
	line.("fade_fb", [v], FxTemper.fadeFb(v));
	line.("tone_hz", [v], FxTemper.toneHz(v));
	line.("hiss", [v, 1], FxTemper.hiss(v, 1));
	line.("sync_frames", [v, 48000], FxTemper.syncFrames(v, 48000));
	[1, 2, 3].do { arg sync; [0, 1].do { arg half; line.("loop_len", [sync, v, half], FxTemper.loopLen(sync, v, half)) } };
	[1, 2, 3, 4, 5].do { arg shape; line.("wave", [shape, v, 0.2, 0.85], FxTemper.wave(shape, v, 0.2, 0.85)) };
	[1, 2].do { arg sweep; [0, 1].do { arg bounce; line.("ramp_value", [0.3, v, sweep, bounce], FxTemper.rampValue(0.3, v, sweep, bounce)) } };
};
f.close;
"MAP DONE".postln;
0.exit;
