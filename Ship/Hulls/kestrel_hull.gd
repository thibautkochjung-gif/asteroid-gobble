@tool
class_name KestrelHull
extends TexelHullArt

# Draws the Kestrel Sparrowhawk: a scout shaped like a bird of prey, forward-swept wings, canards.
# A carbon-fibre airframe: very light (ShipMass.hull_mass in the scene).
# Paint borrowed from the kestrel itself: charcoal fuselage, blue-grey head with the dark "moustache"
# behind the canopy, rufous wings with black barring, dark primaries at the tips.
# - The wings: forward-swept, with a serrated trailing edge (the feathers).
# - The canards on the head, the beak with the sample intake (the hangar's hold) in it.
# - The side-scan pods at the wingtips: the cyan emitters face outward. SideScanArray draws the
#   sweep itself; this only draws the hardware.
# - Two oversized engine bells and a vented cowl: Kestrel ships have too much engine.
#
# Drawn on the texel canvas (TexelHullArt): slanted wing edges come out as clean steps, and the
# barring, feather lines and edge light are painted texel by texel.
# Visuals only, like every HullArt: the collision shapes are set by hand in the scene.

@export var hardpoints: Node2D # Each hardpoint gets a mount plate
@export var main_engines: Array[Node2D] = [] # Each one gets a bell from the stern

@export_group("Outline")
@export var body_points: PackedVector2Array = PackedVector2Array([
	Vector2(-84, -12), Vector2(-72, -17), Vector2(-24, -17), Vector2(8, -13),
	Vector2(36, -15), Vector2(62, -16), Vector2(84, -12), Vector2(96, -8),
]) # Left side, stern to nose. Mirrored for the right side
@export var wing_root_front := Vector2(-14, -16)
@export var wing_tip_front := Vector2(28, -86)
@export var wing_tip_back := Vector2(12, -90)
@export var wing_root_back := Vector2(-58, -16)
@export var feather_count: int = 7 # Teeth along the trailing edge
@export var feather_depth: float = 5.0
@export var primaries_from: float = 66.0 # |y| past which the wing turns dark (the tips)
@export var canard_points: PackedVector2Array = PackedVector2Array([
	Vector2(36, -14), Vector2(56, -30), Vector2(50, -33), Vector2(30, -15),
])
@export var head_from_x: float = 36.0 # Blue-grey ahead of this line

@export_group("Pods")
@export var pod_from_x: float = 6.0
@export var pod_to_x: float = 46.0
@export var pod_y: float = 94.0 # Distance from the axis
@export var pod_half_height: float = 5.0

@export_group("Stern")
@export var stern_block_rect: Rect2 = Rect2(-90, -18, 8, 36)
@export var cowl_rect: Rect2 = Rect2(-82, -12, 20, 24)
@export var engine_mount_x: float = -84.0
@export var engine_mount_half_width: float = 6.0
@export var engine_exit_half_width: float = 9.0

@export_group("Canopy")
@export var canopy_rect: Rect2 = Rect2(44, -6, 22, 12)
@export var canopy_chamfer: float = 4.0

@export_group("Hardpoint mounts")
@export var mount_length: float = 14.0 # Behind the hardpoint
@export var mount_half_height: float = 5.0

@export_group("Paint")
@export var hull_color: Color = Color(0.24, 0.25, 0.28)
@export var head_color: Color = Color(0.47, 0.5, 0.54)
@export var wing_color: Color = Color(0.66, 0.37, 0.2) # Rufous
@export var primaries_color: Color = Color(0.18, 0.18, 0.2)
@export var bar_color: Color = Color(0.13, 0.1, 0.1) # Barring, moustache, mouth stripes
@export var emitter_color: Color = Color(0.42, 0.92, 0.95)
@export var emitter_dark_color: Color = Color(0.12, 0.42, 0.48)
@export var plate_rect: Rect2 = Rect2(-34, 18, 16, 6) # Registration plate, on the right wing
@export var plate_color: Color = Color(0.86, 0.88, 0.88)

func _draw() -> void:
	_rng.seed = grime_seed
	_canvas.clear()

	_draw_wings()
	_draw_canards()
	_draw_engines()
	_draw_body()
	_draw_canopy_and_face()
	_draw_mouth()
	_draw_mounts()
	_draw_pods()
	_draw_plate_mark()
	_flush()

	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return not main_engines.has(thruster)


# --- Parts


func _draw_wings() -> void:
	var left := PackedVector2Array([
		Vector2(wing_root_front.x, -12.0),
		wing_root_front,
		wing_tip_front,
		wing_tip_back,
	])
	left.append_array(_get_teeth(wing_tip_back, wing_root_back, feather_count, Vector2(-feather_depth, 0.0)))
	left.append(Vector2(wing_root_back.x, -12.0))

	for points in [left, _mirrored(left)]:
		var shape := _raster(points, wing_color)
		_paint(shape, _get_wing_paint)
		_shade(shape)
		_grime(shape)


# Rufous with black dashes, darker past primaries_from with lines between the feathers.
func _get_wing_paint(at: Vector2, current: Color) -> Color:
	var across := absf(at.y)
	var row := floori(across / TEXEL)

	if across >= primaries_from:
		return primaries_color.darkened(0.35) if row % 4 == 0 else primaries_color

	if absf(across - primaries_from) < TEXEL:
		return wing_color.darkened(0.3)

	var column := floori((at.x + 300.0) / TEXEL)
	var shift := (floori(row / 4.0) % 2) * 3
	var step := (column + shift) % 6

	if row % 4 == 2 and step <= 1:
		return bar_color

	return current


