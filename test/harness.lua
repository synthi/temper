-- desktop harness: real norns v2.9.4 params code, stubbed hardware/engine/clock
math.pow = math.pow or function(a, b) return a ^ b end
math.log10 = math.log10 or function(x) return math.log(x, 10) end
_menu = {binarystates = {triggered = {}, on = {}}, rebuild_params = function() end}
local CORE, PROJ = arg[1], arg[2]
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. package.path

_path = {audio = os.tmpname() .. '_audio/', data = '/tmp/', code = PROJ .. '/'}
os.execute('mkdir -p ' .. _path.audio)
-- norns 3.x (master) runs shell commands for core helpers (util.scandir, ...)
-- through _norns.execute; stable uses io.popen. Run them here for real
_norns = setmetatable({execute = function(cmd)
  local p = io.popen(cmd); local out = p:read('a'); p:close(); return out
end}, {__index = function() return function() end end})
local DATA = os.tmpname() .. '_data/'
os.execute('mkdir -p ' .. DATA)
norns = {pmap = {data = {}}, state = {data = DATA, mix = {}, shortname = 'temper'}, none = function() end, menu = {status = function() return false end}}
util = require 'util'
tab = require 'tabutil'
controlspec = require 'core/controlspec'
local paramset = require 'core/paramset'
params = paramset.new()
params:add_control('monitor_level', 'monitor', controlspec.new(-math.huge, 6, 'db', 0, 0, 'dB'))
-- the input monitor's level as the script sets it (audio.level_monitor, never the param)
local monitor = 1
audio = {level_monitor = function(v) assert(v == v, 'monitor NaN'); monitor = v end}
-- as core's audio.add_params: a bang of every param re-applies the system monitor level
local function monitor_param()
  params:set_action('monitor_level', function(x) audio.level_monitor(util.dbamp(x)) end)
end
monitor_param()

-- screen stub that validates argument types
local draws = 0
screen = setmetatable({}, {__index = function(_, k)
  return function(...)
    for i, a in ipairs({...}) do
      local t = type(a)
      if k ~= 'text' and k ~= 'text_right' and k ~= 'text_center' and t ~= 'number' and t ~= 'string' then
        error('screen.' .. k .. ' bad arg ' .. i .. ': ' .. t)
      end
      if t == 'number' and a ~= a then error('screen.' .. k .. ' NaN arg ' .. i) end
    end
    if k == 'text' or k == 'text_right' or k == 'text_center' then
      if type(({...})[1]) ~= 'string' then error('screen.' .. k .. ' non-string: ' .. tostring(({...})[1])) end
    end
    if k == 'text_extents' then return #tostring(({...})[1]) * 4, 8 end
    draws = draws + 1
  end
end})

-- engine stub: records commands
local sent = {}
engine = setmetatable({}, {__index = function(_, cmd)
  return function(...)
    local a = {...}
    for i, x in ipairs(a) do if type(x) == 'number' and (x ~= x or x == math.huge or x == -math.huge) then error('engine.' .. cmd .. ' bad number arg ' .. i .. ' ' .. tostring(a[1])) end end
    table.insert(sent, {cmd, ...})
  end
end})

-- clock stub with a manual scheduler
local now, tasks, nid = 0, {}, 0
clock = {}
function clock.run(fn)
  nid = nid + 1
  local co = coroutine.create(fn)
  local t = {co = co, wake = now}
  tasks[nid] = t
  local ok, err, dur = coroutine.resume(co)
  if not ok then error(err) end
  if coroutine.status(co) == 'dead' then tasks[nid] = nil else t.wake = now + (dur or 0) end
  return nid
