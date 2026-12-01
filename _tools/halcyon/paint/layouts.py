"""Three Halcyon cockpit proposals, painted at in-game scale over a clean game frame."""
import sys
from PIL import Image, ImageDraw, ImageFilter
from paint import *

BG = "/mnt/user-data/uploads/asteroid-gobble/_tools/halcyon/captures/backdrop.png"
OUT = "/mnt/user-data/outputs/halcyon/paint/"
DW = DESIGN_W

# One set of live readings for all three
S = dict(speed=26, heavy=200, lethal=600, tape=660, spin=7, spin_range=90, hull=0.86, fuel=0.74, cargo=0.88,
         warnings=[("Impact", CRIMSON, False), ("Cargo", ROSE, True), ("Low fuel", (240, 176, 70), False)],
         status=[("Grinder", True), ("Smelter", False), ("Doors", False), ("Trim", True)],
         hard=[("I", "LMB", "Laser", 1.0, 0.0), ("II", "RMB", "Drill", 0.72, 0.45)],
         pair="Pair 1 of 2 · Tab",
         aux=[("1", "Harpoon", False), ("2", "Drop tank", True), ("3", "Rock bolter", False), ("4", "Beacons", False)],
         door="Doors shut · Space",
         log=[("Bin 374 / 425", False), ("Grinder: cutting", False), ("Dispatch: good hunting. C: call pickup", True)])


def plate(c, local, mask, depth=2.0, inset=None, inset_radius=4, pattern="waves", center=None, shade=True):
    """Gold frame with a sunken enamel inset. Returns the local layer."""
    layer = local.layer()
    if shade:
        layer.alpha_composite(shadow(local, mask, dy=5, blur=7, opacity=0.65))
    layer.alpha_composite(gold(local, mask, depth=depth, center=center))
    if inset is not None:
        layer.alpha_composite(enamel(local, inset, pattern=pattern, center=center))
    return layer


# ---------------------------------------------------------------- A · Bracelet


