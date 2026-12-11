# The captain's office (hub), as isometric pixel art: the room, its neighbours (corridors, crew
# mess, the hull outside) dimmed around it, and what the game needs to animate and click it.
# Output: godot_art/ (copy to Hub/Art/Office/) and out/office_preview.png.
#
#     python office.py
#
# Needs Python 3 with numpy and Pillow. px.py is the drawing kit (lighting, palette, dithering).
# godot_art/office.json holds stage points (2 stage px per image pixel) for Hub/Office/office_screen.gd:
# callout anchors, the window and chart frames (origin, end of the first axis, end of the second),
# the chart's pins and the capsule tube.
import json
import os
import math
import numpy as np
from px import Canvas, save, W, H

# office.png is drawn wider than the stage, PAD image px on each side, so wide windows see more of
# the station around the room instead of flat bars (OfficeScreen centres it). Everything else
# (window, strip, highlights, click areas, office.json) is cropped back to the 640x360 stage.
PAD = 160
c = Canvas(W + 2 * PAD, H)
OX, OY = 330 + PAD, 128
RX, RY, WH = 230, 200, 112


def P(x, y, z=0):
	return (OX + (x - y), OY + (x + y) / 2 - z)


def box(x, y, z, w, d, h, top, left, right, noise=0.02, emis_front=None):
	# left = face at y+d (faces down-left), right = face at x+w (faces down-right)
	t = [P(x, y, z + h), P(x + w, y, z + h), P(x + w, y + d, z + h), P(x, y + d, z + h)]
	lf = [P(x, y + d, z + h), P(x + w, y + d, z + h), P(x + w, y + d, z), P(x, y + d, z)]
	rf = [P(x + w, y, z + h), P(x + w, y + d, z + h), P(x + w, y + d, z), P(x + w, y, z)]
	c.poly(lf, left, face=0.72, noise=noise)
	c.poly(rf, right, face=0.52, noise=noise)
	c.poly(t, top, face=1.0, noise=noise)
	return t, lf, rf


def wall_l(y, z):  # left wall plane x=0
	return P(0, y, z)


def wall_r(x, z):  # right wall plane y=0
	return P(x, 0, z)


def quad_l(y0, z0, y1, z1, col, **kw):
	return c.poly([wall_l(y0, z1), wall_l(y1, z1), wall_l(y1, z0), wall_l(y0, z0)], col, **kw)


def quad_r(x0, z0, x1, z1, col, **kw):
	return c.poly([wall_r(x0, z1), wall_r(x1, z1), wall_r(x1, z0), wall_r(x0, z0)], col, **kw)


def floor_q(x0, y0, x1, y1, col, z=0, **kw):
	return c.poly([P(x0, y0, z), P(x1, y0, z), P(x1, y1, z), P(x0, y1, z)], col, **kw)


# ---- backdrop: station structure beyond the cutaway
c.rect(0, 0, W + 2 * PAD, H, "#121115")
for i in range(-400 - 34 * 10, 700 + 34 * 10, 34):
	c.line([(i + PAD, 0), (i + PAD + 360, 180)], "#17161a")
	c.line([(i + PAD + 360, 0), (i + PAD, 180)], "#17161a")
rng = np.random.default_rng(3)
SLAB = 22
BX0 = 0             # the outer hull runs along x = 0
CY0 = -56           # back corridor: y in [CY0, 0]
FX1 = RX + 64       # front-right corridor: x in [RX, FX1]
FY1 = RY + 130      # front-left room: y in [RY, FY1]

# back corridor floor
floor_q(BX0, CY0, FX1, 0, "#3b3833", noise=0.03)
for x in range(BX0, FX1, 16):
	c.line([P(x, CY0), P(x, 0)], "#2b2925")
floor_q(BX0, CY0 + 24, FX1, CY0 + 32, "#4a463f")
for x in range(BX0, FX1, 24):
	floor_q(x, CY0 + 26, x + 8, CY0 + 30, "#d4a329")
# its back wall (y = CY0 plane), with doors and signs
c.poly([P(BX0, CY0, WH), P(FX1, CY0, WH), P(FX1, CY0, 0), P(BX0, CY0, 0)], "#3b3833", face=0.95, noise=0.03)
for x in range(BX0, FX1, 46):
	c.line([P(x, CY0, 0), P(x, CY0, WH)], "#23211e", face=0.95)
