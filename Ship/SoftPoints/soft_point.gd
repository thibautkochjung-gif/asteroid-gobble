class_name SoftPoint
extends Node2D

# Base class for every soft point: a utility module bolted on the outside of the hull.
# ShipSoftPoints adds it under a mount, then calls attach(). The module's space is the mount's:
# +x points outward, away from the hull. Everything is drawn in code, on 2 px texels.
#
# Physical, like any other part of the ship:
# - Its footprint (a rectangle in mount space) becomes a collision shape on the ship's body.
#   Rocks bump into it, and you scrape it when you scrape a rock.
# - Its mass counts at its own position (ShipMass asks ShipSoftPoints), so a heavy module on one
#   side moves the centre of mass, and the thrusters then turn the ship differently.
# - Hits on the footprint don't tear it off (ShipSoftPoints.tear_off_enabled is off). A jettisoned
#   module floats away as a ModuleProp, with whatever it held, and goes back on an empty mount
#   when you touch it gently.
#
# Input, one key per mount (ShipSoftPoints sets use_action):
# - pressing the key arms the module (ShipSoftPoints.arm): it shows where it will throw or act, and
#   LMB then calls _on_tap(). Pressing the key again, or RMB, disarms it. Pressing another mount's key
#   moves the aim to that module. Modules with nothing to aim (has_tap_action() false: drop tank,
#   ballast...) don't arm: a tap only shows a hint;
# - holding the key past hold_time disarms it and calls _on_hold_started() once, _on_holding() every
#   frame while it's held, and _on_hold_ended() on release. Only if has_hold_action(): otherwise
#   holding the key just keeps the aim up.
# Holding jettisons the module by default, if can_jettison. Modules with a better use for the
# hold (detonate, reel in) override _on_hold_started() and has_hold_action().
# Holding show_aim_preview (mouse 4 or left Alt) makes every loaded launcher draw where it would
# send its shot, armed or not. See "Aim preview" below.
#
# Hooks the ship's systems call through ShipSoftPoints: fuel (drop tank), ammo (ammo box), restocking at the station, and taking back props that come home (racks).

# Scenes and saves store these as numbers: new types go at the end, and a removed type's number is
# never reused (7 was the capacitor pack, removed with the power system).
enum Type { DROP_TANK = 0, ROCK_BOLTER = 1, BEACON_RACK = 2, HARPOON = 3, CHARGE_RACK = 4, MAGNETIC_CLAMP = 5, BALLAST = 6, PROBE_RACK = 8, FLARE_RACK = 9, CACHE_BUOY = 10, INGOT_CANISTER = 11, AMMO_BOX = 12, ORE_CANISTER = 13, MAGNETIC_PICKER = 14, DEFLECTOR_PROW = 15, FACET_FINDER = 16, CORE_READER = 17 }

const TYPE_NAMES := {
	Type.DROP_TANK: "Drop tank",
	Type.ROCK_BOLTER: "Rock bolter",
	Type.BEACON_RACK: "Beacon rack",
	Type.HARPOON: "Harpoon winch",
	Type.CHARGE_RACK: "Demolition charges",
	Type.MAGNETIC_CLAMP: "Magnetic clamp",
	Type.BALLAST: "Ballast pod",
	Type.PROBE_RACK: "Survey probes",
	Type.FLARE_RACK: "Flares",
	Type.CACHE_BUOY: "Cache buoy",
	Type.INGOT_CANISTER: "Ingot canister",
	Type.AMMO_BOX: "Ammo box",
	Type.ORE_CANISTER: "Ore canister",
	Type.MAGNETIC_PICKER: "Magnetic picker",
	Type.DEFLECTOR_PROW: "Deflector prow",
	Type.FACET_FINDER: "Facet finder",
	Type.CORE_READER: "Core reader",
}

