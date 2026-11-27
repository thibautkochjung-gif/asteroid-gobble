@tool
class_name BulwarkHull
extends TexelHullArt

# Draws the CDS Bulwark: a decommissioned frigate built around its ram doors. Black, battered,
# amber hazard stripes.
# - The core: a long armoured box with the mouth sunk into its bow, two room slots, the caged bridge
#   behind them with an amber vision slit, and the stern block.
# - Two engine pods along the flanks, joined to the core by a truss. Each carries a main engine at
#   the back, a built-in room in front of it (ammo store, fab shop), a built-in projectile launcher
#   on a turret ring near the nose, and the ram doors' hinge housing on the nose itself.
# - The front hardpoints sit on the bow's corners, beside the mouth.
# The ram doors draw themselves (RamDoors), and the rooms draw themselves on top.
# Visuals only, like every HullArt: the collision shapes are set by hand in the scene.

const STENCIL := {
	"C": ["111", "100", "100", "100", "111"],
	"D": ["110", "101", "101", "101", "110"],
	"S": ["111", "100", "111", "001", "111"],
	"0": ["111", "101", "101", "101", "111"],
	"7": ["111", "001", "010", "010", "010"],
}

@export var hardpoints: Node2D # The swappable ones get a mount plate, the built-in launchers a turret ring
@export var main_engines: Array[Node2D] = [] # Each one gets a bell from its pod's stern

@export_group("Outline")
@export var core_points: PackedVector2Array = PackedVector2Array([
	Vector2(-124, -30), Vector2(-116, -34), Vector2(56, -34), Vector2(74, -26), Vector2(96, -20),
	Vector2(96, 20), Vector2(74, 26), Vector2(56, 34), Vector2(-116, 34), Vector2(-124, 30),
])
@export var pod_points: PackedVector2Array = PackedVector2Array([
	Vector2(-172, -42), Vector2(34, -42), Vector2(50, -50), Vector2(50, -66), Vector2(40, -72), Vector2(-166, -72),
]) # Port pod. The starboard one mirrors it
@export var pod_seams_x: PackedFloat32Array = PackedFloat32Array([-90.0, -40.0])
@export var core_seams_x: PackedFloat32Array = PackedFloat32Array([-54.0, 8.0])
@export var stripes_from_x: float = 12.0 # Hazard stripes on the pods' noses, ahead of this

@export_group("Parts")
@export var bridge_rect: Rect2 = Rect2(-98, -20, 40, 40)
@export var stern_rect: Rect2 = Rect2(-126, -16, 8, 32)
@export var truss_from_x: float = -160.0
@export var truss_to_x: float = 34.0
@export var hinge_center: Vector2 = Vector2(52, -66) # Port. Where the ram doors turn
@export var engine_mount_x: float = -172.0
@export var engine_mount_half_width: float = 8.0
@export var engine_exit_half_width: float = 11.0
@export var mount_length: float = 12.0
@export var mount_half_height: float = 4.0
@export var ring_radius: float = 7.0 # Turret ring under the built-in launchers

@export_group("Paint")
@export var hull_color: Color = Color(0.14, 0.14, 0.15)
@export var pod_color: Color = Color(0.21, 0.21, 0.23)
@export var hazard_color: Color = Color(0.85, 0.56, 0.16)
@export var slit_color: Color = Color(0.95, 0.62, 0.18)
@export var slit_dark_color: Color = Color(0.45, 0.25, 0.08)
@export var port_light_color: Color = Color(0.95, 0.25, 0.2)
@export var starboard_light_color: Color = Color(0.3, 0.9, 0.45)


func _draw() -> void:
	_rng.seed = grime_seed
	_canvas.clear()

	_draw_engines()
	_draw_truss()
	_draw_pods()
	_draw_core()
	_draw_bridge()
	_draw_mouth()
	_draw_hinges()
	_draw_mounts()
	_flush()

	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return not main_engines.has(thruster)


# --- Parts


func _draw_engines() -> void:
	for engine in main_engines:
		if engine != null:
			_raster_bell_at(engine_mount_x, engine.position, engine_mount_half_width, engine_exit_half_width)


# A dark lattice in the gap between the core and each pod.
func _draw_truss() -> void:
	for sign_y: float in [-1.0, 1.0]:
		var inner := 34.0 * sign_y
		var outer := 42.0 * sign_y
		var top := minf(inner, outer)
		_fill(Rect2(truss_from_x, top, truss_to_x - truss_from_x, 8), outline_color)
		var x := truss_from_x + TEXEL

		while x < truss_to_x - TEXEL:
			_fill(Rect2(x, top + TEXEL, TEXEL * 2.0, 4), dark_color)
			x += TEXEL * 5.0


func _draw_pods() -> void:
	for side in 2:
		var points := pod_points if side == 0 else _mirrored(pod_points)
		var shape := _raster(points, pod_color)
		_paint(shape, _get_pod_paint)
		_shade(shape)
		_grime(shape)

		var sign_y := -1.0 if side == 0 else 1.0
		var light := port_light_color if side == 0 else starboard_light_color
		_fill(Rect2(-164, 70 * sign_y - (TEXEL if side == 1 else 0.0), TEXEL, TEXEL), light)
		var text_y := -62.0 if side == 0 else 52.0
		_stencil(Vector2(-84, text_y), "CDS", hazard_color.darkened(0.2))
		_stencil(Vector2(-30, text_y), "07", hazard_color.darkened(0.2))


