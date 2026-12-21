-- temper as an effect for the norns fx mod (vehka/fx, sixolet/fx or the sonocircuit fork):
-- puts the wet channel and the micro-looper on any script's output (insert) or on its
-- send a / send b. Enable both "fx" and "temper" in SYSTEM > MODS, then restart.
-- The SuperCollider side is lib/FxTemper.sc. The effect's params appear in every script, in the
-- "fx temper" group, and on the SYSTEM > MODS > TEMPER page (lib/mod_menu.lua).

local mods = require 'core/mods'

local NAME = mods.this_name -- the folder name, normally "temper"
local SUBPATH = '/fx_temper' -- must match FxTemper.subPath

-- without the fx framework there's nothing to plug into: stay quiet rather than fail the mod load.
-- The SYSTEM > MODS page is registered either way, so it can say why.
local unavailable
if not util.file_exists(_path.code .. 'fx/lib/fx.lua') then
  unavailable = { 'needs the fx mod:', 'install it in dust/code/fx' }
elseif not mods.is_enabled('fx') then
  unavailable = { 'needs the fx mod:', 'enable fx, then restart' }
end
local page = require(NAME .. '/lib/mod_menu')(unavailable)
mods.menu.register(NAME, page)
if unavailable then
  print(NAME .. ': ' .. table.concat(unavailable, ' ') .. '; the temper effect is off')
  return {}
end

local Fx = require 'fx/lib/fx'
local D = require(NAME .. '/lib/dsp')

local function pct(p) return string.format('%d%%', math.floor(p:get() * 100 + 0.5)) end
local function knob(default) return controlspec.new(0, 1, 'lin', 0, default, '', 0.01) end

