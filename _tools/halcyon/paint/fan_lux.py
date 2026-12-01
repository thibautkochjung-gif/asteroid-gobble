"""Halcyon cockpit B · Fan, luxury materials, in three finishes."""
import sys
from PIL import Image, ImageDraw, ImageFilter
from paint import *
from layouts import S, BG, OUT


def fan_lux(c):
    ox, oy = 0.0, 720.0
    R = 254.0
    local = Local(0, 720 - R - 14, 680, R + 14, margin=10)
    L = local.layer()
    PLINTH_END = R + 392

    # Plinth: polished frame, clous de Paris enamel
    plinth = local.rrect(-12, 676, PLINTH_END, 736, 8)
    L.alpha_composite(shadow(local, plinth, dy=-2, blur=9, opacity=0.7))
    L.alpha_composite(metal(local, plinth, chamfer=2.0))
    L.alpha_composite(grand_feu(local, local.rrect(R + 6, 682, PLINTH_END - 8, 716, 5), pattern="clous", inner_shadow=3.0, scale=1.4))

    # The fan body
    whole = local.sector(ox, oy, R, 0, 0, 90)
    L.alpha_composite(shadow(local, whole, dx=5, dy=-2, blur=12, opacity=0.75))
    L.alpha_composite(metal(local, whole, center=(ox, oy), chamfer=2.6))
    bands = [(R - 8, R - 38), (R - 45, R - 80), (R - 87, R - 112)]
    for ro, ri in bands:
        L.alpha_composite(grand_feu(local, local.sector(ox, oy, ro, ri, 1.6, 88.4), pattern="rings", center=(ox, oy), inner_shadow=3.0))
    core_r = R - 119
    L.alpha_composite(grand_feu(local, local.sector(ox, oy, core_r, 0, 1.6, 88.4), pattern="rays", center=(ox, oy), inner_shadow=4.0))
    # Engraved minute track on the outer rim
    for i in range(1, 45):
        a = i * 2
        line(L, local, polar(ox, oy, R - 6.5, a), polar(ox, oy, R - (3.0 if i % 5 else 1.5), a), (40, 24, 8), 0.5, 150)

    # Outer band: the speed scale, applied indices and numerals
    ro, ri = bands[0]
    def sp_ang(v):
        return 87.0 - 84.0 * min(v, S["tape"]) / S["tape"]
    zone = local.layer()
    arc(zone, local, ox, oy, ro - 4, sp_ang(S["lethal"]), sp_ang(S["heavy"]), (214, 120, 96), 2.2)
    arc(zone, local, ox, oy, ro - 4, sp_ang(S["tape"]), sp_ang(S["lethal"]), (200, 40, 70), 2.2)
    L.alpha_composite(zone)
    v = 0
    while v <= S["tape"]:
        a = sp_ang(v)
        major = v % 100 == 0
        if major:
            applied_index(L, local, polar(ox, oy, ro - 1.5, a), polar(ox, oy, ro - 11, a), 1.8)
            if v < S["tape"]:
                tx, ty = polar(ox, oy, ro - 21, a)
                metal_text(L, local, tx, ty + 3.8, "%d" % v, DISPLAY, 10.5, "ms")
        else:
            line(L, local, polar(ox, oy, ro - 1.5, a), polar(ox, oy, ro - 5.5, a), CUR["ramp"][3], 0.6, 200)
        v += 20
    # The pointer: a polished lance riding the rim
    a = sp_ang(S["speed"])
    tip = polar(ox, oy, ro + 2, a)
    pts = [tip, polar(ox, oy, ro - 15, a + 2.6), polar(ox, oy, ro - 12, a), polar(ox, oy, ro - 15, a - 2.6)]
    pm = local.poly(pts)
    L.alpha_composite(shadow(local, pm, dx=0.6, dy=1.2, blur=0.8, opacity=0.8))
    L.alpha_composite(metal(local, pm, chamfer=0.6))

    # Middle band: fuel, cargo, hull, filled with metal; the warning one in rose enamel
    ro, ri = bands[1]
    rm = (ro + ri) / 2
    for i, (name, ratio, warn) in enumerate([("fuel", S["fuel"], False), ("cargo", S["cargo"], True), ("hull", S["hull"], False)]):
        a1 = 86.0 - i * 29.0
        a0 = a1 - 24.0
        track = local.sector(ox, oy, rm + 9.5, rm + 4.5, a0, a1)
        L.alpha_composite(flat(track, CUR["enamel_deep"], 0.9))
        fill = local.sector(ox, oy, rm + 9.5, rm + 4.5, a1 - 24 * ratio, a1)
        if warn:
            L.alpha_composite(glow(local, fill, ROSE, blur=3, opacity=0.7))
            L.alpha_composite(flat(fill, (236, 150, 120)))
        else:
            L.alpha_composite(metal(local, fill, center=(ox, oy), chamfer=0.6))
        text_along(L, local, ox, oy, rm - 6, a1 - 12, "%s  %d%%" % (name, round(ratio * 100)), ITALIC, 9.5, (255, 214, 196) if warn else (214, 196, 222))

    # Inner band: systems
    ro, ri = bands[2]
    rm = (ro + ri) / 2
    labels = [("Grinder", True), ("Smelter", False), ("Doors · Space", False), ("Trim", True)]
    for i, (name, on) in enumerate(labels):
        a = 79 - i * 22
        dx, dy = polar(ox, oy, rm, a + 8.5)
        if on:
            L.alpha_composite(glow(local, local.circle(dx, dy, 2.6), (255, 232, 180), blur=3, opacity=0.9))
            ImageDraw.Draw(L).ellipse(local.box(dx - 2, dy - 2, dx + 2, dy + 2), fill=(255, 240, 200, 255))
        else:
            ImageDraw.Draw(L).ellipse(local.box(dx - 2, dy - 2, dx + 2, dy + 2), fill=(60, 40, 76, 255))
        text_along(L, local, ox, oy, rm - 1, a, name, JURA, 7.5, IVORY if on else (150, 128, 165))

    # Warnings: rose-cut stones in claw settings on the outer rim
    for i, (name, col, lit) in enumerate(S["warnings"]):
        a = 74 - i * 29
        jx, jy = polar(ox, oy, R + 2, a)
        L.alpha_composite(jewel2(local, jx, jy, 7.2, col, lit))
        nx, ny = polar(ox, oy, R + 19, a)
        text(L, local, nx, ny + 3, name, ITALIC, 10, IVORY if lit else (176, 156, 188), "ls")

    # Core: the radar under a domed crystal in a polished case
    mx, my = polar(ox, oy, 72, 45)
    mr = 46.0
    case = local.circle(mx, my, mr)
    L.alpha_composite(shadow(local, case, dy=3, blur=6, opacity=0.8))
    L.alpha_composite(metal(local, case, center=(mx, my), chamfer=2.0))
    # Knurled inner bezel
    for i in range(72):
        a = i * 5
        line(L, local, polar(mx, my, mr - 2.5, a), polar(mx, my, mr - 6, a), (40, 24, 8), 0.5, 140)
    gr = mr - 7
    gm = local.circle(mx, my, gr)
    L.alpha_composite(glass(local, gm, (mx, my), gr, tint=(6, 2, 12)))
    radar_face(L, local, mx, my, gr - 3)
    # Crystal: sharp reflection plus a thin bright rim
    L.alpha_composite(reflection(local, (mx, my), gr, 0.2))
    rim = m_sub(gm, local.circle(mx, my, gr - 1.2))
    L.alpha_composite(flat(rim, (255, 250, 240), 0.35))
    L.alpha_composite(flat(m_sub(gm, local.circle(mx, my, gr - 3)).filter(ImageFilter.GaussianBlur(p(1.8))), (0, 0, 0), 0.6))

    # Plinth contents
    x = R + 14
    metal_text(L, local, x, 711, "%d" % S["speed"], DISPLAY, 25)
    x2 = x + text_width("%d" % S["speed"], DISPLAY, 25) + 3
    text(L, local, x2, 699, "m/s", ITALIC, 10, (214, 196, 222))
    text(L, local, x2, 711, "%+d°/s" % S["spin"], MONO, 6.5, CUR["ramp"][3])
    x = R + 84
    applied_index(L, local, (x, 686), (x, 712), 1.2)
    x += 10
    text(L, local, x, 692, S["pair"], MONO, 5.5, (176, 156, 188))
    for i, (num, key, name, health, cool) in enumerate(S["hard"]):
        hx = x + i * 104
        metal_text(L, local, hx, 707, num, DISPLAY, 11.5)
        text(L, local, hx + 16, 707, name, SERIF, 13, IVORY if cool == 0 else (200, 184, 150))
        text(L, local, hx + 94, 707, key, MONO, 6, (176, 156, 188), "rs")
        line(L, local, (hx + 16, 711), (hx + 94, 711), CUR["enamel_deep"], 1.4)
        bar = local.rrect(hx + 16, 710.3, hx + 16 + 78 * health, 711.9, 0.6)
        L.alpha_composite(metal(local, bar, chamfer=0.3) if health >= 0.6 else flat(bar, ROSE))
        if cool > 0:
            line(L, local, (hx + 16, 714), (hx + 16 + 78 * (1 - cool), 714), (176, 156, 188), 0.8)
    x += 214
    applied_index(L, local, (x, 686), (x, 712), 1.2)
    for i, (key, name, on) in enumerate(S["aux"]):
        gx = x + 14 + i * 18
        L.alpha_composite(jewel2(local, gx, 696, 4.8, (126, 100, 236), on))
        text(L, local, gx, 712.5, key, MONO, 6, CUR["ramp"][3] if on else (176, 156, 188), "ms")

    # Maker's mark engraved on the fan, along the rim
    text_along(L, local, ox, oy, R - 116.5, 60, "", DISPLAY, 6, (0, 0, 0))

    c.put(L, local.x, local.y)

    lg = Local(20, 16, 420, 80, margin=6)
    LL = lg.layer()
    log_lines(LL, lg, 26, 34, S["log"], size=13)
    c.put(LL, lg.x, lg.y)


if __name__ == "__main__":
    import os
    os.makedirs(OUT, exist_ok=True)
    for name in sys.argv[1:] or ["yellow", "rose", "white"]:
        set_finish(name)
        c = Canvas()
        fan_lux(c)
        art = c.finish()
        art.save(OUT + "art_fan_%s.png" % name)
        bg = Image.open(BG).convert("RGBA").resize(FRAME, Image.LANCZOS)
        bg.alpha_composite(art)
        bg.convert("RGB").save(OUT + "cockpit_fan_%s.png" % name)
        art.crop((0, 600, 1000, 1080)).save(OUT + "zoom_fan_%s.png" % name)
        print("ok", name)
