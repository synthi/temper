# temper

temper is a two-channel texture machine for norns. It has a **wet channel** of real-time effects and an **always-listening micro-looper**. One **CLOCK** ties them together and sets the sample rate of everything.

<img src="docs/img/home.png" width="520" alt="temper's home page on the norns screen: the wet knobs, MIX and CLOCK, the loop knobs, and the looper's waveform">

New to temper? The [manual](MANUAL.md) explains how everything works, with sound recipes.

temper is an independent re-imagining of the workflow described in the Chase Bliss MOOD MKII manual. It shares no code, firmware or sound data with that pedal. It is not affiliated with Chase Bliss.

## Install

In maiden, run:

```sh
;install https://github.com/glassgarden/temper
```

Or install it manually: copy the repository to your `dust/code` folder.

Then:

1. Run **SYSTEM > RESTART** once, so SuperCollider compiles `lib/Engine_Temper.sc`.
2. Select `temper` from the script list.

temper mutes the system input **monitor** while it runs, because the engine supplies the dry signal itself (for MIX and DRY KILL). It doesn't change your saved monitor setting. When you leave the script, the monitor returns to that setting.

## Concept

- **CLOCK** is the virtual sample rate, from 64 kHz down to 2 kHz, in harmonised steps (octaves and fifths). Every delay line and loop is a buffer whose heads move at `clock / 64 kHz`. When you lower CLOCK, three things happen at once:
  - Stored audio drops in pitch.
  - Delays and loops get longer.
  - The engine decimates new audio, which adds stair-step aliasing ("computer noises").
- **Wet channel**
  - **reverb**: a cluster of taps. TIME sets size and decay. MODIFY smears the taps from multi-tap echo to reverb.
  - **delay**: TIME sets the delay time, and you can turn it without pitch bends. MODIFY sets feedback, with infinite feedback at the top of the knob.
  - **slip**: an auto-sampler. TIME sets how often it re-samples. MODIFY sets speed and direction in semitones (noon = neutral, right = forward, left = reverse, 0.5x to 2x).
- **Micro-looper**: it always records while bypassed. When you engage it, it loops what you just played. CLOCK sets the loop length: 1.3 s at 64 kHz, about 43 s at 2 kHz. The _loop length_ option can halve it.
  - **env**: incoming sound repeats the current slice (LENGTH = slice size, MODIFY = sensitivity).
  - **tape**: speed and direction in octaves (MODIFY: R4x … R.5x | .5x … 4x). LENGTH shortens the loop.
  - **stretch**: grains move through the loop slowly. MODIFY: max = no effect, noon = frozen, left = reverse. LENGTH = grain size.
- While bypassed, the looper records what you hear minus the loop. It records after the effects, at the MIX balance, so it can "catch" reverb trails. At MIX 100% with the wet channel on, it records only the wet. Overdubs record only the clean input.
- **ROUTING** sets only what feeds the wet channel while both channels are on (_in_, _in+loop_, _loop_). It doesn't change what the looper records.
- With **neither channel on**, temper is bypassed. The dry signal passes at full level whatever MIX says, and the looper records it. DRY KILL still removes the dry signal.
- Defaults: wet mode **delay**, loop mode **tape**, routing **in+loop**.

## Controls

| Control | Action                                                                  |
| ------- | ----------------------------------------------------------------------- |
| E1      | page: HOME, WET, LOOP, CLOCK, RAMP, HIDDEN, DIPS, SOURCE                |
| E2 / E3 | the page's two main controls                                            |
| hold K1 | alt layer (see below)                                                   |
| K2 tap  | wet channel on/off                                                      |
| K2 hold | freeze (with LATCH: hold to toggle)                                     |
| K3 tap  | micro-looper: play ↔ listen (when it listens, it records over the loop) |
| K3 hold | overdub (with LATCH: hold to toggle)                                    |

