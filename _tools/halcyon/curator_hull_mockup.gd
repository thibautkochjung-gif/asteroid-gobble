@tool
extends TexelHullArt

# MOCKUP. Hull directions for the Halcyon Curator, the salvage ship (9 Dec 2026). Drawn on the
# texel grid like the real hulls, nose toward +x. Not used by the game: curator_capture.tscn
# renders them. Every direction has the same three things:
# - the vitrine: the stasis bay as a glass case on the outside of the hull, off-centre, with a wreck
#   section inside (Bucket plating, a room, a torn edge) seen through tinted glass;
# - the core reader: a champagne tonearm with a rose stylus, like a gramophone's, folded along the
#   hull. It reads a wreck's data core;
# - the mouth at the nose, a hardpoint pair beside it (the Parting beam goes there).
# Directions:
# - A · Reliquary: a violet hull with a long glass case slung along its starboard side.
# - B · Cloche: a slim hull with a round glass bell jar on a plinth, out to port, and a small pod
#   to starboard to balance it.
# - C · Gallery: two hulls side by side: a thin violet one (cockpit, engines, mouth) and a long
#   glass case, joined by champagne bridges.
# - D · Folio: a spine with two glass leaves opening from it like a book, the port leaf larger.
# Round 2 (9 Dec 2026), Folio kept: three rooms, a much larger mouth (48 deep, 60 across, against
# the Bucket's 36 x 30) and more detail. Two ways to carry the mouth:
# - D1 · Head: the spine ends in a broad deco head, the mouth set in a stepped frame.
# - D2 · Clasp: the head opens into two jaws, like the clasp of a book, the mouth between them.

enum Variant { RELIQUARY, CLOCHE, GALLERY, FOLIO, FOLIO_HEAD, FOLIO_CLASP }

const CHAMPAGNE := Color("e3cf9f")
const CHAMPAGNE_DARK := Color("9c8a63")
const IVORY := Color("f5ecd6")
const ROSE := Color("e9a07c")
const PLUM := Color("4a3560")
const LACQUER := Color("3a2550")
const LACQUER_DARK := Color("2b1b3b")
const GLASS := Color("1c1628")
const GLINT := Color("6d5a8c")
const GLASS_TINT: float = 0.45 # How much the glass shifts what's behind it toward GLASS
# A section from a Bucket wreck, as it looks without glass
const WRECK_PLATE := Color(0.6, 0.47, 0.2)
const WRECK_RUST := Color(0.46, 0.24, 0.15)
const WRECK_DARK := Color(0.21, 0.2, 0.22)
const WRECK_ROOM := Color(0.31, 0.3, 0.31)

@export var variant: Variant = Variant.RELIQUARY:
	set(value):
		variant = value
		queue_redraw()

var _rcs: Array[Dictionary] = [] # { "at": Vector2, "out": Vector2 }, drawn after _flush()


func _draw() -> void:
	_rng.seed = grime_seed
	_canvas.clear()
	_rcs.clear()
	grime_colors = []
	glass_color = Color("cdb8ea")
	glass_dark_color = Color("4e3570")
	engine_color = Color("2c2338")
	engine_inside_color = Color("0d0912")

	match variant:
		Variant.RELIQUARY:
			_draw_reliquary()
		Variant.CLOCHE:
			_draw_cloche()
		Variant.GALLERY:
			_draw_gallery()
		Variant.FOLIO:
			_draw_folio()
		Variant.FOLIO_HEAD:
			_draw_folio_v2(false)
		Variant.FOLIO_CLASP:
			_draw_folio_v2(true)

	_flush()

	for rcs in _rcs:
		var out: Vector2 = rcs["out"]
		draw_set_transform(rcs["at"], (-out).angle())
		_draw_rcs_box(Vector2(8.0, 8.0), Color(0.23, 0.17, 0.31), CHAMPAGNE)

	draw_set_transform(Vector2.ZERO)


# --- A · Reliquary


