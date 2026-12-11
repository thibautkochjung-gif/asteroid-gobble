class_name MothershipDispatch
extends Node

# The mothership service. Drops the player off at the start of a run, sends a mothership back for
# the pickup when the player calls (C, then a confirmation), and says when the player is back at the hub.
#
# Drop-off: the player starts in a random slot, lined up with it and facing aft (a crosswise hull:
# across it, nose out, see Mothership.get_player_berth_rotation), moving at the train's speed. The clamps release and push the ship out sideways (drop_off_push); from there the
# main engine brakes it.
# At a beacon (has_drop_off_target), the train is placed so that the ship, left alone, drifts past
# the beacon about approach_time seconds after the clamps let go, on the side away from the train.
#
# Pickup: a train appears min_distance..max_distance from the player, already moving, and
# heading at most max_heading_angle away from "straight away from the player": it never comes
# closer on its own, so waiting doesn't work. It's placed off screen when possible, so it doesn't
# pop in. Missed it? Call again, pay again.
# IFF hulls (intercept): the train comes from any side, aimed so its player slot passes beside
# where the ship was at the call, intercept_time seconds later. It doesn't follow the ship.
#
# Each call emits fee_charged: RunLink passes the fee on to GameState. fees_paid keeps the total.
#
# Recovery: when the tanks are dry (is_stranded, set by RunLink), the call key offers the recovery
# tug instead: recovery_fee_multiplier pickup fees, and everything aboard is lost. It always asks
# first. RunLink ends the run on recovery_requested.

signal message(text: String) # For the cockpit terminal
signal docking_started # The pull into the slot begins: whatever the ship tows must be secured now
signal returned_to_hub # Docked: the run is over. The jump plays next
signal warp_finished # The jump is over, the screen is black: RunLink goes to the station
signal fee_charged(amount: int)
signal recovery_requested # The recovery tug is paid for: RunLink ends the run, cargo lost

const MOTHERSHIP_SCENE: PackedScene = preload("res://Mothership/mothership.tscn")

@export var ship: RigidBody2D
@export var ship_damage: ShipDamage # Optional: no pickup for a wreck
@export var call_action: StringName = &"call_mothership"
@export var call_fee: int = 500 # Credits per call
@export var recovery_fee_multiplier: float = 2.0 # The recovery tug costs this many pickup fees
@export var confirm_call: bool = true # The call key opens a confirmation first. The ship menu's button calls right away
@export var speed: float = 80.0 # px/s
@export var drop_off_heading: float = -90.0 # Degrees. Where the mothership travels at the drop-off. -90 = up the screen
@export var drop_off_push: float = 40.0 # px/s. The clamps push the ship sideways out of its slot at this speed
@export var approach_time: float = 12.0 # s. Beacon drops: time from release to passing the beacon
@export var approach_miss: float = 250.0 # px. Beacon drops: the ship passes this far short of the beacon, so it doesn't knock it away

@export_group("Pickup")
@export var min_distance: float = 6250.0 # px from the player to where the train appears (was 25000)
@export var max_distance: float = 12500.0 # (was 50000)
@export_range(0.0, 180.0) var max_heading_angle: float = 90.0 # Degrees. 90 = may pass sideways, never heads toward the player
@export var wait_time: float = 600.0 # s before it leaves
@export var spawn_tries: int = 30 # Random spots tried to find one off screen

@export_group("IFF intercept")
@export var intercept: bool = false # Set by RunLink for IFF hulls: the pickup heads for the ship
@export var intercept_time_min: float = 45.0 # s until the slot passes the ship's position
@export var intercept_time_max: float = 75.0
@export var intercept_offset_min: float = 900.0 # px beside the ship's position, so the train doesn't hit it
@export var intercept_offset_max: float = 1500.0

