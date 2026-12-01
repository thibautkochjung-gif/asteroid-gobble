@tool
extends TexelHullArt

# MOCKUP. Three hull proposals for the Halcyon Lyre, the drone ship (~300 px). Drawn on the texel
# grid like the real hulls, nose toward +x. Not used by the game: lyre_capture.tscn renders them.
# - A · Lyre: a stern pod and two curling horns. The cutter pairs dock across the horns, one drone
#   on each, a dim string between them.
# - B · Bezel: a slim spine carrying a pocket watch. The cutters sit on the bezel like jewels, the
#   precision scanner is the crown.
# - C · Orchid: a dark seed pod. The drones nest in three petals on one side, the scanner sits at
#   the end of a long stamen on the other.
# The rooms are stand-in insets (real rooms draw themselves). drones_out leaves one cutter pair and
# one fetcher off their docks, for the shots where they're at work.

enum Variant { LYRE, BEZEL, ORCHID }

const CHAMPAGNE := Color("e3cf9f")
const CHAMPAGNE_DARK := Color("9c8a63")
const IVORY := Color("f5ecd6")
const ROSE := Color("e9a07c")
const PLUM := Color("4a3560")
const STRING_COLOR := Color(0.89, 0.81, 0.62, 0.45)

@export var variant: Variant = Variant.LYRE:
	set(value):
		variant = value
		queue_redraw()
@export var drones_out: bool = false:
	set(value):
		drones_out = value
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
		Variant.LYRE:
			_draw_lyre()
		Variant.BEZEL:
			_draw_bezel()
		Variant.ORCHID:
			_draw_orchid()

	_flush()

	for rcs in _rcs:
		var out: Vector2 = rcs["out"]
		draw_set_transform(rcs["at"], (-out).angle())
		_draw_rcs_box(Vector2(8.0, 8.0), Color(0.23, 0.17, 0.31), CHAMPAGNE)

	draw_set_transform(Vector2.ZERO)


# --- A · Lyre


func _draw_lyre() -> void:
	var body_color := Color("3a2550")
	var horn_color := Color("2b1b3b")

	var port_line := _smooth(PackedVector2Array([
		Vector2(-64, -20), Vector2(-24, -40), Vector2(30, -52), Vector2(80, -54),
		Vector2(120, -48), Vector2(142, -36), Vector2(146, -24), Vector2(138, -17),
	]), 6)
	var starboard_line := _smooth(PackedVector2Array([
		Vector2(-64, 20), Vector2(-20, 36), Vector2(30, 42), Vector2(72, 40),
		Vector2(100, 32), Vector2(106, 22), Vector2(99, 16),
	]), 6)
	_draw_horn(port_line, 11.0, 5.0, horn_color, 1.0)
	_draw_horn(starboard_line, 10.0, 4.5, horn_color, -1.0)

	_raster_bell_at(-146.0, Vector2(-164, -4), 6.0, 10.0)
	_raster_bell_at(-146.0, Vector2(-157, 12), 3.0, 4.5)

	var body := _raster(_smooth(PackedVector2Array([
		Vector2(-150, -14), Vector2(-136, -27), Vector2(-108, -33), Vector2(-70, -31),
		Vector2(-46, -23), Vector2(-37, -10), Vector2(-37, 14), Vector2(-50, 26),
		Vector2(-92, 30), Vector2(-132, 24), Vector2(-150, 12), Vector2(-150, -14),
	]), 4), body_color)
	_paint(body, func(at: Vector2, current: Color) -> Color:
		if absf(at.x + 90.0) < TEXEL * 0.5 or absf(at.x + 132.0) < TEXEL * 0.5:
			return CHAMPAGNE_DARK

		return current)
	_shade(body)
	_line(Vector2(-132, -26), Vector2(-74, -29), CHAMPAGNE)

	_draw_room(Rect2(-130, -22, 36, 19), body_color)
	_draw_room(Rect2(-130, 3, 36, 19), body_color)
	_draw_room(Rect2(-88, -22, 34, 44), body_color)
	_draw_mouth(Rect2(-50, -9, 12, 18))

	# The cockpit: a glass bead at the root of the long horn
	_draw_bead(Vector2(-30, -37), 10.0)

	# The precision scanner: a lens in the curl of the long horn
	_draw_lens(Vector2(132, -30), 5.0)

	# Cutter pairs, docked across the horns, a dim string between each pair
	var pairs: Array[Array] = [
		[Vector2(36, -42), Vector2(36, 32)],
		[Vector2(84, -45), Vector2(84, 30)],
	]
	_draw_pairs(pairs)

	# Fetchers in cradles on the pod's back
	_draw_fetcher(Vector2(-112, -34), true)

	if not drones_out:
		_draw_fetcher(Vector2(-84, -33), true)

	_set_texel(Vector2(146, -40), Color(0.95, 0.25, 0.2))
	_set_texel(Vector2(104, 34), Color(0.3, 0.9, 0.45))
	_rcs.append({ "at": Vector2(-140, -26), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-136, 24), "out": Vector2.DOWN })
	_rcs.append({ "at": Vector2(118, -50), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(90, 34), "out": Vector2.DOWN })


