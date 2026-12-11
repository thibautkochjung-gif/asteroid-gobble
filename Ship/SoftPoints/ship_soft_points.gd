class_name ShipSoftPoints
extends Node2D

# Owns the soft point mounts (the SoftPointMount children) and what's bolted on them.
# Mount N is used with the input action "soft_point_N" (keys 1-9). Press and hold are worked out by
# each module (SoftPoint). Pressing a key arms its module; this node keeps the one armed module and
# owns the mouse buttons meanwhile: LMB uses it, RMB disarms it, and the hardpoints don't fire.
# Other systems go through this node, never through a module type: the thrusters ask it for fuel
# (drop tanks first), the hardpoints for ammo (ammo boxes first), ShipMass for mass, the HUD and the pause menu for text and layout.
#
# Tearing off (off by default, see tear_off_enabled): the ship's body reports contacts
# (contact_monitor, turned on here). When a body hits a module's own collision shape, the hit's
# strength is measured from how much the ship's velocity jumped during that physics step, times its
# mass: the impulse the ship took. Above the module's break_impulse, the module comes off and floats
# away (ModuleProp). Thrust alone changes the velocity by a few px/s per step, far below that.
#
# Recovering: a SpaceProp touching the hull slowly enough calls try_recover(). A ModuleProp goes
# back on the empty mount closest to where it touched. Any other prop goes back in the nearest
# module that takes it (a rack of the right kind, with room).

signal layout_changed
signal message(mount_index: int, text: String)
signal armed_changed # A module was armed or disarmed (armed: the module, or null)
@warning_ignore("unused_signal") # Emitted by the modules (RockBolter), not by this node
signal mass_changed # A module's mass jumped (a rock bolted on or let go): ShipMass updates at once, not next frame

const META_KEY: StringName = &"soft_points" # On the ship's body, so props can find this node
const MOUSE_TAKER: StringName = &"soft_points" # This node's claim on the hardpoints' mouse buttons
const USE_ACTION: StringName = &"hardpoint_left" # LMB: use the armed module
const CANCEL_ACTION: StringName = &"hardpoint_right" # RMB: disarm
const DRONE_ACTION: StringName = &"drone_mode" # While held, the mouse buttons belong to the drones
const TANK_JETTISON_STREAMS: Array[AudioStream] = [preload("res://Ship/Sounds/eng_drop_tank_jettison.wav")]
const TANK_JETTISON_VOLUME_DB: float = -3.0

# Paths + load(), like the hardpoints and the rooms: no preload cycle with the module scripts.
const SCENE_PATHS := {
	SoftPoint.Type.DROP_TANK: "res://Ship/SoftPoints/drop_tank.tscn",
	SoftPoint.Type.ROCK_BOLTER: "res://Ship/SoftPoints/rock_bolter.tscn",
	SoftPoint.Type.BEACON_RACK: "res://Ship/SoftPoints/beacon_rack.tscn",
	SoftPoint.Type.HARPOON: "res://Ship/SoftPoints/harpoon_winch.tscn",
	SoftPoint.Type.CHARGE_RACK: "res://Ship/SoftPoints/charge_rack.tscn",
	SoftPoint.Type.MAGNETIC_CLAMP: "res://Ship/SoftPoints/magnetic_clamp.tscn",
	SoftPoint.Type.BALLAST: "res://Ship/SoftPoints/ballast_pod.tscn",
	SoftPoint.Type.PROBE_RACK: "res://Ship/SoftPoints/probe_rack.tscn",
	SoftPoint.Type.FLARE_RACK: "res://Ship/SoftPoints/flare_rack.tscn",
	SoftPoint.Type.CACHE_BUOY: "res://Ship/SoftPoints/cache_buoy_rack.tscn",
	SoftPoint.Type.INGOT_CANISTER: "res://Ship/SoftPoints/canister_rack.tscn",
	SoftPoint.Type.AMMO_BOX: "res://Ship/SoftPoints/ammo_box.tscn",
	SoftPoint.Type.ORE_CANISTER: "res://Ship/SoftPoints/ore_canister_rack.tscn",
	SoftPoint.Type.MAGNETIC_PICKER: "res://Ship/SoftPoints/magnetic_picker.tscn",
	SoftPoint.Type.DEFLECTOR_PROW: "res://Ship/SoftPoints/deflector_prow.tscn",
	SoftPoint.Type.FACET_FINDER: "res://Ship/SoftPoints/facet_finder.tscn",
	SoftPoint.Type.CORE_READER: "res://Ship/SoftPoints/core_reader.tscn",
}

