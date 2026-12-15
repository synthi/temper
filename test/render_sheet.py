# combine PGMs into one labelled 4x-scaled PNG sheet (pure stdlib)
import sys, os, zlib, struct, glob
files = sorted(glob.glob(os.path.join(sys.argv[1], '*.pgm')))
S, W, H, PAD = 4, 128, 64, 6
cols = 2
rows = (len(files) + cols - 1) // cols
SW, SH = cols * (W * S + PAD) + PAD, rows * (H * S + PAD) + PAD
img = bytearray([40]) * (SW * SH)
for k, f in enumerate(files):
    d = open(f, 'rb').read()
    hdr_end = d.index(b'\n') + 1
    px = d[hdr_end:]
    ox = PAD + (k % cols) * (W * S + PAD); oy = PAD + (k // cols) * (H * S + PAD)
    for y in range(H):
        for x in range(W):
            v = px[y * W + x] * 17
            # warm OLED tint is irrelevant; grayscale
            for dy in range(S):
                row = (oy + y * S + dy) * SW + ox + x * S
                img[row:row + S] = bytes([v]) * S
def png(path, w, h, data):
    raw = b''.join(b'\x00' + bytes(data[y * w:(y + 1) * w]) for y in range(h))
    def chunk(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 0, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))
png(sys.argv[2], SW, SH, img)
print('\n'.join(f'{k}: {os.path.basename(f)}' for k, f in enumerate(files)))