for x0 in (BX0 + 30, 60, 190):
	c.poly([P(x0, CY0, 52), P(x0 + 30, CY0, 52), P(x0 + 30, CY0, 0), P(x0, CY0, 0)], "#23211e", face=0.95)
	c.poly([P(x0 + 2, CY0, 50), P(x0 + 14, CY0, 50), P(x0 + 14, CY0, 0), P(x0 + 2, CY0, 0)], "#4a463f", face=0.95, outline=False)
	c.poly([P(x0 + 16, CY0, 50), P(x0 + 28, CY0, 50), P(x0 + 28, CY0, 0), P(x0 + 16, CY0, 0)], "#4a463f", face=0.95, outline=False)
	c.poly([P(x0 + 4, CY0, 64), P(x0 + 26, CY0, 64), P(x0 + 26, CY0, 57), P(x0 + 4, CY0, 57)], "#d4a329", face=0.95)
	x, y_ = P(x0 + 31, CY0, 30)
	c.rect(x, y_, x + 2, y_ + 2, "#8fcc6a", emis="#3f7a2c")
c.poly([P(BX0, CY0, WH - 12), P(FX1, CY0, WH - 12), P(FX1, CY0, WH - 18), P(BX0, CY0, WH - 18)], "#753d26", face=0.95)
c.poly([P(BX0, CY0, WH + 6), P(FX1, CY0, WH + 6), P(FX1, CY0, WH), P(BX0, CY0, WH)], "#4a463f", face=1.0)
for x in range(BX0 + 20, FX1, 60):
	c.light(*P(x, CY0 + 20, 0), "#c9bfae", 50, 0.35, 0.6)

# exterior beyond the outer hull (x < 0): space and hull-mounted gear
ext = c.mask(pts=[P(0, CY0 - 400, WH + 400), P(0, FY1 + 50, WH + 400), P(0, FY1 + 50, -SLAB), P(-900, FY1 + 50, -SLAB), P(-900, CY0 - 400, WH + 400)])
c.paint(ext, "#08070d", unlit=True)
for _ in range(120):
	x, y_ = rng.integers(0, W) + PAD, rng.integers(0, H)
	if ext[y_, x]:
		c.px(x, y_, "#c9bfae" if rng.random() < 0.7 else "#7fb3cc", emis="#202028")
# more stars in the padding, on their own seed so the ones above stay where they were
pad_rng = np.random.default_rng(31)
for _ in range(60):
	x, y_ = pad_rng.integers(0, W + 2 * PAD), pad_rng.integers(0, H)
	if (x < PAD or x >= W + PAD) and ext[y_, x]:
		c.px(x, y_, "#c9bfae" if pad_rng.random() < 0.7 else "#7fb3cc", emis="#202028")
# outer hull skin, seen edge-on along x = 0, with ribs
c.poly([P(-14, CY0, WH + 10), P(-14, FY1, WH + 10), P(-14, FY1, -SLAB), P(-14, CY0, -SLAB)], "#2b2925", face=0.6)
for y in range(CY0, FY1, 30):
	box(-30, y, -SLAB, 16, 6, WH + SLAB - 4, "#4a463f", "#34312c", "#23211e")
	x_, y__ = P(-30, y + 3, WH - 6)
	c.rect(x_ - 1, y__ - 1, x_ + 1, y__ + 1, "#f5cc5c", emis="#7a5a10")
# antenna mast + beacon
box(-60, 175, WH, 4, 4, 70, "#8a8073", "#6b665e", "#4a463f")
x, y_ = P(-58, 177, WH + 72)
c.rect(x - 2, y_ - 2, x + 2, y_ + 2, "#ff8a5c", emis="#ff8a5c", unlit=True)
c.light(x, y_, "#ff8a5c", 20, 0.4)

# outer hull wall (x = 0) along the back corridor and the mess
c.poly([P(0, RY, WH), P(0, FY1, WH), P(0, FY1, 0), P(0, RY, 0)], "#34312c", face=0.78, noise=0.03)
for y in range(RY, FY1, 40):
	c.line([P(0, y, 0), P(0, y, WH)], "#23211e", face=0.8)
for y0 in (RY + 25, RY + 80):
	pts = [P(0, y0 + 12 + 10 * math.cos(a), 62 + 12 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 24)]
	c.poly(pts, "#0c1622", unlit=True)
	c.px(*P(0, y0 + 8, 66), "#c9bfae", emis="#30303a")
c.poly([P(-6, CY0, WH), P(0, CY0, WH), P(0, FY1, WH), P(-6, FY1, WH)], "#5d5850", face=1.0)

# ---- floor plates
floor_q(0, 0, RX, RY, "#4a463f", noise=0.03)
for i in range(0, RX + 1, 20):
	c.line([P(i, 0), P(i, RY)], "#3b3833")
for j in range(0, RY + 1, 20):
	c.line([P(0, j), P(RX, j)], "#3b3833")
for i in range(10, RX, 20):
	for j in range(10, RY, 20):
		x, y = P(i, j)
		c.px(x, y, "#6b665e")
