"""Exports the Halcyon Fan cockpit (rose gold, black onyx) as game assets.

Everything is in design units (the cockpit's 720-tall space), the fan's pivot at the bottom left
corner (0, 720). Images are exported at 1.5 px per design unit: 1:1 at 1080p.
The game (HalcyonFan) draws the static sheets, then everything live on top.
"""
import os
from PIL import Image
from paint import *

OUT = "/mnt/user-data/outputs/halcyon/assets/"
EXPORT = 1.5  # px per design unit in the exported images

R = 254.0
BANDS = [(R - 8, R - 38), (R - 45, R - 80), (R - 87, R - 112)]
CORE_R = R - 119
GAUGE_RM = (BANDS[1][0] + BANDS[1][1]) / 2
GAUGE_IN, GAUGE_OUT = GAUGE_RM + 4.5, GAUGE_RM + 9.5
GAUGE_A1 = [86.0, 57.0, 28.0]  # Each gauge spans 24° below its a1
GAUGE_SPAN = 24.0
PLINTH_END = R + 392
DIVIDERS = [R + 84, R + 308]
RADAR_C = polar(0, 720, 72, 45)
RADAR_CASE = 46.0
RADAR_GLASS = 39.0
SHEET = (0.0, 452.0, 660.0, 720.0)  # Design rect of the base and fill sheets


def export(local, layer, rect, path):
    """Crops design rect (x0, y0, x1, y1) from a local layer and saves it at EXPORT scale."""
    x0, y0, x1, y1 = rect
    box = (p(x0 - local.x), p(y0 - local.y), p(x1 - local.x), p(y1 - local.y))
    img = layer.crop(box)
    size = (round((x1 - x0) * EXPORT), round((y1 - y0) * EXPORT))
    img.resize(size, Image.LANCZOS).save(OUT + path)
    print(path, size)


def sheet_local():
    return Local(SHEET[0], SHEET[1], SHEET[2] - SHEET[0], SHEET[3] - SHEET[1] + 16, margin=12)


def base():
    local = sheet_local()
    L = local.layer()
    ox, oy = 0.0, 720.0

    plinth = local.rrect(-12, 676, PLINTH_END, 736, 8)
    L.alpha_composite(shadow(local, plinth, dy=-2, blur=9, opacity=0.7))
    L.alpha_composite(metal(local, plinth, chamfer=2.0))
    L.alpha_composite(grand_feu(local, local.rrect(R + 6, 682, PLINTH_END - 8, 716, 5), pattern="clous", inner_shadow=3.0, scale=1.4))
    for x in DIVIDERS:
        applied_index(L, local, (x, 686), (x, 712), 1.2)

    whole = local.sector(ox, oy, R, 0, 0, 90)
    L.alpha_composite(shadow(local, whole, dx=5, dy=-2, blur=12, opacity=0.75))
    L.alpha_composite(metal(local, whole, center=(ox, oy), chamfer=2.6))
    for ro, ri in BANDS:
        L.alpha_composite(grand_feu(local, local.sector(ox, oy, ro, ri, 1.6, 88.4), pattern="rings", center=(ox, oy), inner_shadow=3.0))
    L.alpha_composite(grand_feu(local, local.sector(ox, oy, CORE_R, 0, 1.6, 88.4), pattern="rays", center=(ox, oy), inner_shadow=4.0))
    for i in range(1, 45):
        a = i * 2
        line(L, local, polar(ox, oy, R - 6.5, a), polar(ox, oy, R - (3.0 if i % 5 else 1.5), a), (40, 24, 8), 0.5, 150)

    # Empty gauge tracks
    for a1 in GAUGE_A1:
        L.alpha_composite(flat(local.sector(ox, oy, GAUGE_OUT, GAUGE_IN, a1 - GAUGE_SPAN, a1), CUR["enamel_deep"], 0.9))

    # Radar case, knurled bezel, the dark glass
    mx, my = RADAR_C
    case = local.circle(mx, my, RADAR_CASE)
    L.alpha_composite(shadow(local, case, dy=3, blur=6, opacity=0.8))
    L.alpha_composite(metal(local, case, center=(mx, my), chamfer=2.0))
    for i in range(72):
        a = i * 5
        line(L, local, polar(mx, my, RADAR_CASE - 2.5, a), polar(mx, my, RADAR_CASE - 6, a), (40, 24, 8), 0.5, 140)
    gm = local.circle(mx, my, RADAR_GLASS)
    L.alpha_composite(glass(local, gm, (mx, my), RADAR_GLASS, tint=(6, 2, 12)))
    export(local, L, SHEET, "halcyon_fan_base.png")


