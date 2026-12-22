# temper manual

temper is two instruments in one, sharing a clock:

- the **wet channel**, an effect you play through: **reverb**, **delay** or **slip**;
- the **micro-looper**, which is always recording, so you can loop what you *just* played;
- **CLOCK**, the sample rate of both. Turning it down slows, lengthens and roughens everything at once.

<img src="docs/img/home.png" width="520" alt="the home page: wet knobs, MIX and CLOCK, loop knobs, and the looper's waveform between the WET and LOOP lights">

```
input ──┬──────────────────────────────── dry ──┐
        ├──> WET CHANNEL ─────────────── wet ──┼── MIX ──> out
        └──> MICRO-LOOPER ───────────── loop ──┘
              (records what you hear while it waits)
```

## First five minutes

1. Play something into norns. You hear it dry: both channels are off, and temper passes your signal untouched.
2. **K2** turns the wet channel on (delay by default). **E3** on the home page sets MIX: left is all dry, right is all effect.
3. Play a phrase, then tap **K3**: the last 1.3 seconds of what you heard start looping.
4. Turn **E2** (CLOCK) down a few steps: the loop drops in pitch and slows, the delay stretches, and new sound gets grainy.
5. Hold **K2**: the delay freezes and repeats forever while you play over it. Let go to release it.
6. Tap **K3** again: the looper goes back to listening. The next tap loops whatever is newest.

## Controls

| Control | What it does |
| --- | --- |
| E1 | change page |
| E2 / E3 | the page's two main controls |
| hold K1 | the alt layer: E1, E2 and E3 change the page's second set of controls |
| K2 tap | wet channel on/off |
| K2 hold | freeze the wet channel while held |
| K3 tap | looper: play ↔ listen |
| K3 hold | overdub while held (while listening, it starts the loop and overdubs at once) |

The **home page** shows all six main knobs, laid out like a pedal: the wet channel's on the left, MIX and CLOCK in the middle, the looper's on the right. E2 plays CLOCK and E3 plays MIX, so you can perform from this page alone. The other pages edit one part in depth: WET, LOOP, CLOCK, RAMP, the hidden options (HIDDEN), the dip switches (DIPS) and the input (SOURCE).

temper opens with a one-second splash, the clock climbing to full speed. Any key or encoder skips it, and PARAMS > temper > splash turns it off.

The two lights at the bottom work like footswitch LEDs:

- **WET** is lit while the wet channel is on and pulses while frozen.
- **LOOP** blinks once per loop length while it listens, stays lit while it plays and pulses while you overdub.

## CLOCK

CLOCK is the sample rate of every delay line and loop, from 64 kHz down to 2 kHz. It moves in musical steps: each step is an octave or a fifth. Turning it down:

- **lowers the pitch** of audio already stored, as if a tape slowed down;
- **lengthens** delays and loops: the loop grows from 1.3 s at 64 kHz to about 43 s at 2 kHz;
- **roughens** new sound with aliasing, the "computer noise" of low sample rates.

The SMOOTH dip switch lets CLOCK sweep without steps, for pitch bends.

<img src="docs/img/clock.png" width="420" alt="the CLOCK page: 32 kHz, the loop length, the step ladder, the routing diagram and MIX with level meters">

The CLOCK page shows the rate, the loop length it gives, and the step ladder. Beside them are the routing diagram (what feeds the wet channel) and MIX, with meters for the input, the wet channel and the loop.

## The wet channel

Each mode has two knobs, TIME and MODIFY. The times below are at full CLOCK; lower CLOCK stretches them.

| Mode | TIME | MODIFY | Hold K2 |
| --- | --- | --- | --- |
| **reverb** | room size and decay, 25 ms to 1.25 s | smear: from distinct echoes (left) to a smooth wash (right) | the reverb holds its sound forever |
| **delay** | delay time, 25 ms to 1.3 s; turning it doesn't bend the pitch | feedback; the top of the knob repeats forever | the repeats loop without fading, and new playing stays out |
| **slip** | how often it grabs a new sample, 20 ms to 2 s | playback speed: noon plays at normal speed, right plays faster forward, left plays reversed; each side reaches half or double speed (an octave) | it stops grabbing and keeps replaying the last sample |