const TEXEL: float = 2.0
const AIM_ACTION: StringName = &"show_aim_preview"
const AIM_DASH: float = 6.0 # px
const ARMED_BLINK: float = 4.0 # Blinks per second of the armed brackets

@export var footprint: Rect2 = Rect2(0, -8, 8, 16) # Mount space, px. x >= 0 is outside the hull
@export var dry_mass: float = 1.0 # Without its load (fuel, items...)
@export var break_impulse: float = 1500.0 # mass * px/s. Only used if ShipSoftPoints.tear_off_enabled: a hit this hard tears it off
@export var can_jettison: bool = false # Holding the key throws the whole module away
@export var hold_time: float = 0.35 # s. Shorter is a tap
@export var jettison_speed: float = 20.0 # px/s outward, on top of the ship's own motion
@export var toughness: float = 1.0 # Times a standard part's points (PartHealth). Subclasses may set it in _init()

@export_group("Aim preview")
@export var aim_color: Color = Color(0.85, 0.9, 1.0, 0.35) # Nothing on the path
@export var aim_hit_color: Color = Color(1.0, 0.8, 0.25, 0.9) # The shot would hit something

@export_group("Colors")
@export var outline_color: Color = Color(0.06, 0.055, 0.07)
@export var body_color: Color = Color(0.46, 0.44, 0.4)
@export var accent_color: Color = Color(0.83, 0.64, 0.16)
@export var light_on_color: Color = Color(0.4, 1.0, 0.5)
@export var light_off_color: Color = Color(0.2, 0.25, 0.22)

var soft_point_type: Type = Type.DROP_TANK # Set by ShipSoftPoints
var ship: RigidBody2D # Set by attach(). Null while the module floats loose
var soft_points: ShipSoftPoints
var mount: SoftPointMount
var use_action: StringName

var _shape_owner: int = -1
var _is_pressed: bool = false
var _is_holding: bool = false
var _press_time: float = 0.0
var _was_aiming: bool = false
var condition: float = 1.0 # Set by ShipSoftPoints from the loadout (ShipLoadout.conditions): the part starts at this share of its points
var _health: PartHealth


func _process(delta: float) -> void:
	if ship == null or use_action.is_empty():
		return

	_read_input(delta)
	_update_aim_preview()


func _draw() -> void:
	_draw_module()

	if _is_aiming():
		_draw_aim_preview()

	if is_armed():
		_draw_armed_marker()


# --- Mounting


func attach(new_ship: RigidBody2D, new_soft_points: ShipSoftPoints, new_mount: SoftPointMount, action: StringName) -> void:
	ship = new_ship
	soft_points = new_soft_points
	mount = new_mount
	use_action = action
	_create_shape()
	_on_attached()
	queue_redraw()


# Before the module leaves its mount (jettisoned, torn off, swapped out).
func detach() -> void:
	if ship == null:
		return

	if _is_holding:
		_on_hold_ended()

	if soft_points != null and soft_points.armed == self:
		soft_points.disarm()

	_on_detached()
	_remove_shape()
	_is_pressed = false
	_is_holding = false
	ship = null
	soft_points = null
	mount = null
	use_action = &""
	queue_redraw()


func is_attached() -> bool:
	return ship != null


func get_type_name() -> String:
	return TYPE_NAMES[soft_point_type]


# --- Damage (see ShipDamage)
# Damaged: weaker launches, weaker clamp, slower reel. Broken: the key does nothing.
# The health stays with the module: jettison it and pick it back up, it's still damaged.


func get_part_health() -> PartHealth:
	if _health == null:
		_health = PartHealth.new(toughness)
		_health.set_condition(condition)

	return _health


func get_part_name() -> String:
	return get_type_name()


func get_performance() -> float:
	return get_part_health().get_performance()


# Shortest distance to the footprint.
func get_hit_distance(global_point: Vector2) -> float:
	var local := to_local(global_point)
	return local.distance_to(local.clamp(footprint.position, footprint.end))