def bracelet(c):
    cx = DW - 86.0
    half = 56.0
    local = Local(cx - 110, 0, 220, 720, margin=10)
    L = local.layer()

    # Chain between the modules: small oval links, full height
    chain = local.layer()
    y = -6.0
    while y < 726:
        m = m_sub(local.rrect(cx - 9, y, cx + 9, y + 13, 6), local.rrect(cx - 4.5, y + 3.5, cx + 4.5, y + 9.5, 3))
        chain.alpha_composite(shadow(local, m, dy=2, blur=2, opacity=0.6))
        chain.alpha_composite(gold(local, m, depth=0.9))
        y += 11.0
    L.alpha_composite(chain)

    def link(y0, y1):
        outer = local.rrect(cx - half, y0, cx + half, y1, 11)
        inner = local.rrect(cx - half + 5, y0 + 5, cx + half - 5, y1 - 5, 7)
        L.alpha_composite(plate(c, local, outer, inset=inner))
        for rx, ry in [(cx - half + 2.6, y0 + 2.6), (cx + half - 2.6, y0 + 2.6), (cx - half + 2.6, y1 - 2.6), (cx + half - 2.6, y1 - 2.6)]:
            pass

    # 1 · Warnings and systems
    y0, y1 = 58, 146
    link(y0, y1)
    text(L, local, cx, y0 + 15, "HALCYON", DISPLAY, 8, CHAMPAGNE, "ms", tracking=1.6)
    for i, (name, col, lit) in enumerate(S["warnings"]):
        jx = cx - 30 + i * 30
        L.alpha_composite(jewel(local, jx, y0 + 33, 6.5, col, lit))
        text(L, local, jx, y0 + 52, name.split()[-1].capitalize() if name == "Low fuel" else name, ITALIC, 9, IVORY if lit else MAUVE, "ms")
    for i, (name, on) in enumerate(S["status"]):
        sx = cx - 44 + (i % 2) * 48
        sy = y0 + 66 + (i // 2) * 12
        d = ImageDraw.Draw(L)
        col = CHAMPAGNE if on else (74, 53, 96)
        if on:
            L.alpha_composite(glow(local, local.circle(sx + 2, sy - 3, 2.2), CHAMPAGNE, blur=2.5, opacity=0.8))
        d.ellipse(local.box(sx, sy - 5, sx + 4, sy - 1), fill=col + (255,))
        text(L, local, sx + 7, sy, name, JURA, 8, IVORY if on else MAUVE)

    # 2 · Speed and spin
    y0, y1 = 158, 226
    link(y0, y1)
    alert = S["speed"] >= S["heavy"]
    text(L, local, cx - 40, y0 + 40, "%d" % S["speed"], DISPLAY, 34, IVORY, "ls")
    text(L, local, cx - 40 + text_width("%d" % S["speed"], DISPLAY, 34) + 4, y0 + 40, "m/s", ITALIC, 12, MAUVE, "ls")
    sx0, sx1, sy = cx - 42, cx + 42, y0 + 50
    line(L, local, (sx0, sy), (sx1, sy), CHAMPAGNE, 0.6, 120)
    hx = sx0 + (sx1 - sx0) * S["heavy"] / S["tape"]
    lx = sx0 + (sx1 - sx0) * S["lethal"] / S["tape"]
    line(L, local, (hx, sy), (lx, sy), ROSE, 1.6)
    line(L, local, (lx, sy), (sx1, sy), CRIMSON, 1.6)
    kx = sx0 + (sx1 - sx0) * S["speed"] / S["tape"]
    ImageDraw.Draw(L).polygon([local.xy(kx, sy - 1.5), local.xy(kx - 2.8, sy - 6.5), local.xy(kx + 2.8, sy - 6.5)], fill=IVORY + (255,))
    text(L, local, sx0, y0 + 62, "spin", ITALIC, 9, MAUVE)
    text(L, local, sx1, y0 + 62, "%+d°/s" % S["spin"], MONO, 7.5, CHAMPAGNE, "rs")
    spin_mid = cx - 6
    line(L, local, (cx - 22, y0 + 59), (cx + 10, y0 + 59), CHAMPAGNE, 0.5, 90)
    k = spin_mid + 16 * S["spin"] / S["spin_range"]
    line(L, local, (k, y0 + 56), (k, y0 + 62), IVORY, 0.9)

    # 3 · The watch: radar under glass, lugs on the bracelet
    wy = 312.0
    rc = 68.0
    lugs = m_or(local.rrect(cx - 34, wy - rc - 12, cx + 34, wy - rc + 14, 5), local.rrect(cx - 34, wy + rc - 14, cx + 34, wy + rc + 12, 5))
    L.alpha_composite(shadow(local, lugs, dy=4, blur=5, opacity=0.6))
    L.alpha_composite(gold(local, lugs, depth=1.4))
    case = local.circle(cx, wy, rc)
    L.alpha_composite(shadow(local, case, dy=6, blur=9, opacity=0.7))
    L.alpha_composite(gold(local, case, depth=2.4, center=(cx, wy)))
    # Fluted bezel
    bez = local.ring(cx, wy, rc - 4, rc - 13)
    flutes = local.layer()
    flutes.alpha_composite(gold(local, bez, depth=0.8, center=(cx, wy)))
    for i in range(60):
        a = i * 6
        line(flutes, local, polar(cx, wy, rc - 12.5, a), polar(cx, wy, rc - 4.5, a), GOLD_DARK, 0.6, 140)
    L.alpha_composite(flutes)
    # Crown on the inner side (screen side): the door key
    crown = local.rrect(cx - rc - 9, wy - 7, cx - rc + 3, wy + 7, 2.5)
    L.alpha_composite(shadow(local, crown, dy=2, blur=2, opacity=0.6))
    L.alpha_composite(gold(local, crown, depth=0.8))
    for i in range(4):
        line(L, local, (cx - rc - 8 + i * 3, wy - 6), (cx - rc - 8 + i * 3, wy + 6), GOLD_DARK, 0.5, 150)
    gr = rc - 14
    gm = local.circle(cx, wy, gr)
    L.alpha_composite(glass(local, gm, (cx, wy), gr))
    for i in range(60):
        a = i * 6
        ln = 4.0 if i % 5 == 0 else 2.0
        line(L, local, polar(cx, wy, gr - 1, a), polar(cx, wy, gr - 1 - ln, a), CHAMPAGNE, 0.7 if i % 5 else 1.0, 150 if i % 5 else 220)
    radar_face(L, local, cx, wy, gr - 7)
    text(L, local, cx, wy + gr - 16, "1.6 km", MONO, 6.5, MAUVE, "ms")
    L.alpha_composite(reflection(local, (cx, wy), gr, 0.13))
    # Inner shadow of the case on the glass
    L.alpha_composite(flat(m_sub(gm, local.circle(cx, wy, gr - 3)).filter(ImageFilter.GaussianBlur(p(2))), (0, 0, 0), 0.6))

    # 4 · The active pair
    y0, y1 = 398, 486
    link(y0, y1)
    text(L, local, cx, y0 + 15, S["pair"], MONO, 6.5, MAUVE, "ms")
    for i, (num, key, name, health, cool) in enumerate(S["hard"]):
        ty = y0 + 38 + i * 30
        text(L, local, cx - 44, ty, num, DISPLAY, 13, CHAMPAGNE)
        text(L, local, cx + 44, ty - 8, key, MONO, 6.5, MAUVE, "rs")
        text(L, local, cx - 30, ty, name, SERIF, 14, IVORY if cool == 0 else (196, 180, 140))
        line(L, local, (cx - 30, ty + 5), (cx + 44, ty + 5), (74, 53, 96), 1.0)
        line(L, local, (cx - 30, ty + 5), (cx - 30 + 74 * health, ty + 5), CHAMPAGNE if health >= 0.6 else ROSE, 1.0)
        if cool > 0:
            line(L, local, (cx - 30, ty + 8), (cx - 30 + 74 * (1 - cool), ty + 8), MAUVE, 0.8)

    # 5 · Stores: three sunken vials
    y0, y1 = 498, 580
    link(y0, y1)
    for i, (name, ratio, warn) in enumerate([("fuel", S["fuel"], False), ("cargo", S["cargo"], True), ("hull", S["hull"], False)]):
        vx = cx - 30 + i * 30
        top, bot = y0 + 12, y0 + 58
        slot = local.rrect(vx - 5, top, vx + 5, bot, 5)
        L.alpha_composite(flat(slot, LACQUER_DEEP))
        L.alpha_composite(flat(m_sub(slot, local.rrect(vx - 3.5, top + 2, vx + 3.5, bot - 1, 4)).filter(ImageFilter.GaussianBlur(p(1))), (0, 0, 0), 0.7))
        fill_top = bot - 2 - (bot - top - 4) * ratio
        liquid = local.rrect(vx - 3.2, fill_top, vx + 3.2, bot - 2, 3)
        col = ROSE if warn else CHAMPAGNE
        if warn:
            L.alpha_composite(glow(local, liquid, ROSE, blur=3, opacity=0.6))
        L.alpha_composite(gold(local, liquid, depth=0.4) if not warn else flat(liquid, col))
        text(L, local, vx, y0 + 68, name, ITALIC, 9, IVORY if warn else MAUVE, "ms")
        text(L, local, vx, y0 + 77, "%d%%" % round(ratio * 100), MONO, 6.5, col, "ms")

    # 6 · Soft points: four stones, keys engraved
    y0, y1 = 592, 664
    link(y0, y1)
    for i, (key, name, on) in enumerate(S["aux"]):
        gx = cx - 33 + i * 22
        L.alpha_composite(jewel(local, gx, y0 + 24, 6, (120, 96, 220), on))
        text(L, local, gx, y0 + 43, key, MONO, 7.5, CHAMPAGNE if on else MAUVE, "ms")
    text(L, local, cx, y0 + 60, S["door"], ITALIC, 8.5, MAUVE, "ms")

    c.put(L, local.x, local.y)

    # The log, floating to the left of the bracelet
    lg = Local(cx - 420, 20, 300, 80, margin=6)
    LL = lg.layer()
    log_lines(LL, lg, cx - 130, 40, S["log"], size=13, align="rs")
    c.put(LL, lg.x, lg.y)


# ---------------------------------------------------------------- B · Fan


def fan(c):
    ox, oy = 0.0, 720.0  # The fan's pivot: the screen corner
    R = 254.0
    local = Local(0, 720 - R - 14, 640, R + 14, margin=10)
    L = local.layer()

    # Plinth along the bottom edge, the fan sits on it
    plinth = local.rrect(-12, 676, R + 392, 736, 8)
    L.alpha_composite(shadow(local, plinth, dy=-2, blur=8, opacity=0.6))
    L.alpha_composite(gold(local, plinth, depth=1.6))
    L.alpha_composite(enamel(local, local.rrect(R + 6, 682, R + 384, 716, 5)))

    whole = local.sector(ox, oy, R, 0, 0, 90)
    L.alpha_composite(shadow(local, whole, dx=4, dy=-1, blur=10, opacity=0.7))
    L.alpha_composite(gold(local, whole, depth=2.4, center=(ox, oy)))
    # Bands of enamel between gold rims
    bands = [(R - 7, R - 38), (R - 44, R - 80), (R - 86, R - 112)]
    for ro, ri in bands:
        L.alpha_composite(enamel(local, local.sector(ox, oy, ro, ri, 1.5, 88.5), pattern="rings", center=(ox, oy), inner_shadow=3.5))
    core_r = R - 118
    L.alpha_composite(enamel(local, local.sector(ox, oy, core_r, 0, 1.5, 88.5), pattern="rays", center=(ox, oy), inner_shadow=4))
    # Sunburst rays engraved on the gold rim between bands
    for i in range(1, 30):
        a = i * 3
        line(L, local, polar(ox, oy, R - 6, a), polar(ox, oy, R - 1.5, a), GOLD_DARK, 0.5, 120)

    # Outer band: the speed scale, 0 at the top, up the rim to the right
    ro, ri = bands[0]
    def sp_ang(v):
        return 88.0 - 86.0 * min(v, S["tape"]) / S["tape"]
    arc(L, local, ox, oy, ro - 5, sp_ang(S["lethal"]), sp_ang(S["heavy"]), ROSE, 2.0)
    arc(L, local, ox, oy, ro - 5, sp_ang(S["tape"]), sp_ang(S["lethal"]), CRIMSON, 2.0)
    v = 0
    while v <= S["tape"]:
        a = sp_ang(v)
        major = v % 100 == 0
        line(L, local, polar(ox, oy, ro - 1, a), polar(ox, oy, ro - (9 if major else 5), a), CHAMPAGNE, 0.8, 230 if major else 140)
        if major and v < S["tape"]:
            tx, ty = polar(ox, oy, ro - 20, a)
            text(L, local, tx, ty + 3.5, "%d" % v, DISPLAY, 10, IVORY, "ms")
        v += 20
    a = sp_ang(S["speed"])
    tip = polar(ox, oy, ro + 1, a)
    base1 = polar(ox, oy, ro - 13, a + 2.2)
    base2 = polar(ox, oy, ro - 13, a - 2.2)
    L.alpha_composite(gold(local, local.poly([tip, base1, base2]), depth=0.5))

    # Middle band: fuel, cargo, hull arcs, their names following the curve
    ro, ri = bands[1]
    rm = (ro + ri) / 2
    for i, (name, ratio, warn) in enumerate([("fuel", S["fuel"], False), ("cargo", S["cargo"], True), ("hull", S["hull"], False)]):
        a1 = 87.0 - i * 29.0
        a0 = a1 - 25.0
        arc(L, local, ox, oy, rm + 7, a0, a1, (74, 53, 96), 3.0)
        col = ROSE if warn else CHAMPAGNE
        if warn:
            g = local.layer()
            arc(g, local, ox, oy, rm + 7, a1 - 25 * ratio, a1, ROSE, 5.0)
            L.alpha_composite(g.filter(ImageFilter.GaussianBlur(p(2.5))))
        arc(L, local, ox, oy, rm + 7, a1 - 25 * ratio, a1, col, 3.0)
        text_along(L, local, ox, oy, rm - 6, a1 - 12.5, "%s  %d%%" % (name, round(ratio * 100)), ITALIC, 9.5, IVORY if warn else MAUVE)

    # Inner band: systems, also following the curve, a dot before each
    ro, ri = bands[2]
    rm = (ro + ri) / 2
    labels = [("Grinder", True), ("Smelter", False), ("Doors · Space", False), ("Trim", True)]
    for i, (name, on) in enumerate(labels):
        a = 80 - i * 22
        col = CHAMPAGNE if on else (90, 66, 116)
        dx, dy = polar(ox, oy, rm, a + 8.5)
        if on:
            L.alpha_composite(glow(local, local.circle(dx, dy, 2.4), CHAMPAGNE, blur=2.5, opacity=0.8))
        ImageDraw.Draw(L).ellipse(local.box(dx - 2, dy - 2, dx + 2, dy + 2), fill=col + (255,))
        text_along(L, local, ox, oy, rm - 1, a, name, JURA, 7.5, IVORY if on else MAUVE)

    # Warnings: three stones set in the outer rim
    for i, (name, col, lit) in enumerate(S["warnings"]):
        a = 74 - i * 29
        jx, jy = polar(ox, oy, R + 2, a)
        L.alpha_composite(jewel(local, jx, jy, 7, col, lit))
        nx, ny = polar(ox, oy, R + 18, a)
        text(L, local, nx, ny + 3, name, ITALIC, 9.5, IVORY if lit else MAUVE, "ls")

    # Core: the radar medallion
    mx, my = polar(ox, oy, 72, 45)
    mr = 46.0
    case = local.circle(mx, my, mr)
    L.alpha_composite(shadow(local, case, dy=3, blur=5, opacity=0.7))
    L.alpha_composite(gold(local, case, depth=1.8, center=(mx, my)))
    gr = mr - 6
    gm = local.circle(mx, my, gr)
    L.alpha_composite(glass(local, gm, (mx, my), gr))
    radar_face(L, local, mx, my, gr - 3)
    L.alpha_composite(reflection(local, (mx, my), gr, 0.12))
    L.alpha_composite(flat(m_sub(gm, local.circle(mx, my, gr - 2.5)).filter(ImageFilter.GaussianBlur(p(1.6))), (0, 0, 0), 0.6))

    # Plinth: speed digits, spin, the active pair, soft points
    x = R + 14
    text(L, local, x, 710, "%d" % S["speed"], DISPLAY, 24, IVORY)
    x2 = x + text_width("%d" % S["speed"], DISPLAY, 24) + 3
    text(L, local, x2, 699, "m/s", ITALIC, 10, MAUVE)
    text(L, local, x2, 711, "%+d°/s" % S["spin"], MONO, 6.5, CHAMPAGNE)
    x = R + 84
    line(L, local, (x, 686), (x, 712), (110, 84, 52), 1.0)
    x += 10
    text(L, local, x, 692, S["pair"], MONO, 5.5, MAUVE)
    for i, (num, key, name, health, cool) in enumerate(S["hard"]):
        hx = x + i * 104
        text(L, local, hx, 707, num, DISPLAY, 11, CHAMPAGNE)
        text(L, local, hx + 16, 707, name, SERIF, 13, IVORY if cool == 0 else (196, 180, 140))
        text(L, local, hx + 94, 707, key, MONO, 6, MAUVE, "rs")
        line(L, local, (hx + 16, 711), (hx + 94, 711), (74, 53, 96), 1.0)
        line(L, local, (hx + 16, 711), (hx + 16 + 78 * health, 711), CHAMPAGNE if health >= 0.6 else ROSE, 1.0)
        if cool > 0:
            line(L, local, (hx + 16, 713.5), (hx + 16 + 78 * (1 - cool), 713.5), MAUVE, 0.8)
    x += 214
    line(L, local, (x, 686), (x, 712), (110, 84, 52), 1.0)
    for i, (key, name, on) in enumerate(S["aux"]):
        gx = x + 14 + i * 18
        L.alpha_composite(jewel(local, gx, 696, 4.8, (120, 96, 220), on))
        text(L, local, gx, 712, key, MONO, 6, CHAMPAGNE if on else MAUVE, "ms")

    c.put(L, local.x, local.y)

    lg = Local(20, 16, 420, 80, margin=6)
    LL = lg.layer()
    log_lines(LL, lg, 26, 34, S["log"], size=13)
    c.put(LL, lg.x, lg.y)


# ---------------------------------------------------------------- C · Diadem


def diadem(c):
    cx = DW / 2
    half = 268.0
    def bottom(x, inset=0.0):
        u = (x - cx) / half
        return 62 + 26 * max(0.0, 1 - u * u) - inset
    local = Local(cx - half - 10, 0, half * 2 + 20, 176, margin=12)
    L = local.layer()

    xs = [cx - half + i * 4 for i in range(int(half * 2 / 4) + 1)]
    outer = local.poly([(cx - half, -4)] + [(x, bottom(x)) for x in xs] + [(cx + half, -4)])
    inner = local.poly([(cx - half + 8, -4)] + [(x, bottom(x, 7)) for x in xs if cx - half + 8 <= x <= cx + half - 8] + [(cx + half - 8, -4)])
    L.alpha_composite(plate(c, local, outer, depth=2.2, inset=inner))
    # Engraved scallops along the lower rim
    for x in xs[::4]:
        line(L, local, (x, bottom(x, 1.5)), (x, bottom(x, 5.5)), GOLD_DARK, 0.5, 120)

    # Pendants hang from the band: the active pair on the left, soft points on the right
    for i, (num, key, name, health, cool) in enumerate(S["hard"]):
        px = cx - 196 + i * 84
        top = bottom(px) - 3
        line(L, local, (px, top), (px, top + 12), GOLD_MID, 1.2)
        shield = local.poly([(px - 36, top + 12), (px + 36, top + 12), (px + 36, top + 40), (px, top + 50), (px - 36, top + 40)])
        L.alpha_composite(shadow(local, shield, dy=4, blur=4, opacity=0.6))
        L.alpha_composite(gold(local, shield, depth=1.4))
        ins = local.poly([(px - 32, top + 16), (px + 32, top + 16), (px + 32, top + 38), (px, top + 46), (px - 32, top + 38)])
        L.alpha_composite(enamel(local, ins, inner_shadow=2.5))
        text(L, local, px - 27, top + 33, num, DISPLAY, 10, CHAMPAGNE)
        text(L, local, px + 28, top + 25, key, MONO, 5.5, MAUVE, "rs")
        text(L, local, px - 13, top + 33, name, SERIF, 12, IVORY if cool == 0 else (196, 180, 140))
        line(L, local, (px - 20, top + 38), (px + 20, top + 38), (74, 53, 96), 1.0)
        line(L, local, (px - 20, top + 38), (px - 20 + 40 * health, top + 38), CHAMPAGNE if health >= 0.6 else ROSE, 1.0)
        if cool > 0:
            line(L, local, (px - 20, top + 41), (px - 20 + 40 * (1 - cool), top + 41), MAUVE, 0.8)
    text(L, local, cx - 154, bottom(cx - 154) + 60, S["pair"], MONO, 6, MAUVE, "ms")

    for i, (key, name, on) in enumerate(S["aux"]):
        px = cx + 100 + i * 30
        top = bottom(px) - 3
        drop = 10 + (i % 2) * 8
        line(L, local, (px, top), (px, top + drop), GOLD_MID, 1.0)
        L.alpha_composite(jewel(local, px, top + drop + 7, 6, (120, 96, 220), on))
        text(L, local, px, top + drop + 26, key, MONO, 7, CHAMPAGNE if on else MAUVE, "ms")

    # Left wing: speed and its scale on the first row, warnings on the second
    x0 = cx - half + 26
    text(L, local, x0, 34, "%d" % S["speed"], DISPLAY, 26, IVORY)
    x1 = x0 + text_width("%d" % S["speed"], DISPLAY, 26) + 4
    text(L, local, x1, 34, "m/s", ITALIC, 11, MAUVE)
    sx0, sx1, sy = x1 + 30, cx - 82, 20
    line(L, local, (sx0, sy), (sx1, sy), CHAMPAGNE, 0.6, 120)
    hx = sx0 + (sx1 - sx0) * S["heavy"] / S["tape"]
    lx = sx0 + (sx1 - sx0) * S["lethal"] / S["tape"]
    line(L, local, (hx, sy), (lx, sy), ROSE, 1.8)
    line(L, local, (lx, sy), (sx1, sy), CRIMSON, 1.8)
    for v in range(0, S["tape"] + 1, 100):
        tx = sx0 + (sx1 - sx0) * v / S["tape"]
        line(L, local, (tx, sy - 3), (tx, sy + 3), CHAMPAGNE, 0.6, 160)
    kx = sx0 + (sx1 - sx0) * S["speed"] / S["tape"]
    ImageDraw.Draw(L).polygon([local.xy(kx, sy + 2), local.xy(kx - 3, sy + 7.5), local.xy(kx + 3, sy + 7.5)], fill=IVORY + (255,))
    text(L, local, sx0, 36, "spin", ITALIC, 9, MAUVE)
    text(L, local, sx0 + 20, 36, "%+d°/s" % S["spin"], MONO, 7, CHAMPAGNE)
    for i, (name, col, lit) in enumerate(S["warnings"]):
        jx = x0 + 6 + i * 62
        jy = 52.0
        L.alpha_composite(jewel(local, jx, jy, 5.5, col, lit))
        text(L, local, jx + 10, jy + 3.5, name, ITALIC, 9.5, IVORY if lit else MAUVE)

    # Right wing: fuel, cargo, hull, then systems
    gx0, gx1 = cx + 82, cx + half - 26
    for i, (name, ratio, warn) in enumerate([("Fuel", S["fuel"], False), ("Cargo", S["cargo"], True), ("Hull", S["hull"], False)]):
        gy = 14 + i * 11
        col = ROSE if warn else CHAMPAGNE
        text(L, local, gx0, gy + 3, name, ITALIC, 9, IVORY if warn else MAUVE)
        bx0 = gx0 + 34
        line(L, local, (bx0, gy), (gx1 - 26, gy), (74, 53, 96), 2.0)
        if warn:
            g = local.layer()
            line(g, local, (bx0, gy), (bx0 + (gx1 - 26 - bx0) * ratio, gy), ROSE, 4.0)
            L.alpha_composite(g.filter(ImageFilter.GaussianBlur(p(2))))
        line(L, local, (bx0, gy), (bx0 + (gx1 - 26 - bx0) * ratio, gy), col, 2.0)
        text(L, local, gx1, gy + 3, "%d%%" % round(ratio * 100), MONO, 6.5, col, "rs")
    for i, (name, on) in enumerate(S["status"]):
        sx = gx0 + i * 44
        sy = 54.0
        col = CHAMPAGNE if on else (74, 53, 96)
        if on:
            L.alpha_composite(glow(local, local.circle(sx + 2, sy - 2.5, 2.2), CHAMPAGNE, blur=2.5, opacity=0.8))
        ImageDraw.Draw(L).ellipse(local.box(sx, sy - 4.5, sx + 4, sy - 0.5), fill=col + (255,))
        text(L, local, sx + 7, sy, name, JURA, 7.5, IVORY if on else MAUVE)

    # The central jewel: radar
    my, mr = 80.0, 64.0
    case = local.circle(cx, my, mr)
    L.alpha_composite(shadow(local, case, dy=6, blur=8, opacity=0.7))
    L.alpha_composite(gold(local, case, depth=2.2, center=(cx, my)))
    # Pearled bezel
    for i in range(48):
        bx, by = polar(cx, my, mr - 5, i * 7.5)
        L.alpha_composite(rivet(local, bx, by, 2.0))
    gr = mr - 11
    gm = local.circle(cx, my, gr)
    L.alpha_composite(glass(local, gm, (cx, my), gr))
    radar_face(L, local, cx, my, gr - 4)
    text(L, local, cx, my + gr - 10, "1.6 km", MONO, 6, MAUVE, "ms")
    L.alpha_composite(reflection(local, (cx, my), gr, 0.13))
    L.alpha_composite(flat(m_sub(gm, local.circle(cx, my, gr - 2.5)).filter(ImageFilter.GaussianBlur(p(1.8))), (0, 0, 0), 0.6))
    text(L, local, cx, my + mr + 14, S["door"], ITALIC, 9, MAUVE, "ms")
    text(L, local, cx, my - mr - 3, "HALCYON", DISPLAY, 7, CHAMPAGNE, "ms", tracking=1.8)

    c.put(L, local.x, local.y)

    lg = Local(cx + half + 20, 14, 360, 70, margin=6)
    LL = lg.layer()
    log_lines(LL, lg, cx + half + 28, 32, S["log"], size=13)
    c.put(LL, lg.x, lg.y)


def render(name, fn):
    c = Canvas()
    fn(c)
    art = c.finish()
    art.save(OUT + "art_%s.png" % name)
    bg = Image.open(BG).convert("RGBA").resize(FRAME, Image.LANCZOS)
    bg.alpha_composite(art)
    bg.convert("RGB").save(OUT + "cockpit_%s.png" % name)
    print("ok", name)


if __name__ == "__main__":
    import os
    os.makedirs(OUT, exist_ok=True)
    todo = sys.argv[1:] or ["bracelet", "fan", "diadem"]
    for n in todo:
        render(n, {"bracelet": bracelet, "fan": fan, "diadem": diadem}[n])
