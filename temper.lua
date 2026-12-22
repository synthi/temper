-- temper
-- two-channel texture machine
--
-- wet effects + an always-listening
-- micro-looper, bound by one CLOCK
--
-- v0.1.0
--
-- E1: page   E2/E3: edit
-- hold K1 + E1/E2/E3: alt controls
-- K2 wet:  tap on/off, hold freeze
-- K3 loop: tap play/listen, hold dub
-- a MIDI footswitch can do K2/K3:
-- PARAMS > midi footswitches

engine.name = 'Temper'

local D = include('lib/dsp')
local Screens = include('lib/screens')
local fileselect = require 'fileselect'

local PAGES = {'HOME', 'WET', 'LOOP', 'CLOCK', 'RAMP', 'HIDDEN', 'DIPS', 'SOURCE'}
local HOLD_TIME = 0.35
-- the ramp's period in beats of the norns clock, when it follows the clock
local RAMP_BEATS = {0.25, 0.5, 1, 2, 4, 8, 16, 32}
local RAMP_BEAT_NAMES = {'1/4 beat', '1/2 beat', '1 beat', '2 beats', '4 beats', '8 beats', '16 beats', '32 beats'}
local HIST_SIZE = 2400   -- ~80 s of listen-amplitude history at 30 Hz
local WAVE_COLS = 84

-- ramp target dip switches -> the knob they move
local RAMP_TARGETS = {
  {sw = 'tm_rt_time', id = 'tm_wet_time', short = 'TIM'},
  {sw = 'tm_rt_wmod', id = 'tm_wet_modify', short = 'WMD'},
  {sw = 'tm_rt_clock', id = 'tm_clock', short = 'CLK'},
  {sw = 'tm_rt_lmod', id = 'tm_loop_modify', short = 'LMD'},
  {sw = 'tm_rt_length', id = 'tm_loop_length', short = 'LEN'},
  {sw = 'tm_rt_mix', id = 'tm_mix', short = 'MIX'},
}

-- the 16 dip switches, as on the DIPS page (left bank: ramping, right: customize)
local DIPS = {
  {id = 'tm_rt_time', name = 'TIME', desc = 'ramp the wet TIME knob'},
  {id = 'tm_rt_wmod', name = 'MODIFY (wet)', desc = 'ramp the wet MODIFY knob'},
  {id = 'tm_rt_clock', name = 'CLOCK', desc = 'ramp the CLOCK knob'},
  {id = 'tm_rt_lmod', name = 'MODIFY (loop)', desc = 'ramp the loop MODIFY knob'},
  {id = 'tm_rt_length', name = 'LENGTH', desc = 'ramp the LENGTH knob'},
  {id = 'tm_rt_mix', name = 'MIX', desc = 'ramp the MIX knob'},
  {id = 'tm_bounce', name = 'BOUNCE', desc = 'on: loop  off: ramp once'},
  {id = 'tm_sweep', name = 'SWEEP', desc = 'up: knob=min  down: knob=max'},
  {id = 'tm_miso', name = 'MISO', desc = 'mono in, stereo out'},
  {id = 'tm_spread', name = 'SPREAD', desc = 'stereo processing per mode'},
  {id = 'tm_latch', name = 'LATCH', desc = 'holds (freeze/dub) latch'},
  {id = 'tm_nodub', name = 'NO DUB', desc = 'overdub replaces the loop'},
  {id = 'tm_trails', name = 'TRAILS', desc = 'wet fades out after bypass'},
  {id = 'tm_drykill', name = 'DRY KILL', desc = 'remove the clean signal'},
  {id = 'tm_smooth', name = 'SMOOTH', desc = 'clock sweeps without steps'},
  {id = 'tm_classic', name = 'CLASSIC', desc = 'mk1 flaws: noise, wear'},
}

local HIDDEN = {
  {id = 'tm_tone', name = 'tone'},
  {id = 'tm_width', name = 'stereo width'},
  {id = 'tm_balance', name = 'level balance'},
  {id = 'tm_direct', name = 'direct micro-loop'},
  {id = 'tm_fade', name = 'fade'},
  {id = 'tm_loop_half', name = 'loop length'},
  {id = 'tm_ramp_wave', name = 'ramp waveform'},
  {id = 'tm_spread_solo', name = 'spread solo'},
  {id = 'tm_sync', name = 'sync'},
}

local SOURCE = {
  {id = 'tm_src', name = 'input'},
  {id = 'tm_jack_level', name = 'jack level'},
  {id = 'tm_file', name = 'file'},
  {id = 'tm_file_level', name = 'file level'},
  {id = 'tm_file_play', name = 'file play'},
  {id = 'tm_file_restart', name = 'restart file'},
}

