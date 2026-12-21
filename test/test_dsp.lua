local D = dofile(arg[1] .. '/lib/dsp.lua')
local fails = 0
local function eq(a, b, msg, tol)
  tol = tol or 1e-9
  if type(a) == 'number' and type(b) == 'number' then
    if math.abs(a - b) > tol then fails = fails + 1; print('FAIL', msg, a, b) end
  elseif a ~= b then fails = fails + 1; print('FAIL', msg, tostring(a), tostring(b)) end
end
-- clock
eq(D.clock_khz(1, false), 64, 'top step'); eq(D.clock_khz(0, false), 2, 'bottom step')
eq(D.clock_khz(0.5, false), 12, 'mid step')
eq(D.clock_khz(0, true), 2, 'smooth min'); eq(D.clock_khz(1, true), 64, 'smooth max')
eq(D.rate(32), 0.5, 'half clock = half rate')
eq(D.seconds(64000, 1), 64000/48000, 'loop secs top')
eq(D.seconds(64000, D.rate(2)), 64000/48000*32, 'loop secs bottom')
-- every stepped rate is exact in binary (k/64)
for _, k in ipairs(D.CLOCK_STEPS) do local r = D.rate(k); eq(r * 64 % 1, 0, 'exact rate '..k) end
-- delay
eq(D.delay_fb(1), 1, 'max fb infinite'); eq(D.delay_fb(0), 0, 'min fb')
assert(D.delay_fb(0.96) < 0.98, 'fb below top < .98')
eq(D.delay_frames(1), 64000, 'max delay 1s at top', 1e-6)
-- reverb fits buffer (131072) with modulation and margin
assert(D.reverb_size(1) * 1.0035 + 64 < 131072)
-- slip
local s, st = D.slip_speed(0.5); eq(s, 1, 'slip neutral'); eq(st, 0, 'slip neutral st')
s, st = D.slip_speed(1); eq(s, 2, 'slip max fwd'); eq(st, 12, '+12')
s = D.slip_speed(0); eq(s, -2, 'slip max rev')
s, st = D.slip_speed(0.522); assert(s > 0 and st == -12, 'just right of noon = 0.5x fwd: '..s..' '..st)
-- slip window * 2 + speed offset fits slip buffer 262144 (reverse 2x needs 2 windows)
assert(D.slip_frames(1) * 2 + 64 < 262144 and D.slip_frames(1) <= 262144 * 0.45)
-- tape
eq(D.tape_speed(0), -4, 'tape min'); eq(D.tape_speed(1), 4, 'tape max'); eq(D.tape_speed(0.6875), 1, 'default 1x')
eq(D.tape_frac(1), 1, 'full'); eq(D.tape_frac(0), 1/64, 'min')
eq(D.chop_hz(1, 1), 0, 'no chop at max')
assert(D.chop_hz(0, 1) == 64 and D.chop_hz(0.9, 1) == 2)
-- stretch
eq(D.stretch_prog(1), 1, 'no effect'); eq(D.stretch_prog(0.5), 0, 'frozen at noon')
-- env sensitivity: higher knob = lower threshold
assert(D.env_thresh(1) < D.env_thresh(0))
-- loop len
eq(D.loop_len{sync=1, half=false}, 64000, 'full'); eq(D.loop_len{sync=1, half=true}, 32000, 'half')
eq(D.loop_len{sync=2, time=1}, 64000, 'synced max'); eq(D.loop_len{sync=2, time=0}, 2000, 'synced min clamp')
-- wet values per mode and sync
local w = D.wet_values{mode=2, time=1, modify=1, sync=3, loop_len=64000}
eq(w.timeFrames, 64000, 'wet->loop sync 1/1'); eq(w.fb, 1)
w = D.wet_values{mode=2, time=0, modify=0, sync=3, loop_len=64000}
eq(w.timeFrames, 4000, 'wet->loop sync 1/16')
w = D.wet_values{mode=3, time=1, modify=0.5, sync=1, loop_len=64000}
assert(w.slipSpeed == 1 and w.timeFrames == 96000)
-- gains
local g = D.gains{mix=0.5, balance=0.5, direct=0, wet_on=true, loop_on=true, routing=3, drykill=false}
eq(g.wet_in, 0, 'loop only routing'); eq(g.wet_loop, 1); eq(g.loopGain, 0, 'loop replaced by wet'); eq(g.dryGain, 1); eq(g.wetGain, 1)
g = D.gains{mix=0.5, balance=0.5, direct=0.3, wet_on=true, loop_on=true, routing=2, drykill=true}
eq(g.wet_in, 1); eq(g.wet_loop, 1); eq(g.loopGain, 0.3, 'direct micro-loop'); eq(g.dryGain, 0, 'dry kill'); eq(g.listenDry, 1)
g = D.gains{mix=0.5, balance=0.5, direct=0, wet_on=false, loop_on=true, routing=3, drykill=false}
eq(g.wet_in, 1, 'routing ignored unless both on'); eq(g.wet_loop, 0); eq(g.loopGain, 1)
g = D.gains{mix=0, balance=0.5, direct=0, wet_on=true, loop_on=false, routing=1, drykill=false}
eq(g.wetGain, 0); eq(g.dryGain, 1)
-- bypassed (neither channel on): the dry passes whatever MIX says, and the looper hears it
do local b = D.gains{mix=1, balance=0.5, direct=0, wet_on=false, loop_on=false, routing=2, drykill=false}
  assert(b.dryGain == 1 and b.listenDry == 1, 'bypass passes the dry at MIX 100%')
  b = D.gains{mix=1, balance=0.5, direct=0, wet_on=false, loop_on=false, routing=2, drykill=true}
  assert(b.dryGain == 0 and b.listenDry == 1, 'DRY KILL still kills the bypassed dry')
  b = D.gains{mix=1, balance=0.5, direct=0, wet_on=true, loop_on=false, routing=2, drykill=false}
  assert(b.dryGain == 0 and b.listenDry == 0, 'wet on at MIX 100%: only the wet is heard and recorded')
