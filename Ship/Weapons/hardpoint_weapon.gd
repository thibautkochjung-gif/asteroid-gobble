class_name HardpointWeapon
extends Node2D

# Base class for every swappable hardpoint weapon.
# ShipHardpoints sets weapon_type, fire_action, ship and hangar before add_child(),
# so one weapon scene works on any slot and any mouse button.
# Every weapon scene needs a Muzzle (Marker2D), anywhere in the scene: where the shot leaves from,
# or the drill's tip.

@warning_ignore("unused_signal") # Emitted by the subclasses
signal cooldown_blocked(time_left: float)
@warning_ignore("unused_signal") # Emitted by the subclasses
signal message(text: String) # A short line for the cockpit's terminal ("reloading", "out of ammo")

enum Type {
	LASER,
	DRILL,
	PROJECTILE_LAUNCHER,
	GRABBER,
	PLASMA_GUN,
	NET_LAUNCHER,
	SCANNER,
	PRECISION_SCANNER,
	HYDRAULIC_SPLITTER,
	TRACTOR_BEAM,
	HEAVY_TRACTOR_BEAM,
	SMART_TRACTOR_BEAM,
	BREACHING_LANCE,
	DEFLECTOR_PROW, # Retired: the deflector prow is a soft point now (SoftPoint.Type.DEFLECTOR_PROW). Kept for the numbers
	DISCOMBOBULATOR,
	RAM_DOORS,
	PARTING_BEAM,
	GAS_STRAW,
	PUMP_STRAW,
	SIPHON_HARPOON,
	TAPROOT_SIPHON,
	APPRAISAL_SCANNER,
	BORE_DRILL,
	FOCUSED_LASER,
} # New types go at the end: scenes store them as numbers

const TYPE_NAMES := {
	Type.LASER: "Laser",
	Type.DRILL: "Drill",
	Type.PROJECTILE_LAUNCHER: "Projectile launcher",
	Type.GRABBER: "Grabber",
	Type.PLASMA_GUN: "Plasma gun",
	Type.NET_LAUNCHER: "Net launcher",
	Type.SCANNER: "Scanner",
	Type.PRECISION_SCANNER: "Precision scanner",
	Type.HYDRAULIC_SPLITTER: "Hydraulic splitter",
	Type.TRACTOR_BEAM: "Tractor beam",
	Type.HEAVY_TRACTOR_BEAM: "Heavy tractor beam",
	Type.SMART_TRACTOR_BEAM: "Smart tractor beam",
	Type.BREACHING_LANCE: "Breaching lance",
	Type.DEFLECTOR_PROW: "Deflector prow",
	Type.DISCOMBOBULATOR: "Discombobulator",
	Type.RAM_DOORS: "Ram doors",
	Type.PARTING_BEAM: "Parting beam",
	Type.GAS_STRAW: "Gas straw",
	Type.PUMP_STRAW: "Pump straw",
	Type.SIPHON_HARPOON: "Siphon harpoon",
	Type.TAPROOT_SIPHON: "Taproot siphon",
	Type.APPRAISAL_SCANNER: "Appraisal scanner",
	Type.BORE_DRILL: "Bore drill",
	Type.FOCUSED_LASER: "Focused laser",
}

# Shared by every weapon that has a second function (tractor push/pull, net tow).
const MODE_ACTION: StringName = &"hardpoint_mode"
const TOW_ACTION: StringName = &"net_tow"
const AIM_TOLERANCE: float = 0.01 # rad, about half a degree. See is_on_target()

@export_group("Aiming")
@export var aim_arc_degrees: float = 0.0 # Whole arc the mouse can aim in, centred on the slot's axis. 0 = fixed
@export var aim_speed_degrees: float = 120.0 # How fast the weapon turns toward the mouse, degrees per second

var weapon_type: Type = Type.LASER # Set by ShipHardpoints
var fire_action: StringName # Set by ShipHardpoints
var ship: RigidBody2D # Set by ShipHardpoints
var hangar: Hangar # Set by ShipHardpoints
var ammo_source: ShipHardpoints # Set by ShipHardpoints. null = unlimited ammo (test scenes)
var settings_key: String = "" # Set by ShipHardpoints: where the ship menu saves this weapon's settings (ShipLoadout.module_settings)
var toughness: float = 1.0 # Times a standard part's points (PartHealth). Sturdier weapons raise it in _init()
var is_damage_proof: bool = true # Impacts don't wear hard points. Only the ship's destruction breaks them
var condition: float = 1.0 # Set by ShipHardpoints from the loadout (ShipLoadout.conditions): the part starts at this share of its points
var last_cuts: Array[Asteroid] = [] # The rocks this tool last cut into (note_cut). FieldTips reads them: the gem tip
var last_cut_msec: int = -1 # When (Time.get_ticks_msec). -1: never

var _health: PartHealth

@onready var muzzle: Marker2D = find_child("Muzzle") as Marker2D


# --- Settings (ship menu, J)
# A weapon with player settings overrides these three. ShipHardpoints calls apply_settings() before
# add_child(), with what the loadout saved for this slot and type ({} the first time).
# Saved through JSON: numbers come back as floats, so convert them in apply_settings().


func has_settings() -> bool:
	return false


func get_settings() -> Dictionary:
	return {}


