-- a 128x64 raster with an approximate 3x5 font, standing in for norns' screen in layout
-- previews. local R = dofile('test/raster_screen.lua'); screen = R.screen; ...; R.dump(path)
-- writes a PGM (render_sheet.py makes a PNG sheet of them)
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
local screen = {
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

local function dump(file)
  local f = io.open(file, 'wb')
  f:write(string.format('P5 %d %d 15\n', W, H))
  local t = {}
  for i = 1, W * H do t[i] = string.char(px[i]) end
  f:write(table.concat(t)); f:close()
end

return {screen = screen, dump = dump}