local state = {
  page = 1,
  alt = false,
  sel = {HIDDEN = 1, DIPS = 1, SOURCE = 1},
  meters = {pos = 0, gate = 0, ring = 0, inp = 0, wet = 0, loop = 0, listen = 0},
  hist = {},         -- ring of {amp, frames}: what the bypassed looper heard
  hist_n = 0,
  wave = {},         -- loop waveform columns, captured when the loop engages
  ramp = {phase = 0, rnd = {0.5, 0.5}, oneshot = nil, value = 1},
  mods = {},         -- ramp-modulated knob values by param id
  keys = {[2] = {}, [3] = {}},
  file_name = nil,
  ready = false,
  restoring = false, -- saved settings are being applied (not a choice made by hand)
  splash = nil,      -- time the splash started; nil once it's over
  browsing = false,  -- the file browser is open (temper must not draw)
  time = 0,
}

local sent = {}      -- last value sent per engine control, to skip redundant OSC
local screen_dirty = true
local ui_clock
local SPLASH_TIME = 1.3 -- seconds: the clock climbs 2 -> 64 kHz, then the home page
local polls = {}
local last_draw_error

------------------------------------------------------------------ helpers

local function on(id) return params:get(id) == 1 end

-- effective knob value: the ramp's modulated value, or the param itself
local function eff(id) return state.mods[id] or params:get(id) end

local function cur_rate()
  return D.rate(D.clock_khz(eff('tm_clock'), on('tm_smooth')))
end

local function cur_loop_len()
  return D.loop_len{
    sync = params:get('tm_sync'), time = eff('tm_wet_time'), half = on('tm_loop_half'),
  }
end

-- binary params have no string formatter: show them as words
local BINARY_WORDS = {tm_loop_half = {'full', 'half'}}
local function param_str(id)
  local s = params:string(id)
  if type(s) ~= 'string' then
    local words = BINARY_WORDS[id] or {'off', 'on'}
    s = words[params:get(id) + 1] or tostring(s)
  end
  return s
end

-- encoders set binary params by direction (a plain delta toggles on every detent)
local function delta(id, d)
  if params:t(id) == params.tBINARY then
    params:set(id, d > 0 and 1 or 0)
  else
    params:delta(id, d)
  end
end

local function send(cmd, key, value)
  local k = cmd .. '.' .. key
  if sent[k] ~= value then
    sent[k] = value
    engine[cmd](key, value)
  end
end

------------------------------------------------------------------ engine sync

-- recompute every derived engine value and send what changed
local function apply()
  if not state.ready then return end
  local rate = cur_rate()
  local loop_len = cur_loop_len()
  local classic = on('tm_classic')

  send('all', 'rate', rate)
  send('all', 'classic', classic and 1 or 0)
  send('all', 'width', params:get('tm_width'))

  local wet_spread, loop_spread = D.spread_flags(on('tm_spread'), params:get('tm_spread_solo'))
  send('wet', 'wetSpread', wet_spread)
  send('loop', 'loopSpread', loop_spread)

  -- wet channel
  local w = D.wet_values{
    mode = params:get('tm_wet_mode'),
    time = eff('tm_wet_time'),
    modify = eff('tm_wet_modify'),
    sync = params:get('tm_sync'),
    loop_len = loop_len,
  }
  for k, v in pairs(w) do send('wet', k, v) end
  send('wet', 'toneHz', D.tone_hz(params:get('tm_tone')))
  send('wet', 'trails', on('tm_trails') and 1 or 0)
  send('wet', 'active', on('tm_wet_on') and 1 or 0)
  send('wet', 'freeze', on('tm_freeze') and 1 or 0)

  -- micro-looper
  local l = D.loop_values{
    mode = params:get('tm_loop_mode'),
    length = eff('tm_loop_length'),
    modify = eff('tm_loop_modify'),
    loop_len = loop_len,
    rate = rate,
    classic = classic,
    fade = params:get('tm_fade'),
    nodub = on('tm_nodub'),
  }
  for k, v in pairs(l) do send('loop', k, v) end
  send('loop', 'engaged', on('tm_loop_on') and 1 or 0)
  send('loop', 'dub', on('tm_dub') and 1 or 0)

  -- routing and levels
  local g = D.gains{
    mix = eff('tm_mix'),
    balance = params:get('tm_balance'),
    direct = params:get('tm_direct'),
    wet_on = on('tm_wet_on'),
    loop_on = on('tm_loop_on'),
    routing = params:get('tm_routing'),
    drykill = on('tm_drykill'),
  }
  send('wet', 'inGain', g.wet_in)
  send('wet', 'loopGain', g.wet_loop)
  send('mix', 'dryGain', g.dryGain)
  send('mix', 'wetGain', g.wetGain)
  send('mix', 'loopGain', g.loopGain)
  send('mix', 'listenDry', g.listenDry)
  send('mix', 'listenWet', g.listenWet)
  send('mix', 'hiss', D.hiss(rate, classic))

  -- sources
  local src = params:get('tm_src') -- 1 jack, 2 file, 3 both
  send('src', 'jack', src ~= 2 and params:get('tm_jack_level') or 0)
  send('src', 'miso', on('tm_miso') and 1 or 0)
  send('file', 'level', src ~= 1 and params:get('tm_file_level') or 0)
  send('file', 'play', on('tm_file_play') and 1 or 0)

  screen_dirty = true
