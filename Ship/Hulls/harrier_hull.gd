@tool
class_name HarrierHull
extends TexelHullArt

# Draws the Kestrel Harrier: a cherry-picker. A long thin hull with too much engine, a small grille
# mouth between two blades that funnel chunks in, and a faceted cockpit blister on the port side.
# Marsh harrier paint: brown hull, cream head (blister and blades), grey-blue barred tail fins.
# - The blades: port one short, with a scanner bump; starboard one a bit longer, the magnetic picker
#   head at its tip.
# - The mouth: the hangar's hold, ringed with the discombobulator's cyan emitter.
# - Uneven tail fins (the big one on the blister side), red and green nav lights at the tips.
# - Stern: two oversized bells, a vented cowl, heat-sink combs.
# The rooms draw themselves on top (the native gyro room, the ore bin, the fuel tank).
# Visuals only, like every HullArt: the collision shapes are set by hand in the scene.

@export var hardpoints: Node2D # Each hardpoint gets a mount plate
@export var main_engines: Array[Node2D] = [] # Each one gets a bell from the stern

@export_group("Outline")
@export var body_points: PackedVector2Array = PackedVector2Array([
	Vector2(-100, -9), Vector2(-92, -13), Vector2(24, -13), Vector2(40, -10), Vector2(52, -8),
	Vector2(52, 8), Vector2(40, 10), Vector2(24, 13), Vector2(-92, 13), Vector2(-100, 9),
])
@export var blister_points: PackedVector2Array = PackedVector2Array([
	Vector2(-10, -11), Vector2(2, -25), Vector2(36, -27), Vector2(46, -19), Vector2(42, -11),
])
@export var port_blade_points: PackedVector2Array = PackedVector2Array([
	Vector2(36, -9), Vector2(50, -20), Vector2(70, -21), Vector2(78, -15), Vector2(62, -12), Vector2(50, -7),
])
@export var port_blade_tip_from: float = 72.0 # Dark tip ahead of this line
@export var starboard_blade_points: PackedVector2Array = PackedVector2Array([
	Vector2(32, 9), Vector2(46, 23), Vector2(80, 25), Vector2(92, 18), Vector2(70, 14), Vector2(50, 7),
])
@export var port_fin_points: PackedVector2Array = PackedVector2Array([
	Vector2(-56, -12), Vector2(-90, -12), Vector2(-118, -42), Vector2(-100, -44),
])
@export var port_fin_tip_from: float = 32.0 # |y| past which the fin turns dark
@export var starboard_fin_points: PackedVector2Array = PackedVector2Array([
	Vector2(-66, 12), Vector2(-90, 12), Vector2(-106, 28), Vector2(-94, 30),
])
@export var starboard_fin_tip_from: float = 22.0
@export var seams_x: PackedFloat32Array = PackedFloat32Array([-40.0, -20.0, 14.0])
@export var rump_x: float = -86.0 # The pale band across the hull, ahead of the cowl

@export_group("Parts")
@export var canopy_rect: Rect2 = Rect2(14, -25, 24, 10)
@export var canopy_chamfer: float = 2.0
@export var picker_rect: Rect2 = Rect2(76, 14, 16, 12) # The magnetic picker's head, at the starboard blade's tip
@export var scanner_rect: Rect2 = Rect2(58, -19, 6, 4) # The bump on the port blade (Kestrel's extra slot)
@export var stern_block_rect: Rect2 = Rect2(-104, -14, 6, 28)
@export var cowl_rect: Rect2 = Rect2(-100, -9, 12, 18)
@export var engine_mount_x: float = -100.0
@export var engine_mount_half_width: float = 4.0
@export var engine_exit_half_width: float = 7.0
@export var mount_length: float = 12.0 # Hardpoint mount plates, behind the hardpoint
@export var mount_half_height: float = 4.0

@export_group("Paint")
@export var hull_color: Color = Color(0.38, 0.27, 0.2) # Marsh harrier brown
@export var head_color: Color = Color(0.82, 0.76, 0.6) # Cream
@export var tail_fin_color: Color = Color(0.5, 0.55, 0.6) # Grey-blue
@export var tips_color: Color = Color(0.17, 0.14, 0.12)
@export var bar_color: Color = Color(0.27, 0.2, 0.16) # Fin barring
@export var emitter_color: Color = Color(0.42, 0.92, 0.95)
@export var emitter_dark_color: Color = Color(0.12, 0.42, 0.48)
@export var port_light_color: Color = Color(0.95, 0.25, 0.2)
@export var starboard_light_color: Color = Color(0.3, 0.9, 0.45)