var fees_paid: int = 0
var is_home: bool = false
var is_stranded: bool = false # Set by RunLink: the tanks are dry, the call key offers the recovery tug
var has_drop_off_target: bool = false # Set by RunLink for a beacon drop
var drop_off_target := Vector2.ZERO # Global position of the beacon
var has_drop_off_point: bool = false
var drop_off_point := Vector2.ZERO # Global position where the clamps let the ship go. The map shows it

var _pickup: Mothership
var _prompt: MothershipCallPrompt
var _is_recovering: bool = false


func _ready() -> void:
	assert(ship != null, "MothershipDispatch: assign the ship in the inspector")

	_drop_off.call_deferred()


func _process(_delta: float) -> void:
	if Input.is_action_just_pressed(call_action):
		_on_call_key()


# The call key asks first (MothershipCallPrompt). When there's nothing to call, call_pickup()
# tells the terminal why instead.
# Dry tanks: the recovery tug, always with the prompt, even if a pickup is already on its way.
func _on_call_key() -> void:
	if can_call_recovery():
		_open_prompt(true)
		return

	if not confirm_call or not can_call():
		call_pickup()
		return

	_open_prompt(false)


func _open_prompt(is_recovery: bool) -> void:
	if is_instance_valid(_prompt):
		return

	_prompt = MothershipCallPrompt.new()
	_prompt.is_recovery = is_recovery
	_prompt.fee = get_recovery_fee() if is_recovery else call_fee
	_prompt.wait_time = wait_time
	_prompt.call_action = call_action
	_prompt.confirmed.connect(call_recovery if is_recovery else call_pickup)
	add_child(_prompt)


func _drop_off() -> void:
	var heading := Vector2.from_angle(deg_to_rad(drop_off_heading))
	var mothership := _make(heading, false)
	mothership.state = Mothership.State.CARRYING
	mothership.player_left_bay.connect(_on_player_left_bay)
	var outward := Vector2.from_angle(heading.angle() + mothership.get_player_exit_angle())

	if has_drop_off_target:
		var drift := mothership.cruise_velocity + outward * drop_off_push
		ship.global_position = drop_off_target - outward * approach_miss - drift * approach_time

	# The ship is where it is in the scene: the train is placed around it, slot on the ship.
	mothership.position = ship.global_position - mothership.get_player_slot_transform().origin.rotated(heading.angle())
	_add(mothership)

	var ship_transform := Transform2D(heading.angle() + mothership.get_player_berth_rotation(), ship.global_position)
	ship.global_transform = ship_transform
	PhysicsServer2D.body_set_state(ship.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, ship_transform)
	ship.linear_velocity = mothership.cruise_velocity + outward * drop_off_push
	ship.angular_velocity = 0.0
	has_drop_off_point = true
	drop_off_point = ship.global_position

	message.emit("Dispatch: drop-off, slot %02d. Clamps released" % mothership.player_slot.number)


# The pickup on its way or waiting, or null.
func get_pickup() -> Mothership:
	return _pickup if is_instance_valid(_pickup) else null


func can_call() -> bool:
	if is_home or _is_recovering or ship.freeze or get_pickup() != null:
		return false

	return ship_damage == null or not ship_damage.is_destroyed


# The call_action key, or the ship menu's button.
func call_pickup() -> void:
	if is_home or _is_recovering or ship.freeze:
		return

	if ship_damage != null and ship_damage.is_destroyed:
		return

	if is_instance_valid(_pickup):
		message.emit("Dispatch: mothership already on its way")
		return

	if intercept:
		_pickup = _make(Vector2.from_angle(randf() * TAU), true)
		_pickup.position = _get_intercept_position(_pickup)
	else:
		var spot := _pick_spot()
		_pickup = _make(spot.heading, true)
		_pickup.position = spot.position

	_add(_pickup)
	fees_paid += call_fee
	fee_charged.emit(call_fee)

	var distance := ship.global_position.distance_to(_pickup.get_marker_position())
	message.emit("Dispatch: pickup -%d cr. Slot %02d, %d km out" % [call_fee, _pickup.player_slot.number, roundi(distance / 1000.0)])

	if intercept:
		message.emit("Dispatch: old fleet IFF code accepted. The train is routed to pass right by you")