<table><tr><td><img src="docs/img/wet_reverb.png" width="270" alt="the WET page in reverb mode"><br><sub>reverb: the taps and their echoes</sub></td><td><img src="docs/img/wet_delay.png" width="270" alt="the WET page in delay mode"><br><sub>delay: the repeats fading</sub></td><td><img src="docs/img/wet_slip.png" width="270" alt="the WET page in slip mode"><br><sub>slip: two sample windows; arrows show direction</sub></td></tr></table>

With **TRAILS** on (the default), the effect rings out after you switch it off. With TRAILS off, it stops at once.

## The micro-looper

While it **listens**, the looper keeps recording a running window of the last loop length of what you hear. It records after the effects, at the MIX setting, so it catches reverb tails and delay repeats too. When nothing is on, it records your dry signal.

**Tap K3** to loop that window. Tap again to go back to listening: it starts recording fresh audio, and the next tap loops the newest. **Hold K3** to overdub: your clean input is added where the playhead is. The FADE option makes older layers fade with each pass, like a delay.

<table><tr><td><img src="docs/img/loop_listening.png" width="400" alt="the LOOP page while listening"><br><sub>listening: new sound arrives at the right</sub></td><td><img src="docs/img/loop_tape.png" width="400" alt="the LOOP page playing in tape mode"><br><sub>playing: the playhead runs through the loop</sub></td></tr></table>

Each mode has two knobs, LENGTH and MODIFY:

| Mode | LENGTH | MODIFY |
| --- | --- | --- |
| **env** | the size of the slice it repeats, 4 ms to 0.7 s | sensitivity: turn right to react to quieter playing |
| **tape** | shortens the loop from its start, down to 1/64 | speed and direction: reversed 4x, 2x, 1x, ½x, then forward ½x, 1x, 2x, 4x |
| **stretch** | grain size, 6 ms to 0.6 s | how fast it moves through the loop: right = normal speed, noon = frozen in place, left = backwards |

- **env** reacts to your playing. While you play louder than the sensitivity threshold, the looper keeps repeating the short slice just before the playhead. When you stop, playback carries on. Your playing "scratches" the loop.
- **tape** treats the loop like a tape loop: change speed and direction in octave steps, and shorten it for stutters.
- **stretch** slows the loop down without changing its pitch. At noon it freezes on one spot and drones.

<table><tr><td><img src="docs/img/loop_env.png" width="400" alt="the LOOP page in env mode, a slice repeating"><br><sub>env: the slice it repeats while you play (ENV lit)</sub></td><td><img src="docs/img/loop_stretch.png" width="400" alt="the LOOP page in stretch mode"><br><sub>stretch: the grain moving through the loop</sub></td></tr></table>

You can change modes while the loop plays: the loop stays.

## How the two channels meet

- **MIX** (CLOCK page, or E3 on home) balances your dry signal against the effects: the wet channel plus the loop. When both channels are off, temper is bypassed and your signal passes at full level whatever MIX says.
- **ROUTING** (K1 + E1 on CLOCK or home) decides what feeds the wet channel when both channels are on:
  - **in**: only your input. The loop plays clean beside the effect.
  - **in+loop** (default): both. The loop goes through the effect too.
  - **loop**: only the loop. Play dry over an effected loop.
- **level balance** (K1 + E2) tilts the effect side toward the wet channel or the loop.
- **direct micro-loop** (alt on LOOP): when the loop runs through the wet channel, blend some of the clean loop back in.

<img src="docs/img/home_alt.png" width="420" alt="the home page with K1 held: balance and loop length in the middle, the routing lit">

Holding K1 on the home page shows these: the routing lights up, and the middle knobs become level balance and the loop's full or half length.

## Ramping

The ramp moves knobs for you. On the **DIPS** page, the left bank picks which knobs it moves: wet TIME, wet MODIFY, CLOCK, loop MODIFY, LENGTH or MIX. Then set up its motion on the **RAMP** page:

- **BOUNCE** on: a continuous wave (triangle, square, sine, random or smooth random). Off: a single ramp each time you switch temper on from fully off.
- **SWEEP**: down, the knob sets the top of the range; up, it sets the bottom.
- **period**: in seconds, or in beats when K1 + E1 switches the ramp to follow the norns clock. In beats it stays locked to the tempo set in PARAMS > CLOCK (internal, MIDI, Link or crow).