| Page                 | E2 / E3           | K1 + E1 / E2 / E3                      |
| -------------------- | ----------------- | -------------------------------------- |
| HOME                 | CLOCK / MIX       | routing / level balance / loop length  |
| WET                  | TIME / MODIFY     | mode / tone / stereo width             |
| LOOP                 | LENGTH / MODIFY   | mode / fade / direct micro-loop        |
| CLOCK                | CLOCK / MIX       | routing / level balance / loop length  |
| RAMP                 | period / waveform | free or clock / bounce or ramp / sweep |
| HIDDEN, DIPS, SOURCE | select / change   | —                                      |

On the SOURCE page, turn E3 on **file** to open the file browser in `dust/audio`.

## Pages

- **HOME**: the whole instrument at a glance, laid out like a pedal's top panel. You can perform from this page alone: K2 and K3 play the channels, E2 plays CLOCK and E3 plays MIX.
  - The wet channel's TIME and MODIFY are on the left. MIX and CLOCK are in the middle. The looper's LENGTH and MODIFY are on the right.
  - The title of each column is its mode, or FROZEN or OVERDUB while held.
  - The waveform between the WET and LOOP lights shows what the looper hears. When the loop plays, it shows the loop and its playhead.
- **WET**: a live drawing of the tap cluster, the echo train or the sliding grain windows. Each knob shows its value in real units (ms, feedback, semitones).
- **LOOP**: the loop waveform (built from what the looper actually heard), the playhead, and the env slice or stretch grain window. While the looper listens, the newest audio scrolls in from the right.
- **CLOCK**: the harmonised step ladder, kHz, loop length, routing diagram, MIX, and in / wet / loop meters.
- **RAMP**: the modulation shape with a moving dot, and the active targets. K1 + E1 makes the ramp follow the norns clock. E2 then sets the period in beats (1/4 to 32) instead of seconds, and a bouncing ramp stays locked to the beat. The tempo comes from `PARAMS > CLOCK` (internal, MIDI, Link or crow).
- **HIDDEN**: the hidden options.
- **DIPS**: all 16 dip switches, drawn as a switch bank.
- **SOURCE**: jack and/or audio file input.

## Hidden options

| Option            | What it does                                                                                                 |
| ----------------- | ------------------------------------------------------------------------------------------------------------ |
| tone              | hi-cut for the wet channel (darker)                                                                          |
| stereo width      | width of the SPREAD effect                                                                                   |
| level balance     | wet vs. loop loudness                                                                                        |
| direct micro-loop | blends the clean loop back in when the loop runs through the wet channel                                     |
| fade              | loop feedback while overdubbing (below 100% = loops fade like a delay)                                       |
| loop length       | full or half                                                                                                 |
| ramp waveform     | triangle, square, sine, random, smooth random                                                                |
| spread solo       | applies SPREAD to both channels, wet only or loop only                                                       |
| sync              | **loop to wet**: TIME sets the loop length. **wet to loop**: TIME steps through divisions of the loop length |

## Dip switches

- **Left bank (ramping):**
  - TIME, MODIFY (wet), CLOCK, MODIFY (loop), LENGTH and MIX pick which knobs the ramp moves.
  - BOUNCE: on = continuous. Off = a one-time ramp when the first channel turns on.
  - SWEEP: down = the knob sets the maximum. Up = the knob sets the minimum.
- **Right bank (customize):**

  | Switch   | Effect                                                                                                                                                                                           |
  | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
  | MISO     | mono in, stereo out                                                                                                                                                                              |
  | SPREAD   | per-mode stereo processing                                                                                                                                                                       |
  | LATCH    | holds (freeze/dub) latch                                                                                                                                                                         |
  | NO DUB   | overdub replaces the loop instead of adding to it                                                                                                                                                |
  | TRAILS   | wet tails continue to ring after bypass                                                                                                                                                          |
  | DRY KILL | removes the clean signal                                                                                                                                                                         |
  | SMOOTH   | the clock sweeps without steps                                                                                                                                                                   |
  | CLASSIC  | MK1-style flaws: clock noise, loops that wear out, ringy reverb, bendy delay time and aliased slip. Tape LENGTH chops the loop instead of shortening it. NO DUB mutes the loop while you overdub |

