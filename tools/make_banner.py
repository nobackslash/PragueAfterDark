"""Draws the project's image kit from scratch: banners, thumbnail and icon.

Usage: python tools/make_banner.py [folder]     (default: assets/brand)
Needs numpy, scipy, Pillow and the Garamond font that comes with Office.
Everything is generated here: no game files, no stock images.
"""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import gaussian_filter, map_coordinates, zoom

W, H, S = 1720, 880, 2          # final size and supersampling
MOON = (1330, 292, 176)         # x, y, radius
WATER = 782                     # waterline
rng = np.random.default_rng(28)
YY, XX = np.mgrid[0:H * S, 0:W * S].astype(np.float32) / S


def rgb(h):
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def fbm(cx, cy, octaves=6, seed=0):
    """Fractal noise 0..1 over the whole canvas; cx, cy = cells of the first octave."""
    r = np.random.default_rng(seed)
    out, amp, total = 0, 1.0, 0
    for o in range(octaves):
        nx, ny = int(cx * 2 ** o) + 4, int(cy * 2 ** o) + 4
        g = r.random((ny, nx)).astype(np.float32)
        yy = np.linspace(1, ny - 3, H)
        xx = np.linspace(1, nx - 3, W)
        n = map_coordinates(g, np.meshgrid(yy, xx, indexing="ij"), order=3, mode="nearest")
        out, total, amp = out + n * amp, total + amp, amp * .5
    return np.clip(zoom(out / total, S, order=1), 0, 1)


def over(img, color, a):
    return img + (color - img) * a[..., None]


def glow(img, color, a):
    return 1 - (1 - img) * (1 - np.clip(color * a[..., None], 0, 1))