# A horn: tapering, a champagne pinstripe along its outer edge. side: 1 if the outer edge is the
# normal's side (port), -1 if not.
func _draw_horn(line: PackedVector2Array, half_from: float, half_to: float, color: Color, side: float) -> void:
	var shape := _raster(_band(line, half_from, half_to), color)
	_shade(shape)
	var previous := Vector2.INF

	for i in line.size():
		var t := float(i) / (line.size() - 1)
		var half := lerpf(half_from, half_to, t)
		var point := line[i] + _normal_at(line, i) * side * maxf(half - TEXEL * 1.5, 0.0)

		if previous != Vector2.INF:
			_line(previous, point, CHAMPAGNE)

		previous = point

	# Champagne collars across the horn, like the fittings on an instrument's arm
	for t: float in [0.22, 0.5, 0.74]:
		var i := int(t * (line.size() - 1))
		var half := lerpf(half_from, half_to, t) - TEXEL
		var normal := _normal_at(line, i)
		_line(line[i] - normal * half, line[i] + normal * half, CHAMPAGNE_DARK)
		_line(line[i + 1] - normal * half, line[i + 1] + normal * half, CHAMPAGNE)


# --- B · Bezel


func _draw_bezel() -> void:
	var spine_color := Color("33204a")
	var dial_color := Color("c9bdd6")
	var center := Vector2(-6, -44)
	var radius := 48.0

	_raster_bell_at(-146.0, Vector2(-163, 8), 6.0, 10.0)
	_raster_bell_at(-52.0, Vector2(-63, -50), 3.0, 4.5)

	var spine := _raster(PackedVector2Array([
		Vector2(-150, 2), Vector2(-142, -6), Vector2(118, -6), Vector2(150, 2),
		Vector2(150, 16), Vector2(118, 22), Vector2(-142, 22), Vector2(-150, 14),
	]), spine_color)
	_paint(spine, func(at: Vector2, current: Color) -> Color:
		for seam: float in [-100.0, 52.0, 96.0]:
			if absf(at.x - seam) < TEXEL * 0.5:
				return CHAMPAGNE_DARK

		return current)
	_shade(spine)
	_line(Vector2(-140, 17), Vector2(116, 17), CHAMPAGNE)

	_draw_room(Rect2(-138, -2, 34, 18), spine_color)
	_draw_room(Rect2(-98, -2, 36, 18), spine_color)
	_draw_room(Rect2(56, -2, 36, 18), spine_color)
	_draw_mouth(Rect2(134, 2, 14, 12))

	# The cockpit: a blister on the spine, behind the mouth
	var blister := _raster(PackedVector2Array([
		Vector2(98, -6), Vector2(104, -15), Vector2(122, -15), Vector2(128, -6),
	]), spine_color)
	_shade(blister)
	_raster(PackedVector2Array([Vector2(106, -7), Vector2(108, -13), Vector2(120, -13), Vector2(124, -7)]), glass_dark_color)
	_fill(Rect2(118, -12, TEXEL, 4), glass_color)

	# The crown: knurled, the precision scanner's lens at its tip
	_raster_plate(Rect2(center.x + radius, center.y - 6, 12, 12), CHAMPAGNE_DARK, false)
	var y := center.y - 4.0

	while y < center.y + 4.0:
		_fill(Rect2(center.x + radius + 2, y, 8, TEXEL), CHAMPAGNE)
		y += TEXEL * 2.0

	_draw_lens(Vector2(center.x + radius + 16, center.y), 4.0)

	# Lugs: the case is held on the spine by two champagne struts, like a watch on its strap
	for side: float in [-1.0, 1.0]:
		var foot := center + Vector2(side * 30.0, radius - 4.0)
		_raster(PackedVector2Array([foot + Vector2(-4, -4), foot + Vector2(4, -4), foot + Vector2(3 + side * 4.0, 12), foot + Vector2(-3 + side * 4.0, 12)]), CHAMPAGNE_DARK)

	# The case: a knurled champagne bezel around a pearl dial
	var case_shape := _raster(_circle(center, radius + 3.0), CHAMPAGNE)
	_paint(case_shape, func(at: Vector2, current: Color) -> Color:
		var angle := (at - center).angle()

		if posmod(roundi(angle * 40.0), 2) == 0:
			return CHAMPAGNE_DARK

		return current)

	var dial := _raster(_circle(center, radius - 2.0), dial_color)
	_paint(dial, func(at: Vector2, current: Color) -> Color:
		var offset := at - center
		var ring := floori(offset.length() / 4.0)
		var ray := floori((offset.angle() + PI) / (PI / 12.0))

		if (ring + ray) % 2 == 0:
			return dial_color.darkened(0.07)

		return current)

	# Hour marks, the four quarters longer, in violet
	for hour in 12:
		var direction := Vector2.RIGHT.rotated(hour * TAU / 12.0)
		var length := 8.0 if hour % 3 == 0 else 4.0
		_line(center + direction * (radius - 4.0 - length), center + direction * (radius - 4.0), PLUM)

	# Hands, and the jewel they turn on
	_line(center, center + Vector2.RIGHT.rotated(deg_to_rad(-150)) * 22.0, spine_color)
	_line(center, center + Vector2.RIGHT.rotated(deg_to_rad(-40)) * 34.0, spine_color)
	_raster(_circle(center, 4.0), CHAMPAGNE)
	_set_texel(center, ROSE)

	# Four cutters on the bezel (two pairs), facing out
	var angles: Array[float] = [-150.0, -110.0, -70.0, -30.0]

	for i in angles.size():
		if drones_out and i < 2:
			continue

		var direction := Vector2.RIGHT.rotated(deg_to_rad(angles[i]))
		_draw_cutter(center + direction * (radius + 11.0), direction)

	# Fetchers hang under the spine
	_draw_fetcher(Vector2(-70, 29), false)

	if not drones_out:
		_draw_fetcher(Vector2(-40, 29), false)

	_set_texel(Vector2(-6, -98), Color(0.95, 0.25, 0.2))
	_set_texel(Vector2(140, 20), Color(0.3, 0.9, 0.45))
	_rcs.append({ "at": Vector2(140, -3), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(132, 22), "out": Vector2.DOWN })
	_rcs.append({ "at": Vector2(-134, -6), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-134, 22), "out": Vector2.DOWN })


