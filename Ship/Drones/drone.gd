class_name Drone
extends Node2D

# A mule: a small drone from a mule bay (MuleBayRoom). Its jobs come from the ship's DroneControl.
# - FETCH: fly to a loose chunk, latch on, and tow it into the ship's mouth. The chunk stays a real
#   body: the mule pushes it with a capped force, so a heavy chunk comes slowly. If it stops getting
#   closer for a while (stuck on a rock, too heavy), the mule lets go and DroneControl skips that
#   chunk for a bit. Once the chunk is lined up just in front of the open mouth and drifting in, the
#   mule lets go (hand-off): the chunk drifts in on its own, or the player gobbles it, and nothing
#   pulls it away. Doors shut, or an arm across the way in: the mule parks the chunk in front of the
#   mouth, still relative to the ship, and lets go after PARK_TIME.
# - MINE: fly to a marked cell and drill it out. Drilling time grows with the cell's hardness, like
#   the plasma gun. Gems are never drilled.
# - RETURN: back through the bay's hatch, onto its pad.
# Mules aren't physics bodies: they fly over the rocks (drawn above them, with a shadow) and never
# collide, so the player never loses one to a bump. They wear out as they work (wear, 0 to 1).

enum Job { NONE, FETCH, MINE, RETURN }

const LAUNCH_SPEED: float = 30.0 # px/s out of the hatch
const MAX_SPEED: float = 160.0 # px/s relative to what it's flying to, close by
const FAR_SPEED_PER_PX: float = 0.25 # px/s added per px of distance: a mule far away hurries back
const ACCELERATION: float = 260.0 # px/s²
const TOW_FORCE: float = 900.0 # Most force on a towed chunk
const TOW_SPEED: float = 45.0 # px/s toward the mouth, relative to the ship
const DRILL_TIME: float = 0.9 # s per soft-rock cell. Times the cell's hardness
const WEAR_PER_SECOND: float = 1.0 / 400.0 # While working. About 7 minutes of work per mule
const RECALL_RANGE: float = 2400.0 # px from the ship: farther, it comes home
const STUCK_TIME: float = 5.0 # s without getting closer before letting go of a chunk
const PARK_TIME: float = 2.5 # s holding a chunk in front of the mouth (doors shut, arm in the way) before letting go
const HANDOFF_DISTANCE: float = 40.0 # px between the chunk's front edge and the door line to let go
const HANDOFF_SPEED: float = 15.0 # px/s the chunk must already drift in at, relative to the ship
const HANDOFF_SKIP: float = 6.0 # s mules leave a handed-off chunk alone (time to drift in)
const TEXEL: float = 2.0

var bay: MuleBayRoom
var velocity := Vector2.ZERO
var wear: float = 0.0
var job: Job = Job.NONE
var chunk: Asteroid # FETCH
var is_towing: bool = false
var rock: Asteroid # MINE
var cell := Vector2i.ZERO

var _tow_stage: int = -1 # DroneControl.TowStage of the last frame: a new leg resets the stuck timer
var _best_distance: float = INF
var _stuck_left: float = STUCK_TIME
var _waiting_left: float = PARK_TIME
var _age: float = 0.0


func _ready() -> void:
	z_index = 20 # Over the rocks: it flies over them


func _physics_process(delta: float) -> void:
	_age += delta

	if bay == null or not is_instance_valid(bay) or not bay.is_inside_tree():
		queue_free()
		return

	var ship := bay.ship_rooms.ship

	if job != Job.RETURN and global_position.distance_to(ship.global_position) > RECALL_RANGE:
		go_home()

	match job:
		Job.FETCH:
			_fetch(delta)
		Job.MINE:
			_mine(delta)
		_:
			_return(delta)

	global_position += velocity * delta
	queue_redraw()

	if wear >= 1.0:
		_let_go()
		bay.lose(self)


# Its bay is gone: drops its job and disappears, without landing anywhere.
func detach() -> void:
	_let_go()
	job = Job.NONE
	bay = null
	set_physics_process(false)
	queue_free()


func is_idle() -> bool:
	return job == Job.NONE


func fetch(target: Asteroid) -> void:
	_let_go()
	job = Job.FETCH
	chunk = target
	_reset_progress()


