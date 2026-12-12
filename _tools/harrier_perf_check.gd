extends Node

# Dev tool: profiles the Kestrel Harrier (the cherry-picker) in the real field, with the Kestrel
# cockpit. Parks the ship in front of the nearest big rock, pulses the discombobulator every
# PULSE_INTERVAL and holds the magnetic picker, the way a player works a rock. Prints the frame
# cost every second, with the Harrier's own systems timed apart. Run this scene on its own (F6).
# Changes nothing in the save.

const SETTLE_TIME: float = 4.0 # s for the field to load around the ship
const PULSE_INTERVAL: float = 1.7 # s
const STAND_OFF: float = 70.0 # px from the rock's surface to the mouth
const SMALL_CHUNK: int = 4 # cells. Chunks this small are counted apart

@export_file("*.tscn") var hull_path: String = "res://Ship/Hulls/harrier.tscn"
@export var work_rock: bool = true # Pulses and holds the picker. Off: the ship just sits there
@export var ablate: bool = false # Pauses and hides each part of the scene in turn first, to see what costs frame time
@export var duration: float = 25.0 # s of measuring

var _field: Node
var _ship: RigidBody2D
var _hangar: Hangar
var _disco: Discombobulator
var _picker: MagneticPicker
var _parked_at: Transform2D
var _time: float = 0.0
var _measuring: bool = false
var _next_pulse: float = 0.0

# Per second
var _second: float = 0.0
var _frames: int = 0
var _steps: int = 0
var _worst_frame: float = 0.0
var _last_tick: int = 0
var _process_ms: float = 0.0
var _physics_ms: float = 0.0
var _usec: Dictionary[String, int] = {}
var _pulses: int = 0


func _ready() -> void:
	_field = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(_field, load(hull_path))
	Cockpit.swap_in(_field, &"kestrel")
	add_child(_field)
	_ship = _field.get_node(NodePath(FieldShip.PLAYER_NAME))
	_hangar = _ship.get_node("Hangar")

	if work_rock:
		_disco = (_ship.get_node("Hardpoints") as ShipHardpoints).get_weapon(0) as Discombobulator
		_picker = (_ship.get_node("SoftPoints") as ShipSoftPoints).get_module(2) as MagneticPicker

	print("harrier_perf_check: discombobulator %s, picker %s" % [_disco != null, _picker != null])

	# The run starts behind the loading screen (DropLoader), the game paused until the field is in
	while get_tree().paused or _field.get_children().any(func(child: Node) -> bool: return child is DropLoader):
		await get_tree().process_frame

	print("harrier_perf_check: loading screen gone after %.1f s" % (Time.get_ticks_msec() / 1000.0))
	await get_tree().create_timer(SETTLE_TIME).timeout
	_park()
	_hangar.is_open = true

	if _picker != null:
		_picker._on_hold_started()
		_picker.set_physics_process(false) # Driven from here, to time it

	if work_rock:
		_hangar.set_physics_process(false)

	_last_tick = Time.get_ticks_usec()

	if ablate:
		await _ablate()

	_measuring = true
	_last_tick = Time.get_ticks_usec()


# Pauses and hides each part of the scene in turn, and reports how much frame time that saved.
# Frame time from our own clock, averaged; a fresh baseline right before each part cancels drift.
func _ablate() -> void:
	var parts: Array[Node] = []
	var roots: Array[Node] = [_field, _field.get_node("HUD"), _field.get_node("HUD/Cockpit"), _ship]

	for root in roots:
		for child in root.get_children():
			if not roots.has(child):
				parts.append(child)

	await get_tree().create_timer(3.0).timeout # Lets the field finish loading around the parked ship

	for part in parts:
		var baseline := await _sample_process(0.6)
		var mode := part.process_mode
		var item := part as CanvasItem
		var layer := part as CanvasLayer
		part.process_mode = Node.PROCESS_MODE_DISABLED

		if item != null:
			item.visible = false

		if layer != null:
			layer.visible = false

		await get_tree().create_timer(0.15).timeout
		var without := await _sample_process(0.6)
		part.process_mode = mode

		if item != null:
			item.visible = true

		if layer != null:
			layer.visible = true

		await get_tree().create_timer(0.15).timeout

		if baseline.y - without.y > 0.7:
			print("harrier_perf_check: without %s: frame -%4.1fms (%4.1f -> %4.1f)" % [_field.get_path_to(part), baseline.y - without.y, baseline.y, without.y])

	print("harrier_perf_check: ablation done")


# Average process ms (x) and frame ms (y) over `seconds`.
func _sample_process(seconds: float) -> Vector2:
	var process_ms := 0.0
	var frames := 0
	var start := Time.get_ticks_usec()

	while Time.get_ticks_usec() - start < seconds * 1000000.0:
		await get_tree().process_frame
		process_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		frames += 1

	return Vector2(process_ms / frames, (Time.get_ticks_usec() - start) / 1000.0 / frames)


# In front of the nearest big rock, mouth toward it, still.
func _park() -> void:
	var best: Asteroid = null
	var best_distance := INF

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or rock.cells.size() < 400:
			continue

		var distance := rock.get_global_center().distance_to(_ship.global_position)

		if distance < best_distance:
			best = rock
			best_distance = distance

	if best == null:
		print("harrier_perf_check: no big rock near the ship")
		return

	var surface := best.get_closest_point(_ship.global_position)
	var toward := (best.get_global_center() - surface).normalized()
	var muzzle_x := _disco.muzzle.global_position.distance_to(_ship.global_position) if _disco != null else 60.0
	_ship.global_position = surface - toward * (muzzle_x + STAND_OFF)
	_ship.global_rotation = toward.angle()
	_parked_at = _ship.global_transform
	_ship.linear_velocity = Vector2.ZERO
	_ship.angular_velocity = 0.0
	print("harrier_perf_check: %s parked by a rock of %d cells, %d rocks in the field" % [hull_path.get_file(), best.cells.size(), get_tree().get_nodes_in_group(Asteroid.GROUP).size()])


