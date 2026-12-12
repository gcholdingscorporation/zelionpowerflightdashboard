#!/usr/bin/env python3
"""Cut a full-screen picture into the tiles ZelionShow draws.

Each tile is kept under 320x180 = 57,600 pixels, the size a TX16S Mk3 is known
to decode cleanly (a 500x281 PNG drew as corrupted scanlines). Any picture of
the right size works - the rendered dashboard, or a real screenshot taken on
the radio and converted to PNG.

    python3 tile.py <picture.png> <out-dir> <cols> <rows>
"""
import os
import sys
from PIL import Image

BUDGET = 320 * 180


def main(src, out, cols, rows):
    im = Image.open(src).convert("RGB")
    w, h = im.size
    if w % cols or h % rows:
        sys.exit("%dx%d does not split into %dx%d tiles" % (w, h, cols, rows))
    tw, th = w // cols, h // rows
    if tw * th > BUDGET:
        sys.exit("tile %dx%d is over the %d pixel budget" % (tw, th, BUDGET))
    os.makedirs(out, exist_ok=True)
    for r in range(rows):
        for c in range(cols):
            tile = im.crop((c * tw, r * th, (c + 1) * tw, (r + 1) * th))
            tile.save(os.path.join(out, "r%dc%d.png" % (r, c)), optimize=True)
    print("cut %s into %d tiles of %dx%d in %s" % (src, cols * rows, tw, th, out))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
