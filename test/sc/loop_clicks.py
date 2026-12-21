# clicks in the looper's output after it engages (test_loop_clicks.scd): a 440 Hz sine at 0.3
# changes by at most ~0.017 per sample, so a larger jump is a discontinuity
import struct, sys
d = open(sys.argv[1], 'rb').read(); p = 12; raw = b''
while p < len(d) - 8:
    cid, n = d[p:p+4], struct.unpack('<I', d[p+4:p+8])[0]
    if cid == b'data': raw = d[p+8:p+8+n]; break
    p += 8 + n + (n & 1)
v = struct.unpack('<%df' % (len(raw) // 4), raw)[0::2]
clicks, last = [], -1
for i in range(int(2.0 * 48000) - 64, len(v)):
    if abs(v[i] - v[i-1]) > 0.04 and i - last > 200:
        clicks.append('%.3f s' % (i / 48000 - 2.0)); last = i
ok = not clicks and max(abs(x) for x in v[96000:]) > 0.05
print('%s loop %s: %s' % ('PASS' if ok else 'FAIL', sys.argv[2], 'no clicks' if not clicks else 'clicks after engage at ' + ', '.join(clicks)))
sys.exit(0 if ok else 1)
