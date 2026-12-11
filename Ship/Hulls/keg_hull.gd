@tool
class_name KegHull
extends HullArt

# Draws "The Keg": a Garrow conversion of an old tanker barrel, cheap and worn.
# - The barrel: one long tank with round ends, rings every band_spacing px, in faded cream. The rooms
#   are hatches cut into its top: the room slots are drawn over it, so they set nothing here.
# - A red stripe on the rear end cap, a dome hatch, the old hazard diamond still on the flank.
# - Walkways along both flanks; the left one has lost a section.
# - The jaws around the mouth, cut from the same barrel. They're shaped from the hangar's intake
#   rectangle (the hold), so resizing the intake reshapes them. Hazard lips along the hold.
# - Three bells on the rear end cap: the main engine in the middle, two dead ones beside it
#   (left from the tanker's old drive, never removed).
# - Wear: dirt all over, paint flaking along the bottom where it rubs the mothership's cradle, rust
#   running under the rings. Always the same for the same grime_seed.
# Visuals only, like every HullArt: the collision shapes are set by hand in the scene.

const DIRT: Array[Color] = [Color(0.19, 0.18, 0.18), Color(0.38, 0.24, 0.16), Color(0.3, 0.28, 0.24)]
const FLAKES: Array[Color] = [Color(0.67, 0.36, 0.18), Color(0.46, 0.24, 0.15), Color(0.5, 0.46, 0.38)]
const RUST_RUN: Color = Color(0.42, 0.22, 0.12)

@export var main_engine: Node2D # The middle bell ends here. Gets no nozzle housing

@export_group("Barrel")
@export var barrel_rect: Rect2 = Rect2(-88, -31, 158, 62)
@export var barrel_color: Color = Color(0.64, 0.6, 0.5)
@export var band_spacing: float = 20.0
@export var stripe_rect: Rect2 = Rect2(-88, -4, 18, 8) # Red stripe on the rear end cap
@export var stripe_paint: Color = Color(0.4, 0.16, 0.14)
@export var dome_center: Vector2 = Vector2(-62, -18)
@export var dome_radius: float = 7.0
@export var diamond_center: Vector2 = Vector2(-6, 25)

@export_group("Walkways")
@export var walkways: Array[Rect2] = [Rect2(-66, -40, 54, 6), Rect2(6, -40, 48, 6), Rect2(-66, 34, 120, 6)]

@export_group("Jaws")
@export var jaw_back_x: float = 60.0
@export var jaw_outer_y: float = 34.0
@export var jaw_chamfer: float = 8.0

@export_group("Engines")
@export var engine_mount_x: float = -86.0
@export var engine_mount_half_width: float = 6.0
@export var engine_exit_half_width: float = 9.0
@export var dead_bell_exits: PackedVector2Array = PackedVector2Array([Vector2(-102, -16), Vector2(-102, 16)])

@export_group("Extras")
@export var cabin_rect: Rect2 = Rect2(50, -48, 22, 12)
@export var cabin_paint: Color = Color(0.43, 0.17, 0.14)

@export_group("Wear")
@export var dirt_count: int = 60
@export var flake_count: int = 40
@export var rust_run_length: float = 14.0


func _draw() -> void:
	_rng.seed = grime_seed

	_draw_bells()

	for walkway in walkways:
		_draw_plate(walkway, pipe_dark_color.lightened(0.15))

	_draw_barrel()
	_draw_plate(stripe_rect, stripe_paint)
	_draw_wear()
	_draw_dome()
	_draw_jaws()
	_draw_diamond()
	_draw_cabin()
	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return thruster != main_engine


# --- Barrel


func _draw_barrel() -> void:
	_draw_rounded(barrel_rect.grow(TEXEL), outline_color, false)
	_draw_rounded(barrel_rect, barrel_color, true)

	var radius := barrel_rect.size.y * 0.5
	var x := barrel_rect.position.x + radius

	while x < barrel_rect.end.x - radius:
		var ring := Rect2(x, barrel_rect.position.y, TEXEL * 2.0, barrel_rect.size.y)
		draw_rect(ring, outline_color)
		draw_rect(Rect2(ring.position.x, ring.position.y + TEXEL, TEXEL, ring.size.y - TEXEL * 2.0), pipe_color)
		x += band_spacing


# Rows of texels along the barrel, each cut back at both ends for the round caps. Shaded light on
# top and dark underneath, like the plates.
func _draw_rounded(rect: Rect2, color: Color, shaded: bool) -> void:
	var radius := rect.size.y * 0.5
	var rows := int(rect.size.y / TEXEL)

	for row in rows:
		var offset := row * TEXEL + TEXEL * 0.5 - radius
		var inset := radius - sqrt(maxf(radius * radius - offset * offset, 0.0))
		inset = floorf(inset / TEXEL) * TEXEL
		var row_color := color

		if shaded:
			var t := float(row) / maxf(rows - 1, 1)

			if t < 0.2:
				row_color = color.lightened(0.2)
			elif t > 0.75:
				row_color = color.darkened(0.3)

		draw_rect(Rect2(rect.position.x + inset, rect.position.y + row * TEXEL, rect.size.x - inset * 2.0, TEXEL), row_color)

	if shaded:
		_draw_grime(rect.grow(-radius * 0.5), int(rect.get_area() / 160.0))


