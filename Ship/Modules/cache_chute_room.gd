class_name CacheChuteRoom
extends Room

# Packs cargo into canisters and sends them out through its hatch, to come back for them on a later
# run: canisters left in a beacon's field are saved with it (BeaconKeeper).
# - A canister holds up to CANISTER_CAPACITY: raw cells from the ore bins, or ingot units.
# - It can fly to a beacon, on its own engine (CargoCanister.send_to), up to MAX_TRAVEL px from
#   the ship. A beacon farther away: it stops after MAX_TRAVEL, on the way. It parks on a spot
#   clear of rocks and props (AsteroidField.find_clear_spot), PARK_DISTANCE short of the beacon.
# - Without a target, it parks beside the ship.
# - Bigger room, more canisters per run (get_capacity_for). Empty canisters are bought at undock,
#   like beacons. Only fits a slot on the hull's edge (Room.NEEDS_OPENING).
# Picking a canister up: grab or tow it into the hold, it unpacks there (Hangar).

const CANISTER_CAPACITY: float = 60.0 # Cells of raw ore, or units of ingots
const MAX_TRAVEL: float = 3000.0 # px (3 km)
const PARK_DISTANCE: float = 200.0 # px short of the beacon
const TEXELS_PER_CANISTER: float = 200.0 # Floor area per canister carried

@export var launch_speed: float = 20.0 # px/s out of the hatch, before the engine takes over

@export_group("Visuals")
@export var bay_color: Color = Color(0.16, 0.16, 0.18)
@export var canister_color: Color = Color(0.8, 0.72, 0.56)
@export var empty_slot_color: Color = Color(0.24, 0.23, 0.22)
@export var hatch_color: Color = Color(0.85, 0.64, 0.14)

var canisters: int = 0 # Empty canisters aboard


func _ready() -> void:
	super()
	canisters = get_capacity()


static func get_capacity_for(slot_size: Vector2) -> int:
	return maxi(1, floori(slot_size.x * slot_size.y / (TEXEL * TEXEL) / TEXELS_PER_CANISTER))


func get_capacity() -> int:
	return get_capacity_for(size)


func get_fill_ratio() -> float:
	return float(canisters) / get_capacity()


func get_status_text() -> String:
	return "%d / %d canisters" % [canisters, get_capacity()]


# Fills a canister from the rooms and sends it to `target` (a beacon, or null for "beside the ship").
# Returns the canister, or null with the reason in the terminal.
func send(cargo: CargoCanister.Cargo, target: Node2D) -> CargoCanister:
	if canisters <= 0:
		message.emit("Chute: no canister left")
		return null

	var contents := _take_cargo(cargo)

	if CargoCanister.count(contents) <= 0.0:
		message.emit("Chute: the %s are empty" % ("ingot holds" if cargo == CargoCanister.Cargo.INGOTS else "ore bins"))
		return null

	var ship := ship_rooms.ship
	var canister := CargoCanister.new()
	canister.cargo = cargo
	canister.fill(contents)

	var hatch := to_global(opening_direction * (size * 0.5).dot(opening_direction.abs()))
	var outward := (hatch - global_position).normalized() if opening_direction != Vector2.ZERO else ship.global_transform.x
	var space := ship.get_parent() as Node2D
	space.add_child(canister)
	canister.global_position = hatch + outward * (canister.radius + TEXEL * 2.0)
	canister.linear_velocity = ship.linear_velocity + outward * launch_speed
	canisters -= 1
	contents_changed.emit()

	var destination := canister.global_position + outward * 60.0 # Beside the ship

	if target != null:
		var to_target := target.global_position - canister.global_position
		var stop := to_target.length() - PARK_DISTANCE

		if stop > 0.0:
			destination = canister.global_position + to_target.normalized() * minf(stop, MAX_TRAVEL)

	var field := AsteroidField.find(get_tree())

	if field != null:
		destination = field.find_clear_spot(destination, canister.radius * 2.0)

	canister.send_to(destination)
	var where := "to %s" % _get_target_name(target) if target != null else "beside the ship"
	message.emit("Chute: %.0f %s sent %s" % [canister.get_amount(), "u" if cargo == CargoCanister.Cargo.INGOTS else "cells", where])
	return canister


func remove_canisters(count: int) -> void:
	canisters = clampi(canisters - count, 0, get_capacity())
	contents_changed.emit()


func _take_cargo(cargo: CargoCanister.Cargo) -> Dictionary:
	var taken := {}

	if cargo == CargoCanister.Cargo.INGOTS:
		var ingots := ship_rooms.take_ingots(CANISTER_CAPACITY)

		for ore_id in ingots:
			taken[ore_id] = ingots[ore_id]

		return taken

	for entry in ship_rooms.take_ore_cells(floori(CANISTER_CAPACITY)):
		taken[entry] = taken.get(entry, 0.0) + 1.0

	return taken


static func _get_target_name(target: Node2D) -> String:
	if target.has_method(&"get_marker_text") and target.call(&"get_marker_text") != "":
		return target.call(&"get_marker_text")

	return "the beacon"


# Racks of canisters, full ones lit, and the hatch on the hull side.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)
	draw_rect(inner, bay_color)

	var capacity := get_capacity()
	var slot_height := snap_texel(minf(inner.size.y / capacity, TEXEL * 8.0))

	for i in capacity:
		var slot := Rect2(inner.position.x + TEXEL, inner.position.y + i * slot_height + TEXEL * 0.5, inner.size.x - TEXEL * 2.0, slot_height - TEXEL)
		draw_rect(slot, canister_color if i < canisters else empty_slot_color)

	if opening_direction == Vector2.ZERO:
		return

	# Hatch: a yellow bar on the wall that faces out
	var rect := get_room_rect()
	var bar := Rect2()

	if opening_direction.x != 0.0:
		var x := rect.end.x - TEXEL if opening_direction.x > 0.0 else rect.position.x
		bar = Rect2(x, rect.get_center().y - TEXEL * 4.0, TEXEL, TEXEL * 8.0)
	else:
		var y := rect.end.y - TEXEL if opening_direction.y > 0.0 else rect.position.y
		bar = Rect2(rect.get_center().x - TEXEL * 4.0, y, TEXEL * 8.0, TEXEL)

	draw_rect(bar, hatch_color)
