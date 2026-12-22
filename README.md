# temper

A two-channel texture machine for norns: a **wet channel** of real-time effects and an **always-listening micro-looper**, tied together by one **CLOCK** that sets the sample rate of everything.

<img src="docs/img/home.png" width="520" alt="temper's home page on the norns screen: the wet channel's knobs, MIX and CLOCK, the looper's knobs, and what the looper hears between the WET and LOOP lights">

New to temper? The [manual](MANUAL.md) explains how everything works, with sound recipes.

It is an independent re-imagining of the workflow described in the Chase Bliss MOOD MKII manual. It shares no code, firmware or sound data with that pedal and is not affiliated with Chase Bliss.

## Install

On maiden, run:

```sh
;install https://github.com/glassgarden/temper
```

or manually install by copying the repository to your `dust/code` folder.

1. Run **SYSTEM > RESTART** once, so SuperCollider compiles `lib/Engine_Temper.sc`.
2. Select `temper` from the script list.

temper mutes the system input **monitor** while it runs, because the engine supplies the dry signal itself (for MIX and DRY KILL). It doesn't change your saved monitor setting, and the monitor comes back when you leave the script.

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
- While bypassed, the looper records what you hear minus the loop: post-effects, at the MIX balance, so it can "catch" reverb trails. At MIX 100% with the wet channel on, it records only the wet. Overdubs record only the clean input.
- **ROUTING** sets only what feeds the wet channel while both channels are on (_in_, _in+loop_, _loop_); it doesn't change what the looper records.
- With **neither channel on**, temper is bypassed: the dry passes at full level whatever MIX says (DRY KILL still removes it), and the looper records it.
- Defaults: wet mode **delay**, loop mode **tape**, routing **in+loop**.

## Controls

| Control | Action                                                                    |
| ------- | ------------------------------------------------------------------------- |
| E1      | page: HOME, WET, LOOP, CLOCK, RAMP, HIDDEN, DIPS, SOURCE                  |
| E2 / E3 | the page's two main controls                                              |
| hold K1 | alt layer (see below)                                                     |
| K2 tap  | wet channel on/off                                                        |
| K2 hold | freeze (with LATCH: hold to toggle)                                       |
| K3 tap  | micro-looper: play ↔ listen (bypassing starts re-recording over the loop) |
| K3 hold | overdub (with LATCH: hold to toggle)                                      |

| Page                 | E2 / E3           | K1 + E1 / E2 / E3                     |
| -------------------- | ----------------- | ------------------------------------- |
| HOME                 | CLOCK / MIX       | routing / level balance / loop length |
| WET                  | TIME / MODIFY     | mode / tone / stereo width            |
| LOOP                 | LENGTH / MODIFY   | mode / fade / direct micro-loop       |
| CLOCK                | CLOCK / MIX       | routing / level balance / loop length |
| RAMP                 | period / waveform | free or clock / bounce or ramp / sweep |
| HIDDEN, DIPS, SOURCE | select / change   | —                                     |

On the SOURCE page, turning E3 on **file** opens the file browser in `dust/audio`.

## Pages

- **HOME**: the whole pedal at a glance, laid out like its top panel: the wet channel's TIME and MODIFY on the left, MIX and CLOCK in the middle (E3 and E2 play them here), the looper's LENGTH and MODIFY on the right. Each column is titled with its mode (FROZEN or OVERDUB while held), and between the WET and LOOP lights runs what the looper hears, or holds with its playhead once it plays. You can perform from this page alone: K2/K3 for the channels, E2/E3 for CLOCK and MIX.
- **WET**: the tap cluster, echo train or sliding grain windows, drawn live. Each knob shows its value in real units (ms, feedback, semitones).
- **LOOP**: the loop waveform (built from what the looper actually heard), the playhead, and the env slice or stretch grain window. While listening, the newest audio scrolls in from the right.
- **CLOCK**: the harmonised step ladder, kHz, loop length, routing diagram, MIX, and in / wet / loop meters.
- **RAMP**: the modulation shape with a moving dot and the active targets. K1 + E1 makes the ramp follow the norns clock: E2 then sets its period in beats (1/4 to 32) instead of seconds, and a bouncing ramp stays locked to the beat. The tempo comes from `PARAMS > CLOCK` (internal, MIDI, Link or crow).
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

temper remembers its last settings: they're saved when you leave the script and come back on the next start, with the channels off (like a pedal). A loaded audio file comes back loaded but stopped. Set `PARAMS > on start` to _defaults_ to start from the factory settings instead. The settings go to `dust/data/temper/last.pset`, not to a PSET slot.

## MIDI footswitches

A MIDI footswitch, pad or key can work exactly like K2 and K3: tap for wet on/off or loop play/listen, hold for freeze or overdub, and LATCH applies. Set it up in `PARAMS > temper > midi footswitches`:

