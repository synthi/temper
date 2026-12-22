# AGENTS.md: temper

Context for anyone (human or agent) resuming work on this project. Read it before changing code.
User-facing docs are in [README.md](README.md).

## What this is

**temper** is a norns script (Lua) with a custom SuperCollider engine. It is an independent re-imagining of the workflow in the Chase Bliss **MOOD MKII** pedal manual.

- **Wet channel:** reverb, delay and slip effects.
- **Micro-looper:** always listening, with env, tape and stretch modes.
- **CLOCK:** one global control that sets the virtual sample rate of every buffer process.

It also ships as an **fx mod effect** (`lib/mod.lua`, `lib/FxTemper.sc`): the same sound as an insert or send for any script, with a SYSTEM > MODS page that reuses the script's screens.

Ground rules:

- **No pedal to compare against.** The owner doesn't have one, so behavior follows the manual's descriptions and gets tuned by ear. There's nothing to A/B against.
- **No Chase Bliss/MOOD branding** in the script name, UI or engine. Describing the inspiration in the README is fine.
- **Target firmware: both** norns stable **v2.9.4** (update 260102) **and master** (3.x, C++ matron). The owner's device follows master (2026-12-21). A norns checkout sits next to this repo at `../norns`; read stable at tag `v2.9.4` and master at `origin/main` (`git show <ref>:path`, `git fetch` first).
  - Use only APIs that behave the same on both. temper makes no shell calls (master routes `io.popen`/`os.execute`/`util.*` through the sidecar, `_norns.execute`), uses no routing functions (master-only, and `Script.clear` restores routing there), and `screen.text_extents` returns the same `w, h` on both (master's matron keeps the legacy return).
  - Anything master-only must be guarded with `norns.version.update` and keep the stable behaviour.
  - Master gives scsynth 64 MB of real-time memory (stable: 8 MB). FxTemper still allocates real `Buffer`s, which works on both.
- **norns conventions:** use the `noseda` skill in `.claude/skills/noseda/`.

## Layout

| Path | Role |
| --- | --- |
| `temper.lua` | entry script: params, keys/encoders, ramping, polls, engine sync (`apply()`), waveform history, UI clock |
| `lib/dsp.lua` | **pure** knob → engine-value mapping. No norns globals, so plain Lua can test it. All musical math lives here |
| `lib/screens.lua` | all drawing; receives a `view()` table and never changes state. Used by the script and the mods page |
| `lib/Engine_Temper.sc` | the `Engine_Temper` CroneEngine. Its **class methods hold all the DSP** (looper, reverb, delay, slip, `wetFront`, `fxOut`, `tame`, `sel2`); the engine's SynthDefs and the fx unit both call them |
| `lib/FxTemper.sc` | the fx mod unit: SC twin of `dsp.lua` (`*map` functions), in-synth ramping, the v1 single-synth graph, the rack unit plus its wet-mode nodes (`*rackListen`), rack registration, v1 plugin interface |
| `lib/mod.lua` | the fx mod's Lua side: the param declaration (`DECL`), rack or v1 registration |
| `lib/mod_menu.lua` | the SYSTEM > MODS > TEMPER page: builds a `view()` for `screens.lua` from the `fx_temper_*` params and telemetry |
| `test/` | desktop tests and tools. norns' script browser skips folders named exactly `test` |
| `docs/img/` | the manual's screen captures, made by `test/shots.py` (regenerate after a drawing change) |
| `README.md` | user docs: install, concept, controls, pages, options, fx effect, testing |
| `MANUAL.md` | the player's guide (2026-12-21): how each part works, recipes, troubleshooting. Standalone: it never refers to the pedal's manual. Keep it in step with behaviour changes |

## Architecture

### Engine (`lib/Engine_Temper.sc`)

**Virtual sample rate.** Every delay line and loop is a `Buffer` with `Phasor` heads advancing `rate` virtual samples per real sample, where `rate = clockKHz / 64` (1 = real time).

- Lowering `rate` slows heads that are already reading, so stored audio drops in pitch.
- Delays and loops get longer.
- New writes are decimated (BufWr to a floor index), which gives stair-step aliasing.
- Reads use no interpolation when `rate < 0.99`.

The stepped clock values are k/64, which is exact in binary.

**Synths.** All live in one flat group `grp` inside `context.xg`, in this order:

1. `temper_src`: jack in, MISO.
2. `temper_file1` or `temper_file2`: mono or stereo file player, created on load.
3. `temper_looper`.
4. Wet synth: one of `temper_reverb`, `temper_delay`, `temper_slip`. Switching modes builds a new synth and fades the old one out (`gate`).
5. `temper_mix`.

**Buses.** There are four private stereo buses: `srcBus`, `wetBus`, `loopBus`, `listenBus`.

- The mixer writes `listenBus` (what you hear, minus the loop: post-effects, at the MIX balance).
- With neither channel on the script is bypassed: `D.gains` gives dry 1 whatever MIX says (DRY KILL still applies), so the looper hears the dry (owner report, 2026-12-21: at MIX 100% with wet off it recorded nothing). The fx effect leaves bypass to the rack and doesn't do this; its looper always records dry + wet.
- Defaults since 2026-12-21: wet mode delay, loop mode tape, routing in+loop (script, `DECL` and `rackDefaults`; the engine starts in delay).
- The looper reads `listenBus` with `InFeedback` (one block late) while bypassed.

**Commands.** Generic setters, all format `sf` (key, value):

- `all` sets a control on every synth in `grp` (rate, classic, width).
- `wet`, `loop`, `mix`, `src` and `file` each set one synth.
- The engine keeps a Dictionary per target and re-applies it when it creates a synth (wet-mode change, file load).
- `file` doesn't store `t_restart`.
- Specific commands: `wet_mode i` (also zeroes that mode's buffer), `file_load s`, `file_clear`, `loop_clear`.

**Polls** (`tm_*`), fed by `SendReply` → `OSCFunc` → `meters` at 30 Hz:

| Poll | Value |
| --- | --- |
| `tm_pos` | playhead, 0–1 of the loop |
| `tm_gate` | env detector |
| `tm_ring` | ring-buffer head |
| `tm_in` | input amplitude |
| `tm_wet` | wet amplitude |
| `tm_loop` | loop amplitude |
| `tm_listen` | listen-bus amplitude |

**Buffers** (virtual frames):

| Buffer | Frames | Length at top clock | Length at 2 kHz |
| --- | --- | --- | --- |
| loop | 64000 | 1.33 s | 42.7 s |
| reverb | 131072 | | |
| delay | 131072 | | |
| slip | 262144 | | |

Slip windows are capped at 0.45 × the slip buffer because reverse 2x reads back two windows.

**Looper.**

- The ring head advances only while bypassed.
- On engage it latches `loopStart = ringHead - loopLen`.
- All three mode readers run at once and are crossfaded with `SelectX`, so you can switch modes without losing the loop.
- Overdub writes at the active mode's playhead (misplaced overdubs are intentional, as in the manual).
- Bypassing the looper again re-records over the oldest part of the loop: that's the manual's "replace".

**Feedback stability.** These are invariants; tests check them:

- `tame` = `(x*0.7).softclip/0.7`. It is exactly unity below about 0.7, so freeze and infinite feedback hold steady.
- The reverb recirculates **only its longest tap** through an allpass chain, whose gain is unity at all frequencies. Never put multi-tap sums or combs inside a feedback loop: they drop the loop gain below 1, or push it above.
- CLASSIC's comb is on the reverb **output** only.
- Frozen Slip stops the write head, so its forward grains must start a full window back.

**Mixer.** Only the effect paths go through `Limiter` (2 ms lookahead). The dry path stays latency-free.

### Lua (`temper.lua`)

**Params are the source of truth.** Every ID is prefixed `tm_`. Groups: main, wet channel, micro-looper, hidden options, ramping, dip switches, source.

- `tm_wet_on`, `tm_loop_on`, `tm_freeze` and `tm_dub` are binary toggles with `set_save(false)`.
- The dip switches are binary toggles.
- Keep existing IDs and option orders stable, because PSETs and PMAPs depend on them.
- **Last settings** (2026-12-21): `cleanup` writes every saved `tm_` param to `norns.state.data .. 'last.pset'` (own writer: `params:write` would include system params such as `monitor_level`, the user's mix). `init` reads it silently before `params:bang()`, so actions run once. `tm_startup` (1 last settings, 2 defaults) has `set_save(false)` so PSETs don't carry it, but the file always does. A restored file comes back with `tm_file_play` 0. Unknown ids and bad values are skipped (pcall), so they keep their defaults. Power loss without cleanup loses the session's changes. With `defaults`, only `SETUP` (startup, splash, MIDI footswitches) is restored.
- **The file param switches a jack input to file only when picked by hand** (2026-12-22): a restore keeps the saved `tm_src`. `state.restoring` covers `init`'s bang; `params.action_read` covers PSETs, which set `tm_src` before `tm_file`.

**`apply()`** recomputes every derived engine value through `lib/dsp.lua` and sends only what changed (`sent` cache). Every param action calls it.

**Ramping.**

- `ramp_tick` runs on the 30 Hz UI clock and writes `state.mods[id]`.
- `eff(id)` returns the modulated value, so stored params are never overwritten.
- Bounce is a continuous LFO; ramp is a one-shot when the first channel turns on.
- **Clock sync** (2026-12-21): `tm_ramp_sync` 2 takes the period from `tm_ramp_beats` (`RAMP_BEATS`, 1/4..32) × `clock.get_beat_sec()`. A bouncing ramp then reads its phase from `clock.get_beats()`, so it stays on the beat. The fx effect's ramp (in the synth) doesn't sync yet.

**Splash** (2026-12-21): `state.splash` holds its start time; for `SPLASH_TIME` (1.3 s) `view().splash` is 0..1 and `screens.lua` draws only `draw_splash` (the clock steps climbing 2 → 64 kHz while the name brightens, then the tagline). Any key or encoder ends it (`end_splash`): encoders are swallowed, keys still act, so K2/K3 play at once. `tm_splash` (on/off) is saved like `tm_startup`: in last.pset, not in PSETs. The harness dismisses it with `enc(1, 0)` where a test needs the first encoder.

**UI loop.**

- One `clock.run` at 30 Hz drives ramping and redraws (every other tick, or when dirty).
- `redraw()` is wrapped in `pcall` so a drawing error logs once and can't freeze the UI.
- **The file browser** (2026-12-22 owner report: it flashed, then the page came back). `fileselect.enter` sets `redraw` to a no-op, but then calls `norns.menu.init()`, which outside the menu runs `_menu.set_mode(false)` and puts `norns.script.redraw` back (v2.9.4 and master alike). A script that redraws on a timer then paints over the browser, which stays open underneath with the keys. So the loop skips drawing while `state.browsing` (set before `enter`, cleared in its callback). The harness's fileselect stub does what core does and checks nothing is drawn while it's open. Only temper opens the browser from its own page; from the PARAMS menu core keeps `redraw` off.

**Keys.**

- K2/K3 and the MIDI footswitches share `press(n)`/`release(n)`: one state per footswitch, so a key and a pedal pressed together tap once, and a resent CC 127 doesn't restart the hold.
- **MIDI footswitches** (2026-12-21): `tm_midi_dev`, `tm_midi_ch` (1 any, else channel + 1), `tm_midi_wet`/`tm_midi_loop` (one number each: 0 off, 1..128 CC 0..127, 129..256 note 0..127; CC >= 64 = down), `tm_midi_learn` (not saved; the next CC/note down is assigned). Knobs are left to PMAP.

- K1 held (past norns' ~0.25 s) is the alt layer.
- K2 and K3 act as footswitches: release before 0.35 s for tap, hold for freeze/dub, and the LATCH dip makes holds toggle.

**Encoders on binaries** go through `delta()`, which sets the value by turn direction. A plain `params:delta` on a binary toggles on every detent.

**Monitor.** `init` mutes the input monitor with `audio.level_monitor(0)`, because the engine supplies the dry signal. `cleanup` sets it back from `params:get('monitor_level')`. Never `params:set`/`set_raw('monitor_level')`: that writes the user's saved system mix (lesson from shallows/wilco). Mute **after** `params:bang()`: core's `monitor_level` is in the same paramset, and the bang re-runs its action, which turned the monitor back on (owner report, 2026-12-21; the harness's `monitor_level` now has core's action).

**Waveform display.**

- While bypassed, the `tm_listen` poll is pushed into `state.hist` together with the virtual frames recorded in that tick.
- On engage, `history_wave(loopLen)` rebuilds exactly what the looper holds.
- Overdub updates columns as it goes.

### fx mod effect (`lib/FxTemper.sc`, `lib/mod.lua`, `lib/mod_menu.lua`)

Built on the lessons of `../shallows` and `../wilco` (read their AGENTS.md before changing this). The owner's norns runs the **vehka/fx rack** (v2; checkout `../fx-vehka-v2`). The v1 frameworks (sixolet/fx and the sonocircuit fork, `../fx`) are supported too.

**SC side.**

- `FxTemper` never inherits from `FxBase` and never names `FxSetup`/`FxUnit` directly: it looks them up with `\Name.asClass`, because norns compiles every `.sc` under dust whether the mod is enabled or not.
- Rack: `FxUnit.register(\temper, {|in| FxTemper.unit(in)}, (title:, tail: 2, instances: 1))`. The rack wraps it with dry/wet (`fx_temper_mix`), bypass and fades. In a send chain the mix is 1.
- v1: duck-typed `addSynthdefs`/`listenOSC`/`handleSlot`, copied from wilco.
- **v1: one synth.** `*unit` is a single SynthDef, so all three wet modes run at once, on separate buffers. The unselected modes get no input, no feedback and no freeze, so they empty, as the engine's mode switch zeroes its buffer.
- **Rack: the unit plus one wet-mode node** (`*rackUnit`, `*wetDefs`, `*rackListen`), to save the unselected modes' CPU without touching fx v2. The owner doesn't want fx changed for one script: this uses only what the rack already does (one `fxu_temper` node per placement, node notifications).
  - The rack's unit runs the front end, the looper and the output. It writes the wet input, the loop and the mapped controls (`*wetBusOrder`, 18 values) to buses `tmIn`/`tmLoop`/`tmCtl`, and reads the wet back from `tmWet` with `InFeedback`, so the wet is **one block later than on v1** (64 samples; the rest nulls bit-identical, measured).
  - The unit announces its mode with `SendReply` `/temper_unit` at start and on each change. sclang (`*rackSays`) gives each unit node its buses (`/n_set`; until then they're -1, and the guards `b.max(0)`, `· (b >= 0)` write and read nothing) and starts `fxTemperWet<mode>` right after it.
  - A mode switch (`*rackSwitch`) starts the new mode's node (fade-in) and sets `sel` 0 on the old one, which releases over 0.3 s (doneAction 2). Switching back within that revives it. A wet buffer is zeroed as soon as no wet node uses it (`*rackZeroIdle`), so a mode always starts empty, as before.
  - `/n_off`/`/n_on` of a unit (the rack's bypass pause) pause and resume its wet nodes; `/n_end` frees them and the unit's buses. Two units can overlap while the rack crossfades a move: each has its own wet node and buses.
  - The OSCFuncs are fixed and need `server.notified` (warned otherwise). Don't put a `NamedControl` for these buses inside a `SynthDef.wrap`: it duplicates the wrapper's controls instead of sharing them.
- The listen path (what the bypassed looper records) goes through `LocalIn`/`LocalOut`, one block late as in the engine.
- **Buffers** are real `Buffer`s that sclang allocates once the server runs (`FxRack.do` on the rack, `addSynthdefs` on v1). Their numbers go to the synth as controls (`loopBuf`, `revBuf`, `dlyBuf`, `slipBuf`, default -1). Not `LocalBuf`: about 4.5 MB would come out of scsynth's real-time pool, which norns leaves at the default 8 MB for every unit. One set of buffers, so `instances: 1`.
- **Controls are the raw Lua param values**: knobs 0..1, options 1-based, binaries 0/1. `FxTemper.rackDefaults` holds their defaults.
  - The `*map` class methods are the SC twin of `lib/dsp.lua`. They work on Floats and UGens through `sel`/`pick`.
  - `test_map.scd` + `test_map.lua` check every function against dsp.lua over a grid of 3706 values. **Change both together.**
- **Ramping runs in the synth** (`*ramp`): a bounce LFO, or a one-shot when the effect goes from fully off to on. There are five targets: MIX is the rack's, so it can't be a target.
- **Telemetry:** a `\tele` control. While it's on, `SendReply` sends 30/s: pos, gate, ring, in, wet, loop, listen, ramp phase, ramp value, rate. `*relay` (made in `StartUp.add`, `.fix`) forwards it to matron as `/fx_temper/tele`.

**Lua side.**

- `mod.lua` registers the MODS page even when fx is missing, so the page can say why.
- With the rack, `Fx.register{name='temper', params=DECL}` makes the params `fx_temper_<id>`, and the rack sends raw values with `/fx/set temper <id> <value>`. On v1 we add the same params in a `script_post_init` hook.
- **Keep `DECL` ids, option orders and defaults stable** (PSET/PMAP). The defaults must equal `FxTemper.rackDefaults`; the mod harness checks this.
- Differences from the script:
  - MIX = the rack's dry/wet, and DRY KILL = dry/wet at 100%, so there's no DRY KILL dip;
  - `wet_on` defaults to 1;
  - no file/jack source; MISO is kept;
  - `latch` is used only by the page's K3.

**Mods page** (`mod_menu.lua`):

- It feeds `screens.lua` a `view()` whose accessors map `tm_x` to `fx_temper_x` (`tm_mix` to the rack's or v1's dry/wet param).
- E1 belongs to the system menu, so:
  - E2 walks a flat `ITEMS` list across pages (alt items show the alt layer);
  - E3 edits the selected item;
  - K3 is the page's footswitch (WET: wet/freeze; LOOP: loop/dub; DIPS: flip);
  - K2 goes back.
- `view.focus` dims everything except the selected control.
- It chains `osc.event` while open and restores it on close. Telemetry is on only while the page is open.
- With slot none, the page opens on the slot item (shown on the CLOCK page in place of the routing name).

**CPU** (NRT on this machine, 240 s, empty baseline subtracted): looper 1.15 s, reverb 1.2, slip 0.72, delay 0.34; the whole v1 unit 4.3, against wilco's unit at 1.3. wilco costs about 10–11 points on the owner's Pi (scsynth `/status`), so expect 35–45 points for v1. In the rack, with only the selected mode running (180 s renders, best of 5): reverb 3.68 → 2.83 s (−26%), delay 3.51 → 2.02 s (−47%), slip 3.54 → 2.14 s (−44%). Not yet measured on the device. Don't trade sound for CPU (the owner's rule for all these effects).

### Screens (`lib/screens.lua`)

Pages: HOME, WET, LOOP, CLOCK, RAMP, HIDDEN, DIPS, SOURCE. The mods page uses all of them except HOME and SOURCE (`mod_menu.lua` has its own page list).

- **HOME** (2026-12-21, the "signature" screen the owner asked for): the pedal's top panel. Three columns of two `panel_knob`s (r 6, label and value at x + 9): wet TIME/MODIFY, MIX/CLOCK (bright: E3/E2 play them, `ENC.HOME = ENC.CLOCK`), loop LENGTH/MODIFY (dim). Column titles are the modes (FROZEN/OVERDUB while held); held K1 swaps the middle to BAL and the loop's half length and lights the routing title. The footer's middle shows `mini_wave` (the `v.wave` columns squeezed to 72 px, playhead when playing) instead of kHz/routing.

- **Header:** page name plus a subtitle, page dots and "ALT".
- **Footer:** the WET and LOOP "LEDs".
  - WET: pulses when frozen.
  - LOOP: blinks once per loop length while listening, pulses while overdubbing.

Rules learned the hard way:

- **Never call `string.format('%d', x)` with a computed float.** Lua 5.3 raises "no integer representation" (0.57*100). Use `pct()` or `math.floor(x + 0.5)`. This froze the script on the device.
- **Animations faster than the redraw rate alias.** The slip windows moved at the grain rate and crept forward or backward depending on TIME (2026-12-21 report). Animate at a whole multiple of the real period that is slow enough for 15 fps (`SLIP_MIN_CYCLE`), and advance phases by elapsed time.
- **Circles:** `dot()` moves the pen to `(x + r, y)` before `screen.circle`, or cairo joins the current point to the arc with a stray line (lesson from shallows/wilco).
- **Use the pixel-exact helpers** `frame()`, `diag()` and `text_mid()` for small precise shapes:
  - Cairo strokes at whole-pixel coordinates can round a pixel either way.
  - Non-45° short lines look crooked.
  - norns' `text_center` ignores the left bearing. `text_mid` uses `screen.text_extents`, which returns `w, h` (v2.9.4 and master alike).

## Testing

```sh
test/run_tests.sh ../norns
```

The runner's stages:

1. **`test/test_dsp.lua`:** unit tests for `lib/dsp.lua`.
2. **`test/harness.lua`:** runs `temper.lua` against the **real** paramset and controlspec code of each core in `NORNS_REFS` (default `v2.9.4 origin/main`: stable and master), exported with `git archive`. The mod harness runs against each core too. `_norns.execute` really runs the command, since master's `util.scandir` uses it. Screen, engine, clock and poll are stubs:
   - The screen stub rejects non-string text and NaN.
   - The engine stub rejects NaN/inf.
   - Clock is a manual scheduler.

   It covers init, every page and alt layer (8 pages), every encoder, MIDI footswitches (learn, CC and note, tap/hold/latch, channel, device switch, key + pedal together), ramp clock sync, the home page's encoders, a sweep of every 0–1 knob through 101 positions on all pages, the wet × loop mode matrix, footswitch tap/hold/latch, routing gains, ramping, fileselect and file loading, cleanup, and binary encoders.
3. **SuperCollider**, if `sclang` is installed:
   - Compiles the engine with `test/sc/CroneEngineStub.sc.txt`. The `.txt` extension is deliberate: norns compiles every `.sc` under `dust/`, and a second `CroneEngine` class broke SuperCollider startup on the device. Never rename it to `.sc` in the repo.
   - `test_engine.scd` renders a 24 s scripted performance covering every mode and command. `analyze.py` then checks for no NaN/inf, a peak below 1 and per-segment levels.
   - `test_behaviour.scd` plus `behaviour_checks.py` check that:
     - frozen delay, reverb and slip hold their level;
     - trails off silences the wet channel;
     - a stored 440 Hz loop drops to exactly 220 Hz at rate 0.5;
     - the loop period equals loopLen/48000;
     - frozen slip pitch is correct (spectral peak; zero-crossing counts are fooled by overlapping grains).
   - Node count returns to its baseline after `free`.
4. **fx mod effect.** It needs fx checkouts: `FX_RACK` (default `../fx-vehka-v2`) and `FX_V1` (default `../fx`; its `upstream/main` is sixolet's original). Missing checkouts are skipped.
   - `test/mod_harness.lua <core> <proj> <fx> rack|v1 [preview dir]` loads `lib/mod.lua` against the real framework Lua. It checks:
     - every param exists, and its default equals `FxTemper.rackDefaults` (parsed from the .sc);
     - raw `/fx/set` values;
     - the slot from the page;
     - every control on every page, both ways;
     - K3 tap, hold and latch on WET and LOOP;
     - telemetry on and off, and `osc.event` chaining.

     With a preview dir it writes PGMs through `test/raster_screen.lua`.
   - `test_map.scd` + `test/test_map.lua`: the mapping parity described above.
   - `test_fx.scd` + `fx_checks.py`: an NRT render of `FxTemper.unit`, checking:
     - no NaN, peak below 1;
     - each mode sounds;
     - reverb freeze holds (1.5 s windows: the frozen taps beat slowly, so 1 s windows read as a fade);
     - the listening looper is silent;
     - loop pitch 440 Hz, then 220 Hz at clock 0.8;
     - everything on at once.
   - `test_fx_rack.scd` + `rack_checks.py`: native-unit registration and the def inside the rack's wrapper, with the reverb's wet node wired by hand, rendered at dry/wet 0.5.
   - `test_fx_rack_live.scd`: the real rack on a real server (dummy JACK, TCP): the wet node starts right after the unit, swaps on a mode change (both run for the 0.3 s release; a quick switch back keeps one), pauses and resumes with bypass, follows a move to another slot, and goes with the unit. The sound checks take the peak over 0.6 s (the source pulses at 2 Hz).
   - `test_fx_v1.scd`: registration, slots and `/set` on the fork and on the original.

**Screen captures** (the manual's pictures, 2026-12-21): close to what the OLED shows. `test/capture_pages.lua` runs temper's drawing on norns' real `lua/core/screen.lua` and records the `_norns.screen_*` calls (text_extents answered from the font's glyph metrics, as matron's legacy `int w, h`). `test/shots.py` replays them with cairo as v2.9.4's `screen.c` does: `norns.ttf` from `../norns/resources` through a private fontconfig (nothing installed), 8 px, aa off, 16 levels, written at 4x with a pixel grid. The scenes are at the end of `capture_pages.lua`.

```sh
uv run --no-project --with cairocffi --with pillow python -I test/shots.py ../norns . docs/img
```

It caught the LOOP page's ENV label touching the SLICE knob, which the approximate renderer below missed. The Lua step needs stdin closed (`< /dev/null`; shots.py does this): with an inherited stdin it blocked.

**Layout preview.** This renders every page, normal and alt, using an approximate 3×5 font with text advance about 4 px. The real font is a little wider, so leave margin.

```sh
lua test/render_pages.lua <v2.9.4 lua export> . out
python3 test/render_sheet.py out sheet.png
```

### Environment quirks (this WSL machine)

- **UDP:** packets larger than about 2 KB are silently dropped, which loses SynthDefs. The SC tests boot scsynth over **TCP on port 58123**. This is a quirk of the sandbox; norns itself is fine.
- **JACK:** the tests use `jackd --no-realtime -d dummy -r 48000 -p 512`. The runner starts and stops it.
- **apt:** SuperCollider and jackd2 were installed with apt on 2026-12-15. Use `DEBIAN_FRONTEND=noninteractive`, or jackd2's debconf prompt hangs the install.
- **Lua:** the local interpreter is 5.5 (norns runs 5.3). The harness shims `math.pow` and `math.log10`. Avoid 5.4+ syntax.
- **Not tested here:** hardware CPU, xruns, and how it feels to play.

## History and decisions

All on 2026-12-15:

1. **v0.1.0 built** from the manual.
   - The owner asked for nice per-parameter visuals, pages, audio-file input in addition to the jack (mono/stereo), and all dip switches and hidden options.
   - Deviations from the pedal: ramp speed is its own param (`tm_ramp_period`) instead of hijacking MIX; MIX can be a ramp target (it replaces the pedal's polarity switch); expression/CV is left to norns PMAP/MIDI.
2. **Engine bugs found by the tests, then fixed:**
   - Infinite feedback decayed (`tanh` tame).
   - Reverb freeze faded (multi-tap sum in the feedback loop).
   - Frozen slip read empty buffer.
   - CLASSIC's comb in the feedback loop ran away.
   - The mixer `Limiter` added latency to the dry signal.
3. **Device report: "SuperCollider fail".** The test stub `.sc` was being compiled on norns. It was renamed to `.sc.txt`.
4. **Device report: screen froze while changing smear.** Caused by `%d` with a float. All labels now round, `redraw` is pcall-guarded, and the harness sweeps every knob position.
5. **Layout feedback, now fixed:**
   - CLOCK: loop seconds overlapped the bars; the LP line was crooked; the box should read "WET" and be centered; MIX needed to fit beside the diagram.
   - RAMP: the target labels collided with the wave text.
   - LOOP: the status text sat under the playhead.

6. **On 2026-12-17: the fx mod version**, built on the lessons of shallows and wilco.
   - The engine's DSP moved into class methods, so the script and the fx unit share one copy. The render and behaviour numbers were unchanged.
   - The monitor is now muted with `audio.level_monitor`.
   - `dot()` moves the pen before drawing the circle.
   - `screens.lua` gained `v.focus`, `v.slot`, `v.mix_note` and `v.dip_split` for the mods page.
   - Tried and reverted: rounding the reverb's feedback delays to whole samples. A "freeze fades" reading turned out to be slow beating between the modulated taps.

7. **On 2026-12-21: delay TIME flutter fixed.** The owner reported small modulation-like artifacts while turning TIME in delay mode. The two read heads used to swap every 1/12 s, each swap a 40 ms crossfade, so a moving TIME blended two nearby delay times 12 times a second.
   - `*delayHeads` now swaps only when TIME has rested for 50 ms, or every 0.3 s during a long turn, with one 80 ms raised-cosine crossfade at a time.
   - Behaviour check F counts envelope dips on a steady sine while TIME turns: 8 dips before the fix, 0 after. It also checks the repeats land on the final time.

8. **On 2026-12-21: looper clicks and env jumps.** The owner reported clicks when stepping stretch LENGTH, and transient noise when env mode jumps to a slice.
   - **Root cause, in all modes:** `K2A.ar(engaged)` ramps over one control block. The ring head kept recording through the ramp after the loop start had latched, so the recorded seam sat up to a block away from the faded playback seam. That gave a click on every loop pass. `eng` and env's `gateA` are now one-sample steps (`K2A > 0.999`), and the output fades in from that same sample.
   - **Stretch:** grains run on one continuous phase. Each grain keeps its start and direction and reads at 1x, so LENGTH changes only how often grains start.
   - **Env:** 8 ms equal-power crossfades into and out of the slice. Slice repeats crossfade into their own start (sample-loop style) instead of 64-sample fades to zero.
   - **Tests:** `test_loop_clicks.scd` + `loop_clicks.py` (NRT, every mode, env with plucks) and behaviour check G (stretch LENGTH stepped). The old code clicked every pass; the new code is clean.
   - **Screen:** the loop page's slice/grain box wraps inside the waveform.

## Open items / ideas

- **fx effect on hardware:** untested. Check its CPU in the rack, the MODS page feel (E2 walking order, K3 footswitches) and the buffer allocation on boot. The buffers are allocated when the rack first builds; if the rack is rebuilt after a server reboot, check that they come back.

- The owner is still testing on hardware. Expect more layout and sound feedback.
- **CPU on the norns Pi** hasn't been measured. In the rack only the selected wet mode runs now; if it still xruns, the next candidate is the looper, which runs all three mode readers at once. Others: the reverb's 10 stereo taps plus two allpass chains, then interpolation choices.
- **Sound tuning** is by ear: reverb tap ratios and smear range, slip window range, env thresholds, the clock step set (`D.CLOCK_STEPS`).
- **Not implemented:** grid/arc support, MIDI clock sync of the ramp, external tempo sync, preset footswitch combos (norns PSETs cover presets).

## Working conventions

- **Where changes go:**
  - Mapping and math: `lib/dsp.lua`, with a unit test in `test/test_dsp.lua`.
  - Drawing: `lib/screens.lua`, checked with the renderer.
  - DSP: the engine's class methods, with a behavior check where possible. They are shared with the fx unit, so run the fx checks too.
  - A mapping change in `dsp.lua` needs the same change in `FxTemper`'s `*map` functions; the parity test fails otherwise.
- **Testing:** run `test/run_tests.sh ../norns` before handing changes over.
- **What to copy to the device after a change:**
  - Lua-only changes: copy the files and reload the script.
  - Engine or `FxTemper.sc` changes: run SYSTEM > RESTART on norns.
  - Using the fx effect: enable **fx** and **temper** in SYSTEM > MODS, then restart.
- **When something fails on the device,** ask for the `journalctl` / maiden log.
