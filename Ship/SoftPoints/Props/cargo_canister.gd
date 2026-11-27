class_name CargoCanister
extends SpaceProp

# Cargo taken out of the rooms and thrown overboard (CanisterRack), to lighten the ship or to come
# back for later. Heavy: it weighs what its ore weighs.
# Two kinds: ingots (liquid ore from the ingot holds) and raw cells (from the ore bins).
# Touch it gently to take it back: the cargo goes back into the rooms, as much as fits.
# A canister in the hold unpacks into the rooms too (Hangar).
#
# Canisters sent by a cache chute (send_to) fly to their spot on a small engine first: no
# collisions on the way (it flies over the field, like the drones), then it stops dead, turns
# its collisions back on and waits there. The chute picks a spot clear of rocks and props.

enum Cargo { INGOTS, ORE }

@export var cargo: Cargo = Cargo.INGOTS
@export var empty_mass: float = 1.0

# Ingots: CellMaterials.Id -> units.
# Raw cells: Vector2i(material, ore it counts as) -> cells, the same entries as OreBinRoom.contents.
var contents: Dictionary = {}
var destination := Vector2.INF # Where it's flying to (send_to). INF: not flying
var travel_speed: float = 120.0 # px/s, cruising
var travel_acceleration: float = 40.0 # px/s²

var _layers: Vector2i = Vector2i.ZERO # Collision layer and mask, kept aside while flying


func _init() -> void:
	super()
	radius = 6.0
	body_color = Color(0.8, 0.72, 0.56)
	marker_color = Color(0.92, 0.86, 0.7)


# What one unit of this cargo weighs: same as aboard (ShipMass).
static func get_mass_per_unit(kind: Cargo) -> float:
	return ShipMass.INGOT_UNIT_MASS if kind == Cargo.INGOTS else ShipMass.ORE_CELL_MASS


# Sum of the amounts in a contents dictionary.
static func count(some_contents: Dictionary) -> float:
	var total := 0.0

	for key in some_contents:
		total += some_contents[key]

	return total


func fill(new_contents: Dictionary) -> void:
	contents = new_contents
	mass = empty_mass + get_amount() * get_mass_per_unit(cargo)

	if cargo == Cargo.ORE:
		body_color = Color(0.5, 0.46, 0.42)
		marker_color = Color(0.72, 0.68, 0.62)


func get_amount() -> float:
	return count(contents)


func is_flying() -> bool:
	return destination != Vector2.INF


# Flies to `global_point` (a free spot: see AsteroidField.find_clear_spot) and parks there.
func send_to(global_point: Vector2) -> void:
	destination = global_point

	if is_inside_tree():
		_start_flight()


func _ready() -> void:
	super()

	if is_flying():
		_start_flight()


func _start_flight() -> void:
	if collision_layer == 0 and collision_mask == 0:
		return # Already flying

	_layers = Vector2i(collision_layer, collision_mask)
	collision_layer = 0
	collision_mask = 0


func can_recover() -> bool:
	return not is_flying()


func _prop_process(delta: float) -> void:
	if not is_flying():
		return

	var to_go := destination - global_position
	var distance := to_go.length()

	if distance < 2.0 and linear_velocity.length() < 4.0:
		_land()
		return

	# Cruise, then brake in time to stop on the spot.
	var wanted_speed := minf(travel_speed, sqrt(2.0 * travel_acceleration * distance))
	var wanted := to_go / maxf(distance, 0.001) * wanted_speed
	linear_velocity = linear_velocity.move_toward(wanted, travel_acceleration * 2.0 * delta)
	angular_velocity = move_toward(angular_velocity, 0.0, delta)


func _land() -> void:
	global_position = destination
	linear_velocity = Vector2.ZERO
	angular_velocity = 0.0
	destination = Vector2.INF
	collision_layer = _layers.x
	collision_mask = _layers.y


func get_marker_text() -> String:
	if is_flying():
		return "Canister in flight"

	if cargo == Cargo.ORE:
		return "Ore canister %.0f cells" % get_amount()

	return "Ingot canister %.0f u" % get_amount()


func _draw_prop() -> void:
	var half := Vector2(radius, radius * 0.7)

	if is_flying() and is_blink_on(0.2, 0.6): # The engine's flame, behind it
		var back := -to_local(destination).normalized() * (radius + TEXEL)
		draw_rect(Rect2(back - Vector2.ONE * TEXEL, Vector2.ONE * TEXEL * 2.0), light_color)

	draw_rect(Rect2(-half, half * 2.0), outline_color)
	draw_rect(Rect2(-half + Vector2(TEXEL, TEXEL) * 0.5, half * 2.0 - Vector2(TEXEL, TEXEL)), body_color)
	draw_rect(Rect2(-half.x + TEXEL, -TEXEL * 0.5, half.x * 2.0 - TEXEL * 2.0, TEXEL), body_color.darkened(0.4))