func _physics_process(delta: float) -> void:
	if not _measuring:
		return

	# Keeps the ship where it was parked: only the rock and the chunks move
	_ship.linear_velocity = Vector2.ZERO
	_ship.angular_velocity = 0.0

	if work_rock:
		_time_step("hangar", _hangar._physics_process.bind(delta))

	if _picker != null:
		_time_step("picker", _picker._physics_process.bind(delta))

	if _disco != null and _time >= _next_pulse:
		_next_pulse = _time + PULSE_INTERVAL
		_time_step("pulse", _timed_pulse)
		_pulses += 1

	_steps += 1
	_physics_ms += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0


# Discombobulator._pulse(), step by step, each step timed.
func _timed_pulse() -> void:
	var start := Time.get_ticks_usec()
	var from := _disco.muzzle.global_position
	var forward := _disco.get_forward()
	var half := deg_to_rad(_disco.cone_degrees) * 0.5
	var hits: Array[Dictionary] = []

	for rock in Asteroid.find_near(get_tree(), from + forward * _disco.max_range * 0.5, _disco.max_range * 0.5):
		if not rock.freeze and rock.cells.size() > 1:
			_disco._collect_surface_cells(rock, from, forward, half, hits)

	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["distance"] < b["distance"])
	_lap("p_collect", start)
	var strength := _disco.pulse_strength

	for hit in hits.slice(0, _disco.max_cells_per_pulse):
		var rock: Asteroid = hit["rock"]
		var cell: Vector2i = hit["cell"]

		if not is_instance_valid(rock) or not rock.cells.has(cell) or rock.cells.size() <= 1:
			continue

		if rock.add_damage(cell, strength / rock.get_hardness(cell)):
			var t := Time.get_ticks_usec()
			var at := rock.get_cell_global_position(cell)
			var out_of_rock := rock.get_outward_direction([cell], 2)
			_lap("p_outward", t)
			t = Time.get_ticks_usec()
			rock.damage.erase(cell)
			var chunk := rock.detach_cells([cell], rock.get_velocity_at(at) + out_of_rock * _disco.drift_speed, true)
			_lap("p_detach", t)
			_usec["p_count"] = _usec.get("p_count", 0) + int(chunk != null)

	# What the deferred pass will cost: the rock's split, band, textures and shapes
	var t2 := Time.get_ticks_usec()

	for rock in Asteroid.find_near(get_tree(), from + forward * _disco.max_range * 0.5, _disco.max_range * 0.5):
		if rock._changes_pending:
			rock._apply_cell_changes()

	_lap("p_apply", t2)


func _lap(step: String, start: int) -> void:
	_usec[step] = _usec.get(step, 0) + Time.get_ticks_usec() - start


func _time_step(step: String, step_call: Callable) -> void:
	var start := Time.get_ticks_usec()
	step_call.call()
	_usec[step] = _usec.get(step, 0) + Time.get_ticks_usec() - start


func _process(delta: float) -> void:
	if not _measuring:
		return

	var now := Time.get_ticks_usec()
	_worst_frame = maxf(_worst_frame, (now - _last_tick) / 1000.0)
	_last_tick = now
	_time += delta
	_second += delta
	_frames += 1
	_process_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0

	if _second < 1.0:
		return

	_report()

	if _time >= duration:
		_measuring = false
		print("harrier_perf_check: done")
		get_tree().quit()


func _report() -> void:
	var rocks := 0
	var small := 0
	var processing := 0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null:
			continue

		rocks += 1

		if rock.cells.size() <= SMALL_CHUNK:
			small += 1

		if rock.is_processing():
			processing += 1

	# One find_near, as every scan does it
	var start := Time.get_ticks_usec()

	for _i in 20:
		Asteroid.find_near(get_tree(), _ship.global_position, 100.0)

	var find_near_usec := (Time.get_ticks_usec() - start) / 20.0
	var steps := maxi(_steps, 1)

	print("harrier_perf_check: t=%2d fps=%3d worst=%5.1fms process=%5.2fms physics=%5.2fms | hangar=%4.0fus picker=%4.0fus pulse=%5.0fus x%d | rocks=%d small=%d processing=%d find_near=%4.0fus | active=%d pairs=%d draws=%d nodes=%d held=%d locked=%d" % [
		roundi(_time),
		_frames,
		_worst_frame,
		_process_ms / _frames,
		_physics_ms / steps,
		_usec.get("hangar", 0) / float(steps),
		_usec.get("picker", 0) / float(steps),
		_usec.get("pulse", 0) / float(maxi(_pulses, 1)),
		_pulses,
		rocks,
		small,
		processing,
		find_near_usec,
		Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
		Performance.get_monitor(Performance.PHYSICS_2D_COLLISION_PAIRS),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		_picker.held.size() if _picker != null else 0,
		_picker.get_locked_count() if _picker != null else 0,
	])

	if _usec.has("p_count"):
		print("harrier_perf_check:   pulse breakdown: collect=%5.0fus outward=%5.0fus detach=%5.0fus (%d cells, %4.0fus each) apply=%5.0fus" % [
			_usec.get("p_collect", 0), _usec.get("p_outward", 0), _usec.get("p_detach", 0), _usec["p_count"], _usec.get("p_detach", 0) / float(_usec["p_count"]), _usec.get("p_apply", 0)])

	_second = 0.0
	_frames = 0
	_steps = 0
	_worst_frame = 0.0
	_process_ms = 0.0
	_physics_ms = 0.0
	_usec.clear()
	_pulses = 0