end

------------------------------------------------------------------ loop waveform

-- build waveform columns from the listen history: the newest `len` virtual
-- frames, i.e. exactly what the looper holds
local function history_wave(len)
  local cols = {}
  for i = 1, WAVE_COLS do cols[i] = 0 end
  local back = 0
  local i = state.hist_n
  local count = 0
  while count < HIST_SIZE and i > 0 do
    local e = state.hist[((i - 1) % HIST_SIZE) + 1]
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

local function capture_wave()
  state.wave = history_wave(cur_loop_len())
end

------------------------------------------------------------------ ramping

local function pedal_was_off()
  return not on('tm_wet_on') and not on('tm_loop_on')
end

-- seconds per ramp cycle: the period param, or beats of the norns clock
local function ramp_period()
  if params:get('tm_ramp_sync') == 2 then
    return RAMP_BEATS[params:get('tm_ramp_beats')] * clock.get_beat_sec()
  end
  return params:get('tm_ramp_period')
end

local function ramp_tick(dt)
  local any = false
  for _, t in ipairs(RAMP_TARGETS) do
    if on(t.sw) then any = true end
  end
  if not any then
    if next(state.mods) then
      state.mods = {}
      apply()
    end
    return
  end
  local r = state.ramp
  local bounce = on('tm_bounce')
  local period = ramp_period()
  local v
  if bounce then
    local ph
    if params:get('tm_ramp_sync') == 2 then
      -- locked to the clock's beats, so the cycle lands on the bar like the clock's other users
      local beats = RAMP_BEATS[params:get('tm_ramp_beats')]
      ph = (clock.get_beats() % beats) / beats
    else
      ph = r.phase + dt / period
    end
    if ph >= 1 or ph < r.phase - 0.5 then r.rnd = {r.rnd[2], math.random()} end
    r.phase = ph % 1
    v = D.wave(params:get('tm_ramp_wave'), r.phase, r.rnd)
  elseif r.oneshot then
    r.oneshot = math.min(1, r.oneshot + dt / period)
    v = r.oneshot
    if v >= 1 then r.oneshot = nil end
  else
    v = 1
  end
  r.value = v
  local sweep = params:get('tm_sweep') -- 1 bottom (knob = max), 2 top (knob = min)
  for _, t in ipairs(RAMP_TARGETS) do
    if on(t.sw) then
      state.mods[t.id] = D.ramp_value(params:get(t.id), v, sweep, bounce)
    else
      state.mods[t.id] = nil
    end
  end
  apply()
end

------------------------------------------------------------------ footswitches (K2/K3, MIDI)

local function toggle(id) params:set(id, 1 - params:get(id)) end

local function tap(n)
  local was_off = pedal_was_off()
  if n == 2 then toggle('tm_wet_on') else toggle('tm_loop_on') end
  if was_off and not pedal_was_off() and not on('tm_bounce') then
    state.ramp.oneshot = 0
  end
end

local function hold_start(n)
  local id = n == 2 and 'tm_freeze' or 'tm_dub'
  if on('tm_latch') then toggle(id) else params:set(id, 1) end
end

local function hold_end(n)
  if not on('tm_latch') then
    params:set(n == 2 and 'tm_freeze' or 'tm_dub', 0)
  end
end

-- a footswitch (n = 2 wet, 3 loop) goes down / up: K2/K3 and the MIDI footswitches
-- share this, so a pedal taps, holds and latches exactly like the keys. A repeated
-- "down" (controllers that resend CC 127) is ignored until the switch comes up
local function press(n)
  local k = state.keys[n]
  if k.down then return end
  k.down, k.held = true, false
  k.clock = clock.run(function()
    clock.sleep(HOLD_TIME)
    k.clock = nil
    k.held = true
    hold_start(n)
  end)
  screen_dirty = true
end

local function release(n)
  local k = state.keys[n]
  if not k.down then return end
  k.down = false
  if k.clock then
    clock.cancel(k.clock)
    k.clock = nil
  end
  if k.held then hold_end(n) else tap(n) end
  k.held = false
  screen_dirty = true