func _draw_reliquary() -> void:
	_raster_bell_at(-162.0, Vector2(-180, -16), 7.0, 11.0)
	_raster_bell_at(-162.0, Vector2(-172, 6), 3.0, 4.5)

	var body := _raster(PackedVector2Array([
		Vector2(-166, -30), Vector2(-150, -42), Vector2(60, -42), Vector2(118, -36),
		Vector2(156, -22), Vector2(164, -10), Vector2(164, 18), Vector2(150, 24),
		Vector2(-150, 24), Vector2(-166, 14),
	]), LACQUER)
	_seams(body, [-120.0, -40.0, 40.0])
	_lacquer(body)
	_vents(Vector2(-30, -30), 6)
	_vents(Vector2(-30, 10), 6)

	_draw_room(Rect2(-142, -32, 40, 22), LACQUER)
	_draw_room(Rect2(-96, -32, 50, 22), LACQUER)
	_draw_mouth(Rect2(138, -12, 22, 26))
	_draw_mounts([Vector2(150, -26), Vector2(150, 28)])
	_draw_bead(Vector2(96, -30), 9.0)

	# The case, slung under the starboard side on stepped brackets
	for x: float in [-130.0, -60.0, 10.0, 80.0]:
		_raster_plate(Rect2(x, 20, 12, 12), CHAMPAGNE_DARK, false)

	_draw_vitrine(Rect2(-146, 30, 254, 52), 0)
	_draw_tonearm(Vector2(10, -34), Vector2(126, -50))

	_lights(Vector2(118, -38), Vector2(102, 84))
	_rcs.append({ "at": Vector2(-150, -42), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-150, 84), "out": Vector2.DOWN })
	_rcs.append({ "at": Vector2(140, -26), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(124, 84), "out": Vector2.DOWN })


# --- B · Cloche


func _draw_cloche() -> void:
	var center := Vector2(-30, -60)
	var radius := 40.0

	_raster_bell_at(-160.0, Vector2(-178, -2), 6.0, 10.0)
	_raster_bell_at(-120.0, Vector2(-134, 36), 3.0, 4.5)

	# The starboard pod, a counterweight with the rooms in it
	var pod := _raster(_smooth(PackedVector2Array([
		Vector2(-130, 10), Vector2(-122, 44), Vector2(-90, 54), Vector2(-20, 52),
		Vector2(20, 40), Vector2(30, 10), Vector2(-130, 10),
	]), 4), LACQUER_DARK)
	_lacquer(pod)
	_draw_room(Rect2(-112, 16, 50, 30), LACQUER_DARK)
	_draw_room(Rect2(-56, 16, 40, 30), LACQUER_DARK)

	var body := _raster(PackedVector2Array([
		Vector2(-166, -12), Vector2(-150, -18), Vector2(130, -18), Vector2(166, -10),
		Vector2(166, 12), Vector2(130, 18), Vector2(-150, 18), Vector2(-166, 12),
	]), LACQUER)
	_seams(body, [-100.0, 40.0, 90.0])
	_lacquer(body)
	_vents(Vector2(46, -6), 5)
	_draw_mouth(Rect2(144, -8, 18, 16))
	_draw_mounts([Vector2(140, -22), Vector2(140, 22)])
	_draw_bead(Vector2(104, 0), 9.0)

	# The bell jar, then the stepped plinth it stands on, sitting on the hull
	_raster(_circle(center, radius + 5.0), CHAMPAGNE)
	var jar := _raster(_circle(center, radius + 1.0), GLASS)
	_draw_specimen_in(jar, Rect2(center - Vector2(34, 24), Vector2(66, 46)), 1)
	_glints(jar, center + Vector2(-radius, -radius), 0.8)

	for i in 16:
		var direction := Vector2.RIGHT.rotated(TAU * i / 16.0)
		_set_texel(center + direction * (radius + 3.0), CHAMPAGNE_DARK)

	var tiers: Array[Vector2] = [Vector2(radius - 8.0, 6.0), Vector2(radius + 2.0, 6.0), Vector2(radius + 12.0, 6.0)] # Half width, height
	var y := center.y + radius - 6.0

	for tier in tiers:
		_raster_plate(Rect2(center.x - tier.x, y, tier.x * 2.0, tier.y), CHAMPAGNE_DARK if tier.x < radius else CHAMPAGNE, false)
		y += tier.y - TEXEL

	_set_texel(Vector2(center.x, center.y + radius), ROSE)
	# The finial on top of the bell
	_raster(_circle(center + Vector2(0, -radius - 8), 5.0, 12), CHAMPAGNE)
	_set_texel(center + Vector2(0, -radius - 8), ROSE)

	_draw_tonearm(Vector2(16, 34), Vector2(120, 44))

	_lights(Vector2(-30, -114), Vector2(10, 52))
	_rcs.append({ "at": Vector2(-150, -18), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-110, 54), "out": Vector2.DOWN })
	_rcs.append({ "at": Vector2(150, -16), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(150, 16), "out": Vector2.DOWN })


