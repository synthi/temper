# temper

A two-channel texture machine for norns: a **wet channel** of real-time effects and an **always-listening micro-looper**, tied together by one **CLOCK** that sets the sample rate of everything.

It is an independent re-imagining of the workflow described in the Chase Bliss MOOD MKII manual. It shares no code, firmware or sound data with that pedal and is not affiliated with Chase Bliss.

## Install

On maiden, run:

```sh
;install https://github.com/glassgarden/temper
```

or manually install by copying the repository to your `dust/code` folder.

1. Run **SYSTEM > RESTART** once, so SuperCollider compiles `lib/Engine_Temper.sc`.
2. Select `temper` from the script list.

temper mutes the system **monitor** level while it runs, because the engine supplies the dry signal itself (for MIX and DRY KILL). Your previous monitor level comes back when you leave the script.

## Concept

- **CLOCK** is the virtual sample rate, 64 kHz down to 2 kHz, in harmonised steps (octaves and fifths). Every delay line and loop is a buffer whose heads move at `clock / 64 kHz`. Lowering CLOCK does three things at once:
  - audio already stored drops in pitch;
  - delays and loops get longer;
  - new audio is decimated, adding stair-step aliasing ("computer noises").
- **Wet channel**
  - **reverb**: a cluster of taps. TIME sets size and decay; MODIFY smears the taps from multi-tap echo to reverb.
  - **delay**: TIME sets the delay time and changes without pitch bends; MODIFY sets feedback, with infinite feedback at the top of the knob.
  - **slip**: an auto-sampler. TIME sets how often it re-samples; MODIFY sets speed and direction in semitones (noon = neutral, right = forward, left = reverse, 0.5x to 2x).
- **Micro-looper**: always recording while bypassed. Engaging it loops what you just played. The loop length comes from CLOCK: 1.3 s at 64 kHz, about 43 s at 2 kHz, halved by the _loop length_ option.
  - **env**: incoming sound repeats the current slice (LENGTH = slice size, MODIFY = sensitivity).
  - **tape**: speed and direction in octaves (MODIFY: R4x … R.5x | .5x … 4x). LENGTH shortens the loop.
  - **stretch**: grains move through the loop slowly. MODIFY: max = no effect, noon = frozen, left = reverse. LENGTH = grain size.
- While bypassed, the looper records what you hear (wet effects included), so it can "catch" reverb trails. Overdubs record only the clean input.

## Controls

| Control | Action                                                                    |
| ------- | ------------------------------------------------------------------------- |
| E1      | page: WET, LOOP, CLOCK, RAMP, HIDDEN, DIPS, SOURCE                        |
| E2 / E3 | the page's two main controls                                              |
| hold K1 | alt layer (see below)                                                     |
| K2 tap  | wet channel on/off                                                        |
| K2 hold | freeze (with LATCH: hold to toggle)                                       |
| K3 tap  | micro-looper: play ↔ listen (bypassing starts re-recording over the loop) |
| K3 hold | overdub (with LATCH: hold to toggle)                                      |

| Page                 | E2 / E3           | K1 + E1 / E2 / E3                     |
| -------------------- | ----------------- | ------------------------------------- |
| WET                  | TIME / MODIFY     | mode / tone / stereo width            |
| LOOP                 | LENGTH / MODIFY   | mode / fade / direct micro-loop       |
| CLOCK                | CLOCK / MIX       | routing / level balance / loop length |
| RAMP                 | period / waveform | — / bounce or ramp / sweep            |
| HIDDEN, DIPS, SOURCE | select / change   | —                                     |

On the SOURCE page, turning E3 on **file** opens the file browser in `dust/audio`.

## Pages