# Hazard stripes on the nose, dark seams along the pod.
func _get_pod_paint(at: Vector2, current: Color) -> Color:
	if at.x > stripes_from_x:
		return hazard_color if posmod(floori((at.x + absf(at.y)) / 6.0), 2) == 0 else stripe_dark_color

	for seam in pod_seams_x:
		if absf(at.x - seam) < TEXEL * 0.5:
			return outline_color

	return current


func _draw_core() -> void:
	var shape := _raster(core_points, hull_color)
	_paint(shape, _get_core_paint)
	_shade(shape)
	_grime(shape)
	_raster_plate(stern_rect, dark_color, false)

	# Rivets along both edges of the core
	var x := -110.0

	while x < 52.0:
		_fill(Rect2(x, -30, TEXEL, TEXEL), hull_color.lightened(0.12))
		_fill(Rect2(x, 28, TEXEL, TEXEL), hull_color.lightened(0.12))
		x += TEXEL * 5.0


func _get_core_paint(at: Vector2, current: Color) -> Color:
	for seam in core_seams_x:
		if absf(at.x - seam) < TEXEL * 0.5:
			return outline_color

	return current


# A riveted block behind a cage of bars, with an amber slit at the front.
func _draw_bridge() -> void:
	_raster_plate(bridge_rect, pod_color, true)
	var x := bridge_rect.position.x + 6.0

	while x < bridge_rect.end.x - 6.0:
		_fill(Rect2(x, bridge_rect.position.y, TEXEL, bridge_rect.size.y), outline_color)
		x += 10.0

	var slit_x := bridge_rect.end.x - TEXEL * 2.0
	_fill(Rect2(slit_x - TEXEL, bridge_rect.position.y + 8, TEXEL, bridge_rect.size.y - 16), slit_dark_color)
	_fill(Rect2(slit_x, bridge_rect.position.y + 8, TEXEL, bridge_rect.size.y - 16), slit_color)


# The hold, sunk into the bow, with a hazard frame.
func _draw_mouth() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	var frame := hold.grow(TEXEL)
	frame.size.x -= TEXEL # Open at the front
	_fill(frame.grow(TEXEL), outline_color)
	var x := frame.position.x

	while x < frame.end.x:
		var color := hazard_color if floori(x / (TEXEL * 2.0)) % 2 == 0 else stripe_dark_color
		_fill(Rect2(x, frame.position.y, TEXEL, TEXEL), color)
		_fill(Rect2(x, frame.end.y - TEXEL, TEXEL, TEXEL), color)
		x += TEXEL

	_fill(hold, engine_inside_color)


# The housings the ram doors turn on, at the pods' noses.
func _draw_hinges() -> void:
	for center: Vector2 in [hinge_center, Vector2(hinge_center.x, -hinge_center.y)]:
		_fill(Rect2(center - Vector2(7, 7), Vector2(14, 14)), outline_color)
		_fill(Rect2(center - Vector2(5, 5), Vector2(10, 10)), pod_color.lightened(0.1))
		_fill(Rect2(center - Vector2(1, 1), Vector2(TEXEL, TEXEL)), nozzle_color)


# A plate under each swappable hardpoint, a turret ring under each built-in one.
func _draw_mounts() -> void:
	if hardpoints == null:
		return

	var fixed_slots: Variant = hardpoints.get(&"fixed_slots") # Read with get(): ShipHardpoints isn't a @tool script
	var index := -1

	for child in hardpoints.get_children():
		var hardpoint := child as Node2D

		if hardpoint == null:
			continue

		index += 1
		var at := hardpoint.position

		if hardpoint.position.y == 0.0: # The ram doors: their hinges are drawn already
			continue

		if fixed_slots is Array and (fixed_slots as Array).has(index):
			_draw_ring(at)
			continue

		var rect := Rect2(at.x - mount_length, at.y - mount_half_height, mount_length + TEXEL, mount_half_height * 2.0)
		_raster_plate(rect, dark_color, false)
		_fill(Rect2(rect.position.x + TEXEL, at.y - TEXEL * 0.5, rect.size.x - TEXEL * 2.0, TEXEL), hazard_color.darkened(0.3))


func _draw_ring(at: Vector2) -> void:
	var points := PackedVector2Array()

	for i in 8:
		points.append(at + Vector2.from_angle(TAU * (i + 0.5) / 8.0) * ring_radius)

	var shape := _raster(points, dark_color)
	_shade(shape)
	_fill(Rect2(at - Vector2(TEXEL, TEXEL), Vector2(TEXEL * 2.0, TEXEL * 2.0)), outline_color)


# Small blocky letters, 3×5 texels each.
func _stencil(at: Vector2, text: String, color: Color) -> void:
	var x := at.x

	for character in text:
		var rows: Array = STENCIL.get(character, [])

		for row in rows.size():
			var line: String = rows[row]

			for column in line.length():
				if line[column] == "1":
					_fill(Rect2(x + column * TEXEL, at.y + row * TEXEL, TEXEL, TEXEL), color)

		x += TEXEL * 4.0