# --- C · Gallery


func _draw_gallery() -> void:
	_raster_bell_at(-166.0, Vector2(-184, -40), 6.0, 10.0)
	_raster_bell_at(-130.0, Vector2(-144, 40), 3.0, 4.5)

	# Bridges first, the hulls cover their ends
	for x: float in [-100.0, -20.0, 60.0]:
		var bridge := _raster(PackedVector2Array([
			Vector2(x - 8, -26), Vector2(x + 8, -26), Vector2(x + 6, 14), Vector2(x - 6, 14),
		]), CHAMPAGNE_DARK)
		_paint(bridge, func(at: Vector2, current: Color) -> Color:
			return CHAMPAGNE if posmod(floori(at.y / 4.0), 2) == 0 else current)

	var hull := _raster(_smooth(PackedVector2Array([
		Vector2(-170, -52), Vector2(-150, -62), Vector2(80, -62), Vector2(150, -54),
		Vector2(172, -40), Vector2(150, -24), Vector2(80, -18), Vector2(-150, -18),
		Vector2(-170, -28), Vector2(-170, -52),
	]), 3), LACQUER)
	_seams(hull, [-110.0, -30.0, 50.0])
	_lacquer(hull)
	_vents(Vector2(-26, -48), 6)
	_draw_room(Rect2(-146, -54, 50, 28), LACQUER)
	_draw_room(Rect2(-88, -54, 50, 28), LACQUER)
	_draw_mouth(Rect2(140, -48, 22, 18))
	_draw_mounts([Vector2(128, -66), Vector2(128, -16)])
	_draw_bead(Vector2(100, -40), 9.0)

	_draw_vitrine(Rect2(-140, 10, 230, 56), 2)
	# The case's prow: a champagne point, so the case reads as a hull too
	_raster(PackedVector2Array([Vector2(90, 10), Vector2(118, 38), Vector2(90, 66)]), CHAMPAGNE)
	_raster(PackedVector2Array([Vector2(90, 16), Vector2(110, 38), Vector2(90, 60)]), LACQUER_DARK)

	_draw_tonearm(Vector2(-20, -8), Vector2(66, 0))

	_lights(Vector2(150, -56), Vector2(116, 40))
	_rcs.append({ "at": Vector2(-150, -62), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-120, 66), "out": Vector2.DOWN })
	_rcs.append({ "at": Vector2(110, -60), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(70, 66), "out": Vector2.DOWN })


# --- D · Folio


func _draw_folio() -> void:
	_raster_bell_at(-160.0, Vector2(-178, -4), 7.0, 11.0)

	# The leaves first, the spine covers their roots. Port is the bigger one.
	var port_leaf := PackedVector2Array([
		Vector2(-140, -12), Vector2(60, -12), Vector2(30, -78), Vector2(-150, -78),
	])
	var starboard_leaf := PackedVector2Array([
		Vector2(-120, 12), Vector2(10, 12), Vector2(-10, 54), Vector2(-128, 54),
	])
	_draw_leaf(port_leaf, Rect2(-120, -66, 120, 44), 3)
	_draw_leaf(starboard_leaf, Rect2(-104, 20, 80, 26), 4)

	var spine := _raster(PackedVector2Array([
		Vector2(-166, -12), Vector2(-150, -18), Vector2(120, -18), Vector2(166, -8),
		Vector2(166, 8), Vector2(120, 18), Vector2(-150, 18), Vector2(-166, 12),
	]), LACQUER)
	_paint(spine, func(at: Vector2, current: Color) -> Color:
		# Bands across the spine, like the raised cords on a book's back
		if posmod(floori(at.x / 4.0), 10) == 0:
			return CHAMPAGNE_DARK

		return current)
	_lacquer(spine)
	_draw_room(Rect2(20, -14, 44, 28), LACQUER)
	_draw_room(Rect2(70, -14, 40, 28), LACQUER)
	_draw_mouth(Rect2(144, -8, 18, 16))
	_draw_mounts([Vector2(138, -22), Vector2(138, 22)])
	_draw_bead(Vector2(-150, 0), 8.0)

	# A ribbon bookmark trailing from the spine, in rose
	_line(Vector2(-60, 18), Vector2(-66, 70), ROSE)
	_line(Vector2(-58, 18), Vector2(-62, 70), ROSE.darkened(0.25))

	_draw_tonearm(Vector2(30, 24), Vector2(120, 34))

	_lights(Vector2(-150, -80), Vector2(-10, 56))
	_rcs.append({ "at": Vector2(-156, -16), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-156, 16), "out": Vector2.DOWN })
	_rcs.append({ "at": Vector2(150, -14), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(150, 14), "out": Vector2.DOWN })