Every control is a norns param (`PARAMS > temper`), so you can MIDI-map all of them and save them in PSETs. PSETs don't save channel on/off, freeze and overdub.

temper remembers its last settings. It saves them when you leave the script and restores them on the next start, with the channels off (like a pedal). It also reloads the last audio file, but doesn't play it.

To start from the factory settings instead, set `PARAMS > temper > on start` to _defaults_. temper keeps your MIDI footswitch setup either way. The settings go to `dust/data/temper/last.pset`, not to a PSET slot.

A short splash plays on start. Any key or encoder skips it. To turn it off, use `PARAMS > temper > splash`.

## MIDI footswitches

A MIDI footswitch, pad or key can work exactly like K2 and K3. Tap for wet on/off or loop play/listen. Hold for freeze or overdub. LATCH applies too. Set it up in `PARAMS > temper > midi footswitches`:

- **device** and **channel** (_any_ or 1–16).
- **wet (K2)** and **loop (K3)**: _off_, a CC number or a note.
- **learn**: choose _wet (K2)_ or _loop (K3)_, then press the pedal. temper assigns the first CC or note that arrives, and learn switches itself off.

A CC counts as pressed at values 64 and up, and as released below 64. A note counts as pressed from note on to note off.

Use a **momentary** footswitch. A latching one sends "down" on one press and "up" on the next, which temper reads as a long hold.

For knobs, use norns' own mapping (`PARAMS > MAP`). You can map every temper control there.

## Sources

- **input** chooses the jack, a file, or both.
- Files can be mono or stereo, and they loop.
- If you choose a file while the input is _jack_, the input switches to _file_. When you restart temper or load a PSET, the input stays as you saved it.
- Turn on MISO for a mono instrument in the left input.

## As an effect for other scripts (fx mod)

temper also works as an effect in the [fx mod](https://github.com/sixolet/fx). You can then put the wet channel and the micro-looper on any script's output (insert), or on its send A or B. It works with the vehka/fx rack and with the v1 frameworks (sixolet/fx and the sonocircuit fork).

1. Install the fx mod in `dust/code/fx`.
2. Enable both **fx** and **temper** in **SYSTEM > MODS**, then run **SYSTEM > RESTART**.
3. Load any script. The effect's params are in the **fx temper** group of its PARAMS menu, and on the **SYSTEM > MODS > TEMPER** page.

The MODS page draws the script's own pages: WET, LOOP, CLOCK, RAMP, HIDDEN and DIPS.

| Control    | Action                                                                |
| ---------- | --------------------------------------------------------------------- |
| E2         | moves through every control, page by page. The selected one is bright |
| E3         | changes the selected control                                          |
| K3 on WET  | tap = wet on/off, hold = freeze                                       |
| K3 on LOOP | tap = play/listen, hold = overdub                                     |
| K3 on DIPS | flips the selected switch                                             |
| K2         | back                                                                  |

Until you place the effect, the page opens on **slot** (on the CLOCK page). Choose _insert_, _send a_ or _send b_ there. LATCH makes K3 holds toggle.

How the effect differs from the script:

- **MIX is the fx mod's dry/wet.** On a send there is no dry/wet (the page shows _send_), and the send level sets the amount. For DRY KILL, set the dry/wet to 100%.
- **The wet channel starts on**, so you hear the effect as soon as you place it.
- There's no file or jack source: the effect processes the script's audio. MISO still turns a mono left channel into stereo.
- The MIX ramp target doesn't exist, because MIX belongs to the fx mod. The other five targets work, and ramping runs inside SuperCollider.
- The ramp can't follow the norns clock. Its period is always in seconds.
- The effect has one copy (one set of loop and delay buffers).
- **CPU.** In the rack, only the selected wet mode runs. The v1 frameworks run all three at once, so the effect needs more CPU there. Its CPU use on a norns is not measured yet. Check the CPU meter before you stack it with other effects.

## Development

`test/run_tests.sh path/to/norns-checkout` runs the desktop tests. The sound checks need SuperCollider. [AGENTS.md](AGENTS.md) describes the code layout, the design and what the tests cover.
