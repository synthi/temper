-- temper/lib/dsp.lua
-- Pure mapping from knob positions (0..1) and switches to engine values.
-- No norns globals here, so it can be unit-tested with plain Lua.

local D = {}

D.SR = 48000            -- norns hardware sample rate
D.TOP_KHZ = 64          -- nominal top clock: rate 1 = real time
D.LOOP_FRAMES = 64000   -- micro-loop buffer, in virtual samples
D.CLOCK_STEPS = {2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64} -- kHz, octaves + fifths

D.WET_MODES = {'reverb', 'delay', 'slip'}
D.LOOP_MODES = {'env', 'tape', 'stretch'}
D.ROUTINGS = {'in', 'in+loop', 'loop'}
D.TAPE_SPEEDS = {-4, -2, -1, -0.5, 0.5, 1, 2, 4}
D.SYNC_DIVS = {16, 12, 8, 6, 4, 3, 2, 1.5, 1}
D.RAMP_WAVES = {'triangle', 'square', 'sine', 'random', 'smooth rnd'}

local function clamp(x, lo, hi)
  if x < lo then return lo elseif x > hi then return hi end
  return x
end
D.clamp = clamp

local function round(x) return math.floor(x + 0.5) end

------------------------------------------------------------------ clock

-- knob 0..1 -> kHz; stepped (harmonised) unless smooth
function D.clock_khz(v, smooth)
  v = clamp(v, 0, 1)
  if smooth then return 2 * 32 ^ v end
  return D.CLOCK_STEPS[round(v * (#D.CLOCK_STEPS - 1)) + 1]
end

-- virtual samples per real sample
function D.rate(khz) return khz / D.TOP_KHZ end

-- real seconds for a span of virtual frames at a given rate
function D.seconds(frames, rate) return frames / (rate * D.SR) end

-- CLASSIC: noise grows as the clock drops
function D.hiss(rate, classic)
  if not classic then return 0 end
  return 0.004 * (1 - rate) ^ 2
end

------------------------------------------------------------------ wet channel

-- REVERB: TIME sets size and decay together, MODIFY sets smear
function D.reverb_size(t) return 1200 * 50 ^ clamp(t, 0, 1) end   -- 19 ms .. 0.94 s
function D.reverb_fb(t) return 0.35 + 0.6 * clamp(t, 0, 1) end

-- DELAY: TIME = delay time, MODIFY = feedback (top of the knob = infinite)
function D.delay_frames(t) return 1280 * 50 ^ clamp(t, 0, 1) end  -- 20 ms .. 1 s
function D.delay_fb(m)
  m = clamp(m, 0, 1)
  if m >= 0.97 then return 1 end
  return m * 0.98 / 0.97
end

-- SLIP: TIME = sample/refresh window, MODIFY = signed speed in semitones
function D.slip_frames(t) return 960 * 100 ^ clamp(t, 0, 1) end   -- 15 ms .. 1.5 s

-- noon = neutral (1x forward); right = forward, left = reverse;
-- each half spans 0.5x .. 2x in semitone steps
function D.slip_speed(m)
  local c = clamp(m, 0, 1) * 2 - 1
  local a = math.abs(c)
  if a < 0.04 then return 1, 0 end
  local semis = round(-12 + 24 * (a - 0.04) / 0.96)
  local dir = c > 0 and 1 or -1
  return dir * 2 ^ (semis / 12), semis
end

-- wet -> loop sync: TIME moves in steps related to the loop length
function D.sync_frames(t, loop_len)
  local i = clamp(round(clamp(t, 0, 1) * (#D.SYNC_DIVS - 1)) + 1, 1, #D.SYNC_DIVS)
  return loop_len / D.SYNC_DIVS[i], D.SYNC_DIVS[i]
end

-- full set of wet-synth values for the current mode
-- s: {mode=1..3, time, modify, sync=1..3, loop_len}
function D.wet_values(s)
  local v = {}
  local synced = s.sync == 3
  if s.mode == 1 then
    v.timeFrames = synced and clamp(D.sync_frames(s.time, s.loop_len), 600, 60000)
      or D.reverb_size(s.time)
    v.fb = D.reverb_fb(s.time)
    v.smear = clamp(s.modify, 0, 1)
  elseif s.mode == 2 then
    v.timeFrames = synced and clamp(D.sync_frames(s.time, s.loop_len), 256, 128000)
      or D.delay_frames(s.time)
    v.fb = D.delay_fb(s.modify)
  else
    v.timeFrames = synced and clamp(D.sync_frames(s.time, s.loop_len), 256, 96000)
      or D.slip_frames(s.time)
    v.slipSpeed = D.slip_speed(s.modify)
  end
  return v
end

------------------------------------------------------------------ micro-looper

-- loop length: half/full buffer, or following the wet TIME knob (loop -> wet sync)
function D.loop_len(s)
  if s.sync == 2 then
    return clamp(D.delay_frames(s.time), 2000, D.LOOP_FRAMES)
  end
  return s.half and D.LOOP_FRAMES / 2 or D.LOOP_FRAMES
end

function D.tape_speed(m)
  return D.TAPE_SPEEDS[clamp(math.floor(clamp(m, 0, 1) * 8) + 1, 1, 8)]
end

-- LENGTH shrinks the loop down to 1/64
function D.tape_frac(l) return 2 ^ (-6 * (1 - clamp(l, 0, 1))) end

-- CLASSIC: LENGTH chops the loop 2..64 times per pass instead
function D.chop_hz(l, loop_hz)
  l = clamp(l, 0, 1)
  if l >= 0.97 then return 0 end
  return loop_hz * 2 ^ (1 + math.floor((1 - l) * 5.99))
end

function D.env_slice(l) return 200 * 160 ^ clamp(l, 0, 1) end      -- 3 ms .. 0.5 s
function D.env_thresh(m) return 0.5 * 0.004 ^ clamp(m, 0, 1) end    -- low = less sensitive
function D.stretch_slice(l) return 300 * 100 ^ clamp(l, 0, 1) end   -- 5 ms .. 0.47 s
function D.stretch_prog(m) return clamp(m, 0, 1) * 2 - 1 end        -- -1 rev .. 0 frozen .. 1 none

-- FADE hidden option: loop feedback while overdubbing
function D.fade_fb(f) return 0.3 + 0.7 * clamp(f, 0, 1) end

-- s: {mode, length, modify, loop_len, rate, classic, fade, nodub}
function D.loop_values(s)
  local loop_hz = 1 / D.seconds(s.loop_len, s.rate)
  return {
    mode = s.mode - 1,
    loopLen = s.loop_len,
    tapeSpeed = D.tape_speed(s.modify),
    tapeFrac = s.classic and 1 or D.tape_frac(s.length),
    chopHz = s.classic and D.chop_hz(s.length, loop_hz) or 0,
    envSlice = D.env_slice(s.length),
    envThresh = D.env_thresh(s.modify),
    stretchSlice = D.stretch_slice(s.length),
    stretchProg = D.stretch_prog(s.modify),
    fadeFb = D.fade_fb(s.fade),
    noDub = s.nodub and 1 or 0,
  }
end

------------------------------------------------------------------ mixing

-- s: {mix, balance, direct, wet_on, loop_on, routing=1..3, drykill}
function D.gains(s)
  local mix = clamp(s.mix, 0, 1)
  -- with neither channel on, the pedal is bypassed: the dry passes at full level
  -- whatever MIX says (and so the always-listening looper hears it)
  local bypassed = not s.wet_on and not s.loop_on
  local dry = bypassed and 1 or math.min(1, 2 * (1 - mix))
  local mood = math.min(1, 2 * mix)
  local wet_lvl = math.min(1, 2 * (1 - s.balance))
  local loop_lvl = math.min(1, 2 * s.balance)
  local both = s.wet_on and s.loop_on
  local loop_into_wet = both and s.routing >= 2
  local g = {}
  g.wet_in = (both and s.routing == 3) and 0 or 1
  g.wet_loop = loop_into_wet and 1 or 0
  g.dryGain = s.drykill and 0 or dry
  g.wetGain = mood * wet_lvl
  g.loopGain = mood * loop_lvl * (loop_into_wet and s.direct or 1)
  -- the bypassed (always-listening) looper records what you hear minus the loop
  g.listenDry = dry
  g.listenWet = mood * wet_lvl
  return g
end

-- SPREAD solo: 1 both, 2 wet only, 3 loop only
function D.spread_flags(spread, solo)
  if not spread then return 0, 0 end
  return (solo ~= 3) and 1 or 0, (solo ~= 2) and 1 or 0
end

function D.tone_hz(tone) return 1200 * 16 ^ clamp(tone, 0, 1) end -- 1.2 .. 19.2 kHz

------------------------------------------------------------------ ramping

-- waveform value 0..1 at phase p (0..1); rnd = {a, b} random endpoints for the cycle
function D.wave(shape, p, rnd)
  p = p % 1
  if shape == 1 then return p < 0.5 and 2 * p or 2 - 2 * p
  elseif shape == 2 then return p < 0.5 and 1 or 0
  elseif shape == 3 then return 0.5 - 0.5 * math.cos(2 * math.pi * p)
  elseif shape == 4 then return p < 0.5 and rnd[1] or rnd[2]
  else
    local x = 0.5 - 0.5 * math.cos(math.pi * p)
    return rnd[1] + (rnd[2] - rnd[1]) * x
  end
end

-- modulated knob value. sweep 1 = bottom (knob sets the max), 2 = top (knob sets the min)
-- bounce: v cycles 0..1 across the range; ramp: v goes 0 -> 1 once, ending at the knob
function D.ramp_value(knob, v, sweep, bounce)
  if bounce then
    if sweep == 1 then return knob * v end
    return knob + (1 - knob) * v
  end
  if sweep == 1 then return knob * v end
  return 1 - (1 - knob) * v
end

return D