# Where the wear marks go (DamageMarks), in global coordinates: the middle of the footprint.
func get_damage_points() -> PackedVector2Array:
	return PackedVector2Array([to_global(footprint.get_center())])


# --- Mass


func get_mass() -> float:
	return dry_mass + _get_load_mass()


# Global position where the module's mass sits.
func get_mass_center() -> Vector2:
	return to_global(footprint.get_center())


# True when the module's mass changes during a run (fuel, ammo, items, a held rock). A ballast
# balances the ship only for the mass it has now: see ShipMass.get_variable_mass_names().
func has_variable_mass() -> bool:
	return false


# --- Text for the HUD


func get_status_text() -> String:
	return ""


# What LMB (once armed) and holding the key do right now, e.g. "LMB: fire  hold: reel in".
func get_controls_text() -> String:
	return "hold: jettison" if can_jettison else ""


# True while the module is out doing its job (line out, bolted on): the cockpit lights its switch.
func is_engaged() -> bool:
	return false


# True while its key has armed it: LMB will use it.
func is_armed() -> bool:
	return soft_points != null and soft_points.armed == self


# --- What the key does. See "Input" at the top.


# False for modules whose tap does nothing useful: their key never arms them.
func has_tap_action() -> bool:
	return true


# True when holding the key does something right now (jettison, detonate, reel in).
func has_hold_action() -> bool:
	return can_jettison


# LMB while armed. ShipSoftPoints calls it, after disarming.
func use_armed() -> void:
	if ship == null:
		return

	if get_part_health().is_broken():
		say("Damaged, not responding")
		return

	_on_tap()


# --- Hooks for the ship's systems. Defaults: the module has none of these.


# Fuel the thrusters can burn. Returns how much was given.
func draw_fuel(_amount: float) -> float:
	return 0.0


func get_fuel() -> float:
	return 0.0


func get_fuel_capacity() -> float:
	return 0.0


# Rounds the hardpoint weapons can load. Returns how many were given.
func draw_ammo(_count: int) -> int:
	return 0


# Takes in up to count rounds (the fab shop). Returns how many it took.
func add_ammo(_count: int) -> int:
	return 0


func get_ammo() -> int:
	return 0


func get_ammo_capacity() -> int:
	return 0


# Station service: refill, reload. Prototype: the pause menu's debug button.
func restock() -> void:
	pass


# Would this module take back this prop (a rack with room for it)?
func accepts_prop(_prop: SpaceProp) -> bool:
	return false


# Takes the prop back. The module frees it. Returns false if it couldn't.
func recover_prop(_prop: SpaceProp) -> bool:
	return false


# --- For the subclasses


func _on_attached() -> void:
	pass


# Let go of anything held, stop anything running: the module is leaving the ship.
func _on_detached() -> void:
	pass


func _on_tap() -> void:
	pass


func _on_hold_started() -> void:
	if can_jettison:
		soft_points.jettison(self)


func _on_holding(_delta: float) -> void:
	pass


func _on_hold_ended() -> void:
	pass


func _get_load_mass() -> float:
	return 0.0


func _draw_module() -> void:
	_draw_plate(footprint, body_color)


# Shows a short line on the HUD, tagged with the mount's key.
func say(text: String) -> void:
	if soft_points != null:
		soft_points.relay_message(self, text)


func get_outward() -> Vector2:
	return global_transform.x.normalized()


# Outer face of the module, middle. Where things leave from and where pads grip.
func get_tip() -> Vector2:
	return to_global(Vector2(footprint.end.x, footprint.get_center().y))


func get_ship_velocity_at(global_point: Vector2) -> Vector2:
	return SoftLink.velocity_at(ship, global_point)


# Where props go: the node the ship flies in.
func get_space() -> Node:
	return ship.get_parent()


