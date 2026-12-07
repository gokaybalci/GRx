"""Render IGG's alternate app icons into icons/ (build_ipa.py installs them in place of Instagram's).

usage: python3 -I tools/make_icons.py
Each icon is its own concept, drawn at 2048px and downsampled. iOS masks the corners itself.
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

N = 2048
SIZES = {'@2x': 120, '@3x': 180, '-iPad@2x': 152, '-iPadPro@2x': 167}
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'icons')
SERIF = '/usr/share/fonts/google-noto/NotoSerif-BlackItalic.ttf'


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


def vgrad(w, h, top, bottom):
    """Vertical gradient image from top to bottom color."""
    mask = Image.linear_gradient('L').resize((w, h))
    return Image.composite(Image.new('RGB', (w, h), rgb(bottom)), Image.new('RGB', (w, h), rgb(top)), mask)


def circle_mask(cx, cy, r):
    m = Image.new('L', (N, N))
    ImageDraw.Draw(m).ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    return m


def pt(cx, cy, r, deg):
    a = math.radians(deg)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def aperture():
    img = vgrad(N, N, '#1c2140', '#06070f')
    c, R, r_in = N / 2, 0.36 * N, 0.11 * N
    colors = ['#feda75', '#fa7e1e', '#d62976', '#962fbf', '#4f5bd5', '#2ec4b6']
    blades = Image.new('RGB', (N, N))
    d = ImageDraw.Draw(blades)
    for k in range(6):
        a0, a1 = k * 60, (k + 1) * 60
        poly = [pt(c, c, r_in, a0), pt(c, c, r_in, a1), pt(c, c, 1.6 * R, a1 + 25), pt(c, c, 1.6 * R, a0 + 25)]
        d.polygon(poly, fill=rgb(colors[k]))
        d.line(poly[:1] + poly[3:], fill=(6, 7, 15), width=round(0.012 * N))  # blade seam
    img.paste(blades, mask=circle_mask(c, c, R))
    ImageDraw.Draw(img).ellipse((c - R, c - R, c + R, c + R), outline=(235, 235, 245), width=round(0.025 * N))
    return img


def polaroid():
    img = vgrad(N, N, '#f3e9d2', '#d9c7a1')
    card = Image.new('RGBA', (N, N))
    d = ImageDraw.Draw(card)
    x0, y0, x1, y1 = 0.24 * N, 0.17 * N, 0.76 * N, 0.83 * N
    d.rounded_rectangle((x0, y0, x1, y1), radius=0.02 * N, fill=(252, 250, 245, 255))
    px0, py0, px1, py1 = x0 + 0.04 * N, y0 + 0.04 * N, x1 - 0.04 * N, y1 - 0.17 * N
    stripes = ['#264653', '#2a9d8f', '#e9c46a', '#f4a261', '#e76f51']
    h = (py1 - py0) / len(stripes)
    for i, s in enumerate(stripes):
        d.rectangle((px0, py0 + i * h, px1, py0 + (i + 1) * h), fill=rgb(s))
    sun = (px0 + px1) / 2, py0 + 0.55 * (py1 - py0), 0.11 * N
    d.ellipse((sun[0] - sun[2], sun[1] - sun[2], sun[0] + sun[2], sun[1] + sun[2]), fill=(255, 243, 214, 255))
    d.rectangle((px0, sun[1], px1, py1), fill=rgb('#264653'))  # sun setting into the sea
    card = card.rotate(-9, resample=Image.BICUBIC, center=(N / 2, N / 2))
    shadow = Image.new('RGBA', (N, N), (60, 40, 10, 0))
    shadow.putalpha(card.getchannel('A').point(lambda a: a * 0.45).filter(ImageFilter.GaussianBlur(0.03 * N)))
    img.paste(shadow, (round(0.02 * N), round(0.035 * N)), shadow)
    img.paste(card, (0, 0), card)
    return img


def neon():
    img = Image.new('RGB', (N, N), rgb('#07020f'))
    w = round(0.035 * N)

    def tube(draw_fn, color):
        layer = Image.new('L', (N, N))
        draw_fn(ImageDraw.Draw(layer), w)
        for blur, strength in ((0.06, 1.0), (0.02, 1.0)):
            glow = layer.filter(ImageFilter.GaussianBlur(blur * N)).point(lambda a: min(255, a * 2))
            img.paste(Image.new('RGB', (N, N), color), mask=glow.point(lambda a: a * strength))
        core = Image.new('L', (N, N))
        draw_fn(ImageDraw.Draw(core), w // 3)
        img.paste(Image.new('RGB', (N, N), (255, 240, 250)), mask=core)

    tube(lambda d, w: d.rounded_rectangle((0.22 * N, 0.22 * N, 0.78 * N, 0.78 * N), 0.16 * N, outline=255, width=w),
         rgb('#ff2bd6'))
    tube(lambda d, w: d.ellipse((0.37 * N, 0.37 * N, 0.63 * N, 0.63 * N), outline=255, width=w), rgb('#2bf0ff'))
    tube(lambda d, w: d.ellipse((0.64 * N, 0.29 * N, 0.69 * N, 0.34 * N), outline=255, width=w), rgb('#2bf0ff'))
    return img


def glass():
    img = Image.new('RGB', (N, N), rgb('#120c2a'))
    d = ImageDraw.Draw(img)
    for (x, y, r, col) in ((0.2, 0.25, 0.32, '#ff4fa3'), (0.85, 0.3, 0.3, '#ffa63d'),
                           (0.3, 0.9, 0.35, '#3d7bff'), (0.85, 0.85, 0.25, '#8b5cf6')):
        d.ellipse(((x - r) * N, (y - r) * N, (x + r) * N, (y + r) * N), fill=rgb(col))
    img = img.filter(ImageFilter.GaussianBlur(0.09 * N))
    box = (round(0.2 * N), round(0.2 * N), round(0.8 * N), round(0.8 * N))
    pane = Image.new('L', (N, N))
    ImageDraw.Draw(pane).rounded_rectangle(box, 0.15 * N, fill=255)
    frosted = Image.blend(img.filter(ImageFilter.GaussianBlur(0.05 * N)), Image.new('RGB', (N, N), 'white'), 0.28)
    img.paste(frosted, mask=pane)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(box, 0.15 * N, outline=(255, 255, 255), width=round(0.008 * N))
    d.ellipse((0.38 * N, 0.38 * N, 0.62 * N, 0.62 * N), outline=(255, 255, 255), width=round(0.04 * N))
    d.ellipse((0.66 * N, 0.29 * N, 0.71 * N, 0.34 * N), fill=(255, 255, 255))
    return img


def pixel():
    g = 16
    pal = {'bg': rgb('#5b2a86'), 'bg2': rgb('#6a3596'), 'K': rgb('#1b1029'), 'W': rgb('#f7f3e8'),
           'G': rgb('#cfc6b8'), 'L': rgb('#3fa7f5'), 'D': rgb('#1d5fa8'), 'H': (255, 255, 255), 'R': rgb('#ff4d6d')}
    small = Image.new('RGB', (g, g))
    for y in range(g):
        for x in range(g):
            body = 1 <= x <= 14 and 4 <= y <= 13
            bump = 3 <= x <= 6 and 2 <= y <= 4
            edge = (body and (x in (1, 14) or y in (4, 13))) or (bump and (x in (3, 6) or y == 2))
            dist = math.hypot(x - 7.5, y - 8.5)
            c = pal['bg'] if (x + y) % 2 else pal['bg2']
            if body or bump:
                c = pal['K'] if edge else (pal['G'] if y >= 12 else pal['W'])
                if dist < 3.2:
                    c = pal['K']
                if dist < 2.3:
                    c = pal['D'] if x + y > 16 else pal['L']
                if (x, y) == (6, 7):
                    c = pal['H']
                if (x, y) in ((11, 6), (12, 6)):
                    c = pal['R']
            small.putpixel((x, y), c)
    return small.resize((N, N), Image.NEAREST)


def orbit():
    img = Image.radial_gradient('L').resize((N, N))
    img = Image.composite(Image.new('RGB', (N, N), rgb('#04020c')), Image.new('RGB', (N, N), rgb('#2a1a6e')), img)
    d = ImageDraw.Draw(img)
    rnd = random.Random(7)
    for _ in range(140):
        x, y, s = rnd.random() * N, rnd.random() * N, rnd.choice((3, 4, 6, 9))
        d.ellipse((x - s, y - s, x + s, y + s), fill=(255, 255, 255))
    c, r, angle = N / 2, 0.24 * N, -22
    ring = Image.new('L', (N, N))
    ImageDraw.Draw(ring).ellipse((c - 0.44 * N, c - 0.1 * N, c + 0.44 * N, c + 0.1 * N), outline=255,
                                 width=round(0.03 * N))
    ring = ring.rotate(angle, resample=Image.BICUBIC)
    front = Image.new('L', (N, N))
    ImageDraw.Draw(front).rectangle((0, c, N, N), fill=255)
    front = Image.composite(ring, Image.new('L', (N, N)), front.rotate(angle))
    ring_color = Image.new('RGB', (N, N), rgb('#ffd7a8'))
    img.paste(ring_color, mask=ring)
    img.paste(vgrad(N, N, '#ffb347', '#ff2e88'), mask=circle_mask(c, c, r))
    shade = circle_mask(c + 0.08 * N, c - 0.08 * N, r).point(lambda a: 255 - a)
    img.paste(Image.new('RGB', (N, N), rgb('#7a0f52')), mask=Image.composite(shade, Image.new('L', (N, N)),
                                                                              circle_mask(c, c, r)).point(lambda a: a // 2))
    img.paste(ring_color, mask=front)
    return img


def sticker():
    img = Image.new('RGB', (N, N), rgb('#ffd23f'))
    d = ImageDraw.Draw(img)
    rnd = random.Random(3)
    cols = ['#ff4f79', '#3bceac', '#540d6e', '#1b1b1b', '#ffffff']
    w = round(0.018 * N)
    for _ in range(22):
        x, y, col = rnd.random() * N, rnd.random() * N, rgb(rnd.choice(cols))
        kind, s = rnd.randrange(3), 0.035 * N
        if kind == 0:
            d.ellipse((x - s / 2, y - s / 2, x + s / 2, y + s / 2), fill=col)
        elif kind == 1:
            d.polygon([(x, y - s), (x + s, y + s), (x - s, y + s)], outline=col, width=w)
        else:
            d.line([(x + i * s * 0.6, y + (s * 0.5 if i % 2 else -s * 0.5)) for i in range(5)], fill=col, width=w,
                   joint='curve')
    k, off = rgb('#1b1b1b'), 0.03 * N
    box = (0.21 * N, 0.21 * N, 0.77 * N, 0.77 * N)
    ow = round(0.03 * N)
    d.rounded_rectangle([v + off for v in box], 0.13 * N, fill=k)  # hard offset shadow
    d.rounded_rectangle(box, 0.13 * N, fill=(255, 255, 255), outline=k, width=ow)
    d.ellipse((0.35 * N, 0.35 * N, 0.63 * N, 0.63 * N), fill=rgb('#ff4f79'), outline=k, width=ow)
    d.ellipse((0.43 * N, 0.41 * N, 0.48 * N, 0.46 * N), fill=(255, 255, 255))
    d.ellipse((0.63 * N, 0.28 * N, 0.69 * N, 0.34 * N), fill=k)
    return img


def monogram():
    img = Image.new('RGB', (N, N), rgb('#0d0d0d'))
    mask = Image.new('L', (N, N))
    font = ImageFont.truetype(SERIF, round(1.1 * N))
    ImageDraw.Draw(mask).text((0.52 * N, 0.36 * N), 'g', font=font, fill=255, anchor='mm')
    fill = vgrad(N, N, '#ffe29f', '#ff3c6e')
    img.paste(fill, mask=mask)
    return img


def eye():
    img = vgrad(N, N, '#ff5f6d', '#ffc371')
    c, r = N / 2, 0.62 * N
    white = Image.composite(circle_mask(c, c - 0.42 * N, r), Image.new('L', (N, N)), circle_mask(c, c + 0.42 * N, r))
    shadow = white.filter(ImageFilter.GaussianBlur(0.03 * N)).point(lambda a: a // 3)
    img.paste(Image.new('RGB', (N, N), rgb('#7a1530')), (0, round(0.02 * N)), shadow)
    img.paste(Image.new('RGB', (N, N), rgb('#fffaf3')), mask=white)
    iris = Image.composite(circle_mask(c, c, 0.17 * N), Image.new('L', (N, N)), white)
    img.paste(vgrad(N, N, '#2b59c3', '#11204f'), mask=iris)
    d = ImageDraw.Draw(img)
    p = 0.075 * N
    d.ellipse((c - p, c - p, c + p, c + p), fill=rgb('#05070f'))
    d.ellipse((c + 0.03 * N, c - 0.09 * N, c + 0.08 * N, c - 0.04 * N), fill=(255, 255, 255))
    return img


def synthwave():
    img = vgrad(N, N, '#1a0b3d', '#c2185b')
    d = ImageDraw.Draw(img)
    horizon = 0.64 * N
    c, r = N / 2, 0.27 * N
    sun = circle_mask(c, horizon - 0.07 * N, r)
    bands = ImageDraw.Draw(sun)
    y, gap = horizon - 0.12 * N, 0.012 * N
    while y < horizon:  # widening slits across the lower half of the sun
        bands.rectangle((0, y, N, y + gap), fill=0)
        y += 0.045 * N
        gap *= 1.35
    img.paste(vgrad(N, N, '#ffe66d', '#ff3d7f'), mask=sun)
    d.rectangle((0, horizon, N, N), fill=rgb('#12002b'))
    line, w = rgb('#ff2bd6'), round(0.008 * N)
    for i in range(-8, 9):
        d.line([(c + i * 0.06 * N, horizon), (c + i * 0.35 * N, N)], fill=line, width=w)
    y, step = horizon, 0.02 * N
    while y < N:
        d.line([(0, y), (N, y)], fill=line, width=w)
        step *= 1.45
        y += step
    return img


ICONS = {'Aperture': aperture, 'Polaroid': polaroid, 'Neon': neon, 'Glass': glass, 'Pixel': pixel,
         'Orbit': orbit, 'Sticker': sticker, 'Monogram': monogram, 'Eye': eye, 'Synthwave': synthwave}


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):  # drop icons from earlier runs
        if f.endswith('.png'):
            os.remove(os.path.join(OUT, f))
    for name, draw in ICONS.items():
        master = draw().convert('RGB')  # icons must be opaque
        for suffix, px in SIZES.items():
            master.resize((px, px), Image.LANCZOS).save(os.path.join(OUT, f'{name}{suffix}.png'), optimize=True)
    print('wrote', len(ICONS) * len(SIZES), 'files to', os.path.normpath(OUT))


if __name__ == '__main__':
    main()