- **device** and **channel** (_any_ or 1–16).
- **wet (K2)** and **loop (K3)**: _off_, a CC number or a note.
- **learn**: choose _wet (K2)_ or _loop (K3)_, then press the pedal. The first CC or note that arrives is assigned, and learn switches itself off.

A CC counts as pressed at values 64 and up, and released below 64; a note is pressed from note on to note off. Use a **momentary** footswitch: a latching one sends "down" on one press and "up" on the next, which reads as a long hold. For knobs, use norns' own mapping (`PARAMS > MAP`): every temper control can be mapped there.

## Sources

- **input** chooses the jack, a file, or both.
- Files can be mono or stereo, and they loop.
- Loading a file while the input is set to _jack_ switches the input to _file_.
- Turn on MISO for a mono instrument in the left input.

## As an effect for other scripts (fx mod)

temper also works as an effect in the [fx mod](https://github.com/sixolet/fx). The wet channel and the micro-looper can then sit on any script's output (insert) or on its send A or B. It works with the vehka/fx rack and with the v1 frameworks (sixolet/fx and the sonocircuit fork).

1. Install the fx mod in `dust/code/fx`.
2. Enable both **fx** and **temper** in **SYSTEM > MODS**, then run **SYSTEM > RESTART**.
3. Load any script. The effect's params are in its PARAMS menu, in the **fx temper** group, and on the **SYSTEM > MODS > TEMPER** page.

The MODS page draws the script's own pages: WET, LOOP, CLOCK, RAMP, HIDDEN and DIPS.

| Control    | Action                                                               |
| ---------- | -------------------------------------------------------------------- |
| E2         | walk through every control, page by page; the selected one is bright |
| E3         | change the selected control                                          |
| K3 on WET  | tap = wet on/off, hold = freeze                                      |
| K3 on LOOP | tap = play/listen, hold = overdub                                    |
| K3 on DIPS | flip the selected switch                                             |
| K2         | back                                                                 |

The page opens on **slot** (on the CLOCK page) while the effect isn't placed yet: choose _insert_, _send a_ or _send b_ there. LATCH makes K3 holds toggle.

How the effect differs from the script:

- **MIX is the fx mod's dry/wet.** On a send it has no dry/wet (the page shows _send_), and the send level sets the amount. Set the dry/wet to 100% for DRY KILL.
- **The wet channel starts on**, so the effect is audible as soon as it is placed.
- There's no file or jack source: the effect processes the script's audio. MISO still turns a mono left channel into stereo.
- The MIX ramp target doesn't exist, because MIX belongs to the fx mod. The other five targets work, and ramping runs inside SuperCollider.
- The effect has one copy (one set of loop and delay buffers).
- **CPU.** The effect runs all three wet modes at once, so it can switch between them without losing anything. Measured on a computer, it needs roughly twice the CPU of the temper script. Check the CPU meter on your norns before stacking it with other effects.

## Files

- `temper.lua`: params, controls, ramping, engine sync
- `lib/dsp.lua`: pure knob → DSP mapping (unit-testable)
- `lib/screens.lua`: all drawing
- `lib/Engine_Temper.sc`: the SuperCollider engine; its class methods hold the DSP, shared with the fx mod effect
- `lib/FxTemper.sc`, `lib/mod.lua`, `lib/mod_menu.lua`: the fx mod effect and its SYSTEM > MODS page
- `test/`: desktop tests. norns' script browser ignores folders named `test`.

## Testing on a computer

```sh
test/run_tests.sh path/to/norns-checkout
```

The runner does these things:

- Unit-tests `lib/dsp.lua`.
- Runs `temper.lua` against the real norns params code of both stable v2.9.4 and master, with a stubbed screen, engine and clock. It goes through init, every page (normal and alt), the encoders, the footswitch taps, holds and latches, routing, ramping, file loading and cleanup.
- If SuperCollider is installed, it compiles the engine and renders a 24 s scripted performance on a dummy JACK server. It checks for NaN/inf, clipping and node leaks, then verifies the core behavior:
  - frozen delay, reverb and slip hold their level;
  - halving the clock drops a stored loop exactly one octave;
  - the loop period equals the loop length divided by the sample rate.
- Tests the fx mod effect against checkouts of the fx mod beside this one (`../fx-vehka-v2` for the rack, `../fx` for v1; set `FX_RACK` or `FX_V1` for other locations, and missing ones are skipped):
  - `lib/mod.lua` and the MODS page run against the real framework Lua. They're checked for the params, the defaults the synth expects, the slot, every control on every page, and the K3 footswitches.
  - SuperCollider checks that its knob mapping matches `lib/dsp.lua` value for value, and renders the effect offline (freeze, every mode, loop pitch at half clock).
  - It also runs the effect inside the rack's wrapper and in both v1 frameworks.

To preview the screen layout on a computer, `test/render_pages.lua` draws every page with an approximate font and `test/render_sheet.py` combines them into a PNG.