def fills():
    local = sheet_local()
    L = local.layer()
    for a1 in GAUGE_A1:
        L.alpha_composite(metal(local, local.sector(0, 720, GAUGE_OUT, GAUGE_IN, a1 - GAUGE_SPAN, a1), center=(0, 720), chamfer=0.6))
    export(local, L, SHEET, "halcyon_fan_fills.png")


def glass_overlay():
    mx, my = RADAR_C
    local = Local(mx - RADAR_GLASS, my - RADAR_GLASS, RADAR_GLASS * 2, RADAR_GLASS * 2, margin=2)
    L = local.layer()
    gm = local.circle(mx, my, RADAR_GLASS)
    L.alpha_composite(reflection(local, (mx, my), RADAR_GLASS, 0.2))
    L.alpha_composite(flat(m_sub(gm, local.circle(mx, my, RADAR_GLASS - 1.2)), (255, 250, 240), 0.35))
    L.alpha_composite(flat(m_sub(gm, local.circle(mx, my, RADAR_GLASS - 3)).filter(ImageFilter.GaussianBlur(p(1.8))), (0, 0, 0), 0.6))
    export(local, L, (mx - RADAR_GLASS, my - RADAR_GLASS, mx + RADAR_GLASS, my + RADAR_GLASS), "halcyon_radar_glass.png")


# --- Sprites. Each is drawn around (0, 0); the rect saved is noted for the game.


def pointer():
    """Points along +x. (0, 0) sits on the radius 15 units inside the speed band's outer edge."""
    local = Local(-4, -14, 26, 28, margin=4)
    L = local.layer()
    m = local.poly([(17, 0), (0, -10), (3, 0), (0, 10)])
    L.alpha_composite(shadow(local, m, dx=0.6, dy=1.2, blur=0.8, opacity=0.8))
    L.alpha_composite(metal(local, m, chamfer=0.6))
    export(local, L, (-4, -14, 22, 14), "halcyon_pointer.png")


def index():
    """A raised scale index along +x, from (0, 0) outwards, 9.5 units long."""
    local = Local(-1.5, -2.5, 12.5, 6, margin=3)
    L = local.layer()
    applied_index(L, local, (0, 0), (9.5, 0), 1.8)
    export(local, L, (-1.5, -2.5, 11, 3.5), "halcyon_index.png")


def bar():
    """Health bar fill, stretched by the game."""
    local = Local(0, 0, 80, 2, margin=2)
    L = local.layer()
    L.alpha_composite(metal(local, local.rrect(0, 0, 80, 1.6, 0.6), chamfer=0.3))
    export(local, L, (0, 0, 80, 1.6), "halcyon_bar.png")


STONES = {
    "crimson": (255, 79, 106),
    "rose": (233, 160, 124),
    "amber": (240, 176, 70),
    "violet": (126, 100, 236),
}


def stones():
    """Rose-cut stones in claw settings, r 7.2, centred in a 60-unit square. Lit ones glow."""
    for name, color in STONES.items():
        for lit in (False, True):
            local = Local(-30, -30, 60, 60, margin=0)
            L = local.layer()
            L.alpha_composite(jewel2(local, 0, 0, 7.2, color, lit))
            export(local, L, (-30, -30, 30, 30), "halcyon_stone_%s_%s.png" % (name, "lit" if lit else "dark"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    set_finish("rose")
    base()
    fills()
    glass_overlay()
    pointer()
    index()
    bar()
    stones()
