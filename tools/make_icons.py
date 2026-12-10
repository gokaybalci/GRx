"""Render GRx's alternate app icons into icons/ (build_ipa.py installs them in place of Instagram's).

usage: python3 -I tools/make_icons.py
Instagram's camera glyph in ten styles plus GRx's pill, drawn at 2048px and downsampled. iOS masks the corners itself.
"""
import math
import os
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

N = 2048
SIZES = {'@2x': 120, '@3x': 180, '-iPad@2x': 152, '-iPadPro@2x': 167}
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'icons')
SANS = '/usr/share/fonts/google-noto/NotoSans-Bold.ttf'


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


def ramp(gray, colors):
    """Color an L image by mapping 0..255 through evenly spaced colors."""
    stops = [rgb(c) for c in colors]
    luts = [[], [], []]
    for v in range(256):
        t = v / 255 * (len(stops) - 1)
        i = min(int(t), len(stops) - 2)
        f = t - i
        for ch in range(3):
            luts[ch].append(round(stops[i][ch] + (stops[i + 1][ch] - stops[i][ch]) * f))
    return Image.merge('RGB', [gray.point(luts[ch]) for ch in range(3)])


def diag():
    """Gradient from the bottom-left corner (0) to the top-right (255)."""
    down = Image.linear_gradient('L').resize((N, N))  # 0 at the top
    return Image.blend(down.transpose(Image.FLIP_TOP_BOTTOM), down.transpose(Image.TRANSPOSE), 0.5)


def glyph(w, s=1.3, dx=0.0, dy=0.0):
    """Instagram's camera glyph (rounded square, lens, dot) as a mask; w is the stroke width as a fraction of N."""
    m = Image.new('L', (N, N))
    d = ImageDraw.Draw(m)
    c, h, w = (0.5 + dx) * N, 0.5 + dy, round(w * s * N)
    cy = h * N
    a = 0.25 * s * N
    d.rounded_rectangle((c - a, cy - a, c + a, cy + a), 0.13 * s * N, outline=255, width=w)
    r = 0.115 * s * N
    d.ellipse((c - r, cy - r, c + r, cy + r), outline=255, width=w)
    p, q = c + 0.135 * s * N, cy - 0.135 * s * N
    r = 0.032 * s * N
    d.ellipse((p - r, q - r, p + r, q + r), fill=255)
    return m


def shift(mask, dx, dy):
    return ImageChops.offset(mask, round(dx * N), round(dy * N))


def emboss(img, mask, fill, hi, lo, depth=0.02, soft=0.015):
    """Raised glyph: a soft drop shadow, the fill, and a lit top-left rim."""
    shadow = shift(mask, depth, depth).filter(ImageFilter.GaussianBlur(soft * N)).point(lambda a: a * 0.7)
    img.paste(Image.new('RGB', (N, N), rgb(lo)), mask=shadow)
    img.paste(fill if isinstance(fill, Image.Image) else Image.new('RGB', (N, N), rgb(fill)), mask=mask)
    rim = ImageChops.subtract(mask, shift(mask, depth / 2, depth / 2)).filter(ImageFilter.GaussianBlur(0.004 * N))
    img.paste(Image.new('RGB', (N, N), rgb(hi)), mask=rim)
    return img


def blobs(img, spots, blur):
    d = ImageDraw.Draw(img)
    for (x, y, r, col) in spots:
        d.ellipse(((x - r) * N, (y - r) * N, (x + r) * N, (y + r) * N), fill=rgb(col))
    return img.filter(ImageFilter.GaussianBlur(blur * N))


# Light

def clay():
    img = Image.composite(Image.new('RGB', (N, N), rgb('#fcd58e')), Image.new('RGB', (N, N), rgb('#f6a3c9')), diag())
    return emboss(img, glyph(0.075), '#fde6df', '#ffffff', '#c46a86', depth=0.025, soft=0.025)


def line():
    img = Image.new('RGB', (N, N), rgb('#f7f0e4'))
    img.paste(Image.new('RGB', (N, N), rgb('#1c1a18')), mask=glyph(0.01, s=1.2, dx=-0.055, dy=0.055))
    img.paste(Image.new('RGB', (N, N), rgb('#c4664a')), mask=glyph(0.012))
    return img


