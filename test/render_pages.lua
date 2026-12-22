-- render every page (normal + alt) to PGM files with an approximate 3x5 font, for layout checks
-- usage: lua test/render_pages.lua <norns-v2.9.4-lua-export> <project dir> <out dir>
--        python3 test/render_sheet.py <out dir> sheet.png
math.pow = math.pow or function(a, b) return a ^ b end
math.log10 = math.log10 or function(x) return math.log(x, 10) end
_menu = {binarystates = {triggered = {}, on = {}}, rebuild_params = function() end}
local CORE, PROJ, OUT = arg[1], arg[2], arg[3]
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. package.path
_path = {audio = os.tmpname() .. '_a/', data = '/tmp/', code = PROJ .. '/'}
-- norns 3.x (master) runs shell commands for core helpers (util.scandir, ...)
-- through _norns.execute; stable uses io.popen. Run them here for real
_norns = setmetatable({execute = function(cmd)
  local p = io.popen(cmd); local out = p:read('a'); p:close(); return out
end}, {__index = function() return function() end end})
norns = {pmap = {data = {}}, state = {data = os.tmpname() .. '_none/', -- no saved settings: previews start from the defaults
  mix = {}, shortname = 'temper'}, none = function() end, menu = {status = function() return false end}}
util = require 'util'; tab = require 'tabutil'; controlspec = require 'core/controlspec'
params = (require 'core/paramset').new()
params:add_control('monitor_level', 'monitor', controlspec.new(-math.huge, 6, 'db', 0, 0, 'dB'))

local R = dofile(PROJ .. '/test/raster_screen.lua')
screen = R.screen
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
math.randomseed(1)
for n, v in pairs({tm_in = 0.1, tm_wet = 0.08, tm_loop = 0.05, tm_listen = 0.1, tm_pos = 0.4, tm_gate = 0, tm_ring = 0.3}) do polls[n].cb(v) end
for _ = 1, 200 do polls.tm_listen.cb(math.random() * 0.15) end
local function dump(name)
  redraw()
  R.dump(OUT .. '/' .. name .. '.pgm')
end
-- scenarios: page index, alt, setup
params:set('tm_wet_on', 1); params:set('tm_loop_on', 1); params:set('tm_routing', 2)
params:set('tm_mix', 1)
local pages = {'home', 'wet', 'loop', 'clock', 'ramp', 'hidden', 'dips', 'source'}
for i, name in ipairs(pages) do
  enc(1, -10); enc(1, i - 1)
  dump(i .. '_' .. name)
  key(1, 1); dump(i .. '_' .. name .. '_alt'); key(1, 0)
end
params:set('tm_rt_time', 1); params:set('tm_rt_clock', 1)
enc(1, -10); enc(1, 4); dump('5_ramp_targets')
params:set('tm_ramp_sync', 2); params:set('tm_ramp_beats', 8); dump('5_ramp_clock')
params:set('tm_ramp_sync', 1)
params:set('tm_clock', 0); enc(1, -10); enc(1, 3); dump('4_clock_low')
-- stretch with the longest grain, playhead near the right edge: the grain box wraps to the left
params:set('tm_loop_mode', 3); params:set('tm_loop_length', 1)
polls.tm_pos.cb(0.9)
enc(1, -10); enc(1, 2); dump('3_loop_stretch_wrap')

-- the home page: playing (stretch, long labels), listening with slip, frozen + overdub
enc(1, -10); dump('1_home_stretch')
params:set('tm_loop_on', 0); params:set('tm_wet_mode', 3); params:set('tm_wet_modify', 0.5)
params:set('tm_loop_mode', 1); params:set('tm_clock', 0.6); params:set('tm_mix', 0.35)
dump('1_home_listening')
params:set('tm_wet_mode', 1); params:set('tm_loop_on', 1); params:set('tm_freeze', 1); params:set('tm_dub', 1)
params:set('tm_loop_mode', 2); polls.tm_pos.cb(0.3)
dump('1_home_frozen_dub')