func _draw_canards() -> void:
	for points in [canard_points, _mirrored(canard_points)]:
		var shape := _raster(points, head_color)
		_paint(shape, func(at: Vector2, current: Color) -> Color: return primaries_color if absf(at.y) > 26.0 else current)
		_shade(shape)


func _draw_engines() -> void:
	for engine in main_engines:
		if engine != null:
			_raster_bell(engine.position)

	_raster_plate(stern_block_rect, dark_color, false)


func _draw_body() -> void:
	var outline := body_points.duplicate()
	var right := _mirrored(body_points)
	right.reverse()
	outline.append_array(right)

	var shape := _raster(outline, hull_color)
	_paint(shape, _get_body_paint)
	_shade(shape)
	_grime(shape)

	_raster_plate(cowl_rect, dark_color, true)
	var y := cowl_rect.position.y + TEXEL * 3.0

	while y < cowl_rect.end.y - TEXEL * 3.0:
		_fill(Rect2(cowl_rect.position.x + TEXEL * 2.0, y, cowl_rect.size.x - TEXEL * 4.0, TEXEL), engine_inside_color)
		y += TEXEL * 2.0

	# Dorsal antenna, its tip lit. Starts past the spine mount
	_fill(Rect2(16, -1, 16, 2), pipe_color)
	_fill(Rect2(30, -1, 2, 2), emitter_color)


# Charcoal fuselage, blue-grey head, panel seams.
func _get_body_paint(at: Vector2, current: Color) -> Color:
	if absf(at.x - head_from_x) < TEXEL * 0.5:
		return head_color.darkened(0.4)

	if at.x > head_from_x:
		return head_color

	if absf(at.x + 22.0) < TEXEL * 0.5 or absf(at.x - 12.0) < TEXEL * 0.5:
		return hull_color.darkened(0.3)

	return current


# Long canopy with a glint, and the kestrel's dark moustache behind it, on both cheeks.
func _draw_canopy_and_face() -> void:
	_raster(_get_chamfered(canopy_rect, canopy_chamfer), glass_dark_color)
	var right := canopy_rect.end.x
	_fill(Rect2(right - TEXEL * 2.0, -3, TEXEL, 6), glass_color)
	_fill(Rect2(right - TEXEL * 3.0, -2, TEXEL, TEXEL), glass_color)
	_fill(Rect2(canopy_rect.position.x + TEXEL * 4.0, -4, TEXEL * 3.0, TEXEL), glass_dark_color.lightened(0.15))

	for side: float in [-1.0, 1.0]:
		var cheek := -14.0 if side < 0.0 else 12.0
		_fill(Rect2(42, cheek, 6, TEXEL), bar_color)
		_fill(Rect2(44, cheek - TEXEL * side, 4, TEXEL), bar_color)


# The hold, sunk into the beak. Rufous and black stripes along both walls.
func _draw_mouth() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	_fill(hold.grow(TEXEL), outline_color)
	_fill(hold, engine_inside_color)

	var x := hold.position.x

	while x < hold.end.x:
		var stripe := wing_color if floori(x / (TEXEL * 2.0)) % 2 == 0 else bar_color
		_fill(Rect2(x, hold.position.y, TEXEL, TEXEL), stripe)
		_fill(Rect2(x, hold.end.y - TEXEL, TEXEL, TEXEL), stripe)
		x += TEXEL


# A small plate under every hardpoint, with a cyan pinstripe.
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
		_fill(Rect2(rect.position.x + TEXEL, at.y - TEXEL * 0.5, rect.size.x - TEXEL * 2.0, TEXEL), emitter_dark_color)


# The side-scan pods. The emitter strip runs along the outer face, lit cyan, segmented.
func _draw_pods() -> void:
	for side: float in [-1.0, 1.0]:
		var y := pod_y * side
		var h := pod_half_height
		var shape := _raster(PackedVector2Array([
			Vector2(pod_from_x, y - h + TEXEL),
			Vector2(pod_from_x + 6.0, y - h),
			Vector2(pod_to_x - 8.0, y - h),
			Vector2(pod_to_x, y),
			Vector2(pod_to_x - 8.0, y + h),
			Vector2(pod_from_x + 6.0, y + h),
			Vector2(pod_from_x, y + h - TEXEL),
		]), hull_color)
		_shade(shape)

		_fill(Rect2(pod_from_x + 6.0, y - TEXEL * 0.5, pod_to_x - pod_from_x - 14.0, TEXEL), dark_color)
		var emitter_y := y - h + TEXEL if side < 0.0 else y + h - TEXEL * 2.0
		var x := pod_from_x + 6.0

		while x < pod_to_x - 8.0:
			var lit := emitter_dark_color if floori(x / TEXEL) % 4 == 0 else emitter_color
			_fill(Rect2(x, emitter_y, TEXEL, TEXEL), lit)
			x += TEXEL


func _draw_plate_mark() -> void:
	_fill(plate_rect, outline_color)
	_fill(plate_rect.grow(-TEXEL), plate_color)
	_fill(Rect2(plate_rect.position.x + 5.0, plate_rect.position.y + TEXEL, TEXEL, TEXEL), outline_color)
	_fill(Rect2(plate_rect.position.x + 10.0, plate_rect.position.y + TEXEL, TEXEL, TEXEL), outline_color)


# An engine bell from engine_mount_x back to the thruster.
func _raster_bell(exit: Vector2) -> void:
	_raster_bell_at(engine_mount_x, exit, engine_mount_half_width, engine_exit_half_width)
