"""Screen captures for the manual, drawn the way norns draws them.

usage: uv run --no-project --with cairocffi --with pillow python -I test/shots.py <norns checkout> <project> <out dir> [ref]

temper's drawing code runs on norns' real lua/core/screen.lua (test/capture_pages.lua records
the low-level calls); this replays them with cairo as matron does (v2.9.4 screen.c): the
norns.ttf font from the checkout at 8 px, antialiasing off (screens.lua sets aa 0), 16 grey
levels. Each capture is written at 4x with a faint pixel grid, like the OLED up close.
"""
import os
import subprocess
import sys
import tempfile

NORNS, PROJ, OUT = (os.path.abspath(a) for a in sys.argv[1:4])
REF = sys.argv[4] if len(sys.argv) > 4 else "v2.9.4"
RES = os.path.join(NORNS, "resources")
TMP = tempfile.mkdtemp(prefix="temper-shots-")

# cairo finds fonts through fontconfig: a private config that sees only the checkout's
# fonts, so nothing has to be installed on this machine
with open(os.path.join(TMP, "fonts.conf"), "w") as f:
    f.write(f'<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig>'
            f"<dir>{RES}</dir><cachedir>{TMP}/fc-cache</cachedir></fontconfig>")
os.environ["FONTCONFIG_FILE"] = os.path.join(TMP, "fonts.conf")

import cairocffi as cairo  # noqa: E402 (after fontconfig is pointed at the checkout)
from PIL import Image  # noqa: E402

W, H = 128, 64
LEVELS = [z / 15 for z in range(16)]


def norns_context(surface):
    cr = cairo.Context(surface)
    cr.select_font_face("norns", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_NORMAL)
    cr.set_font_size(8.0)
    return cr


# 1. glyph metrics, for the Lua side's text_extents
surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
cr = norns_context(surf)
fo = cairo.FontOptions()
fo.set_antialias(cairo.ANTIALIAS_NONE)
cr.set_font_options(fo)
lines = ["return {"]
for size in (8, 16):
    cr.set_font_size(size)
    lines.append(f"  [{size}] = {{")
    for b in range(32, 127):
        xb, yb, w, h, xa, _ = cr.text_extents(chr(b))
        lines.append(f"    [{b}] = {{{xb!r}, {yb!r}, {w!r}, {h!r}, {xa!r}}},")
    lines.append("  },")
lines.append("}")
metrics = os.path.join(TMP, "metrics.lua")
with open(metrics, "w") as f:
    f.write("\n".join(lines))

# 2. the norns core's Lua, and the recorded scenes
core = os.path.join(TMP, "core")
os.makedirs(core)
archive = subprocess.run(["git", "-C", NORNS, "archive", REF, "lua"], check=True, capture_output=True).stdout
subprocess.run(["tar", "-x", "-C", core], input=archive, check=True)
rec = os.path.join(TMP, "ops")
os.makedirs(rec)
run = subprocess.run(["lua", os.path.join(PROJ, "test", "capture_pages.lua"), core, PROJ, rec, metrics],
                     capture_output=True, text=True, stdin=subprocess.DEVNULL)
if run.returncode != 0:
    sys.exit(run.stdout + run.stderr)


# 3. replay each scene as matron would
def replay(path):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
    cr = norns_context(surf)

    def aa(state):
        fo = cairo.FontOptions()
        if int(state) == 0:
            cr.set_antialias(cairo.ANTIALIAS_NONE)
            fo.set_antialias(cairo.ANTIALIAS_NONE)
        else:
            cr.set_antialias(cairo.ANTIALIAS_DEFAULT)
            fo.set_antialias(cairo.ANTIALIAS_GRAY)
        cr.set_font_options(fo)

    def text_at(s, frac):
        w = cr.text_extents(s)[2]
        cr.rel_move_to(-w * frac, 0)
        cr.show_text(s)

    def clear():
        cr.save()
        cr.set_operator(cairo.OPERATOR_CLEAR)
        cr.paint()
        cr.restore()

    ops = {
        "screen_aa": aa,
        "screen_clear": clear,
        "screen_level": lambda z: cr.set_source_rgb(*[LEVELS[max(0, min(15, int(z)))]] * 3),
        "screen_line_width": cr.set_line_width,
        "screen_move": cr.move_to,
        "screen_line": cr.line_to,
        "screen_move_rel": cr.rel_move_to,
        "screen_line_rel": cr.rel_line_to,
        "screen_curve": cr.curve_to,
        "screen_curve_rel": cr.rel_curve_to,
        "screen_arc": cr.arc,
        "screen_rect": cr.rectangle,
        "screen_close": cr.close_path,
        "screen_stroke": cr.stroke,
        "screen_fill": cr.fill,
        "screen_text": cr.show_text,
        "screen_text_right": lambda s: text_at(s, 1),
        "screen_text_center": lambda s: text_at(s, 0.5),
        "screen_font_size": cr.set_font_size,
        "screen_font_face": lambda i: None,  # only face 1 (norns) is used
        "screen_save": cr.save,
        "screen_restore": cr.restore,
        "screen_translate": cr.translate,
        "screen_rotate": cr.rotate,
        "screen_update": lambda: None,
        # the panel's settings, applied by screen.update(): not part of the image
        "screen_brightness": lambda *_: None,
        "screen_contrast": lambda *_: None,
        "screen_gamma": lambda *_: None,
    }
    with open(path) as f:
        for line in f:
            line = line.rstrip("\n")
            if not line:
                continue
            name, *args = line.split("\t")
            vals = [a[1:] if a.startswith("s") else float(a) for a in args]
            fn = ops.get(name)
            if fn is None:
                sys.exit(f"{os.path.basename(path)}: no replay for {name}")
            fn(*vals)
    surf.flush()
    # ARGB32, premultiplied: with antialiasing off every drawn pixel is opaque grey
    data = bytes(surf.get_data())
    stride = surf.get_stride()
    grey = Image.new("L", (W, H))
    px = grey.load()
    for y in range(H):
        for x in range(W):
            px[x, y] = data[y * stride + x * 4 + 2]  # red channel (BGRA in memory)
    return grey


def oled(grey, scale=4, gap=1, pad=6):
    """Each pixel as a (scale - gap) square on a dark panel, a little like the screen up close."""
    img = Image.new("RGB", (W * scale + 2 * pad, H * scale + 2 * pad), (10, 10, 12))
    px = img.load()
    g = grey.load()
    for y in range(H):
        for x in range(W):
            v = g[x, y]
            if v == 0:
                continue
            c = (v, v, min(255, int(v * 0.96) + 6))
            for dy in range(scale - gap):
                for dx in range(scale - gap):
                    px[pad + x * scale + dx, pad + y * scale + dy] = c
    return img


os.makedirs(OUT, exist_ok=True)
names = sorted(n[:-4] for n in os.listdir(rec) if n.endswith(".ops"))
for n in names:
    oled(replay(os.path.join(rec, n + ".ops"))).save(os.path.join(OUT, n + ".png"), optimize=True)
print(f"{len(names)} captures in {OUT}: {' '.join(names)}")