@export var ship: RigidBody2D
@export var rooms: ShipRooms # The canisters take cargo from the ingot holds and ore bins, and put it back
@export var starting_layout: Array[SoftPoint.Type] = [SoftPoint.Type.HARPOON, SoftPoint.Type.DROP_TANK, SoftPoint.Type.ROCK_BOLTER, SoftPoint.Type.BEACON_RACK]
@export var recover_speed: float = 40.0 # px/s. Props touching the hull slower than this are taken back
@export var tear_off_enabled: bool = false # Hard hits no longer tear modules off. Code kept in case a ship gets it back
@export var fixed_slots: Array[int] = [] # Mounts whose starting module is built into the hull: the mechanic can't swap it (GameState.is_slot_fixed)

var mounts: Array[SoftPointMount] = []
var modules: Array[SoftPoint] = [] # Same index as mounts. null = empty mount
var starting_conditions: Array[float] = [] # By mount: each module's condition (ShipLoadout.conditions). Set by ShipLoadout.apply(). Missing: 1
var armed: SoftPoint = null # The module whose key was pressed last: LMB uses it

var _hardpoints: ShipHardpoints # Found on the ship. Null on hulls without hardpoints
var ballast_masses: Dictionary = {} # Mount index -> mass of the ballast on it (set from ShipLoadout). Missing: the default

var _last_velocity: Vector2 = Vector2.ZERO # Ship's velocity before the last physics step
var _jettison_sound: SfxShot # Made the first time a drop tank goes
# Bodies the ship doesn't collide with for a while: instance id -> seconds left.
# Keyed by id, not by the body: a typed dictionary can't even erase a key once its body is freed.
var _ignored: Dictionary[int, float] = {}


func _ready() -> void:
	ship.set_meta(META_KEY, self)
	ship.contact_monitor = true
	ship.max_contacts_reported = maxi(ship.max_contacts_reported, 16)
	ship.body_shape_entered.connect(_on_ship_body_shape_entered)

	for child in get_children():
		if child is SoftPointMount:
			mounts.append(child)

	modules.resize(mounts.size())

	for child in ship.get_children():
		if child is ShipHardpoints:
			_hardpoints = child

	for i in mini(mounts.size(), starting_layout.size()):
		if starting_layout[i] < 0: # Empty slot (ShipLoadout.EMPTY)
			continue

		install(i, starting_layout[i])

	_last_velocity = ship.linear_velocity


func _physics_process(delta: float) -> void:
	_last_velocity = ship.linear_velocity
	_tick_ignored(delta)


func _process(_delta: float) -> void:
	_read_armed_input()


# --- Arming (see SoftPoint, "Input")


# Arms this module, disarming any other: only one aim at a time.
func arm(module: SoftPoint) -> void:
	if armed == module:
		return

	var old := armed
	armed = module

	if is_instance_valid(old):
		old.queue_redraw()

	module.queue_redraw()
	_set_mouse_taken(true)
	armed_changed.emit()


func disarm() -> void:
	if armed == null:
		return

	var old := armed
	armed = null

	if is_instance_valid(old):
		old.queue_redraw()

	_set_mouse_taken(false)
	armed_changed.emit()


# LMB uses the armed module (one shot, then it's disarmed), RMB disarms it.
# Polled rather than read in _input(): the module guide's demos press actions with Input.action_press().
func _read_armed_input() -> void:
	if armed == null:
		return

	if not is_instance_valid(armed) or armed.ship != ship:
		disarm()
		return

	if Input.is_action_pressed(DRONE_ACTION):
		return

	if Input.is_action_just_pressed(USE_ACTION):
		var module := armed
		disarm()
		module.use_armed()
	elif Input.is_action_just_pressed(CANCEL_ACTION):
		disarm()


func _set_mouse_taken(is_taken: bool) -> void:
	if _hardpoints != null:
		_hardpoints.set_mouse_taken(is_taken, MOUSE_TAKER)


# --- Layout


func install(mount_index: int, type: SoftPoint.Type) -> void:
	var old_module := modules[mount_index]

	if old_module != null:
		if old_module.soft_point_type == type:
			return

		_take_off(mount_index)
		old_module.queue_free()

	var module: SoftPoint = load(SCENE_PATHS[type]).instantiate()
	module.soft_point_type = type
	module.condition = starting_conditions[mount_index] if mount_index < starting_conditions.size() else 1.0

	if module is BallastPod and ballast_masses.has(mount_index):
		module.dry_mass = float(ballast_masses[mount_index])

	_put_on(mount_index, module)


func clear_mount(mount_index: int) -> void:
	var module := modules[mount_index]

	if module != null:
		_take_off(mount_index)
		module.queue_free()


func get_mount_count() -> int:
	return mounts.size()