end

-- MIDI: a footswitch is a CC (>= 64 pressed) or a note (on pressed, off released),
-- stored as one number: 0 off, 1..128 CC 0..127, 129..256 note 0..127
local musicutil = require 'musicutil'
local midi_dev

local function midi_port_name(i)
  local p = midi.vports and midi.vports[i]
  return (p and p.name) or 'none'
end

local function midi_ctl_name(code)
  if code <= 0 then return 'off' end
  if code <= 128 then return 'cc ' .. (code - 1) end
  return 'note ' .. musicutil.note_num_to_name(code - 129, true)
end

local function on_midi(data)
  local msg = midi.to_msg(data)
  local ch = params:get('tm_midi_ch')
  if ch > 1 and msg.ch ~= ch - 1 then return end
  local code, down
  if msg.type == 'cc' then code, down = msg.cc + 1, msg.val >= 64
  elseif msg.type == 'note_on' then code, down = msg.note + 129, msg.vel > 0
  elseif msg.type == 'note_off' then code, down = msg.note + 129, false
  else return end
  local learn = params:get('tm_midi_learn')
  if learn > 1 then
    if down then
      params:set(learn == 2 and 'tm_midi_wet' or 'tm_midi_loop', code)
      params:set('tm_midi_learn', 1)
    end
    return
  end
  for n, id in pairs({[2] = 'tm_midi_wet', [3] = 'tm_midi_loop'}) do
    if params:get(id) == code then
      if down then press(n) else release(n) end
    end
  end
end

local function midi_connect(i)
  if midi_dev then midi_dev.event = nil end
  midi_dev = midi.connect(i)
  if midi_dev then midi_dev.event = on_midi end
end

local function midi_disconnect()
  if midi_dev then midi_dev.event = nil; midi_dev = nil end
end

------------------------------------------------------------------ params

local function pct(p) return string.format('%d%%', math.floor(p:get() * 100 + 0.5)) end

local function add_knob(id, name, default, formatter)
  params:add_control(id, name, controlspec.new(0, 1, 'lin', 0, default, '', 0.01), formatter or pct)
  params:set_action(id, apply)
end

-- dip switches and footswitch states: binary toggles (0/1), mappable via PMAP
local function add_toggle(id, name, default, action)
  params:add_binary(id, name, 'toggle', default or 0)
  params:set_action(id, action or apply)
end

