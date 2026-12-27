import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter
S = sys.argv[1]; OUT = sys.argv[2]  # usage: overview.py <dir with showcase/> <out.pdf>
MAIN = [  # (year, name, file)
 (1988,"Macintosh System 6","MacOS6-Classic"),(1989,"NeXTSTEP","NeXTSTEP"),(1992,"Windows 3.1","Windows31"),
 (1992,"Macintosh System 7.1","MacOS7-Authentic"),(1993,"Atari TOS 4.04","AtariTOS404"),(1993,"SGI IRIX","SGI-IRIX"),
 (1995,"Windows 95","Windows95"),(1996,"Mac OS 8 (Copland)","MacOS8-Copland"),(1996,"Windows NT 4.0","WindowsNT4-Workstation"),
 (1996,"OS/2 Warp 4","OS2-Warp"),(1998,"KDE 1.0","KDE1"),(1998,"Windows 98","Windows98"),
 (1998,"Rhapsody DR2","RhapsodyDR2"),(1999,"Mac OS 9","MacOS9-Authentic"),(2000,"BeOS 5","BeOSClassic"),(2000,"Windows 2000","Windows2000"),
 (2000,"Windows Me","WindowsMe"),(2000,"Solaris 8 (CDE)","Solaris8-CDE"),
 (2001,"Mac OS 9.2 Classic","MacOS9-Classic"),(2001,"Mac OS X 10.0 Cheetah","MacOSX-Cheetah"),(2001,"Windows XP","WindowsXP"),
 (2003,"QNX 6.2.1 Photon","QNX621-Photon"),(2003,"Windows Longhorn 4051","WindowsLonghorn4051"),(2005,"Mac OS X Tiger","MacOSX-Tiger"),
 (2007,"Windows Vista","WindowsVista"),(2008,"Amiga Workbench 4.1","AmigaWorkbench41"),(2009,"Mac OS X Snow Leopard","MacOSX-SnowLeopard"),
 (2009,"Windows 7","Windows7"),(2012,"OS X Mountain Lion","MacOSX-Aqua"),(2013,"OS X Mavericks","MacOSX-Mavericks")]
CUSTOM = [("Mac OS X · BeOS","MacOSX-BeOS"),("Windows XP · BeOS","WindowsXP-BeOS"),("Mac OS X · Luna","MacOSX-Luna"),("Windows XP · Aqua","WindowsXP-Aqua"),("Futurama","Futurama"),("Halloween","Halloween"),("Maiks Favourite","MaiksFavourite"),("Maiks Favourite II","MaiksFavouriteII")]
W, H, M = 3840, 2160, 72
BG, CARD, YEAR, NAME, DIM = (255,255,255), (240,240,242), (120,124,132), (28,30,34), (160,164,172)
HN = "/System/Library/Fonts/HelveticaNeue.ttc"
fYear = ImageFont.truetype(HN, 30, index=1); fName = ImageFont.truetype(HN, 30, index=0)
fCY = ImageFont.truetype(HN, 24, index=1); fCN = ImageFont.truetype(HN, 24, index=0)
fLabel = ImageFont.truetype(HN, 26, index=1)
page = Image.new("RGB", (W, H), BG); d = ImageDraw.Draw(page)

def shot(fname, x, y, w, h, r):
    im = Image.open(f"{S}/showcase/{fname}.png").convert("RGB").resize((round(w), round(h)), Image.LANCZOS)
    sh = Image.new("L", (round(w)+40, round(h)+40), 0); ImageDraw.Draw(sh).rounded_rectangle((20,28,round(w)+20,round(h)+28), r, fill=90)
    page.paste((40,44,52), (round(x)-20, round(y)-20), sh.filter(ImageFilter.GaussianBlur(12)))
    mask = Image.new("L", im.size, 0); ImageDraw.Draw(mask).rounded_rectangle((0,0,im.width-1,im.height-1), r, fill=255)
    page.paste(im, (round(x), round(y)), mask)
    d.rounded_rectangle((round(x), round(y), round(x)+im.width-1, round(y)+im.height-1), r, outline=(214,216,222), width=2)

def caption(x, y, a, b, fa, fb, ca, cb):
    d.text((x, y), a, font=fa, fill=ca); wa = d.textlength(a + "  /  ", font=fa)
    d.text((x + d.textlength(a, font=fa), y), "  /  ", font=fa, fill=DIM); d.text((x + wa, y), b, font=fb, fill=cb)

# main grid 6 x 5
cols, rows, gx, gy, cap = 6, 5, 28, 30, 54
ratio = 1912/2940
h = (H - 2*M - rows*cap - (rows-1)*gy) / rows; w = h / ratio
for i, (yr, name, f) in enumerate(sorted(MAIN, key=lambda t: t[0])):
    c, r = i % cols, i // cols
    x = M + c*(w+gx); y = M + r*(h+cap+gy)
    shot(f, x, y, w, h, 12); caption(x+2, y+h+12, str(yr), name, fYear, fName, YEAR, NAME)
gridR = M + cols*w + (cols-1)*gx
# custom column, set apart by a hairline
lx = gridR + 44; d.line((lx, M+20, lx, H-M-20), fill=(222,224,228), width=2)
cw = 340; chh = cw*ratio; ccap = 44; cgy = 26
total = 60 + len(CUSTOM)*(chh+ccap) + (len(CUSTOM)-1)*cgy
y0 = (H - total)/2; cx = lx + (W - M - lx - cw)/2
d.text((cx, y0), "CUSTOM", font=fLabel, fill=DIM)
y = y0 + 60
for name, f in CUSTOM:
    shot(f, cx, y, cw, chh, 10); d.text((cx+2, y+chh+10), name, font=fCN, fill=YEAR); y += chh + ccap + cgy
page.save(OUT, "PDF", resolution=200.0, quality=92)
page.save(OUT.replace(".pdf", ".png"))
print(round(w), round(h), round(cw), round(chh))