func mine(target: Asteroid, target_cell: Vector2i) -> void:
	_let_go()
	job = Job.MINE
	rock = target
	cell = target_cell


func go_home() -> void:
	_let_go()
	job = Job.RETURN


# Done with the job: DroneControl gives it another, or sends it home.
func _finish() -> void:
	_let_go()
	job = Job.NONE


func _let_go() -> void:
	is_towing = false
	chunk = null
	rock = null


func _reset_progress() -> void:
	_tow_stage = -1
	_best_distance = INF
	_stuck_left = STUCK_TIME
	_waiting_left = PARK_TIME


# --- Jobs


func _fetch(delta: float) -> void:
	if not _is_chunk_valid():
		_finish()
		return

	var hangar := bay.ship_rooms.ship.get_node_or_null("Hangar") as Hangar

	if hangar == null:
		_finish()
		return

	if hangar.get_chunks_inside().has(chunk):
		chunk = null
		_finish() # In the hold: the rooms and the grinder take it from here
		return

	var center := chunk.get_global_center()

	if not is_towing:
		if _fly_to(center, chunk.linear_velocity, delta) < chunk.cell_size * 1.5:
			is_towing = true
			_reset_progress()

		return

	# Latched: ride on the chunk and push it toward the mouth.
	global_position = center
	velocity = chunk.linear_velocity
	wear += WEAR_PER_SECOND * delta

	var ship := bay.ship_rooms.ship
	var leg := bay.ship_rooms.drone_control.get_tow_goal(chunk, hangar) # Around the hull, not through it
	var goal: Vector2 = leg.point

	if leg.stage != _tow_stage:
		if leg.stage != DroneControl.TowStage.WAIT and _tow_stage != DroneControl.TowStage.WAIT:
			_waiting_left = PARK_TIME # A new leg; going in and out of WAIT doesn't reset the wait

		_tow_stage = leg.stage
		_best_distance = INF
		_stuck_left = STUCK_TIME

	var to_goal := goal - center
	var distance := to_goal.length()
	# The ship's own speed, not the speed of a point on the hull: a spinning ship would fling the chunk.
	var wanted := ship.linear_velocity + to_goal / maxf(distance, 0.001) * minf(TOW_SPEED, distance * 0.8)
	var force := (wanted - chunk.linear_velocity) * chunk.mass * 2.0
	chunk.apply_central_force(force.limit_length(TOW_FORCE))

	if leg.stage == DroneControl.TowStage.IN and hangar.open_amount > 0.9 and _is_drifting_in(hangar):
		_hand_off()
		return

	# Waiting at the mouth (doors shut, or an arm in the way): only for so long.
	var is_waiting: bool = leg.stage == DroneControl.TowStage.WAIT or hangar.open_amount <= 0.9 and leg.stage == DroneControl.TowStage.IN

	if is_waiting and distance < 20.0:
		_waiting_left -= delta

		if _waiting_left <= 0.0:
			_give_up_on_chunk()

		return

	if distance < _best_distance - 4.0:
		_best_distance = distance
		_stuck_left = STUCK_TIME
		return

	_stuck_left -= delta

	if _stuck_left <= 0.0:
		_give_up_on_chunk()


func _give_up_on_chunk() -> void:
	var control := bay.ship_rooms.drone_control

	if control != null and chunk != null:
		control.skip_chunk(chunk)

	chunk = null
	_finish()


# Lined up just in front of the mouth, already moving into it.
func _is_drifting_in(hangar: Hangar) -> bool:
	var ship := bay.ship_rooms.ship
	var at := ship.to_local(chunk.get_global_center())

	if absf(at.y) >= hangar.doorway_half_width:
		return false

	if at.x - chunk.get_bound_radius() - hangar.door_line_x > HANDOFF_DISTANCE:
		return false

	var drift := (chunk.linear_velocity - ship.linear_velocity).rotated(-ship.global_rotation)
	return drift.x < -HANDOFF_SPEED


func _hand_off() -> void:
	var control := bay.ship_rooms.drone_control

	if control != null:
		control.skip_chunk(chunk, HANDOFF_SKIP)

	chunk = null
	_finish()