local function add_params()
  params:add_separator('tm_sep', 'TEMPER')

  params:add_group('tm_main', 'main', 5)
  params:add_control('tm_clock', 'clock', controlspec.new(0, 1, 'lin', 0, 1, '', 0.01),
    function(p) return string.format('%.1f kHz', D.clock_khz(p:get(), on('tm_smooth'))) end)
  params:set_action('tm_clock', apply)
  add_knob('tm_mix', 'mix', 0.5)
  params:add_option('tm_routing', 'routing', D.ROUTINGS, 2)
  params:set_action('tm_routing', apply)
  add_toggle('tm_wet_on', 'wet channel', 0, function()
    apply()
  end)
  add_toggle('tm_loop_on', 'micro-looper', 0, function(v)
    if v == 1 then
      capture_wave()
    elseif on('tm_dub') then
      params:set('tm_dub', 0)
    end
    apply()
  end)
  params:set_save('tm_wet_on', false)
  params:set_save('tm_loop_on', false)

  params:add_group('tm_wet', 'wet channel', 4)
  params:add_option('tm_wet_mode', 'wet mode', D.WET_MODES, 2)
  params:set_action('tm_wet_mode', function(v)
    apply()
    if state.ready then engine.wet_mode(v - 1) end
  end)
  add_knob('tm_wet_time', 'time', 0.5)
  add_knob('tm_wet_modify', 'modify (wet)', 0.5)
  add_toggle('tm_freeze', 'freeze', 0, function(v)
    if v == 1 and not on('tm_wet_on') then params:set('tm_wet_on', 1) end
    apply()
  end)
  params:set_save('tm_freeze', false)

  params:add_group('tm_loopg', 'micro-looper', 5)
  params:add_option('tm_loop_mode', 'loop mode', D.LOOP_MODES, 2)
  params:set_action('tm_loop_mode', apply)
  add_knob('tm_loop_length', 'length', 1)
  add_knob('tm_loop_modify', 'modify (loop)', 0.6875)
  add_toggle('tm_dub', 'overdub', 0, function(v)
    if v == 1 and not on('tm_loop_on') then params:set('tm_loop_on', 1) end
    apply()
  end)
  params:set_save('tm_dub', false)
  params:add_trigger('tm_loop_clear', 'clear loop')
  params:set_action('tm_loop_clear', function()
    if not state.ready then return end
    engine.loop_clear()
    state.wave = {}
    state.hist = {}
    state.hist_n = 0
    screen_dirty = true
  end)

  params:add_group('tm_hidden', 'hidden options', 9)
  add_knob('tm_tone', 'tone', 1, function(p)
    return string.format('%.1f kHz', D.tone_hz(p:get()) / 1000)
  end)
  add_knob('tm_width', 'stereo width', 0.5)
  add_knob('tm_balance', 'level balance', 0.5, function(p)
    local b = p:get()
    if math.abs(b - 0.5) < 0.01 then return 'even' end
    return b < 0.5 and string.format('wet +%d', math.floor((0.5 - b) * 200 + 0.5)) or string.format('loop +%d', math.floor((b - 0.5) * 200 + 0.5))
  end)
  add_knob('tm_direct', 'direct micro-loop', 0)
  add_knob('tm_fade', 'fade', 1)
  params:add_binary('tm_loop_half', 'loop length half', 'toggle', 0)
  params:set_action('tm_loop_half', apply)
  params:add_option('tm_ramp_wave', 'ramp waveform', D.RAMP_WAVES, 1)
  params:set_action('tm_ramp_wave', function() screen_dirty = true end)
  params:add_option('tm_spread_solo', 'spread solo', {'both', 'wet only', 'loop only'}, 1)
  params:set_action('tm_spread_solo', apply)
  params:add_option('tm_sync', 'sync', {'unsynced', 'loop to wet', 'wet to loop'}, 1)
  params:set_action('tm_sync', apply)

  params:add_group('tm_ramp', 'ramping', 11)
  params:add_control('tm_ramp_period', 'ramp period',
    controlspec.new(0.1, 60, 'exp', 0, 4, 's'))
  params:set_action('tm_ramp_period', function() screen_dirty = true end)
  -- follow the norns clock (tempo from PARAMS > CLOCK, internal, MIDI, Link or crow)
  params:add_option('tm_ramp_sync', 'ramp follows', {'free', 'clock'}, 1)
  params:set_action('tm_ramp_sync', function() screen_dirty = true end)
  params:add_option('tm_ramp_beats', 'ramp beats', RAMP_BEAT_NAMES, 5)
  params:set_action('tm_ramp_beats', function() screen_dirty = true end)
  add_toggle('tm_bounce', 'bounce', 1)
  params:add_option('tm_sweep', 'sweep', {'bottom', 'top'}, 1)
  params:set_action('tm_sweep', apply)
  for _, t in ipairs(RAMP_TARGETS) do
    add_toggle(t.sw, 'ramp ' .. t.short:lower(), 0)
  end

  params:add_group('tm_dips', 'dip switches', 8)
  add_toggle('tm_miso', 'MISO (mono in)', 0)
  add_toggle('tm_spread', 'spread', 0)
  add_toggle('tm_latch', 'latch', 0)
  add_toggle('tm_nodub', 'no dub', 0)
  add_toggle('tm_trails', 'trails', 1)
  add_toggle('tm_drykill', 'dry kill', 0)
  add_toggle('tm_smooth', 'smooth clock', 0)
  add_toggle('tm_classic', 'classic', 0)

  params:add_group('tm_source', 'source', 6)
  params:add_option('tm_src', 'input', {'jack', 'file', 'jack+file'}, 1)
  params:set_action('tm_src', apply)
  params:add_control('tm_jack_level', 'jack level', controlspec.new(0, 2, 'lin', 0, 1, '', 0.01))
  params:set_action('tm_jack_level', apply)
  params:add_file('tm_file', 'file', _path.audio)
  params:set_action('tm_file', function(path)
    if not state.ready then return end
    if path == nil or path == '' or path == '-' or util.file_exists(path) == false
      or path:sub(-1) == '/' then
      state.file_name = nil
      engine.file_clear()
    else
      state.file_name = path:match('[^/]*$')
      engine.file_load(path)
      -- a file is only useful as a source: switch to it if only the jack was selected,
      -- but not on a restore, where the saved input is the player's choice
      if not state.restoring and params:get('tm_src') == 1 then params:set('tm_src', 2) end
    end
    screen_dirty = true
  end)
  params:add_control('tm_file_level', 'file level', controlspec.new(0, 2, 'lin', 0, 1, '', 0.01))
  params:set_action('tm_file_level', apply)
  add_toggle('tm_file_play', 'file play', 1)
  params:add_trigger('tm_file_restart', 'restart file')
  params:set_action('tm_file_restart', function()
    if state.ready then engine.file('t_restart', 1) end
  end)

  -- a MIDI footswitch (or any pad/key) as K2/K3. Each is off, a CC or a note:
  -- 0 off, 1..128 CC 0..127, 129..256 note 0..127. CC >= 64 / note on = pressed
  params:add_group('tm_midi', 'midi footswitches', 5)
  local names = {}
  for i = 1, 16 do names[i] = i .. ': ' .. midi_port_name(i) end
  params:add_option('tm_midi_dev', 'device', names, 1)
  params:set_action('tm_midi_dev', function(i) midi_connect(i) end)
  params:add_option('tm_midi_ch', 'channel', {'any', '1', '2', '3', '4', '5', '6', '7', '8', '9',
    '10', '11', '12', '13', '14', '15', '16'}, 1)
  for _, f in ipairs({{'tm_midi_wet', 'wet (K2)'}, {'tm_midi_loop', 'loop (K3)'}}) do
    params:add_number(f[1], f[2], 0, 256, 0, function(p) return midi_ctl_name(p:get()) end)
  end
  -- learn: the next CC or note that arrives becomes the chosen footswitch
  params:add_option('tm_midi_learn', 'learn', {'-', 'wet (K2)', 'loop (K3)'}, 1)
  params:set_save('tm_midi_learn', false)
  params:set_action('tm_midi_learn', function() screen_dirty = true end)

  -- the last settings come back on the next start (saved on exit; footswitches excluded)
  params:add_option('tm_startup', 'on start', {'last settings', 'defaults'}, 1)
  params:set_save('tm_startup', false) -- a policy, not a sound: PSETs don't carry it
  params:add_option('tm_splash', 'splash', {'on', 'off'}, 1)
  params:set_save('tm_splash', false)