# --- Folio, round 2


func _draw_folio_v2(clasp: bool) -> void:
	_raster_bell_at(-166.0, Vector2(-186, -10), 7.0, 11.0)
	_raster_bell_at(-166.0, Vector2(-180, 12), 4.0, 6.0)

	# The leaves first, the spine covers their roots. Port is the bigger one.
	var port_leaf := PackedVector2Array([
		Vector2(-150, -14), Vector2(20, -14), Vector2(-6, -84), Vector2(-160, -84),
	])
	var starboard_leaf := PackedVector2Array([
		Vector2(-136, 14), Vector2(-14, 14), Vector2(-32, 60), Vector2(-144, 60),
	])
	_draw_leaf(port_leaf, Rect2(-132, -72, 118, 48), 3)
	_draw_leaf(starboard_leaf, Rect2(-120, 22, 76, 30), 4)
	_draw_hinges(Vector2(-140, -20), Vector2(10, -20))
	_draw_hinges(Vector2(-126, 20), Vector2(-24, 20))

	# Radiator combs on the spine's flanks, aft of the leaves
	for x in range(-164, -150, 4):
		_fill(Rect2(x, -26, TEXEL, 8), CHAMPAGNE_DARK)
		_fill(Rect2(x, 18, TEXEL, 8), CHAMPAGNE_DARK)

	var spine := _raster(PackedVector2Array([
		Vector2(-172, -14), Vector2(-160, -22), Vector2(40, -22), Vector2(40, 22),
		Vector2(-160, 22), Vector2(-172, 14),
	]), LACQUER)
	_paint(spine, func(at: Vector2, current: Color) -> Color:
		# Raised cords across the spine, like on a book's back, and a plum inlay along it
		if posmod(floori(at.x / TEXEL), 20) == 0:
			return CHAMPAGNE_DARK

		if absf(at.y) < TEXEL:
			return PLUM

		return current)
	_lacquer(spine)

	# Stern cap: stepped, like the foot of a deco column
	_raster_plate(Rect2(-178, -12, 10, 24), CHAMPAGNE_DARK, false)
	_raster_plate(Rect2(-172, -16, 8, 32), CHAMPAGNE, false)

	_draw_room(Rect2(-142, -18, 40, 36), LACQUER)
	_draw_room(Rect2(-96, -18, 44, 36), LACQUER)
	_draw_room(Rect2(-46, -18, 40, 36), LACQUER)

	# Portholes between the cords, and a mast with a rose beacon
	for x: float in [-150.0, -100.0, -50.0]:
		_set_texel(Vector2(x, -20), IVORY)

	_line(Vector2(-160, -22), Vector2(-168, -40), CHAMPAGNE_DARK)
	_set_texel(Vector2(-168, -42), ROSE)

	if clasp:
		_draw_clasp_head()
	else:
		_draw_wide_head()

	_draw_bead(Vector2(16, 0), 10.0)
	# The bead's collar: a stepped champagne ring, set into the spine where it meets the head
	_line(Vector2(4, -14), Vector2(28, -14), CHAMPAGNE_DARK)
	_line(Vector2(4, 14), Vector2(28, 14), CHAMPAGNE_DARK)

	# A ribbon bookmark trailing from the spine, in rose, forked at its end
	_line(Vector2(-64, 22), Vector2(-70, 76), ROSE)
	_line(Vector2(-62, 22), Vector2(-66, 76), ROSE.darkened(0.25))
	_set_texel(Vector2(-72, 78), ROSE)
	_set_texel(Vector2(-64, 78), ROSE.darkened(0.25))

	_draw_tonearm(Vector2(-6, 34), Vector2(44, 58))

	_lights(Vector2(-160, -86), Vector2(-32, 62))
	_rcs.append({ "at": Vector2(-166, -22), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-166, 22), "out": Vector2.DOWN })