-- The effect's params. id = the SC control (FxTemper takes these values unconverted and maps
-- them as lib/dsp.lua does), so the defaults must match FxTemper.rackDefaults. Param IDs are
-- fx_temper_<id>; keep ids and option orders stable (PSET/PMAP).
local DECL = {
  -- the two channels (the pedal's footswitches)
  { id = 'wet_on', name = 'wet channel', type = 'binary', default = 1 },
  { id = 'freeze', name = 'freeze', type = 'binary', default = 0 },
  { id = 'loop_on', name = 'micro-looper', type = 'binary', default = 0 },
  { id = 'dub', name = 'overdub', type = 'binary', default = 0 },
  -- main
  { id = 'clock', name = 'clock', spec = knob(1), formatter = function(p)
    local smooth = params.lookup['fx_temper_smooth'] and params:get('fx_temper_smooth') == 1
    return string.format('%.1f kHz', D.clock_khz(p:get(), smooth))
  end },
  { id = 'routing', name = 'routing', type = 'option', options = D.ROUTINGS, default = 2 },
  -- wet channel
  { id = 'wet_mode', name = 'wet mode', type = 'option', options = D.WET_MODES, default = 2 },
  { id = 'wet_time', name = 'time', spec = knob(0.5), formatter = pct },
  { id = 'wet_modify', name = 'modify (wet)', spec = knob(0.5), formatter = pct },
  -- micro-looper
  { id = 'loop_mode', name = 'loop mode', type = 'option', options = D.LOOP_MODES, default = 2 },
  { id = 'loop_length', name = 'length', spec = knob(1), formatter = pct },
  { id = 'loop_modify', name = 'modify (loop)', spec = knob(0.6875), formatter = pct },
  -- hidden options
  { id = 'tone', name = 'tone', spec = knob(1), formatter = function(p)
    return string.format('%.1f kHz', D.tone_hz(p:get()) / 1000)
  end },
  { id = 'width', name = 'stereo width', spec = knob(0.5), formatter = pct },
  { id = 'balance', name = 'level balance', spec = knob(0.5), formatter = function(p)
    local b = p:get()
    if math.abs(b - 0.5) < 0.01 then return 'even' end
    if b < 0.5 then return string.format('wet +%d', math.floor((0.5 - b) * 200 + 0.5)) end
    return string.format('loop +%d', math.floor((b - 0.5) * 200 + 0.5))
  end },
  { id = 'direct', name = 'direct micro-loop', spec = knob(0), formatter = pct },
  { id = 'fade', name = 'fade', spec = knob(1), formatter = pct },
  { id = 'loop_half', name = 'loop length half', type = 'binary', default = 0 },
  { id = 'spread_solo', name = 'spread solo', type = 'option', options = { 'both', 'wet only', 'loop only' }, default = 1 },
  { id = 'sync', name = 'sync', type = 'option', options = { 'unsynced', 'loop to wet', 'wet to loop' }, default = 1 },
  -- ramping
  { id = 'ramp_period', name = 'ramp period', spec = controlspec.new(0.1, 60, 'exp', 0, 4, 's') },
  { id = 'ramp_wave', name = 'ramp waveform', type = 'option', options = D.RAMP_WAVES, default = 1 },
  { id = 'bounce', name = 'bounce', type = 'binary', default = 1 },
  { id = 'sweep', name = 'sweep', type = 'option', options = { 'bottom', 'top' }, default = 1 },
  { id = 'rt_time', name = 'ramp tim', type = 'binary', default = 0 },
  { id = 'rt_wmod', name = 'ramp wmd', type = 'binary', default = 0 },
  { id = 'rt_clock', name = 'ramp clk', type = 'binary', default = 0 },
  { id = 'rt_lmod', name = 'ramp lmd', type = 'binary', default = 0 },
  { id = 'rt_length', name = 'ramp len', type = 'binary', default = 0 },
  -- dip switches (DRY KILL is the fx mod's dry/wet at 100%)
  { id = 'miso', name = 'MISO (mono in)', type = 'binary', default = 0 },
  { id = 'spread', name = 'spread', type = 'binary', default = 0 },
  { id = 'latch', name = 'latch', type = 'binary', default = 0 }, -- the mods page's K3 only
  { id = 'nodub', name = 'no dub', type = 'binary', default = 0 },
  { id = 'trails', name = 'trails', type = 'binary', default = 1 },
  { id = 'smooth', name = 'smooth clock', type = 'binary', default = 0 },
  { id = 'classic', name = 'classic', type = 'binary', default = 0 },
}

-- vehka/fx (the rack) has a declarative API: it makes the group, slot, dry/wet ("fx_temper_mix")
-- and bypass itself, adds the params after the script's init, restores them and places the unit.
-- SC side: the native unit \temper (FxTemper.rackUnit).
if Fx.register then
  local unit = Fx.register { name = 'temper', title = 'fx temper', params = DECL }
  -- the mods page's live readings: tele is a control of the unit's synth, not a param
  local core = require 'fx/lib/core'
  page.telemetry = function(on) core.set('temper', 'tele', on and 1 or 0) end
  print(NAME .. ': registered with the fx rack')
  return unit
end

-- sixolet/fx and the sonocircuit fork (v1): our own params, added after the script's init
local FxTemper = Fx:new { subpath = SUBPATH }

local function send(key, val)
  osc.send({ 'localhost', 57120 }, SUBPATH .. '/set', { key, val })
end

page.telemetry = function(on) send('tele', on and 1 or 0) end

-- every param here except the slot's own pair, so they can be banged after the script's init
local ids = {}

function FxTemper:add_params()
  ids = {}
  params:add_group('fx_temper', 'fx temper', 2 + #DECL)
  -- slot ("fx_temper_slot") and its dry/wet ("fx_temper_slot_drywet", shown for insert only)
  self:add_slot('fx_temper_slot', 'slot')
  for _, p in ipairs(DECL) do
    local id = 'fx_temper_' .. p.id
    if p.type == 'option' then
      params:add_option(id, p.name, p.options, p.default)
    elseif p.type == 'binary' then
      params:add_binary(id, p.name, 'toggle', p.default)
    else
      params:add_control(id, p.name, p.spec, p.formatter)
    end
    params:set_action(id, function(v) send(p.id, v) end)
    table.insert(ids, id)
  end
end

-- After the script's init (its PSET loading and bang are done), so our values are sent here.
-- The name sorts after the fx mod's own "_fx mod post init", which builds the groups and adds the
-- "fx" separator. The slot is banged too: a new script starts at "none", which also clears a slot
-- left over from the previous script (its synth went with the old fx groups).
mods.hook.register('script_post_init', 'fx temper post init', function()
  FxTemper:add_params()
  for _, id in ipairs(ids) do params:lookup_param(id):bang() end
  params:lookup_param('fx_temper_slot_drywet'):bang()
  params:lookup_param('fx_temper_slot'):bang()
end)

return FxTemper