def retro():
    img = Image.new('RGB', (N, N), rgb('#ecdcb9'))
    d = ImageDraw.Draw(img)
    bands = ['#3c7f7d', '#e8b04b', '#e2782f', '#b44a2c']
    bw = 0.07 * N
    for i, col in enumerate(bands):  # wavy 70s stripes running behind the camera
        top = [(x, 0.36 * N + i * bw + 0.06 * N * math.sin(x / N * 2 * math.pi)) for x in range(0, N + 1, 16)]
        d.polygon(top + [(x, y + bw) for x, y in reversed(top)], fill=rgb(col))
    k = rgb('#4a2e1c')
    d.rounded_rectangle((0.1 * N, 0.15 * N, 0.9 * N, 0.85 * N), 0.09 * N, fill=rgb('#f3e7cb'), outline=k,
                        width=round(0.025 * N))
    for i, col in enumerate(bands):  # the old camera's rainbow stripe
        x = 0.24 * N + i * 0.045 * N
        d.rectangle((x, 0.16 * N, x + 0.045 * N, 0.36 * N), fill=rgb(col))
    d.rounded_rectangle((0.66 * N, 0.24 * N, 0.78 * N, 0.32 * N), 0.016 * N, fill=k)
    c = N / 2 + 0.03 * N
    for r, col in ((0.23, '#4a2e1c'), (0.19, '#d9822b'), (0.12, '#3b2416')):
        d.ellipse((N / 2 - r * N, c - r * N, N / 2 + r * N, c + r * N), fill=rgb(col))
    d.ellipse((0.54 * N, c - 0.08 * N, 0.58 * N, c - 0.04 * N), fill=(255, 245, 225))
    return img


def doodle():
    img = blobs(Image.new('RGB', (N, N), rgb('#fbfaf7')),
                ((0.42, 0.45, 0.2, '#f7a9a0'), (0.58, 0.58, 0.18, '#fbc58f'), (0.5, 0.42, 0.12, '#f39bb8')), 0.05)
    img.paste(Image.new('RGB', (N, N), rgb('#f28c95')), mask=circle_mask(N / 2, N / 2, 0.1 * N))
    ink = Image.new('RGB', (N, N), rgb('#2a2321'))
    rnd = random.Random(5)
    for _ in range(3):  # a few loose passes like a pen sketch
        m = glyph(0.009, dx=rnd.uniform(-0.008, 0.008), dy=rnd.uniform(-0.008, 0.008))
        img.paste(ink, mask=m.rotate(rnd.uniform(-1.5, 1.5), resample=Image.BICUBIC))
    return img


def glass():
    img = blobs(Image.new('RGB', (N, N), rgb('#f1ecf7')),
                ((0.15, 0.2, 0.35, '#f9b3d1'), (0.9, 0.2, 0.3, '#ade3f5'), (0.2, 0.9, 0.35, '#fde3a6'),
                 (0.85, 0.85, 0.3, '#d6c1f5')), 0.1)
    mask = glyph(0.07)
    frost = Image.blend(img, Image.new('RGB', (N, N), 'white'), 0.7)
    return emboss(img, mask, frost, '#ffffff', '#9c7fb8', depth=0.02, soft=0.03)


# Dark

def neon():
    img = vgrad(N, N, '#101a33', '#07060f')

    def tube(mask, color):
        for blur in (0.05, 0.015):
            glow = mask.filter(ImageFilter.GaussianBlur(blur * N)).point(lambda a: min(255, a * 2))
            img.paste(color, mask=glow)
        core = mask.filter(ImageFilter.MinFilter(9))
        img.paste(Image.new('RGB', (N, N), (255, 240, 252)), mask=core)

    sweep = ramp(Image.linear_gradient('L').rotate(90).resize((N, N)), ['#2bd9ff', '#7b5cff', '#ff2bd6'])
    tube(glyph(0.03, s=1.45), sweep)
    return img


