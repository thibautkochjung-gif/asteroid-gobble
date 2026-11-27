@tool
class_name CollierHull
extends TexelHullArt

# Draws the CDS Collier: a decommissioned fleet tender turned rock hauler. Black, battered, red bands.
# - The head: much wider than the rest, almost all of it an open well deck (the hold) that swallows
#   whole rocks. Ribbed walls, a lamp in each corner, an amber gantry crane across the back, hazard
#   stripes by the mouth, an old "HE" stencil struck out with "ORE" sprayed next to it.
#   The bow ramp is the hangar's door (Hangar, door_style RAMP, draws it).
# - The mid-body: a thick armoured box with the rooms, a pipe run between them, the caged bridge
#   hanging off the port edge with a whip antenna, the IFF mast and the haul tallies.
# - The stern block: four main engines, heat-stained plating, access hatches, vents, the IFF
#   recognition panel, and the tow hook.
# The rooms draw themselves on top. Visuals only, like every HullArt: the collision shapes are set by
# hand in the scene.

const STENCIL := {
	"C": ["111", "100", "100", "100", "111"],
	"D": ["110", "101", "101", "101", "110"],
	"S": ["111", "100", "111", "001", "111"],
	"0": ["111", "101", "101", "101", "111"],
	"1": ["010", "110", "010", "010", "111"],
	"4": ["101", "101", "111", "001", "001"],
	"7": ["111", "001", "010", "010", "010"],
	"E": ["111", "100", "110", "100", "111"],
	"F": ["111", "100", "110", "100", "100"],
	"H": ["101", "101", "111", "101", "101"],
	"I": ["111", "010", "010", "010", "111"],
	"L": ["100", "100", "100", "100", "111"],
	"O": ["111", "101", "101", "101", "111"],
	"R": ["110", "101", "110", "101", "101"],
	"-": ["000", "000", "111", "000", "000"],
}

@export var hardpoints: Node2D # Each one gets a mount plate
@export var main_engines: Array[Node2D] = [] # Each one gets a bell from the stern block

@export_group("Outline")
@export var stern_points: PackedVector2Array = PackedVector2Array([
	Vector2(-292, -74), Vector2(-284, -86), Vector2(-196, -86), Vector2(-196, 86), Vector2(-284, 86), Vector2(-292, 74),
])
@export var body_points: PackedVector2Array = PackedVector2Array([
	Vector2(-200, -74), Vector2(-50, -74), Vector2(-50, 74), Vector2(-200, 74),
])
@export var head_points: PackedVector2Array = PackedVector2Array([
	Vector2(-60, -132), Vector2(250, -132), Vector2(270, -116), Vector2(270, 116), Vector2(250, 132), Vector2(-60, 132),
	Vector2(-74, 116), Vector2(-74, -116),
])
@export var head_band_x: float = -62.0 # The red band across the back of the head
@export var body_seam_x: float = -130.0

@export_group("Parts")
@export var bridge_rect: Rect2 = Rect2(-130, -100, 58, 46)
@export var iff_mast_at: Vector2 = Vector2(-100, -32)
@export var iff_panel_rect: Rect2 = Rect2(-276, -40, 26, 80)
@export var pipe_y: float = 2.0
@export var engine_mount_x: float = -292.0
@export var engine_mount_half_width: float = 10.0
@export var engine_exit_half_width: float = 14.0
@export var hook_length: float = 30.0
@export var crane_inset: float = 18.0 # px from the back wall of the hold to the crane
@export var mount_length: float = 12.0
@export var mount_half_height: float = 5.0

@export_group("Paint")
@export var hull_color: Color = Color(0.14, 0.14, 0.15)
@export var panel_color: Color = Color(0.21, 0.21, 0.23)
@export var patch_color: Color = Color(0.18, 0.18, 0.19)
@export var band_color: Color = Color(0.78, 0.2, 0.16)
@export var bone_color: Color = Color(0.86, 0.82, 0.7)
@export var hazard_color: Color = Color(0.85, 0.56, 0.16)
@export var deck_color: Color = Color(0.16, 0.16, 0.18)
@export var lamp_color: Color = Color(1.0, 0.78, 0.35)
@export var heat_colors: Array[Color] = [Color(0.2, 0.17, 0.16), Color(0.24, 0.18, 0.14), Color(0.17, 0.15, 0.16)]
@export var port_light_color: Color = Color(0.95, 0.25, 0.2)
@export var starboard_light_color: Color = Color(0.3, 0.9, 0.45)
@export var stern_light_color: Color = Color(0.95, 0.95, 0.9)


