-- render every page (normal + alt) to PGM files with an approximate 3x5 font, for layout checks
-- usage: lua test/render_pages.lua <norns-v2.9.4-lua-export> <project dir> <out dir>
--        python3 test/render_sheet.py <out dir> sheet.png
math.pow = math.pow or function(a, b) return a ^ b end
math.log10 = math.log10 or function(x) return math.log(x, 10) end
_menu = {binarystates = {triggered = {}, on = {}}, rebuild_params = function() end}
local CORE, PROJ, OUT = arg[1], arg[2], arg[3]
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. package.path
_path = {audio = os.tmpname() .. '_a/', data = '/tmp/', code = PROJ .. '/'}
_norns = setmetatable({}, {__index = function() return function() end end})
norns = {pmap = {data = {}}, state = {data = '/tmp/', mix = {}, shortname = 'temper'}, none = function() end, menu = {status = function() return false end}}
util = require 'util'; tab = require 'tabutil'; controlspec = require 'core/controlspec'
params = (require 'core/paramset').new()
params:add_control('monitor_level', 'monitor', controlspec.new(-math.huge, 6, 'db', 0, 0, 'dB'))

-- 3x5 font
local F = {
  A='010101111101101',B='110101110101110',C='011100100100011',D='110101101101110',E='111100110100111',
  F='111100110100100',G='011100101101011',H='101101111101101',I='111010010010111',J='001001001101010',
  K='101101110101101',L='100100100100111',M='101111111101101',N='110101101101101',O='010101101101010',
  P='110101110100100',Q='010101101110011',R='110101110101101',S='011100010001110',T='111010010010010',
  U='101101101101111',V='101101101101010',W='101101111111101',X='101101010101101',Y='101101010010010',
  Z='111001010100111',['0']='111101101101111',['1']='010110010010111',['2']='110001010100111',
  ['3']='110001010001110',['4']='101101111001001',['5']='111100110001110',['6']='011100111101111',
  ['7']='111001010010010',['8']='111101111101111',['9']='111101111001110',['%']='101001010100101',
  ['.']='000000000000010',['-']='000000111000000',['+']='000010111010000',['>']='100010001010100',
  ['~']='000011110000000',[':']='000010000010000',['/']='001001010100100',['(']='010100100100010',[')']='010001001001010',
}
local W, H = 128, 64
local px = {}
for i = 1, W * H do px[i] = 0 end
local lvl, size, path, cx, cy = 15, 8, {}, 0, 0
local function set(x, y)
  x, y = math.floor(x + 0.5), math.floor(y + 0.5)
  if x >= 0 and x < W and y >= 0 and y < H then px[y * W + x + 1] = math.max(px[y * W + x + 1], lvl) end
end
local function seg(x1, y1, x2, y2)
  local n = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)
  for i = 0, n do set(x1 + (x2 - x1) * i / n, y1 + (y2 - y1) * i / n) end
end
local function glyph_text(x, y, s)
  local sc = size >= 16 and 2 or 1
  for i = 1, #s do
    local g = F[s:sub(i, i):upper()]
    if g then
      for r = 0, 4 do for c = 0, 2 do
        if g:sub(r * 3 + c + 1, r * 3 + c + 1) == '1' then
          for dy = 0, sc - 1 do for dx = 0, sc - 1 do set(x + (i - 1) * 4 * sc + c * sc + dx, y - 5 * sc + r * sc + dy) end end
        end
      end end
    end
  end
end
local function tw(s) local sc = size >= 16 and 2 or 1; return #s * 4 * sc - sc end
screen = {
  clear = function() for i = 1, W * H do px[i] = 0 end end, update = function() end,
  level = function(l) lvl = l end, aa = function() end, line_width = function() end,
  font_face = function() end, font_size = function(s) size = s end,
  move = function(x, y) cx, cy = x, y end,
  line = function(x, y) table.insert(path, {'l', cx, cy, x, y}); cx, cy = x, y end,
  rect = function(x, y, w, h) table.insert(path, {'r', x, y, w, h}) end,
  circle = function(x, y, r) table.insert(path, {'c', x, y, r}) end,
  arc = function(x, y, r, a1, a2)
    local n = 24
    for i = 0, n - 1 do
      local t1, t2 = a1 + (a2 - a1) * i / n, a1 + (a2 - a1) * (i + 1) / n
      table.insert(path, {'l', x + r * math.cos(t1), y + r * math.sin(t1), x + r * math.cos(t2), y + r * math.sin(t2)})
    end
  end,
  pixel = function(x, y) table.insert(path, {'p', x, y}) end,
  stroke = function()
    for _, p in ipairs(path) do
      if p[1] == 'l' then seg(p[2], p[3], p[4], p[5])
      elseif p[1] == 'r' then local x, y, w, h = p[2], p[3], p[4], p[5]; seg(x, y, x + w, y); seg(x + w, y, x + w, y + h); seg(x + w, y + h, x, y + h); seg(x, y + h, x, y)
      elseif p[1] == 'c' then for a = 0, 63 do local t = a / 64 * 2 * math.pi; set(p[2] + p[4] * math.cos(t), p[3] + p[4] * math.sin(t)) end
      elseif p[1] == 'p' then set(p[2], p[3]) end
    end
    path = {}
  end,
  fill = function()
    for _, p in ipairs(path) do
      if p[1] == 'r' then for yy = p[3], p[3] + p[5] - 1 do for xx = p[2], p[2] + p[4] - 1 do set(xx, yy) end end
      elseif p[1] == 'c' then for yy = -p[4], p[4] do for xx = -p[4], p[4] do if xx * xx + yy * yy <= p[4] * p[4] then set(p[2] + xx, p[3] + yy) end end end
      elseif p[1] == 'p' then set(p[2], p[3])
      elseif p[1] == 'l' then seg(p[2], p[3], p[4], p[5]) end
    end
    path = {}
  end,
  text = function(s) glyph_text(cx, cy, s) end,
  text_right = function(s) glyph_text(cx - tw(s), cy, s) end,
  text_center = function(s) glyph_text(cx - tw(s) / 2, cy, s) end,
  text_extents = function(s) return tw(s), 5, 0, -5 end,
}
engine = setmetatable({}, {__index = function() return function() end end})
clock = {run = function() return 1 end, sleep = function() end, cancel = function() end}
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
  local f = io.open(OUT .. '/' .. name .. '.pgm', 'wb')
  f:write(string.format('P5 %d %d 15\n', W, H))
  local t = {}
  for i = 1, W * H do t[i] = string.char(px[i]) end
  f:write(table.concat(t)); f:close()
end
-- scenarios: page index, alt, setup
params:set('tm_wet_on', 1); params:set('tm_loop_on', 1); params:set('tm_routing', 2)
params:set('tm_mix', 1)
local pages = {'wet', 'loop', 'clock', 'ramp', 'hidden', 'dips', 'source'}
for i, name in ipairs(pages) do
  enc(1, -10); enc(1, i - 1)
  dump(i .. '_' .. name)
  key(1, 1); dump(i .. '_' .. name .. '_alt'); key(1, 0)
end
params:set('tm_rt_time', 1); params:set('tm_rt_clock', 1)
enc(1, -10); enc(1, 3); dump('4_ramp_targets')
params:set('tm_clock', 0); enc(1, -10); enc(1, 2); dump('3_clock_low')
