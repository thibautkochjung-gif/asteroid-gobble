@tool
class_name CuratorHull
extends TexelHullArt

# Draws the Halcyon Curator, the salvage ship ("D1 · Head", 9 Dec 2026). A book, seen from above:
# - The spine: violet lacquer, gilt cords across it, a plum inlay along it, three room slots. A
#   stepped gilt cap at the stern, radiator combs on its flanks, a mast with a rose beacon.
# - Two glass leaves open from the spine, the port one larger: the vitrines. Each holds a built-in
#   specimen room (RoomSlot.vitrine) that draws what it keeps under the glass. This script draws
#   the gilt frame around each leaf, the glass outside the room, and the hinges along its root.
# - The head: broad, with the mouth in a stepped gilt frame, a sunburst engraved on each cheek,
#   floodlights at the mouth's front corners. The cockpit's glass bead sits where the spine meets it.
# - A rose ribbon, like a book's bookmark, trails from under the starboard leaf.
# The core reader (CoreReader, a soft point) draws its own tonearm. The rooms draw themselves on
# top. No grime: Halcyon ships leave the yard clean and the owners keep them that way.
# Visuals only, like every HullArt: the collision shapes are set by hand in the scene.

const CHAMPAGNE := Color("e3cf9f")
const CHAMPAGNE_DARK := Color("9c8a63")
const IVORY := Color("f5ecd6")
const ROSE := Color("e9a07c")
const PLUM := Color("4a3560")
const LACQUER := Color("3a2550")
const LACQUER_DARK := Color("2b1b3b")
const GLASS := Color("1c1628")
const GLINT := Color("6d5a8c")

@export var hardpoints: Node2D # Each hardpoint gets a mount plate
@export var main_engines: Array[Node2D] = [] # Each one gets a bell from the stern
@export var engine_half_widths: PackedVector2Array = PackedVector2Array([Vector2(7, 11), Vector2(4, 6)]) # Per main engine: (at the hull, at the exit)
@export var engine_mount_x: float = -166.0

@export_group("Outline")
@export var spine_points: PackedVector2Array = PackedVector2Array([
	Vector2(-172, -14), Vector2(-160, -22), Vector2(40, -22), Vector2(40, 22),
	Vector2(-160, 22), Vector2(-172, 14),
])
@export var head_points: PackedVector2Array = PackedVector2Array([
	Vector2(34, -26), Vector2(56, -46), Vector2(130, -46), Vector2(140, -38),
	Vector2(140, 38), Vector2(130, 46), Vector2(56, 46), Vector2(34, 26),
])
@export var port_leaf_points: PackedVector2Array = PackedVector2Array([
	Vector2(-150, -14), Vector2(20, -14), Vector2(-6, -84), Vector2(-160, -84),
])
@export var starboard_leaf_points: PackedVector2Array = PackedVector2Array([
	Vector2(-136, 14), Vector2(-14, 14), Vector2(-32, 60), Vector2(-144, 60),
])
@export var leaf_frame_width: float = 9.0
@export var port_hinges: Vector4 = Vector4(-140, -20, 10, -20) # From (x, y) to (z, w)
@export var starboard_hinges: Vector4 = Vector4(-126, 20, -24, 20)

@export_group("Parts")
@export var bead_center: Vector2 = Vector2(16, 0) # The cockpit
@export var bead_radius: float = 10.0
@export var mount_length: float = 10.0 # Hardpoint mount plates, behind the hardpoint
@export var mount_half_height: float = 4.0
@export var mast_foot: Vector2 = Vector2(-160, -22)
@export var mast_tip: Vector2 = Vector2(-168, -40)
@export var ribbon_from: Vector2 = Vector2(-64, 22)
@export var ribbon_to: Vector2 = Vector2(-70, 76)

