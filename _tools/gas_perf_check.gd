extends Node2D

# Run this scene (F6): fills a GasField the way a few big pockets venting at once would, and prints
# the frame cost every second. For tuning GasField. Close it when done.

const VENTS: int = 8 # Pockets venting at once
const UNITS_PER_VENT: float = 40.0
const DURATION: float = 20.0 # s of measuring

var _field: GasField
var _time: float = 0.0
var _second: float = 0.0
var _frames: int = 0
var _worst_frame: float = 0.0
var _last_tick: int = 0
var _step_usec: Dictionary[String, int] = {}
var _steps: int = 0


func _ready() -> void:
	var camera := Camera2D.new()
	add_child(camera)
	await get_tree().create_timer(1.0).timeout # Lets the log capture attach first
	_field = GasField.get_for(self)
	await get_tree().process_frame

	for i in VENTS:
		var at := Vector2.from_angle(TAU * i / VENTS) * 220.0
		var vent := GasField.Vent.new()
		vent.rock = weakref(self) # Not a rock: the vent stays where it was put
		vent.last_position = at
		vent.last_direction = at.normalized()
		vent.gas = CellMaterials.Id.VITRIOL if i % 3 == 0 else CellMaterials.Id.METHANE
		vent.units_left = UNITS_PER_VENT
		vent.rate = UNITS_PER_VENT / GasField.MAX_VENT_TIME
		_field._vents.append(vent)

	_field.set_physics_process(false) # Driven from here, step by step, to time each part
	_last_tick = Time.get_ticks_usec()
	print("gas_perf_check: %d vents of %d units" % [VENTS, UNITS_PER_VENT])


func _physics_process(delta: float) -> void:
	if _field == null or _last_tick == 0:
		return

	_time_step("vents", _field._run_vents.bind(delta))
	_time_step("move", _field._move_puffs.bind(delta))
	_time_step("hiss", _field._hiss.bind(delta))
	_time_step("corrode", _field._corrode_ships.bind(delta))
	_field.queue_redraw()
	_steps += 1


func _time_step(step: String, call: Callable) -> void:
	var start := Time.get_ticks_usec()
	call.call()
	_step_usec[step] = _step_usec.get(step, 0) + Time.get_ticks_usec() - start


func _process(delta: float) -> void:
	if _field == null or _last_tick == 0:
		return

	var now := Time.get_ticks_usec()
	_worst_frame = maxf(_worst_frame, (now - _last_tick) / 1000.0)
	_last_tick = now
	_time += delta
	_second += delta
	_frames += 1

	if _second < 1.0:
		return

	print("gas_perf_check: t=%2d s  fps=%3d  worst frame=%5.1f ms  physics=%5.2f ms  process=%5.2f ms  draw calls=%d  primitives=%d  puffs=%d" % [
		roundi(_time),
		_frames,
		_worst_frame,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		_field.get_puff_count() if _field.has_method(&"get_puff_count") else _field.puffs.size(),
	])
	var parts := PackedStringArray()

	for step in _step_usec:
		parts.append("%s %.2f ms" % [step, _step_usec[step] / 1000.0 / maxi(_steps, 1)])

	print("gas_perf_check:    per physics step: %s  (field drawn: %s)" % [", ".join(parts), _field.visible])
	_step_usec.clear()
	_steps = 0
	_field.visible = _time < DURATION * 0.5 # Second half: not drawn, to tell drawing from the rest
	_second = 0.0
	_frames = 0
	_worst_frame = 0.0

	if _time >= DURATION:
		print("gas_perf_check: done")
		_field.visible = true
		set_process(false)