# Puts a prop in space at a global point, moving with the ship there plus `push`.
# The ship gets the opposite push (Newton's third law), at the module.
func launch_prop(prop: SpaceProp, at: Vector2, push: Vector2) -> void:
	push *= get_performance() # Damaged launcher: weaker shot (the aim preview knows)
	get_space().add_child(prop)
	prop.global_position = at
	prop.rotation = global_rotation
	prop.linear_velocity = get_ship_velocity_at(at) + push
	prop.angular_velocity = ship.angular_velocity
	ship.apply_impulse(-push * prop.mass, at - ship.global_position)
	soft_points.ignore_collisions_for(prop, 0.5)


# Outline, fill, a light edge, a dark edge: same plate as the hull.
func _draw_plate(rect: Rect2, color: Color) -> void:
	draw_rect(rect, outline_color)

	var inner := rect.grow(-TEXEL)

	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return

	draw_rect(inner, color)
	draw_rect(Rect2(inner.position, Vector2(TEXEL, inner.size.y)), color.lightened(0.2))
	draw_rect(Rect2(inner.end.x - TEXEL, inner.position.y, TEXEL, inner.size.y), color.darkened(0.3))


func _draw_light(at: Vector2, is_on: bool) -> void:
	draw_rect(Rect2(at - Vector2(TEXEL, TEXEL), Vector2(TEXEL * 2.0, TEXEL * 2.0)), outline_color)
	draw_rect(Rect2(at - Vector2(TEXEL, TEXEL) * 0.5, Vector2(TEXEL, TEXEL)), light_on_color if is_on else light_off_color)


# A gauge across the module (along the hull), filled from one end. ratio 0..1.
func _draw_gauge(rect: Rect2, ratio: float, fill_color: Color, empty_color: Color) -> void:
	draw_rect(rect, outline_color)

	var inner := rect.grow(-TEXEL * 0.5)
	draw_rect(inner, empty_color)

	var length := snappedf(inner.size.y * clampf(ratio, 0.0, 1.0), TEXEL)
	draw_rect(Rect2(inner.position.x, inner.end.y - length, inner.size.x, length), fill_color)


# --- Aim preview
# While show_aim_preview is held, a launcher draws where a tap would send its shot: a dashed line
# along the real path (the ship's own motion and spin included), up to the first thing it would
# hit. Launchers override get_aim_speed(), and get_aim_range() / find_aim_hit() if needed.


# px/s outward that a tap would add to the ship's motion. 0: nothing to aim right now.
func get_aim_speed() -> float:
	return 0.0


# How far the preview reaches from the tip, in px.
func get_aim_range() -> float:
	return 160.0


# Modules that act on what's in front of them (bolter, clamp): how far out they reach, in px.
# While armed, a short line shows it, lit when a rock is within reach. 0: no line.
func get_use_reach() -> float:
	return 0.0


# First thing on the segment a shot would hit: { "point": Vector2 }, or {} if none.
# By default, rock cells only.
func find_aim_hit(from: Vector2, to: Vector2) -> Dictionary:
	var hits := Asteroid.find_hits_on_ray(get_tree(), from, to, 1)

	if hits.is_empty():
		return {}

	var direction := (to - from).normalized()
	return { "point": from + direction * float(hits[0]["distance"]) }


# --- Internals


func _is_aiming() -> bool:
	if ship == null or get_aim_speed() <= 0.0:
		return false

	return is_armed() or Input.is_action_pressed(AIM_ACTION)


# Redraws every frame while aiming or armed (the ship moves under the line), and once more when it stops.
func _update_aim_preview() -> void:
	var is_aiming := _is_aiming() or is_armed()

	if is_aiming or _was_aiming:
		queue_redraw()

	_was_aiming = is_aiming


