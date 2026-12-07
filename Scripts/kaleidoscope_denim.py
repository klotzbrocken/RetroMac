#!/usr/bin/env python3
"""Draws the DT • Denim parts RetroMac uses for its Kaleidoscope scheme (Lastenheft Kaleidoscope).

RetroMac's own drawing in the scheme's manner, not pixels from the 2002 original: a seamless
blue twill tile and a copper rivet, both at 2x. Run from the repository root:

    python3 Scripts/kaleidoscope_denim.py
"""
import random
from PIL import Image, ImageDraw, ImageFilter

OUT = "Resources/Chrome/kaleidoscope/denim"


def twill(size=128, seed=7):
    """Blue 3/1 twill: diagonal ribs every 4 px, white weft flecks and a few lighter slubs.
    Every term repeats within `size`, so the tile meets itself on all four edges."""
    rnd = random.Random(seed)
    img = Image.new("RGB", (size, size))
    px = img.load()
    slubs = [(rnd.randrange(size), rnd.randrange(size), rnd.randint(6, 18)) for _ in range(28)]
    for y in range(size):
        for x in range(size):
            rib = (x + y) % 4            # the diagonal wale, bottom left to top right
            v = [0.0, 0.14, 0.05, -0.16][rib]
            v += rnd.uniform(-0.07, 0.07)
            if rnd.random() < 0.09:
                v += 0.30                # a white weft thread showing through
            for sx, sy, ln in slubs:     # a slub: a thicker, paler stretch along the warp
                if (x - sx) % size == 0 and 0 <= (y - sy) % size < ln:
                    v += 0.10
            r, g, b = 0.20 + v * 0.8, 0.33 + v * 0.9, 0.55 + v
            px[x, y] = tuple(max(0, min(255, int(c * 255))) for c in (r, g, b))
    # Smoothed as a 3 x 3 block and cut from the middle, so the filter sees the tile's neighbours too.
    big = Image.new("RGB", (size * 3, size * 3))
    for i in range(3):
        for j in range(3):
            big.paste(img, (i * size, j * size))
    return big.filter(ImageFilter.SMOOTH).crop((size, size, size * 2, size * 2))


def rivet(size=40):
    """A copper jeans rivet: dark rim, warm dome, a bright spot up and to the left."""
    s = size * 4
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([s * 0.06, s * 0.10, s * 0.98, s * 1.0], fill=(20, 12, 6, 110))          # shadow on the cloth
    d.ellipse([0, 0, s * 0.92, s * 0.92], fill=(92, 46, 18, 255))                      # rim
    for i in range(40):                                                                # dome, dark to light
        t = i / 40
        r = s * 0.40 * (1 - t)
        cx, cy = s * 0.46 - t * s * 0.10, s * 0.46 - t * s * 0.10
        c = (int(150 + 95 * t), int(84 + 110 * t), int(36 + 90 * t), 255)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=c)
    d.ellipse([s * 0.22, s * 0.22, s * 0.70, s * 0.70], outline=(110, 58, 22, 255), width=int(s * 0.03))  # stamped ring
    return img.resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    import os
    os.makedirs(OUT, exist_ok=True)
    twill().save(f"{OUT}/twill.png")
    rivet().save(f"{OUT}/rivet.png")
    print("wrote", OUT)