func _draw() -> void:
	_rng.seed = grime_seed
	_canvas.clear()

	_draw_engines()
	_draw_stern()
	_draw_body()
	_draw_head()
	_draw_deck()
	_draw_crane()
	_draw_head_marks()
	_draw_bridge()
	_draw_mounts()
	_draw_hook()
	_draw_lights()
	_flush()

	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return not main_engines.has(thruster)


# --- Stern and engines


func _draw_engines() -> void:
	for engine in main_engines:
		if engine != null:
			_raster_bell_at(engine_mount_x, engine.position, engine_mount_half_width, engine_exit_half_width)


func _draw_stern() -> void:
	var shape := _raster(stern_points, hull_color)
	_paint(shape, _get_stern_paint)
	_shade(shape)
	_grime(shape)

	# Heat staining near the engines
	for texel in shape.mask:
		if shape.border.has(texel):
			continue

		if _get_center(texel).x < engine_mount_x + 14.0 and _rng.randf() < 0.35:
			_canvas[texel] = heat_colors[_rng.randi_range(0, heat_colors.size() - 1)]

	# Engine access hatches, vents, a plate still in primer
	_raster_plate(Rect2(-244, -80, 40, 18), patch_color, true)
	_raster_plate(Rect2(-244, 62, 40, 18), patch_color, true)
	_raster_plate(Rect2(-284, 56, 28, 14), primer_color, false)

	for y: float in [-48.0, -40.0, 38.0, 46.0]:
		_fill(Rect2(-240, y, 30, TEXEL), outline_color)

	_draw_iff_panel(iff_panel_rect)


func _get_stern_paint(at: Vector2, current: Color) -> Color:
	if at.x >= -262.0 and at.x < -252.0:
		return band_color

	return current


# --- Mid-body


func _draw_body() -> void:
	var shape := _raster(body_points, hull_color)
	_paint(shape, _get_body_paint)
	_shade(shape)
	_grime(shape)

	var x := body_points[0].x + 4.0

	while x < body_points[1].x - 2.0:
		_fill(Rect2(x, body_points[0].y + 3.0, TEXEL, TEXEL), hull_color.lightened(0.12))
		_fill(Rect2(x, body_points[2].y - 5.0, TEXEL, TEXEL), hull_color.lightened(0.12))
		x += TEXEL * 5.0

	_draw_pipe(body_points[0].x + 4.0, body_points[1].x - 4.0, pipe_y)
	_draw_iff_mast(iff_mast_at)
	_stencil(iff_mast_at + Vector2(-14, 12), "IFF", bone_color.darkened(0.2), 1.0)
	_draw_tallies(Vector2(-120, 60), 5, 12)


func _get_body_paint(at: Vector2, current: Color) -> Color:
	if absf(at.x - body_seam_x) < TEXEL * 0.5:
		return outline_color

	return current


# A pipe with dark clamps every 18 px.
func _draw_pipe(from_x: float, to_x: float, y: float) -> void:
	_fill(Rect2(from_x, y - TEXEL, to_x - from_x, TEXEL * 3.0), outline_color)
	_fill(Rect2(from_x, y, to_x - from_x, TEXEL), pipe_color)
	var x := from_x + 6.0

	while x < to_x - 4.0:
		_fill(Rect2(x, y - TEXEL, TEXEL, TEXEL * 3.0), pipe_dark_color)
		x += 18.0


# --- Head and well deck


func _draw_head() -> void:
	var shape := _raster(head_points, hull_color)
	_paint(shape, _get_head_paint)
	_shade(shape)
	_grime(shape)


func _get_head_paint(at: Vector2, current: Color) -> Color:
	if at.x >= head_band_x and at.x < head_band_x + 10.0:
		return band_color

	return current


# The hold: deck plating, tie-down rings, ribs along both walls, a lamp in each corner.
# Open at the front, where the hangar's doors are.
func _draw_deck() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	var frame := hold.grow(TEXEL)
	frame.size.x -= TEXEL
	_fill(frame, outline_color)
	_fill(hold, deck_color)
	_fill(Rect2(hold.position, Vector2(hold.size.x, TEXEL * 2.0)), deck_color.darkened(0.45))
	_fill(Rect2(hold.position.x, hold.end.y - TEXEL, hold.size.x, TEXEL), deck_color.lightened(0.15))

	var x := hold.position.x + 8.0

	while x < hold.end.x - 4.0:
		_fill(Rect2(x, hold.position.y + TEXEL * 2.0, TEXEL, hold.size.y - TEXEL * 3.0), deck_color.darkened(0.25))
		var y := hold.position.y + 10.0

		while y < hold.end.y - 6.0:
			_fill(Rect2(x - 4.0, y, TEXEL, TEXEL), bone_color.darkened(0.45))
			y += 16.0

		x += 16.0

	x = hold.position.x + 12.0

	while x < hold.end.x - 8.0:
		_fill(Rect2(x, hold.position.y, 4, 6), deck_color.lightened(0.08))
		_fill(Rect2(x, hold.end.y - 6.0, 4, 6), deck_color.darkened(0.3))
		x += 24.0

	for corner: Vector2 in [
		Vector2(hold.position.x + 4.0, hold.position.y + 4.0),
		Vector2(hold.position.x + 4.0, hold.end.y - 6.0),
		Vector2(hold.end.x - 8.0, hold.position.y + 4.0),
		Vector2(hold.end.x - 8.0, hold.end.y - 6.0),
	]:
		_fill(Rect2(corner, Vector2(4, 4)), lamp_color)