# D1: a broad head, the mouth in a stepped frame, a sunburst engraved on each cheek.
func _draw_wide_head() -> void:
	var head := _raster(PackedVector2Array([
		Vector2(34, -26), Vector2(56, -46), Vector2(130, -46), Vector2(140, -38),
		Vector2(140, 38), Vector2(130, 46), Vector2(56, 46), Vector2(34, 26),
	]), LACQUER)
	var mouth := Rect2(88, -30, 48, 60)
	_sunburst(head, Vector2(60, -46), mouth)
	_sunburst(head, Vector2(60, 46), mouth)
	_lacquer(head)

	# Stepped frame around the mouth: two gilt steps, then the dark hold
	_fill(mouth.grow(TEXEL * 4.0), outline_color)
	_fill(mouth.grow(TEXEL * 3.0), CHAMPAGNE_DARK)
	_fill(mouth.grow(TEXEL * 2.0), CHAMPAGNE)
	_fill(mouth.grow(TEXEL), outline_color)
	_fill(mouth, engine_inside_color)
	_fill(Rect2(mouth.end.x - TEXEL * 4.0, mouth.position.y - TEXEL * 4.0, TEXEL * 6.0, mouth.size.y + TEXEL * 8.0), engine_inside_color) # Open at the front
	_hold_ribs(mouth)

	# Floodlights at the mouth's corners, mounts and thrusters on the head's corners
	for y: float in [-36.0, 36.0]:
		_raster(_circle(Vector2(134, y), 3.0, 8), IVORY)

	_draw_mounts([Vector2(118, -52), Vector2(118, 52)])
	_vents(Vector2(44, -38), 3)
	_vents(Vector2(44, 36), 3)
	_rcs.append({ "at": Vector2(100, -46), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(100, 46), "out": Vector2.DOWN })


# D2: the head opens into two jaws that curve in at their tips, like a book's clasp.
func _draw_clasp_head() -> void:
	var mouth := Rect2(84, -30, 52, 60)

	for side: float in [-1.0, 1.0]:
		var jaw := _raster(_smooth(PackedVector2Array([
			Vector2(34, 26 * side), Vector2(56, 48 * side), Vector2(120, 48 * side),
			Vector2(150, 40 * side), Vector2(158, 28 * side), Vector2(150, 30 * side),
			Vector2(132, 36 * side), Vector2(84, 34 * side), Vector2(84, 14 * side), Vector2(34, 14 * side),
		]), 3), LACQUER)
		_lacquer(jaw)
		# A gilt tip on each jaw, the clasp's catch
		_raster(PackedVector2Array([
			Vector2(146, 30 * side), Vector2(158, 28 * side), Vector2(152, 40 * side), Vector2(144, 38 * side),
		]), CHAMPAGNE)
		_set_texel(Vector2(152, 33 * side), ROSE)
		# Engraved chevrons along the jaw
		for x: float in [64.0, 80.0, 96.0, 112.0]:
			_line(Vector2(x, 38 * side), Vector2(x + 6, 44 * side), CHAMPAGNE_DARK)

	var throat := _raster(PackedVector2Array([
		Vector2(34, -26), Vector2(84, -34), Vector2(84, 34), Vector2(34, 26),
	]), LACQUER)
	_lacquer(throat)
	_fill(Rect2(mouth.position.x - TEXEL * 2.0, mouth.position.y, TEXEL * 2.0, mouth.size.y), CHAMPAGNE)
	_fill(mouth, engine_inside_color)
	_hold_ribs(mouth)

	for y: float in [-26.0, 26.0]:
		_raster(_circle(Vector2(88, y), 3.0, 8), IVORY)

	_draw_mounts([Vector2(104, -54), Vector2(104, 54)])
	_vents(Vector2(42, -20), 3)
	_vents(Vector2(42, 18), 3)
	_rcs.append({ "at": Vector2(70, -48), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(70, 48), "out": Vector2.DOWN })


