# checks on the fx unit's render (test_fx.scd): see the segments there
import struct, math, sys
data = open(sys.argv[1], 'rb').read()
pos = 12; raw = b''
while pos < len(data) - 8:
    cid, size = data[pos:pos+4], struct.unpack('<I', data[pos+4:pos+8])[0]
    if cid == b'data': raw = data[pos+8:pos+8+size]; break
    pos += 8 + size + (size & 1)
n = len(raw) // 8
v = struct.unpack('<%df' % (n * 2), raw[:n*8])
L, R = v[0::2], v[1::2]; SR = 48000
def win(a, b, x=None): return (x or L)[int(a*SR):int(b*SR)]
def rms(x): return math.sqrt(sum(s*s for s in x) / max(1, len(x)))
def freq(x):
    z = sum(1 for i in range(1, len(x)) if x[i-1] < 0 <= x[i])
    return z / (len(x) / SR)
ok = True
def check(name, cond, info):
    global ok
    ok = ok and cond
    print(('PASS ' if cond else 'FAIL ') + name + ': ' + info)
bad = sum(1 for s in v if s != s or abs(s) == float('inf'))
peak = max(abs(s) for s in v)
check('no NaN/inf', bad == 0, '%d bad samples' % bad)
check('peak below 1', peak < 1.0, 'peak %.3f' % peak)
check('reverb sounds', rms(win(1.5, 3.0)) > 0.02, 'rms %.3f' % rms(win(1.5, 3.0)))
a1, a2 = rms(win(3.9, 5.4)), rms(win(5.4, 6.9))  # 1.5 s: the frozen taps beat slowly
check('reverb freeze sustains', a1 > 0.02 and abs(a2 / a1 - 1) < 0.15, 'rms %.3f -> %.3f' % (a1, a2))
check('delay sounds', rms(win(7.5, 9.0)) > 0.02, 'rms %.3f' % rms(win(7.5, 9.0)))
check('slip sounds', rms(win(9.5, 11.0)) > 0.02, 'rms %.3f' % rms(win(9.5, 11.0)))
check('wet off without trails, looper listening: silent', rms(win(11.5, 13.5)) < 0.002, 'rms %.5f' % rms(win(11.5, 13.5)))
f1, f2 = freq(win(14.0, 15.4)), freq(win(16.0, 18.0))
check('loop pitch at rate 1', abs(f1 - 440) < 8, '%.1f Hz' % f1)
check('loop pitch at clock 32k (octave down)', abs(f2 - 220) < 5, '%.1f Hz' % f2)
check('everything on: sound, stereo', rms(win(18.5, 20.0)) > 0.01 and sum(abs(a - b) for a, b in zip(win(18.5, 20.0), win(18.5, 20.0, R))) > 1, 'rms %.3f' % rms(win(18.5, 20.0)))
check('ramp once, stretch, infinite delay: sound', rms(win(21.0, 22.0)) > 0.005, 'rms %.4f' % rms(win(21.0, 22.0)))
print('ALL FX CHECKS PASSED' if ok else 'FX CHECKS FAILED')
sys.exit(0 if ok else 1)