func get_module(mount_index: int) -> SoftPoint:
	return modules[mount_index]


func get_action(mount_index: int) -> StringName:
	return StringName("soft_point_%d" % [mount_index + 1])


func get_mount_name(mount_index: int) -> String:
	return mounts[mount_index].display_name


# --- Leaving the ship


# Throws the module away from its mount, gently, with whatever it holds.
func jettison(module: SoftPoint) -> void:
	var index := modules.find(module)

	if index < 0:
		return

	var push := module.get_outward() * module.jettison_speed

	if module.soft_point_type == SoftPoint.Type.DROP_TANK:
		_play_tank_jettison()

	_release_as_prop(index, push, 0.0)
	message.emit(index, "%s jettisoned" % module.get_type_name())


# Explosive bolts letting a drop tank go: two pops through the mounts, a shudder.
func _play_tank_jettison() -> void:
	if _jettison_sound == null:
		_jettison_sound = SfxShot.make(TANK_JETTISON_STREAMS, TANK_JETTISON_VOLUME_DB)
		add_child(_jettison_sound)

	_jettison_sound.play_take()


# A hard hit: the module comes off and tumbles away.
func tear_off(module: SoftPoint) -> void:
	var index := modules.find(module)

	if index < 0:
		return

	var push := module.get_outward() * module.jettison_speed * 1.5
	_release_as_prop(index, push, randf_range(-3.0, 3.0))
	message.emit(index, "%s torn off!" % module.get_type_name())
	Fx.shake(0.3)


# --- Coming back


# Called by a prop touching the hull slowly. Returns true if it was taken back (the prop is freed).
func try_recover(prop: SpaceProp) -> bool:
	if prop is ModuleProp:
		return _recover_module(prop as ModuleProp)

	var best: SoftPoint = null
	var best_distance := INF

	for module in modules:
		if module == null or not module.accepts_prop(prop):
			continue

		var distance := module.global_position.distance_to(prop.global_position)

		if distance < best_distance:
			best_distance = distance
			best = module

	if best == null:
		return false

	# recover_prop() frees the prop at the end of the frame: its mass and velocity can still be read.
	if not best.recover_prop(prop):
		return false

	_absorb_momentum(prop)
	return true


# The ship doesn't collide with this body for a while. Things just thrown out start overlapping
# the hull's edge, or would bounce straight back.
func ignore_collisions_for(body: RigidBody2D, seconds: float) -> void:
	if not is_instance_valid(body):
		return

	var id := body.get_instance_id()
	ship.add_collision_exception_with(body)
	_ignored[id] = maxf(_ignored.get(id, 0.0), seconds)


# Soft points whose mass changes during a run, named by where they sit: "Drop tank on Port 2".
func get_variable_mass_names() -> PackedStringArray:
	var names := PackedStringArray()

	for i in modules.size():
		var module := modules[i]

		if module != null and module.has_variable_mass():
			names.append("%s on %s" % [module.get_type_name(), get_mount_name(i)])

	return names


# --- Resources, for the ship's systems


# Drop tanks, in mount order. Returns how much fuel was given.
func draw_fuel(amount: float) -> float:
	var granted := 0.0

	for module in modules:
		if granted >= amount:
			break

		if module != null:
			granted += module.draw_fuel(amount - granted)

	return granted


func get_fuel() -> float:
	var total := 0.0

	for module in modules:
		if module != null:
			total += module.get_fuel()

	return total


func get_fuel_capacity() -> float:
	var total := 0.0

	for module in modules:
		if module != null:
			total += module.get_fuel_capacity()

	return total


# Ammo boxes, in mount order. Returns how many rounds were given.
func draw_ammo(count: int) -> int:
	var granted := 0

	for module in modules:
		if granted >= count:
			break

		if module != null:
			granted += module.draw_ammo(count - granted)

	return granted


# Ammo boxes, in mount order. Returns how many rounds they took.
func add_ammo(count: int) -> int:
	var taken := 0

	for module in modules:
		if taken >= count:
			break

		if module != null:
			taken += module.add_ammo(count - taken)

	return taken


func get_ammo() -> int:
	var total := 0

	for module in modules:
		if module != null:
			total += module.get_ammo()

	return total


func get_ammo_capacity() -> int:
	var total := 0

	for module in modules:
		if module != null:
			total += module.get_ammo_capacity()

	return total


# Beacon racks. Beacons are bought at undock: RunLink takes out the ones the player didn't buy.
func get_beacon_count() -> int:
	var total := 0

	for module in modules:
		if module is BeaconRack:
			total += (module as BeaconRack).count

	return total