# An amber gantry across the back of the hold, from wall to wall, with its trolley and hook.
func _draw_crane() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	var x := hold.position.x + crane_inset
	var top := hold.position.y - 10.0
	var height := hold.size.y + 20.0
	_fill(Rect2(x, top, 14, height), outline_color)
	_fill(Rect2(x + 2.0, top + 2.0, 10, height - 4.0), hazard_color)
	var y := top + 4.0

	while y < top + height - 4.0:
		_fill(Rect2(x + 2.0, y, 10, TEXEL), hazard_color.darkened(0.45))
		y += 8.0

	_raster_plate(Rect2(x - 4.0, -20, 22, 24), dark_color, true)
	_fill(Rect2(x + 5.0, 4, TEXEL, 10), pipe_color)
	_fill(Rect2(x + 2.0, 14, 8, 4), nozzle_color)


# Stencils on the head's walls, hazard stripes by the mouth, plated-over gun mounts.
func _draw_head_marks() -> void:
	var top := head_points[0].y
	var bottom := head_points[4].y
	var front := head_points[2].x

	for sign_y: float in [-1.0, 1.0]:
		var y := (bottom - 17.0) * sign_y - 3.0
		var x := front - 48.0

		while x < front - 20.0:
			var color := hazard_color if floori(x / 6.0) % 2 == 0 else stripe_dark_color
			_fill(Rect2(x, y, 6, 6), color)
			x += 6.0

	_stencil(Vector2(60, top + 4.0), "CDS", bone_color, 2.0)
	_stencil(Vector2(150, top + 6.0), "HE", band_color.darkened(0.3), 1.0)
	_fill(Rect2(148, top + 10.0, 22, TEXEL), bone_color)
	_stencil(Vector2(178, top + 6.0), "ORE", bone_color, 1.0)
	_stencil(Vector2(60, bottom - 16.0), "L-0417", bone_color, 2.0)

	_draw_flange(Vector2(head_band_x + 12.0, top + 12.0), 9.0)
	_draw_flange(Vector2(head_band_x + 12.0, bottom - 12.0), 9.0)


# --- Bridge, mounts, hook, lights


# A riveted block behind a cage of bars, a red slit at the front, a whip antenna with a red tip.
func _draw_bridge() -> void:
	_raster_plate(bridge_rect, panel_color, true)
	var x := bridge_rect.position.x + 6.0

	while x < bridge_rect.end.x - 6.0:
		_fill(Rect2(x, bridge_rect.position.y, TEXEL, bridge_rect.size.y), outline_color)
		x += 10.0

	var slit_x := bridge_rect.end.x - TEXEL * 2.0
	_fill(Rect2(slit_x - TEXEL, bridge_rect.position.y + 6.0, TEXEL, bridge_rect.size.y - 12.0), band_color.darkened(0.5))
	_fill(Rect2(slit_x, bridge_rect.position.y + 6.0, TEXEL, bridge_rect.size.y - 12.0), band_color)

	var antenna := Vector2(bridge_rect.position.x + 8.0, bridge_rect.position.y)
	_fill(Rect2(antenna.x, antenna.y - 12.0, TEXEL, 14), pipe_color)
	_fill(Rect2(antenna.x - 1.0, antenna.y - 14.0, 4, TEXEL), port_light_color)


# A plate under each hardpoint.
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
		_fill(Rect2(rect.position.x + TEXEL, at.y - TEXEL * 0.5, rect.size.x - TEXEL * 2.0, TEXEL), hazard_color.darkened(0.3))


# A boom out of the stern with an amber hook on the end, between the inner engines.
func _draw_hook() -> void:
	var stern_x := stern_points[0].x
	_raster_plate(Rect2(stern_x - hook_length, -3, hook_length + 4.0, 6), panel_color, false)
	var x := stern_x - hook_length
	var shape := _raster(PackedVector2Array([
		Vector2(x + 2, -3), Vector2(x - 10, -3), Vector2(x - 14, 2), Vector2(x - 10, 9), Vector2(x - 6, 9),
		Vector2(x - 9, 3), Vector2(x + 2, 3),
	]), hazard_color)
	_shade(shape)


