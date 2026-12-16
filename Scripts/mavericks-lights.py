#!/usr/bin/env python3
"""OS X 10.9's traffic lights, drawn for RetroMac: three buttons, five states, 14 and 28 px, and set.json.

No Apple picture is used. The colour runs follow the Finder window of 10.9 in document 76
(mavericks-vorlagen/04-Finder-Aqua.png); the grey of inactive and disabled lights is RetroMac's own.
`index` names the picture of ArtFile.bin (13F34) that each one stands in for.
Run from anywhere: python3 Scripts/mavericks-lights.py
"""
import hashlib, json, math, pathlib
from PIL import Image

OUT = pathlib.Path(__file__).resolve().parent.parent / 'Resources/Chrome/mavericks'
T = [0, .12, .25, .36, .46, .57, .68, .80, 1]   # where the colours of a run lie, top to bottom
LIGHTS = {  # run down the middle, run down the rim, the sign
    'close': ('5b0000 d9a8a3 ffc7c2 fb4e52 fd434a ff7777 ffb0af fbc0c0 bb6d6d',
              '5b0000 7a0000 8a0000 c70000 e60000 d40000 c01c1c b55a5c b66a6c', '4d0000'),
    'min':   ('690000 dfc09a fff9c5 fbc04f feca5c ffe37d fff39e fdec91 b4a000',
              '690000 780000 8c1400 b44400 cf7900 cb8b00 b88a00 b89600 ae9a39', '5c2a00'),
    'zoom':  ('003500 b5cfae e1ffd5 92dc75 93de74 b6ec93 d6fab5 cfeeb0 7ca157',
              '003500 003a00 1f5800 007000 1c9a08 46a020 589416 619830 7f9c66', '0a3d00'),
}
GREY = {'inactive': ('808080 c4c4c4 f0f0f0 dadada d2d2d2 dcdcdc e8e8e8 ececec b2b2b2',
                     '808080 8c8c8c 969696 9c9c9c a0a0a0 a4a4a4 a8a8a8 acacac b0b0b0'),
        'disabled': ('a8a8a8 cecece e6e6e6 dcdcdc d8d8d8 dcdcdc e2e2e2 e4e4e4 c4c4c4',
                     'a8a8a8 b0b0b0 b4b4b4 b8b8b8 bababa bcbcbc bebebe c0c0c0 c4c4c4')}
INDEX = {'close': (2454, 2504, 2501, 2496, 2493), 'min': (2467, 2586, 2583, 2573, 2567), 'zoom': (2470, 2594, 2591, 2576, 2570)}
STATES = [('normal', ''), ('hover', '-hover'), ('pressed', '-active'), ('inactive', '-inactive'), ('disabled', '-disabled')]

def rgb(h): return [int(h[i:i + 2], 16) for i in (0, 2, 4)]
def mix(a, b, f): return [x + (y - x) * f for x, y in zip(a, b)]
def run(stops, t):
    for i in range(1, len(T)):
        if t <= T[i]: return mix(stops[i - 1], stops[i], (t - T[i - 1]) / (T[i] - T[i - 1]))
    return stops[-1]
def line(x, y, ax, ay, bx, by):   # distance to a stroke
    f = max(0, min(1, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2)))
    return math.hypot(x - ax - f * (bx - ax), y - ay - f * (by - ay))
def sign(kind, x, y):
    if kind == 'close': return min(line(x, y, -2.1, -2.1, 2.1, 2.1), line(x, y, -2.1, 2.1, 2.1, -2.1))
    d = line(x, y, -2.9, 0, 2.9, 0)
    return d if kind == 'min' else min(d, line(x, y, 0, -2.9, 0, 2.9))

def draw(kind, state, scale):
    mid, rim = ([rgb(c) for c in r.split()] for r in (GREY[state] if state in GREY else LIGHTS[kind][:2]))
    ink, n, k = rgb(LIGHTS[kind][2]), 14 * scale, 8
    im = Image.new('RGBA', (n, n))
    for py in range(n):
        for px in range(n):
            s, hit = [0, 0, 0], 0
            for j in range(k * k):
                x, y = (px + (j % k + .5) / k) / scale - 7, (py + (j // k + .5) / k) / scale - 7
                r = math.hypot(x, y) / 7
                if r > 1: continue
                f = max(0, min(1, (r - .57) / .33)); f = f * f * (3 - 2 * f)
                c = mix(run(mid, (y + 7) / 14), run(rim, (y + 7) / 14), f)
                if state == 'pressed': c = [v * .66 for v in c]
                if state in ('hover', 'pressed') and sign(kind, x, y) < .8: c = mix(c, ink, .85)
                s = [a + b for a, b in zip(s, c)]; hit += 1
            if hit: im.putpixel((px, py), tuple(round(v / hit) for v in s) + (round(255 * hit / k / k),))
    return im

OUT.mkdir(parents=True, exist_ok=True)
files = {}
for kind in LIGHTS:
    for (state, suffix), index in zip(STATES, INDEX[kind]):
        for scale in (1, 2):
            name = kind + suffix + ('@2x' if scale == 2 else '') + '.png'
            draw(kind, state, scale).save(OUT / name)
            files[name] = {'light': kind, 'state': state, 'px': 14 * scale, 'index': index,
                           'sha256': hashlib.sha256((OUT / name).read_bytes()).hexdigest()}
(OUT / 'set.json').write_text(json.dumps({
    'build': '13F34', 'origin': 'drawn for RetroMac by Scripts/mavericks-lights.py, no Apple picture',
    'standsInFor': 'CoreUI.framework ArtFile.bin (1x) and ArtFile200.bin (2x), decoder index per file',
    'approval': 'replacement', 'files': files}, indent=1, sort_keys=True) + '\n')