end
g = D.gains{mix=1, balance=0, direct=0, wet_on=true, loop_on=true, routing=1, drykill=false}
eq(g.dryGain, 0); eq(g.wetGain, 1); eq(g.loopGain, 0, 'balance all wet')
-- spread
local a, b = D.spread_flags(true, 2); eq(a, 1); eq(b, 0)
a, b = D.spread_flags(false, 1); eq(a, 0); eq(b, 0)
-- ramp
for shape = 1, 5 do for p = 0, 1, 0.05 do local x = D.wave(shape, p, {0.2, 0.9}); assert(x >= 0 and x <= 1, 'wave range') end end
eq(D.wave(1, 0.5, {}), 1, 'tri peak'); eq(D.wave(3, 0, {}), 0, 'sine start')
eq(D.ramp_value(0.6, 1, 1, true), 0.6, 'bounce bottom max = knob'); eq(D.ramp_value(0.6, 0, 2, true), 0.6, 'bounce top min = knob')
eq(D.ramp_value(0.6, 1, 2, false), 0.6, 'ramp ends at knob (top)'); eq(D.ramp_value(0.6, 0, 2, false), 1, 'ramp top starts at 1')
eq(D.ramp_value(0.6, 0, 1, false), 0, 'ramp bottom starts at 0')
-- loop values sanity
local l = D.loop_values{mode=2, length=1, modify=0.6875, loop_len=64000, rate=1, classic=false, fade=1, nodub=false}
eq(l.mode, 1); eq(l.tapeSpeed, 1); eq(l.tapeFrac, 1); eq(l.chopHz, 0); eq(l.fadeFb, 1); eq(l.noDub, 0)
l = D.loop_values{mode=2, length=0, modify=0, loop_len=64000, rate=1, classic=true, fade=0, nodub=true}
eq(l.tapeFrac, 1, 'classic keeps length'); eq(l.chopHz, 48000/64000*64, 'classic chop', 1e-9); eq(l.noDub, 1)
print(fails == 0 and 'ALL DSP TESTS PASSED' or (fails .. ' failures'))
os.exit(fails == 0 and 0 or 1)