func _draw() -> void:
	_rng.seed = grime_seed
	_canvas.clear()

	_draw_fins()
	_draw_engines()
	_draw_blades()
	_draw_body()
	_draw_blister()
	_draw_picker()
	_draw_mouth()
	_draw_mounts()
	_flush()

	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return not main_engines.has(thruster)


# --- Parts


func _draw_fins() -> void:
	_draw_fin(port_fin_points, port_fin_tip_from, port_light_color)
	_draw_fin(starboard_fin_points, starboard_fin_tip_from, starboard_light_color)


func _draw_fin(points: PackedVector2Array, tip_from: float, light_color: Color) -> void:
	var shape := _raster(points, tail_fin_color)
	_paint(shape, _get_fin_paint.bind(tip_from))
	_shade(shape)
	_grime(shape)

	# Nav light at the tip (the point furthest out)
	var tip := points[0]

	for point in points:
		if absf(point.y) > absf(tip.y):
			tip = point

	var inward := -signf(tip.y)
	_fill(Rect2(tip.x + TEXEL * 2.0, tip.y + inward * TEXEL * 2.0 - TEXEL * 0.5, TEXEL, TEXEL), light_color)


# Barred like a harrier's tail, dark past tip_from.
func _get_fin_paint(at: Vector2, current: Color, tip_from: float) -> Color:
	var across := absf(at.y)
	var row := floori(across / TEXEL)

	if across >= tip_from:
		return tips_color.darkened(0.35) if row % 4 == 0 else tips_color

	var column := floori((at.x + 300.0) / TEXEL)
	var shift := (floori(row / 4.0) % 2) * 3

	if row % 4 == 2 and (column + shift) % 6 <= 1:
		return bar_color

	return current


func _draw_engines() -> void:
	for engine in main_engines:
		if engine != null:
			_raster_bell_at(engine_mount_x, engine.position, engine_mount_half_width, engine_exit_half_width)

	_raster_plate(stern_block_rect, dark_color, false)


func _draw_blades() -> void:
	var port := _raster(port_blade_points, head_color)
	_paint(port, _get_tip_paint.bind(port_blade_tip_from))
	_shade(port)
	_grime(port)

	var starboard := _raster(starboard_blade_points, head_color)
	_shade(starboard)
	_grime(starboard)

	# Barred stripe and rivets along the starboard blade, up to the picker
	var x := 50.0

	while x < picker_rect.position.x:
		_fill(Rect2(x, 21, TEXEL, TEXEL), head_color if floori(x / TEXEL) % 2 == 0 else stripe_dark_color)
		x += TEXEL

	x = 54.0

	while x < picker_rect.position.x:
		_fill(Rect2(x, 17, TEXEL, TEXEL), head_color.darkened(0.35))
		x += TEXEL * 3.0

	# Scanner bump on the port blade
	_fill(scanner_rect, outline_color)
	_fill(Rect2(scanner_rect.position + Vector2(TEXEL, TEXEL * 0.5), Vector2(TEXEL, TEXEL)), emitter_color)


# Dark tip ahead of tip_from, with a line across every third texel.
func _get_tip_paint(at: Vector2, current: Color, tip_from: float) -> Color:
	if at.x < tip_from:
		return current

	return tips_color.darkened(0.35) if floori(at.x / TEXEL) % 3 == 0 else tips_color


func _draw_body() -> void:
	var shape := _raster(body_points, hull_color)
	_paint(shape, _get_body_paint)
	_shade(shape)
	_grime(shape)

	# Rivets along both edges
	var x := -74.0

	while x < 22.0:
		_fill(Rect2(x, -10, TEXEL, TEXEL), hull_color.darkened(0.35))
		_fill(Rect2(x, 8, TEXEL, TEXEL), hull_color.darkened(0.35))
		x += TEXEL * 4.0

	# Vented cowl behind the rooms, heat-sink combs on both edges
	_raster_plate(cowl_rect, hull_color.darkened(0.45), false)
	var y := cowl_rect.position.y + TEXEL * 1.5

	while y < cowl_rect.end.y - TEXEL * 2.0:
		_fill(Rect2(cowl_rect.position.x + TEXEL, y, cowl_rect.size.x - TEXEL * 2.0, TEXEL), engine_inside_color)
		y += TEXEL * 2.0

	x = -86.0

	while x < -78.0:
		_fill(Rect2(x, -16, TEXEL, 4), dark_color)
		_fill(Rect2(x, 12, TEXEL, 4), dark_color)
		x += TEXEL * 2.0

	# Pipe along the starboard flank, joints darker
	_fill(Rect2(-60, 10, 96, TEXEL), pipe_color)
	x = -56.0

	while x < 36.0:
		_fill(Rect2(x, 10, TEXEL, TEXEL), pipe_dark_color)
		x += TEXEL * 6.0

	# Feed from the bay to the emitter ring
	_fill(Rect2(16, -1, 22, TEXEL), emitter_dark_color)


