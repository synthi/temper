-- FxTemper's mapping (written by test/sc/test_map.scd) against lib/dsp.lua: the fx mod and the
-- script must turn the same knob positions into the same sound.
-- usage: lua test/test_map.lua <project dir> <map file>
local D = dofile(arg[1] .. '/lib/dsp.lua')
local L = {
  clock_khz = function(v, sm) return D.clock_khz(v, sm == 1) end,
  reverb_size = D.reverb_size, reverb_fb = D.reverb_fb,
  delay_frames = D.delay_frames, delay_fb = D.delay_fb, slip_frames = D.slip_frames,
  slip_speed = function(m) return (D.slip_speed(m)) end,
  tape_speed = D.tape_speed, tape_frac = D.tape_frac, chop_hz = D.chop_hz,
  env_slice = D.env_slice, env_thresh = D.env_thresh, stretch_slice = D.stretch_slice,
  stretch_prog = D.stretch_prog, fade_fb = D.fade_fb, tone_hz = D.tone_hz,
  hiss = function(r, c) return D.hiss(r, c == 1) end,
  sync_frames = function(t, len) return (D.sync_frames(t, len)) end,
  loop_len = function(sync, t, half) return D.loop_len { sync = sync, time = t, half = half == 1 } end,
  wave = function(shape, p, a, b) return D.wave(shape, p, { a, b }) end,
  ramp_value = function(knob, v, sweep, bounce) return D.ramp_value(knob, v, sweep, bounce == 1) end,
}
local n, fails = 0, 0
for line in io.lines(arg[2]) do
  local name, rest, val = line:match('^(%S+) (.-) = (%S+)$')
  local args = {}
  for a in rest:gmatch('%S+') do args[#args + 1] = tonumber(a) end
  local want = L[name](table.unpack(args))
  local got = tonumber(val)
  -- SC computes in 64-bit floats here, but its rounding of x.5 may differ: allow a tiny error
  if math.abs(want - got) > 1e-6 * math.max(1, math.abs(want)) then
    fails = fails + 1
    if fails < 20 then print('FAIL', name, rest, 'lua', want, 'sc', got) end
  end
  n = n + 1
end
assert(n > 1000, 'too few lines: ' .. n)
if fails > 0 then print(fails .. ' of ' .. n .. ' mapping values differ'); os.exit(1) end
print('mapping parity: ' .. n .. ' values agree')