# hazard band near the door edge
floor_q(RX - 10, 120, RX, 170, "#d4a329")
for k in range(120, 170, 8):
	floor_q(RX - 10, k, RX, k + 4, "#151417")
# rug
floor_q(70, 70, 165, 150, "#5c2f1d", noise=0.04)
floor_q(75, 75, 160, 145, "#753d26", noise=0.05)

def shadow(x0, y0, x1, y1, f=0.55):
	m = c.mask(pts=[P(x0, y0), P(x1, y0), P(x1, y1), P(x0, y1)])
	c.face[m] *= f


shadow(92, 88, 166, 132)
shadow(172, 0, 214, 22)
shadow(0, 158, 34, 192)
shadow(108, 0, 132, 22)
shadow(4, 60, 24, 124, 0.7)
shadow(176, 140, 214, 186)

# ---- walls
quad_l(0, 0, RY, WH, "#34312c", face=0.78, noise=0.025)
quad_r(0, 0, RX, WH, "#3b3833", face=0.95, noise=0.025)
# panel seams, baseboards
for y in range(0, RY, 40):
	c.line([wall_l(y, 0), wall_l(y, WH)], "#23211e", face=0.8)
for x in range(0, RX, 46):
	c.line([wall_r(x, 0), wall_r(x, WH)], "#23211e", face=0.95)
c.poly([wall_l(0, 8), wall_l(RY, 8), wall_l(RY, 0), wall_l(0, 0)], "#23211e", face=0.8, outline=False)
c.poly([wall_r(0, 8), wall_r(RX, 8), wall_r(RX, 0), wall_r(0, 0)], "#23211e", face=0.95, outline=False)
# upper conduit bands
c.poly([wall_r(0, WH - 10), wall_r(RX, WH - 10), wall_r(RX, WH - 16), wall_r(0, WH - 16)], "#753d26", face=0.95)
c.poly([wall_r(0, WH - 20), wall_r(RX, WH - 20), wall_r(RX, WH - 23), wall_r(0, WH - 23)], "#d4a329", face=0.95)
c.poly([wall_l(0, WH - 12), wall_l(RY, WH - 12), wall_l(RY, WH - 17), wall_l(0, WH - 17)], "#4a463f", face=0.8)
for y in range(12, RY, 36):
	c.poly([wall_l(y, WH - 8), wall_l(y + 4, WH - 8), wall_l(y + 4, WH - 21), wall_l(y, WH - 21)], "#23211e", face=0.8)

# wall caps (thickness)
T = 6
c.poly([P(0, 0, WH), P(0, RY, WH), P(-T, RY + 0, WH), P(-T, -T, WH)], "#5d5850", face=1.0)
c.poly([P(0, 0, WH), P(RX, 0, WH), P(RX, -T, WH), P(-T, -T, WH)], "#6b665e", face=1.0)
c.poly([P(-T, RY, WH), P(0, RY, WH), P(0, RY, 0), P(-T, RY, 0)], "#23211e", face=0.6)
c.poly([P(RX, -T, WH), P(RX, 0, WH), P(RX, 0, 0), P(RX, -T, 0)], "#23211e", face=0.45)

# ---- big window on left wall: berth outside
c.group = "window"
WY0, WY1, WZ0, WZ1 = 30, 150, 30, 96
win = quad_l(WY0, WZ0, WY1, WZ1, "#0c1622", face=1.0, unlit=True)
# outside: stars and the radiator fins, drawn in the wall plane
for _ in range(50):
	y, z = rng.uniform(WY0 + 2, WY1 - 2), rng.uniform(WZ0 + 2, WZ1 - 2)
	x, s_ = wall_l(y, z)
	c.px(x, s_, "#c9bfae", emis="#3a3a44")
# a distant planet edge low in the window
for k in range(0, 18):
	y0 = WY0 + 60 + k * 2
	c.line([wall_l(WY0 + 4, WZ0 + 6 + k * 0.6), wall_l(WY1 - 4, WZ0 + 2 + k * 0.6)], "#18263a" if k < 12 else "#253a55", unlit=True)
c.group = None
# glass glare + mullions
for y in (WY0 + 40, WY0 + 80):
	c.poly([wall_l(y, WZ1), wall_l(y + 3, WZ1), wall_l(y + 3, WZ0), wall_l(y, WZ0)], "#23211e", face=0.8)
for y in (WY0 + 8, WY0 + 50, WY0 + 92):
	c.line([wall_l(y, WZ1 - 6), wall_l(y + 14, WZ1 - 30)], "#7fb3cc", emis="#1a2a36", unlit=True)
