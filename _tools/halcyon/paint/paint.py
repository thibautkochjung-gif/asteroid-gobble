"""Halcyon cockpit painter: materials and helpers, in design units (the game's 720 px tall space)."""
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONTS = "/mnt/user-data/outputs/halcyon/fonts/"
FRAME = (1920, 1080)          # Preview size (16:9, the game at 1080p)
SS = 2                       # Supersampling
K = SS * FRAME[1] / 720.0    # Design unit -> working px
DESIGN_W = FRAME[0] / (FRAME[1] / 720.0)  # ~1520 design units wide

# Palette
LACQUER = (34, 20, 52)
LACQUER_DEEP = (20, 11, 32)
GUILLOCHE = (64, 42, 92)
GOLD_LIGHT = (250, 236, 196)
GOLD_MID = (214, 184, 120)
GOLD_DARK = (122, 92, 48)
CHAMPAGNE = (227, 207, 159)
IVORY = (245, 236, 214)
MAUVE = (150, 128, 165)
ROSE = (233, 160, 124)
CRIMSON = (255, 79, 106)


def p(v):
    return int(round(v * K))


def font(name, size):
    return ImageFont.truetype(FONTS + name, max(1, p(size)))


DISPLAY = "Italiana-Regular.ttf"
SERIF = "InstrumentSerif-Regular.ttf"
ITALIC = "InstrumentSerif-Italic.ttf"
MONO = "DMMono-Regular.ttf"
THIN = "Jura-Light.ttf"
JURA = "Jura-Medium.ttf"


class Canvas:
    def __init__(self):
        self.img = Image.new("RGBA", (FRAME[0] * SS, FRAME[1] * SS), (0, 0, 0, 0))

    def put(self, layer, x, y):
        """Composites a layer whose top-left is at design (x, y)."""
        self.img.alpha_composite(layer, (p(x), p(y)))

    def finish(self):
        return self.img.resize(FRAME, Image.LANCZOS)


# --- Masks


class Local:
    """A local drawing area: design box (x, y, w, h) with a margin for shadows."""

    def __init__(self, x, y, w, h, margin=20):
        self.x, self.y = x - margin, y - margin
        self.w, self.h = w + margin * 2, h + margin * 2
        self.size = (p(self.w), p(self.h))

    def xy(self, x, y):
        return (p(x - self.x), p(y - self.y))

    def box(self, x0, y0, x1, y1):
        return [p(x0 - self.x), p(y0 - self.y), p(x1 - self.x), p(y1 - self.y)]

    def mask(self):
        return Image.new("L", self.size, 0)

    def layer(self):
        return Image.new("RGBA", self.size, (0, 0, 0, 0))

    def circle(self, cx, cy, r):
        m = self.mask()
        ImageDraw.Draw(m).ellipse(self.box(cx - r, cy - r, cx + r, cy + r), fill=255)
        return m

    def ring(self, cx, cy, r_out, r_in):
        m = self.circle(cx, cy, r_out)
        ImageDraw.Draw(m).ellipse(self.box(cx - r_in, cy - r_in, cx + r_in, cy + r_in), fill=0)
        return m

    def rrect(self, x0, y0, x1, y1, radius):
        m = self.mask()
        ImageDraw.Draw(m).rounded_rectangle(self.box(x0, y0, x1, y1), radius=p(radius), fill=255)
        return m

    def poly(self, points):
        m = self.mask()
        ImageDraw.Draw(m).polygon([self.xy(x, y) for x, y in points], fill=255)
        return m

    def sector(self, cx, cy, r_out, r_in, a0, a1):
        """Annular sector, angles in degrees, 0 = right, counter-clockwise up the screen."""
        m = self.mask()
        d = ImageDraw.Draw(m)
        d.pieslice(self.box(cx - r_out, cy - r_out, cx + r_out, cy + r_out), -a1, -a0, fill=255)
        if r_in > 0:
            d.ellipse(self.box(cx - r_in, cy - r_in, cx + r_in, cy + r_in), fill=0)
        return m


