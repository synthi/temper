-- SYSTEM > MODS > TEMPER: the fx mod effect's panel (lib/mod.lua), drawn with the script's own
-- pages (lib/screens.lua): WET, LOOP, CLOCK, RAMP, HIDDEN and DIPS.
--
-- E2 walks through every control, page by page; E3 changes the selected one. K3 is the
-- footswitch of the page's channel: on WET tap = wet on/off, hold = freeze; on LOOP tap =
-- play/listen, hold = overdub (LATCH makes holds toggle). On DIPS, K3 flips the switch.
-- K2 goes back. (E1 belongs to the system menu.) It edits the real fx_temper_* params, so
-- PSETs and PMAP stay in step.
--
-- Live: while the page is open it switches the effect's telemetry on (menu.telemetry, set by
-- lib/mod.lua), and SuperCollider sends /fx_temper/tele 30 times a second: playhead, env gate,
-- levels, the ramp and the clock. Each message updates the meters and redraws the page. osc.event
-- belongs to the script, so the page chains it while open and puts it back on close.
-- Still: with the slot at none, or no readings arriving, the page draws the params alone.

local mods = require 'core/mods'
local D = require(mods.this_name .. '/lib/dsp')
local Screens = require(mods.this_name .. '/lib/screens')

local PAGES = { 'WET', 'LOOP', 'CLOCK', 'RAMP', 'HIDDEN', 'DIPS' }
local HOLD_TIME = 0.35
local HIST_SIZE = 2400
local WAVE_COLS = 84
local STALE = 0.5 -- seconds without readings before the page stops trusting them

-- the controls E2 walks through: page, the script's id for screens.lua, and whether it's
-- drawn on the page's alt layer. 'slot' is the fx mod's slot.
local ITEMS = {
  { page = 1, id = 'tm_wet_mode' },
  { page = 1, id = 'tm_wet_time' },
  { page = 1, id = 'tm_wet_modify' },
  { page = 1, id = 'tm_tone', alt = true },
  { page = 1, id = 'tm_width', alt = true },
  { page = 2, id = 'tm_loop_mode' },
  { page = 2, id = 'tm_loop_length' },
  { page = 2, id = 'tm_loop_modify' },
  { page = 2, id = 'tm_fade', alt = true },
  { page = 2, id = 'tm_direct', alt = true },
  { page = 3, id = 'slot' },
  { page = 3, id = 'tm_clock' },
  { page = 3, id = 'tm_mix' },
  { page = 3, id = 'tm_routing', alt = true },
  { page = 3, id = 'tm_balance', alt = true },
  { page = 3, id = 'tm_loop_half', alt = true },
  { page = 4, id = 'tm_ramp_period' },
  { page = 4, id = 'tm_ramp_wave' },
  { page = 4, id = 'tm_bounce', alt = true },
  { page = 4, id = 'tm_sweep', alt = true },
}

-- the HIDDEN page's list
local HIDDEN = {
  { id = 'tm_tone', name = 'tone' },
  { id = 'tm_width', name = 'stereo width' },
  { id = 'tm_balance', name = 'level balance' },
  { id = 'tm_direct', name = 'direct micro-loop' },
  { id = 'tm_fade', name = 'fade' },
  { id = 'tm_loop_half', name = 'loop length' },
  { id = 'tm_ramp_wave', name = 'ramp waveform' },
  { id = 'tm_spread_solo', name = 'spread solo' },
  { id = 'tm_sync', name = 'sync' },
}