# Faint ribs inside the hold, so it reads as a bay and not a hole.
func _hold_ribs(mouth: Rect2) -> void:
	var x := mouth.position.x + TEXEL * 3.0

	while x < mouth.end.x - TEXEL * 3.0:
		_fill(Rect2(x, mouth.position.y + TEXEL, TEXEL, mouth.size.y - TEXEL * 2.0), engine_inside_color.lightened(0.08))
		x += TEXEL * 6.0


# Rays engraved from `from` across a shape, outside `keep_out`.
func _sunburst(shape: TexelShape, from: Vector2, keep_out: Rect2) -> void:
	_paint(shape, func(at: Vector2, current: Color) -> Color:
		if keep_out.grow(TEXEL * 5.0).has_point(at):
			return current

		var angle := (at - from).angle()
		var ray := absf(fposmod(angle * 12.0 / PI, 1.0) - 0.5)

		if ray < 0.08 and at.distance_to(from) > 8.0:
			return LACQUER.lightened(0.18)

		return current)


# Hinge knuckles along a leaf's root: gilt cylinders, a dark gap between each.
func _draw_hinges(from: Vector2, to: Vector2) -> void:
	var count := int(from.distance_to(to) / 14.0)

	for i in count:
		var at := from.lerp(to, (i + 0.5) / count)
		_raster_plate(Rect2(at - Vector2(5, 3), Vector2(10, 6)), CHAMPAGNE_DARK, false)
		_set_texel(at + Vector2(-2, -1), CHAMPAGNE)


func _draw_leaf(points: PackedVector2Array, specimen: Rect2, seed_offset: int) -> void:
	var frame := _raster(points, CHAMPAGNE)
	var inner := PackedVector2Array()
	var middle := Vector2.ZERO

	for point in points:
		middle += point

	middle /= points.size()

	for point in points:
		inner.append(point + (middle - point).normalized() * 9.0)

	var glass := _raster(inner, GLASS)
	_draw_specimen_in(glass, specimen, seed_offset)
	_glints(glass, specimen.position - Vector2(20, 20), 0.6)

	# Gilt rules along the leaf, like the lines on a page's edge
	_paint(frame, func(at: Vector2, current: Color) -> Color:
		if glass.mask.has(_to_texel(at)):
			return current

		return CHAMPAGNE_DARK if posmod(floori(at.x / TEXEL), 3) == 0 else current)

	# Gilt corners, like a binding
	for point in points:
		_raster(_circle(point + (middle - point).normalized() * 3.0, 4.0, 8), CHAMPAGNE_DARK)

	_shade(frame)


# --- Shared parts


# The stasis bay as a glass case: a stepped champagne frame (deco corners), tinted glass, a wreck
# section behind it.
func _draw_vitrine(rect: Rect2, seed_offset: int) -> void:
	var step := 6.0
	var frame := _raster(PackedVector2Array([
		rect.position + Vector2(step, 0), Vector2(rect.end.x - step, rect.position.y),
		Vector2(rect.end.x - step, rect.position.y + step), Vector2(rect.end.x, rect.position.y + step),
		Vector2(rect.end.x, rect.end.y - step), Vector2(rect.end.x - step, rect.end.y - step),
		Vector2(rect.end.x - step, rect.end.y), rect.position + Vector2(step, rect.size.y),
		Vector2(rect.position.x + step, rect.end.y - step), Vector2(rect.position.x, rect.end.y - step),
		rect.position + Vector2(0, step), rect.position + Vector2(step, step),
	]), CHAMPAGNE)
	_shade(frame)
	var inner := rect.grow(-8.0)
	var glass := _raster(PackedVector2Array([
		inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y),
	]), GLASS)
	_draw_specimen_in(glass, Rect2(inner.position + Vector2(10, 6), Vector2(inner.size.x * 0.62, inner.size.y - 12)), seed_offset)
	_glints(glass, inner.position, 1.0)

	# Mullions: the case is three panes
	for t: float in [0.34, 0.67]:
		var x := snappedf(lerpf(inner.position.x, inner.end.x, t), TEXEL)
		_fill(Rect2(x - TEXEL, inner.position.y, TEXEL, inner.size.y), CHAMPAGNE)
		_fill(Rect2(x, inner.position.y, TEXEL, inner.size.y), CHAMPAGNE_DARK)

	# A rose jewel in each stepped corner, a small plate with the maker's mark on the rail
	for corner: Vector2 in [rect.position + Vector2(4, 4), Vector2(rect.end.x - 4, rect.position.y + 4), rect.end - Vector2(4, 4), Vector2(rect.position.x + 4, rect.end.y - 4)]:
		_set_texel(corner, ROSE)

	_fill(Rect2(rect.get_center().x - 6, rect.end.y - 6, 12, TEXEL * 2.0), PLUM)
	_set_texel(Vector2(rect.get_center().x, rect.end.y - 5), IVORY)


