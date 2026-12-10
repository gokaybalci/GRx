"""Draw GRx's chat background patterns: seamless tiles, faint marks on a transparent background
(the chat theme's background color shows through). Upload the output folder to the server's
backgrounds folder (/srv/media/ipa/backgrounds), where GRx downloads them from.

usage: python3 -I tools/make_patterns.py OUT_DIR
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw

SIZE = 360  # pixels; GRx tiles it at @3x, so 120 points per tile
SS = 3      # drawn larger, then scaled down for smooth edges


def tile(draw_marks):
    big = SIZE * SS
    img = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Each mark is drawn at its spot and shifted by one tile in every direction, so edges wrap.
    def wrap(fn):
        for dx in (-big, 0, big):
            for dy in (-big, 0, big):
                fn(d, dx, dy)
    draw_marks(wrap, big, random.Random(7))
    return img.resize((SIZE, SIZE), Image.LANCZOS)


def spots(rnd, big, n):
    """n x n evenly spread spots, each nudged a little so it doesn't look like a grid."""
    cell = big / n
    return [((i + 0.5 + rnd.uniform(-0.3, 0.3)) * cell, (j + 0.5 + rnd.uniform(-0.3, 0.3)) * cell)
            for i in range(n) for j in range(n)]


def stars(wrap, big, rnd):
    ink = (255, 255, 255, 70)
    for x, y in spots(rnd, big, 4):
        r = rnd.uniform(14, 34)
        pts = []
        for i in range(8):  # four-point sparkle
            a = i * math.pi / 4
            rr = r if i % 2 == 0 else r * 0.28
            pts.append((math.cos(a) * rr, math.sin(a) * rr))
        wrap(lambda d, dx, dy, x=x, y=y, pts=pts: d.polygon([(x + dx + px, y + dy + py) for px, py in pts], fill=ink))
    for _ in range(30):
        x, y, r = rnd.uniform(0, big), rnd.uniform(0, big), rnd.uniform(3, 7)
        wrap(lambda d, dx, dy, x=x, y=y, r=r: d.ellipse([x + dx - r, y + dy - r, x + dx + r, y + dy + r], fill=ink))


def waves(wrap, big, rnd):
    ink = (255, 255, 255, 55)
    rows = 6
    for row in range(rows):
        y0 = (row + 0.5) * big / rows
        amp = big / rows * 0.22
        pts = [(x, y0 + amp * math.sin(2 * math.pi * 2 * x / big + row)) for x in range(0, big + 1, 6)]
        wrap(lambda d, dx, dy, pts=pts: d.line([(px + dx, py + dy) for px, py in pts], fill=ink, width=7))


def leaves(wrap, big, rnd):
    ink = (255, 255, 255, 50)
    for x, y in spots(rnd, big, 4):
        length, width, angle = rnd.uniform(70, 110), rnd.uniform(26, 38), rnd.uniform(0, math.pi)
        c, s = math.cos(angle), math.sin(angle)
        outline = []
        for i in range(41):  # pointed leaf: width follows sin along its length
            t = i / 40
            outline.append((t - 0.5, 0.5 * math.sin(math.pi * t)))
        outline += [(px, -py) for px, py in reversed(outline)]
        pts = [(x + (px * length) * c - (py * width) * s, y + (px * length) * s + (py * width) * c) for px, py in outline]
        vein = [(x - 0.45 * length * c, y - 0.45 * length * s), (x + 0.45 * length * c, y + 0.45 * length * s)]
        def leaf(d, dx, dy, pts=pts, vein=vein):
            d.polygon([(px + dx, py + dy) for px, py in pts], fill=ink)
            d.line([(px + dx, py + dy) for px, py in vein], fill=(0, 0, 0, 0), width=4)
        wrap(leaf)


def doodles(wrap, big, rnd):
    ink = (120, 90, 50, 60)
    kinds = ['circle', 'plus', 'triangle', 'squiggle', 'heart']
    for i, (x, y) in enumerate(spots(rnd, big, 4)):
        r, kind = rnd.uniform(20, 32), kinds[(i * 3) % len(kinds)]
        def mark(d, dx, dy, x=x, y=y, r=r, kind=kind):
            cx, cy = x + dx, y + dy
            if kind == 'circle':
                d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=ink, width=7)
            elif kind == 'plus':
                d.line([(cx - r, cy), (cx + r, cy)], fill=ink, width=8)
                d.line([(cx, cy - r), (cx, cy + r)], fill=ink, width=8)
            elif kind == 'triangle':
                pts = [(cx + r * math.cos(a), cy + r * math.sin(a)) for a in (-math.pi / 2, math.pi / 6, 5 * math.pi / 6)]
                d.line(pts + [pts[0]], fill=ink, width=7, joint='curve')
            elif kind == 'squiggle':
                d.line([(cx - r * 1.4 + t, cy + r * 0.4 * math.sin(t / 9)) for t in range(0, int(r * 2.8), 4)], fill=ink, width=7)
            else:
                pts = [(cx + r * 0.06 * 16 * math.sin(t) ** 3,
                        cy - r * 0.06 * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)))
                       for t in [k * 2 * math.pi / 60 for k in range(61)]]
                d.line(pts, fill=ink, width=7, joint='curve')
        wrap(mark)


PATTERNS = {'stars': stars, 'waves': waves, 'leaves': leaves, 'doodles': doodles}

if __name__ == '__main__':
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, fn in PATTERNS.items():
        img = tile(fn)
        assert img.size == (SIZE, SIZE) and img.getextrema()[3][1] > 0, name  # drew something
        img.save(os.path.join(out, name + '.png'), optimize=True)
        print(name, os.path.getsize(os.path.join(out, name + '.png')), 'bytes')