func _is_chunk_valid() -> bool:
	return chunk != null and is_instance_valid(chunk) and not chunk.is_queued_for_deletion() and chunk.is_in_group(Asteroid.GROUP)


func _mine(delta: float) -> void:
	if rock == null or not is_instance_valid(rock) or rock.is_queued_for_deletion() or not rock.cells.has(cell):
		_finish()
		return

	if CellMaterials.is_gem(rock.cells[cell]):
		_finish()
		return

	var target := rock.get_cell_global_position(cell)

	if _fly_to(target, rock.get_velocity_at(target), delta) > rock.cell_size:
		return

	wear += WEAR_PER_SECOND * delta

	if not rock.add_damage(cell, delta / (DRILL_TIME * rock.get_hardness(cell))):
		return

	var dust := rock.get_cell_color(cell)
	Fx.spawn_vaporize(PackedVector2Array([target]), Vector2.from_angle(randf() * TAU), dust, rock.get_velocity_at(target))
	rock.remove_cell(cell)
	var control := bay.ship_rooms.drone_control

	if control != null:
		control.unmark(rock, cell)

	_finish()


func _return(delta: float) -> void:
	var ship := bay.ship_rooms.ship
	var hatch := bay.get_hatch()
	var hatch_velocity := ship.linear_velocity + (hatch - ship.global_position).orthogonal() * -ship.angular_velocity

	if _fly_to(hatch, hatch_velocity, delta) < TEXEL * 3.0:
		bay.land(self)


# Steers toward `target`, which moves at `target_velocity`, and arrives there at that speed.
# Returns the distance left.
func _fly_to(target: Vector2, target_velocity: Vector2, delta: float) -> float:
	var to_target := target - global_position
	var distance := to_target.length()
	var cruise := minf(MAX_SPEED + distance * FAR_SPEED_PER_PX, MAX_SPEED * 4.0)
	var speed := minf(cruise, sqrt(2.0 * ACCELERATION * distance))
	var wanted := target_velocity + to_target / maxf(distance, 0.001) * speed
	velocity = velocity.move_toward(wanted, ACCELERATION * 2.0 * delta)
	return distance


# --- Look


# A shadow below, a square body with four rotors, a status light. Sparks while drilling, a latch
# ring while towing.
func _draw() -> void:
	var shadow := Vector2(3.0, 4.0)
	draw_rect(Rect2(shadow - Vector2.ONE * 3.0, Vector2.ONE * 6.0), Color(0.0, 0.0, 0.0, 0.35))

	var body := Color(0.62, 0.6, 0.55).lerp(Color(0.89, 0.33, 0.11), wear)
	draw_rect(Rect2(-Vector2.ONE * 3.0, Vector2.ONE * 6.0), Color(0.06, 0.055, 0.07))
	draw_rect(Rect2(-Vector2.ONE * 2.0, Vector2.ONE * 4.0), body)

	for corner in [Vector2(-3, -3), Vector2(3, -3), Vector2(-3, 3), Vector2(3, 3)]:
		var spin := 0.5 + 0.5 * sin(_age * 40.0 + corner.x)
		draw_rect(Rect2(corner - Vector2.ONE, Vector2.ONE * TEXEL), Color(0.85, 0.85, 0.9, spin))

	var light := Color(1.0, 0.85, 0.35) if job == Job.FETCH else Color(0.45, 0.95, 0.55) if job == Job.MINE else Color(0.6, 0.6, 0.65)

	if fmod(_age, 0.8) < 0.4:
		draw_rect(Rect2(-Vector2.ONE * 0.5 * TEXEL, Vector2.ONE * TEXEL), light)

	if is_towing:
		draw_arc(Vector2.ZERO, 6.0, 0.0, TAU, 12, Color(1.0, 0.85, 0.35, 0.7), 1.0)

	if job == Job.MINE and rock != null and is_instance_valid(rock) and rock.cells.has(cell) and global_position.distance_to(rock.get_cell_global_position(cell)) <= rock.cell_size:
		for i in 2:
			var spark := Vector2.from_angle(_age * 23.0 + i * 2.5) * (3.0 + fmod(_age * 30.0 + i * 3.0, 4.0))
			draw_rect(Rect2(spark, Vector2.ONE * TEXEL), Color(1.0, 0.85, 0.45))