<img src="docs/img/ramp.png" width="420" alt="the RAMP page: a sine wave with the moving dot, the targets TIM and CLK lit, period and wave">

The ramp never changes the knobs themselves: turn it off and your settings are where you left them.

## Options and switches

Hidden options (HIDDEN page):

| Option | What it does |
| --- | --- |
| tone | darkens the wet channel |
| stereo width | how wide SPREAD is |
| level balance | wet vs. loop loudness |
| direct micro-loop | clean loop blended in when it runs through the wet channel |
| fade | how much of the loop survives each overdub pass |
| loop length | full or half |
| ramp waveform | the bouncing ramp's shape |
| spread solo | SPREAD on both channels, the wet only or the loop only |
| sync | **loop to wet**: wet TIME sets the loop length. **wet to loop**: TIME steps through divisions of the loop, so echoes land in time with it |

<img src="docs/img/dips.png" width="420" alt="the DIPS page: the ramp bank and the customize bank as switches, the selected one described below">

On the DIPS page, E2 picks a switch (its name and what it does show below) and E3 flips it.

Dip switches, right bank:

| Switch | What it does |
| --- | --- |
| MISO | mono in, stereo out: plug a mono instrument into the left input |
| SPREAD | stereo per mode: reverb taps scattered left and right, ping-pong delay, slip grains that pan; env and stretch loops pan, and tape plays reversed on the left, forward on the right |
| LATCH | holds toggle: hold K2 or K3 once to freeze or overdub, again to stop |
| NO DUB | overdubs replace the loop instead of adding to it |
| TRAILS | the effect rings out after you switch it off |
| DRY KILL | removes your dry signal, for parallel effects loops |
| SMOOTH | CLOCK sweeps without steps |
| CLASSIC | deliberate flaws: noise at low CLOCK, loops that wear out, a ringier reverb, a delay that bends when you turn TIME, and LENGTH that chops the tape loop instead of shortening it |

## Recipes

Starting points; adjust to taste.

- **Frozen pad**: reverb, TIME and MODIFY high. Play a chord, hold K2 and keep playing over the frozen wash.
- **Tape-warble bed**: tape loop, CLOCK two steps down. Set the ramp to move CLOCK with a slow sine.
- **Octave-down drone**: loop a phrase, set tape MODIFY to forward ½x, then hold K3 to overdub at the new speed.
- **Glitch scratching**: env mode, LENGTH low, MODIFY around noon. Short notes stutter the loop.
- **Slow-motion freeze**: stretch mode, MODIFY just right of noon, LENGTH high, routed in+loop through reverb.
- **Reverse shimmer**: slip mode, MODIFY to the left (reversed), TIME around 400 ms, with SPREAD on.
- **Grainy echoes**: delay with feedback near the top, CLOCK at 8 kHz: the repeats darken and crumble.
- **Beat-locked motion**: wet TIME and MIX as ramp targets, ramp following the clock at 4 beats, square wave.

## MIDI and saving

- **MIDI footswitches** (PARAMS > temper > midi footswitches): assign a CC or a note to the wet (K2) and loop (K3) footswitches, or use **learn** and press your pedal. They tap, hold and latch exactly like the keys. Use a momentary footswitch.
- **Knobs over MIDI**: every control is a norns parameter, so you can map any of them in PARAMS > MAP.
- **Presets**: save and load PSETs from the PARAMS menu. Channel on/off, freeze and overdub aren't saved.
- **Last settings**: temper comes back as you left it, with both channels off. Set PARAMS > temper > on start to _defaults_ to start fresh instead; your MIDI footswitch setup is kept.

## If something sounds wrong

- **No sound when both channels are off**: check DRY KILL (it removes the dry signal even in bypass) and the jack level on SOURCE.
- **You hear your input when MIX is fully wet**: temper turns the norns input monitor off while it runs. If you raise the monitor in the system levels menu, the dry signal comes back alongside the effect.
- **The loop is silent**: the looper records what you hear. If you heard nothing (MIX fully wet with the wet channel off, for instance), there's nothing to loop.
- **A MIDI pedal acts like a long hold**: it's probably a latching switch. Use a momentary one, or set the pedal to momentary mode.