def gold():
    img = Image.new('RGB', (N, N), rgb('#121214'))
    veins = Image.new('L', (N, N))
    d = ImageDraw.Draw(veins)
    rnd = random.Random(11)
    for _ in range(7):  # marble veins
        x, y = rnd.random() * N, rnd.random() * N
        pts = [(x, y)]
        for _ in range(8):
            x, y = x + rnd.uniform(0.02, 0.12) * N, y + rnd.uniform(-0.08, 0.08) * N
            pts.append((x, y))
        d.line(pts, fill=rnd.randrange(90, 180), width=rnd.choice((6, 10, 14)), joint='curve')
    img.paste(Image.new('RGB', (N, N), rgb('#6b6b70')), mask=veins.filter(ImageFilter.GaussianBlur(4)))
    return emboss(img, glyph(0.065), vgrad(N, N, '#f8e49a', '#a6772a'), '#fff6cc', '#000000', depth=0.015)


def holo():
    img = vgrad(N, N, '#2b2050', '#0b0a1b')
    foil = ramp(diag(), ['#ffb3d9', '#b3c7ff', '#a6fff0', '#fff1a6', '#ffb3d9', '#c9a6ff'])
    return emboss(img, glyph(0.07), foil, '#ffffff', '#000000', depth=0.012)


def pixel():
    g = 24
    small = Image.new('RGB', (g, g))
    hues = ['#feda75', '#fa7e1e', '#d62976', '#962fbf', '#4f5bd5']
    lo, hi = 3, 20
    for y in range(g):
        for x in range(g):
            c = rgb('#2c313c') if x % 2 == y % 2 else rgb('#262a33')  # checker grid
            block = lo <= x <= hi and lo <= y <= hi and min(x - lo, hi - x) + min(y - lo, hi - y) >= 2
            if block:
                t = ((x - lo) + (hi - y)) / (2 * (hi - lo) + 1)  # bottom-left warm to top-right cool
                c = rgb(hues[int(t * len(hues))])
                ring = 6 <= x <= 17 and 6 <= y <= 17 and (x in (6, 17) or y in (6, 17))
                corner = x in (6, 17) and y in (6, 17)
                lens = 2.2 <= math.hypot(x - 11.5, y - 11.5) <= 3.4
                if (ring and not corner) or lens or (x, y) == (15, 8):
                    c = (255, 255, 255)
            small.putpixel((x, y), c)
    return small.resize((N, N), Image.NEAREST)


def stealth():
    img = vgrad(N, N, '#2c2c2f', '#0f0f11')
    return emboss(img, glyph(0.07), '#1b1b1d', '#55555b', '#000000', depth=0.018)


# GRx's own mark, the same pill the settings header draws (IGTPillImage in Helpers.mm)

def grx():
    img = vgrad(N, N, '#1d1d22', '#050506')
    pill = Image.new('L', (N, N))
    d = ImageDraw.Draw(pill)
    c, L, T, w = N / 2, 0.5 * N, 0.22 * N, round(0.04 * N)
    box = (c - L / 2, c - T / 2, c + L / 2, c + T / 2)
    half = Image.new('L', (N, N))
    ImageDraw.Draw(half).rounded_rectangle(box, T / 2, fill=255)
    ImageDraw.Draw(half).rectangle((c, 0, N, N), fill=0)
    pill.paste(half, mask=half)
    d.rounded_rectangle(box, T / 2, outline=255, width=w)
    sy, sw = c - 0.045 * N, round(0.028 * N)
    d.line((c - 0.17 * N, sy, c - 0.08 * N, sy), fill=0, width=sw)  # shine cut out of the solid half
    d.line((c + 0.07 * N, sy, c + 0.1 * N, sy), fill=255, width=sw)
    pill = pill.rotate(45, resample=Image.BICUBIC).transform((N, N), Image.AFFINE, (1, 0, 0, 0, 1, 0.09 * N))
    img.paste(Image.new('RGB', (N, N), 'white'), mask=pill)
    font = ImageFont.truetype(SANS, round(0.17 * N))
    ImageDraw.Draw(img).text((c, 0.8 * N), 'GRx', font=font, fill=(255, 255, 255), anchor='mm')
    return img

