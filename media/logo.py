"""Draws the Designflaw <TBD> Loot logo (Void style: deep violet background, glowing faceted gem, title)."""
import math
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops

S = 2048
OUT = sys.argv[1]

ACCENT = (133, 117, 255)   # Theme accent  0.52 0.46 1.00
ACCENT2 = (217, 77, 255)   # Theme accent2 0.85 0.30 1.00
TITLE = (230, 240, 255)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


# Background: radial gradient, violet centre to near-black edge.
bg = Image.new("RGB", (S, S))
px = bg.load()
cx, cy = S / 2, S * 0.44
maxd = math.hypot(S / 2, S * 0.56)
inner, outer = (34, 24, 78), (6, 5, 14)
for y in range(S):
    for x in range(0, S):
        t = min(1.0, math.hypot(x - cx, y - cy) / maxd)
        px[x, y] = lerp(inner, outer, t ** 0.8)
img = bg.convert("RGBA")


def glow(shape_fn, color, blur, alpha=255):
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    shape_fn(d, color + (alpha,))
    return layer.filter(ImageFilter.GaussianBlur(blur))


# Gem geometry (brilliant cut seen from the side).
gx, gy = S / 2, S * 0.31
w = S * 0.20
table_w = w * 0.55                # half width of the table (top)
crown_h = S * 0.08
pav_h = S * 0.18
top = gy - crown_h
tip = (gx, gy + pav_h)
L, R = (gx - w, gy), (gx + w, gy)
TL, TR = (gx - table_w, top), (gx + table_w, top)
gem_outline = [TL, TR, R, tip, L]

# Halo behind the gem.
img.alpha_composite(glow(lambda d, c: d.ellipse([gx - w * 1.5, gy - w * 1.3, gx + w * 1.5, gy + w * 1.4], fill=c),
                         ACCENT, 160, 110))
img.alpha_composite(glow(lambda d, c: d.polygon(gem_outline, fill=c), ACCENT2, 60, 200))

# Ring (hexagon) around the gem.
ring_r = S * 0.265
hexa = [(gx + ring_r * math.cos(math.radians(a)), gy + S * 0.02 + ring_r * math.sin(math.radians(a)))
        for a in range(-90, 270, 60)]
img.alpha_composite(glow(lambda d, c: d.line(hexa + [hexa[0]], fill=c, width=30, joint="curve"), ACCENT, 25, 200))
d = ImageDraw.Draw(img)
d.line(hexa + [hexa[0]], fill=ACCENT + (255,), width=12, joint="curve")

# Facets.
n = 4                              # crown/pavilion facet columns per side of the table
crown_pts_top = [lerp(TL, TR, i / n) for i in range(n + 1)]
girdle_pts = [lerp(L, R, i / (n + 2)) for i in range(n + 3)]
facets = []
# Crown: table split into strips meeting the girdle.
facets.append(([TL, crown_pts_top[0], girdle_pts[1], L], 0.95))
for i in range(n):
    a, b = crown_pts_top[i], crown_pts_top[i + 1]
    c1, c2 = girdle_pts[i + 1], girdle_pts[i + 2]
    facets.append(([a, b, c2, c1], 0.55 + 0.4 * ((i % 2) == 0)))
facets.append(([crown_pts_top[-1], R, girdle_pts[-2]], 0.35))
# Pavilion: triangles from the girdle to the tip.
for i in range(n + 2):
    a, b = girdle_pts[i], girdle_pts[i + 1]
    facets.append(([a, b, tip], 0.15 + 0.7 * (i / (n + 1)) if i % 2 else 0.05 + 0.5 * (i / (n + 1))))

for poly, t in facets:
    base = lerp(ACCENT, ACCENT2, t)
    # top facets lighter
    if poly[0][1] < gy - 1:
        base = lerp(base, (255, 255, 255), 0.25)
    d.polygon(poly, fill=base + (255,))

# Table highlight.
d.polygon([TL, TR, lerp(TR, R, 0.15), lerp(TL, L, 0.15)], fill=lerp(ACCENT, (255, 255, 255), 0.55) + (255,))

# Facet edges and outline.
edge = (255, 255, 255, 110)
for poly, _ in facets:
    d.line(poly + [poly[0]], fill=edge, width=5)
d.line(gem_outline + [gem_outline[0]], fill=(255, 255, 255, 220), width=9, joint="curve")

# Sparkle on the upper left of the table.
sx, sy, sr = TL[0] + table_w * 0.35, top - S * 0.005, S * 0.045
spark = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sd = ImageDraw.Draw(spark)
sd.polygon([(sx, sy - sr), (sx + sr * 0.18, sy), (sx, sy + sr), (sx - sr * 0.18, sy)], fill=(255, 255, 255, 255))
sd.polygon([(sx - sr, sy), (sx, sy + sr * 0.18), (sx + sr, sy), (sx, sy - sr * 0.18)], fill=(255, 255, 255, 255))
img.alpha_composite(spark.filter(ImageFilter.GaussianBlur(14)))
img.alpha_composite(spark)

# Title: three centred lines, placed by their baseline.
def bahn(size, style):
    f = ImageFont.truetype("C:/Windows/Fonts/bahnschrift.ttf", int(S * size))
    try:
        f.set_variation_by_name(style)
    except Exception:
        pass
    return f


txt = Image.new("RGBA", (S, S), (0, 0, 0, 0))
td = ImageDraw.Draw(txt)


def line(text, f, baseline, fill, spacing):
    widths = [td.textlength(ch, font=f) for ch in text]
    x = S / 2 - (sum(widths) + spacing * (len(text) - 1)) / 2
    for ch, cw in zip(text, widths):
        td.text((x, S * baseline), ch, font=f, fill=fill + (255,), anchor="ls")
        x += cw + spacing


SUB = lerp(ACCENT, ACCENT2, 0.35)
line("DESIGNFLAW", bahn(0.07, "SemiBold"), 0.69, SUB, S * 0.03)
line("<TBD>", bahn(0.16, "Bold"), 0.86, TITLE, S * 0.015)
line("LOOT", bahn(0.07, "SemiBold"), 0.95, SUB, S * 0.045)

glow_mask = txt.getchannel("A").filter(ImageFilter.GaussianBlur(28))
img.alpha_composite(Image.merge("RGBA", (*Image.new("RGB", (S, S), ACCENT).split(), glow_mask)))
img.alpha_composite(txt)

img.convert("RGB").resize((512, 512), Image.LANCZOS).save(OUT, optimize=True)
print("wrote", OUT)
