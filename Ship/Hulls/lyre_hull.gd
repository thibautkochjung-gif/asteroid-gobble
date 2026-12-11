@tool
class_name LyreHull
extends TexelHullArt

# Draws the Halcyon Lyre: a violet stern pod and two curling horns of different lengths, like the
# arms of a lyre. The cutter pairs dock across the horns (CutterRig draws the drones and the dim
# string between each pair; this script draws their cradles).
# - The pod: violet lacquer, champagne seams, the mouth at its front between the horns. A shoulder
#   on each side of the mouth holds a room; the horns grow out of the shoulders.
# - The horns: darker lacquer, a champagne pinstripe on the outer edge, champagne collars. The long
#   one (port) carries the precision scanner in its curl. The cockpit's glass bead sits on the
#   back of the pod.
# - Stern: one big bell and one small one, off the axis (the centre of mass sits between them so
#   the thrust is balanced).
# The rooms draw themselves on top (the built-in mule bay, the ore bins). No grime: Halcyon ships
# leave the yard clean and the owners keep them that way.
# Visuals only, like every HullArt: the collision shapes are set by hand in the scene.

const CHAMPAGNE := Color("e3cf9f")
const CHAMPAGNE_DARK := Color("9c8a63")
const IVORY := Color("f5ecd6")
const ROSE := Color("e9a07c")

@export var hardpoints: Node2D # Each hardpoint gets a mount plate
@export var main_engines: Array[Node2D] = [] # Each one gets a bell from the stern
@export var engine_half_widths: PackedVector2Array = PackedVector2Array([Vector2(8, 13), Vector2(4, 6)]) # Per main engine: (at the hull, at the exit)
@export var cutter_rig: Node2D # Its Marker2D children are the cutter docks: each gets a cradle

@export_group("Outline")
@export var body_points: PackedVector2Array = PackedVector2Array([
	Vector2(-212, -16), Vector2(-200, -34), Vector2(-160, -42), Vector2(-132, -46),
	Vector2(-124, -74), Vector2(-104, -88), Vector2(-62, -88), Vector2(-44, -78),
	Vector2(-40, -56), Vector2(-43, -27), Vector2(-43, 27), Vector2(-40, 56),
	Vector2(-44, 78), Vector2(-62, 88), Vector2(-104, 88), Vector2(-124, 74),
	Vector2(-132, 46), Vector2(-160, 42), Vector2(-200, 34), Vector2(-212, 16),
	Vector2(-212, -16),
])
# The horn tips curl in, but leave a gap wider than the mouth: chunks (and mules) get through.
@export var port_horn_points: PackedVector2Array = PackedVector2Array([
	Vector2(-80, -70), Vector2(-30, -84), Vector2(40, -92), Vector2(104, -90),
	Vector2(154, -78), Vector2(184, -58), Vector2(192, -40), Vector2(178, -33),
])
@export var starboard_horn_points: PackedVector2Array = PackedVector2Array([
	Vector2(-80, 70), Vector2(-30, 82), Vector2(40, 88), Vector2(98, 82),
	Vector2(134, 66), Vector2(142, 48), Vector2(128, 36),
])
@export var port_horn_width: Vector2 = Vector2(14, 6.5) # Half widths at the root and at the tip
@export var starboard_horn_width: Vector2 = Vector2(13, 6)
@export var seams_x: PackedFloat32Array = PackedFloat32Array([-178.0, -128.0])
@export var engine_mount_x: float = -206.0

@export_group("Parts")
@export var bead_center: Vector2 = Vector2(-150, -40) # The cockpit
@export var bead_radius: float = 13.0
@export var mount_length: float = 10.0 # Hardpoint mount plates, behind the hardpoint
@export var mount_half_height: float = 4.0

@export_group("Paint")
@export var body_color: Color = Color("3a2550")
@export var horn_color: Color = Color("2b1b3b")
@export var port_light_color: Color = Color(0.95, 0.25, 0.2)
@export var starboard_light_color: Color = Color(0.3, 0.9, 0.45)


func _init() -> void:
	glass_color = Color("cdb8ea")
	glass_dark_color = Color("4e3570")
	engine_color = Color("2c2338")
	engine_inside_color = Color("0d0912")
	dark_color = Color("231732")