# Theme icons: one for each built-in theme (Doodles uses Doodle). Each draws Instagram's camera in the theme's colors
# with the theme's motif around it, so it still reads as Instagram.

def camera(img, fill='#ffffff', shade='#000000', w=0.06):
    """Instagram's camera glyph, raised a little off the background."""
    return emboss(img, glyph(w), fill, '#ffffff', shade, depth=0.014, soft=0.02)


def flower(d, cx, cy, r, petal='#fff7f9', edge='#ee6f93', core='#f9c74f', rot=0):
    """Five rounded petals around a gold center, r = the flower's radius."""
    for i in range(5):
        a = math.radians(rot + i * 72)
        px, py = cx + math.sin(a) * r * 0.52, cy - math.cos(a) * r * 0.52
        d.ellipse((px - r * 0.42, py - r * 0.42, px + r * 0.42, py + r * 0.42), fill=rgb(petal), outline=rgb(edge),
                  width=max(2, round(r * 0.07)))
    d.ellipse((cx - r * 0.26, cy - r * 0.26, cx + r * 0.26, cy + r * 0.26), fill=rgb(core))


def blossom():
    img = vgrad(N, N, '#ffe9ef', '#f4a0ba')
    d = ImageDraw.Draw(img)
    for x, y, r, rot in ((0.16, 0.18, 0.1, 10), (0.86, 0.84, 0.12, 40), (0.84, 0.14, 0.06, 20), (0.14, 0.86, 0.07, 55)):
        flower(d, x * N, y * N, r * N, rot=rot)  # petals scattered in the corners
    img = camera(img, '#ffffff', '#b8456b')
    flower(ImageDraw.Draw(img), N / 2, N / 2, 0.11 * N)  # the lens is a flower
    return img


def sparkle(d, x, y, r, fill):
    """Four-point star."""
    k = r * 0.22
    d.polygon([(x, y - r), (x + k, y - k), (x + r, y), (x + k, y + k), (x, y + r), (x - k, y + k), (x - r, y), (x - k, y - k)], fill=fill)


def starry():
    img = vgrad(N, N, '#1b2a6b', '#080b22')
    glow = Image.new('L', (N, N))
    ImageDraw.Draw(glow).ellipse((0.2 * N, 0.2 * N, 0.8 * N, 0.8 * N), fill=140)
    img.paste(Image.new('RGB', (N, N), rgb('#5b6fe0')), mask=glow.filter(ImageFilter.GaussianBlur(0.14 * N)).point(lambda a: a * 0.45))
    d = ImageDraw.Draw(img)
    rnd = random.Random(21)
    for _ in range(30):
        x, y = rnd.uniform(0.04, 0.96) * N, rnd.uniform(0.04, 0.96) * N
        r = rnd.uniform(0.004, 0.011) * N
        d.ellipse((x - r, y - r, x + r, y + r), fill=(235, 240, 255))
    img = camera(img, '#ffe9a8', '#000000', 0.055)  # moon-gold camera
    d = ImageDraw.Draw(img)
    sparkle(d, 0.69 * N, 0.31 * N, 0.05 * N, rgb('#ffffff'))  # in place of the camera's dot
    sparkle(d, 0.15 * N, 0.16 * N, 0.07 * N, rgb('#ffffff'))
    sparkle(d, 0.86 * N, 0.85 * N, 0.045 * N, rgb('#cfd8ff'))
    return img


def ocean():
    img = vgrad(N, N, '#7fe3e0', '#0b3a5c')
    d = ImageDraw.Draw(img)
    d.ellipse((0.66 * N, 0.08 * N, 0.88 * N, 0.3 * N), fill=rgb('#fff3c4'))  # sun
    layers = [(0.62, 0.04, '#2aa9c4', 5.0), (0.72, 0.045, '#1b84ab', 4.0), (0.83, 0.05, '#126289', 3.0), (0.93, 0.05, '#0b4469', 2.0)]
    for y0, amp, col, freq in layers:
        crest = [(x, y0 * N + amp * N * math.sin(x / N * freq * math.pi + y0 * 9)) for x in range(0, N + 1, 8)]
        d.polygon(crest + [(N, N), (0, N)], fill=rgb(col))
        d.line(crest, fill=(255, 255, 255), width=round(0.009 * N), joint='curve')  # foam
    return camera(img, '#ffffff', '#04243a', 0.058)


