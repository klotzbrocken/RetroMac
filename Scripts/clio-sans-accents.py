#!/usr/bin/env python3
"""Builds Resources/Fonts/ClioSans97-RetroMac.otf: Clio Sans '97 Display (clio.css, MIT), which
has ASCII and a few signs, plus the accented Latin letters, sz and signs RetroMac's names and
menus need. What is added is composed from the font's own letters or drawn here.

    python3 Scripts/clio-sans-accents.py <ClioSans97Display.woff2> <out.otf>

Needs fontTools and brotli. The input is fonts/ClioSans97Display.woff2 of
github.com/surfine/clio.css at commit 7eaa37cd1867b1a857fd1bc0ae429c5d991259c5.
"""
import hashlib, sys, unicodedata
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.areaPen import AreaPen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.reverseContourPen import ReverseContourPen
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

SHA = "fbb164082f3b259fef57794952fa35e40eeccede5f17d333f63fc36a76d40d2f"
src, out = sys.argv[1:3]
assert hashlib.sha256(open(src, "rb").read()).hexdigest() == SHA, "not the font this script was made for"
font = TTFont(src)
glyphset, cmap = font.getGlyphSet(), font.getBestCmap()

X, CAP, STEM = 1134, 1504, 306          # x-height, cap height, width of an upright stroke


class Shape:
    """Contours with an advance; `+` lays one over another and keeps the left one's advance."""
    def __init__(self, ops=(), width=0): self.ops, self.width = list(ops), width
    def __add__(self, o): return Shape(self.ops + o.ops, self.width)
    def draw(self, pen):
        for op, args in self.ops: getattr(pen, op)(*args)
    def through(self, make):
        r = RecordingPen(); self.draw(make(r)); return Shape(r.value, self.width)
    def box(self):
        b = BoundsPen(None); self.draw(b); return b.bounds
    def t(self, a=1, d=1, dx=0, dy=0):
        s = self.through(lambda p: TransformPen(p, (a, 0, 0, d, dx, dy)))
        return s.through(ReverseContourPen) if a * d < 0 else s      # a mirror turns the direction
    def at(self, cx, y):
        """Centred on cx with its foot at y."""
        x0, y0, x1, _ = self.box(); return self.t(dx=cx - (x0 + x1) / 2, dy=y - y0)
    def wide(self, w): return Shape(self.ops, w)
    def contours(self):
        out, cur = [], []
        for op in self.ops:
            cur.append(op)
            if op[0] == "closePath": out.append(Shape(cur, self.width)); cur = []
        return out
    def mid(self): b = self.box(); return (b[0] + b[2]) / 2


def g(c):
    r = RecordingPen(); gl = glyphset[cmap[ord(c)]]; gl.draw(r); return Shape(r.value, gl.width)


def path(*pts, hole=False):
    """A closed contour: (x, y) is a line, (x1, y1, x2, y2, x, y) a curve. Solid ones run
    clockwise like the font's own, holes the other way."""
    ops = [("moveTo", (pts[0],))]
    for p in pts[1:]:
        ops.append(("lineTo", (p,)) if len(p) == 2 else ("curveTo", (p[:2], p[2:4], p[4:])))
    s = Shape(ops + [("closePath", ())])
    a = AreaPen(None); s.draw(a)
    return s.through(ReverseContourPen) if (a.value > 0) != hole else s


def rect(x0, y0, x1, y1): return path((x0, y0), (x0, y1), (x1, y1), (x1, y0))


def oval(x0, y0, x1, y1, hole=False):
    k = .4477 / 2; w, h = x1 - x0, y1 - y0; mx, my = (x0 + x1) / 2, (y0 + y1) / 2
    return path((x0, my), (x0, y1 - h * k, x0 + w * k, y1, mx, y1), (x1 - w * k, y1, x1, y1 - h * k, x1, my),
                (x1, y0 + h * k, x1 - w * k, y0, mx, y0), (x0 + w * k, y0, x0, y0 + h * k, x0, my), hole=hole)


