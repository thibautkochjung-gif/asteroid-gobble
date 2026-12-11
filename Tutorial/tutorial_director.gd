class_name TutorialDirector
extends Node

# Teaches in the field, on the objective strip at the top of the cockpit (TutorialStrip):
# - during the shakedown run (GameState.is_shakedown): the steps of ShakedownLesson, one at a time;
# - on every other run: the one-off event tips (FieldTips), and one line about a hull on its first
#   sortie.
# It only reads the game and shows text and brackets (TutorialMarkers). It never moves the ship
# or changes a setting, so a lesson can't break a run.
#
# Facts: what the player has done so far, latched (counts and times that only grow). A step is done
# when its fact reaches the goal (TutorialStep), so a step done before it's asked is skipped when
# its turn comes. During the shakedown the facts live in GameState.shakedown_facts: after a wreck
# (GameState.restart_shakedown) the player isn't asked to fly around again.
# Stuck on a step for HINT_DELAY s (or the step's own hint_delay): its hint shows under it.
#
# Made by RunLink. process_mode ALWAYS: it has to see the ship menu (J) open, and the menu pauses
# the tree. Everything else waits while the tree is paused (the drop loader pauses it too).

const Fact := TutorialStep.Fact
const Marker := TutorialStep.Marker
const CALLSIGN: String = "DISPATCH"
const LAYER: int = 3 # Over the HUD (2), under the ship menu (10)
const START_DELAY: float = 1.5 # s of play before the first line
const HINT_DELAY: float = 45.0 # s on a step before its hint shows
const TICK_TIME: float = 0.9 # s the tick shows before the next step
const TIP_TIME: float = 7.0 # s a tip stays up
const SLOW_CHECK_INTERVAL: float = 0.5 # s between the costlier checks
const ROCK_SEARCH_INTERVAL: float = 1.0 # s between two looks for a rock to mark
const SETTLE_SPEED: float = 3.0 # px/s. Slower, with the spin below, the ship is stopped
const SETTLE_SPIN: float = 0.05 # rad/s
const NEAR_ROCK_DISTANCE: float = 250.0 # px from the rock's edge
const MATCH_SPEED: float = 5.0 # px/s between ship and rock
const MATCH_REACH: float = 450.0 # px from the rock's edge. Farther, a matched drift doesn't count
const NEAR_SLOT_DISTANCE: float = 600.0 # px from the slot
const SLOT_MARKER_RADIUS: float = 70.0 # px around the slot for the brackets
const ROCK_SEARCH_RADIUS: float = 3000.0 # px from the ship
const ROCK_MIN_RADIUS: float = 40.0 # px. A rock to mark is at least this big...
const ROCK_MAX_RADIUS: float = 160.0 # ...and at most this big
const LASER_CHUNK_WINDOW: float = 0.6 # s after a laser shot when a new chunk is the laser's (not counted as the drill's)
const TOP_UP_RATIO: float = 0.15 # Shakedown: tanks below this get filled for free
const HOLD_TAB: int = 2 # ShipMenu's Hold tab

var run_link: RunLink # Set before add_child()

var ship: RigidBody2D
var rooms: ShipRooms
var hardpoints: ShipHardpoints
var soft_points: ShipSoftPoints
var hangar: Hangar
var grinder: Grinder
var computer: ShipComputer
var damage: ShipDamage
var dispatch: MothershipDispatch
var ship_menu: ShipMenu
var ship_mass: ShipMass
var speed_fx: SpeedFx
var cockpit: Cockpit
var strip: TutorialStrip
var markers: TutorialMarkers
var tips: FieldTips

var _is_ready: bool = false
var _play_time: float = 0.0
var _facts: Dictionary = {} # Fact -> value. Also "seen_<step id>" for info lines and interjections shown
var _chunks_seen: Dictionary[int, bool] = {} # Instance ids of chunks counted into the hold
var _laser_was_firing: bool = false
var _last_laser_time: float = -INF
var _was_bolted: bool = false
var _racks_connected: Dictionary[int, bool] = {} # ChargeRack instance ids whose detonated is connected
var _rock: Asteroid # The rock the lesson points at
var _rock_timer: float = 0.0
var _slow_timer: float = 0.0