# A wreck section seen through the glass: Bucket plating around a room, one edge torn.
func _draw_specimen_in(glass: TexelShape, rect: Rect2, seed_offset: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 40 + seed_offset
	var room := rect.grow(-rect.size.y * 0.22)
	room.size.x *= 0.6

	for texel in glass.mask:
		if glass.border.has(texel):
			continue

		var at := _get_center(texel)

		if not rect.has_point(at):
			continue

		# The torn edge: a ragged right side
		var tear := rect.end.x - 6.0 - absf(sin(at.y * 0.35 + seed_offset)) * 10.0 - rng.randf() * 4.0

		if at.x > tear:
			continue

		var color := WRECK_PLATE

		if absf(at.x - rect.position.x) < TEXEL or absf(at.y - rect.position.y) < TEXEL or absf(at.y - rect.end.y) < TEXEL * 1.5:
			color = outline_color
		elif room.has_point(at):
			color = WRECK_ROOM.darkened(0.3) if room.grow(-TEXEL * 2.0).has_point(at) else WRECK_ROOM
		elif rng.randf() < 0.07:
			color = WRECK_RUST
		elif posmod(floori((at.x - rect.position.x) / 12.0), 3) == 0 and absf(posmod(at.x - rect.position.x, 12.0)) < TEXEL:
			color = WRECK_DARK

		_canvas[texel] = color.lerp(GLASS, GLASS_TINT)


# Diagonal glints across a glass shape, starting from `from`.
func _glints(glass: TexelShape, from: Vector2, strength: float) -> void:
	for texel in glass.mask:
		if glass.border.has(texel):
			continue

		var at := _get_center(texel) - from
		var band := posmod(at.x + at.y, 70.0)

		if band < TEXEL * 1.5 or band > 8.0 and band < 8.0 + TEXEL:
			_canvas[texel] = _canvas[texel].lerp(GLINT, 0.55 * strength)


# The core reader: a round champagne pivot, a two-line arm, a headshell with a rose stylus.
func _draw_tonearm(pivot: Vector2, tip: Vector2) -> void:
	var along := (tip - pivot).normalized()
	var side := along.orthogonal()
	_raster(PackedVector2Array([
		pivot + side * 3.0, tip + side * 2.0, tip - side * 2.0, pivot - side * 3.0,
	]), CHAMPAGNE)
	_line(pivot, tip, CHAMPAGNE_DARK)
	# Counterweight behind the pivot
	_raster(_circle(pivot - along * 12.0, 5.0, 12), CHAMPAGNE_DARK)
	_raster(_circle(pivot, 8.0, 16), CHAMPAGNE)
	_raster(_circle(pivot, 4.0, 10), PLUM)
	_set_texel(pivot, ROSE)
	# Headshell: a small angled plate, the stylus at its tip
	var head := tip + along * 4.0
	_raster(PackedVector2Array([
		tip - side * 4.0, head - side * 4.0 + along * 4.0, head + side * 3.0 + along * 4.0, tip + side * 4.0,
	]), CHAMPAGNE)
	_set_texel(head + along * 6.0, ROSE)
	_set_texel(head + along * 6.0 + side * TEXEL, ROSE.darkened(0.2))


func _draw_mounts(points: Array[Vector2]) -> void:
	for point in points:
		_raster_plate(Rect2(point - Vector2(6, 4), Vector2(12, 8)), PLUM, false)


# Lacquer: lighter toward the top edge, darker toward the bottom, a champagne pinstripe inside
# each long edge. Replaces _shade on the hull bodies.
func _lacquer(shape: TexelShape) -> void:
	var top := 1 << 20
	var bottom := -(1 << 20)

	for texel in shape.mask:
		top = mini(top, texel.y)
		bottom = maxi(bottom, texel.y)

	for texel in shape.mask:
		if shape.border.has(texel):
			continue

		var t := float(texel.y - top) / maxf(bottom - top, 1)
		var color: Color = _canvas[texel]
		color = color.lightened(0.14 * (1.0 - t)) if t < 0.5 else color.darkened(0.3 * (t - 0.5))

		if shape.border.has(texel + Vector2i.UP * 2) and not shape.border.has(texel + Vector2i.UP):
			color = CHAMPAGNE
		elif shape.border.has(texel + Vector2i.DOWN * 2) and not shape.border.has(texel + Vector2i.DOWN):
			color = CHAMPAGNE_DARK
		elif shape.border.has(texel + Vector2i.UP):
			color = color.lightened(0.25)

		_canvas[texel] = color


# A row of louvres: dark slots with a light lip.
func _vents(at: Vector2, count: int) -> void:
	for i in count:
		var x := at.x + i * TEXEL * 3.0
		_fill(Rect2(x, at.y, TEXEL * 2.0, TEXEL), LACQUER_DARK.darkened(0.4))
		_fill(Rect2(x, at.y + TEXEL, TEXEL * 2.0, TEXEL), LACQUER.lightened(0.2))


func _seams(shape: TexelShape, xs: Array[float]) -> void:
	_paint(shape, func(at: Vector2, current: Color) -> Color:
		for x in xs:
			if absf(at.x - x) < TEXEL * 0.5:
				return CHAMPAGNE_DARK

		return current)


func _lights(port: Vector2, starboard: Vector2) -> void:
	_set_texel(port, Color(0.95, 0.25, 0.2))
	_set_texel(starboard, Color(0.3, 0.9, 0.45))


# A room slot, as a dark inset with champagne corners. The real rooms draw themselves.
func _draw_room(rect: Rect2, color: Color) -> void:
	_raster_plate(rect, color.darkened(0.25), false)
	_fill(rect.grow(-TEXEL * 2.0), color.darkened(0.45))

	for corner: Vector2 in [rect.position, Vector2(rect.end.x - TEXEL, rect.position.y), Vector2(rect.position.x, rect.end.y - TEXEL), rect.end - Vector2.ONE * TEXEL]:
		_set_texel(corner + (rect.get_center() - corner).sign() * TEXEL, CHAMPAGNE_DARK)


# The hold: dark, framed in champagne.
func _draw_mouth(rect: Rect2) -> void:
	_fill(rect.grow(TEXEL * 2.0), outline_color)
	_fill(rect.grow(TEXEL), CHAMPAGNE)
	_fill(rect, engine_inside_color)


# A glass bead in a champagne ring: the cockpit.
func _draw_bead(center: Vector2, radius: float) -> void:
	_raster(_circle(center, radius + 2.0), CHAMPAGNE)
	_raster(_circle(center, radius), glass_dark_color)
	_fill(Rect2(center + Vector2(-radius * 0.5, -radius * 0.55), Vector2(radius * 0.7, TEXEL)), glass_color)
	_set_texel(center + Vector2(-radius * 0.45, -radius * 0.2), glass_color)


# --- Geometry


func _set_texel(point: Vector2, color: Color) -> void:
	_canvas[_to_texel(point)] = color


func _line(a: Vector2, b: Vector2, color: Color) -> void:
	var steps := maxi(ceili(a.distance_to(b) / (TEXEL * 0.5)), 1)

	for i in steps + 1:
		_canvas[_to_texel(a.lerp(b, float(i) / steps))] = color


func _circle(center: Vector2, radius: float, steps: int = 40) -> PackedVector2Array:
	var out := PackedVector2Array()

	for i in steps:
		out.append(center + Vector2.RIGHT.rotated(TAU * i / steps + PI / steps) * radius)

	return out


# Catmull-Rom through the points, `steps` points per segment.
func _smooth(points: PackedVector2Array, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()

	for i in points.size() - 1:
		var before := points[maxi(i - 1, 0)]
		var after := points[mini(i + 2, points.size() - 1)]

		for s in steps:
			out.append(points[i].cubic_interpolate(points[i + 1], before, after, float(s) / steps))

	out.append(points[points.size() - 1])
	return out