# The marks, foot at 0.
dot = g("i").contours()[1]
assert dot.box()[1] > X
dieresis = dot.t(.86, .86).at(-205, 0) + dot.t(.86, .86).at(205, 0)
grave = g("`").at(0, 0)
acute = grave.t(a=-1)
circumflex = path((-370, 0), (-135, 345), (135, 345), (370, 0), (125, 0), (0, 165), (-125, 0))
caron = circumflex.t(d=-1).at(0, 0)
tilde = g("~").t(.6, .62).at(0, 0)
breve = path((-345, 340), (-345, 110, -200, 0, 0, 0), (200, 0, 345, 110, 345, 340), (130, 340), (130, 230, 85, 185, 0, 185), (-85, 185, -130, 230, -130, 340))
ring = oval(-215, 0, 215, 430) + oval(-95, 120, 95, 310, hole=True)
macron = rect(-320, 0, 320, 190)
hungarian = acute.t(.8, 1).at(-190, 0) + acute.t(.8, 1).at(230, 0)
cedilla = path((-110, 40), (110, 40), (80, -70), (230, -75, 290, -145, 290, -235), (290, -365, 180, -430, 0, -430),
               (-90, -430, -160, -418, -215, -395), (-185, -255), (-130, -275, -80, -282, -20, -282),
               (40, -282, 70, -265, 70, -232), (70, -190, 20, -175, -130, -185))
ogonek = path((-20, 30), (-160, -70, -250, -170, -250, -290), (-250, -390, -170, -435, -50, -435), (20, -435, 90, -420, 140, -395),
              (140, -262), (100, -278, 70, -285, 40, -285), (-10, -285, -35, -260, -35, -220), (-35, -140, 60, -50, 180, 30))
below = g(",").t(.72, .72).at(0, -470)
MARKS = {0x300: grave, 0x301: acute, 0x302: circumflex, 0x303: tilde, 0x304: macron, 0x306: breve, 0x307: dot,
         0x308: dieresis, 0x30A: ring, 0x30B: hungarian, 0x30C: caron}
LOW = {0x327: cedilla, 0x328: ogonek, 0x326: below}

dotless_i, dotless_j = (Shape(g(c).contours()[0].ops, g(c).width) for c in "ij")
new = {"ı": dotless_i, "ȷ": dotless_j}


def accented(c):
    base, mark = (ord(x) for x in unicodedata.normalize("NFD", c))
    b, letter = chr(base), {"i": dotless_i, "j": dotless_j}.get(chr(base)) if mark in MARKS else None
    s = letter or g(b)
    x0, _, x1, top = s.box()
    if c in "ďťľĽ":                                   # a comma beside the letter instead of a caron
        tick = g("'").contours()[0].t(.8, .8)
        w = tick.box()[2] - tick.box()[0]
        # Ľ has room over its foot
        x = x1 - w if c == "Ľ" else x1 + 70
        return (s + tick.at(x + w / 2, 1120)).wide(max(s.width, x + w + 60))
    if mark in LOW:
        if c in "ĢģĶķĻļŅņŖŗŢţ":
            return s + (below.t(-1, -1).at(s.mid(), X + 90) if c == "ģ" else below.at(s.mid(), -490))
        return s + (ogonek.t(dx=x1 - 180) if mark == 0x328 and b in "AaEe" else LOW[mark].t(dx=s.mid()))
    if b in "hbdklt" or b.isupper(): foot = CAP + (20 if mark == 0x30A else 130)
    else: foot = X + (70 if mark == 0x30A else 105)
    out = s + MARKS[mark].at(s.mid(), foot)
    over = max(0, -out.box()[0] + 10, out.box()[2] + 10 - s.width) if b in "ijIl" else 0
    return out.t(dx=over * .6).wide(s.width + over * 1.2)          # a narrow letter makes room


for u in [*range(0xC0, 0x180), 0x218, 0x219, 0x21A, 0x21B]:
    d = unicodedata.normalize("NFD", chr(u))
    if len(d) == 2 and ord(d[1]) in {**MARKS, **LOW}: new[chr(u)] = accented(chr(u))


def slash(s, x0, y0, x1, y1, w): return s + path((x0, y0), (x1 - w, y1), (x1, y1), (x0 + w, y0))
def beside(a, b, overlap): return (a + b.t(dx=a.width - overlap)).wide(a.width + b.width - overlap)