# The lesson
var _steps: Array[TutorialStep] = []
var _interjections: Array[TutorialStep] = []
var _index: int = -1
var _step_time: float = 0.0
var _step_start_value: float = 0.0 # The step's fact when it showed, for counts_from_start steps
var _tick_left: float = 0.0
var _info_left: float = 0.0
var _is_info_showing: bool = false
var _hint_shown: bool = false
var _interjection: TutorialStep # Showing over the current step, or null
var _switched_to_hold: bool = false

# Tips
var _tip_queue: Array[Dictionary] = [] # { "id", "text" }, oldest first
var _queued: Dictionary[String, bool] = {}
var _tip_left: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup.call_deferred() # After the ship and the cockpit are ready


func _setup() -> void:
	rooms = run_link.ship_rooms
	hardpoints = run_link.hardpoints
	damage = run_link.ship_damage
	dispatch = run_link.dispatch
	soft_points = run_link.get_soft_points()
	ship = rooms.get_parent() as RigidBody2D
	hangar = ship.get_node_or_null(^"Hangar") as Hangar
	grinder = ship.get_node_or_null(^"Grinder") as Grinder
	computer = ship.get_node_or_null(^"Computer") as ShipComputer
	ship_mass = ship.get_node_or_null(^"ShipMass") as ShipMass
	var scene := run_link.get_parent()
	ship_menu = scene.get_node_or_null(^"ShipMenu") as ShipMenu
	speed_fx = scene.get_node_or_null(^"SpeedFx") as SpeedFx
	cockpit = get_tree().get_first_node_in_group(&"cockpit") as Cockpit

	var layer := CanvasLayer.new()
	layer.name = "TutorialLayer"
	layer.layer = LAYER
	add_child(layer)
	markers = TutorialMarkers.new()
	markers.cockpit = cockpit
	layer.add_child(markers)
	strip = TutorialStrip.new()
	strip.cockpit = cockpit
	layer.add_child(strip)

	if cockpit != null:
		markers.color = strip.cockpit.get_contracts_style().get("strip", markers.color)

	get_tree().node_added.connect(_on_node_added)
	dispatch.docking_started.connect(_set_fact.bind(Fact.DOCKED, 1.0))

	if GameState.is_shakedown:
		_facts = GameState.shakedown_facts # The same dictionary: kept over a respawn
		_steps = ShakedownLesson.get_steps()
		_interjections = ShakedownLesson.get_interjections()
	else:
		tips = FieldTips.new()
		tips.director = self
		tips.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(tips)

	_is_ready = true


func _process(delta: float) -> void:
	if not _is_ready:
		return

	if get_tree().paused:
		_check_ship_menu()
		return

	_play_time += delta
	_update_facts(delta)

	if _play_time < START_DELAY:
		return

	if not _steps.is_empty():
		_run_lesson(delta)
	elif not GameState.is_shakedown:
		_run_tips(delta)

	_update_markers()


# --- Tips (FieldTips calls this)


func queue_tip(id: String, text: String) -> void:
	if not GameState.should_tip(id) or _queued.has(id):
		return

	_queued[id] = true
	_tip_queue.append({ "id": id, "text": text })


func get_play_time() -> float:
	return _play_time


func _run_tips(delta: float) -> void:
	if _tip_left > 0.0:
		_tip_left -= delta

		if _tip_left <= 0.0:
			strip.clear()

		return

	if _tip_queue.is_empty():
		return

	var tip: Dictionary = _tip_queue.pop_front()
	GameState.mark_seen(tip.id)
	strip.show_line(CALLSIGN, tip.text)
	_tip_left = TIP_TIME


# --- The lesson


func _run_lesson(delta: float) -> void:
	if _index < 0:
		_go_to(0)
		return

	if _interjection != null:
		_info_left -= delta

		if _info_left <= 0.0:
			_interjection = null
			_show_current()

		return

	if _try_interjection():
		return

	var step := _steps[_index]
	_step_time += delta

	if _tick_left > 0.0:
		_tick_left -= delta

		if _tick_left <= 0.0:
			_go_to(_index + 1)

		return

	if step.is_info:
		_run_info(step, delta)
		return

	if _is_met(step):
		strip.tick()
		_tick_left = TICK_TIME
		return

	var hint_delay := step.hint_delay if step.hint_delay >= 0.0 else HINT_DELAY

	if not _hint_shown and _step_time >= hint_delay and not step.hint.is_empty():
		_hint_shown = true
		strip.show_hint(step.hint)


