-- temper/lib/screens.lua
-- Drawing for every page. Each function receives a `v` view table built by
-- temper.lua or by the fx mod's page (lib/mod_menu.lua): derived values and
-- accessors; nothing here changes state.
--
-- Optional view fields, used by the mods page:
--   v.focus    the selected control (a tm_ id, or 'slot'): it is drawn bright and
--              the others dim. nil (the script) draws every control bright
--   v.slot     the fx slot's name, shown on the CLOCK page
--   v.mix_note replaces the MIX value (a send has no dry/wet)
--   v.ramp_period / v.ramp_sync  the ramp's period text and clock sync (the script)
--   v.splash   0..1 while the start-up splash plays (the script), else nil

local S = {}

local A0 = math.rad(135)   -- knob sweep: 7 o'clock ..
local A1 = math.rad(405)   -- .. 5 o'clock

------------------------------------------------------------------ primitives

local function text(x, y, s, lvl)
  screen.level(lvl or 15)
  screen.move(x, y)
  screen.text(s)
end

local function text_r(x, y, s, lvl)
  screen.level(lvl or 15)
  screen.move(x, y)
  screen.text_right(s)
end

local function text_c(x, y, s, lvl)
  screen.level(lvl or 15)
  screen.move(x, y)
  screen.text_center(s)
end

local function line(x1, y1, x2, y2, lvl)
  screen.level(lvl or 15)
  screen.move(x1, y1)
  screen.line(x2, y2)
  screen.stroke()
end

local function rect(x, y, w, h, lvl, fill)
  screen.level(lvl or 15)
  screen.rect(x, y, w, h)
  if fill then screen.fill() else screen.stroke() end
end

-- a filled circle. Move the pen to the arc's start first: cairo otherwise
-- joins the current point to the arc with a stray line
local function dot(x, y, r, lvl)
  screen.level(lvl or 15)
  screen.move(x + r, y)
  screen.circle(x, y, r)
  screen.fill()
end

-- is the control `id` bright? (all of them unless something has focus)
local function hi(v, id) return v.focus == nil or v.focus == id end

local function fmt_sec(s)
  if s < 1 then return string.format('%dms', math.floor(s * 1000 + 0.5)) end
  if s < 10 then return string.format('%.1fs', s) end
  return string.format('%ds', math.floor(s + 0.5))
end

-- integer percent label; string.format('%d') errors on non-integral floats
local function pct(x) return string.format('%d%%', math.floor(x * 100 + 0.5)) end

local function pulse(t, hz) return 0.5 + 0.5 * math.sin(t * hz * 2 * math.pi) end

-- a pedal knob: track, value arc and pointer
local function knob(x, y, r, val, hi)
  local a = A0 + (A1 - A0) * val
  screen.line_width(1)
  screen.level(2)
  screen.move(x + r * math.cos(A0), y + r * math.sin(A0))
  screen.arc(x, y, r, A0, A1)
  screen.stroke()
  screen.level(hi and 15 or 9)
  screen.move(x + r * math.cos(A0), y + r * math.sin(A0))
  screen.arc(x, y, r, A0, a)
  screen.stroke()
  line(x, y, x + (r - 1) * math.cos(a), y + (r - 1) * math.sin(a), hi and 15 or 9)
end

-- knob with a label and a derived value on its right
local function knob_block(x, y, val, label, value, hi)
  knob(x, y, 7, val, hi)
  text(x + 10, y - 1, label, hi and 15 or 6)
  text(x + 10, y + 7, value, hi and 12 or 5)
end

------------------------------------------------------------------ chrome