# Pale rump band, darker panel seams.
func _get_body_paint(at: Vector2, current: Color) -> Color:
	if at.x >= rump_x and at.x < rump_x + TEXEL * 2.0:
		return head_color

	for seam in seams_x:
		if absf(at.x - seam) < TEXEL * 0.5:
			return hull_color.darkened(0.3)

	return current


# The cockpit, in a faceted blister on the port side. Light along its top facet, an antenna behind.
func _draw_blister() -> void:
	var shape := _raster(blister_points, head_color)
	_shade(shape)
	_grime(shape)
	_fill(Rect2(4, -24, 30, TEXEL), head_color.lightened(0.25))

	_raster(_get_chamfered(canopy_rect, canopy_chamfer), glass_dark_color)
	var right := canopy_rect.end.x
	_fill(Rect2(right - TEXEL * 2.0, canopy_rect.position.y + TEXEL, TEXEL, canopy_rect.size.y - TEXEL * 2.0), glass_color)
	_fill(Rect2(right - TEXEL * 3.0, canopy_rect.position.y + TEXEL * 1.5, TEXEL, TEXEL), glass_color)
	_fill(Rect2(canopy_rect.position.x + TEXEL * 2.0, canopy_rect.position.y + TEXEL, TEXEL * 3.0, TEXEL), glass_dark_color.lightened(0.15))

	# Kestrel's dark moustache behind the canopy
	_fill(Rect2(canopy_rect.position.x - 6.0, canopy_rect.position.y + 4.0, 6, TEXEL), stripe_dark_color)
	_fill(Rect2(canopy_rect.position.x - 4.0, canopy_rect.position.y + 6.0, 4, TEXEL), stripe_dark_color)

	# Antenna, its tip lit
	_fill(Rect2(-6, -27, 12, TEXEL), pipe_color)
	_fill(Rect2(-6, -27, TEXEL, TEXEL), emitter_color)


# The magnetic picker's head: a riveted housing, the magnet's poles, a coil light.
func _draw_picker() -> void:
	var rect := picker_rect
	_raster_plate(rect, head_color.darkened(0.1), true)
	_fill(Rect2(rect.position.x + 8, rect.position.y + 2, 6, 8), stripe_color.darkened(0.1))
	_fill(Rect2(rect.position.x + 10, rect.position.y + 4, 4, 4), outline_color)
	_fill(Rect2(rect.position.x + 12, rect.position.y + 2, TEXEL, TEXEL), stripe_color.lightened(0.4))
	_fill(Rect2(rect.position.x + 12, rect.position.y + 8, TEXEL, TEXEL), stripe_color.lightened(0.4))
	_fill(Rect2(rect.position.x + 3, rect.position.y + 4, 4, 4), emitter_dark_color)


# The hold, sunk into the nose, ringed with the discombobulator's emitter on three sides.
func _draw_mouth() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	var ring := hold.grow(TEXEL)
	ring.size.x -= TEXEL # Open at the front
	_fill(ring.grow(TEXEL), outline_color)

	var x := ring.position.x

	while x < ring.end.x:
		var lit := emitter_dark_color if floori(x / TEXEL) % 4 == 0 else emitter_color
		_fill(Rect2(x, ring.position.y, TEXEL, TEXEL), lit)
		_fill(Rect2(x, ring.end.y - TEXEL, TEXEL, TEXEL), lit)
		x += TEXEL

	var y := ring.position.y

	while y < ring.end.y:
		_fill(Rect2(ring.position.x, y, TEXEL, TEXEL), emitter_dark_color if floori(y / TEXEL) % 4 == 0 else emitter_color)
		y += TEXEL

	_fill(hold, engine_inside_color)


# A small plate under every hardpoint, with a cyan pinstripe. Not under the built-in ones (the
# discombobulator is the mouth's ring).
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

		if fixed_slots is Array and (fixed_slots as Array).has(index):
			continue

		var at := hardpoint.position
		var rect := Rect2(at.x - mount_length, at.y - mount_half_height, mount_length + TEXEL, mount_half_height * 2.0)
		_raster_plate(rect, dark_color, false)
		_fill(Rect2(rect.position.x + TEXEL, at.y - TEXEL * 0.5, rect.size.x - TEXEL * 2.0, TEXEL), emitter_dark_color)