def m_and(a, b):
    return Image.fromarray(np.minimum(np.asarray(a), np.asarray(b)))


def m_sub(a, b):
    return Image.fromarray(np.clip(np.asarray(a).astype(int) - np.asarray(b), 0, 255).astype(np.uint8))


def m_or(a, b):
    return Image.fromarray(np.maximum(np.asarray(a), np.asarray(b)))


# --- Materials


def _shift(m, dx, dy):
    out = np.zeros_like(m)
    h, w = m.shape
    xs, xd = (0, dx) if dx >= 0 else (-dx, 0)
    ys, yd = (0, dy) if dy >= 0 else (-dy, 0)
    out[yd:h - ys if ys else h, xd:w - xs if xs else w] = m[ys:h - yd if yd else h, xs:w - xd if xd else w]
    return out


def _rgba(rgb, mask):
    a = np.asarray(mask).astype(np.float32)[..., None]
    out = np.concatenate([np.clip(rgb, 0, 255), a], axis=2).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def bevel(rgb, mask, depth=2.0, light=0.45, dark=0.5):
    m = np.asarray(mask).astype(np.float32) / 255.0
    d = max(1, p(depth))
    hl = np.clip(m - _shift(m, d, d), 0, 1)
    sh = np.clip(m - _shift(m, -d, -d), 0, 1)
    hl = np.asarray(Image.fromarray((hl * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(d * 0.4))).astype(np.float32)[..., None] / 255
    sh = np.asarray(Image.fromarray((sh * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(d * 0.4))).astype(np.float32)[..., None] / 255
    rgb = rgb + hl * light * (255 - rgb)
    rgb = rgb * (1 - sh * dark)
    return rgb


def gold(local, mask, depth=2.0, angle=None, center=None):
    """Polished champagne gold: a light band high up, brushed streaks, bevelled edges.
    angle: for round parts, shades by angle around center instead of top to bottom."""
    w, h = local.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    if center is not None:
        cx, cy = local.xy(*center)
        ang = np.arctan2(yy - cy, xx - cx)
        t = 0.5 + 0.5 * np.cos(ang - math.radians(-135))  # lit from top-left
        t = 1 - t
    else:
        bb = mask.getbbox() or (0, 0, w, h)
        t = np.clip((yy - bb[1]) / max(1, bb[3] - bb[1]), 0, 1)
    light, mid, darkc = [np.array(c, np.float32) for c in (GOLD_LIGHT, GOLD_MID, GOLD_DARK)]
    tt = t[..., None]
    rgb = np.where(tt < 0.35, light + (mid - light) * (tt / 0.35), mid + (darkc - mid) * ((tt - 0.35) / 0.65))
    # Specular band
    band = np.exp(-((t - 0.22) ** 2) / 0.004)[..., None]
    rgb = rgb + band * 0.5 * (255 - rgb)
    # Brushed streaks
    rng = np.random.default_rng(7)
    noise = rng.normal(0, 1, (h, 1)).astype(np.float32)
    noise = np.repeat(noise, w, axis=1)
    noise = np.asarray(Image.fromarray(((noise * 20) + 128).clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1))).astype(np.float32) - 128
    rgb = rgb + noise[..., None] * 0.35
    rgb = bevel(rgb, mask, depth, light=0.55, dark=0.55)
    return _rgba(rgb, mask)


def enamel(local, mask, pattern="waves", center=None, base=LACQUER, line=GUILLOCHE, inner_shadow=6.0, gloss=True, scale=1.0):
    """Violet guilloché enamel under glass."""
    w, h = local.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    s = K * scale
    if pattern == "rings":
        cx, cy = local.xy(*center)
        r = np.hypot(xx - cx, yy - cy) / s
        th = np.arctan2(yy - cy, xx - cx)
        v = np.sin(r * 1.6 + 1.2 * np.sin(th * 18))
    elif pattern == "rays":
        cx, cy = local.xy(*center)
        th = np.arctan2(yy - cy, xx - cx)
        r = np.hypot(xx - cx, yy - cy) / s
        v = np.sin(th * 90 + 0.05 * r)
    else:
        v = np.sin(yy / s * 1.4 + 2.2 * np.sin(xx / s * 0.18))
    lines = np.clip((v - 0.55) / 0.45, 0, 1)[..., None]
    b = np.array(base, np.float32)
    l = np.array(line, np.float32)
    rgb = b + (l - b) * lines * 0.8
    rgb = np.broadcast_to(rgb, (h, w, 3)).copy()
    # Inner shadow at the edges (sunken under the gold)
    if inner_shadow > 0:
        blur = np.asarray(mask.filter(ImageFilter.GaussianBlur(p(inner_shadow)))).astype(np.float32)[..., None] / 255
        edge = np.clip(1 - blur, 0, 1)
        rgb = rgb * (1 - edge * 1.2).clip(0.25, 1)
    if gloss:
        bb = mask.getbbox() or (0, 0, w, h)
        t = np.clip((yy - bb[1]) / max(1, bb[3] - bb[1]), 0, 1)[..., None]
        rgb = rgb + (1 - t) ** 3 * 22
    return _rgba(rgb, mask)


def flat(mask, color, alpha=1.0):
    rgb = np.broadcast_to(np.array(color[:3], np.float32), (mask.size[1], mask.size[0], 3)).copy()
    m = Image.fromarray((np.asarray(mask).astype(np.float32) * alpha).astype(np.uint8))
    return _rgba(rgb, m)


def shadow(local, mask, dx=0, dy=4, blur=6, opacity=0.6):
    m = mask.filter(ImageFilter.GaussianBlur(p(blur)))
    arr = _shift(np.asarray(m).astype(np.float32), p(dx), p(dy)) * opacity
    return _rgba(np.zeros((mask.size[1], mask.size[0], 3), np.float32), Image.fromarray(arr.astype(np.uint8)))


def glow(local, mask, color, blur=5, opacity=0.6):
    m = mask.filter(ImageFilter.GaussianBlur(p(blur)))
    m = Image.fromarray((np.asarray(m).astype(np.float32) * opacity).astype(np.uint8))
    return flat(m, color)


def glass(local, mask, center, radius, tint=(8, 4, 16)):
    """Dark smoked glass dome with a crescent reflection."""
    w, h = local.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    cx, cy = local.xy(*center)
    r = np.hypot(xx - cx, yy - cy) / (radius * K)
    base = np.array(tint, np.float32)
    rgb = base + (np.array((40, 22, 58), np.float32) - base) * np.clip(1 - r, 0, 1)[..., None] * 0.7
    return _rgba(rgb, mask)


def reflection(local, center, radius, strength=0.16):
    """Crescent highlight on a round glass, top left."""
    m1 = local.circle(center[0], center[1], radius * 0.92)
    m2 = local.circle(center[0] + radius * 0.22, center[1] + radius * 0.26, radius * 0.95)
    m = m_sub(m1, m2).filter(ImageFilter.GaussianBlur(p(radius * 0.06)))
    return flat(m, (255, 248, 235), strength)


def jewel(local, cx, cy, r, color, lit):
    """A cabochon in a gold bezel. Lit: bright with a glow; unlit: deep and dark."""
    layer = local.layer()
    bez = local.circle(cx, cy, r + 2.2)
    layer.alpha_composite(shadow(local, bez, dy=1.5, blur=1.5, opacity=0.7))
    layer.alpha_composite(gold(local, bez, depth=1.0, center=(cx, cy)))
    stone = local.circle(cx, cy, r)
    w, h = local.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    sx, sy = local.xy(cx - r * 0.3, cy - r * 0.35)
    d = np.hypot(xx - sx, yy - sy) / (r * K * 1.5)
    c = np.array(color, np.float32)
    if not lit:
        c = c * 0.28
    rgb = c * (1.25 - np.clip(d, 0, 1) * 0.8)[..., None]
    layer.alpha_composite(_rgba(rgb, stone))
    spec = local.circle(cx - r * 0.35, cy - r * 0.4, r * 0.28).filter(ImageFilter.GaussianBlur(p(r * 0.12)))
    layer.alpha_composite(flat(spec, (255, 255, 255), 0.85 if lit else 0.35))
    if lit:
        g = local.circle(cx, cy, r * 1.2)
        out = local.layer()
        out.alpha_composite(glow(local, g, color, blur=r * 0.9, opacity=0.75))
        out.alpha_composite(layer)
        return out
    return layer


def rivet(local, cx, cy, r=2.2):
    m = local.circle(cx, cy, r)
    layer = local.layer()
    layer.alpha_composite(shadow(local, m, dy=0.8, blur=0.8, opacity=0.6))
    layer.alpha_composite(gold(local, m, depth=0.7, center=(cx, cy)))
    return layer


# --- Text


def text(layer, local, x, y, words, font_name, size, color, anchor="ls", engraved=False, glow_color=None, tracking=0.0):
    d = ImageDraw.Draw(layer)
    f = font(font_name, size)
    pos = local.xy(x, y)
    if tracking:
        # Letter-spaced text, drawn glyph by glyph (left anchored only)
        total = sum(d.textlength(ch, font=f) for ch in words) + p(tracking) * (len(words) - 1)
        if anchor[0] == "m":
            pos = (pos[0] - total / 2, pos[1])
        elif anchor[0] == "r":
            pos = (pos[0] - total, pos[1])
        cx = pos[0]
        for ch in words:
            text(layer, local, local.x + cx / K, y, ch, font_name, size, color, "l" + anchor[1], engraved, glow_color)
            cx += d.textlength(ch, font=f) + p(tracking)
        return
    if glow_color is not None:
        g = Image.new("L", layer.size, 0)
        ImageDraw.Draw(g).text(pos, words, font=f, fill=255, anchor=anchor)
        layer.alpha_composite(flat(g.filter(ImageFilter.GaussianBlur(p(2.5))), glow_color, 0.7))
    if engraved:
        d.text((pos[0], pos[1] + max(1, p(0.6))), words, font=f, fill=(255, 245, 220, 120), anchor=anchor)
        d.text((pos[0], pos[1] - max(1, p(0.4))), words, font=f, fill=(40, 24, 10, 200), anchor=anchor)
    d.text(pos, words, font=f, fill=color + ((255,) if len(color) == 3 else ()), anchor=anchor)


def text_width(words, font_name, size):
    return font(font_name, size).getlength(words) / K


# --- Live readout pieces (what the game redraws every frame)


def line(layer, local, a, b, color, width=1.0, alpha=255):
    ImageDraw.Draw(layer).line([local.xy(*a), local.xy(*b)], fill=tuple(color[:3]) + (alpha,), width=max(1, p(width)))


def arc(layer, local, cx, cy, r, a0, a1, color, width=1.0, alpha=255):
    """Angles in degrees, 0 = right, counter-clockwise."""
    ImageDraw.Draw(layer).arc(local.box(cx - r, cy - r, cx + r, cy + r), -a1, -a0, fill=tuple(color[:3]) + (alpha,), width=max(1, p(width)))


def polar(cx, cy, r, deg):
    return (cx + r * math.cos(math.radians(deg)), cy - r * math.sin(math.radians(deg)))


def needle(layer, local, cx, cy, length, deg, tail=10, width=2.0, color=CHAMPAGNE):
    tip = polar(cx, cy, length, deg)
    back = polar(cx, cy, tail, deg + 180)
    sh = local.layer()
    line(sh, local, (back[0] + 1.2, back[1] + 1.6), (tip[0] + 1.2, tip[1] + 1.6), (0, 0, 0), width + 0.6, 150)
    layer.alpha_composite(sh.filter(ImageFilter.GaussianBlur(p(0.8))))
    # Tapered: a thin quad
    a = math.radians(deg)
    nx, ny = -math.sin(a), -math.cos(a)
    hw = width / 2
    pts = [(back[0] + nx * hw * 1.4, back[1] + ny * hw * 1.4), (tip[0] + nx * 0.3, tip[1] + ny * 0.3),
           (tip[0] - nx * 0.3, tip[1] - ny * 0.3), (back[0] - nx * hw * 1.4, back[1] - ny * hw * 1.4)]
    m = local.poly(pts)
    layer.alpha_composite(gold(local, m, depth=0.5))
    hub = local.circle(cx, cy, width * 1.8)
    layer.alpha_composite(gold(local, hub, depth=0.6, center=(cx, cy)))


def radar_face(layer, local, cx, cy, r, seed=3):
    """What HudRadar would draw: grid, sweep, blips (rocks, one ore signal, the mothership)."""
    line(layer, local, (cx - r, cy), (cx + r, cy), CHAMPAGNE, 0.6, 50)
    line(layer, local, (cx, cy - r), (cx, cy + r), CHAMPAGNE, 0.6, 50)
    arc(layer, local, cx, cy, r * 0.5, 0, 360, CHAMPAGNE, 0.6, 50)
    # Sweep wedge
    sweep = local.layer()
    for i in range(24):
        a0 = 58 + i * 1.6
        m = local.sector(cx, cy, r, 0, a0, a0 + 1.7)
        sweep.alpha_composite(flat(m, CHAMPAGNE, 0.16 * (i / 24) ** 1.6))
    layer.alpha_composite(sweep)
    line(layer, local, (cx, cy), polar(cx, cy, r, 96), CHAMPAGNE, 0.9, 210)
    rng = np.random.default_rng(seed)
    for _ in range(26):
        ang = rng.uniform(0, 360)
        dist = rng.uniform(0.18, 0.95) * r
        bx, by = polar(cx, cy, dist, ang)
        s = rng.choice([1.2, 1.6, 2.2])
        ImageDraw.Draw(layer).rectangle(local.box(bx - s / 2, by - s / 2, bx + s / 2, by + s / 2), fill=CHAMPAGNE + (int(rng.uniform(90, 230)),))
    bx, by = polar(cx, cy, r * 0.55, 30)
    ImageDraw.Draw(layer).ellipse(local.box(bx - 2.4, by - 2.4, bx + 2.4, by + 2.4), fill=ROSE + (255,))
    ImageDraw.Draw(layer).polygon([local.xy(cx, cy - 3.5), local.xy(cx - 2.5, cy + 2.5), local.xy(cx + 2.5, cy + 2.5)], fill=IVORY + (255,))


def log_lines(layer, local, x, y, lines, size=13, align="ls", step=17):
    for i, (words, fresh) in enumerate(lines):
        col = IVORY if fresh else (156, 138, 99)
        sh = local.layer()
        text(sh, local, x + 0.8, y + i * step + 1.0, words, ITALIC, size, (0, 0, 0), align)
        layer.alpha_composite(sh.filter(ImageFilter.GaussianBlur(p(1.2))))
        text(layer, local, x, y + i * step, words, ITALIC, size, col, align)


def text_along(layer, local, cx, cy, r, deg, words, font_name, size, color):
    """Text centred on a point of a circle, turned to follow it (reads left to right going clockwise)."""
    f = font(font_name, size)
    w = int(f.getlength(words)) + 8
    h = int(p(size) * 1.6) + 8
    tmp = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(tmp).text((w / 2, h / 2), words, font=f, fill=tuple(color[:3]) + (255,), anchor="mm")
    rot = tmp.rotate(deg - 90, resample=Image.BICUBIC, expand=True)
    x, y = local.xy(*polar(cx, cy, r, deg))
    layer.alpha_composite(rot, (int(x - rot.size[0] / 2), int(y - rot.size[1] / 2)))


# ---------------------------------------------------------------- Luxury materials (v2)

FINISH = {
    # Metal ramp, darkest to brightest, and the enamel colours
    "yellow": dict(ramp=[(52, 32, 10), (126, 88, 36), (196, 156, 82), (236, 208, 140), (255, 246, 214)],
                   enamel=(44, 16, 70), enamel_deep=(14, 4, 24), glint=(196, 150, 255)),
    "rose": dict(ramp=[(48, 24, 18), (122, 68, 52), (192, 128, 104), (236, 186, 160), (255, 238, 226)],
                 enamel=(18, 12, 22), enamel_deep=(4, 2, 6), glint=(150, 120, 170)),
    "white": dict(ramp=[(30, 30, 38), (86, 86, 98), (158, 158, 172), (214, 214, 226), (252, 252, 255)],
                  enamel=(54, 14, 58), enamel_deep=(16, 3, 20), glint=(230, 150, 240)),
}
CUR = dict(FINISH["yellow"])


def set_finish(name):
    CUR.clear()
    CUR.update(FINISH[name])


def _ramp(v):
    stops = np.array(CUR["ramp"], np.float32)
    pos = np.linspace(0, 1, len(stops))
    v = np.clip(v, 0, 1)
    out = np.empty(v.shape + (3,), np.float32)
    for c in range(3):
        out[..., c] = np.interp(v, pos, stops[:, c])
    return out


def _normals(mask, width):
    """Edge normals and how deep into the chamfer each pixel is (0 = flat top, 1 = outer edge)."""
    b = np.asarray(mask.filter(ImageFilter.GaussianBlur(max(1, p(width) * 0.6)))).astype(np.float32) / 255
    gy, gx = np.gradient(b)
    mag = np.hypot(gx, gy) + 1e-6
    nx, ny = -gx / mag, -gy / mag  # Points outward
    m = np.asarray(mask).astype(np.float32) / 255
    edge = np.clip((1 - b) * 2.2, 0, 1) * m
    return nx, ny, edge


def metal(local, mask, center=None, chamfer=2.2, satin="radial", bands=None):
    """Polished precious metal: hard environment reflections, satin finish, bright chamfer."""
    w, h = local.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    if center is not None:
        cx, cy = local.xy(*center)
        th = np.arctan2(yy - cy, xx - cx)
        r = np.hypot(xx - cx, yy - cy)
        v = 0.55 + 0.24 * np.cos(2 * th + 0.9) + 0.2 * np.cos(9 * th - 0.4) + 0.1 * np.cos(17 * th + 1.3)
        v += 0.05 * np.sin(r / K * 0.9)
        if satin == "radial":
            rng = np.random.default_rng(11)
            ang_noise = rng.normal(0, 1, 2048).astype(np.float32)
            ang_noise = np.convolve(ang_noise, np.ones(5) / 5, mode="same")
            idx = ((th + math.pi) / (2 * math.pi) * 2047).astype(int)
            v += ang_noise[idx] * 0.025
        else:
            rng = np.random.default_rng(12)
            rad_noise = rng.normal(0, 1, 4096).astype(np.float32)
            v += rad_noise[np.clip(r.astype(int), 0, 4095)] * 0.02
    else:
        bb = mask.getbbox() or (0, 0, w, h)
        t = np.clip((yy - bb[1]) / max(1, bb[3] - bb[1]), 0, 1)
        # Chrome-like: bright top, dark horizon, bright bounce, dark foot
        v = np.interp(t, [0, 0.18, 0.42, 0.5, 0.72, 1.0], [0.92, 0.82, 0.42, 0.62, 0.78, 0.35])
        rng = np.random.default_rng(13)
        streak = rng.normal(0, 1, (h, 1)).astype(np.float32)
        v = v + np.repeat(streak, w, axis=1) * 0.018
    rgb = _ramp(v)
    # Chamfer: lit where the edge faces the light (top left), dark where it faces away
    nx, ny, edge = _normals(mask, chamfer)
    lit = np.clip(-(nx * -0.707 + ny * -0.707) * -1, -1, 1)  # dot(normal, light) with light from top left
    lit = nx * -0.707 + ny * -0.707
    shade = edge * lit
    hi = np.clip(shade, 0, 1)[..., None]
    lo = np.clip(-shade, 0, 1)[..., None]
    top = _ramp(np.ones_like(v))
    bot = _ramp(np.zeros_like(v))
    rgb = rgb + (top - rgb) * hi * 0.95
    rgb = rgb + (bot - rgb) * lo * 0.85
    # A crisp dark contour at the very edge
    m = np.asarray(mask).astype(np.float32) / 255
    er = np.asarray(mask.filter(ImageFilter.MinFilter(3))).astype(np.float32) / 255
    contour = np.clip(m - er, 0, 1)[..., None]
    rgb = rgb * (1 - contour * 0.55)
    return _rgba(rgb, mask)


def grand_feu(local, mask, pattern="rings", center=None, inner_shadow=5.0, scale=1.0):
    """Translucent enamel over engine-turned metal: the guilloché catches light through the colour."""
    w, h = local.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    s = K * scale
    if center is not None:
        cx, cy = local.xy(*center)
        th = np.arctan2(yy - cy, xx - cx)
        r = np.hypot(xx - cx, yy - cy) / s
    else:
        th = np.zeros_like(xx)
        r = yy / s
        cx = cy = 0
    if pattern == "rings":
        v = np.sin(r * 2.4 + 1.1 * np.sin(th * 24))
    elif pattern == "rays":
        v = np.sin(th * 120)
    elif pattern == "clous":  # Clous de Paris: small pyramids
        v = np.abs(np.sin(xx / s * 1.1)) * np.abs(np.sin(yy / s * 1.1))
        v = v * 2 - 1
    else:
        v = np.sin(yy / s * 2.0 + 2.4 * np.sin(xx / s * 0.22))
    # Each groove has a lit flank and a dark flank: the light seems to move across the dial
    flank = np.clip(v, -1, 1)
    sweep = 0.5 + 0.5 * np.cos(th - 2.2) if center is not None else 0.5 + 0.5 * np.cos(xx / max(w, 1) * 3.0)
    metal_under = 0.25 + 0.75 * np.clip(flank * 0.5 + 0.5, 0, 1) ** 2.2 * (0.35 + 0.65 * sweep)
    base = np.array(CUR["enamel"], np.float32)
    deep = np.array(CUR["enamel_deep"], np.float32)
    glint = np.array(CUR["glint"], np.float32)
    rgb = deep + (base - deep) * metal_under[..., None] * 1.6
    rgb = rgb + glint * (np.clip(metal_under - 0.78, 0, 1) * 1.4)[..., None]
    # Sunk under the metal frame
    if inner_shadow > 0:
        blur = np.asarray(mask.filter(ImageFilter.GaussianBlur(p(inner_shadow)))).astype(np.float32)[..., None] / 255
        rgb = rgb * np.clip(blur * 1.25, 0.18, 1)
    # Glass coat: a clean reflection with a hard lower edge, top left
    bb = mask.getbbox() or (0, 0, w, h)
    t = (yy - bb[1]) / max(1, bb[3] - bb[1]) + (xx - bb[0]) / max(1, bb[2] - bb[0]) * 0.35
    coat = np.where(t < 0.42, 0.10 * (1 - t / 0.42) + 0.035, 0.0)[..., None]
    rgb = rgb + (255 - rgb) * coat
    return _rgba(rgb, mask)


def applied_index(layer, local, a, b, width=1.6):
    """A raised polished index: a thin bar of metal with its own shadow."""
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    ln = math.hypot(dx, dy) or 1
    nx, ny = -dy / ln * width / 2, dx / ln * width / 2
    pts = [(ax + nx, ay + ny), (bx + nx, by + ny), (bx - nx, by - ny), (ax - nx, ay - ny)]
    m = local.poly(pts)
    layer.alpha_composite(shadow(local, m, dx=0.5, dy=0.9, blur=0.6, opacity=0.8))
    layer.alpha_composite(metal(local, m, chamfer=0.5))


def metal_text(layer, local, x, y, words, font_name, size, anchor="ls", tracking=0.0):
    """Applied metal lettering: the glyphs filled with polished metal, with a drop shadow."""
    m = local.mask()
    d = ImageDraw.Draw(m)
    f = font(font_name, size)
    if tracking:
        total = sum(d.textlength(ch, font=f) for ch in words) + p(tracking) * (len(words) - 1)
        px, py = local.xy(x, y)
        if anchor[0] == "m":
            px -= total / 2
        elif anchor[0] == "r":
            px -= total
        for ch in words:
            d.text((px, py), ch, font=f, fill=255, anchor="l" + anchor[1])
            px += d.textlength(ch, font=f) + p(tracking)
    else:
        d.text(local.xy(x, y), words, font=f, fill=255, anchor=anchor)
    layer.alpha_composite(shadow(local, m, dx=0.5, dy=0.9, blur=0.7, opacity=0.9))
    # Small glyphs: a bright polished face, lighter at the top, no chamfer (it would eat the strokes)
    w, h = local.size
    bb = m.getbbox() or (0, 0, w, h)
    yy = np.mgrid[0:h, 0:w][0].astype(np.float32)
    t = np.clip((yy - bb[1]) / max(1, bb[3] - bb[1]), 0, 1)
    rgb = _ramp(np.interp(t, [0, 0.45, 0.55, 1], [1.0, 0.86, 0.62, 0.8]))
    layer.alpha_composite(_rgba(rgb, m))


def jewel2(local, cx, cy, r, color, lit):
    """A rose-cut stone in a polished collet with four tiny claws."""
    layer = local.layer()
    col = local.circle(cx, cy, r + 2.6)
    layer.alpha_composite(shadow(local, col, dy=1.6, blur=1.6, opacity=0.8))
    layer.alpha_composite(metal(local, col, center=(cx, cy), chamfer=1.2))
    stone = local.circle(cx, cy, r)
    w, h = local.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    sx, sy = local.xy(cx, cy)
    th = np.arctan2(yy - sy, xx - sx)
    d = np.hypot(xx - sx, yy - sy) / (r * K)
    c = np.array(color, np.float32)
    if not lit:
        c = c * 0.22
    # Facets: alternate light and dark wedges, brighter towards the top left
    facet = 0.55 + 0.45 * np.sign(np.sin(th * 6 + 0.3)) * (0.4 + 0.6 * (1 - d))
    dirlight = 0.75 + 0.35 * np.cos(th + 2.3)
    rgb = c * (facet * dirlight * (1.15 - d * 0.55))[..., None]
    rgb = rgb + (np.clip(1 - d * 3.0, 0, 1) ** 2 * (110 if lit else 30))[..., None]
    layer.alpha_composite(_rgba(rgb, stone))
    spec = local.circle(cx - r * 0.38, cy - r * 0.42, r * 0.2).filter(ImageFilter.GaussianBlur(p(r * 0.06)))
    layer.alpha_composite(flat(spec, (255, 255, 255), 0.95 if lit else 0.5))
    for a in (45, 135, 225, 315):
        kx, ky = polar(cx, cy, r + 0.6, a)
        claw = local.circle(kx, ky, max(0.9, r * 0.17))
        layer.alpha_composite(metal(local, claw, center=(kx, ky), chamfer=0.4))
    if lit:
        out = local.layer()
        out.alpha_composite(glow(local, local.circle(cx, cy, r * 1.3), color, blur=r * 1.1, opacity=0.8))
        out.alpha_composite(layer)
        return out
    return layer