c.poly([wall_l(WY0 - 3, WZ0), wall_l(WY1 + 3, WZ0), wall_l(WY1 + 3, WZ0 - 4), wall_l(WY0 - 3, WZ0 - 4)], "#5d5850", face=0.9)
c.outline([wall_l(WY0, WZ1), wall_l(WY1, WZ1), wall_l(WY1, WZ0), wall_l(WY0, WZ0)])
c.light(*wall_l(90, 60), "#7fb3cc", 150, 0.9, 0.8)
# light spill on the floor from window
c.light(*P(60, 95, 0), "#5d8aa0", 90, 0.5, 0.6)

c.group = "charts"
# ---- wall chart on right wall (cartography)
CX0, CX1, CZ0, CZ1 = 20, 112, 40, 98
quad_r(CX0 - 4, CZ0 - 4, CX1 + 4, CZ1 + 4, "#785a0f", face=0.95)
quad_r(CX0, CZ0, CX1, CZ1, "#0b1a0a", unlit=True)
for x in range(CX0, CX1, 12):
	c.line([wall_r(x, CZ0), wall_r(x, CZ1)], "#13300f", unlit=True)
for z in range(CZ0, CZ1, 10):
	c.line([wall_r(CX0, z), wall_r(CX1, z)], "#13300f", unlit=True)
import math
for (ex, ez, rx, rz, col) in ((75, 70, 28, 18, "#5c9a40"), (77, 70, 17, 11, "#8fcc6a"), (78, 70, 7, 5, "#c4f0a0"), (38, 54, 13, 9, "#5c9a40"), (38, 54, 6, 4, "#8fcc6a")):
	pts = [wall_r(ex + rx * math.cos(a), ez + rz * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 40)]
	c.line(pts + [pts[0]], col, emis=col, unlit=True)
pts = [wall_r(CX0 + 6 + t * (CX1 - CX0 - 12), CZ0 + 30 + 18 * math.sin(t * 3.4)) for t in np.linspace(0, 1, 30)]
for i in range(0, len(pts) - 1, 2):
	c.line([pts[i], pts[i + 1]], "#f5cc5c", emis="#7a5a10", unlit=True)
c.light(*wall_r(66, 70), "#8fcc6a", 70, 0.55)
# pins
for (px_, pz) in ((78, 70), (38, 54), (96, 84)):
	x, s = wall_r(px_, pz)
	c.rect(x - 1, s - 1, x + 2, s + 2, "#ff8a5c", emis="#7a2a0c")
# tape label under chart
quad_r(40, 30, 92, 36, "#e8decc", face=0.95, outline=False)
for x in range(44, 88, 3):
	c.line([wall_r(x, 33), wall_r(x + 2, 33)], "#1f2959", face=0.95)

c.group = "strip"
# ceiling light strip on right wall
quad_r(130, WH - 32, 210, WH - 29, "#fff4d6", emis="#c9bfae", unlit=True, outline=False)
c.light(*wall_r(170, 70), "#f2ead9", 110, 0.35)

c.group = None
# ---- shelves with ore samples, right wall
for z in (52, 72):
	box(128, 0, z, 40, 10, 3, "#6b665e", "#4a463f", "#3b3833")
for i, col in enumerate(("#9a5536", "#7fb3cc", "#f5cc5c", "#5d5850", "#8fcc6a")):
	box(131 + i * 7, 2, 55, 5, 5, 5 + (i % 2) * 2, col, col, col, noise=0.1)
for i in range(4):
	box(132 + i * 9, 1, 75, 6, 7, 9, "#b3a99a", "#8a8073", "#6b665e")

# ---- filing cabinets + safe along right wall
for i in range(2):
	t, lf, rf = box(176 + i * 18, 0, 0, 16, 18, 46, "#6b665e", "#4a463f", "#3b3833")
	for k in range(3):
		zz = 8 + k * 13
		c.line([P(178 + i * 18, 18, zz + 10), P(190 + i * 18, 18, zz + 10)], "#23211e")
		x, s = P(184 + i * 18, 18, zz + 5)
		c.rect(x - 2, s, x + 2, s + 1, "#b3a99a")
c.group = "credit"
# safe in the far corner of the left wall
box(4, 162, 0, 26, 26, 38, "#4a463f", "#3b3833", "#2b2925")
c.poly([P(30, 165, 35), P(30, 186, 35), P(30, 186, 4), P(30, 165, 4)], "#4a463f", face=0.55)
c.poly([P(30, 176 + 6.5 * math.cos(a), 19 + 6.5 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 24)], "#a8811f", face=0.75, outline=False)
c.poly([P(30, 176 + 4.5 * math.cos(a), 19 + 4.5 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 24)], "#3b3833", face=0.6, outline=False)
for k in range(3):
	a = k * 2 * math.pi / 3 + 0.4
	c.line([P(30, 176, 19), P(30, 176 + 6 * math.cos(a), 19 + 6 * math.sin(a))], "#d4a329", face=0.75)