new["ø"] = slash(g("o"), 110, -110, 1310, 1250, 190)
new["Ø"] = slash(g("O"), 60, -110, 1305, 1620, 190)
new["đ"] = g("d") + rect(620, 1215, 1270, 1370)
new["Đ"] = new["Ð"] = g("D") + rect(20, 660, 720, 860)
new["ħ"] = g("h") + rect(20, 1215, 690, 1370)
new["Ħ"] = g("H") + rect(20, 1080, g("H").width - 20, 1240)
new["ŧ"] = g("t") + rect(60, 480, 760, 640)
new["Ŧ"] = g("T") + rect(230, 620, g("T").width - 230, 780)
new["ł"] = (g("l") + path((20, 560), (20, 780), (660, 1060), (660, 840))).wide(g("l").width + 50)
new["Ł"] = g("L") + path((20, 480), (20, 710), (790, 1050), (790, 820))
new["æ"] = beside(g("a"), g("e"), 400)
new["œ"] = beside(g("o"), g("e"), 380)
new["Œ"] = beside(g("O"), g("E"), 420)
new["Æ"] = (path((10, 0), (640, CAP), (1010, CAP), (330, 0)) + rect(330, 300, 900, 520) + g("E").t(dx=590)).wide(590 + g("E").width)
new["ĳ"], new["Ĳ"] = beside(g("i"), g("j"), 0), beside(g("I"), g("J"), 0)
new["ŉ"] = beside(g("’"), g("n"), 60)
new["þ"] = g("p") + rect(158, 900, 158 + STEM, CAP)
new["Þ"] = (g("I") + path((300, 1270), (680, 1270), (990, 1270, 1150, 1080, 1150, 800), (1150, 500, 980, 300, 660, 300), (300, 300))
            + path((520, 1040), (640, 1040), (770, 1040, 830, 960, 830, 795), (830, 620, 770, 530, 640, 530), (520, 530), hole=True)).wide(1195)
new["ð"] = g("o") + path((330, 1504), (700, 1504), (1060, 1330, 1290, 1000, 1290, 560), (1010, 620), (960, 940, 760, 1280, 330, 1504)) + path((400, 1130), (340, 1260), (1010, 1560), (1070, 1430))
new["ß"] = path((158, 0), (158, 1050), (158, 1370, 350, 1536, 670, 1536), (980, 1536, 1150, 1390, 1150, 1170), (1150, 1000, 1060, 890, 930, 830),
                (1130, 760, 1250, 620, 1250, 420), (1250, 150, 1070, -28, 770, -28), (690, -28, 620, -18, 560, 0), (590, 225),
                (640, 210, 680, 204, 730, 204), (870, 204, 935, 290, 935, 430), (935, 600, 840, 690, 620, 700), (620, 890),
                (780, 900, 850, 990, 850, 1120), (850, 1240, 785, 1310, 665, 1310), (530, 1310, 464, 1225, 464, 1050), (464, 0)).wide(1340)
new["ſ"] = path((158, 0), (158, 1050), (158, 1370, 330, 1536, 610, 1536), (700, 1536, 770, 1525, 840, 1500), (800, 1280), (750, 1300, 710, 1308, 650, 1308),
                (530, 1308, 464, 1225, 464, 1050), (464, 0)).wide(683)
new["µ"] = new["μ"] = g("u") + rect(g("u").box()[0], -398, g("u").box()[0] + STEM, 300)

# Signs.
def flipped(c, dy): s = g(c); return s.t(-1, -1, s.width, dy)
new["¡"], new["¿"] = flipped("!", X), flipped("?", X)
chevron = path((0, 480), (330, 900), (600, 900), (290, 480), (600, 60), (330, 60)).t(.9, .9)
new["‹"], new["«"] = chevron.t(dx=70).wide(690), (chevron.t(dx=70) + chevron.t(dx=560)).wide(1180)
new["›"], new["»"] = chevron.t(a=-1, dx=620).wide(690), (chevron.t(a=-1, dx=620) + chevron.t(a=-1, dx=1110)).wide(1180)
drop = g(",").box()[3] - g("’").box()[3]
new["‚"], new["„"] = g("’").t(dy=drop), g("”").t(dy=drop)
new["·"] = new["∙"] = g(".").t(dy=420)
minus = rect(130, 455, 1060, 665).wide(1195)
new["−"] = minus
new["±"] = (rect(130, 720, 1060, 920) + rect(490, 400, 700, 1250) + rect(130, 60, 1060, 260)).wide(1195)
new["÷"] = minus + dot.t(.8, .8).at(595, 790) + dot.t(.8, .8).at(595, 60)
new["×"] = path((150, 300), (440, 560), (150, 820), (310, 970), (597, 715), (885, 970), (1045, 820), (755, 560), (1045, 300), (885, 150), (597, 405), (310, 150)).wide(1195)
new["¬"] = (rect(130, 600, 1060, 800) + rect(850, 260, 1060, 800)).wide(1195)
new["¦"] = (rect(299, -398, 555, 420) + rect(299, 690, 555, CAP)).wide(g("|").width)
new["°"] = ring.t(1.1, 1.1).at(330, 1030).wide(660)
new["€"] = (g("C").t(dx=90) + rect(30, 850, 900, 1010) + rect(30, 540, 860, 700)).wide(1250)
new["¥"] = g("Y") + rect(230, 500, g("Y").width - 230, 640) + rect(230, 240, g("Y").width - 230, 380)
new["¢"] = g("c") + rect(570, -230, 740, 1370)
new["£"] = (rect(110, 0, 1090, 230) + rect(300, 0, 600, 1060) + rect(110, 640, 900, 830)
            + path((300, 1040), (300, 1360, 480, 1536, 750, 1536), (890, 1536, 1000, 1512, 1080, 1470), (1030, 1240), (960, 1280, 890, 1302, 800, 1302),
                   (660, 1302, 600, 1220, 600, 1040))).wide(1195)
