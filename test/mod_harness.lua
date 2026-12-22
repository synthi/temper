-- lib/mod.lua and the SYSTEM > MODS page (lib/mod_menu.lua) against the real norns paramset
-- and a real fx mod checkout: the vehka/fx rack (its core builds our params from DECL, as its
-- script_post_init does) or a v1 framework (our own post-init hook adds them).
-- usage: lua test/mod_harness.lua <norns core dir> <project dir> <fx checkout> <rack|v1> [preview dir]
local CORE, PROJ, FX, KIND, OUT = arg[1], arg[2], arg[3], arg[4], arg[5]
math.pow = math.pow or function(a, b) return a ^ b end
math.log10 = math.log10 or function(x) return math.log(x, 10) end
NOW = 100
_norns = { get_time = function() return math.floor(NOW), math.floor((NOW % 1) * 1e6) end,
  -- norns 3.x (master) runs core helpers' shell commands through _norns.execute
  execute = function(cmd) local p = io.popen(cmd); local out = p:read('a'); p:close(); return out end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }

-- dust/code layout: <code>/temper (this project) and <code>/fx
local CODE = os.tmpname() .. '.code/'
local DATA = os.tmpname() .. '.data/'
os.execute('mkdir -p "' .. CODE .. '" "' .. DATA .. '" && ln -s "' .. PROJ .. '" "' .. CODE .. 'temper" && ln -s "' .. FX .. '" "' .. CODE .. 'fx"')
_path = { code = CODE, data = DATA, dust = DATA }
norns = { state = { data = DATA, name = 'test' }, pmap = { data = {} } }
package.path = CODE .. '?.lua;' .. package.path
local ParamSet = require 'core/paramset'

