import struct, math, sys
data = open(sys.argv[1], 'rb').read()
pos = 12; raw = b''
while pos < len(data) - 8:
    cid, size = data[pos:pos+4], struct.unpack('<I', data[pos+4:pos+8])[0]
    if cid == b'data': raw = data[pos+8:pos+8+size]; break
    pos += 8 + size + (size & 1)
n = len(raw) // 8
v = struct.unpack('<%df' % (n * 2), raw[:n*8])
L = v[0::2]; SR = 48000
def win(a, b): return L[int(a*SR):int(b*SR)]
def rms(x): return math.sqrt(sum(s*s for s in x) / max(1, len(x)))
def freq(x):
    z = sum(1 for i in range(1, len(x)) if x[i-1] < 0 <= x[i])
    return z / (len(x) / SR)
ok = True
def check(name, cond, info):
    global ok
    ok = ok and cond
    print(('PASS ' if cond else 'FAIL ') + name + ': ' + info)
# A: frozen delay holds steady after input stops
a1, a2 = rms(win(1.5, 2.5)), rms(win(5.0, 5.9))
check('freeze sustains', a1 > 0.05 and abs(a2 / a1 - 1) < 0.1, 'rms %.3f -> %.3f' % (a1, a2))
check('trails off silences wet', rms(win(6.3, 6.9)) < 0.002, 'rms %.5f' % rms(win(6.3, 6.9)))
# B: loop plays 440 at rate 1, 220 at rate 0.5 (stored audio pitch-shifted by clock)
f1, f2 = freq(win(9.5, 12.5)), freq(win(13.5, 15.5))
check('loop pitch at rate 1', abs(f1 - 440) < 8, '%.1f Hz' % f1)
check('loop pitch at rate 0.5 (octave down)', abs(f2 - 220) < 5, '%.1f Hz' % f2)
check('listening looper is silent', rms(win(7.2, 8.8)) < 0.002, 'rms %.5f' % rms(win(7.2, 8.8)))
# C: burst repeats at loop period 64000/48000 s
seg = win(17.1, 22.0)
env = [rms(seg[i:i+480]) for i in range(0, len(seg) - 480, 480)]  # 10 ms frames
onsets = [i for i in range(1, len(env)) if env[i] > 0.05 and env[i-1] <= 0.05]
times = [17.1 + i * 0.01 for i in onsets]
periods = [round(times[i+1] - times[i], 3) for i in range(len(times) - 1)]
expect = 64000 / 48000
check('loop period = loopLen / SR', len(periods) >= 2 and all(abs(p - expect) < 0.03 for p in periods),
      'onsets %s periods %s (expect %.3f)' % ([round(t, 2) for t in times], periods, expect))
import re
marks = {}
for line in open(sys.argv[2]):
    m = re.match(r'M (.+) ([0-9.]+)$', line.strip())
    if m: marks[m.group(1)] = float(m.group(2))
def spec_peak(x):
    x = x[:16384]; best = (0, 0)
    for f in range(100, 1500, 4):
        c = sum(x[i] * math.cos(2 * math.pi * f * i / SR) for i in range(0, len(x), 2))
        s_ = sum(x[i] * math.sin(2 * math.pi * f * i / SR) for i in range(0, len(x), 2))
        if c * c + s_ * s_ > best[0]: best = (c * c + s_ * s_, f)
    return best[1]
t = marks['reverb frozen']
r1, r2 = rms(win(t + 0.5, t + 2.5)), rms(win(t + 2.5, t + 4.9))
check('reverb freeze sustains (2 s averages)', r1 > 0.02 and abs(r2 / r1 - 1) < 0.25, 'rms %.3f -> %.3f' % (r1, r2))
t = marks['slip frozen']
s1, s2 = rms(win(t + 0.5, t + 1.5)), rms(win(t + 3, t + 3.9))
check('slip freeze sustains', s1 > 0.02 and abs(s2 / s1 - 1) < 0.15, 'rms %.3f -> %.3f' % (s1, s2))
fs = spec_peak(win(t + 0.5, t + 1.5))
check('frozen slip pitch = 1.5x (spectral peak)', abs(fs - 660) < 10, '%d Hz' % fs)
live = rms(win(t - 0.9, t - 0.1))
check('frozen slip keeps level', s1 > 0.6 * live, 'live %.3f frozen %.3f' % (live, s1))
# F: delay TIME turned on a steady sine: count dips (10 ms frames below 85% of the steady level)
def frames10(a, b):
    seg = win(a, b)
    return [rms(seg[i:i+480]) for i in range(0, len(seg) - 480, 480)]
t0, t1 = marks['delay steady'], marks['delay turn']
steady = rms(win(t0 + 0.1, t1))
def dips(env):
    ev, low = 0, False
    for e in env:
        if e < 0.85 * steady and not low: ev += 1
        low = e < 0.85 * steady
    return ev
held = dips(frames10(t0 + 0.1, t1))
check('delay, TIME still: no crossfade dips', held == 0, '%d dips' % held)
ta = marks['delay turned']
turned = dips(frames10(t1, ta + 0.5))
check('delay, TIME turned for 1.2 s: few crossfades, no flutter', turned <= 2, '%d dips (the old 12 Hz head swapping gave 8)' % turned)
# after the input stops, the repeats last exactly the final delay time (14400 frames = 0.3 s)
toff = marks['delay input off']
env = frames10(toff - 0.1, toff + 0.7)
quiet = [i for i in range(len(env)) if env[i] < 0.02 * steady]
gone = (toff - 0.1) + (quiet[0] * 0.01 if quiet else 99)
check('delay lands on the final TIME', abs(gone - toff - 0.3) < 0.04, 'repeats stop %.3f s after the input (expect 0.300)' % (gone - toff))
# G: stretch LENGTH stepped on a looped sine: the biggest sample-to-sample step stays near
# what the steady grains already give (a 440 Hz sine at 0.3 steps at most ~0.017)
def max_step(a, b):
    x = win(a, b)
    return max(abs(x[i] - x[i-1]) for i in range(1, len(x)))
t0, t1, t2 = marks['stretch steady'], marks['stretch turn'], marks['stretch turned']
base, turn = max_step(t0, t1), max_step(t1, t2 + 0.1)
check('stretch, LENGTH stepped: no clicks', base > 0.002 and turn < 1.5 * base + 0.005,
      'largest step %.4f while stepping, %.4f steady' % (turn, base))
print('ALL BEHAVIOUR CHECKS PASSED' if ok else 'SOME CHECKS FAILED')
sys.exit(0 if ok else 1)