func _run_info(step: TutorialStep, delta: float) -> void:
	if not _is_info_showing:
		if _is_met(step):
			_is_info_showing = true
			_info_left = step.show_time
			strip.show_line(CALLSIGN, step.text)
		elif _step_time > step.max_wait:
			_go_to(_index + 1)

		return

	_info_left -= delta

	if _info_left <= 0.0:
		_facts["seen_%s" % step.id] = 1.0
		_go_to(_index + 1)


# Steps already done are passed over without showing.
func _go_to(index: int) -> void:
	_index = index
	_step_time = 0.0
	_tick_left = 0.0
	_hint_shown = false
	_is_info_showing = false
	_switched_to_hold = false

	if _index >= _steps.size():
		_steps.clear()
		strip.clear()
		markers.clear()
		return

	var step := _steps[_index]
	_step_start_value = _get_fact(step.check) if step.counts_from_start else 0.0

	if step.is_info and _facts.has("seen_%s" % step.id):
		_go_to(_index + 1)
		return

	if not step.is_info and _is_met(step):
		_go_to(_index + 1)
		return

	if step.is_info:
		strip.clear() # Shows once its fact comes
	else:
		strip.show_line(CALLSIGN, step.text, step.hint)


# Puts the current step back on the strip after an interjection.
func _show_current() -> void:
	var step := _steps[_index]

	if step.is_info and not _is_info_showing:
		strip.clear()
		return

	strip.show_line(CALLSIGN, step.text, step.hint)

	if _tick_left > 0.0:
		strip.tick()
	elif _hint_shown:
		strip.show_hint(step.hint)


func _try_interjection() -> bool:
	for line in _interjections:
		var seen_key := "seen_%s" % line.id

		if _facts.has(seen_key) or not _is_met(line):
			continue

		if _get_step_index(ShakedownLesson.get_interjection_start(line.id)) > _index:
			continue

		_facts[seen_key] = 1.0
		_interjection = line
		_info_left = line.show_time
		strip.show_line(CALLSIGN, line.text)
		return true

	return false


func _get_step_index(step_id: StringName) -> int:
	for i in _steps.size():
		if _steps[i].id == step_id:
			return i

	return 0


func _is_met(step: TutorialStep) -> bool:
	if step.check == Fact.NONE:
		return true

	var start := _step_start_value if step.counts_from_start else 0.0
	return _get_fact(step.check) - start >= step.goal


func _get_current_marker() -> Marker:
	if _interjection != null:
		return _interjection.marker

	if _index < 0 or _index >= _steps.size():
		return Marker.NONE

	var step := _steps[_index]

	if step.is_info and not _is_info_showing:
		return Marker.NONE

	return step.marker


func _update_markers() -> void:
	var marker := _get_current_marker() if not _steps.is_empty() else Marker.NONE

	match marker:
		Marker.ROCK:
			if _is_usable_rock(_rock):
				markers.point_at_rock(_rock)
			else:
				markers.clear()
		Marker.SLOT:
			var pickup := dispatch.get_pickup()

			if pickup != null:
				markers.point_at(pickup.get_marker_position(), SLOT_MARKER_RADIUS)
			else:
				markers.clear()
		_:
			markers.clear()


# J pressed on the "check the hold" step: the menu opens on the Hold tab.
func _check_ship_menu() -> void:
	if ship_menu == null or not ship_menu.visible:
		return

	var is_hold_step := not _steps.is_empty() and _index >= 0 and _index < _steps.size() and _steps[_index].check == Fact.HOLD_TAB

	if is_hold_step and not _switched_to_hold:
		_switched_to_hold = true
		ship_menu.show_tab(HOLD_TAB)

	if ship_menu.current_tab == HOLD_TAB:
		_set_fact(Fact.HOLD_TAB, 1.0)


# --- Facts


func _get_fact(fact: Fact) -> float:
	return float(_facts.get(fact, 0.0))


func _set_fact(fact: Fact, value: float) -> void:
	_facts[fact] = maxf(_get_fact(fact), value)


func _add_fact(fact: Fact, amount: float) -> void:
	_facts[fact] = _get_fact(fact) + amount