class Shape:
    """A silhouette drawn in final-size coordinates, with a list of lit windows."""

    def __init__(self):
        self.im = Image.new("L", (W * S, H * S))
        self.d = ImageDraw.Draw(self.im)
        self.win = []

    def poly(self, *p, fill=255):
        self.d.polygon([(x * S, y * S) for x, y in p], fill=fill)

    def rect(self, a, b, c, d, fill=255):
        self.d.rectangle([a * S, b * S, c * S, d * S], fill=fill)

    def oval(self, a, b, c, d, fill=255):
        self.d.ellipse([a * S, b * S, c * S, d * S], fill=fill)

    def line(self, *p, w=1.2):
        self.d.line([(x * S, y * S) for x, y in p], fill=255, width=max(1, round(w * S)))

    def spire(self, x, base, top, w):
        """Slightly concave gothic spire with a ball and a cross on top."""
        h = base - top
        self.poly((x - w, base), (x - w * .55, base - h * .3), (x - w * .2, base - h * .7), (x, top),
                  (x + w * .2, base - h * .7), (x + w * .55, base - h * .3), (x + w, base))
        k = max(3, h * .09)
        self.line((x, top + 3), (x, top - k), w=.9)
        self.oval(x - 1.3, top - 1.3, x + 1.3, top + 1.3)

    def house(self, x, w, top, r):
        rh = w * r.uniform(.42, .75)
        kind = r.integers(4)
        self.rect(x, top, x + w, H)
        if kind == 0:                                   # side roof with dormers
            self.poly((x - 3, top), (x + w * .13, top - rh * .75), (x + w * .87, top - rh * .75), (x + w + 3, top))
            for i in range(max(1, int(w // 30))):
                dx = x + w * (.27 + .46 * (i / max(1, int(w // 30) - 1) if w >= 60 else .5))
                self.poly((dx - 5, top - rh * .3), (dx, top - rh * .3 - 12), (dx + 5, top - rh * .3))
        elif kind == 1:                                 # stepped gable
            for i in range(5):
                self.rect(x + w * .1 * i, top - rh * .2 * (i + 1), x + w * (1 - .1 * i), top)
        elif kind == 2:                                 # curved baroque gable
            self.poly((x - 2, top), (x + w * .16, top - rh * .1), (x + w * .24, top - rh * .5), (x + w * .36, top - rh * .6),
                      (x + w * .5, top - rh), (x + w * .64, top - rh * .6), (x + w * .76, top - rh * .5),
                      (x + w * .84, top - rh * .1), (x + w + 2, top))
        else:
            self.poly((x - 4, top + 2), (x + w / 2, top - rh), (x + w + 4, top + 2))
        for _ in range(r.integers(1, 3)):               # chimneys
            cx, ch = x + w * r.uniform(.2, .75), r.uniform(.72, 1.0)
            self.rect(cx, top - rh * ch, cx + 5, top)
            self.rect(cx - 1.2, top - rh * ch - 2, cx + 6.2, top - rh * ch)

    def row(self, x0, x1, y, var, wmin, wmax, seed, lit=.1, size=(3.4, 6), yend=H):
        r = np.random.default_rng(seed)
        x = x0
        while x < x1:
            w = r.uniform(wmin, wmax)
            top = (y(x) if callable(y) else y) + r.uniform(-var, var)
            self.house(x, w, top, r)
            n = max(2, int(w // (size[0] * 3.4)))
            for i in range(n):
                for j in range(9):
                    wy = top + 9 + j * size[1] * 2.5
                    if r.random() < lit and wy + size[1] < yend:
                        wx = x + w * (i + .5) / n - size[0] / 2
                        self.win.append((wx, wy, *size, r.uniform(.4, 1)))
            x += w - .5

    def mask(self):
        return np.asarray(self.im, np.float32) / 255


def paint(img, shape, top, bottom, y0, y1, rim=0., rim_px=1.4):
    """Fill a silhouette with a vertical haze gradient, moonlit edges and windows."""
    m = shape.mask()
    col = top + (bottom - top) * smooth(y0, y1, YY)[..., None]
    img = over(img, col, m)
    if rim:
        dx, dy = MOON[0] - XX, MOON[1] - YY
        d = np.hypot(dx, dy) + 1
        k = rim_px * S
        away = map_coordinates(m, [YY * S + dy / d * k, XX * S + dx / d * k], order=1, mode="nearest")
        img = glow(img, rgb("ff5a44"), np.clip(m - away, 0, 1) * rim * np.exp(-d / 420))
    if shape.win:
        wm = Image.new("L", (W * S, H * S))
        wd = ImageDraw.Draw(wm)
        for x, y, w, h, b in shape.win:
            wd.rectangle([x * S, y * S, (x + w) * S, (y + h) * S], fill=int(255 * b))
        wa = np.asarray(wm, np.float32) / 255 * m
        img = over(img, rgb("ffb25e"), wa * .92)
        img = glow(img, rgb("ff7a2a"), gaussian_filter(wa, 5 * S) * 1.5)
    return img


# ---------------------------------------------------------------- sky and moon
def sky():
    t = np.clip(YY / WATER, 0, 1)
    stops = [(0, "07060f"), (.35, "130a1a"), (.62, "2c0d20"), (.82, "56121f"), (1, "7a1d22")]
    img = np.stack([np.interp(t, [s[0] for s in stops], [rgb(s[1])[c] for s in stops]) for c in range(3)], -1)
    img = img.astype(np.float32)
    mx, my, mr = MOON
    d = np.hypot(XX - mx, YY - my)

    stars = np.zeros((H * S, W * S), np.float32)
    for _ in range(520):
        x, y = rng.uniform(0, W), rng.uniform(0, 520)
        stars[int(y * S), int(x * S)] = rng.pareto(2.2) * .5 + .3
    stars = gaussian_filter(np.clip(stars, 0, 4), .8) * 7 * smooth(540, 120, YY) * smooth(mr * 1.2, mr * 3.2, d)
    img = glow(img, rgb("f6dcd6"), np.clip(stars, 0, .95))

    img = glow(img, rgb("d0252b"), .62 * np.exp(-np.clip(d - mr, 0, None) / 95))
    img = glow(img, rgb("7a1720"), .55 * np.exp(-np.clip(d - mr, 0, None) / 330))

    # moon: seas, craters with rays, darkening at the limb
    seas = smooth(.44, .62, fbm(15, 8, 5, 5))
    grain = fbm(70, 36, 4, 6)
    tone = .80 - .34 * seas + .30 * (grain - .5)
    r2 = np.random.default_rng(11)
    for _ in range(95):
        a, q = r2.uniform(0, math.tau), mr * math.sqrt(r2.uniform(0, .93))
        cr = min(20, 2.2 + r2.pareto(2.1) * 3)
        cx, cy = mx + q * math.cos(a), my + q * math.sin(a)
        sq = math.sqrt(max(.12, 1 - (q / mr) ** 2))     # foreshortening near the limb
        ux, uy = math.cos(a), math.sin(a)
        u = ((XX - cx) * ux + (YY - cy) * uy) / sq
        v = -(XX - cx) * uy + (YY - cy) * ux
        e = np.hypot(u, v) / cr
        light = ((XX - cx) + (YY - cy)) / cr
        tone += np.exp(-((e - 1) / .22) ** 2) * (.05 + .09 * np.clip(light, -1, 1)) - .07 * (e < .9)
    ang = np.arctan2(YY - (my + 98), XX - (mx - 42))
    dist = np.hypot(YY - (my + 98), XX - (mx - 42))
    tone += .13 * np.clip(np.sin(ang * 11 + 2 * np.sin(ang * 5)), 0, 1) ** 3 * np.exp(-dist / 75) + .18 * np.exp(-(dist / 9) ** 2)
    limb = np.sqrt(np.clip(1 - (d / mr) ** 2, 0, 1))
    tone = np.clip(tone, 0, 1.1) * (.52 + .48 * limb ** .55) * (1.08 - .30 * smooth(-mr, mr, (YY - my) + (XX - mx) * .5))
    tones = [(0, "3a0710"), (.35, "8e1a1c"), (.62, "d53a2c"), (.85, "f4714a"), (1.1, "ffb58a")]
    mc = np.stack([np.interp(tone, [s[0] for s in tones], [rgb(s[1])[c] for s in tones]) for c in range(3)], -1)
    img = over(img, mc.astype(np.float32), smooth(mr + .7, mr - .7, d))

    # long clouds, lit from behind near the moon
    c = fbm(4, 15, 6, 21)
    band = np.exp(-((YY - 395) / 95) ** 2) + .55 * np.exp(-((YY - 150) / 70) ** 2)
    cl = smooth(.47, .70, c) * np.clip(band, 0, 1)
    near = np.exp(-np.clip(d - mr * .6, 0, None) / 210)[..., None]
    img = over(img, rgb("1c0a1a") * (1 - near) + rgb("5e1420") * near, cl * .80)
    edge = np.clip(cl - gaussian_filter(cl, 5 * S), 0, 1)
    return glow(img, rgb("ff6a4c"), edge * near[..., 0] * 1.3)


# ---------------------------------------------------------------- the city
def castle():
    s = Shape()
    s.poly((560, H), (700, 640), (820, 575), (930, 548), (1190, 540), (1420, 560), (1600, 610), (W, 640), (W, H))
    s.rect(842, 528, 1185, 580)                                 # palace
    s.poly((838, 528), (846, 517), (1181, 517), (1189, 528))
    for x in range(856, 1180, 17):
        s.rect(x, 511, x + 3, 518)
    s.rect(948, 470, 1128, 540)                                 # St. Vitus: nave
    s.poly((944, 472), (956, 447), (1120, 447), (1132, 472))
    for x in range(958, 1130, 14):
        s.spire(x, 474, 456, 2.2)
    for x in (962, 996):                                        # west towers
        s.rect(x - 12, 432, x + 12, 540)
        for q in (-11, 11):
            s.spire(x + q, 434, 410, 3)
        s.spire(x, 434, 366, 10)
    s.rect(1050, 410, 1084, 540)                                # great south tower
    s.rect(1047, 408, 1087, 412)
    for q in (1050, 1084):
        s.spire(q, 410, 390, 3)
    s.poly((1051, 410), (1053, 397), (1061, 390), (1061, 383), (1073, 383), (1073, 390), (1081, 397), (1083, 410))
    s.oval(1060, 370, 1074, 387)
    s.spire(1067, 374, 340, 3.5)
    s.spire(1106, 450, 415, 4)
    for x, t in ((1150, 478), (1172, 478)):                     # St. George
        s.rect(x - 6, t, x + 6, 540)
        s.spire(x, t, t - 34, 7)
    for i in range(42):
        if rng.random() < .55:
            s.win.append((848 + i * 8, 535 + 10 * rng.integers(3), 2, 3.4, rng.uniform(.3, .75)))
    s.row(580, 850, lambda x: 660 - (x - 580) * .32, 5, 24, 40, 3, .06, (2, 3.4), 720)
    s.row(1190, W, lambda x: 566 + (x - 1190) * .12, 6, 24, 42, 4, .06, (2, 3.4), 720)
    return s


def town():
    s = Shape()
    s.row(-10, W, lambda x: 640 + 14 * math.sin(x / 170), 13, 34, 62, 8, .085, (2.8, 5), 740)
    for x in (196, 262):                                        # Tyn church
        s.rect(x - 19, 540, x + 19, 700)
        for q in (-19, 19):
            s.spire(x + q, 544, 496, 4.5)
        s.spire(x, 542, 424, 17)
        for q in (-9, 9):
            s.spire(x + q, 508, 474, 3)
        s.win.append((x - 2, 566, 4, 11, .8))
    s.poly((214, 640), (214, 592), (229, 556), (244, 592), (244, 640))
    s.rect(560, 590, 626, 700)                                  # St. Nicholas: dome and belfry
    s.oval(556, 540, 630, 640)
    s.rect(584, 520, 602, 546)
    s.oval(583, 510, 603, 530)
    s.spire(593, 514, 480, 4)
    s.rect(650, 546, 674, 700)
    s.oval(649, 530, 675, 560)
    s.spire(662, 534, 490, 5)
    s.rect(404, 556, 432, 700)                                  # powder tower
    s.spire(418, 558, 480, 17)
    for q in (404, 432):
        s.spire(q, 560, 522, 4)
    s.rect(1560, 560, 1590, 700)
    s.spire(1575, 562, 470, 17)
    for q in (1560, 1590):
        s.spire(q, 564, 526, 4)
    return s


def bridge():
    s = Shape()
    s.rect(0, 716, 1420, H)
    s.rect(0, 711, 1420, 714)
    for i in range(12):                                         # arches
        c = 40 + i * 118
        s.d.pieslice([(c - 44) * S, 735 * S, (c + 44) * S, 850 * S], 180, 360, fill=0)
        s.rect(c - 44, 792, c + 44, H, 0)
    s.rect(0, WATER + 6, W, H, 0)
    for i in range(12):
        p = 99 + i * 118
        s.poly((p - 15, WATER + 6), (p - 11, 742), (p, 733), (p + 11, 742), (p + 15, WATER + 6))
        k = i % 4                                               # statues over the piers
        s.rect(p - 7, 700, p + 7, 716)
        s.rect(p - 8.5, 698, p + 8.5, 701)
        if k == 1:                                              # crucifix with two mourners
            s.line((p, 700), (p, 662), w=2)
            s.line((p - 8, 671), (p + 8, 671), w=2)
            for q in (-6, 6):
                s.poly((p + q - 3, 699), (p + q - 1.5, 686), (p + q + 1.5, 686), (p + q + 3, 699))
                s.oval(p + q - 1.7, 682, p + q + 1.7, 687)
        else:
            s.poly((p - 5, 699), (p - 4, 682), (p - 2, 676), (p + 2, 676), (p + 4.5, 683), (p + 5, 699))
            s.oval(p - 2.4, 669.5, p + 2.4, 676.5)
            if k == 2:
                s.line((p + 3, 681), (p + 9, 671), w=1.8)
            if k == 3:
                s.line((p + 7, 699), (p + 7, 664), w=1.2)
                s.line((p + 3, 682), (p + 7, 680), w=1.8)
    lamps = [40 + i * 118 for i in range(11)]
    for x in lamps:
        s.line((x, 712), (x, 692), w=1.3)
        s.rect(x - 2, 686, x + 2, 692)
    return s, lamps


def tower():
    """Old Town bridge tower, against the moon."""
    s = Shape()
    x, w = MOON[0] - 4, 62
    s.rect(x - w, 590, x + w, H)
    s.rect(x - w - 5, 586, x + w + 5, 592)
    for i in range(12):                                         # battlements
        q = x - w - 4 + i * 11.6
        s.rect(q, 578, q + 6, 588)
    s.poly((x - w + 5, 588), (x - w + 16, 530), (x - 31, 470), (x + 31, 470), (x + w - 16, 530), (x + w - 5, 588))
    s.rect(x - 33, 467, x + 33, 471)
    for q in (-29, 29):
        s.spire(x + q, 470, 428, 3.5)
    for q in (-w + 1, w - 1):                                   # corner turrets
        s.rect(x + q - 9, 548, x + q + 9, 640)
        s.poly((x + q - 9, 640), (x + q, 656), (x + q + 9, 640))
        s.spire(x + q, 550, 478, 11)
    for q in (-27, 27):
        s.rect(x + q - 5, 548, x + q + 5, 570)
        s.spire(x + q, 549, 514, 7)
    for q in (-26, 14):
        s.win.append((x + q, 618, 10, 23, .85))
    s.win.append((x - 5, 668, 9, 20, .5))
    s.row(x + w + 6, W, lambda v: 668 - (v - 1390) * .16, 12, 62, 96, 14, .13, (5, 9), 860)
    return s


def birds(img):
    s = Shape()
    for x, y, k, a in ((1130, 236, 11, .3), (1166, 214, 8, -.2), (1098, 262, 7, .1), (1187, 250, 6, .4),
                       (1222, 196, 7, 0), (1062, 226, 5, -.1), (1262, 226, 6, .25)):
        c, n = math.cos(a), math.sin(a)
        pts = [(-1, -.38), (-.5, -.52), (-.12, -.08), (0, -.14), (.12, -.08), (.5, -.6), (1, -.5), (.5, -.34),
               (.16, .12), (0, .3), (-.16, .12), (-.5, -.28)]
        s.poly(*[(x + k * (u * c - v * n), y + k * (u * n + v * c)) for u, v in pts])
    return over(img, rgb("0b050b"), s.mask())


def fog(img, y, spread, amount, color, seed):
    n = smooth(.30, .78, fbm(5, 11, 5, seed))
    return over(img, color, np.exp(-((YY - y) / spread) ** 2) * (.45 + .75 * n) * amount)


def water(img):
    """Mirror the city below the waterline, broken by ripples."""
    depth = np.clip(YY - WATER, 0, None)
    rip = fbm(26, 150, 3, 40) - .5
    sx = XX + rip * (8 + depth * .75)
    sy = WATER - depth * 1.75 + rip * (6 + depth * .4)
    ref = np.stack([map_coordinates(img[..., c], [sy * S, sx * S], order=1, mode="nearest") for c in range(3)], -1)
    ref = ref * .60 + rgb("14060f") * .30
    gl = smooth(.56, .72, fbm(34, 170, 3, 41)) * np.exp(-(np.abs(XX - MOON[0]) / (120 + depth * 2.4)) ** 2)
    ref = glow(ref, rgb("ff5a3c"), gl * .75 * smooth(0, 14, depth))
    soft = gaussian_filter(ref, (3 * S, 5 * S, 0))
    ref = ref + (soft - ref) * (.8 * smooth(8, 50, depth))[..., None]
    return over(img, ref, smooth(WATER - .5, WATER + .5, YY))


# ---------------------------------------------------------------- lettering
def lettering(img, lines, size):
    """lines: (text, x, baseline) in scene coordinates."""
    def text(items):
        font, im = ImageFont.truetype("GARABD.TTF", round(size * S)), Image.new("L", (W * S, H * S))
        for t, x, y in items:
            ImageDraw.Draw(im).text((x * S, y * S), t, font=font, fill=255, anchor="ls")
        return np.asarray(im, np.float32) / 255

    m = text(lines)
    img = img * (1 - .55 * np.clip(gaussian_filter(m, 16 * S) * 1.5, 0, 1))[..., None]
    for item in lines:
        t = smooth(item[2] - size * .7, item[2] + size * .22, YY)[..., None]
        img = over(img, rgb("fbeee6") * (1 - t) + rgb("e0a596") * t, text([item]))
    return img


def scene():
    img = birds(sky())
    img = paint(img, castle(), rgb("3a0f20"), rgb("7a2028"), 380, 680, .55, 1.0)
    img = fog(img, 640, 62, .62, rgb("8a2a2c"), 31)
    img = paint(img, town(), rgb("1f0a18"), rgb("551723"), 470, 740, .6, 1.2)
    img = fog(img, 722, 46, .60, rgb("7c2429"), 32)
    b, lamps = bridge()
    img = paint(img, b, rgb("12060f"), rgb("240a14"), 660, 780, .6, 1.2)
    for x in lamps:
        d2 = (XX - x) ** 2 + (YY - 689) ** 2
        img = glow(img, rgb("ffb066"), np.exp(-d2 / 7) + .42 * np.exp(-np.sqrt(d2) / 13))
    img = water(img)
    img = fog(img, WATER, 20, .30, rgb("7c2429"), 33)
    img = paint(img, tower(), rgb("0a040a"), rgb("0d050b"), 440, 880, .95, 1.5)
    img = fog(img, 878, 46, .30, rgb("4a141e"), 34)
    img = glow(img, rgb("ff5a3c"), gaussian_filter(smooth(.45, .9, img[..., 0]), 14 * S) * .16)
    v = np.hypot((XX - W * .55) / (W * .72), (YY - H * .47) / (H * .80))
    return img * (1 - .50 * smooth(.55, 1.25, v))[..., None]


def export(img, path, size, box=(0, 0, W, H)):
    """Crop a box of the scene (scene coordinates), scale it and save it."""
    im = Image.fromarray((np.clip(img, 0, 1) * 255 + .5).astype(np.uint8))
    im = im.resize(size, Image.LANCZOS, box=[v * S for v in box])
    a = np.asarray(im, np.float32) + rng.normal(0, 2.2, (size[1], size[0], 1))     # grain hides banding
    Image.fromarray(np.clip(a + .5, 0, 255).astype(np.uint8)).save(path, optimize=True)
    print(path, size)


# ---------------------------------------------------------------- icon
def icon(moon, px):
    """Tower against the moon on a night tile; small sizes drop the fine detail."""
    n = 1024
    k = n / 256
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32) / k
    small = px <= 32
    r = 100 if small else 90
    cy = 122 if small else 112
    d = np.hypot(xx - 128, yy - cy)
    img = rgb("12081a") + (rgb("4a1020") - rgb("12081a")) * smooth(20, 256, yy)[..., None]
    img = glow(img, rgb("c0262b"), .6 * np.exp(-np.clip(d - r, 0, None) / 26))
    disc = moon.resize((round(2 * r * k),) * 2, Image.LANCZOS)
    layer = Image.new("RGB", (n, n))
    layer.paste(disc, (round((128 - r) * k), round((cy - r) * k)))
    face = np.asarray(layer, np.float32) / 255
    if small:
        face = face * .35 + rgb("ee4a35") * .65
    img = over(img, face, smooth(r + .5, r - 1, d))

    im = Image.new("L", (n, n))
    dr = ImageDraw.Draw(im)

    def P(*p):
        dr.polygon([(x * k, y * k) for x, y in p], fill=255)

    def R(a, b, c, e, fill=255):
        dr.rectangle([a * k, b * k, c * k, e * k], fill=fill)

    if small:
        R(84, 168, 172, 256)
        P((86, 170), (110, 92), (146, 92), (170, 170))
        P((66, 172), (80, 100), (94, 172))
        P((162, 172), (176, 100), (190, 172))
        R(66, 170, 94, 214)
        R(162, 170, 190, 214)
    else:
        R(82, 178, 174, 256)
        for i in range(8):
            R(78 + i * 13.1, 168, 85.5 + i * 13.1, 182)
        P((86, 178), (98, 140), (108, 116), (148, 116), (158, 140), (170, 178))
        for x in (81, 175):
            R(x - 10, 160, x + 10, 222)
            P((x - 10, 222), (x, 236), (x + 10, 222))
            P((x - 13, 162), (x - 4, 128), (x, 96), (x + 4, 128), (x + 13, 162))
        for x in (109, 147):
            P((x - 5, 118), (x - 1.5, 98), (x, 76), (x + 1.5, 98), (x + 5, 118))
    m = np.asarray(im, np.float32) / 255
    img = over(img, rgb("0b050c"), m)

    win = Image.new("L", (n, n))
    dw = ImageDraw.Draw(win)
    for a, b, c, e in ([(96, 192, 112, 224), (144, 192, 160, 224)] if small else
                       [(104, 194, 115, 220), (141, 194, 152, 220)]):
        dw.rectangle([a * k, b * k, c * k, e * k], fill=255)
    w = np.asarray(win, np.float32) / 255
    img = glow(over(img, rgb("ffb25e"), w), rgb("ff7a2a"), gaussian_filter(w, 6 * k) * .8)

    tile = Image.new("L", (n, n))
    ImageDraw.Draw(tile).rounded_rectangle([0, 0, n - 1, n - 1], radius=54 * k, fill=255)
    out = Image.fromarray((np.clip(img, 0, 1) * 255 + .5).astype(np.uint8))
    out.putalpha(tile)
    return out.resize((px, px), Image.LANCZOS)


def main(folder):
    folder.mkdir(parents=True, exist_ok=True)
    base = sky()
    x, y, r = MOON
    moon = Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8)).crop([(v * S) for v in (x - r, y - r, x + r, y + r)])
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    icons = [icon(moon, p) for p in sizes]
    icons[-1].save(folder / "icon.ico", sizes=[(p, p) for p in sizes], append_images=icons[:-1])
    icon(moon, 512).save(folder / "icon.png", optimize=True)

    art = scene()
    export(art, folder / "background.png", (W, H))
    wide = lettering(art, [("PragueAfterDark", 108, 312)], 126)
    export(wide, folder / "game-banner.png", (W, H))
    export(wide, folder / "github-banner.png", (W, 720), (0, 80, W, 800))
    export(wide, folder / "github-social.png", (1280, 640), (0, 10, W, 870))
    card = lettering(art, [("Prague", 664, 208), ("AfterDark", 664, 304)], 106)
    export(card, folder / "thumbnail.png", (1280, 720), (620, 90, 1720, 90 + 1100 * 9 / 16))


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parents[1] / "assets" / "brand")
