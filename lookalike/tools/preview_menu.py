#!/usr/bin/env python3
"""Draw preview_menu.lua's output over a rendered screen.
    python3 preview_menu.py <screen.png> <ops.txt> <out.png>"""
import sys
from PIL import Image, ImageDraw, ImageFont

D = "/usr/share/fonts/truetype/dejavu/"
im = Image.open(sys.argv[1]).convert("RGB")
d = ImageDraw.Draw(im)
big = im.size[0] >= 800


def rgb(v):
    """RGB565 in the upper 16 bits, as lcd.RGB packs it."""
    c = (v >> 16) & 0xFFFF
    return ((c >> 11) << 3, ((c >> 5) & 63) << 2, (c & 31) << 3)
for line in open(sys.argv[2]):
    p = line.rstrip("\n").split("\t")
    if p[0] == "rect":
        x, y, w, h, c = map(int, p[1:6])
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=rgb(c))
    elif p[0] == "text":
        x, y, f = int(p[1]), int(p[2]), int(p[3])
        small = f & 0x0200
        lh = (23 if small else 29) if big else (17 if small else 21)
        font = ImageFont.truetype(D + ("DejaVuSans-Bold.ttf" if f & 0x0100 else "DejaVuSans.ttf"),
                                  round(lh / 1.17))
        anchor = "ma" if f & 0x0004 else "la"
        d.text((x, y), p[4], fill=rgb(f), font=font, anchor=anchor)
im.save(sys.argv[3])
