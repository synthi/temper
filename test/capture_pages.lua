-- record the low-level screen calls of chosen temper screens, for test/shots.py to replay
-- with cairo and the real norns font (the manual's pictures).
-- usage (shots.py runs it): lua test/capture_pages.lua <norns lua export> <project> <out dir> <metrics.lua>
--
-- temper's own drawing code runs on norns' real lua/core/screen.lua; only the C side
-- (_norns.screen_*) is replaced by a recorder. text_extents is answered from the font's
-- glyph metrics (measured by shots.py with cairo), as matron's legacy (int w, int h)
math.pow = math.pow or function(a, b) return a ^ b end
math.log10 = math.log10 or function(x) return math.log(x, 10) end
_menu = {binarystates = {triggered = {}, on = {}}, rebuild_params = function() end}
local CORE, PROJ, OUT, METRICS = arg[1], arg[2], arg[3], arg[4]
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. package.path
_path = {audio = os.tmpname() .. '_a/', data = os.tmpname() .. '_d/', code = PROJ .. '/'}

local M = dofile(METRICS) -- M[size][byte] = {xb, yb, w, h, xa}
local ops, size = {}, 8

-- the ink box of a string, as cairo_text_extents gives it (the font has no kerning)
local function extents(s)
  local m = M[size] or M[8]
  local pen, l, r, t, b = 0, nil, nil, nil, nil
  for i = 1, #s do
    local g = m[s:byte(i)] or m[63]
    if g[3] > 0 then
      local x0, x1 = pen + g[1], pen + g[1] + g[3]
      l = l and math.min(l, x0) or x0; r = r and math.max(r, x1) or x1
      t = t and math.min(t, g[2]) or g[2]; b = b and math.max(b, g[2] + g[4]) or (g[2] + g[4])
    end
    pen = pen + g[5]
  end
  if not l then return 0, 0 end
  return math.floor(r - l), math.floor(b - t)
end

local function rec(name, ...)
  local a = {name}
  for _, v in ipairs({...}) do
    if type(v) == 'string' then a[#a + 1] = 's' .. v:gsub('[\t\n]', ' ')
    else a[#a + 1] = string.format('%.10g', v) end
  end
  ops[#ops + 1] = table.concat(a, '\t')
end

_norns = setmetatable({
  execute = function(cmd) local p = io.popen(cmd); local o = p:read('a'); p:close(); return o end,
  screen_text_extents = function(s) return extents(s) end,
  screen_font_size = function(z) size = z; rec('screen_font_size', z) end,
}, {__index = function(_, k)
  if k:sub(1, 7) == 'screen_' then return function(...) rec(k, ...) end end
  return function() end
end})

norns = {pmap = {data = {}}, state = {data = os.tmpname() .. '_none/', mix = {}, shortname = 'temper'},
  none = function() end, menu = {status = function() return false end}}
util = require 'util'; tab = require 'tabutil'; controlspec = require 'core/controlspec'
screen = require 'core/screen'
params = (require 'core/paramset').new()
params:add_control('monitor_level', 'monitor', controlspec.new(-math.huge, 6, 'db', 0, 0, 'dB'))
engine = setmetatable({}, {__index = function() return function() end end})
audio = setmetatable({}, {__index = function() return function() end end})
clock = {run = function() return 1 end, sleep = function() end, cancel = function() end,
  get_tempo = function() return 120 end, get_beat_sec = function() return 0.5 end, get_beats = function() return 0 end}
midi = {vports = {}, connect = function() return {} end, to_msg = function() return {} end}
local polls = {}
poll = {set = function(n, cb) local p = {cb = cb, start = function() end, stop = function() end}; polls[n] = p; return p end}
package.preload['fileselect'] = function() return {enter = function() end} end
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end

dofile(PROJ .. '/temper.lua')
init()
math.randomseed(7)

-- a plausible signal: an input with some movement, a loop worth looking at
local function meters(t)
  for n, v in pairs(t) do polls[n].cb(v) end
end
local function listen(n, amp)
  for i = 1, n do
    -- phrases: swells with gaps, so the waveform reads like played notes
    local env = math.max(0, math.sin(i / 9)) ^ 2
    polls.tm_listen.cb(amp * (0.15 + 0.85 * env) * (0.7 + 0.3 * math.random()))
  end
end
listen(400, 0.14)
meters{tm_in = 0.1, tm_wet = 0.08, tm_loop = 0.06, tm_listen = 0.1, tm_pos = 0.42, tm_gate = 0, tm_ring = 0.3}

local function page(name)
  for i, p in ipairs({'HOME', 'WET', 'LOOP', 'CLOCK', 'RAMP', 'HIDDEN', 'DIPS', 'SOURCE'}) do
    if p == name then enc(1, -10); enc(1, i - 1) end
  end
end
local function shot(name, alt)
  if alt then key(1, 1) end
  ops = {}
  redraw()
  if alt then key(1, 0) end
  local f = assert(io.open(OUT .. '/' .. name .. '.ops', 'w'))
  f:write(table.concat(ops, '\n'), '\n')
  f:close()
end

-- the scenes for the manual
params:set('tm_wet_on', 1); params:set('tm_loop_on', 1); params:set('tm_mix', 0.6)
params:set('tm_clock', 0.8); params:set('tm_wet_time', 0.55); params:set('tm_wet_modify', 0.45)
page('HOME'); shot('home')
shot('home_alt', true)

page('WET')
params:set('tm_wet_mode', 1); params:set('tm_wet_time', 0.6); params:set('tm_wet_modify', 0.5); shot('wet_reverb')
params:set('tm_wet_mode', 2); params:set('tm_wet_time', 0.35); params:set('tm_wet_modify', 0.7); shot('wet_delay')
params:set('tm_wet_mode', 3); params:set('tm_wet_time', 0.45); params:set('tm_wet_modify', 0.25); shot('wet_slip')
params:set('tm_wet_mode', 2); params:set('tm_wet_time', 0.55); params:set('tm_wet_modify', 0.45)

page('LOOP')
params:set('tm_loop_mode', 2); params:set('tm_loop_length', 1); params:set('tm_loop_modify', 0.6875); shot('loop_tape')
params:set('tm_loop_mode', 1); params:set('tm_loop_length', 0.55); params:set('tm_loop_modify', 0.6)
meters{tm_gate = 1, tm_pos = 0.55}; shot('loop_env')
params:set('tm_loop_mode', 3); params:set('tm_loop_length', 0.5); params:set('tm_loop_modify', 0.62)
meters{tm_gate = 0, tm_pos = 0.3}; shot('loop_stretch')
params:set('tm_loop_on', 0); params:set('tm_loop_mode', 2); shot('loop_listening')
params:set('tm_loop_on', 1)

page('CLOCK'); shot('clock')

page('RAMP')
params:set('tm_rt_time', 1); params:set('tm_rt_clock', 1); params:set('tm_bounce', 1)
params:set('tm_ramp_wave', 3)
shot('ramp')

page('DIPS'); params:set('tm_trails', 1); params:set('tm_spread', 1); shot('dips')
