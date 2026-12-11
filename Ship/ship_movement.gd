extends Node
class_name ShipMovement

@export var thruster_group: Node2D
@export var fuel_source: ShipRooms # Optional: without it, thrusters never run dry
@export var drop_tanks: ShipSoftPoints # Optional: soft point drop tanks, burned before fuel_source
@export var computer: ShipComputer # Optional: flight computer (X kill momentum, F match speed, settling)

# Burns that move the ship rather than turn it. Their spin is the one gyro rooms cancel.
const TRANSLATION_ROLES: Array[StringName] = [&"forward_thrust", &"backward_thrust", &"left_thrust", &"right_thrust"]
const ICE_IDS: Array[int] = [CellMaterials.Id.WATER_ICE] # What steam thrusters boil (ThrusterModel.burns_ice)
const GIMBAL_SPEED: float = 2.5 # rad/s: how fast a gimballed nozzle (Vector) swivels

var thrusters: Array[Thruster] = []
var thrusters_by_role: Dictionary = {}

var _steam_left: float = 0.0 # Fuel units of steam left from the last ice cell boiled


func _ready() -> void:
	for child in thruster_group.get_children():
		if child is Thruster:
			thrusters.append(child)

	for thruster in thrusters:
		for role in thruster.roles: # Looks up each role on a given thruster
			if not InputMap.has_action(role): # Catches role typos once, instead of erroring every frame
				push_warning("Thruster '%s' has role '%s', which is not an input action." % [thruster.name, role])
				continue

			if not thrusters_by_role.has(role): # Creates role in dictionary if first encounter
				thrusters_by_role[role] = []
			thrusters_by_role[role].append(thruster)

	_add_engine_sound()


# The main engine's sound (MainThrusterSound), on the first main nozzle, and the RCS set's (RcsSound).
# Deferred: the thrusters come after this node in the hull scenes and may still be setting up.
func _add_engine_sound() -> void:
	var mains: Array[Thruster] = []
	var rcs: Array[Thruster] = []

	for thruster in thrusters:
		if thruster.is_main():
			mains.append(thruster)
		else:
			rcs.append(thruster)

	if not rcs.is_empty():
		var rcs_sound := RcsSound.new()
		rcs_sound.name = &"RcsSound"
		rcs_sound.thrusters = rcs
		add_child.call_deferred(rcs_sound)

	if mains.is_empty():
		return

	var sound := MainThrusterSound.new()
	sound.name = &"MainThrusterSound"
	sound.thrusters = mains
	mains[0].add_child.call_deferred(sound)


func _physics_process(delta: float) -> void:
	for thruster in thrusters:
		thruster.reset_strength()

	var is_player_steering := false
	var is_trimmed := computer != null and computer.can_trim() # The computer fires the thrusters for the player

	# Translation first, so the gyros know which strengths came from moving the ship.
	for role in TRANSLATION_ROLES:
		if _read_role(role, is_trimmed):
			is_player_steering = true

	var translation_strengths := PackedFloat32Array()

	for thruster in thrusters:
		translation_strengths.append(thruster.current_strength)

	for role in thrusters_by_role:
		if role in TRANSLATION_ROLES:
			continue

		if _read_role(role, is_trimmed):
			is_player_steering = true

	if is_trimmed:
		computer.trim(thrusters, _get_intent())

	if computer != null:
		computer.steer(thrusters, is_player_steering) # Never fights the player: steps back while they steer

	_fire_reversers()
	_swivel_gimbals(delta)
	_limit_by_fuel(delta)

	for thruster in thrusters:
		thruster.apply_thrust()
		thruster.apply_exhaust(delta)

	_correct_spin(translation_strengths)


# The player's keys in the ship's frame, for the computer's auto-trim (see ShipComputer.trim):
# x = forward (+) / backward (-), y = strafe right (+) / left (-), z = turn right (+) / left (-).
func _get_intent() -> Vector3:
	var forward := Input.get_axis(&"backward_thrust", &"forward_thrust")
	var strafe := Input.get_axis(&"left_thrust", &"right_thrust")
	var turn := Input.get_axis(&"left_turn", &"right_turn")
	return Vector3(forward, strafe, turn)


# Fires the role's thrusters (unless the computer trims for the player). True if the key is held.
func _read_role(role: StringName, is_trimmed: bool) -> bool:
	if not thrusters_by_role.has(role):
		return false

	var strength := Input.get_action_strength(role)

	if not is_trimmed:
		_request_role(role, strength)

	return strength > 0.0