c.poly([P(30, 175, 20), P(30, 177, 20), P(30, 177, 18), P(30, 175, 18)], "#f5cc5c", face=0.8, outline=False)
c.poly([P(30, 167, 32), P(30, 184, 32), P(30, 184, 29), P(30, 167, 29)], "#d4a329", face=0.6)
box(8, 166, 38, 16, 12, 4, "#753d26", "#5c2f1d", "#3a1d12")

# credit display above the safe
quad_l(150, 50, 196, 72, "#1a1816", face=0.8)
quad_l(153, 53, 193, 69, "#2e0f06", unlit=True)
for i, yy in enumerate(range(157, 190, 5)):
	quad_l(yy, 57, yy + 3, 65, "#ff8a5c", emis="#7a2a0c", unlit=True, outline=False)
c.light(*wall_l(173, 60), "#ff8a5c", 40, 0.5)
c.group = None
# ceiling light pool
c.light(*P(150, 150, 0), "#c9bfae", 120, 0.25, 0.6)

# ---- desk (center)
DX, DY = 96, 92
# chair behind desk (toward the back corner, facing the viewer)
box(DX + 22, DY - 14, 0, 4, 4, 14, "#23211e", "#1a1816", "#151417")
box(DX + 14, DY - 22, 14, 20, 20, 4, "#3b3833", "#2b2925", "#23211e")
box(DX + 14, DY - 24, 18, 20, 4, 26, "#4a463f", "#3b3833", "#2b2925")
box(DX, DY, 0, 66, 34, 4, "#23211e", "#1a1816", "#151417")
box(DX + 2, DY + 2, 4, 14, 30, 24, "#4a463f", "#3b3833", "#2b2925")
box(DX + 50, DY + 2, 4, 14, 30, 24, "#4a463f", "#3b3833", "#2b2925")
box(DX, DY, 28, 66, 34, 4, "#6b4f2a", "#4a361c", "#3a1d12", noise=0.05)
# drawer lines on front (+y face of pedestals)
for k in range(3):
	c.line([P(DX + 4, DY + 32, 8 + k * 7), P(DX + 14, DY + 32, 8 + k * 7)], "#1a1816")
	c.line([P(DX + 52, DY + 32, 8 + k * 7), P(DX + 62, DY + 32, 8 + k * 7)], "#1a1816")
c.group = "newsletter"
# keyboard on the chair side, terminal behind it with its screen toward the chair (-y)
box(DX + 22, DY + 4, 32, 22, 8, 1, "#3b3833", "#23211e", "#1a1816")
box(DX + 20, DY + 16, 32, 22, 6, 2, "#3b3833", "#2b2925", "#23211e")
box(DX + 28, DY + 18, 34, 6, 3, 6, "#3b3833", "#2b2925", "#23211e")
box(DX + 16, DY + 15, 40, 30, 5, 20, "#3b3833", "#2b2925", "#23211e")
# vents on the back of the casing
for k in range(4):
	c.line([P(DX + 20, DY + 20, 46 + k * 3), P(DX + 42, DY + 20, 46 + k * 3)], "#1a1816")
# the screen's glow spills toward the chair
c.light(*P(DX + 31, DY - 4, 44), "#8fcc6a", 44, 0.7)
c.poly([P(DX + 16, DY + 15, 60), P(DX + 46, DY + 15, 60), P(DX + 46, DY + 14, 60), P(DX + 16, DY + 14, 60)], "#8fcc6a", emis="#2c5a1e", unlit=True, outline=False)
c.group = None
# lamp
box(DX + 6, DY + 6, 32, 7, 7, 2, "#3b3833", "#2b2925", "#23211e")
c.line([P(DX + 9, DY + 9, 34), P(DX + 9, DY + 9, 52), P(DX + 15, DY + 14, 56)], "#4a463f", width=2)
box(DX + 12, DY + 12, 52, 8, 8, 5, "#d4a329", "#a8811f", "#785a0f")
x, s = P(DX + 16, DY + 16, 51)
c.rect(x - 3, s, x + 4, s + 2, "#fff4d6", emis="#fff4d6", unlit=True)
c.light(*P(DX + 16, DY + 18, 32), "#f5cc5c", 70, 0.9, 0.7)
# lead capsules tray + pneumatic tube from the ceiling
box(DX + 50, DY + 14, 32, 12, 12, 3, "#8a8073", "#6b665e", "#4a463f")
for i, col in enumerate(("#ff8a5c", "#7fb3cc", "#8fcc6a")):
	box(DX + 52 + i * 3, DY + 16 + i * 2, 35, 3, 7, 3, col, col, col)