func _draw_lights() -> void:
	var top := head_points[0].y
	var bottom := head_points[4].y
	var back := head_points[0].x
	_fill(Rect2(back - 10.0, top + 6.0, TEXEL, TEXEL), port_light_color)
	_fill(Rect2(back - 10.0, bottom - 8.0, TEXEL, TEXEL), starboard_light_color)
	_fill(Rect2(stern_points[0].x + 2.0, -2, TEXEL, TEXEL * 2.0), stern_light_color)


# --- Small parts


func _draw_octagon(at: Vector2, radius: float, color: Color, shaded: bool) -> void:
	var points := PackedVector2Array()

	for i in 8:
		points.append(at + Vector2.from_angle(TAU * (i + 0.5) / 8.0) * radius)

	var shape := _raster(points, color)

	if shaded:
		_shade(shape)


# A gun mount plated over: a raised ring, a dark cover, bolts, a weld across.
func _draw_flange(at: Vector2, radius: float) -> void:
	_draw_octagon(at, radius, hull_color.lightened(0.08), true)
	_draw_octagon(at, radius - 3.0, hull_color.darkened(0.2), false)

	for i in 8:
		var bolt := at + Vector2.from_angle(TAU * i / 8.0) * (radius - 1.5)
		_fill(Rect2(bolt - Vector2(1, 1), Vector2(TEXEL, TEXEL)), hull_color.lightened(0.3))

	_fill(Rect2(at.x - radius + 3.0, at.y - 1.0, (radius - 3.0) * 2.0, TEXEL), hull_color.darkened(0.4))


# The lattice mast that talks to the mothership, with a red and a green blinker.
func _draw_iff_mast(at: Vector2) -> void:
	_fill(Rect2(at - Vector2(7, 7), Vector2(14, 14)), outline_color)
	_fill(Rect2(at - Vector2(5, 5), Vector2(10, 10)), panel_color)

	for i in range(-4, 5, 2):
		_fill(Rect2(at + Vector2(i, i) - Vector2(1, 1), Vector2(TEXEL, TEXEL)), outline_color)
		_fill(Rect2(at + Vector2(i, -i) - Vector2(1, 1), Vector2(TEXEL, TEXEL)), outline_color)

	_fill(Rect2(at - Vector2(1, 1), Vector2(TEXEL, TEXEL)), nozzle_color)
	_fill(Rect2(at - Vector2(9, 9), Vector2(TEXEL, TEXEL)), port_light_color)
	_fill(Rect2(at + Vector2(7, 7), Vector2(TEXEL, TEXEL)), starboard_light_color)


# Bone and black chevrons the mothership reads.
func _draw_iff_panel(rect: Rect2) -> void:
	_fill(rect.grow(TEXEL), outline_color)
	var rows := int(rect.size.y / TEXEL)

	for column in int(rect.size.x / TEXEL):
		for row in rows:
			var band := floori((column + absf(row - rows * 0.5)) / 3.0) % 2
			var color := bone_color if band == 0 else stripe_dark_color
			_fill(Rect2(rect.position + Vector2(column, row) * TEXEL, Vector2(TEXEL, TEXEL)), color)


# Old kill markings (red squares, bone crosses) above a row of bone haul tallies, struck every five.
func _draw_tallies(at: Vector2, old: int, new: int) -> void:
	for i in old:
		var square := Vector2(at.x + i * 6.0, at.y)
		_fill(Rect2(square, Vector2(4, 4)), band_color.darkened(0.2))
		_fill(Rect2(square, Vector2(TEXEL, TEXEL)), bone_color)
		_fill(Rect2(square + Vector2(2, 2), Vector2(TEXEL, TEXEL)), bone_color)

	var y := at.y + 8.0

	for i in new:
		_fill(Rect2(at.x + i * 4.0, y, TEXEL, 6), bone_color)

		if i % 5 == 4:
			_fill(Rect2(at.x + i * 4.0 - 16.0, y + 2.0, 18, TEXEL), bone_color)


# Small blocky letters, 3×5 texels each, times `size`.
func _stencil(at: Vector2, text: String, color: Color, size: float) -> void:
	var x := at.x
	var texel := TEXEL * size

	for character in text:
		var rows: Array = STENCIL.get(character, [])

		for row in rows.size():
			var line: String = rows[row]

			for column in line.length():
				if line[column] == "1":
					_fill(Rect2(x + column * texel, at.y + row * texel, texel, texel), color)

		x += texel * 4.0