func _update_facts(delta: float) -> void:
	_update_flight(delta)

	if GameState.is_shakedown:
		_update_rock(delta)
		_update_rock_facts()

	_update_tools()
	_update_train()
	_slow_timer -= delta

	if _slow_timer > 0.0:
		return

	_slow_timer = SLOW_CHECK_INTERVAL
	var ore := 0.0

	for units: float in rooms.get_ore_aboard().values():
		ore += units

	_set_fact(Fact.ORE_UNITS, ore)

	if GameState.is_shakedown:
		_top_up_fuel()


func _update_flight(delta: float) -> void:
	# A press is enough: the flight steps teach the keys, not how long to hold them.
	if Input.is_action_just_pressed(&"forward_thrust"):
		_set_fact(Fact.FORWARD, 1.0)

	if Input.is_action_just_pressed(&"left_thrust"):
		_facts["strafe_left"] = 1.0

	if Input.is_action_just_pressed(&"right_thrust"):
		_facts["strafe_right"] = 1.0

	if _facts.has("strafe_left") and _facts.has("strafe_right"):
		_set_fact(Fact.STRAFE, 1.0)

	if Input.is_action_just_pressed(&"left_turn") or Input.is_action_just_pressed(&"right_turn"):
		_set_fact(Fact.TURN, 1.0)

	if computer != null and computer.order == ShipComputer.Order.MATCH and computer.target != null:
		_set_fact(Fact.MATCH_ORDERED, 1.0)

	if Input.is_action_just_pressed(&"kill_momentum"):
		_facts["kill_used"] = 1.0

	var is_still := ship.linear_velocity.length() < SETTLE_SPEED and absf(ship.angular_velocity) < SETTLE_SPIN

	if _facts.has("kill_used") and is_still:
		_set_fact(Fact.SETTLED, 1.0)


func _update_tools() -> void:
	var is_laser_firing := false

	for weapon in hardpoints.weapons:
		var drill := weapon as Drill

		if drill != null and drill.is_running:
			_set_fact(Fact.DRILL_ON, 1.0)

		var laser := weapon as Laser

		if laser != null and laser.state == Laser.State.FIRING:
			is_laser_firing = true

	if is_laser_firing and not _laser_was_firing:
		_add_fact(Fact.LASER_FIRED, 1.0)
		_add_fact(Fact.DUG, 1.0)
		_last_laser_time = _play_time

	_laser_was_firing = is_laser_firing

	if grinder != null and grinder.mode == Grinder.Mode.CUTTING:
		_set_fact(Fact.GRINDER_CUT, 1.0)

	if grinder != null and grinder.mode == Grinder.Mode.DISCARDING:
		_set_fact(Fact.GRINDER_DUMPED, 1.0)

	if hangar != null:
		for chunk in hangar.get_chunks_inside():
			var id := chunk.get_instance_id()

			if not _chunks_seen.has(id):
				_chunks_seen[id] = true
				_add_fact(Fact.CHUNKS_IN, 1.0)

	if soft_points == null:
		return

	var is_bolted := false

	for module in soft_points.modules:
		var rack := module as ChargeRack

		if rack != null:
			if soft_points.armed == rack:
				_set_fact(Fact.CHARGES_ARMED, 1.0)

			_set_fact(Fact.CHARGES_PLANTED, rack.get_planted_count())

			if not _racks_connected.has(rack.get_instance_id()):
				_racks_connected[rack.get_instance_id()] = true
				rack.detonated.connect(_on_detonated)

		var bolter := module as RockBolter

		if bolter != null and bolter.state == RockBolter.State.LOCKED:
			is_bolted = true
			_set_fact(Fact.BOLTER_LOCKED, 1.0)
			_set_fact(Fact.BOLTER_SWING, absf(bolter.swing))

	if _was_bolted and not is_bolted:
		_set_fact(Fact.BOLTER_RELEASED, 1.0)

	_was_bolted = is_bolted


func _update_train() -> void:
	var pickup := dispatch.get_pickup()

	if pickup != null:
		_set_fact(Fact.CALLED, 1.0)

		if ship.global_position.distance_to(pickup.get_marker_position()) < NEAR_SLOT_DISTANCE:
			_set_fact(Fact.NEAR_SLOT, 1.0)

	if dispatch.is_home:
		_set_fact(Fact.DOCKED, 1.0)