# Same velocity as a real shot: the ship's velocity at the tip (spin included) plus the push.
func _draw_aim_preview() -> void:
	var from := get_tip()
	var velocity := get_ship_velocity_at(from) + get_outward() * get_aim_speed() * get_performance()
	var to := from + velocity.normalized() * get_aim_range()
	var hit := find_aim_hit(from, to)

	if hit.is_empty():
		draw_dashed_line(to_local(from), to_local(to), aim_color, TEXEL * 0.5, AIM_DASH)
		return

	var point := to_local(hit["point"])
	draw_dashed_line(to_local(from), point, aim_hit_color, TEXEL * 0.5, AIM_DASH)
	draw_rect(Rect2(point - Vector2(TEXEL, TEXEL) * 1.5, Vector2(TEXEL, TEXEL) * 3.0), aim_hit_color, false, TEXEL * 0.5)


# Armed: blinking brackets around the module, and its reach (get_use_reach) if it has one.
func _draw_armed_marker() -> void:
	var is_lit := fmod(Time.get_ticks_msec() / 1000.0 * ARMED_BLINK, 1.0) < 0.6
	var color := aim_hit_color if is_lit else aim_color
	var box := footprint.grow(TEXEL * 2.0)
	var arm := TEXEL * 2.0

	for corner in [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]:
		var x_side := 1.0 if corner.x == box.position.x else -1.0
		var y_side := 1.0 if corner.y == box.position.y else -1.0
		draw_line(corner, corner + Vector2(arm * x_side, 0.0), color, TEXEL * 0.5)
		draw_line(corner, corner + Vector2(0.0, arm * y_side), color, TEXEL * 0.5)

	var reach := get_use_reach()

	if reach <= 0.0:
		return

	var from := get_tip()
	var to := from + get_outward() * reach
	var hit := find_aim_hit(from, to)
	var end := to if hit.is_empty() else hit["point"] as Vector2
	draw_dashed_line(to_local(from), to_local(end), aim_color if hit.is_empty() else aim_hit_color, TEXEL * 0.5, AIM_DASH * 0.5)

	if not hit.is_empty():
		draw_rect(Rect2(to_local(end) - Vector2(TEXEL, TEXEL) * 1.5, Vector2(TEXEL, TEXEL) * 3.0), aim_hit_color, false, TEXEL * 0.5)


# Press: arm (or disarm if armed). Hold: the hold action, if any. See "Input" at the top.
func _read_input(delta: float) -> void:
	if CommsChannel.takes_number_keys and not _is_pressed:
		return # The comms panel is open: keys 1-4 answer the radio

	if Input.is_action_just_pressed(use_action):
		if get_part_health().is_broken():
			say("Damaged, not responding")
			return

		_is_pressed = true
		_is_holding = false
		_press_time = 0.0

		if is_armed():
			soft_points.disarm()
		elif has_tap_action():
			soft_points.arm(self)

	if not _is_pressed:
		return

	if Input.is_action_pressed(use_action):
		_press_time += delta

		if not _is_holding and _press_time >= hold_time and has_hold_action():
			_is_holding = true

			if is_armed():
				soft_points.disarm()

			_on_hold_started()

		# The hold may have jettisoned the module.
		if _is_holding and ship != null:
			_on_holding(delta)

		return

	_is_pressed = false

	if _is_holding:
		_is_holding = false
		_on_hold_ended()
	elif not has_tap_action():
		_on_tap() # Nothing to aim: the hint ("hold to jettison")


# One rectangle on the ship's own body, so the module collides as part of the ship.
# Same technique as the robot arm's hitbox: a shape owner, no CollisionShape2D node.
func _create_shape() -> void:
	var shape := RectangleShape2D.new()
	shape.size = footprint.size
	_shape_owner = ship.create_shape_owner(self)
	ship.shape_owner_add_shape(_shape_owner, shape)
	ship.shape_owner_set_transform(_shape_owner, ship.global_transform.affine_inverse() * global_transform * Transform2D(0.0, footprint.get_center()))


func _remove_shape() -> void:
	if _shape_owner >= 0 and is_instance_valid(ship):
		ship.remove_shape_owner(_shape_owner)

	_shape_owner = -1