end
function clock.sleep(s) coroutine.yield('sleep', s) end
function clock.cancel(id) tasks[id] = nil end
-- the norns clock at 120 bpm (its beats follow the manual scheduler's time)
local TEMPO = 120
function clock.get_tempo() return TEMPO end
function clock.get_beat_sec() return 60 / TEMPO end
function clock.get_beats() return now * TEMPO / 60 end
local function advance(dt)
  local target = now + dt
  while true do
    local nxt, nkey
    for k, t in pairs(tasks) do if t.wake <= target and (not nxt or t.wake < nxt.wake) then nxt, nkey = t, k end end
    if not nxt then break end
    now = nxt.wake
    local ok, err, dur = coroutine.resume(nxt.co)
    if not ok then error(err) end
    if coroutine.status(nxt.co) == 'dead' then tasks[nkey] = nil else nxt.wake = now + (dur or 0) end
  end
  now = target
end

-- polls
local polls = {}
poll = {set = function(name, cb)
  local p = {name = name, cb = cb, start = function() end, stop = function() end}
  polls[name] = p
  return p
end}

-- midi: 16 vports; a connected device remembers its event handler, so the test can send to it
local devices = {}
midi = {vports = {}}
for i = 1, 16 do midi.vports[i] = {name = i == 1 and 'footswitch' or 'none'} end
function midi.connect(i) devices[i] = devices[i] or {port = i}; return devices[i] end
-- as core's midi.to_msg, for the messages the script uses
function midi.to_msg(d)
  local st, ch = d[1] & 0xf0, (d[1] & 0x0f) + 1
  if st == 0xb0 then return {type = 'cc', cc = d[2], val = d[3], ch = ch} end
  if st == 0x90 then return {type = d[3] > 0 and 'note_on' or 'note_off', note = d[2], vel = d[3], ch = ch} end
  if st == 0x80 then return {type = 'note_off', note = d[2], vel = d[3], ch = ch} end
  return {type = 'other', ch = ch}
end
local function midi_in(port, ...) local dev = devices[port]; if dev and dev.event then dev.event({...}) end end

-- libraries
-- fileselect as core does it (v2.9.4 and master): enter takes key/enc and sets redraw to a
-- no-op, then norns.menu.init() (play mode) puts the script's redraw back. A script that
-- redraws on a timer would then paint over the browser
local fs_cb, script_redraw
package.preload['fileselect'] = function() return {enter = function(dir, cb)
  local k, e = key, enc
  key, enc = function() end, function() end
  redraw = script_redraw
  fs_cb = function(path) key, enc, redraw = k, e, script_redraw; cb(path) end
end} end
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end

-------------------------------------------------------------------------------
dofile(PROJ .. '/temper.lua')
script_redraw = redraw
assert(engine.name == nil or true)
init()
print('init ok; engine messages at startup: ' .. #sent)

-- engine got the essentials
local seen = {}
for _, m in ipairs(sent) do seen[m[1] .. '.' .. tostring(m[2])] = m[3] end
for _, k in ipairs({'all.rate', 'wet.timeFrames', 'loop.loopLen', 'mix.dryGain', 'src.jack', 'wet.active'}) do
  assert(seen[k] ~= nil, 'missing ' .. k)
end
assert(monitor == 0, 'monitor muted')
assert(params:get('monitor_level') == 0, 'the system monitor param must not change')

-- the splash: drawn while the clock climbs (start, middle, tagline); an encoder only ends it
redraw(); advance(0.6); redraw(); advance(0.4); redraw()
local c_before = params:get('tm_clock')
enc(2, -1)
assert(params:get('tm_clock') == c_before, 'an encoder on the splash only ends it')
redraw()

-- every page draws, normal and alt, with live meters
local function feed(v)
  for _, n in ipairs({'tm_pos', 'tm_gate', 'tm_ring', 'tm_in', 'tm_wet', 'tm_loop', 'tm_listen'}) do
    if polls[n] then polls[n].cb(v) end
  end
end
for page = 1, 8 do
  for _, alt in ipairs({0, 1}) do
    key(1, alt)
    feed(math.random() * 0.5)
    redraw()
    key(1, 0)
  end
  enc(1, 1)
end
print('all pages drew; draw calls: ' .. draws)

-- turn every encoder on every page, both layers
enc(1, -10)
for page = 1, 8 do
  for _, alt in ipairs({0, 1}) do
    key(1, alt)
    for n = 1, 3 do
      for _, d in ipairs({5, -3, 40, -80, 1}) do enc(n, d); redraw() end
    end
    key(1, 0)
    advance(0.05)
  end
  enc(1, 1)
end
print('encoders ok')

-- every knob through every position, every page drawn (regression: '%d' with
-- fractional values raised inside the UI clock and froze the screen)
local knobs = {'tm_wet_time', 'tm_wet_modify', 'tm_loop_length', 'tm_loop_modify', 'tm_mix',
  'tm_clock', 'tm_tone', 'tm_width', 'tm_balance', 'tm_direct', 'tm_fade'}
local swept = 0
for _, id in ipairs(knobs) do
  for i = 0, 100 do
    params:set(id, i / 100)
    params:delta(id, 0.37) -- land between quantum steps too
    for page = 1, 8 do
      enc(1, -10); enc(1, page - 1)
      for _, alt in ipairs({0, 1}) do key(1, alt); redraw(); key(1, 0) end
    end
    swept = swept + 1
  end
  params:set(id, 0.5)
end
for wm = 1, 3 do for lm = 1, 3 do
  params:set('tm_wet_mode', wm); params:set('tm_loop_mode', lm)
  for i = 0, 100, 3 do
    params:set('tm_wet_modify', i / 100); params:set('tm_loop_modify', i / 100)
    for page = 1, 4 do enc(1, -10); enc(1, page - 1); redraw() end
  end
end end
print('knob sweep ok (' .. swept .. ' positions x 8 pages x 2 layers)')

-- wet modes x loop modes x clock extremes x classic/spread
for wm = 1, 3 do for lm = 1, 3 do
  params:set('tm_wet_mode', wm); params:set('tm_loop_mode', lm)
  for _, c in ipairs({0, 0.37, 1}) do
    params:set('tm_clock', c)
    for _, flag in ipairs({0, 1}) do
      params:set('tm_classic', flag); params:set('tm_spread', flag); params:set('tm_smooth', flag)
      for p = 1, 3 do state_page = p end
      advance(0.1); redraw()
    end
  end
end end
print('mode matrix ok')

-- footswitches: tap wet, hold freeze, tap loop, hold dub, latch
sent = {}
key(2, 1); advance(0.1); key(2, 0)
assert(params:get('tm_wet_on') == 1, 'tap K2 -> wet on')
key(2, 1); advance(0.5); assert(params:get('tm_freeze') == 1, 'hold K2 -> freeze'); key(2, 0)
assert(params:get('tm_freeze') == 0, 'release -> unfreeze')
feed(0.3) -- history for waveform
key(3, 1); advance(0.1); key(3, 0)
assert(params:get('tm_loop_on') == 1, 'tap K3 -> loop playing')
key(3, 1); advance(0.5); assert(params:get('tm_dub') == 1, 'hold K3 -> dub'); feed(0.4); key(3, 0)
assert(params:get('tm_dub') == 0, 'release -> stop dub')
params:set('tm_latch', 1)
key(3, 1); advance(0.5); key(3, 0); assert(params:get('tm_dub') == 1, 'latched dub stays')
key(3, 1); advance(0.5); key(3, 0); assert(params:get('tm_dub') == 0, 'second hold releases')
key(3, 1); advance(0.1); key(3, 0); assert(params:get('tm_loop_on') == 0, 'tap K3 -> back to listening')
params:set('tm_latch', 0)
-- hold K3 while listening engages loop and dubs
key(3, 1); advance(0.5); assert(params:get('tm_loop_on') == 1 and params:get('tm_dub') == 1); key(3, 0)
print('footswitches ok')

-- MIDI footswitches: a CC pedal (127 down, 0 up) and a note pad do K2/K3, tap, hold and latch
assert(params:get('tm_midi_wet') == 0 and params:get('tm_midi_loop') == 0, 'MIDI footswitches start off')
midi_in(1, 0xb0, 80, 127); midi_in(1, 0xb0, 80, 0)
assert(params:get('tm_wet_on') == 1, 'an unassigned CC does nothing')
-- learn: the next CC that comes in becomes the wet footswitch, and the learn turns itself off
params:set('tm_midi_learn', 2)
midi_in(1, 0xb0, 80, 127); midi_in(1, 0xb0, 80, 0)
assert(params:get('tm_midi_wet') == 81 and params:get('tm_midi_learn') == 1, 'learned cc 80')
assert(params:string('tm_midi_wet') == 'cc 80', params:string('tm_midi_wet'))
assert(params:get('tm_wet_on') == 1, 'learning does not also tap')
midi_in(1, 0xb0, 80, 127); advance(0.1); midi_in(1, 0xb0, 80, 0)
assert(params:get('tm_wet_on') == 0, 'cc tap -> wet off')
midi_in(1, 0xb0, 80, 127); advance(0.1); midi_in(1, 0xb0, 80, 127); advance(0.4)
assert(params:get('tm_freeze') == 1, 'cc hold -> freeze (a resent 127 does not restart the hold)')
midi_in(1, 0xb0, 80, 0); assert(params:get('tm_freeze') == 0, 'cc up -> unfreeze')
assert(params:get('tm_wet_on') == 1, 'freezing turned the wet on (a hold is not a tap)')
-- a note on the loop footswitch, learned from a note
params:set('tm_midi_learn', 3)
midi_in(1, 0x90, 36, 100)
assert(params:get('tm_midi_loop') == 129 + 36 and params:string('tm_midi_loop'):find('^note '), params:string('tm_midi_loop'))
midi_in(1, 0x80, 36, 0)
local loop_was = params:get('tm_loop_on')
midi_in(1, 0x90, 36, 100); advance(0.1); midi_in(1, 0x90, 36, 0) -- note on, then velocity-0 note on = off
assert(params:get('tm_loop_on') == 1 - loop_was, 'note tap -> loop toggled')
params:set('tm_latch', 1)
midi_in(1, 0x90, 36, 100); advance(0.5); midi_in(1, 0x80, 36, 0)
assert(params:get('tm_dub') == 1, 'latched note hold -> dub stays')
midi_in(1, 0x90, 36, 100); advance(0.5); midi_in(1, 0x80, 36, 0)
assert(params:get('tm_dub') == 0, 'second latched hold -> dub off')
params:set('tm_latch', 0)
-- channel filter, and only the chosen device
params:set('tm_midi_ch', 3) -- channel 2
local wet_was = params:get('tm_wet_on')
midi_in(1, 0xb0, 80, 127); advance(0.1); midi_in(1, 0xb0, 80, 0)
assert(params:get('tm_wet_on') == wet_was, 'channel 1 ignored when channel 2 is chosen')
midi_in(1, 0xb1, 80, 127); advance(0.1); midi_in(1, 0xb1, 80, 0)
assert(params:get('tm_wet_on') == 1 - wet_was, 'channel 2 taps')
params:set('tm_midi_ch', 1)
params:set('tm_midi_dev', 2)
assert(devices[1].event == nil and devices[2].event ~= nil, 'moved to device 2')
wet_was = params:get('tm_wet_on')
midi_in(1, 0xb0, 80, 127); advance(0.1); midi_in(1, 0xb0, 80, 0)
assert(params:get('tm_wet_on') == wet_was, 'the old device is not listened to')
params:set('tm_midi_dev', 1)
-- a key and the pedal on the same footswitch share one state: no double tap
wet_was = params:get('tm_wet_on')
key(2, 1); midi_in(1, 0xb0, 80, 127); advance(0.1); midi_in(1, 0xb0, 80, 0); key(2, 0)
assert(params:get('tm_wet_on') == 1 - wet_was, 'key + pedal together tap once')
-- the home page: E2 steps CLOCK, E3 turns MIX
enc(1, -10)
local c0, m0 = params:get('tm_clock'), params:get('tm_mix')
enc(2, -1); enc(3, 5)
assert(params:get('tm_clock') < c0 and params:get('tm_mix') > m0, 'home: E2 clock, E3 mix')
redraw()
print('midi footswitches + home ok')

-- routing: both on, loop only -> wet input from loop only
params:set('tm_routing', 3)
local function last(cmd, k) local v; for _, m in ipairs(sent) do if m[1] == cmd and m[2] == k then v = m[3] end end return v end
assert(last('wet', 'inGain') == 0 and last('wet', 'loopGain') == 1, 'routing loop only')
print('routing ok')

-- ramping: bounce on clock, check modulation reaches the engine
sent = {}
params:set('tm_clock', 1); params:set('tm_rt_clock', 1); params:set('tm_bounce', 1); params:set('tm_ramp_period', 1)
for wave = 1, 5 do params:set('tm_ramp_wave', wave); advance(0.6) end
local rates = {}
for _, m in ipairs(sent) do if m[1] == 'all' and m[2] == 'rate' then rates[m[3]] = true end end
local n = 0; for _ in pairs(rates) do n = n + 1 end
assert(n >= 3, 'clock ramp produced ' .. n .. ' distinct rates')
assert(params:get('tm_clock') == 1, 'ramp does not overwrite the stored knob')
-- one-shot ramp when the pedal turns on
params:set('tm_bounce', 0)
params:set('tm_loop_on', 0); params:set('tm_wet_on', 0)
key(2, 1); advance(0.1); key(2, 0)
assert(state == nil, 'no global state leak')
advance(2)
params:set('tm_rt_clock', 0); advance(0.1)
-- the ramp follows the norns clock: one cycle per 'ramp beats', locked to the beat
params:set('tm_rt_clock', 1); params:set('tm_bounce', 1)
params:set('tm_ramp_sync', 2); params:set('tm_ramp_beats', 5) -- 4 beats = 2 s at 120 bpm
local wraps, last_ph = 0, nil
for _ = 1, 120 do -- 4 s
  advance(1 / 30)
  local ph = (clock.get_beats() % 4) / 4
  if last_ph and ph < last_ph then wraps = wraps + 1 end
  last_ph = ph
end
assert(wraps == 2, 'two 4-beat cycles in 4 s at 120 bpm: ' .. wraps)
-- on RAMP, E2 sets the beats while synced; K1+E1 switches free/clock
enc(1, -10); enc(1, 4)
enc(2, 1); assert(params:get('tm_ramp_beats') == 6, 'E2 -> beats when synced')
redraw()
key(1, 1); enc(1, -1); key(1, 0)
assert(params:get('tm_ramp_sync') == 1, 'K1+E1 -> free')
local p0 = params:get('tm_ramp_period'); enc(2, 1)
assert(params:get('tm_ramp_period') > p0, 'E2 -> period when free')
redraw()
params:set('tm_rt_clock', 0); params:set('tm_bounce', 0); advance(0.1)
print('ramp ok (' .. n .. ' distinct clock rates; clock sync ok)')

-- file source via fileselect: create a dummy path and cancel path
enc(1, 10) -- SOURCE page
for _ = 1, 3 do enc(2, -1) end
enc(2, 2) -- 'file'
enc(3, 1)
assert(fs_cb, 'fileselect opened')
-- while the browser is open temper draws nothing (the browser owns the screen)
local before = draws
advance(0.5)
assert(draws == before, 'temper drew over the file browser: ' .. (draws - before) .. ' calls')
fs_cb('cancel')
local f = io.open(_path.audio .. 'test.wav', 'w'); f:write('x'); f:close()
fs_cb(_path.audio .. 'test.wav')
assert(last('file_load', nil) == nil)
local loaded = false
for _, m in ipairs(sent) do if m[1] == 'file_load' then loaded = true end end
assert(loaded, 'file_load sent')
assert(params:get('tm_src') == 2, 'source switched to file')
redraw()
print('file source ok')

-- clear loop trigger, hidden list, dips
params:set('tm_loop_clear', 1)
cleanup()
assert(math.abs(monitor - 1) < 1e-9, 'monitor restored to the system level (0 dB): ' .. monitor)
assert(devices[1].event == nil, 'cleanup lets go of the MIDI device')
print('cleanup ok')
-- binary via encoder: direction sets, repeated detents don't flicker
-- (core clears params between script loads; do the same before re-running init)
params:clear()
params:add_control('monitor_level', 'monitor', controlspec.new(-math.huge, 6, 'db', 0, 0, 'dB'))
monitor_param()
init()
enc(1, 0) -- end the splash (it swallows the first encoder)
-- the last settings came back (silently read, then one bang), footswitches didn't,
-- and the restored file is loaded but stopped
assert(params:get('tm_src') == 2 and params:get('tm_file') == _path.audio .. 'test.wav', 'last settings restored')
assert(params:get('tm_file_play') == 0, 'restored file starts stopped')
local loaded2 = false
for _, m in ipairs(sent) do if m[1] == 'file_load' then loaded2 = true end end
assert(loaded2, 'restored file loaded')
assert(params:get('tm_wet_on') == 0 and params:get('tm_loop_on') == 0, 'footswitches start off')
assert(math.abs(monitor) < 1e-9, 'monitor muted after a restore')
print('last settings ok')
params:set('tm_bounce', 0)
enc(1, -10); enc(1, 4) -- RAMP
key(1, 1); enc(2, 1); enc(2, 1); enc(2, 1); key(1, 0)
assert(params:get('tm_bounce') == 1, 'bounce on via E2 (alt)')
key(1, 1); enc(2, -1); enc(2, -1); key(1, 0)
assert(params:get('tm_bounce') == 0, 'bounce off')
-- list pages draw every row selected
enc(1, 1)
for i = 1, 9 do enc(2, 1); redraw() end
enc(1, 2)
for i = 1, 6 do enc(2, 1); redraw() end
cleanup()
print('binary/list ok')

-- a fresh start helper: what core does between script loads
local function restart()
  params:clear()
  params:add_control('monitor_level', 'monitor', controlspec.new(-math.huge, 6, 'db', 0, 0, 'dB'))
  monitor_param()
  init()
end
-- 'defaults': the saved file is ignored, and the choice itself is kept
restart()
params:set('tm_wet_time', 0.9); params:set('tm_startup', 2)
cleanup(); restart()
assert(params:get('tm_startup') == 2, 'the startup choice is kept')
assert(math.abs(params:get('tm_wet_time') - params:lookup_param('tm_wet_time').controlspec.default) < 1e-9
  and params:get('tm_src') == 1, 'defaults ignores the saved settings')
-- back to 'last': a knob comes back exactly
params:set('tm_startup', 1); params:set('tm_wet_time', 0.37); cleanup(); restart()
assert(math.abs(params:get('tm_wet_time') - 0.37) < 1e-12, 'knob restored exactly')
cleanup()
-- a broken file, unknown ids and bad values fall back to the defaults
local fd = io.open(DATA .. 'last.pset', 'w')
fd:write('garbage\n"tm_gone": 3\n"tm_wet_mode": banana\n"tm_clock": 0.25\n"monitor_level": -60\n'); fd:close()
restart()
assert(math.abs(params:get('tm_clock') - 0.25) < 1e-12, 'good lines still read')
assert(params:get('tm_wet_mode') == 2, 'bad value keeps the default')
assert(params:get('monitor_level') == 0, 'system params are never restored')
cleanup()
os.remove(DATA .. 'last.pset'); restart()
assert(params:get('tm_src') == 1 and params:get('tm_wet_mode') == 2 and params:get('tm_startup') == 1, 'no file: defaults')
cleanup()
print('startup recall ok')

-- a loaded file with the input set back to jack stays on jack: after a restart, and after a
-- PSET load (whose file action would switch the input). Picking a file by hand still switches
restart()
params:set('tm_file', _path.audio .. 'test.wav')
assert(params:get('tm_src') == 2, 'picking a file switches jack to file')
params:set('tm_src', 1); cleanup(); restart()
assert(params:get('tm_src') == 1 and params:get('tm_file') == _path.audio .. 'test.wav',
  'restart: the saved jack input is kept, with the file loaded')
local jack_level
for _, m in ipairs(sent) do if m[1] == 'src' and m[2] == 'jack' then jack_level = m[3] end end
assert(jack_level == 1, 'restart: the jack is heard')
local pset = DATA .. 'jack.pset'
params:write(pset, 'jack')
for _, src in ipairs({1, 3}) do
  params:set('tm_file', '-'); params:set('tm_src', src)
  params:read(pset)
  assert(params:get('tm_src') == 1 and params:get('tm_file') == _path.audio .. 'test.wav',
    'PSET: the saved jack input is kept, with the file loaded')
end
params:set('tm_file', '-'); params:set('tm_file', _path.audio .. 'test.wav')
assert(params:get('tm_src') == 2, 'picking a file still switches after a restore')
os.remove(pset)
print('jack input kept on restore ok')

-- 'defaults' keeps the MIDI footswitch setup, over more than one restart
local setup = {tm_midi_dev = 2, tm_midi_ch = 4, tm_midi_wet = 65, tm_midi_loop = 189}
for id, v in pairs(setup) do params:set(id, v) end
params:set('tm_wet_time', 0.9); params:set('tm_startup', 2)
for _ = 1, 2 do
  cleanup(); restart()
  for id, v in pairs(setup) do assert(params:get(id) == v, 'defaults keeps ' .. id) end
  assert(params:get('tm_wet_time') == 0.5, 'defaults still resets the sound')
end
assert(devices[2].event, 'the kept MIDI device is connected')
cleanup(); os.remove(DATA .. 'last.pset')
print('midi setup kept with defaults ok')

-- the splash ends by itself, and 'off' (kept across starts) skips it
restart()
params:set('tm_mix', 0.5)
advance(1.5)
enc(1, -10) -- acts: the splash is over (on the device a start is always on HOME)
enc(3, 2)
assert(params:get('tm_mix') > 0.5, 'the splash ended by itself: E3 plays MIX on home')
params:set('tm_splash', 2); params:set('tm_mix', 0.5); cleanup(); restart()
enc(3, 2) -- the very first encoder (still on HOME): a splash would swallow it
assert(params:get('tm_splash') == 2 and params:get('tm_mix') > 0.5, 'splash off: the first encoder acts')
params:set('tm_splash', 1); cleanup()
print('splash ok')
print('HARNESS PASSED')