local function header(v, sub, sub_id, title)
  title = title or v.pages[v.page]
  text(1, 7, title, 15)
  if sub then
    text(screen.text_extents(title) + 5, 7, sub, (v.focus and v.focus == sub_id) and 15 or 6)
  end
  for i = 1, #v.pages do
    local x = 128 - (#v.pages - i + 1) * 5
    rect(x, 2, 3, 3, i == v.page and 15 or 3, true)
  end
  if v.alt then text_r(128 - #v.pages * 5 - 2, 7, 'ALT', 15) end
end

local function wet_led(v)
  if v.on('tm_freeze') then return 5 + math.floor(10 * pulse(v.time, 2)) end
  if v.on('tm_wet_on') then return 13 end
  return 2
end

local function loop_led(v)
  if not v.on('tm_loop_on') then
    -- always listening: blink once per loop length, like the pedal
    local t = v.time % math.max(v.loop_sec, 0.1)
    return t < math.min(0.12, v.loop_sec * 0.3) and 12 or 2
  end
  if v.on('tm_dub') then return 6 + math.floor(9 * pulse(v.time, 6)) end
  return 13
end

local function khz_short(v)
  return string.format('%gk', v.khz < 10 and math.floor(v.khz * 10 + 0.5) / 10 or math.floor(v.khz + 0.5))
end

-- the home page's footer: what the looper holds (playing) or is hearing (listening),
-- squeezed between the two LEDs. Listening, the newest audio arrives at the right
local function mini_wave(v, x0, x1, mid, hh)
  local n, cols = x1 - x0, v.wave_cols
  local engaged = v.on('tm_loop_on')
  for i = 0, n - 1 do
    local a = v.wave[math.floor(i * cols / n) + 1] or 0
    local h = math.floor(math.min(1, math.sqrt(a) * 2.2) * hh + 0.5)
    screen.level(engaged and 8 or 4)
    screen.rect(x0 + i, mid - h, 1, h * 2 + 1)
    screen.fill()
  end
  if engaged then
    local px = x0 + math.floor(v.meters.pos * n)
    screen.level(v.on('tm_dub') and 15 or 12)
    screen.rect(px, mid - hh - 1, 1, hh * 2 + 3)
    screen.fill()
  end
end

local function footer(v)
  dot(4, 60, 2.5, wet_led(v))
  text(9, 63, 'WET', v.on('tm_wet_on') and 12 or 4)
  dot(124, 60, 2.5, loop_led(v))
  text_r(119, 63, 'LOOP', v.on('tm_loop_on') and 12 or 4)
  if v.pages[v.page] == 'HOME' then
    mini_wave(v, 28, 100, 60, 3)
  else
    text_c(64, 63, khz_short(v) .. ' ' .. v.D.ROUTINGS[v.get('tm_routing')], 5)
  end
end

------------------------------------------------------------------ WET

local function energy(m) return math.min(1, math.sqrt(m.wet) * 2.5) end

local function draw_reverb(v)
  local x0, base, H = 3, 50, 34
  local t, smear = v.eff('tm_wet_time'), v.eff('tm_wet_modify')
  local span = 18 + 60 * t
  local e = 0.3 + 0.7 * energy(v.meters)
  local fb = v.wet.fb or 0.5
  local ratios = {0.071, 0.137, 0.203, 0.291, 0.373, 0.461, 0.577, 0.709, 0.853, 1.0}
  for gen = 0, 2 do
    local g = fb ^ gen
    for i, r in ipairs(ratios) do
      local x = x0 + (gen + r) * span
      if x <= 84 then
        local h = H * (1 - i * 0.05) * e * g
        line(x, base, x, base - h, math.max(1, math.floor(14 * g - i * 0.4)))
        -- smear: blur each tap into a haze
        local n = math.floor(smear * 5 * g)
        for _ = 1, n do
          screen.level(math.random(1, 4))
          screen.pixel(x + math.random(-math.floor(smear * 6 + 1), math.floor(smear * 6 + 1)),
            base - math.random() * h)
          screen.fill()
        end
      end
    end
  end
  line(x0, base + 1, 84, base + 1, 3)
end

local function draw_delay(v)
  local x0, mid = 3, 31
  local t = v.eff('tm_wet_time')
  local dt = 5 + 38 * t
  local fb = v.wet.fb or 0.5
  local e = 0.35 + 0.65 * energy(v.meters)
  local pingpong = v.on('tm_spread') and v.get('tm_spread_solo') ~= 3
  line(x0, mid, 84, mid, 2)
  line(x0, mid - 18 * e, x0, mid + 18 * e, 15)
  local k, x, g = 1, x0 + dt, fb
  while x <= 84 and g * 18 * e >= 1 and k < 40 do
    local h = 18 * e * g
    local lvl = math.max(1, math.floor(14 * g))
    if pingpong then
      if k % 2 == 1 then line(x, mid, x, mid - h, lvl) else line(x, mid, x, mid + h, lvl) end
    else
      line(x, mid - h, x, mid + h, lvl)
    end
    k = k + 1
    x = x + dt
    g = g * fb
  end
  if fb >= 1 then text(x0 + 2, 19, 'inf', 10) end
end

-- the slip animation's phase: drawing state only (see draw_slip)
local SLIP_MIN_CYCLE = 0.8 -- the two windows look alike, so the eye sees half of this
local slip_anim = {t = nil, ph = 0}

local function draw_slip(v)
  local x0, base = 4, 46
  local t = v.eff('tm_wet_time')
  local w = 10 + 44 * t
  local speed = v.wet.slipSpeed or 1
  -- two overlapping hann windows sliding in step with the grains. The screen redraws
  -- at 15-30 fps, far slower than short grains: drawn at the grain rate they alias
  -- (the windows creep forward or backward depending on TIME). So a cycle on screen
  -- lasts a whole number of grains, at least SLIP_MIN_CYCLE seconds
  local gsec = v.D.seconds(v.wet.timeFrames, v.rate)
  local period = gsec * math.max(1, math.ceil(SLIP_MIN_CYCLE / gsec))
  -- advance the phase by elapsed time, so a TIME change alters the speed, not the position
  local dt = slip_anim.t and (v.time - slip_anim.t) or 0
  if dt < 0 or dt > 1 then dt = 0 end
  slip_anim.t = v.time
  slip_anim.ph = (slip_anim.ph + dt / period) % 1
  local ph = slip_anim.ph
  for voice = 0, 1 do
    local p = (ph + voice * 0.5) % 1
    local cx = x0 + p * (80 - w)
    local amp = math.sin(p * math.pi) ^ 2
    screen.level(math.max(2, math.floor(13 * amp)))
    screen.move(cx, base)
    for i = 1, 12 do
      local u = i / 12
      screen.line(cx + u * w, base - 26 * math.sin(u * math.pi) ^ 2 * (0.4 + 0.6 * energy(v.meters)))
    end
    screen.stroke()
    -- direction arrow under each window
    local ax = cx + w / 2
    local dir = speed < 0 and -1 or 1
    line(ax - 4 * dir, base + 3, ax + 4 * dir, base + 3, 6)
    line(ax + 4 * dir, base + 3, ax + 2 * dir, base + 1, 6)
    line(ax + 4 * dir, base + 3, ax + 2 * dir, base + 5, 6)
  end
end

local function slip_label(v)
  local speed, semis = v.D.slip_speed(v.eff('tm_wet_modify'))
  if semis == 0 and speed > 0 then return 'neutral' end
  return string.format('%s%+dst', speed < 0 and 'R' or '', math.floor(semis + 0.5))
end

local function draw_wet(v)
  local m = v.wet_mode
  header(v, v.D.WET_MODES[m], 'tm_wet_mode')
  if m == 1 then draw_reverb(v) elseif m == 2 then draw_delay(v) else draw_slip(v) end
  if v.on('tm_freeze') then text(4, 18, 'FROZEN', 15) elseif not v.on('tm_wet_on') then text(4, 18, 'bypassed', 3) end

  local tsec = v.D.seconds(v.wet.timeFrames, v.rate)
  local t_lbl, m_lbl, m_val
  if m == 1 then
    t_lbl, m_lbl, m_val = 'SIZE', 'SMEAR', pct(v.eff('tm_wet_modify'))
  elseif m == 2 then
    t_lbl, m_lbl = 'TIME', 'FDBK'
    m_val = v.wet.fb >= 1 and 'inf' or pct(v.wet.fb)
  else
    t_lbl, m_lbl, m_val = 'WIN', 'SPEED', slip_label(v)
  end
  if v.alt then
    knob_block(94, 20, v.get('tm_tone'), 'TONE', (v.str('tm_tone'):gsub(' kHz', 'k')), hi(v, 'tm_tone'))
    knob_block(94, 43, v.get('tm_width'), 'WIDTH', v.str('tm_width'), hi(v, 'tm_width'))
  else
    knob_block(94, 20, v.eff('tm_wet_time'), t_lbl, fmt_sec(tsec), hi(v, 'tm_wet_time'))
    knob_block(94, 43, v.eff('tm_wet_modify'), m_lbl, m_val, hi(v, 'tm_wet_modify'))
  end
end

------------------------------------------------------------------ LOOP

local function draw_wave(v, x0, mid, hh)
  local n = v.wave_cols
  local engaged = v.on('tm_loop_on')
  local mode = v.get('tm_loop_mode')
  local frac = (mode == 2 and not v.on('tm_classic')) and v.loop.tapeFrac or 1
  for c = 1, n do
    local a = v.wave[c] or 0
    local h = math.max(0.5, math.min(1, math.sqrt(a) * 2.2) * hh)
    local inside = (c - 1) / n < frac
    line(x0 + c - 1, mid - h, x0 + c - 1, mid + h, inside and (engaged and 9 or 5) or 2)
  end
  if not engaged then
    -- listening: the newest audio arrives at the right edge
    line(x0 + n, mid - hh - 2, x0 + n, mid + hh + 2, 6 + math.floor(9 * pulse(v.time, 3)))
    return
  end
  local px = x0 + v.meters.pos * n
  -- grain / slice window around the playhead
  local slice
  if mode == 1 and v.meters.gate > 0.5 then slice = v.loop.envSlice
  elseif mode == 3 then slice = v.loop.stretchSlice end
  if slice then
    -- the slice (env, before the playhead) or grain (stretch, after it), wrapped around
    -- the loop like the audio: a part past one edge of the waveform continues at the other
    local w = math.min(n, math.max(2, slice / v.loop_len * n))
    local a = (px - x0) - (mode == 1 and w or 0)
    a = a % n
    local y, h, lvl = mid - hh - 2, hh * 2 + 4, mode == 1 and 15 or 7
    local first = math.min(w, n - a)
    rect(x0 + a, y, first, h, lvl)
    if w > first then rect(x0, y, w - first, h, lvl) end
  end
  line(px, mid - hh - 3, px, mid + hh + 3, v.on('tm_dub') and 15 or 12)
end

local function loop_labels(v)
  local m = v.get('tm_loop_mode')
  if m == 1 then
    return 'SLICE', fmt_sec(v.D.seconds(v.loop.envSlice, v.rate)),
      'SENS', pct(v.eff('tm_loop_modify'))
  elseif m == 2 then
    local len
    if v.on('tm_classic') then
      len = v.loop.chopHz > 0 and string.format('chop%d', math.floor(v.loop.chopHz * v.loop_sec + 0.5)) or 'full'
    else
      local f = v.loop.tapeFrac
      len = f > 0.99 and 'full' or fmt_sec(v.loop_sec * f)
    end
    local s = v.loop.tapeSpeed
    local sp = (s < 0 and 'R' or '') .. (math.abs(s) < 1 and '.5x' or string.format('%dx', math.floor(math.abs(s))))
    return 'LEN', len, 'SPEED', sp
  else
    local p = v.loop.stretchProg
    local sp
    if math.abs(p) < 0.02 then sp = 'frozen'
    elseif p > 0.99 then sp = 'none'
    else sp = string.format('%s%.2fx', p < 0 and 'R' or '', math.abs(p)) end
    return 'SLICE', fmt_sec(v.D.seconds(v.loop.stretchSlice, v.rate)), 'STRCH', sp
  end
end

local function draw_loop(v)
  header(v, v.D.LOOP_MODES[v.get('tm_loop_mode')], 'tm_loop_mode')
  draw_wave(v, 2, 35, 12)
  local status
  if not v.on('tm_loop_on') then status = 'listening ' .. fmt_sec(v.loop_sec)
  elseif v.on('tm_dub') then status = 'OVERDUB'
  else status = 'playing ' .. fmt_sec(v.loop_sec) end
  text(2, 18, status, v.on('tm_dub') and 15 or 7)
  if v.get('tm_loop_mode') == 1 and v.meters.gate > 0.5 then text_r(84, 18, 'ENV', 15) end

  if v.alt then
    knob_block(94, 20, v.get('tm_fade'), 'FADE', v.str('tm_fade'), hi(v, 'tm_fade'))
    knob_block(94, 43, v.get('tm_direct'), 'DIRCT', v.str('tm_direct'), hi(v, 'tm_direct'))
  else
    local l1, v1, l2, v2 = loop_labels(v)
    knob_block(94, 20, v.eff('tm_loop_length'), l1, v1, hi(v, 'tm_loop_length'))
    knob_block(94, 43, v.eff('tm_loop_modify'), l2, v2, hi(v, 'tm_loop_modify'))
  end
end

------------------------------------------------------------------ CLOCK

-- pixel-exact primitives: filled 1px rects land on whole pixels, unlike strokes,
-- which cairo may round either way
local function frame(x, y, w, h, lvl)
  screen.level(lvl)
  screen.rect(x, y, w, 1); screen.rect(x, y + h - 1, w, 1)
  screen.rect(x, y, 1, h); screen.rect(x + w - 1, y, 1, h)
  screen.fill()
end

-- 45-degree diagonal of n+1 pixels; dir = 1 down-right, -1 up-right
local function diag(x, y, n, dir, lvl)
  screen.level(lvl)
  for i = 0, n do screen.rect(x + i, y + i * dir, 1, 1) end
  screen.fill()
end

-- text whose ink is centered on (cx, cy). norns' text_center ignores the
-- glyphs' left bearing, so place it from the measured extents instead
local function text_mid(cx, cy, s, lvl)
  local w, h, xb, yb = screen.text_extents(s)
  xb, yb = xb or 0, yb or -h
  text(math.floor(cx - w / 2 - xb + 0.5), math.floor(cy - h / 2 - yb + 0.5), s, lvl)
end

local function draw_routing(v, x, y)
  -- IN and LP on the left, 45-degree lines converging into the WET box
  local r = v.get('tm_routing')
  local both = v.on('tm_wet_on') and v.on('tm_loop_on')
  local in_on = not both or r ~= 3
  local lp_on = both and r >= 2
  text(x, y, 'IN', in_on and 15 or 3)
  text(x, y + 20, 'LP', lp_on and 15 or 3)
  local tw = screen.text_extents('WET')
  local bx, by, bw, bh = x + 17, y + 2, tw + 8, 11
  frame(bx, by, bw, bh, 12)
  text_mid(bx + bw / 2, by + bh / 2, 'WET', 12)
  diag(x + 11, y - 2, 5, 1, in_on and 12 or 2)
  diag(x + 11, y + 16, 5, -1, lp_on and 12 or 2)
end

-- centered knob with its label above and value below (CLOCK page column)
local function knob_column(x, val, label, value, lit)
  text_c(x, 16, label, lit and 15 or 6)
  knob(x, 27, 7, val, lit)
  text_c(x, 43, value, lit and 12 or 5)
end

local function draw_clock(v)
  header(v, v.on('tm_smooth') and 'smooth' or 'stepped')
  -- left column: kHz, loop length, then the harmonised staircase
  local khz = v.khz < 10 and string.format('%.1f', v.khz) or string.format('%d', math.floor(v.khz + 0.5))
  screen.font_size(16)
  text(2, 24, khz, hi(v, 'tm_clock') and 15 or 8)
  local kw = screen.text_extents(khz)
  screen.font_size(8)
  text(kw + 5, 24, 'kHz', 6)
  text(2, 33, 'loop ' .. fmt_sec(v.loop_sec), 6)

  local steps = v.D.CLOCK_STEPS
  local n = #steps
  local cv = v.eff('tm_clock')
  for i = 1, n do
    local x = 2 + (i - 1) * 5
    local h = 2 + (i - 1) * 1.3
    local active = (i - 1) / (n - 1) <= cv + 1e-6
    rect(x, 52 - h, 4, h, active and (v.on('tm_smooth') and 8 or 12) or 2, active)
  end
  if v.on('tm_smooth') then
    local x = 2 + cv * (n - 1) * 5
    line(x + 2, 36, x + 2, 52, 15)
  end

  -- middle: routing (K1 + E1 changes it), or the fx slot on the mods page
  if v.slot and v.focus ~= 'tm_routing' then
    text(58, 16, v.slot, v.focus == 'slot' and 15 or 5)
  else
    text(58, 16, v.D.ROUTINGS[v.get('tm_routing')], (v.alt and hi(v, 'tm_routing')) and 15 or 5)
  end
  draw_routing(v, 58, 26)

  -- right: MIX, or BAL + loop length on the alt layer
  if v.alt then
    knob_column(112, v.get('tm_balance'), 'BAL',
      (v.str('tm_balance'):gsub('loop ', 'L'):gsub('wet ', 'W')), hi(v, 'tm_balance'))
    text_c(112, 52, v.on('tm_loop_half') and 'half' or 'full', hi(v, 'tm_loop_half') and 12 or 5)
  else
    knob_column(112, v.eff('tm_mix'), 'MIX', v.mix_note or pct(v.eff('tm_mix')), hi(v, 'tm_mix'))
    -- meters: in / wet / loop
    local m = v.meters
    for i, a in ipairs({m.inp, m.wet, m.loop}) do
      local w = math.min(1, math.sqrt(a) * 2) * 28
      rect(98, 43 + i * 3, 28, 2, 2, true)
      rect(98, 43 + i * 3, w, 2, 10, true)
    end
  end
end

------------------------------------------------------------------ RAMP

local function any_target(v)
  for _, t in ipairs(v.ramp_targets) do if v.on(t.sw) then return true end end
  return false
end

local function draw_ramp(v)
  local bounce = v.on('tm_bounce')
  header(v, (bounce and 'bounce' or 'ramp') .. (v.ramp_sync and ' clock' or ''))
  local x0, y0, w, h = 3, 12, 66, 28
  local shape = v.get('tm_ramp_wave')
  local preview = {0.2, 0.85}
  screen.level(bounce and 10 or 4)
  for i = 0, w do
    local p = i / w
    local y
    if bounce then y = v.D.wave(shape, p, preview) else y = p end
    if v.get('tm_sweep') == 2 and not bounce then y = 1 - y end
    if i == 0 then screen.move(x0 + i, y0 + h - y * h) else screen.line(x0 + i, y0 + h - y * h) end
  end
  screen.stroke()
  local ph = bounce and v.ramp.phase or (v.ramp.oneshot or 1)
  local val = v.ramp.value or 1
  if not bounce and v.get('tm_sweep') == 2 then val = 1 - val end
  dot(x0 + ph * w, y0 + h - val * h, 2, 15)
  rect(x0, y0, w, h, 2)

  local any = false
  for i, t in ipairs(v.ramp_targets) do
    local lit = v.on(t.sw)
    any = any or lit
    if any_target(v) then text(2 + (i - 1) * 21, 53, t.short, lit and 15 or 3) end
  end
  if not any then text(2, 53, 'no targets: set them on DIPS', 4) end

  local function lvl(id) return hi(v, id) and 15 or 6 end
  if v.alt then
    text(76, 18, 'mode', 6) text(76, 26, bounce and 'bounce' or 'ramp', lvl('tm_bounce'))
    text(76, 35, 'sweep', 6) text(76, 43, v.str('tm_sweep'), lvl('tm_sweep'))
  else
    text(76, 18, v.ramp_sync and 'beats' or 'period', 6)
    text(76, 26, v.ramp_period or v.str('tm_ramp_period'), lvl('tm_ramp_period'))
    text(76, 35, 'wave', 6) text(76, 43, v.str('tm_ramp_wave'), lvl('tm_ramp_wave'))
  end
end

------------------------------------------------------------------ lists (HIDDEN, SOURCE)

local function draw_list(v, items, sel, sub)
  header(v, sub)
  local first = math.max(1, math.min(sel - 1, #items - 3))
  for row = 0, 3 do
    local i = first + row
    local it = items[i]
    if it then
      local y = 19 + row * 10
      local hi = i == sel
      if hi then rect(0, y - 7, 128, 9, 2, true) end
      text(3, y, it.name, hi and 15 or 6)
      local val
      if it.id == 'tm_file' then val = v.file_name or '-'
      elseif it.id == 'tm_file_restart' then val = 'E3 >'
      else val = v.str(it.id) end
      if #val > 14 then val = val:sub(1, 13) .. '~' end
      text_r(125, y, val, hi and 15 or 6)
    end
  end
  -- scroll position
  local h = 36 / #items
  rect(126, 12 + (sel - 1) * h, 2, math.max(2, h), 6, true)
end

local function draw_source(v)
  draw_list(v, v.source, v.sel.SOURCE, 'input')
end

------------------------------------------------------------------ DIPS

local function draw_dips(v)
  header(v, 'switches')
  text(4, 14, 'RAMP', 5)
  text(68, 14, 'CUSTOMIZE', 5)
  for i, d in ipairs(v.dips) do
    local split = v.dip_split or 8 -- switches in the left (ramp) bank
    local bank = i <= split and 0 or 1
    local x = 4 + bank * 64 + ((i - 1 - bank * split) % 8) * 7
    local y = 17
    local val
    if d.id == 'tm_sweep' then val = v.get(d.id) == 2 else val = v.on(d.id) end
    local sel = i == v.sel.DIPS
    rect(x, y, 5, 14, sel and 15 or 4, false)
    -- the switch lever: up = on
    if val then rect(x + 1, y + 1, 3, 6, sel and 15 or 11, true)
    else rect(x + 1, y + 7, 3, 6, sel and 9 or 3, true) end
    if sel then line(x, y + 17, x + 5, y + 17, 15) end
  end
  local d = v.dips[v.sel.DIPS]
  local val
  if d.id == 'tm_sweep' then val = v.get(d.id) == 2 and 'up (top)' or 'down (bottom)'
  else val = v.on(d.id) and 'on' or 'off' end
  text(3, 44, d.name, 15)
  text_r(125, 44, val, 15)
  text(3, 53, d.desc, 6)
end

------------------------------------------------------------------ HOME

-- a small knob with its label and value beside it (the home page's panel)
local function panel_knob(x, y, val, label, value, lit)
  knob(x, y, 6, val, lit)
  text(x + 9, y - 1, label, lit and 15 or 6)
  text(x + 9, y + 6, value, lit and 12 or 5)
end

-- the pedal's top panel at a glance: the wet channel on the left, MIX and CLOCK in
-- the middle (E3 and E2 play them here), the micro-looper on the right; the footer
-- shows what the looper hears
local function draw_home(v)
  header(v, nil, nil, 'temper')
  local m = v.wet_mode
  local wet_on, loop_on = v.on('tm_wet_on'), v.on('tm_loop_on')
  local cols = {6, 49, 92}
  local function title(x, s, lit) text(x - 5, 15, s, lit and 12 or 4) end
  title(cols[1], v.on('tm_freeze') and 'FROZEN' or v.D.WET_MODES[m], wet_on)
  title(cols[2], v.D.ROUTINGS[v.get('tm_routing')], v.alt or (wet_on and loop_on))
  title(cols[3], v.on('tm_dub') and 'OVERDUB' or v.D.LOOP_MODES[v.get('tm_loop_mode')], loop_on)

  -- wet: TIME and MODIFY, named for the mode
  local tsec = v.D.seconds(v.wet.timeFrames, v.rate)
  local t_lbl, m_lbl, m_val
  if m == 1 then t_lbl, m_lbl, m_val = 'SIZE', 'SMEAR', pct(v.eff('tm_wet_modify'))
  elseif m == 2 then t_lbl, m_lbl, m_val = 'TIME', 'FDBK', v.wet.fb >= 1 and 'inf' or pct(v.wet.fb)
  else
    t_lbl, m_lbl, m_val = 'WIN', 'SPEED', slip_label(v)
    if m_val == 'neutral' then m_val = '0st' end
  end
  local dim = v.focus ~= nil
  panel_knob(cols[1], 24, v.eff('tm_wet_time'), t_lbl, fmt_sec(tsec), dim and hi(v, 'tm_wet_time'))
  panel_knob(cols[1], 43, v.eff('tm_wet_modify'), m_lbl, m_val, dim and hi(v, 'tm_wet_modify'))

  -- middle: what E3 and E2 play on this page, drawn bright. Held K1: what K1 + E1/E2/E3
  -- play (routing, in the title; balance; the loop's half length), as on the CLOCK page
  if v.alt then
    panel_knob(cols[2], 24, v.get('tm_balance'), 'BAL',
      (v.str('tm_balance'):gsub('loop ', 'L'):gsub('wet ', 'W')), hi(v, 'tm_balance'))
    panel_knob(cols[2], 43, v.on('tm_loop_half') and 0.5 or 1, 'LOOP',
      v.on('tm_loop_half') and 'half' or 'full', hi(v, 'tm_loop_half'))
  else
    panel_knob(cols[2], 24, v.eff('tm_mix'), 'MIX', v.mix_note or pct(v.eff('tm_mix')), hi(v, 'tm_mix'))
    panel_knob(cols[2], 43, v.eff('tm_clock'), 'CLOCK', khz_short(v), hi(v, 'tm_clock'))
  end

  -- loop: LENGTH and MODIFY, named for the mode
  local l1, v1, l2, v2 = loop_labels(v)
  panel_knob(cols[3], 24, v.eff('tm_loop_length'), l1, v1, dim and hi(v, 'tm_loop_length'))
  panel_knob(cols[3], 43, v.eff('tm_loop_modify'), l2, v2, dim and hi(v, 'tm_loop_modify'))
end

------------------------------------------------------------------ splash

-- the start-up splash: the clock climbs its steps from 2 to 64 kHz while the name
-- comes up to full brightness, then the tagline. p: 0..1 through the splash
local function draw_splash(v, p)
  local steps = v.D.CLOCK_STEPS
  local n = #steps
  local climb = 0.75 -- the part of the splash the climb takes
  local k = math.min(n, math.floor(p / climb * n) + 1) -- steps lit
  local bw, gap = 6, 2
  local x0 = math.floor((128 - (n * (bw + gap) - gap)) / 2)
  for i = 1, n do
    local h = math.floor(3 + (i - 1) * 1.5)
    rect(x0 + (i - 1) * (bw + gap), 62 - h, bw, h, i <= k and (i == k and p < climb and 15 or 9) or 2, true)
  end
  screen.font_size(16)
  text_mid(64, 22, 'temper', 2 + math.floor(13 * (k - 1) / (n - 1)))
  screen.font_size(8)
  if p < climb then
    text_mid(64, 36, steps[k] .. ' kHz', 6)
  else
    text_mid(64, 36, 'two-channel texture machine', 6)
  end
end

------------------------------------------------------------------ dispatch

local PAGES = {
  HOME = draw_home,
  WET = draw_wet,
  LOOP = draw_loop,
  CLOCK = draw_clock,
  RAMP = draw_ramp,
  HIDDEN = function(v) draw_list(v, v.hidden, v.sel.HIDDEN, 'options') end,
  DIPS = draw_dips,
  SOURCE = draw_source,
}

function S.draw(v)
  screen.aa(0)
  screen.line_width(1)
  screen.font_face(1)
  screen.font_size(8)
  if v.splash then return draw_splash(v, v.splash) end
  PAGES[v.pages[v.page]](v)
  footer(v)
end

return S