@export_group("Paint")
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
	grime_colors = []

	_draw_engines()
	_draw_ribbon() # Under the starboard leaf: only its forked tail shows past the glass
	_draw_leaf(port_leaf_points)
	_draw_leaf(starboard_leaf_points)
	_draw_hinges(Vector2(port_hinges.x, port_hinges.y), Vector2(port_hinges.z, port_hinges.w))
	_draw_hinges(Vector2(starboard_hinges.x, starboard_hinges.y), Vector2(starboard_hinges.z, starboard_hinges.w))
	_draw_spine()
	_draw_head()
	_draw_bead()
	_draw_mounts()

	_set_texel(port_leaf_points[3] + Vector2(0, -TEXEL), port_light_color)
	_set_texel(starboard_leaf_points[2] + Vector2(0, TEXEL), starboard_light_color)
	_flush()

	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return not main_engines.has(thruster)


# --- Parts


func _draw_engines() -> void:
	for i in main_engines.size():
		var engine := main_engines[i]

		if engine == null:
			continue

		var widths := engine_half_widths[mini(i, engine_half_widths.size() - 1)]
		_raster_bell_at(engine_mount_x, engine.position, widths.x, widths.y)


func _draw_ribbon() -> void:
	_line(ribbon_from, ribbon_to, ROSE)
	_line(ribbon_from + Vector2(TEXEL, 0), ribbon_to + Vector2(TEXEL * 2.0, 0), ROSE.darkened(0.25))
	_set_texel(ribbon_to + Vector2(-TEXEL, TEXEL), ROSE)
	_set_texel(ribbon_to + Vector2(TEXEL * 3.0, TEXEL), ROSE.darkened(0.25))


# A gilt frame around a pane of glass, with gilt rules along the frame and a knob in each corner.
# The vitrine room (SpecimenRoom) draws over the middle of the pane.
func _draw_leaf(points: PackedVector2Array) -> void:
	var frame := _raster(points, CHAMPAGNE)
	var middle := Vector2.ZERO

	for point in points:
		middle += point

	middle /= points.size()
	var inner := PackedVector2Array()

	for point in points:
		inner.append(point + (middle - point).normalized() * leaf_frame_width)

	var glass := _raster(inner, GLASS)
	_glints(glass)

	_paint(frame, func(at: Vector2, current: Color) -> Color:
		if glass.mask.has(_to_texel(at)):
			return current

		return CHAMPAGNE_DARK if posmod(floori(at.x / TEXEL), 3) == 0 else current)
	_shade(frame)

	for point in points:
		_raster(_circle(point + (middle - point).normalized() * 3.0, 4.0, 8), CHAMPAGNE_DARK)


# Two faint diagonal glints every so often across the glass.
func _glints(glass: TexelShape) -> void:
	for texel in glass.mask:
		if glass.border.has(texel):
			continue

		var at := _get_center(texel)
		var band := posmod(at.x + at.y, 70.0)

		if band < TEXEL * 1.5 or band > 8.0 and band < 8.0 + TEXEL:
			_canvas[texel] = _canvas[texel].lerp(GLINT, 0.33)


# Hinge knuckles along a leaf's root: gilt cylinders, a dark gap between each.
func _draw_hinges(from: Vector2, to: Vector2) -> void:
	var count := maxi(int(from.distance_to(to) / 14.0), 1)

	for i in count:
		var at := from.lerp(to, (i + 0.5) / count)
		_raster_plate(Rect2(at - Vector2(5, 3), Vector2(10, 6)), CHAMPAGNE_DARK, false)
		_set_texel(at + Vector2(-2, -1), CHAMPAGNE)


func _draw_spine() -> void:
	# Radiator combs on the flanks, behind the leaves
	var x := spine_points[0].x + 8.0

	while x < spine_points[1].x + 10.0:
		_fill(Rect2(x, spine_points[1].y - 4.0, TEXEL, 8), CHAMPAGNE_DARK)
		_fill(Rect2(x, -spine_points[1].y - 4.0, TEXEL, 8), CHAMPAGNE_DARK)
		x += TEXEL * 2.0

	var spine := _raster(spine_points, LACQUER)
	_paint(spine, func(at: Vector2, current: Color) -> Color:
		# Raised cords across the spine, like on a book's back, and a plum inlay along it
		if posmod(floori(at.x / TEXEL), 20) == 0:
			return CHAMPAGNE_DARK

		if absf(at.y) < TEXEL:
			return PLUM

		return current)
	_lacquer(spine)

	# Stern cap: stepped, like the foot of a deco column
	var stern := spine_points[0].x
	_raster_plate(Rect2(stern - 6.0, -12, 10, 24), CHAMPAGNE_DARK, false)
	_raster_plate(Rect2(stern, -16, 8, 32), CHAMPAGNE, false)

	# Portholes between the cords, a mast with a rose beacon
	for slot in _get_slots():
		if slot.vitrine:
			continue

		_set_texel(Vector2(slot.position.x - 2.0, spine_points[1].y + TEXEL), IVORY)

	_line(mast_foot, mast_tip, CHAMPAGNE_DARK)
	_set_texel(mast_tip + Vector2(0, -TEXEL), ROSE)


