class_name ShipMass
extends Node

# Keeps the ship's RigidBody2D mass and centre of mass in sync with what it carries:
# hull + chunks in the smelters + smelted ore in cargo + fuel + ammo + thruster and grinder models + soft points (and what they
# hold, including a rock bolted on by a rock bolter) + chunks secured to the deck (Hangar.stows_chunks, the Collier).
# Same thrust on a heavier ship = less acceleration and slower turns.
#
# Centre of mass: the average position of every part of the ship, weighted by its mass.
# Each room says where its load sits (Room.get_contents_center). Liquid ore pools at the back
# of the hold, so filling the hold drags the centre of mass backward; burning fuel shifts it too.
# Thrusters push at their own position and Godot works out the torque around the centre of mass,
# so a shifted centre of mass changes how the ship turns, with no extra code in ShipMovement.
# Soft points sit on the flanks: a heavy one on one side pulls the centre of mass sideways.
# The balance view (B, BalanceView) shows the result.
#
# Cargo is heavy on purpose: a full ship should feel sluggish. A raw cell (ore bin, smelter,
# specimen room, ice hopper, canister) weighs ORE_CELL_MASS. Smelted ore is denser still: a unit
# weighs less than the raw cell it came from (the slag is gone), but it takes 20x less room
# (IngotHoldRoom.compaction), so a full ingot hold weighs more than a full ore bin of the same size.
# Rocks floating in space keep Asteroid.mass_per_cell: only what the ship carries is weighed here.

const ORE_CELL_MASS: float = 0.6 # Per raw cell aboard (was 0.1, the same as a cell in space)
const INGOT_UNIT_MASS: float = 0.25 # Per unit of smelted ore (was 0.1)

@export var ship: RigidBody2D
@export var rooms: ShipRooms
@export var soft_points: ShipSoftPoints # Optional
@export var hardpoints: ShipHardpoints # Optional: the hull's ammo locker
@export var hangar: Hangar # Optional: chunks secured to its deck

@export var hull_mass: float = 20.0
@export var hull_center_of_mass: Vector2 = Vector2(-10, 0) # Empty ship, in the ship's space
@export var fuel_mass_per_unit: float = 0.05
@export var update_threshold: float = 0.05 # Skips tiny changes (fuel burns a bit every frame)
@export var center_update_threshold: float = 0.5 # px. Same idea, for the centre of mass


func _ready() -> void:
	ship.center_of_mass_mode = RigidBody2D.CENTER_OF_MASS_MODE_CUSTOM

	if soft_points != null:
		soft_points.mass_changed.connect(_update.bind(true))

	if hangar != null:
		hangar.stowed_mass_changed.connect(_update.bind(true))

	_update(true)


func _physics_process(_delta: float) -> void:
	_update(false)


func get_total_mass() -> float:
	var total := hull_mass

	for i in rooms.get_slot_count():
		var room := rooms.get_room(i)

		if room != null:
			total += _get_room_mass(room)

	if soft_points != null:
		total += soft_points.get_total_mass()

	total += _get_locker_mass()
	total += _get_built_in_fuel_mass()

	if hangar != null:
		total += hangar.get_stowed_mass()

	for thruster in _get_thrusters():
		total += thruster.get_extra_mass()

	total += _get_grinder_mass()
	return total


# Mass-weighted average of the hull and every room's load, in the ship's space.
func get_center_of_mass() -> Vector2:
	var total := hull_mass
	var weighted := hull_center_of_mass * hull_mass

	for i in rooms.get_slot_count():
		var room := rooms.get_room(i)

		if room == null:
			continue

		var mass := _get_room_mass(room)
		total += mass
		weighted += ship.to_local(room.to_global(room.get_contents_center())) * mass

	if soft_points != null:
		total += soft_points.get_total_mass()
		weighted += soft_points.get_weighted_position_sum()

	var locker_mass := _get_locker_mass()

	if locker_mass > 0.0:
		total += locker_mass
		weighted += ship.to_local(hardpoints.global_position) * locker_mass

	if hangar != null:
		total += hangar.get_stowed_mass()
		weighted += hangar.get_stowed_weighted_sum()

	var fuel_mass := _get_built_in_fuel_mass()

	if fuel_mass > 0.0:
		total += fuel_mass
		weighted += rooms.built_in_fuel_center * fuel_mass

	for thruster in _get_thrusters():
		var extra := thruster.get_extra_mass()
		total += extra
		weighted += (thruster.get_parent() as Node2D).transform * thruster.position * extra # In the ship's space

	var grinder_mass := _get_grinder_mass()

	if grinder_mass > 0.0:
		total += grinder_mass
		weighted += _get_grinder().position * grinder_mass # Sits at the ship's origin, by the hold

	return weighted / total