func apply_settings(_settings: Dictionary) -> void:
	pass


# --- Damage (see ShipDamage)


# Mining tools call this when they cut into rocks: the drill while it bites, the laser when it fires.
func note_cut(rocks: Array[Asteroid]) -> void:
	last_cuts = rocks
	last_cut_msec = Time.get_ticks_msec()


# True if the tool cut into a rock within the last `seconds`.
func has_cut_within(seconds: float) -> bool:
	return last_cut_msec >= 0 and Time.get_ticks_msec() - last_cut_msec <= seconds * 1000.0


func get_part_health() -> PartHealth:
	if _health == null:
		_health = PartHealth.new(toughness)
		_health.is_invulnerable = is_damage_proof
		_health.set_condition(condition)

	return _health


func get_part_name() -> String:
	return TYPE_NAMES[weapon_type]


# What the cockpit's button shows. Weapons with a mode or a stock override it ("TRACTOR PUSH").
func get_button_title() -> String:
	return get_part_name()


# Station service, after ShipHardpoints.restock_ammo(). For weapons with their own stock (lances).
func restock() -> void:
	pass


# 1 = just fired, 0 = ready to fire. Weapons without a cooldown keep this default.
func get_cooldown_ratio() -> float:
	return 0.0


# --- Ammo. Weapons that don't use any keep these defaults.


# Rounds inside the weapon (its magazine), already taken out of the ship's storage.
func get_loaded_ammo() -> int:
	return 0


func get_magazine_size() -> int:
	return 0


# Empty and nothing left to reload from: the cockpit greys the button out.
func is_out_of_ammo() -> bool:
	return false


# What each weapon multiplies its output by: 0 when broken.
func get_performance() -> float:
	return get_part_health().get_performance()


# Shortest distance to the line from the mount to the muzzle. Arm weapons use their links instead.
func get_hit_distance(global_point: Vector2) -> float:
	var closest := Geometry2D.get_closest_point_to_segment(global_point, global_position, muzzle.global_position)
	return closest.distance_to(global_point)


# Where the wear marks go (DamageMarks), in global coordinates: halfway along the barrel. Arm weapons use their joints instead.
func get_damage_points() -> PackedVector2Array:
	return PackedVector2Array([global_position.lerp(muzzle.global_position, 0.5)])


func get_forward() -> Vector2:
	return muzzle.global_transform.x.normalized()


# --- Mouse aiming. The weapon node itself turns inside its slot, so the sprite, the muzzle and
# the beam all follow. Rotation 0 is the slot's axis.


# Turns toward the mouse, stopping at the edge of the arc.
func update_aim(delta: float) -> void:
	if aim_arc_degrees <= 0.0:
		return

	_turn_toward(get_aim_angle(), delta)


# The rotation the mouse asks for, clamped to the arc. 0 for a fixed weapon.
func get_aim_angle() -> float:
	if aim_arc_degrees <= 0.0:
		return 0.0

	var slot := get_parent() as Node2D
	var to_mouse := slot.to_local(get_global_mouse_position()) - position
	var half_arc := deg_to_rad(aim_arc_degrees) / 2.0
	return clampf(to_mouse.angle(), -half_arc, half_arc)


# The barrel points where the mouse asks. Weapons that fire on release wait for this, so a quick
# click doesn't send the shot along wherever the barrel happened to be mid-turn.
func is_on_target() -> bool:
	return absf(angle_difference(rotation, get_aim_angle())) <= AIM_TOLERANCE


# Swings back to the slot's axis.
func reset_aim(delta: float) -> void:
	_turn_toward(0.0, delta)


func _turn_toward(target_angle: float, delta: float) -> void:
	rotation = rotate_toward(rotation, target_angle, deg_to_rad(aim_speed_degrees) * delta)


# Velocity of the ship's material at a global point: linear + the part due to its spin.
# Things launched or thrown from the ship start with it, so they keep the ship's inertia.
func get_ship_velocity_at(global_point: Vector2) -> Vector2:
	if ship == null:
		return Vector2.ZERO

	var offset := global_point - ship.to_global(ship.center_of_mass)
	return ship.linear_velocity + Vector2(-ship.angular_velocity * offset.y, ship.angular_velocity * offset.x)


# Draws a straight line of the given length along the muzzle's axis, fading out over the last
# fade_length px before max_range. A line cut short by a hit fades only as far as it reaches into
# that stretch, so a close target keeps a solid line.
# Uses the Line2D's gradient, which replaces its default_color.
func set_range_line(line: Line2D, length: float, color: Color, max_range: float, fade_length: float) -> void:
	line.points = PackedVector2Array([Vector2.ZERO, Vector2(length, 0.0)])

	if line.gradient == null:
		line.gradient = Gradient.new()

	var fade_start := maxf(max_range - fade_length, 0.0)
	var end_color := color

	if fade_length > 0.0:
		end_color.a *= clampf(inverse_lerp(max_range, fade_start, length), 0.0, 1.0)

	var solid_end := clampf(fade_start / length, 0.0, 1.0) if length > 0.0 else 1.0
	line.gradient.offsets = PackedFloat32Array([0.0, solid_end, 1.0])
	line.gradient.colors = PackedColorArray([color, color, end_color])