func _draw_dome() -> void:
	var rect := Rect2(dome_center - Vector2.ONE * dome_radius, Vector2.ONE * dome_radius * 2.0)
	_draw_rounded(rect.grow(TEXEL), outline_color, false)
	_draw_rounded(rect, barrel_color.darkened(0.15), true)
	draw_rect(Rect2(dome_center.x - dome_radius + TEXEL, dome_center.y, dome_radius * 2.0 - TEXEL * 2.0, TEXEL), barrel_color.darkened(0.45))


# The red and white diamond tanker cars carry on their flanks.
func _draw_diamond() -> void:
	for step: Array in [[7.0, Color(0.82, 0.8, 0.74)], [4.0, Color(0.6, 0.25, 0.21)]]:
		var size: float = step[0]
		var points := PackedVector2Array([
			diamond_center + Vector2(0, -size), diamond_center + Vector2(size, 0),
			diamond_center + Vector2(0, size), diamond_center + Vector2(-size, 0),
		])
		draw_colored_polygon(points, step[1])
		points.append(points[0])
		draw_polyline(points, outline_color, TEXEL)


# --- Wear


func _draw_wear() -> void:
	var inner := barrel_rect.grow_individual(-8.0, -3.0, -6.0, -3.0)
	_draw_speckle(inner, DIRT, dirt_count)
	_draw_speckle(Rect2(inner.position.x, barrel_rect.end.y - 19.0, inner.size.x, 16.0), FLAKES, flake_count)

	var radius := barrel_rect.size.y * 0.5
	var x := barrel_rect.position.x + radius

	while x < barrel_rect.end.x - radius:
		_draw_rust_run(Vector2(x + TEXEL, barrel_rect.position.y + 5.0))
		_draw_rust_run(Vector2(x + TEXEL, barrel_rect.get_center().y + 6.0))
		x += band_spacing


func _draw_speckle(rect: Rect2, colors: Array[Color], count: int) -> void:
	var columns := int(rect.size.x / TEXEL)
	var rows := int(rect.size.y / TEXEL)

	if columns <= 0 or rows <= 0:
		return

	for i in count:
		var cell := Vector2(_rng.randi_range(0, columns - 1), _rng.randi_range(0, rows - 1))
		draw_rect(Rect2(rect.position + cell * TEXEL, Vector2(TEXEL, TEXEL)), colors[_rng.randi_range(0, colors.size() - 1)])


# Runs toward +y, thinning out: gravity on whatever dock the barrel stood in.
func _draw_rust_run(from: Vector2) -> void:
	var start := (from / TEXEL).floor() * TEXEL
	var steps := int(rust_run_length / TEXEL)

	for i in steps:
		if _rng.randf() < float(i) / steps * 0.7:
			continue

		draw_rect(Rect2(start + Vector2(0, i * TEXEL), Vector2(TEXEL, TEXEL)), RUST_RUN.darkened(float(i) / steps * 0.3))


# --- Nose


func _draw_jaws() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	var front_x := hold.end.x + TEXEL
	var jaw_color := barrel_color.darkened(0.1)

	for side: float in [-1.0, 1.0]:
		var inner_y := (hold.size.y * 0.5 + TEXEL) * side + hold.get_center().y
		var outer_y := jaw_outer_y * side
		var points := PackedVector2Array([
			Vector2(jaw_back_x, outer_y),
			Vector2(front_x - jaw_chamfer, outer_y),
			Vector2(front_x, outer_y - jaw_chamfer * side),
			Vector2(front_x, inner_y),
			Vector2(jaw_back_x, inner_y),
		])
		draw_colored_polygon(points, jaw_color)
		points.append(points[0])
		draw_polyline(points, outline_color, TEXEL)

		var grime := Rect2(jaw_back_x, minf(inner_y, outer_y), front_x - jaw_chamfer - jaw_back_x, absf(outer_y - inner_y))
		_draw_grime(grime, 12)
		_draw_speckle(grime.grow(-TEXEL), DIRT if side < 0.0 else FLAKES, 12)

		# Hazard lip along the hold
		var lip_y := hold.position.y - TEXEL if side < 0.0 else hold.end.y
		var x := hold.position.x

		while x < hold.end.x:
			var stripe := stripe_color if int((x - hold.position.x) / (TEXEL * 3.0)) % 2 == 0 else stripe_dark_color
			draw_rect(Rect2(x, lip_y, minf(TEXEL * 3.0, hold.end.x - x), TEXEL), stripe)
			x += TEXEL * 3.0


# --- Tail


func _draw_bells() -> void:
	for exit in dead_bell_exits:
		_draw_bell(engine_mount_x, exit, engine_mount_half_width * 0.66, engine_exit_half_width * 0.66)

	if main_engine != null:
		_draw_bell(engine_mount_x, main_engine.position, engine_mount_half_width, engine_exit_half_width)


# --- Extras


func _draw_cabin() -> void:
	if not cabin_rect.has_area():
		return

	_draw_plate(cabin_rect, cabin_paint)

	var window := Rect2(cabin_rect.position.x + TEXEL * 3.0, cabin_rect.position.y + TEXEL * 2.0, cabin_rect.size.x - TEXEL * 6.0, TEXEL * 3.0)
	draw_rect(window, glass_dark_color)
	draw_rect(Rect2(window.position.x + TEXEL, window.position.y + TEXEL, window.size.x - TEXEL * 2.0, TEXEL), glass_color)