func get_recovery_fee() -> int:
	return roundi(call_fee * recovery_fee_multiplier)


func can_call_recovery() -> bool:
	if not is_stranded or is_home or _is_recovering or ship.freeze:
		return false

	return ship_damage == null or not ship_damage.is_destroyed


# The prompt's button, or the ship menu's. The tug hauls the ship home, the salvage crew keeps
# everything aboard.
func call_recovery() -> void:
	if not can_call_recovery():
		return

	_is_recovering = true
	var fee := get_recovery_fee()
	fees_paid += fee
	fee_charged.emit(fee)
	message.emit("Dispatch: recovery tug -%d cr. The salvage crew keeps the cargo" % fee)
	recovery_requested.emit()


# Where the pickup appears and where it heads. Takes the first spot off screen, or the last tried.
func _pick_spot() -> Dictionary:
	var spot := {}

	for i in spawn_tries:
		var out := Vector2.from_angle(randf() * TAU)
		var turn := deg_to_rad(randf_range(-max_heading_angle, max_heading_angle))
		spot = { "position": ship.global_position + out * randf_range(min_distance, max_distance), "heading": out.rotated(turn) }

		if not Mothership.is_visible_from(ship.get_viewport(), spot.position):
			break

	return spot


# Where to place a built train so its player slot passes beside the ship's position at the call.
# The slot is only known once the train is built, so this comes after _make().
func _get_intercept_position(mothership: Mothership) -> Vector2:
	var time := randf_range(intercept_time_min, intercept_time_max)
	var heading := mothership.cruise_velocity.normalized()
	var side := 1.0 if randf() < 0.5 else -1.0
	var offset := heading.orthogonal() * side * randf_range(intercept_offset_min, intercept_offset_max)
	var meeting_point := ship.global_position + offset

	# Not in the tree yet, at the origin: its transform only rotates the slot's offset
	var slot_xform: Transform2D = mothership.player_slot.xform
	var slot_offset := mothership.transform.basis_xform(slot_xform.origin)
	return meeting_point - mothership.cruise_velocity * time - slot_offset


# A train, laid out but not in the tree yet: the caller places it, then calls _add().
func _make(heading: Vector2, can_pick_up: bool) -> Mothership:
	var mothership: Mothership = MOTHERSHIP_SCENE.instantiate()
	mothership.rotation = heading.angle()
	mothership.ship = ship
	mothership.cruise_velocity = heading * speed
	mothership.can_pick_up = can_pick_up
	mothership.wait_time = wait_time
	mothership.build()
	mothership.message.connect(message.emit)
	mothership.docked.connect(_on_docked)
	mothership.docking_started.connect(docking_started.emit)
	mothership.warped_out.connect(warp_finished.emit)
	mothership.departed.connect(_on_departed.bind(mothership))
	return mothership


# Placed before it enters the tree: moved afterwards, an AnimatableBody2D sweeps from where it was
# to the new spot in one physics step, and shoves everything on the way. The scene's root sits at
# the origin, so the position set before is the global one.
func _add(mothership: Mothership) -> void:
	# After the background in the tree: drawn over it, under the rocks and the ship (z_index -1).
	ship.get_parent().add_child(mothership)


func _on_player_left_bay() -> void:
	message.emit("Dispatch: good hunting. %s: call pickup (%d cr)" % [Cockpit.get_key_text(call_action), call_fee])


func _on_docked() -> void:
	is_home = true
	message.emit("Docked. Heading back to the hub")
	returned_to_hub.emit()


func _on_departed(mothership: Mothership) -> void:
	if mothership != _pickup or is_home:
		return

	_pickup = null
	message.emit("Dispatch: you missed it. %s: call again (%d cr)" % [Cockpit.get_key_text(call_action), call_fee])
