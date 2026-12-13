#!/usr/bin/env python3
"""Lastenheft 63, G02: the two test pictures RetroMac draws itself, "Sunset" and "Lagoon".
Together they want far more than the 236 free palette colours: Sunset in reds, oranges and
violets, Lagoon in blues and turquoise. Deterministic (fixed seed), 400 x 300.
Usage: python3 Scripts/p120-pictures.py Resources/Widgets/P120"""
import math, random, sys
from PIL import Image

W, H = 400, 300
def lerp(a, b, t): return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))
def ramp(stops, t):
    t = min(1, max(0, t))
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1: return lerp(c0, c1, (t - t0) / (t1 - t0) if t1 > t0 else 0)
    return stops[-1][1]
def save(px, path, seed):
    rnd = random.Random(seed)
    im = Image.new('RGB', (W, H))
    im.putdata([tuple(max(0, min(255, round(c + rnd.gauss(0, 2.2)))) for c in p) for p in px])
    im.save(path, optimize=True)

def sunset():
    sky = [(0, (38, 22, 78)), (0.35, (122, 38, 110)), (0.62, (214, 74, 72)), (0.85, (250, 150, 60)), (1, (255, 214, 120))]
    hz, sx, sy = 182, 150, 168
    out = []
    for y in range(H):
        for x in range(W):
            if y < hz:
                c = ramp(sky, y / hz)
                d = math.hypot(x - sx, y - sy)
                glow = math.exp(-d / 70) * 0.75
                c = lerp(c, (255, 236, 170), glow)
                if d < 26: c = lerp((255, 246, 200), (255, 220, 120), d / 26)
                amp = min(1, max(0, (x - 236) / 60))                                # the headland rises out of the sea
                hill = hz - amp * (20 + 9 * math.sin(x / 37) + 6 * math.sin(x / 13 + 1))
                if y > hill: c = lerp((40, 18, 40), (70, 30, 50), (y - hill) / 30)
            else:
                t = (y - hz) / (H - hz)
                c = lerp((176, 70, 70), (30, 12, 42), t ** 0.7)
                streak = math.exp(-abs(x - sx - (y - hz) * 0.1) / (16 + 40 * t)) * (0.5 + 0.5 * math.sin(y * 1.7 + x * 0.05))
                c = lerp(c, (255, 190, 110), streak * (1 - t) * 0.9)
            out.append(c)
    return out

def lagoon():
    hz, shore = 112, 228
    out = []
    for y in range(H):
        for x in range(W):
            if y < hz:
                c = ramp([(0, (40, 104, 186)), (0.7, (118, 176, 228)), (1, (196, 226, 244))], y / hz)
                cloud = max(0, math.sin(x / 41 + 0.4) * math.sin(y / 9 + x / 97)) * max(0, 1 - abs(y - 52) / 30)
                c = lerp(c, (248, 250, 252), cloud * 0.8)
            else:
                edge = shore + 9 * math.sin(x / 29) + 5 * math.sin(x / 11 + 2)
                if y < edge:
                    t = (y - hz) / (edge - hz)
                    c = ramp([(0, (14, 58, 128)), (0.45, (20, 116, 170)), (0.8, (40, 186, 196)), (1, (130, 224, 214))], t)
                    ripple = 0.5 + 0.5 * math.sin(x * 0.21 + y * 0.9 + math.sin(y * 0.3) * 3)
                    c = lerp(c, (200, 240, 245), ripple * 0.12 * t)
                elif y < edge + 4: c = (238, 246, 244)
                else:
                    t = (y - edge) / (H - edge)
                    c = lerp((222, 206, 168), (196, 172, 128), t)
            out.append(c)
    return out

if __name__ == '__main__':
    d = sys.argv[1]
    save(sunset(), d + '/Sunset.png', 1)
    save(lagoon(), d + '/Lagoon.png', 2)