local osc_out = {}
osc = { send = function(to, path, args) osc_out[#osc_out + 1] = { path, table.unpack(args or {}) } end }
audio = setmetatable({}, { __index = function() return function() end end })
softcut = setmetatable({}, { __index = function() return function() end end })

-- clock: a manual scheduler, so K3 holds can be timed
local now, tasks, nid = 0, {}, 0
clock = { get_tempo = function() return 120 end }
function clock.run(fn)
  nid = nid + 1
  local co = coroutine.create(fn)
  local t = { co = co, wake = now }
  tasks[nid] = t
  local ok, err, dur = coroutine.resume(co)
  if not ok then error(err) end
  if coroutine.status(co) == 'dead' then tasks[nid] = nil else t.wake = now + (dur or 0) end
  return nid
end
function clock.sleep(s) coroutine.yield('sleep', s) end
function clock.cancel(id) tasks[id] = nil end
local function advance(dt)
  now = now + dt
  NOW = NOW + dt
  for id, t in pairs(tasks) do
    if t.wake <= now then
      local ok, err, dur = coroutine.resume(t.co)
      if not ok then error(err) end
      if coroutine.status(t.co) == 'dead' then tasks[id] = nil else t.wake = now + (dur or 0) end
    end
  end
end

-- the script's own osc handler, which the page must chain and give back
local script_osc = {}
local function script_event(path) script_osc[#script_osc + 1] = path end
local hooks = {}
local enabled = { fx = true }
local menu, exited = nil, 0
package.loaded['core/mods'] = {
  this_name = 'temper',
  is_enabled = function(n) return enabled[n] == true end,
  is_loaded = function(n) return enabled[n] == true end,
  hook = { register = function(which, name, fn) hooks[which .. ':' .. name] = fn end },
  menu = {
    register = function(name, m) assert(name == 'temper'); menu = m end,
    redraw = function() menu.redraw() end,
    exit = function() exited = exited + 1 end,
  },
}

-- screen: valid levels and text, no NaNs; or the raster, for previews
local texts = {}
local checking = setmetatable({
  text_extents = function(t) return #tostring(t) * 4, 5, 0, -5 end,
}, { __index = function(_, k) return function(...)
  local a = { ... }
  if k == 'level' then assert(math.type(a[1]) == 'integer' and a[1] >= 0 and a[1] <= 15, 'bad level ' .. tostring(a[1])) end
  for i, v in ipairs(a) do
    if type(v) == 'number' then assert(v == v and v ~= math.huge and v ~= -math.huge, 'bad number to screen.' .. k) end
    if k:find('^text') and k ~= 'text_extents' then assert(type(v) == 'string', 'screen.' .. k .. ' got ' .. type(v)) end
  end
  if k:find('^text') then texts[#texts + 1] = a[1] end
end end })
screen = checking
local R = OUT and dofile(PROJ .. '/test/raster_screen.lua')
local function draw(name)
  texts = {}
  menu.redraw()
  if R and name then
    screen = R.screen
    menu.redraw()
    R.dump(OUT .. '/' .. name .. '.pgm')
    screen = checking
  end
  return table.concat(texts, ' | ')
end

local function load_mod()
  for k in pairs(package.loaded) do if k:find('^temper/') or k:find('^fx/') then package.loaded[k] = nil end end
  hooks = {}
  return require 'temper/lib/mod'
end

-- fx mod not enabled: the mod loads, registers nothing, and the page says why
enabled.fx = false
params = ParamSet.new()
load_mod()
assert(next(hooks) == nil, 'hooks registered without the fx mod')
assert(draw('m0_nofx'):find('enable fx'), 'menu should say fx is off')
menu.enc(2, 1); menu.enc(3, 1); menu.key(3, 1); menu.key(3, 0); menu.key(2, 1)
assert(exited == 1, 'K2 should exit')
print('OK quiet without the fx mod enabled; the page says why')

enabled.fx = true
params = ParamSet.new() -- no script running yet
local unit = load_mod()
assert(draw():find('no script'), 'the page should ask for a script')
menu.enc(2, 1); menu.enc(3, 1); menu.key(3, 1); menu.key(3, 0)

local function last_set(key)
  for i = #osc_out, 1, -1 do
    local m = osc_out[i]
    if KIND == 'rack' and m[1] == '/fx/set' and m[2] == 'temper' and m[3] == key then return m[4] end
    if KIND == 'v1' and m[1] == '/fx_temper/set' and m[2] == key then return m[3] end
  end
end

-- a script starts: the framework adds our params after its init
params = ParamSet.new()
if KIND == 'rack' then
  local core = require 'fx/lib/core'
  assert(core.units.temper == unit and not unit.legacy, 'not a native rack unit')
  core.enabled = true
  core.add_params()
else
  local post = hooks['script_post_init:fx temper post init']
  assert(post, 'post init hook missing')
  post()
end
local DECL_IDS = { 'wet_on', 'freeze', 'loop_on', 'dub', 'clock', 'routing', 'wet_mode', 'wet_time',
  'wet_modify', 'loop_mode', 'loop_length', 'loop_modify', 'tone', 'width', 'balance', 'direct',
  'fade', 'loop_half', 'spread_solo', 'sync', 'ramp_period', 'ramp_wave', 'bounce', 'sweep',
  'rt_time', 'rt_wmod', 'rt_clock', 'rt_lmod', 'rt_length', 'miso', 'spread', 'latch', 'nodub',
  'trails', 'smooth', 'classic' }
for _, id in ipairs(DECL_IDS) do assert(params.lookup['fx_temper_' .. id], 'missing param fx_temper_' .. id) end
assert(params.lookup['fx_temper_slot'], 'no slot param')
local MIX = KIND == 'rack' and 'fx_temper_mix' or 'fx_temper_slot_drywet'
assert(params.lookup[MIX], 'no dry/wet param ' .. MIX)
-- the defaults must be FxTemper.rackDefaults (the synth's control defaults)
local SC_DEFAULTS = {}
for line in io.lines(PROJ .. '/lib/FxTemper.sc') do
  if line:find('rackDefaults = %(') then SC_DEFAULTS.on = true end
  if SC_DEFAULTS.on then
    for k, v in line:gmatch('([%a_]+): ([%d.]+)') do SC_DEFAULTS[k] = tonumber(v) end
    if line:find('%);') then SC_DEFAULTS.on = nil end
  end
end
for _, id in ipairs(DECL_IDS) do
  if id ~= 'latch' then
    local want = SC_DEFAULTS[id]
    assert(want, 'no SC default for ' .. id)
    assert(math.abs(params:get('fx_temper_' .. id) - want) < 1e-9, id .. ' default ' .. params:get('fx_temper_' .. id) .. ' but SC ' .. want)
  end
end
print('OK ' .. KIND .. ' params: ' .. #DECL_IDS .. ' declared, defaults match the synth', params:string('fx_temper_clock'), params:string('fx_temper_tone'))

osc_out = {}
params:set('fx_temper_wet_mode', 3)
params:set('fx_temper_wet_time', 0.25)
assert(last_set('wet_mode') == 3 and math.abs(last_set('wet_time') - 0.25) < 1e-6, 'raw values under the SC control names')
print('OK values go to SC raw, under the control names')

-- the page: telemetry and the script's osc handler
osc.event = script_event
osc_out = {}
menu.init()
assert(last_set('tele') == 1, 'telemetry not switched on')
assert(osc.event ~= script_event, 'page did not chain osc.event')
osc.event('/some/script/path', {})
assert(script_osc[1] == '/some/script/path', 'script osc not passed on')
assert(draw('m1_slot'):find('no slot'), 'with no slot, the page should start on it')
-- E3 on the slot: insert
for _ = 1, 3 do menu.enc(3, 1) end
assert(params:get('fx_temper_slot') == 4, 'slot not insert')
if KIND == 'rack' then
  local placed = false
  for _, m in ipairs(osc_out) do if m[1] == '/fx/slot' and m[4] == 'temper' then placed = true end end
  assert(placed, 'insert did not place the unit in the rack')
end
print('OK slot from the page')

-- readings arrive: 30 a second while listening, then the loop engages
local function tele(t)
  osc.event('/fx_temper/tele', { t.pos or 0.3, t.gate or 0, 0.5, t.inp or 0.1, t.wet or 0.08, t.loop or 0.05,
    t.listen or 0.1, t.phase or 0.25, t.value or 0.6, t.rate or 1 })
end
for i = 1, 120 do NOW = NOW + 1 / 30; tele { listen = 0.05 + 0.1 * math.sin(i / 7) ^ 2 } end

-- walk every control: E3 both ways, drawing each step
local seen_pages = {}
menu.enc(2, -100)
for step = 1, 60 do
  for _, d in ipairs { 1, 1, -1, 5, -5, 50, -50 } do
    menu.enc(3, d)
    tele {}
    local t = draw()
    seen_pages[t:match('^[A-Z]+') or '?'] = true
  end
  menu.enc(2, 1)
end
for _, p in ipairs { 'WET', 'LOOP', 'CLOCK', 'RAMP', 'HIDDEN', 'DIPS' } do assert(seen_pages[p], 'page not reached: ' .. p) end
print('OK every control on every page, both ways')

-- reset to a playable state
params:set('fx_temper_slot', 4)
for _, id in ipairs { 'wet_on', 'freeze', 'loop_on', 'dub', 'latch', 'smooth', 'classic', 'spread' } do
  params:set('fx_temper_' .. id, id == 'wet_on' and 1 or 0)
end
params:set('fx_temper_clock', 1)

-- K3 on the WET page: tap = wet on/off, hold = freeze (momentary; latched with LATCH)
menu.enc(2, -100); menu.enc(2, 1) -- WET time
menu.key(3, 1); advance(0.1); menu.key(3, 0)
assert(params:get('fx_temper_wet_on') == 0, 'tap should switch wet off')
menu.key(3, 1); advance(0.1); menu.key(3, 0)
assert(params:get('fx_temper_wet_on') == 1, 'tap should switch wet on')
menu.key(3, 1); advance(0.5)
assert(params:get('fx_temper_freeze') == 1, 'hold should freeze')
draw('m2_wet_frozen')
menu.key(3, 0)
assert(params:get('fx_temper_freeze') == 0, 'release should unfreeze')
params:set('fx_temper_latch', 1)
menu.key(3, 1); advance(0.5); menu.key(3, 0)
assert(params:get('fx_temper_freeze') == 1, 'latched hold should stay frozen')
menu.key(3, 1); advance(0.5); menu.key(3, 0)
assert(params:get('fx_temper_freeze') == 0, 'second latched hold should unfreeze')
params:set('fx_temper_latch', 0)
print('OK K3 on WET: tap on/off, hold freeze, latch')

-- K3 on the LOOP page: tap engages the loop (the waveform is captured), hold overdubs
menu.enc(2, 5) -- LOOP length
menu.key(3, 1); advance(0.1); menu.key(3, 0)
assert(params:get('fx_temper_loop_on') == 1, 'tap should engage the loop')
for i = 1, 40 do NOW = NOW + 1 / 30; tele { pos = (i / 40) % 1 } end
local t = draw('m3_loop_playing')
assert(t:find('playing'), 'loop page should say playing: ' .. t)
menu.key(3, 1); advance(0.5)
assert(params:get('fx_temper_dub') == 1, 'hold should overdub')
for i = 1, 20 do NOW = NOW + 1 / 30; tele { pos = i / 20, inp = 0.3 } end
assert(draw('m4_loop_dub'):find('OVERDUB'), 'loop page should say OVERDUB')
menu.key(3, 0)
assert(params:get('fx_temper_dub') == 0, 'release should stop overdub')
menu.key(3, 1); advance(0.1); menu.key(3, 0)
assert(params:get('fx_temper_loop_on') == 0, 'tap should release the loop')
print('OK K3 on LOOP: tap play/listen, hold overdub')

-- previews of every page
params:set('fx_temper_loop_on', 1)
params:set('fx_temper_rt_clock', 1); params:set('fx_temper_rt_time', 1)
local shots = { { 2, 'm5_wet_time' }, { 4, 'm6_wet_tone_alt' }, { 7, 'm7_loop_len' }, { 11, 'm8_clock_slot' },
  { 13, 'm9_clock_mix' }, { 15, 'mA_clock_bal_alt' }, { 17, 'mB_ramp' }, { 19, 'mC_ramp_alt' },
  { 23, 'mD_hidden' }, { 32, 'mE_dips' } }
for _, s in ipairs(shots) do
  menu.enc(2, -100); menu.enc(2, s[1] - 1)
  tele { value = 0.4, phase = 0.4 }
  draw(s[2])
end
params:set('fx_temper_slot', 2)
menu.enc(2, -100); menu.enc(2, 12)
assert(draw('mF_clock_send'):find('send'), 'MIX on a send should say so')

-- stale readings: the page falls back to params, still draws
NOW = NOW + 5
draw()

-- close: telemetry off, osc.event given back
osc_out = {}
menu.deinit()
assert(last_set('tele') == 0, 'telemetry not switched off')
assert(osc.event == script_event, 'osc.event not restored')

-- something else hooks osc.event on top of the page's handler while it's open: another input chains
-- again without a loop, and after the page closes the script still gets its messages, once each
do
  local got = 0
  osc.event = function() got = got + 1 end
  menu.init()
  local ours = osc.event
  local hook = function(...) ours(...) end
  osc.event = hook
  menu.enc(2, 0)
  osc.event('/some/script/path', {}); assert(got == 1, 'hooked on top: script osc came ' .. got .. ' times')
  menu.deinit()
  assert(osc.event == hook, 'deinit should leave the hook on top')
  osc.event('/some/script/path', {}); assert(got == 2, 'after close the script lost its osc')
  -- closed while hooked, with no input in between; then opened and closed again
  osc.event = function() got = got + 1 end
  menu.init(); ours = osc.event; osc.event = hook; menu.deinit()
  osc.event('/some/script/path', {}); assert(got == 3, 'closed under a hook: the script lost its osc')
  menu.init(); osc.event('/some/script/path', {}); assert(got == 4, 'opened again: ' .. got)
  menu.deinit(); osc.event('/some/script/path', {}); assert(got == 5 and osc.event == hook, 'closed again: ' .. got)
  print('OK a hook on top of the page: the script keeps its osc')
end
os.execute('rm -rf "' .. CODE .. '" "' .. DATA .. '"')
print('OK ' .. KIND .. ' harness')