-- the DIPS page: the script's switches, less DRY KILL (the fx mod's dry/wet does that) and
-- the MIX ramp target (MIX is the fx mod's)
local DIPS = {
  { id = 'tm_rt_time', name = 'TIME', desc = 'ramp the wet TIME knob' },
  { id = 'tm_rt_wmod', name = 'MODIFY (wet)', desc = 'ramp the wet MODIFY knob' },
  { id = 'tm_rt_clock', name = 'CLOCK', desc = 'ramp the CLOCK knob' },
  { id = 'tm_rt_lmod', name = 'MODIFY (loop)', desc = 'ramp the loop MODIFY knob' },
  { id = 'tm_rt_length', name = 'LENGTH', desc = 'ramp the LENGTH knob' },
  { id = 'tm_bounce', name = 'BOUNCE', desc = 'on: loop  off: ramp once' },
  { id = 'tm_sweep', name = 'SWEEP', desc = 'up: knob=min  down: knob=max' },
  { id = 'tm_miso', name = 'MISO', desc = 'mono in, stereo out' },
  { id = 'tm_spread', name = 'SPREAD', desc = 'stereo processing per mode' },
  { id = 'tm_latch', name = 'LATCH', desc = 'K3 holds (freeze/dub) latch' },
  { id = 'tm_nodub', name = 'NO DUB', desc = 'overdub replaces the loop' },
  { id = 'tm_trails', name = 'TRAILS', desc = 'wet fades out after bypass' },
  { id = 'tm_smooth', name = 'SMOOTH', desc = 'clock sweeps without steps' },
  { id = 'tm_classic', name = 'CLASSIC', desc = 'mk1 flaws: noise, wear' },
}

local RAMP_TARGETS = {
  { sw = 'tm_rt_time', id = 'tm_wet_time', short = 'TIM' },
  { sw = 'tm_rt_wmod', id = 'tm_wet_modify', short = 'WMD' },
  { sw = 'tm_rt_clock', id = 'tm_clock', short = 'CLK' },
  { sw = 'tm_rt_lmod', id = 'tm_loop_modify', short = 'LMD' },
  { sw = 'tm_rt_length', id = 'tm_loop_length', short = 'LEN' },
}

for _, d in ipairs(HIDDEN) do table.insert(ITEMS, { page = 5, id = d.id, list = 'HIDDEN' }) end
for _, d in ipairs(DIPS) do table.insert(ITEMS, { page = 6, id = d.id, list = 'DIPS' }) end

-- unavailable: nil when the effect can run, else the reason, shown instead of the panel
return function(unavailable)
  local sel = 2 -- WET TIME
  local open = false
  local last_tele = nil
  local menu = {}
  menu.telemetry = function() end -- replaced by lib/mod.lua once the fx framework is known

  local st = {
    meters = { pos = 0, gate = 0, ring = 0, inp = 0, wet = 0, loop = 0, listen = 0 },
    ramp = { phase = 0, value = 1 },
    rate = nil, -- the synth's (ramped) rate, while readings arrive
    hist = {}, hist_n = 0, wave = {}, engaged = false,
    keys = {},
  }

  -- param ids: the script's tm_<x> is fx_temper_<x>; MIX is the slot's dry/wet, named
  -- differently by v1 frameworks (our add_slot) and the vehka/fx rack
  local function pid(id)
    if id == 'tm_mix' then
      return params.lookup['fx_temper_mix'] and 'fx_temper_mix' or 'fx_temper_slot_drywet'
    elseif id == 'slot' then
      return 'fx_temper_slot'
    end
    return 'fx_temper_' .. id:sub(4)
  end

  local function ready()
    return unavailable == nil and params.lookup['fx_temper_slot'] ~= nil and params.lookup[pid('tm_mix')] ~= nil
  end
  local function live() return last_tele ~= nil and (util.time() - last_tele) < STALE end
  local function get(id) return params:get(pid(id)) end
  local function on(id) return get(id) == 1 end
  local function slot_on() return params:get('fx_temper_slot') ~= 1 end
  local function is_insert() return params:get('fx_temper_slot') == 4 end

  local function str(id)
    local s = params:string(pid(id))
    if type(s) ~= 'string' then -- binaries have no formatter
      local words = id == 'tm_loop_half' and { 'full', 'half' } or { 'off', 'on' }
      s = words[get(id) + 1] or tostring(s)
    end
    return s
  end

  local function bounce() return on('tm_bounce') end

  -- the modulated knob value, from the synth's ramp while readings arrive
  local function eff(id)
    if live() then
      for _, t in ipairs(RAMP_TARGETS) do
        if t.id == id and on(t.sw) then
          return D.ramp_value(get(id), st.ramp.value, get('tm_sweep'), bounce())
        end
      end
    end
    return get(id)
  end

  local function rate()
    if live() and st.rate then return st.rate end
    return D.rate(D.clock_khz(eff('tm_clock'), on('tm_smooth')))
  end

  local function loop_len()
    return D.loop_len { sync = get('tm_sync'), time = eff('tm_wet_time'), half = on('tm_loop_half') }
  end

  local function engaged() return on('tm_loop_on') or on('tm_dub') end

  -- the newest loop_len virtual frames of what the bypassed looper heard (as the script)
  local function history_wave(len)
    local cols = {}
    for i = 1, WAVE_COLS do cols[i] = 0 end
    local back, i, count = 0, st.hist_n, 0
    while count < HIST_SIZE and i > 0 do
      local e = st.hist[((i - 1) % HIST_SIZE) + 1]
      if not e then break end
      back = back + e[2]
      local rel = len - back
      if rel < 0 then break end
      local c = math.floor(rel / len * WAVE_COLS) + 1
      if c >= 1 and c <= WAVE_COLS and e[1] > cols[c] then cols[c] = e[1] end
      i = i - 1
      count = count + 1
    end
    return cols
  end

  local function view()
    local item = ITEMS[sel]
    local r, len = rate(), loop_len()
    local wet_mode = get('tm_wet_mode')
    local list_sel = { HIDDEN = 1, DIPS = 1 }
    if item.list then
      local list = item.list == 'HIDDEN' and HIDDEN or DIPS
      for i, d in ipairs(list) do if d.id == item.id then list_sel[item.list] = i end end
    end
    local mix_note
    if not is_insert() then mix_note = slot_on() and 'send' or '-' end
    return {
      page = item.page,
      pages = PAGES,
      alt = item.alt or false,
      focus = item.id,
      slot = slot_on() and params:string('fx_temper_slot') or 'no slot',
      mix_note = mix_note,
      time = util.time(),
      meters = st.meters,
      D = D,
      eff = eff,
      on = on,
      get = get,
      str = str,
      rate = r,
      khz = r * D.TOP_KHZ,
      loop_len = len,
      loop_sec = D.seconds(len, r),
      wet_mode = wet_mode,
      wet = D.wet_values { mode = wet_mode, time = eff('tm_wet_time'), modify = eff('tm_wet_modify'),
        sync = get('tm_sync'), loop_len = len },
      loop = D.loop_values { mode = get('tm_loop_mode'), length = eff('tm_loop_length'),
        modify = eff('tm_loop_modify'), loop_len = len, rate = r, classic = on('tm_classic'),
        fade = get('tm_fade'), nodub = on('tm_nodub') },
      wave = engaged() and st.wave or history_wave(len),
      wave_cols = WAVE_COLS,
      ramp = { phase = st.ramp.phase, oneshot = st.ramp.phase, value = live() and st.ramp.value or 1 },
      ramp_targets = RAMP_TARGETS,
      dips = DIPS,
      dip_split = 7,
      hidden = HIDDEN,
      sel = list_sel,
    }
  end

  -- readings from SC, via osc.event while the page is open
  local function on_tele(a)
    local m = st.meters
    m.pos, m.gate, m.ring = tonumber(a[1]) or 0, tonumber(a[2]) or 0, tonumber(a[3]) or 0
    m.inp, m.wet, m.loop, m.listen = tonumber(a[4]) or 0, tonumber(a[5]) or 0, tonumber(a[6]) or 0, tonumber(a[7]) or 0
    st.ramp.phase, st.ramp.value = tonumber(a[8]) or 0, tonumber(a[9]) or 1
    st.rate = tonumber(a[10]) or st.rate
    last_tele = util.time()
    local eng = engaged()
    if eng and not st.engaged then
      st.wave = history_wave(loop_len()) -- the loop holds exactly this
    elseif not eng then
      st.hist_n = st.hist_n + 1
      st.hist[((st.hist_n - 1) % HIST_SIZE) + 1] = { m.listen, rate() * D.SR / 30 }
    end
    if eng and on('tm_dub') then
      local c = util.clamp(math.floor(m.pos * WAVE_COLS) + 1, 1, WAVE_COLS)
      local keep = on('tm_nodub') and 0 or D.fade_fb(get('tm_fade'))
      st.wave[c] = math.max((st.wave[c] or 0) * keep, m.inp)
    end
    st.engaged = eng
  end

  local function on_reading(args)
    if open and ready() then
      on_tele(args)
      mods.menu.redraw()
    end
  end
  -- osc.event is one slot that belongs to the script: chain what is there, and look again on
  -- every input in case a script was started meanwhile. Each time we chain, it's a new handler
  -- with its own link to the one before: if something hooks in on top of ours, the old one stays
  -- in the chain and still passes the script's messages on.
  local handler, previous
  local function listen()
    if handler and osc.event == handler then return end
    local below = osc.event
    handler = function(path, args, from)
      if path == '/fx_temper/tele' then
        on_reading(args)
      elseif below then
        below(path, args, from)
      end
    end
    previous = below
    osc.event = handler
  end
  local function unlisten()
    if handler and osc.event == handler then osc.event = previous end
    handler, previous = nil, nil
  end

  local function message(lines)
    screen.level(15)
    screen.move(64, 12)
    screen.text_center('TEMPER')
    screen.level(5)
    for i, l in ipairs(lines) do
      screen.move(64, 26 + i * 10)
      screen.text_center(l)
    end
  end

  ------------------------------------------------------------------ editing

  local function set(id, v) params:set(pid(id), v) end
  local function toggle(id) set(id, 1 - get(id)) end

  local function change(item, d)
    local id = item.id
    if id == 'slot' then
      local was_off = not slot_on()
      params:delta('fx_temper_slot', d)
      -- a slot that just came on needs telemetry again (it's a new synth on v1 frameworks)
      if was_off and slot_on() then menu.telemetry(true) end
    elseif id == 'tm_clock' and not on('tm_smooth') then
      local n = #D.CLOCK_STEPS - 1
      local i = math.floor(get('tm_clock') * n + 0.5) + d
      set('tm_clock', util.clamp(i, 0, n) / n)
    elseif id == 'tm_sweep' then
      set(id, d > 0 and 2 or 1)
    elseif params:t(pid(id)) == params.tBINARY then
      set(id, d > 0 and 1 or 0)
    else
      params:delta(pid(id), d)
    end
  end

  -- K3: the page's footswitch, as the script's K2 (wet) and K3 (loop)
  local FOOT = {
    [1] = { tap = 'tm_wet_on', hold = 'tm_freeze' },
    [2] = { tap = 'tm_loop_on', hold = 'tm_dub' },
  }
  local function tap(f)
    toggle(f.tap)
    -- the script's actions: a frozen channel is on; overdub stops with the loop
    if f.tap == 'tm_wet_on' and not on('tm_wet_on') and on('tm_freeze') then set('tm_freeze', 0) end
    if f.tap == 'tm_loop_on' and not on('tm_loop_on') and on('tm_dub') then set('tm_dub', 0) end
  end
  local function hold_start(f)
    if on('tm_latch') then toggle(f.hold) else set(f.hold, 1) end
    if on(f.hold) then set(f.tap, 1) end
  end
  local function hold_end(f)
    if not on('tm_latch') then set(f.hold, 0) end
  end

  ------------------------------------------------------------------ the menu

  function menu.init()
    open = true
    last_tele = nil
    st.engaged = ready() and engaged() or false
    listen()
    menu.telemetry(true)
    -- nothing plays until the effect is in a slot: start there
    if ready() and not slot_on() then
      for i, it in ipairs(ITEMS) do if it.id == 'slot' then sel = i end end
    end
  end

  function menu.deinit()
    open = false
    menu.telemetry(false)
    unlisten()
    for _, k in pairs(st.keys) do if k.clock then clock.cancel(k.clock) end end
    st.keys = {}
  end

  function menu.key(n, z)
    if n == 2 then
      if z == 1 then mods.menu.exit() end
      return
    end
    if n ~= 3 or not ready() then return end
    local item = ITEMS[sel]
    if item.list == 'DIPS' then
      if z == 1 then
        if item.id == 'tm_sweep' then set(item.id, 3 - get(item.id)) else toggle(item.id) end
      end
      mods.menu.redraw()
      return
    end
    local f = FOOT[item.page]
    if not f then return end
    local k = st.keys[3] or {}
    st.keys[3] = k
    if z == 1 then
      k.held = false
      k.clock = clock.run(function()
        clock.sleep(HOLD_TIME)
        k.clock = nil
        k.held = true
        hold_start(f)
        mods.menu.redraw()
      end)
    else
      if k.clock then clock.cancel(k.clock); k.clock = nil end
      if k.held then hold_end(f) else tap(f) end
      k.held = false
    end
    mods.menu.redraw()
  end

  function menu.enc(n, d)
    if not ready() then return end
    listen()
    if n == 2 then
      sel = util.clamp(sel + d, 1, #ITEMS)
    elseif n == 3 then
      change(ITEMS[sel], d)
    end
    mods.menu.redraw()
  end

  function menu.redraw()
    screen.clear()
    if unavailable then
      message(unavailable)
    elseif not ready() then
      message({ 'no script running:', 'load one to use the effect' })
    else
      Screens.draw(view())
    end
    screen.update()
  end

  return menu
end