def small(c, dy): return g(c).t(.58, .58, dy=dy).wide(g(c).width * .58)
for c, s in zip("¹²³ªº", "123ao"): new[c] = small(s, 630)
def fraction(n, d):
    a, b = small(n, 630), small(d, 0)
    return (a + path((a.width - 30, 0), (a.width + 430, CAP), (a.width + 570, CAP), (a.width + 110, 0)) + b.t(dx=a.width + 400)).wide(a.width + 400 + b.width)
new["½"], new["¼"], new["¾"] = fraction("1", "2"), fraction("1", "4"), fraction("3", "4")
for c, m in {"¨": dieresis, "´": acute, "¯": macron, "ˆ": circumflex, "˜": tilde, "ˇ": caron, "˘": breve, "˙": dot, "˚": ring, "˝": hungarian}.items():
    new[c] = m.at(512, X + 105).wide(1024)
new["¸"], new["˛"] = cedilla.t(dx=512).wide(1024), ogonek.t(dx=512).wide(1024)
new["\u00ad"] = new["\u2010"] = g("-")

# One font of both, in the line of Mac OS 9's system face (2048 up, 512 down, 171 between), so
# that text stands where it stood.
order, shapes = list(font.getGlyphOrder()), {}
for name in order:
    r = RecordingPen(); glyphset[name].draw(r); shapes[name] = Shape(r.value, glyphset[name].width)
for c, s in new.items():
    assert ord(c) not in cmap, c
    name = "uni%04X" % ord(c); order.append(name); cmap[ord(c)] = name; shapes[name] = s


def charstring(s):
    pen = T2CharStringPen(round(s.width), None); s.draw(pen); return pen.getCharString()


NAME, PS = "Clio Sans 97 RetroMac", "ClioSans97-RetroMac"
old = font["name"]
fb = FontBuilder(2048, isTTF=False)
fb.setupGlyphOrder(order)
fb.setupCharacterMap(cmap)
fb.setupCFF(PS, {"FullName": NAME, "FamilyName": NAME, "Weight": "Regular"}, {n: charstring(s) for n, s in shapes.items()}, {})
fb.setupHorizontalMetrics({n: (round(s.width), round(s.box()[0]) if s.ops else 0) for n, s in shapes.items()})
fb.setupHorizontalHeader(ascent=2048, descent=-512, lineGap=171)
fb.setupNameTable({"familyName": NAME, "styleName": "Regular", "uniqueFontIdentifier": PS, "fullName": NAME, "psName": PS,
                   "version": "Version 1.000",
                   "copyright": old.getDebugName(0) + " Accented letters and further signs added for RetroMac, 2026.",
                   "licenseDescription": old.getDebugName(13), "licenseInfoURL": old.getDebugName(14)})
fb.setupOS2(sTypoAscender=2048, sTypoDescender=-512, sTypoLineGap=171, usWinAscent=2076, usWinDescent=803, sxHeight=X, sCapHeight=CAP, fsType=0)
fb.setupPost()
fb.save(out)
print(len(order), "glyphs,", len(new), "added:", "".join(sorted(new)))