c.group = "leads"
# pneumatic tube: a glass column from the ceiling conduit down into the capsule bin
TXW = 120
box(TXW - 8, 1, 0, 16, 14, 18, "#6b665e", "#4a463f", "#3b3833")
for i, col in enumerate(("#ff8a5c", "#7fb3cc", "#8fcc6a", "#f5cc5c")):
	box(TXW - 6 + (i % 2) * 7, 3 + (i // 2) * 6, 18, 5, 4, 3, col, col, col)
box(TXW - 5, 1, 21, 10, 6, 6, "#4a463f", "#3b3833", "#2b2925")
box(TXW - 2, 2, 27, 4, 4, WH - 27 - 20, "#7fb3cc", "#5d8aa0", "#33637a", noise=0.0)
box(TXW - 2, 2, 60, 4, 4, 7, "#ff8a5c", "#c45a30", "#7a2a0c")
box(TXW - 3, 1, 44, 6, 6, 2, "#4a463f", "#3b3833", "#2b2925")
box(TXW - 3, 1, 76, 6, 6, 2, "#4a463f", "#3b3833", "#2b2925")
c.group = None
# papers + mug
box(DX + 4, DY + 22, 32, 14, 10, 1, "#e8decc", "#c9bfae", "#b3a99a")
box(DX + 7, DY + 24, 33, 12, 8, 1, "#f2ead9", "#c9bfae", "#b3a99a")
box(DX + 42, DY + 24, 4, 4, 1 + 31, 5, "#e8decc", "#c9bfae", "#b3a99a") if False else box(DX + 42, DY + 24, 32, 4, 4, 5, "#e8decc", "#c9bfae", "#b3a99a")


# visitor chair in front
box(118, 150, 0, 3, 3, 12, "#23211e", "#1a1816", "#151417")
box(110, 142, 12, 18, 18, 3, "#5d8aa0", "#33637a", "#1f3a4a")
box(110, 156, 15, 18, 4, 16, "#5d8aa0", "#33637a", "#1f3a4a")

# plant in the corner by the window
box(10, 8, 0, 14, 14, 14, "#753d26", "#5c2f1d", "#3a1d12")
for (lx, ly, lz) in ((17, 15, 16), (12, 14, 22), (21, 10, 24), (15, 18, 28), (18, 13, 32)):
	x, s = P(lx, ly, lz)
	m = c.mask(ellipse=(x - 6, s - 3, x + 6, s + 3))
	c.paint(m, "#4f7a3a", noise=0.15)
	c.px(x - 2, s - 1, "#8fcc6a")

# coffee machine on a low cabinet near right wall front
box(204, 40, 0, 20, 22, 30, "#4a463f", "#3b3833", "#2b2925")
box(208, 44, 30, 12, 12, 18, "#2b2925", "#23211e", "#1a1816")
x, s = P(214, 56, 40)
c.rect(x - 1, s, x + 2, s + 2, "#ff8a5c", emis="#ff8a5c")

# bench under the window
box(4, 62, 0, 16, 60, 10, "#4a463f", "#3b3833", "#2b2925")
box(4, 62, 10, 16, 60, 3, "#753d26", "#5c2f1d", "#3a1d12")
box(6, 70, 13, 10, 14, 4, "#5d8aa0", "#33637a", "#1f3a4a")
# crates by the door
box(178, 150, 0, 22, 22, 18, "#785a0f", "#5a420c", "#3a2a06", noise=0.06)
box(182, 154, 18, 16, 16, 12, "#9a5536", "#753d26", "#5c2f1d", noise=0.06)
box(178, 174, 0, 14, 12, 10, "#4a463f", "#3b3833", "#2b2925")
c.line([P(180, 172, 9), P(198, 172, 9)], "#d4a329")

# ---- front-right corridor (x in [RX, FX1])
floor_q(RX, 0, FX1, FY1, "#3b3833", noise=0.03)
for y in range(0, FY1, 16):
	c.line([P(RX, y), P(FX1, y)], "#2b2925")
floor_q(FX1 - 30, 0, FX1 - 22, FY1, "#4a463f")
for y in range(0, FY1, 24):
	floor_q(FX1 - 28, y, FX1 - 24, y + 8, "#d4a329")
for y in range(30, FY1, 70):
	c.light(*P(RX + 30, y, 0), "#c9bfae", 45, 0.3, 0.6)
# bench + vending machine
box(FX1 - 14, 20, 0, 12, 40, 10, "#753d26", "#5c2f1d", "#3a1d12")
box(FX1 - 18, 80, 0, 16, 20, 40, "#33637a", "#1f3a4a", "#152a36")
c.poly([P(FX1 - 15, 100, 34), P(FX1 - 5, 100, 34), P(FX1 - 5, 100, 16), P(FX1 - 15, 100, 16)], "#7fb3cc", emis="#1f3a4a", unlit=True)
for z in (20, 26):
	c.line([P(FX1 - 14, 100, z), P(FX1 - 6, 100, z)], "#33637a", unlit=True)
c.light(*P(FX1 - 10, 104, 24), "#7fb3cc", 30, 0.5)

# ---- front-left room (y in [RY, FY1]): crew mess
floor_q(0, RY, RX, FY1, "#4a463f", noise=0.03)
for x in range(0, RX, 20):
	c.line([P(x, RY), P(x, FY1)], "#3f3b35")
for y in range(RY, FY1, 20):
	c.line([P(0, y), P(RX, y)], "#3f3b35")
items = []


def counter():
	box(2, RY + 34, 0, 18, 70, 4, "#23211e", "#1a1816", "#151417")
	box(2, RY + 34, 4, 16, 70, 22, "#753d26", "#5c2f1d", "#3a1d12")
	box(2, RY + 34, 26, 20, 70, 3, "#b3a99a", "#8a8073", "#6b665e")
	box(6, RY + 40, 29, 8, 10, 12, "#3b3833", "#2b2925", "#23211e")
	box(6, RY + 58, 29, 6, 6, 5, "#e8decc", "#c9bfae", "#b3a99a")
	box(6, RY + 86, 29, 10, 8, 6, "#4a463f", "#3b3833", "#2b2925")


items.append((2 + RY + 34, counter))


def stool(x, y):
	return lambda: (box(x + 2, y + 2, 0, 2, 2, 10, "#23211e", "#1a1816", "#151417"), box(x, y, 10, 6, 6, 2, "#753d26", "#5c2f1d", "#3a1d12"))


def table(x, y):
	def draw():
		box(x + 10, y + 8, 0, 4, 4, 16, "#23211e", "#1a1816", "#151417")
		box(x, y, 16, 24, 20, 3, "#6b665e", "#4a463f", "#3b3833")
		box(x + 4, y + 4, 19, 4, 4, 3, "#e8decc", "#c9bfae", "#b3a99a")
		box(x + 15, y + 11, 19, 3, 3, 4, "#e8decc", "#c9bfae", "#b3a99a")
	return draw


def sitter(x, y, shirt):
	def draw():
		box(x + 2, y + 2, 0, 2, 2, 10, "#23211e", "#1a1816", "#151417")
		box(x, y, 10, 6, 6, 2, "#753d26", "#5c2f1d", "#3a1d12")
		box(x + 1, y + 1, 12, 4, 4, 9, shirt, shirt, shirt)
		box(x + 1, y + 1, 21, 4, 4, 4, "#c9a07a", "#a8805a", "#7a5a3a")
	return draw


for (tx, ty) in ((50, RY + 30), (50, RY + 82), (140, RY + 30), (140, RY + 82)):
	items.append((tx + ty, table(tx, ty)))
	items.append((tx + 7 + ty - 8, stool(tx + 7, ty - 8)))
	items.append((tx + 7 + ty + 22, stool(tx + 7, ty + 22)))
items = [it for it in items if it[1] is not None]
items.append((57 + RY + 22, sitter(57, RY + 22, "#33637a")))
items.append((147 + RY + 104, sitter(147, RY + 104, "#753d26")))
for _, draw in sorted(items, key=lambda t: t[0]):
	draw()
c.light(*P(100, RY + 60, 30), "#f5cc5c", 90, 0.35)

# ---- cut walls between rooms (low stubs) and wall caps on the block edges
def stub_x(x, y0, y1, h=10):
	box(x - 3, y0, 0, 6, y1 - y0, h, "#5d5850", "#34312c", "#2b2925")


def stub_y(y, x0, x1, h=10):
	box(x0, y - 3, 0, x1 - x0, 6, h, "#5d5850", "#34312c", "#2b2925")


stub_x(RX, 0, 118)
stub_x(RX, 172, RY + 3)
stub_y(RY, 0, RX + 3)
stub_y(FY1, BX0, FX1 + 3, 6)
stub_x(FX1, CY0, FY1 + 3, 6)

# block slab: hull cross-section along the two front faces
c.poly([P(BX0, FY1, 0), P(FX1, FY1, 0), P(FX1, FY1, -SLAB), P(BX0, FY1, -SLAB)], "#2b2925", face=0.7)
c.poly([P(FX1, CY0, 0), P(FX1, FY1, 0), P(FX1, FY1, -SLAB), P(FX1, CY0, -SLAB)], "#2b2925", face=0.5)
for zz, col in ((-5, "#d4a329"), (-11, "#753d26"), (-16, "#4a463f")):
	c.line([P(BX0, FY1, zz), P(FX1, FY1, zz)], col, width=2, face=0.75)
	c.line([P(FX1, CY0, zz), P(FX1, FY1, zz)], col, width=2, face=0.55)

# ---- focus: everything outside the office is dimmed, cooled and desaturated
office = c.mask(pts=[P(-T, RY, WH), P(-T, -T, WH), P(RX, -T, WH), P(RX, -T, 0), P(RX + 3, RY + 3, 0), P(-T, RY + 3, 0)])
office |= c.mask(pts=[P(0, 0), P(RX + 3, 0), P(RX + 3, RY + 3), P(0, RY + 3)])
from PIL import Image, ImageFilter
soft = np.array(Image.fromarray((office * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(6))) / 255


def focus(img):
	lum = (img * np.array([0.3, 0.55, 0.15])).sum(-1, keepdims=True)
	dim = (lum * 0.62 + img * 0.38) * 0.72 + np.array([0.0, 0.012, 0.04])
	k = np.maximum(soft, office)[..., None]
	return img * k + dim * (1 - k)


img = c.render(ambient=0.5, ambient_col="#a8a4b8", dither=0.06, post=focus)
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(os.path.join(HERE, "out"), exist_ok=True)
save(img, os.path.join(HERE, "out", "office_preview.png"), 2)

# ---- exports for the game (Hub/Art/Office): drawn at 2 stage px per pixel. office.png keeps the
# padding (W + 2 * PAD wide); the other layers are cropped to the 640x360 stage.
from PIL import Image
OUT = os.path.join(HERE, "godot_art")
os.makedirs(OUT, exist_ok=True)
rgb = (np.clip(img, 0, 1) * 255).astype(np.uint8)
alpha = np.full(rgb.shape[:2], 255, np.uint8)
glass = c.groups["window"]
base = np.dstack([rgb, alpha])
base[glass, 3] = 0
Image.fromarray(base, "RGBA").save(f"{OUT}/office.png", optimize=True)


def crop(a):
	return np.ascontiguousarray(a[:, PAD:PAD + W])


rgb, base, glass = crop(rgb), crop(base), crop(glass)
for name in list(c.groups):
	c.groups[name] = crop(c.groups[name])
space = np.zeros_like(base)
space[glass, :3] = rgb[glass]
space[glass, 3] = 255
Image.fromarray(space, "RGBA").save(f"{OUT}/office_window.png", optimize=True)
strip = np.zeros_like(base)
strip[c.groups["strip"]] = (0, 0, 0, 255)
Image.fromarray(strip, "RGBA").save(f"{OUT}/office_strip.png", optimize=True)


def grow(m, n=1):
	out = m.copy()
	for _ in range(n):
		g = out.copy()
		g[1:, :] |= out[:-1, :]
		g[:-1, :] |= out[1:, :]
		g[:, 1:] |= out[:, :-1]
		g[:, :-1] |= out[:, 1:]
		out = g
	return out


anchors = {}
for name in ("charts", "newsletter", "leads", "credit"):
	m = c.groups[name]
	area = grow(m, 2)
	mask = np.zeros_like(base)
	mask[area] = (255, 255, 255, 255)
	Image.fromarray(mask, "RGBA").save(f"{OUT}/office_area_{name}.png", optimize=True)
	ring = grow(m, 1) & ~m
	hl = np.zeros_like(base)
	hl[m] = (245, 204, 92, 46)
	hl[ring] = (245, 204, 92, 255)
	Image.fromarray(hl, "RGBA").save(f"{OUT}/office_highlight_{name}.png", optimize=True)
	ys, xs = np.nonzero(m)
	anchors[name] = [round(float(xs.mean()) * 2), round(float(ys.mean()) * 2)]


def st(p):
	return [round((p[0] - PAD) * 2, 1), round(p[1] * 2, 1)]


meta = {
	"anchors": anchors,
	"window": [st(wall_l(WY0, WZ1)), st(wall_l(WY1, WZ1)), st(wall_l(WY0, WZ0))],
	"chart": [st(wall_r(CX0, CZ1)), st(wall_r(CX1, CZ1)), st(wall_r(CX0, CZ0))],
	"pins": [st(wall_r(78, 70)), st(wall_r(38, 54)), st(wall_r(96, 84))],
	"tube": [st(P(TXW, 4, WH - 22)), st(P(TXW, 4, 28))],
	"bin_light": st(P(TXW, 15, 14)),
}
json.dump(meta, open(f"{OUT}/office.json", "w"), indent=1)
print(json.dumps(meta))