# The head: lacquer with a sunburst on each cheek, the mouth in a stepped gilt frame, open at the front.
func _draw_head() -> void:
	var head := _raster(head_points, LACQUER)
	var mouth := _get_hold_rect()
	var top := head_points[1]
	_sunburst(head, top + Vector2(4, 0), mouth)
	_sunburst(head, Vector2(top.x + 4.0, -top.y), mouth)
	_lacquer(head)

	if mouth.has_area():
		_fill(mouth.grow(TEXEL * 4.0), outline_color)
		_fill(mouth.grow(TEXEL * 3.0), CHAMPAGNE_DARK)
		_fill(mouth.grow(TEXEL * 2.0), CHAMPAGNE)
		_fill(mouth.grow(TEXEL), outline_color)
		_fill(mouth, engine_inside_color)
		_fill(Rect2(mouth.end.x - TEXEL * 4.0, mouth.position.y - TEXEL * 4.0, TEXEL * 6.0, mouth.size.y + TEXEL * 8.0), engine_inside_color) # Open at the front
		var rib_x := mouth.position.x + TEXEL * 3.0

		while rib_x < mouth.end.x - TEXEL * 3.0:
			_fill(Rect2(rib_x, mouth.position.y + TEXEL, TEXEL, mouth.size.y - TEXEL * 2.0), engine_inside_color.lightened(0.08))
			rib_x += TEXEL * 6.0

		# Floodlights at the mouth's front corners
		for y: float in [mouth.position.y - 6.0, mouth.end.y + 6.0]:
			_raster(_circle(Vector2(mouth.end.x - 2.0, y), 3.0, 8), IVORY)

	_vents(Vector2(head_points[0].x + 10.0, top.y + 8.0), 3)
	_vents(Vector2(head_points[0].x + 10.0, -top.y - 10.0), 3)


# Rays engraved from `from` across a shape, outside `keep_out`.
func _sunburst(shape: TexelShape, from: Vector2, keep_out: Rect2) -> void:
	_paint(shape, func(at: Vector2, current: Color) -> Color:
		if keep_out.grow(TEXEL * 5.0).has_point(at):
			return current

		var ray := absf(fposmod((at - from).angle() * 12.0 / PI, 1.0) - 0.5)

		if ray < 0.08 and at.distance_to(from) > 8.0:
			return LACQUER.lightened(0.18)

		return current)


# The cockpit: a glass bead in a gilt ring, a gilt collar where the spine meets the head.
func _draw_bead() -> void:
	_line(bead_center + Vector2(-12, -14), bead_center + Vector2(12, -14), CHAMPAGNE_DARK)
	_line(bead_center + Vector2(-12, 14), bead_center + Vector2(12, 14), CHAMPAGNE_DARK)
	_raster(_circle(bead_center, bead_radius + 2.0), CHAMPAGNE)
	_raster(_circle(bead_center, bead_radius), glass_dark_color)
	_fill(Rect2(bead_center + Vector2(-bead_radius * 0.5, -bead_radius * 0.55), Vector2(bead_radius * 0.7, TEXEL)), glass_color)
	_set_texel(bead_center + Vector2(-bead_radius * 0.45, -bead_radius * 0.2), glass_color)


# A plate under every hardpoint, with a gilt pinstripe.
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


# Lacquer: lighter toward the top edge, darker toward the bottom, a gilt pinstripe inside each
# long edge. Replaces _shade.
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