def garden():
    img = vgrad(N, N, '#dff5d0', '#6fbf73')

    def leaf(cx, cy, length, width, angle, fill, vein):
        layer = Image.new('RGBA', (N, N), (0, 0, 0, 0))
        ld = ImageDraw.Draw(layer)
        top = cy - length / 2
        pts = [(cx + width / 2 * math.sin(math.pi * i / 60) ** 0.8, top + length * i / 60) for i in range(61)]
        pts += [(cx - (x - cx), y) for x, y in reversed(pts)]
        ld.polygon(pts, fill=rgb(fill) + (255,))
        ld.line((cx, top + 0.04 * length, cx, cy + length * 0.6), fill=rgb(vein) + (255,), width=round(0.01 * N))
        for k in range(1, 6):
            y = top + length * (0.12 + k * 0.14)
            for sign in (1, -1):
                ld.line((cx, y, cx + sign * width * 0.34, y - length * 0.1), fill=rgb(vein) + (255,), width=round(0.006 * N))
        return layer.rotate(angle, center=(cx, cy), resample=Image.BICUBIC)

    # leaves growing in from the corners, behind the camera
    for cx, cy, ln, w, ang, col, vein in ((0.12, 0.88, 0.5, 0.2, -40, '#3f9d5c', '#2a7a45'), (0.9, 0.9, 0.46, 0.19, 35, '#2f8a4d', '#1d5f34'),
                                          (0.88, 0.1, 0.34, 0.14, 140, '#4cae67', '#2f8a4d'), (0.1, 0.12, 0.3, 0.12, -140, '#4cae67', '#2f8a4d')):
        layer = leaf(cx * N, cy * N, ln * N, w * N, ang, col, vein)
        img.paste(layer.convert('RGB'), mask=layer.split()[3])
    return camera(img, '#fbfff2', '#1d5f34', 0.058)


def terminal():
    img = vgrad(N, N, '#04160a', '#010603')
    glow = Image.new('L', (N, N))
    ImageDraw.Draw(glow).ellipse((0.12 * N, 0.12 * N, 0.88 * N, 0.88 * N), fill=150)
    img.paste(Image.new('RGB', (N, N), rgb('#0f6b2c')), mask=glow.filter(ImageFilter.GaussianBlur(0.16 * N)).point(lambda a: a * 0.5))
    mask = glyph(0.045, s=1.3)
    for blur in (0.045, 0.014):  # phosphor glow around the tube
        halo = mask.filter(ImageFilter.GaussianBlur(blur * N)).point(lambda a: min(255, a * 2))
        img.paste(Image.new('RGB', (N, N), rgb('#1fd160')), mask=halo)
    img.paste(Image.new('RGB', (N, N), rgb('#b9ffcf')), mask=mask.filter(ImageFilter.MinFilter(5)))
    d = ImageDraw.Draw(img)
    c = N / 2
    d.rectangle((c - 0.05 * N, c - 0.03 * N, c + 0.012 * N, c + 0.075 * N), fill=rgb('#b9ffcf'))  # block cursor in the lens
    scan = Image.new('L', (N, N), 0)
    sd = ImageDraw.Draw(scan)
    for y in range(0, N, 24):  # CRT scanlines
        sd.rectangle((0, y, N, y + 9), fill=70)
    img.paste(Image.new('RGB', (N, N), (0, 0, 0)), mask=scan)
    return img


ICONS = {'Clay': clay, 'Line': line, 'Retro': retro, 'Doodle': doodle, 'Glass': glass,
         'Neon': neon, 'Gold': gold, 'Holo': holo, 'Pixel': pixel, 'Stealth': stealth, 'GRx': grx,
         'Blossom': blossom, 'Starry': starry, 'Ocean': ocean, 'Garden': garden, 'Terminal': terminal}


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