# --- C · Orchid


func _draw_orchid() -> void:
	var pod_color := Color("2a1530")
	var petal_color := Color("a8644f")

	_raster_bell_at(-146.0, Vector2(-164, -2), 7.0, 11.0)
	_raster_bell_at(-140.0, Vector2(-152, 18), 3.0, 4.5)

	# Petals first, the pod covers their roots
	var petals: Array[Dictionary] = [
		{ "from": Vector2(40, 16), "to": Vector2(-30, 82), "width": 16.0, "kind": "cutters" },
		{ "from": Vector2(-10, 26), "to": Vector2(-92, 92), "width": 17.0, "kind": "cutters" },
		{ "from": Vector2(-62, 28), "to": Vector2(-142, 70), "width": 15.0, "kind": "fetchers" },
	]
	var petal_index := 0

	for petal in petals:
		var from: Vector2 = petal["from"]
		var to: Vector2 = petal["to"]
		var bend := (to - from).orthogonal().normalized() * -10.0
		var line := _smooth(PackedVector2Array([from, (from + to) * 0.5 + bend, to]), 10)
		var shape := _raster(_leaf(line, petal["width"]), petal_color)
		_paint(shape, func(at: Vector2, current: Color) -> Color:
			var row := floori(at.distance_to(from) / 6.0)
			return current.darkened(0.12) if row % 2 == 0 else current)
		_shade(shape)

		for i in line.size() - 1:
			_line(line[i], line[i + 1], ROSE.lightened(0.15))

		var away := drones_out and petal_index == 0

		if petal["kind"] == "cutters":
			if not away:
				_draw_cutter(_along(line, 0.42), line[line.size() - 1] - line[0])
				_draw_cutter(_along(line, 0.74), line[0] - line[line.size() - 1])
		else:
			_draw_fetcher(_along(line, 0.45), false)

			if not drones_out:
				_draw_fetcher(_along(line, 0.75), false)

		petal_index += 1

	# The stamen, out to port: a thin rod with beads, the precision scanner at its tip
	var stamen := _smooth(PackedVector2Array([Vector2(40, -16), Vector2(96, -40), Vector2(146, -46)]), 10)

	for i in stamen.size() - 1:
		_line(stamen[i] + Vector2(0, TEXEL), stamen[i + 1] + Vector2(0, TEXEL), outline_color)

	for i in stamen.size() - 1:
		_line(stamen[i], stamen[i + 1], CHAMPAGNE)

	for t: float in [0.3, 0.55, 0.78]:
		var bead := _along(stamen, t)
		_raster(_circle(bead, 4.5, 8), ROSE)
		_set_texel(bead, IVORY)

	_draw_lens(stamen[stamen.size() - 1] + Vector2(4, 0), 6.0)

	var pod := _raster(_smooth(PackedVector2Array([
		Vector2(-150, -4), Vector2(-136, -20), Vector2(-100, -28), Vector2(-40, -32),
		Vector2(20, -28), Vector2(70, -18), Vector2(102, -8), Vector2(114, -3),
		Vector2(114, 5), Vector2(100, 12), Vector2(60, 24), Vector2(0, 32),
		Vector2(-60, 34), Vector2(-112, 30), Vector2(-142, 20), Vector2(-150, 8), Vector2(-150, -4),
	]), 4), pod_color)
	_paint(pod, func(at: Vector2, current: Color) -> Color:
		for seam: float in [-136.0, -96.0, -54.0, -14.0]:
			if absf(at.x - seam) < TEXEL * 0.5:
				return petal_color.darkened(0.2)

		return current)
	_shade(pod)
	_line(Vector2(-120, -24), Vector2(10, -28), ROSE)

	_draw_room(Rect2(-132, -16, 30, 32), pod_color)
	_draw_room(Rect2(-94, -22, 36, 46), pod_color)
	_draw_room(Rect2(-50, -22, 36, 46), pod_color)
	_draw_mouth(Rect2(98, -3, 12, 8))

	# The cockpit: a teardrop canopy toward the nose
	_raster(PackedVector2Array([
		Vector2(30, -14), Vector2(46, -22), Vector2(70, -16), Vector2(86, -6), Vector2(66, -4), Vector2(36, -6),
	]), glass_dark_color)
	_line(Vector2(46, -18), Vector2(68, -14), glass_color)

	_set_texel(Vector2(148, -50), Color(0.95, 0.25, 0.2))
	_set_texel(Vector2(-92, 90), Color(0.3, 0.9, 0.45))
	_rcs.append({ "at": Vector2(100, -8), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(92, 16), "out": Vector2.DOWN })
	_rcs.append({ "at": Vector2(-136, -24), "out": Vector2.UP })
	_rcs.append({ "at": Vector2(-128, 26), "out": Vector2.DOWN })


