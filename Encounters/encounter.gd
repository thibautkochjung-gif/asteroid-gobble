class_name Encounter
extends Node

# One random encounter (EncounterDirector): another pilot met in the field, their ship, their
# comms contact, and what happens next. Subclasses set it up in begin() and call finish() when
# it's over; the director then frees this node. A ship that outlives its encounter (a miner who
# keeps mining) stays in space and vanishes once the player is far away (NpcPilot.despawn_distance).

signal finished

var director: EncounterDirector
var comms: CommsChannel
var ship: RigidBody2D # The player's
var ship_damage: ShipDamage
var field: AsteroidField
var depth: float = 0.3 # 0 at the belt's edge, 1 at its deepest
var rolls := RandomNumberGenerator.new()
var contact: CommsChannel.Contact
var pilot: NpcPilot

var _is_finished: bool = false


# Virtual. Puts the encounter in space. False if it can't happen here (no rock to sit next to...):
# the director then tries again later and nothing is used up.
func begin() -> bool:
	return false


# Virtual. A short name for the dev menu and the logs.
func get_title() -> String:
	return "Encounter"


func finish() -> void:
	if _is_finished:
		return

	_is_finished = true

	if contact != null:
		comms.retire_contact(contact)

	if is_instance_valid(pilot) and not pilot.is_ejected:
		pilot.despawn_distance = get_leave_distance() * 1.2
		pilot.is_hostile = false

		if pilot.gun != null:
			pilot.gun.is_firing = false

	finished.emit()


func is_finished() -> bool:
	return _is_finished


# --- Helpers for the subclasses


func say(text: String) -> void:
	comms.say(contact, text)


func say_one_of(lines: Array) -> void:
	say(str(lines[rolls.randi_range(0, lines.size() - 1)]))


func pick(lines: Array) -> String:
	return str(lines[rolls.randi_range(0, lines.size() - 1)])


func is_player_alive() -> bool:
	return is_instance_valid(ship) and ship_damage != null and not ship_damage.is_destroyed


func get_player_distance(point: Vector2) -> float:
	return ship.global_position.distance_to(point)


# Speed (px/s) at which the player moves away from a point. Negative: toward it.
func get_receding_speed(point: Vector2) -> float:
	var away := (ship.global_position - point).normalized()
	return ship.linear_velocity.dot(away)


# Width of the view (px of world) at the widest zoom the player can pick.
func get_zoomed_out_width() -> float:
	var view := ship.get_viewport().get_visible_rect().size
	var camera := ship.get_viewport().get_camera_2d()
	var widest := 0.3 / Settings.ui_scale

	if camera != null and camera.has_method(&"get_widest_zoom"):
		widest = camera.call(&"get_widest_zoom")

	return view.x / maxf(widest, 0.05)


# How far the player must go for an encounter to count them as gone: two zoomed-out screens.
func get_leave_distance() -> float:
	return get_zoomed_out_width() * 2.0


# Price that grows with depth: `shallow` credits at the belt's edge, `deep` at its bottom.
func get_depth_price(shallow: float, deep: float) -> int:
	var price := lerpf(shallow, deep, pow(clampf(depth, 0.0, 1.0), 1.4))
	return maxi(50, roundi(price / 50.0) * 50)


# A hull for another miner at this depth: small ones near the edge, bigger ones deeper.
func pick_miner_hull() -> StringName:
	var options: Array[StringName] = [&"bucket", &"keg", &"crab", &"commuter", &"harrier", &"bulwark", &"harvester"]
	var weights := PackedFloat32Array([1.2 - depth, 1.0 - depth * 0.8, 1.0 - depth * 0.6, 0.6 + depth * 0.4, 0.3 + depth * 0.5, depth * 0.8, depth * 0.6])
	var usable: Array[StringName] = []
	var usable_weights := PackedFloat32Array()

	for i in options.size():
		if WreckTemplate.load_for(options[i]) != null and weights[i] > 0.0:
			usable.append(options[i])
			usable_weights.append(weights[i])

	if usable.is_empty():
		return &""

	return usable[rolls.rand_weighted(usable_weights)]


# A callsign like "Kowalski, MV Tern".
func make_callsign() -> String:
	var names := ["Okafor", "Brandt", "Ruiz", "Halloran", "Ivanova", "Teague", "Marchetti", "Osei", "Lindqvist", "Ferreira", "Dube", "Novak", "Achterberg", "Sato", "Mbeki", "Quill"]
	return str(names[rolls.randi_range(0, names.size() - 1)])


# True if the point is in the camera's view (shrunk by `margin` px of world).
static func is_on_screen(viewport: Viewport, point: Vector2, margin: float = 0.0) -> bool:
	var view := viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
	return view.grow(-margin).has_point(point)


# The camera's view in world coordinates.
static func get_view_rect(viewport: Viewport) -> Rect2:
	return viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