func _draw() -> void:
	_rng.seed = grime_seed
	_canvas.clear()

	var port := _smooth(port_horn_points, 6)
	var starboard := _smooth(starboard_horn_points, 6)
	_draw_horn(port, port_horn_width, 1.0)
	_draw_horn(starboard, starboard_horn_width, -1.0)
	_draw_engines()
	_draw_body()
	_draw_mouth()
	_draw_bead()
	_draw_cradles()
	_draw_mounts()

	# Nav lights at the horn tips
	_set_texel(port[port.size() - 8], port_light_color)
	_set_texel(starboard[starboard.size() - 7], starboard_light_color)
	_flush()

	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return not main_engines.has(thruster)


# --- Parts


# A horn: tapering, a champagne pinstripe along its outer edge, three collars. side: 1 if the outer
# edge is on the normal's side (port), -1 if not.
func _draw_horn(line: PackedVector2Array, width: Vector2, side: float) -> void:
	var shape := _raster(_band(line, width.x, width.y), horn_color)
	_shade(shape)
	var previous := Vector2.INF

	for i in line.size():
		var half := lerpf(width.x, width.y, float(i) / (line.size() - 1))
		var point := line[i] + _normal_at(line, i) * side * maxf(half - TEXEL * 1.5, 0.0)

		if previous != Vector2.INF:
			_line(previous, point, CHAMPAGNE)

		previous = point

	for t: float in [0.22, 0.5, 0.74]:
		var i := int(t * (line.size() - 1))
		var half := lerpf(width.x, width.y, t) - TEXEL
		var normal := _normal_at(line, i)
		_line(line[i] - normal * half, line[i] + normal * half, CHAMPAGNE_DARK)
		_line(line[i + 1] - normal * half, line[i + 1] + normal * half, CHAMPAGNE)


func _draw_engines() -> void:
	for i in main_engines.size():
		var engine := main_engines[i]

		if engine == null:
			continue

		var widths := engine_half_widths[mini(i, engine_half_widths.size() - 1)]
		_raster_bell_at(engine_mount_x, engine.position, widths.x, widths.y)


func _draw_body() -> void:
	var shape := _raster(_smooth(body_points, 4), body_color)
	_paint(shape, _get_body_paint)
	_shade(shape)

	# Champagne pinstripe along the back of the pod
	_line(Vector2(-196, -30), Vector2(-138, -40), CHAMPAGNE)


func _get_body_paint(at: Vector2, current: Color) -> Color:
	for seam in seams_x:
		if absf(at.x - seam) < TEXEL * 0.5:
			return CHAMPAGNE_DARK

	return current


# The hold, sunk into the pod's front, framed in champagne on three sides (open toward the horns).
func _draw_mouth() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	var frame := hold.grow(TEXEL)
	_fill(frame.grow(TEXEL), outline_color)
	_fill(frame, CHAMPAGNE)
	_fill(Rect2(hold.position, Vector2(frame.end.x - hold.position.x, hold.size.y)), engine_inside_color)


# The cockpit: a glass bead in a champagne ring, on the back of the pod.
func _draw_bead() -> void:
	_raster(_circle(bead_center, bead_radius + 2.0), CHAMPAGNE)
	_raster(_circle(bead_center, bead_radius), glass_dark_color)
	_fill(Rect2(bead_center + Vector2(-bead_radius * 0.5, -bead_radius * 0.55), Vector2(bead_radius * 0.7, TEXEL)), glass_color)
	_set_texel(bead_center + Vector2(-bead_radius * 0.45, -bead_radius * 0.2), glass_color)


# A small champagne bracket under each cutter dock, so an empty dock still reads as one.
func _draw_cradles() -> void:
	if cutter_rig == null:
		return

	for child in cutter_rig.get_children():
		var dock := child as Marker2D

		if dock == null:
			continue

		var at := dock.position
		var rect := Rect2(at - Vector2(5, 3), Vector2(10, 6))
		_raster_plate(rect, CHAMPAGNE_DARK, false)
		_fill(Rect2(at - Vector2(TEXEL, TEXEL * 0.5), Vector2(TEXEL * 2.0, TEXEL)), ROSE)


# A plate under every hardpoint, with a champagne pinstripe.
func _draw_mounts() -> void:
	if hardpoints == null:
		return

	for child in hardpoints.get_children():
		var hardpoint := child as Node2D

		if hardpoint == null:
			continue

		var at := hardpoint.position
		var rect := Rect2(at.x - mount_length, at.y - mount_half_height, mount_length + TEXEL, mount_half_height * 2.0)
		_raster_plate(rect, dark_color, false)
		_fill(Rect2(rect.position.x + TEXEL, at.y - TEXEL * 0.5, rect.size.x - TEXEL * 2.0, TEXEL), CHAMPAGNE)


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