# A better grinder model is heavier (GrinderModel.mass_ratio). Fixed during a run.
func _get_grinder_mass() -> float:
	var grinder := _get_grinder()
	return grinder.get_extra_mass(hull_mass) if grinder != null else 0.0


func _get_grinder() -> Grinder:
	return ship.get_node_or_null(^"Grinder") as Grinder


# Heavier or lighter thruster models (ThrusterModel.mass_per_kilothrust). Fixed during a run.
func _get_thrusters() -> Array[Thruster]:
	var found: Array[Thruster] = []
	var group := ship.get_node_or_null(^"Thrusters")

	if group == null:
		return found

	for child in group.get_children():
		if child is Thruster:
			found.append(child)

	return found


# force: skip the thresholds (first frame).
func _update(force: bool) -> void:
	var total := get_total_mass()

	if force or absf(total - ship.mass) > update_threshold:
		ship.mass = total

	var center := get_center_of_mass()

	if force or center.distance_to(ship.center_of_mass) > center_update_threshold:
		_move_center_of_mass(center)


# Godot's linear_velocity is the velocity of the centre of mass. Moving that point while the ship
# spins would change how fast every part of the hull moves (a rock let go by the rock bolter: the
# ship would lose its sling motion and just spin in place). So the velocity follows the point:
# v at the new centre = v at the old one + spin x (new - old).
func _move_center_of_mass(center: Vector2) -> void:
	var shift := ship.global_transform.basis_xform(center - ship.center_of_mass)
	ship.linear_velocity += Vector2(-shift.y, shift.x) * ship.angular_velocity
	ship.center_of_mass = center


func _get_room_mass(room: Room) -> float:
	if room is IngotHoldRoom:
		return (room as IngotHoldRoom).stored_cells * INGOT_UNIT_MASS

	if room is OreBinRoom:
		return (room as OreBinRoom).get_cell_count() * ORE_CELL_MASS

	if room is SmelterRoom:
		return ((room as SmelterRoom).get_cells() + (room as SmelterRoom).water) * ORE_CELL_MASS # Water in its tank too

	if room is IceStillRoom:
		return (room as IceStillRoom).hopper * ORE_CELL_MASS

	if room is FuelTankRoom:
		return (room as FuelTankRoom).fuel * fuel_mass_per_unit

	if room is SpecimenRoom:
		return (room as SpecimenRoom).get_used_cells() * ORE_CELL_MASS

	if room is AmmoRoom:
		return (room as AmmoRoom).rounds * ShipHardpoints.AMMO_MASS_PER_ROUND

	return 0.0


# Everything in the ship whose weight changes during a run (cargo, fuel, ammo, items), so the balance
# drifts with it. Named for the warnings: rooms by type and slot, soft points by mount, the hull's locker.
func get_variable_mass_names() -> PackedStringArray:
	var names := PackedStringArray()

	for i in rooms.get_slot_count():
		var room := rooms.get_room(i)

		if room != null and _is_variable_room(room):
			names.append("%s in room slot %d" % [Room.TYPE_NAMES[room.room_type], i + 1])

	if soft_points != null:
		names.append_array(soft_points.get_variable_mass_names())

	if hardpoints != null and hardpoints.built_in_ammo_capacity > 0:
		names.append("Hull ammo locker")

	if rooms.built_in_fuel_capacity > 0.0:
		names.append("Hull fuel tanks")

	return names


# The rooms _get_room_mass() counts by their contents.
func _is_variable_room(room: Room) -> bool:
	return room is IngotHoldRoom or room is OreBinRoom or room is SmelterRoom or room is IceStillRoom or room is FuelTankRoom or room is SpecimenRoom or room is AmmoRoom


# The rounds in the hull's own locker. Its weight sits at the hardpoints node.
func _get_locker_mass() -> float:
	if hardpoints == null:
		return 0.0

	return hardpoints.built_in_ammo * ShipHardpoints.AMMO_MASS_PER_ROUND


# The fuel in the hull's own tanks (ShipRooms.built_in_fuel). Its weight sits at built_in_fuel_center.
func _get_built_in_fuel_mass() -> float:
	return rooms.built_in_fuel * fuel_mass_per_unit
