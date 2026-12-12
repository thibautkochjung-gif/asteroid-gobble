class_name SideScanArray
extends Node2D

# The Kestrel Sparrowhawk's built-in scanner: an emitter strip on each wingtip pod, looking sideways.
# Always on, no key. Each side sweeps a scan line back and forth across a wide wedge centred on its
# side: straight ahead and straight behind, it sees nothing. The range is long, so a cluster can be
# surveyed from a safe distance by flying past it side-on.
# What it sees works like the precision scanner (Asteroid.reveal_ore_cells) and stays in the rock. In
# a field with a beacon, FieldChanges keeps it: a mining ship that comes back later sees it too.
# Readouts (ScanReadout) only show for rocks it has found ore in: at this range, a readout on every
# rock it crosses would bury the screen.
# It answers ScanReadout like a Scanner does (readout_rocks, precise, get_progress...).
# Nothing runs while the ship is frozen (berthed on the mothership) or disabled (hub preview).

const FADE_STEPS: int = 8

@export var ship: RigidBody2D
@export var emitters: Array[Marker2D] = [] # One per pod. Each looks along its own +x
@export var emitter_length: float = 26.0 # Rays leave from anywhere along the strip
@export var precise: bool = true # false: blurry heat map and ore guesses, like the basic scanner
@export var max_range: float = 1600.0
@export var wedge_degrees: float = 70.0 # Full width each side sweeps across
@export var sweep_speed: float = 1.4 # rad/s of the sweep's back-and-forth (sine phase)
@export var band_degrees: float = 2.0 # Full width of the scan line: rays are cast inside it
@export var rays_per_frame: int = 4 # Per side
@export var readout_linger: float = 3.0 # s a rock's readout stays after the line last crossed it
@export_range(0.0, 1.0) var full_coverage: float = 0.95 # Share of a rock's cells crossed to call it fully scanned

@export_group("Look")
@export var color: Color = Color(0.4, 0.95, 1.0)
@export_range(0.0, 1.0) var fade_start: float = 0.35 # Share of the range where lines start fading out
@export var afterglow_lines: int = 4
@export var afterglow_spacing_degrees: float = 1.2

var readout_rocks: Dictionary[Asteroid, float] = {} # Rock -> seconds its readout has left

var _phase: float = 0.0


func _ready() -> void:
	ScanOverlay.ensure(get_tree()) # Only used when not precise

	var layer := CanvasLayer.new() # Screen space, whatever the ship's rotation
	add_child(layer)

	var readout := ScanReadout.new()
	readout.scanner = self
	layer.add_child(readout)


func _process(delta: float) -> void:
	# Rebuilt rather than erased in place: a freed rock fails the typed dictionary's key check, so
	# it can be neither read nor erased, only left out
	var kept: Dictionary[Asteroid, float] = {}

	for rock in readout_rocks.keys():
		if not is_instance_valid(rock) or rock.is_queued_for_deletion():
			continue

		var left: float = readout_rocks[rock] - delta

		if left > 0.0:
			kept[rock] = left

	readout_rocks = kept

	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_working():
		return

	_phase += sweep_speed * delta
	var rocks := Asteroid.find_near(get_tree(), ship.global_position, max_range + emitter_length)

	if rocks.is_empty():
		return

	var half_band := deg_to_rad(band_degrees) * 0.5

	for i in emitters.size():
		var emitter := emitters[i]
		var sweep_angle := get_sweep_angle(i)

		for ray in rays_per_frame:
			var from := emitter.to_global(Vector2(0.0, randf_range(-emitter_length, emitter_length) * 0.5))
			var angle := emitter.global_rotation + sweep_angle + randf_range(-half_band, half_band)
			var to := from + Vector2.from_angle(angle) * max_range
			_scan_ray(rocks, from, to)


func is_working() -> bool:
	return ship != null and not ship.freeze and can_process()


# Angle of a side's scan line from its emitter's axis, in radians. The two sides sweep out of step.
func get_sweep_angle(side: int) -> float:
	return sin(_phase + side * PI) * deg_to_rad(wedge_degrees) * 0.5


func _scan_ray(rocks: Array[Asteroid], from: Vector2, to: Vector2) -> void:
	for rock in rocks:
		if not is_instance_valid(rock) or not rock.may_cross(from, to):
			continue

		var hits := rock.get_cells_on_ray(from, to)

		if hits.is_empty():
			continue

		var crossed: Array[Vector2i] = []

		for hit in hits:
			crossed.append(hit["cell"])

		rock.mark_scanned(crossed)

		if precise:
			rock.reveal_ore_cells(crossed)
		else:
			rock.add_heat(crossed)

		Scanner.mark_full_find(rock, full_coverage)

		if rock.scan_found_ore:
			readout_rocks[rock] = readout_linger


# --- What ScanReadout asks


func get_progress(rock: Asteroid) -> float:
	return clampf(rock.get_scan_coverage() / full_coverage, 0.0, 1.0)


func is_fully_scanned(rock: Asteroid) -> bool:
	return rock.get_scan_coverage() >= full_coverage


func get_probable_ores(rock: Asteroid) -> Array[int]:
	return Scanner.guess_ores(rock)


func get_found_value(rock: Asteroid) -> float:
	return Scanner.get_value_of_found_ore(rock)


# --- Look


# Per side: the wedge's edges, faint, then the scan line with a short afterglow, fading out.
func _draw() -> void:
	if not is_working():
		return

	var half_wedge := deg_to_rad(wedge_degrees) * 0.5

	for i in emitters.size():
		var emitter := emitters[i]
		var origin := emitter.position
		var axis := emitter.rotation
		var edge := color
		edge.a = 0.08
		_draw_fading_ray(origin, axis - half_wedge, edge, 1.0)
		_draw_fading_ray(origin, axis + half_wedge, edge, 1.0)

		var sweep_angle := get_sweep_angle(i)
		var direction := signf(cos(_phase + i * PI)) # Which way the line is moving

		for j in range(afterglow_lines, 0, -1):
			var angle := sweep_angle - direction * deg_to_rad(afterglow_spacing_degrees) * j

			if absf(angle) > half_wedge:
				continue

			var glow := color
			glow.a = 0.16 * (1.0 - float(j) / (afterglow_lines + 1))
			_draw_fading_ray(origin, axis + angle, glow, 2.0)

		var line := color
		line.a = 0.45
		_draw_fading_ray(origin, axis + sweep_angle, line, 2.0)


# A line from the emitter along this angle, solid up to fade_start of the range, then fading out.
func _draw_fading_ray(origin: Vector2, angle: float, line_color: Color, width: float) -> void:
	var direction := Vector2.from_angle(angle)
	var solid := max_range * fade_start
	var points := PackedVector2Array([origin, origin + direction * solid])
	var colors := PackedColorArray([line_color, line_color])

	for i in range(1, FADE_STEPS + 1):
		var distance := lerpf(solid, max_range, float(i) / FADE_STEPS)
		var fade := clampf(inverse_lerp(max_range, solid, distance), 0.0, 1.0)
		var faded := line_color
		faded.a *= fade * fade
		points.append(origin + direction * distance)
		colors.append(faded)

	draw_polyline_colors(points, colors, width)
