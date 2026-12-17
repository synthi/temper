# the rack render (test_fx_rack.scd): dry/wet 0.5, pulsed tone until 2 s
import struct, math, sys
d = open(sys.argv[1], 'rb').read(); p = 12; raw = b''
while p < len(d) - 8:
    cid, n = d[p:p+4], struct.unpack('<I', d[p+4:p+8])[0]
    if cid == b'data': raw = d[p+8:p+8+n]; break
    p += 8 + n + (n & 1)
v = struct.unpack('<%df' % (len(raw) // 4), raw)[0::2]
def rms(a, b): return math.sqrt(sum(x * x for x in v[int(a*48000):int(b*48000)]) / ((b - a) * 48000))
on, tail = rms(0.2, 1.9), rms(2.05, 2.5)
ok = all(x == x for x in v) and max(abs(x) for x in v) < 1 and on > 0.02 and tail > 0.002
print('%s rack render: playing rms %.3f, reverb tail after the input stops %.4f' % ('PASS' if ok else 'FAIL', on, tail))
sys.exit(0 if ok else 1)