- **WET**: the tap cluster, echo train or sliding grain windows, drawn live. Each knob shows its value in real units (ms, feedback, semitones).
- **LOOP**: the loop waveform (built from what the looper actually heard), the playhead, and the env slice or stretch grain window. While listening, the newest audio scrolls in from the right.
- **CLOCK**: the harmonised step ladder, kHz, loop length, routing diagram, MIX, and in / wet / loop meters.
- **RAMP**: the modulation shape with a moving dot and the active targets.
- **HIDDEN**: the hidden options.
- **DIPS**: all 16 dip switches, drawn as a switch bank.
- **SOURCE**: jack and/or audio file input.

## Hidden options

| Option            | What it does                                                                                                 |
| ----------------- | ------------------------------------------------------------------------------------------------------------ |
| tone              | hi-cut for the wet channel (darker)                                                                          |
| stereo width      | width of the SPREAD effect                                                                                   |
| level balance     | wet vs. loop loudness                                                                                        |
| direct micro-loop | blend the clean loop back in when it's routed through the wet channel                                        |
| fade              | loop feedback while overdubbing (below 100% = loops fade like a delay)                                       |
| loop length       | full or half                                                                                                 |
| ramp waveform     | triangle, square, sine, random, smooth random                                                                |
| spread solo       | apply SPREAD to both channels, wet only or loop only                                                         |
| sync              | **loop to wet**: TIME sets the loop length. **wet to loop**: TIME steps through divisions of the loop length |

## Dip switches

- **Left bank (ramping):**
  - TIME, MODIFY (wet), CLOCK, MODIFY (loop), LENGTH and MIX pick which knobs the ramp moves.
  - BOUNCE: on = continuous; off = a one-time ramp when the first channel turns on.
  - SWEEP: down = the knob sets the maximum; up = the knob sets the minimum.
- **Right bank (customize):**

  | Switch   | Effect                                                                                                                                                                            |
  | -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
  | MISO     | mono in, stereo out                                                                                                                                                               |
  | SPREAD   | per-mode stereo processing                                                                                                                                                        |
  | LATCH    | holds (freeze/dub) latch                                                                                                                                                          |
  | NO DUB   | overdub replaces the loop instead of adding to it                                                                                                                                 |
  | TRAILS   | wet tails ring out after bypass                                                                                                                                                   |
  | DRY KILL | removes the clean signal                                                                                                                                                          |
  | SMOOTH   | the clock sweeps without steps                                                                                                                                                    |
  | CLASSIC  | MK1-style flaws: clock noise, loops that wear out, ringy reverb, bendy delay time, aliased slip, tape LENGTH chops instead of shortening, NO DUB mutes the loop while overdubbing |

Every control is a norns param (`PARAMS > temper`), so all of them can be MIDI-mapped and saved in PSETs. Channel on/off, freeze and overdub are not saved.

## Sources

- **input** chooses the jack, a file, or both.
- Files can be mono or stereo, and they loop.
- Loading a file while the input is set to _jack_ switches the input to _file_.
- Turn on MISO for a mono instrument in the left input.

## Files

- `temper.lua`: params, controls, ramping, engine sync
- `lib/dsp.lua`: pure knob → DSP mapping (unit-testable)
- `lib/screens.lua`: all drawing
- `lib/Engine_Temper.sc`: the SuperCollider engine
- `test/`: desktop tests. norns' script browser ignores folders named `test`.

## Testing on a computer

```sh
test/run_tests.sh path/to/norns-checkout
```

The runner does three things:

- Unit-tests `lib/dsp.lua`.
- Runs `temper.lua` against the real norns v2.9.4 params code, with a stubbed screen, engine and clock. It goes through init, every page (normal and alt), the encoders, the footswitch taps, holds and latches, routing, ramping, file loading and cleanup.
- If SuperCollider is installed, it compiles the engine and renders a 24 s scripted performance on a dummy JACK server. It checks for NaN/inf, clipping and node leaks, then verifies the core behavior:
  - frozen delay, reverb and slip hold their level;
  - halving the clock drops a stored loop exactly one octave;
  - the loop period equals the loop length divided by the sample rate.

To preview the screen layout on a computer, `test/render_pages.lua` draws every page with an approximate font and `test/render_sheet.py` combines them into a PNG.
