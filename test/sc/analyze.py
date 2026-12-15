import wave, struct, math, sys
data = open(sys.argv[1], 'rb').read()
ch, sr = 2, 48000
pos = 12
raw = b''
while pos < len(data) - 8:
    cid, size = data[pos:pos+4], struct.unpack('<I', data[pos+4:pos+8])[0]
    if cid == b'fmt ':
        fmt, ch, sr = struct.unpack('<HHI', data[pos+8:pos+16])
        assert fmt == 3, fmt
    if cid == b'data':
        raw = data[pos+8:pos+8+size]
        break
    pos += 8 + size + (size & 1)
n = len(raw) // (4 * ch)
raw = raw[:n * 4 * ch]
vals = struct.unpack('<%df' % (n * ch), raw)
L, R = vals[0::2], vals[1::2]
names = ["dry", "reverb", "reverb clock/2", "delay", "delay freeze", "slip rev", "slip frozen", "loop tape",
         "tape R2x half", "env", "stretch slow", "overdub", "classic+spread+loop>rev", "clock 2k", "file src", "restart/clear/drykill"]
seg = int(1.5 * sr)
print("%-26s %7s %7s %7s %7s %6s %6s" % ("segment", "rmsL", "rmsR", "peak", "dc", "bad", "L!=R"))
bad_total = 0
for i, name in enumerate(names):
    a, b = L[i*seg:(i+1)*seg], R[i*seg:(i+1)*seg]
    if not a: break
    bad = sum(1 for x in a + b if x != x or abs(x) == float('inf'))
    bad_total += bad
    fa = [x for x in a if x == x]; fb = [x for x in b if x == x]
    rl = math.sqrt(sum(x*x for x in fa) / max(1, len(fa)))
    rr = math.sqrt(sum(x*x for x in fb) / max(1, len(fb)))
    pk = max(abs(x) for x in fa + fb)
    dc = sum(fa) / max(1, len(fa))
    diff = math.sqrt(sum((x - y) ** 2 for x, y in zip(fa, fb)) / max(1, len(fa)))
    print("%-26s %7.4f %7.4f %7.4f %7.4f %6d %6.4f" % (name, rl, rr, pk, dc, bad, diff))
print("total frames %d (%.1fs), bad samples %d" % (n, n / sr, bad_total))
peak_all = max(abs(x) for x in L + R if x == x)
print("overall peak %.3f" % peak_all)
sys.exit(0 if bad_total == 0 and peak_all < 1.0 else 1)