# --- Shared parts


func _draw_pairs(pairs: Array[Array]) -> void:
	for i in pairs.size():
		if drones_out and i == 0:
			continue

		var a: Vector2 = pairs[i][0]
		var b: Vector2 = pairs[i][1]
		_line(a, b, STRING_COLOR, 3)
		_draw_cutter(a, b - a)
		_draw_cutter(b, a - b)


# A cutter drone: a champagne spindle, a plum core, its emitter (rose) toward `facing`.
func _draw_cutter(at: Vector2, facing: Vector2) -> void:
	var forward := facing.normalized()
	var side := forward.orthogonal()
	var shape := _raster(PackedVector2Array([
		at - forward * 9.0, at - forward * 4.0 + side * 5.0, at + forward * 5.0 + side * 5.0,
		at + forward * 9.0, at + forward * 5.0 - side * 5.0, at - forward * 4.0 - side * 5.0,
	]), CHAMPAGNE)
	_shade(shape)
	_set_texel(at - forward * 2.0, PLUM)
	_set_texel(at - forward * 2.0 + side * TEXEL, PLUM)
	_set_texel(at + forward * 6.0, ROSE)


# A fetcher drone: a small plum octagon, a champagne eye, two dark claws.
func _draw_fetcher(at: Vector2, claws_up: bool) -> void:
	var shape := _raster(_circle(at, 7.0, 8), PLUM.lightened(0.15))
	_shade(shape)
	_fill(Rect2(at - Vector2.ONE * TEXEL, Vector2.ONE * TEXEL * 2.0), CHAMPAGNE)
	var claw_y := -8.0 if claws_up else 8.0
	_fill(Rect2(at + Vector2(-5, claw_y - 1), Vector2(TEXEL, TEXEL * 1.5)), outline_color)
	_fill(Rect2(at + Vector2(3, claw_y - 1), Vector2(TEXEL, TEXEL * 1.5)), outline_color)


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