func get_beacon_capacity() -> int:
	var total := 0

	for module in modules:
		if module is BeaconRack:
			total += (module as BeaconRack).capacity

	return total


func remove_beacons(amount: int) -> void:
	for module in modules:
		if amount <= 0:
			return

		var rack := module as BeaconRack

		if rack == null:
			continue

		var taken := mini(amount, rack.count)
		rack.count -= taken
		rack.queue_redraw()
		amount -= taken


func restock() -> void:
	for module in modules:
		if module != null:
			module.restock()


# --- Mass, for ShipMass


func get_total_mass() -> float:
	var total := 0.0

	for module in modules:
		if module != null:
			total += module.get_mass()

	return total


# Sum of mass * position over every module, in the ship's space. ShipMass divides by the total.
func get_weighted_position_sum() -> Vector2:
	var total := Vector2.ZERO

	for module in modules:
		if module != null:
			total += ship.to_local(module.get_mass_center()) * module.get_mass()

	return total


# --- Messages


func relay_message(module: SoftPoint, text: String) -> void:
	message.emit(modules.find(module), text)


# --- Internals


func _put_on(mount_index: int, module: SoftPoint) -> void:
	if module.get_parent() != null:
		module.get_parent().remove_child(module)

	mounts[mount_index].add_child(module)
	module.transform = Transform2D.IDENTITY
	modules[mount_index] = module
	module.attach(ship, self, mounts[mount_index], get_action(mount_index))
	layout_changed.emit()


func _take_off(mount_index: int) -> SoftPoint:
	var module := modules[mount_index]
	module.detach()
	mounts[mount_index].remove_child(module)
	modules[mount_index] = null
	layout_changed.emit()
	return module


func _release_as_prop(mount_index: int, push: Vector2, spin: float) -> void:
	var module := modules[mount_index]
	var at := module.global_transform
	var velocity := SoftLink.velocity_at(ship, module.get_mass_center()) + push

	_take_off(mount_index)
	var mass := module.get_mass() # Once off: a rock bolter has let go of its rock by then

	var prop := ModuleProp.new()
	prop.hold(module)
	ship.get_parent().add_child(prop)
	prop.global_transform = at
	prop.linear_velocity = velocity
	prop.angular_velocity = ship.angular_velocity + spin

	# Newton: what pushes the module out pushes the ship back.
	ship.apply_impulse(-push * mass, at.origin - ship.global_position)
	ignore_collisions_for(prop, 1.0)


func _recover_module(prop: ModuleProp) -> bool:
	var best := -1
	var best_distance := INF

	for i in mounts.size():
		if modules[i] != null:
			continue

		var distance := mounts[i].global_position.distance_to(prop.global_position)

		if distance < best_distance:
			best_distance = distance
			best = i

	if best < 0:
		return false

	_absorb_momentum(prop)
	var module := prop.release_module()
	_put_on(best, module)
	prop.queue_free()
	message.emit(best, "%s recovered" % module.get_type_name())
	return true


# The prop becomes part of the ship: momentum is conserved, like the hangar's catch.
# ShipMass adds the prop's mass on the next frame.
func _absorb_momentum(prop: RigidBody2D) -> void:
	var total_mass := ship.mass + prop.mass
	ship.linear_velocity = (ship.linear_velocity * ship.mass + prop.linear_velocity * prop.mass) / total_mass


func _tick_ignored(delta: float) -> void:
	for id in _ignored.keys():
		var body := instance_from_id(id) as RigidBody2D

		if body == null:
			_ignored.erase(id)
			continue

		_ignored[id] -= delta

		if _ignored[id] <= 0.0:
			_ignored.erase(id)
			ship.remove_collision_exception_with(body)


func _on_ship_body_shape_entered(_body_rid: RID, _body: Node, _body_shape_index: int, local_shape_index: int) -> void:
	if not tear_off_enabled or local_shape_index < 0:
		return

	var owner_id := _find_shape_owner(local_shape_index)

	if owner_id < 0:
		return

	var module := ship.shape_owner_get_owner(owner_id) as SoftPoint

	if module == null or module.ship != ship:
		return

	var impulse := (ship.linear_velocity - _last_velocity).length() * ship.mass

	if impulse >= module.break_impulse:
		tear_off.call_deferred(module) # Not while the physics server is reporting contacts


# shape_find_owner() errors on an index that no longer exists (shapes change between the
# physics step and this report: the rock bolter rebuilds its shapes, modules come and go).
func _find_shape_owner(shape_index: int) -> int:
	var count := 0

	for owner_id in ship.get_shape_owners():
		count += ship.shape_owner_get_shape_count(owner_id)

	if shape_index >= count:
		return -1

	return ship.shape_find_owner(shape_index)
