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

-- libraries
local fs_cb
package.preload['fileselect'] = function() return {enter = function(dir, cb) fs_cb = cb end} end
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end

-------------------------------------------------------------------------------
dofile(PROJ .. '/temper.lua')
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

-- every page draws, normal and alt, with live meters
local function feed(v)
  for _, n in ipairs({'tm_pos', 'tm_gate', 'tm_ring', 'tm_in', 'tm_wet', 'tm_loop', 'tm_listen'}) do
    if polls[n] then polls[n].cb(v) end
  end
end
for page = 1, 7 do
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
for page = 1, 7 do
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
    for page = 1, 7 do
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
    for page = 1, 3 do enc(1, -10); enc(1, page - 1); redraw() end
  end
end end
print('knob sweep ok (' .. swept .. ' positions x 7 pages x 2 layers)')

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
print('ramp ok (' .. n .. ' distinct clock rates)')

-- file source via fileselect: create a dummy path and cancel path
enc(1, 10) -- SOURCE page
for _ = 1, 3 do enc(2, -1) end
enc(2, 2) -- 'file'
enc(3, 1)
assert(fs_cb, 'fileselect opened')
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
print('cleanup ok')
-- binary via encoder: direction sets, repeated detents don't flicker
-- (core clears params between script loads; do the same before re-running init)
params:clear()
params:add_control('monitor_level', 'monitor', controlspec.new(-math.huge, 6, 'db', 0, 0, 'dB'))
monitor_param()
init()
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
enc(1, -10); enc(1, 3) -- RAMP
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
print('HARNESS PASSED')
