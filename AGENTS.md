# AGENTS.md: temper

Context for anyone (human or agent) resuming work on this project. Read it before changing code.
User-facing docs are in [README.md](README.md).

## What this is

**temper** is a norns script (Lua) with a custom SuperCollider engine. It is an independent re-imagining of the workflow in the Chase Bliss **MOOD MKII** pedal manual.

- **Wet channel:** reverb, delay and slip effects.
- **Micro-looper:** always listening, with env, tape and stretch modes.
- **CLOCK:** one global control that sets the virtual sample rate of every buffer process.

Ground rules:

- **No pedal to compare against.** The owner doesn't have one, so behavior follows the manual's descriptions and gets tuned by ear. There's nothing to A/B against.
- **No Chase Bliss/MOOD branding** in the script name, UI or engine. Describing the inspiration in the README is fine.
- **Target firmware:** norns stable **v2.9.4** (update 260102). A norns checkout sits next to this repo at `../norns`. It's at a 3.x beta commit, but tag `v2.9.4` exists, so read core source at that tag (`git show v2.9.4:path`).
- **norns conventions:** use the `noseda` skill in `.claude/skills/noseda/`.

## Layout

| Path | Role |
| --- | --- |
| `temper.lua` | entry script: params, keys/encoders, ramping, polls, engine sync (`apply()`), waveform history, UI clock |
| `lib/dsp.lua` | **pure** knob → engine-value mapping. No norns globals, so plain Lua can test it. All musical math lives here |
| `lib/screens.lua` | all drawing; receives a `view()` table and never changes state |
| `lib/Engine_Temper.sc` | the `Engine_Temper` CroneEngine. It must stay the **only** `.sc` file in the project |
| `test/` | desktop tests and tools. norns' script browser skips folders named exactly `test` |
| `README.md` | user docs: concept, controls, pages, options, testing |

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

- The mixer writes `listenBus` (what you hear, minus the loop).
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

**`apply()`** recomputes every derived engine value through `lib/dsp.lua` and sends only what changed (`sent` cache). Every param action calls it.

**Ramping.**

- `ramp_tick` runs on the 30 Hz UI clock and writes `state.mods[id]`.
- `eff(id)` returns the modulated value, so stored params are never overwritten.
- Bounce is a continuous LFO; ramp is a one-shot when the first channel turns on.

**UI loop.**

- One `clock.run` at 30 Hz drives ramping and redraws (every other tick, or when dirty).
- `redraw()` is wrapped in `pcall` so a drawing error logs once and can't freeze the UI.
- `fileselect` swaps the global `redraw` for a no-op, which is why the loop must call the global `redraw()`.

**Keys.**

- K1 held (past norns' ~0.25 s) is the alt layer.
- K2 and K3 act as footswitches: release before 0.35 s for tap, hold for freeze/dub, and the LATCH dip makes holds toggle.

**Encoders on binaries** go through `delta()`, which sets the value by turn direction. A plain `params:delta` on a binary toggles on every detent.

**Monitor.** `init` sets the system `monitor_level` to 0, because the engine supplies the dry signal. `cleanup` restores it.

**Waveform display.**

- While bypassed, the `tm_listen` poll is pushed into `state.hist` together with the virtual frames recorded in that tick.
- On engage, `history_wave(loopLen)` rebuilds exactly what the looper holds.
- Overdub updates columns as it goes.

### Screens (`lib/screens.lua`)

Pages: WET, LOOP, CLOCK, RAMP, HIDDEN, DIPS, SOURCE.

- **Header:** page name plus a subtitle, page dots and "ALT".
- **Footer:** the WET and LOOP "LEDs".
  - WET: pulses when frozen.
  - LOOP: blinks once per loop length while listening, pulses while overdubbing.

Rules learned the hard way:

- **Never call `string.format('%d', x)` with a computed float.** Lua 5.3 raises "no integer representation" (0.57*100). Use `pct()` or `math.floor(x + 0.5)`. This froze the script on the device.
- **Use the pixel-exact helpers** `frame()`, `diag()` and `text_mid()` for small precise shapes:
  - Cairo strokes at whole-pixel coordinates can round a pixel either way.
  - Non-45° short lines look crooked.
  - norns' `text_center` ignores the left bearing. `text_mid` uses `screen.text_extents`, which in v2.9.4 returns `w, h, x_bearing, y_bearing`.

## Testing

```sh
test/run_tests.sh ../norns
```

The runner has three stages:

1. **`test/test_dsp.lua`:** unit tests for `lib/dsp.lua`.
2. **`test/harness.lua`:** runs `temper.lua` against the **real** v2.9.4 paramset and controlspec code, exported with `git archive`. Screen, engine, clock and poll are stubs:
   - The screen stub rejects non-string text and NaN.
   - The engine stub rejects NaN/inf.
   - Clock is a manual scheduler.

   It covers init, every page and alt layer, every encoder, a sweep of every 0–1 knob through 101 positions on all pages, the wet × loop mode matrix, footswitch tap/hold/latch, routing gains, ramping, fileselect and file loading, cleanup, and binary encoders.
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

## Open items / ideas

- The owner is still testing on hardware. Expect more layout and sound feedback.
- **CPU on the norns Pi** hasn't been measured. If it xruns, the first candidate is the looper, which runs all three mode readers at once. Others: the reverb's 10 stereo taps plus two allpass chains, then interpolation choices.
- **Sound tuning** is by ear: reverb tap ratios and smear range, slip window range, env thresholds, the clock step set (`D.CLOCK_STEPS`).
- **Not implemented:** grid/arc support, MIDI clock sync of the ramp, external tempo sync, preset footswitch combos (norns PSETs cover presets).

## Working conventions

- **Where changes go:**
  - Mapping and math: `lib/dsp.lua`, with a unit test in `test/test_dsp.lua`.
  - Drawing: `lib/screens.lua`, checked with the renderer.
  - DSP: the engine, with a behavior check where possible.
- **Testing:** run `test/run_tests.sh ../norns` before handing changes over.
- **What to copy to the device after a change:**
  - Lua-only changes: copy the files and reload the script.
  - Engine changes: run SYSTEM > RESTART on norns.
- **When something fails on the device,** ask for the `journalctl` / maiden log.