func _update_rock_facts() -> void:
	if _is_usable_rock(_rock) and _get_edge_distance(_rock) < NEAR_ROCK_DISTANCE:
		_set_fact(Fact.NEAR_ROCK, 1.0)

	for candidate: Variant in [_rock, computer.target if computer != null else null]:
		if not _is_usable_rock(candidate):
			continue

		var rock := candidate as Asteroid

		if _get_edge_distance(rock) > MATCH_REACH:
			continue

		if (ship.linear_velocity - rock.linear_velocity).length() < MATCH_SPEED:
			_set_fact(Fact.MATCHED, 1.0)


# The rock the lesson points at: the one the player matched or bolted to, or else the nearest
# rock with ore that's a good size, looked for again once the old one is gone.
func _update_rock(delta: float) -> void:
	var chosen := _get_player_rock()

	if chosen != null:
		_rock = chosen
		return

	if _is_usable_rock(_rock):
		return

	_rock_timer -= delta

	if _rock_timer > 0.0:
		return

	_rock_timer = ROCK_SEARCH_INTERVAL
	_rock = _find_rock()


func _get_player_rock() -> Asteroid:
	if soft_points != null:
		for module in soft_points.modules:
			var bolter := module as RockBolter

			if bolter != null and bolter.state == RockBolter.State.LOCKED and _is_usable_rock(bolter.welded):
				return bolter.welded

	if computer != null and computer.order == ShipComputer.Order.MATCH and _is_usable_rock(computer.target):
		return computer.target

	return null


func _find_rock() -> Asteroid:
	var best: Asteroid = null
	var best_distance := INF
	var fallback: Asteroid = null
	var fallback_distance := INF

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if not _is_usable_rock(rock) or rock.field_id < 0:
			continue

		var radius := rock.get_bound_radius()
		var distance := ship.global_position.distance_to(rock.get_global_center())

		if distance > ROCK_SEARCH_RADIUS or radius < ROCK_MIN_RADIUS:
			continue

		if rock.has_ore_cells() and radius <= ROCK_MAX_RADIUS and distance < best_distance:
			best = rock
			best_distance = distance
		elif distance < fallback_distance:
			fallback = rock
			fallback_distance = distance

	return best if best != null else fallback


# Untyped on purpose: the rock may have been freed (cut away, ground up), and a freed object can't
# be passed as an Asteroid.
func _is_usable_rock(rock: Variant) -> bool:
	if not is_instance_valid(rock):
		return false

	var asteroid := rock as Asteroid
	return asteroid != null and asteroid.is_inside_tree() and not asteroid.cells.is_empty() and asteroid.salvage == null


func _get_edge_distance(rock: Asteroid) -> float:
	return ship.global_position.distance_to(rock.get_global_center()) - rock.get_bound_radius()


# Shakedown: the Union pays for the fuel, so a long first run never ends on an empty tank.
func _top_up_fuel() -> void:
	var capacity := rooms.get_fuel_capacity()
	var fuel := rooms.get_fuel()

	if soft_points != null:
		capacity += soft_points.get_fuel_capacity()
		fuel += soft_points.get_fuel()

	if capacity <= 0.0 or fuel / capacity >= TOP_UP_RATIO:
		return

	rooms.refuel()
	dispatch.message.emit("Dispatch: tanks topped up. The shakedown's on the Union")


# A new rock body: a chunk cut off something (field rocks come with their field_id). The grinder's
# halves don't count, nor do pieces of a charge split.
func _on_node_added(node: Node) -> void:
	var chunk := node as Asteroid

	if chunk == null or chunk.field_id >= 0 or not _is_ready:
		return

	if grinder != null and grinder.is_working:
		return

	if _play_time - _last_laser_time < LASER_CHUNK_WINDOW:
		return # The laser's, not the drill's

	if _is_drill_running():
		_add_fact(Fact.DRILL_CHUNK, 1.0)
		_add_fact(Fact.DUG, 1.0)


func _is_drill_running() -> bool:
	for weapon in hardpoints.weapons:
		var drill := weapon as Drill

		if drill != null and drill.is_running:
			return true

	return false


func _on_detonated(split_count: int) -> void:
	_add_fact(Fact.CHARGES_SPLIT, split_count)