# Gyro rooms: cancel the spin the translation burns put on the ship, up to what the gyros can give.
# Turning burns are left alone: the gyro never turns the ship for the player.
# A thruster that also turned this frame counts only for its translation share, and a burn the
# fuel cut short only for what it really gave.
func _correct_spin(translation_strengths: PackedFloat32Array) -> void:
	if fuel_source == null:
		return

	var capacity := fuel_source.get_gyro_torque()

	if capacity <= 0.0:
		return

	var ship := get_parent() as RigidBody2D
	var center_of_mass := PhysicsServer2D.body_get_direct_state(ship.get_rid()).center_of_mass # Global offset from the body's origin
	var torque := 0.0

	for i in thrusters.size():
		var thruster := thrusters[i]
		var strength := minf(translation_strengths[i], thruster.current_strength)

		if strength <= 0.0:
			continue

		var force := -thruster.global_transform.x.normalized() * thruster.thrust_force * strength
		var arm := thruster.global_position - ship.global_position - center_of_mass
		torque += arm.cross(force)

	var correction := clampf(-torque, -capacity, capacity)
	ship.apply_torque(correction)
	fuel_source.set_gyro_effort(absf(correction) / capacity)


func _request_role(role: StringName, strength: float) -> void:
	if strength <= 0.0:
		return

	for thruster in thrusters_by_role[role]:
		thruster.request_thrust(strength)


# A main engine with a reverser (Brakeman) brakes on the backward key, on top of the RCS. Even
# with a trim computer: the reverser pushes along the ship's axis, so it never spins it much.
func _fire_reversers() -> void:
	var strength := Input.get_action_strength(&"backward_thrust")

	if strength <= 0.0:
		return

	for thruster in thrusters:
		thruster.request_reverse(strength)


# A gimballed main engine (Vector) swivels while the player turns under thrust, so its push helps
# the turn. It picks the side that turns the ship the way the player asks, whatever the hull's
# layout. Back to straight otherwise. The computer's burns never swivel it.
func _swivel_gimbals(delta: float) -> void:
	var turn := Input.get_axis(&"left_turn", &"right_turn")
	var ship := get_parent() as RigidBody2D
	var center := ship.to_global(ship.center_of_mass)

	for thruster in thrusters:
		if not thruster.is_gimballed():
			continue

		var target := 0.0

		if thruster.current_strength > 0.0 and turn != 0.0:
			var limit := deg_to_rad(thruster.model.gimbal_degrees) * absf(turn)
			var straight := -thruster.global_transform.x.normalized()
			var arm := thruster.global_position - center
			var torque := arm.cross(straight.rotated(limit)) - arm.cross(straight)
			target = limit if signf(torque) == signf(turn) else -limit

		thruster.set_gimbal_target(target)
		thruster.gimbal_angle = move_toward(thruster.gimbal_angle, target, GIMBAL_SPEED * delta)


# Asks the tanks for this frame's fuel, drop tanks first. If they can't cover it, every thruster
# weakens by the same ratio (so a half-empty frame doesn't turn into a spin).
# Steam thrusters (Kettle) boil ice from the ore bins first, and burn fuel only when there's none.
func _limit_by_fuel(delta: float) -> void:
	if fuel_source == null and drop_tanks == null:
		return

	var needed := 0.0
	var steam_needed := 0.0
	var steam_per_cell := 0.0
	var on_steam := false

	for thruster in thrusters:
		if thruster.burns_ice():
			steam_needed += thruster.get_fuel_needed(delta)
			steam_per_cell = thruster.model.steam_per_ice_cell
		else:
			needed += thruster.get_fuel_needed(delta)

	if steam_needed > 0.0:
		on_steam = _draw_steam(steam_needed, steam_per_cell)

		if not on_steam:
			needed += steam_needed

		for thruster in thrusters:
			if thruster.burns_ice():
				thruster.set_on_steam(on_steam)

	if needed <= 0.0:
		return

	var granted := 0.0

	if drop_tanks != null:
		granted += drop_tanks.draw_fuel(needed)

	if fuel_source != null and granted < needed:
		granted += fuel_source.draw_fuel(needed - granted)

	var ratio := granted / needed

	if ratio >= 1.0:
		return

	for thruster in thrusters:
		if not on_steam or not thruster.burns_ice(): # Ice-fed: not short of anything
			thruster.scale_strength(ratio)


# True if the ice covers this frame's steam. Boils one more cell when what's left falls short.
func _draw_steam(amount: float, steam_per_cell: float) -> bool:
	if _steam_left < amount and fuel_source != null and fuel_source.take_ore_bin_material(ICE_IDS, 1):
		_steam_left += steam_per_cell

	if _steam_left < amount:
		return false

	_steam_left -= amount
	return true