# A glass bead in a champagne ring.
func _draw_bead(center: Vector2, radius: float) -> void:
	_raster(_circle(center, radius + 2.0), CHAMPAGNE)
	_raster(_circle(center, radius), glass_dark_color)
	_fill(Rect2(center + Vector2(-radius * 0.5, -radius * 0.55), Vector2(radius * 0.7, TEXEL)), glass_color)
	_set_texel(center + Vector2(-radius * 0.45, -radius * 0.2), glass_color)


# The precision scanner's lens: a champagne ring, a rose crystal, an ivory glint.
func _draw_lens(center: Vector2, radius: float) -> void:
	_raster(_circle(center, radius + 2.0), CHAMPAGNE)
	_raster(_circle(center, radius), PLUM)
	_fill(Rect2(center - Vector2.ONE * TEXEL, Vector2.ONE * TEXEL * 2.0), ROSE)
	_set_texel(center + Vector2(-TEXEL, -TEXEL * 1.5), IVORY)


# --- Geometry


func _set_texel(point: Vector2, color: Color) -> void:
	_canvas[_to_texel(point)] = color


# Texels from a to b. dash > 0: dash lit texels, then dash gaps.
func _line(a: Vector2, b: Vector2, color: Color, dash: int = 0) -> void:
	var steps := maxi(ceili(a.distance_to(b) / (TEXEL * 0.5)), 1)
	var last := Vector2i(1 << 20, 0)
	var count := 0

	for i in steps + 1:
		var texel := _to_texel(a.lerp(b, float(i) / steps))

		if texel == last:
			continue

		last = texel
		count += 1

		if dash > 0 and floori((count - 1) / float(dash)) % 2 == 1:
			continue

		_canvas[texel] = color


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


func _normal_at(line: PackedVector2Array, i: int) -> Vector2:
	var before := line[maxi(i - 1, 0)]
	var after := line[mini(i + 1, line.size() - 1)]
	return (after - before).normalized().orthogonal()


# A polygon around a polyline, half_from wide at its start, half_to at its end.
func _band(line: PackedVector2Array, half_from: float, half_to: float) -> PackedVector2Array:
	var left := PackedVector2Array()
	var right := PackedVector2Array()

	for i in line.size():
		var half := lerpf(half_from, half_to, float(i) / (line.size() - 1))
		left.append(line[i] + _normal_at(line, i) * half)
		right.append(line[i] - _normal_at(line, i) * half)

	right.reverse()
	left.append_array(right)
	return left


# A leaf around a polyline: narrow at both ends, `width` across at its middle.
func _leaf(line: PackedVector2Array, width: float) -> PackedVector2Array:
	var left := PackedVector2Array()
	var right := PackedVector2Array()

	for i in line.size():
		var t := float(i) / (line.size() - 1)
		var half := 2.0 + sin(pow(t, 0.8) * PI) * width * 0.5
		left.append(line[i] + _normal_at(line, i) * half)
		right.append(line[i] - _normal_at(line, i) * half)

	right.reverse()
	left.append_array(right)
	return left


# The point at share t of the polyline's length.
func _along(line: PackedVector2Array, t: float) -> Vector2:
	var total := 0.0

	for i in line.size() - 1:
		total += line[i].distance_to(line[i + 1])

	var left := total * t

	for i in line.size() - 1:
		var length := line[i].distance_to(line[i + 1])

		if left <= length:
			return line[i].lerp(line[i + 1], left / maxf(length, 0.001))

		left -= length

	return line[line.size() - 1]