end

------------------------------------------------------------------ encoders

local function step_clock(d)
  if on('tm_smooth') then
    params:delta('tm_clock', d)
  else
    local n = #D.CLOCK_STEPS - 1
    local i = math.floor(params:get('tm_clock') * n + 0.5) + d
    params:set('tm_clock', util.clamp(i, 0, n) / n)
  end
end

local function list_enc(page, items, n, d)
  if n == 2 then
    state.sel[page] = util.clamp(state.sel[page] + d, 1, #items)
    screen_dirty = true
  elseif n == 3 then
    local it = items[state.sel[page]]
    if it.id == 'tm_file' then
      -- the browser takes the keys, encoders and screen. But fileselect.enter then calls
      -- norns.menu.init(), which (outside the menu) gives the script its redraw back, so the
      -- UI clock would paint this page over the browser: it holds off until the browser closes
      state.browsing = true
      fileselect.enter(_path.audio, function(path)
        state.browsing = false
        if path and path ~= 'cancel' then params:set('tm_file', path) end
        screen_dirty = true
      end)
    elseif it.id == 'tm_file_restart' or it.id == 'tm_loop_clear' then
      if d > 0 then params:set(it.id, 1) end
    else
      delta(it.id, d)
    end
  end
end

local ENC = {
  WET = function(n, d)
    if state.alt then
      if n == 1 then params:delta('tm_wet_mode', d)
      elseif n == 2 then params:delta('tm_tone', d)
      elseif n == 3 then params:delta('tm_width', d) end
    elseif n == 2 then params:delta('tm_wet_time', d)
    elseif n == 3 then params:delta('tm_wet_modify', d) end
  end,
  LOOP = function(n, d)
    if state.alt then
      if n == 1 then params:delta('tm_loop_mode', d)
      elseif n == 2 then params:delta('tm_fade', d)
      elseif n == 3 then params:delta('tm_direct', d) end
    elseif n == 2 then params:delta('tm_loop_length', d)
    elseif n == 3 then params:delta('tm_loop_modify', d) end
  end,
  CLOCK = function(n, d)
    if state.alt then
      if n == 1 then params:delta('tm_routing', d)
      elseif n == 2 then params:delta('tm_balance', d)
      elseif n == 3 then delta('tm_loop_half', d) end
    elseif n == 2 then step_clock(d)
    elseif n == 3 then params:delta('tm_mix', d) end
  end,
  RAMP = function(n, d)
    if state.alt then
      if n == 1 then params:delta('tm_ramp_sync', d)
      elseif n == 2 then delta('tm_bounce', d)
      elseif n == 3 then params:delta('tm_sweep', d) end
    elseif n == 2 then
      params:delta(params:get('tm_ramp_sync') == 2 and 'tm_ramp_beats' or 'tm_ramp_period', d)
    elseif n == 3 then params:delta('tm_ramp_wave', d) end
  end,
  HIDDEN = function(n, d) list_enc('HIDDEN', HIDDEN, n, d) end,
  DIPS = function(n, d)
    if n == 2 then
      state.sel.DIPS = util.clamp(state.sel.DIPS + d, 1, #DIPS)
      screen_dirty = true
    elseif n == 3 then
      local id = DIPS[state.sel.DIPS].id
      if id == 'tm_sweep' then
        params:set(id, d > 0 and 2 or 1)
      else
        params:set(id, d > 0 and 1 or 0)
      end
    end
  end,
  SOURCE = function(n, d) list_enc('SOURCE', SOURCE, n, d) end,
}
-- the home page plays the performance controls: CLOCK and MIX (alt: routing, balance, half)
ENC.HOME = ENC.CLOCK

-- any key or encoder ends the splash. Encoders are swallowed (their target isn't on
-- screen yet); keys still act, so K2/K3 play from the first moment
local function end_splash()
  if not state.splash then return false end
  state.splash = nil
  screen_dirty = true
  return true
end

function enc(n, d)
  if end_splash() then return end
  if n == 1 and not state.alt then
    state.page = util.clamp(state.page + d, 1, #PAGES)
    screen_dirty = true
    return
  end
  ENC[PAGES[state.page]](n, d)
  screen_dirty = true
end

function key(n, z)
  end_splash()
  if n == 1 then
    state.alt = z == 1
    screen_dirty = true
    return
  end
  if z == 1 then press(n) else release(n) end
end

------------------------------------------------------------------ polls

local function on_listen(v)
  state.meters.listen = v
  if not on('tm_loop_on') then
    -- what the ring head recorded during this poll period, in virtual frames
    state.hist_n = state.hist_n + 1
    state.hist[((state.hist_n - 1) % HIST_SIZE) + 1] = {v, cur_rate() * D.SR / 30}
  end
end

local function on_pos(v)
  state.meters.pos = v
  if on('tm_loop_on') and on('tm_dub') then
    local c = util.clamp(math.floor(v * WAVE_COLS) + 1, 1, WAVE_COLS)
    local keep = on('tm_nodub') and 0 or D.fade_fb(params:get('tm_fade'))
    state.wave[c] = math.max((state.wave[c] or 0) * keep, state.meters.inp)
  end
end

local function start_polls()
  local handlers = {
    tm_pos = on_pos,
    tm_gate = function(v) state.meters.gate = v end,
    tm_ring = function(v) state.meters.ring = v end,
    tm_in = function(v) state.meters.inp = v end,
    tm_wet = function(v) state.meters.wet = v end,
    tm_loop = function(v) state.meters.loop = v end,
    tm_listen = on_listen,
  }
  for name, fn in pairs(handlers) do
    local p = poll.set(name, fn)
    if p then
      p.time = 1 / 30
      p:start()
      table.insert(polls, p)
    end
  end
end

------------------------------------------------------------------ drawing

-- everything the screens need, derived from params and meters
local function view()
  local rate = cur_rate()
  local loop_len = cur_loop_len()
  local wet_mode = params:get('tm_wet_mode')
  return {
    page = state.page,
    pages = PAGES,
    alt = state.alt,
    time = state.time,
    meters = state.meters,
    D = D,
    eff = eff,
    on = on,
    get = function(id) return params:get(id) end,
    str = param_str,
    rate = rate,
    khz = D.clock_khz(eff('tm_clock'), on('tm_smooth')),
    loop_len = loop_len,
    loop_sec = D.seconds(loop_len, rate),
    wet_mode = wet_mode,
    wet = D.wet_values{
      mode = wet_mode, time = eff('tm_wet_time'), modify = eff('tm_wet_modify'),
      sync = params:get('tm_sync'), loop_len = loop_len,
    },
    loop = D.loop_values{
      mode = params:get('tm_loop_mode'), length = eff('tm_loop_length'),
      modify = eff('tm_loop_modify'), loop_len = loop_len, rate = rate,
      classic = on('tm_classic'), fade = params:get('tm_fade'), nodub = on('tm_nodub'),
    },
    wave = on('tm_loop_on') and state.wave or history_wave(loop_len),
    wave_cols = WAVE_COLS,
    ramp = state.ramp,
    ramp_sync = params:get('tm_ramp_sync') == 2,
    ramp_period = params:get('tm_ramp_sync') == 2
      and (RAMP_BEAT_NAMES[params:get('tm_ramp_beats')]):gsub(' beats?', 'b')
        .. string.format(' %dbpm', math.floor(clock.get_tempo() + 0.5))
      or params:string('tm_ramp_period'),
    ramp_targets = RAMP_TARGETS,
    dips = DIPS,
    hidden = HIDDEN,
    source = SOURCE,
    sel = state.sel,
    file_name = state.file_name,
    splash = state.splash and util.clamp((state.time - state.splash) / SPLASH_TIME, 0, 1),
  }
end

function redraw()
  screen.clear()
  Screens.draw(view())
  screen.update()
end

------------------------------------------------------------------ lifecycle

-- the last settings: only temper's own params (never the system ones in the same
-- paramset, such as monitor_level), in a file of its own so no PSET slot is used
local function last_path() return norns.state.data .. 'last.pset' end

local function save_last()
  local fd = io.open(last_path(), 'w')
  if not fd then print('temper: cannot save the last settings to ' .. last_path()); return end
  for _, p in ipairs(params.params) do
    local id = p.id
    if id and id:sub(1, 3) == 'tm_' and (p.save or id == 'tm_startup' or id == 'tm_splash')
      and p.t ~= params.tTRIGGER and p.t ~= params.tSEPARATOR and p.t ~= params.tGROUP then
      local v = p:get()
      if type(v) == 'number' then fd:write(string.format('"%s": %.17g\n', id, v))
      elseif type(v) == 'string' then fd:write(string.format('"%s": %s\n', id, v)) end
    end
  end
  fd:close()
end

-- how temper starts and which pedal is plugged in: not part of the sound, so these come
-- back even when 'on start' is 'defaults'
local SETUP = {'tm_startup', 'tm_splash', 'tm_midi_dev', 'tm_midi_ch', 'tm_midi_wet', 'tm_midi_loop'}

-- read silently (the bang that follows applies everything once). A missing or
-- broken file, or an id that no longer exists, falls back to the defaults
local function load_last()
  local fd = io.open(last_path(), 'r')
  if not fd then return end
  local saved = {}
  for line in fd:lines() do
    local id, v = line:match('^"(tm_[%w_]+)":%s*(.-)%s*$')
    if id and params.lookup[id] then saved[id] = tonumber(v) or v end
  end
  fd:close()
  for _, id in ipairs(SETUP) do
    if saved[id] then pcall(params.set, params, id, saved[id], true) end
  end
  if params:get('tm_startup') ~= 1 then return end
  for id, v in pairs(saved) do
    if id ~= 'tm_startup' then pcall(params.set, params, id, v, true) end
  end
  -- a restored file comes back loaded but stopped
  local f = saved.tm_file
  if type(f) == 'string' and f:sub(-1) ~= '/' and util.file_exists(f) then
    params:set('tm_file_play', 0, true)
  end
end

-- a PSET sets the input before the file, and the file's action then switches a jack input
-- to the file. Core calls this when the read is done: put the PSET's own input back
local function pset_read(filename)
  local fd = io.open(filename, 'r')
  if not fd then return end
  for line in fd:lines() do
    local v = tonumber(line:match('^"tm_src"%s*:%s*(%d+)'))
    if v then params:set('tm_src', v); break end
  end
  fd:close()
end

function init()
  add_params()
  load_last()
  params.action_read = pset_read

  state.ready = true
  state.restoring = true
  params:bang()
  state.restoring = false

  -- the engine supplies the dry signal itself (for MIX and DRY KILL), so mute
  -- the system input monitor while temper runs. audio.level_monitor sets the
  -- level without touching the monitor_level param, so the user's saved system
  -- mix is never changed; cleanup puts that level back. After the bang: the
  -- system's monitor_level is in the same paramset, and its action would undo it
  audio.level_monitor(0)
  start_polls()
  if params:get('tm_splash') == 1 then state.splash = state.time end

  local frame = 0
  ui_clock = clock.run(function()
    while true do
      clock.sleep(1 / 30)
      state.time = state.time + 1 / 30
      ramp_tick(1 / 30)
      if state.splash and state.time - state.splash >= SPLASH_TIME then end_splash() end
      frame = frame + 1
      -- animate at 15 fps; redraw sooner when something changed
      if not state.browsing and (screen_dirty or frame % 2 == 0) then
        -- a drawing error must not kill this loop (it also drives ramping)
        local ok, err = pcall(redraw)
        if not ok and err ~= last_draw_error then
          print('temper: redraw error: ' .. tostring(err))
          last_draw_error = err
        end
        screen_dirty = false
      end
    end
  end)
end

function cleanup()
  if state.ready then save_last() end
  midi_disconnect()
  if ui_clock then clock.cancel(ui_clock); ui_clock = nil end
  for _, p in ipairs(polls) do p:stop() end
  polls = {}
  -- core doesn't reset the input monitor between scripts: hand it back
  local db = params.lookup['monitor_level'] and params:get('monitor_level') or norns.state.mix.monitor
  audio.level_monitor(util.dbamp(db))
end
