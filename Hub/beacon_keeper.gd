class_name BeaconKeeper
extends Node

# Beacons in a real run. RunLink adds this node; in a test run (F6) there is none, and beacons are
# plain bookmarks that last until the scene closes.
# - Drop: the game pauses and asks for a name (BeaconPrompt). Past GameState.MAX_BEACONS, it also
#   asks which beacon to switch off. Calling the drop off puts the beacon back in its rack.
# - Switch off: the beacon is no longer kept. If it's in this field, it stays out there as a plain
#   bookmark for the rest of the run (it can still be picked up).
# - Pick up: a beacon taken back into a rack is no longer kept.
# - Start: puts back what was left in this field: beacons, cargo canisters, cache buoys and their
#   chunks. The rocks are the field's job (AsteroidField.saved).
# - End (save_field): if a beacon still points at this field, saves what the player changed
#   (FieldChanges), and each beacon's survey: the ore scanned around it, for the drop screen. If none
#   does, forgets the field.

const GROUP: StringName = &"beacon_keeper"
const BEACON_MASS: float = 0.5 # Same as BeaconRack.item_mass
const BUOY_MASS: float = 2.0 # Same as CacheBuoyRack.item_mass
const SURVEY_RADIUS: float = 3000.0 # px. Ore scanned this close to a beacon counts in its survey

var field: AsteroidField
var ship: RigidBody2D

var _changes: FieldChanges # What was left here last time. Cleared once restored


static func find(tree: SceneTree) -> BeaconKeeper:
	return tree.get_first_node_in_group(GROUP) as BeaconKeeper


# Call before add_child().
func setup(new_field: AsteroidField, new_ship: RigidBody2D, changes: FieldChanges) -> void:
	field = new_field
	ship = new_ship
	_changes = changes


func _ready() -> void:
	add_to_group(GROUP)
	_restore_props.call_deferred()


# Where props float: the node the ship flies in.
func get_space() -> Node2D:
	return ship.get_parent() as Node2D


# --- Dropping and picking up


func on_beacon_dropped(beacon: Beacon, rack: BeaconRack) -> void:
	var prompt := BeaconPrompt.new()
	prompt.default_name = GameState.get_default_beacon_name()
	prompt.depth = _get_depth(beacon.global_position)

	if GameState.is_beacon_limit_reached():
		prompt.to_replace = GameState.beacons.duplicate()

	prompt.confirmed.connect(_on_drop_confirmed.bind(beacon, rack))
	prompt.cancelled.connect(_on_drop_cancelled.bind(beacon, rack))
	add_child(prompt)


func on_beacon_recovered(beacon: Beacon) -> void:
	if beacon.record == null:
		return

	GameState.remove_beacon(beacon.record)
	beacon.record = null


# No longer kept. If its beacon floats here, it stays as a plain bookmark.
func switch_off(record: BeaconRecord) -> void:
	var beacon := find_beacon(record)

	if beacon != null:
		beacon.record = null

	GameState.remove_beacon(record)


func is_in_this_field(record: BeaconRecord) -> bool:
	return record.world_seed == field.world_seed


func _on_drop_confirmed(beacon_name: String, replaced: BeaconRecord, beacon: Beacon, rack: BeaconRack) -> void:
	if replaced != null:
		switch_off(replaced)

	var record := BeaconRecord.new()
	record.name = beacon_name
	record.run_seed = field.run_seed
	record.drop_km = field.drop_km
	record.world_seed = field.world_seed
	record.field_position = field.to_local(beacon.global_position)
	record.run_number = GameState.run_count
	GameState.add_beacon(record)
	beacon.record = record

	if replaced != null:
		rack.say("Beacon %s dropped. %s switched off" % [record.name, replaced.name])
	else:
		rack.say("Beacon %s dropped (%d / %d)" % [record.name, GameState.beacons.size(), GameState.MAX_BEACONS])


func _on_drop_cancelled(beacon: Beacon, rack: BeaconRack) -> void:
	rack.take_back(beacon)
	rack.say("Beacon drop called off")


# The prop of a kept beacon, if it floats in this field.
func find_beacon(record: BeaconRecord) -> Beacon:
	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		var beacon := node as Beacon

		if beacon != null and beacon.record == record and not beacon.is_queued_for_deletion():
			return beacon

	return null


func _get_depth(global_point: Vector2) -> float:
	return maxf(field.drop_km.x + field.to_local(global_point).x / BeltSettings.PX_PER_KM, 0.0)


# --- Start of the run


func _restore_props() -> void:
	var space := get_space()

	for record in GameState.get_beacons_in_field(field.world_seed):
		var beacon := Beacon.new()
		beacon.record = record
		beacon.mass = BEACON_MASS
		space.add_child(beacon)
		beacon.global_position = field.to_global(record.field_position)

	if _changes == null:
		return

	for data in _changes.canisters:
		var canister := CargoCanister.new()
		canister.cargo = data.get("cargo", CargoCanister.Cargo.INGOTS)
		canister.fill(data.get("contents", {}))
		space.add_child(canister)
		_place(canister, data)

	for data in _changes.buoys:
		var buoy := CacheBuoy.new()
		buoy.mass = BUOY_MASS
		space.add_child(buoy)
		_place(buoy, data)

		for chunk_data in data.get("chunks", []):
			var chunk := FieldChanges.rock_from_dict(field.asteroid_scene, chunk_data)

			if chunk == null:
				continue

			var local_transform := chunk.transform
			field.add_child(chunk)
			chunk.global_transform = buoy.global_transform * local_transform
			buoy.hold_chunk(chunk)

	_changes = null


func _place(prop: SpaceProp, data: Dictionary) -> void:
	prop.global_transform = field.global_transform * (data.get("transform", Transform2D.IDENTITY) as Transform2D)
	prop.linear_velocity = data.get("velocity", Vector2.ZERO)
	prop.angular_velocity = data.get("spin", 0.0)


# --- End of the run


# Call it the moment the run ends (docked, destroyed), before the scene changes.
func save_field() -> void:
	_update_beacon_positions()

	if not GameState.is_field_marked(field.world_seed):
		FieldChanges.erase(field.world_seed)
		return

	var changes := field.collect_changes()
	var space := get_space()

	for child in space.get_children():
		var rock := child as Asteroid

		# Rocks let go by a buoy or a net land next to the ship, not in the field
		if rock != null and not rock.is_queued_for_deletion() and not rock.cells.is_empty():
			changes.rocks.append(FieldChanges.rock_to_dict(rock, field, _get_motion(rock)))
			continue

		var bundle := child as NetBundle

		if bundle != null:
			_add_netted_rocks(bundle, changes)

	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		var prop := node as SpaceProp

		if prop == null or prop.is_queued_for_deletion() or prop.get_parent() != space:
			continue

		if prop is CargoCanister:
			var canister := prop as CargoCanister
			var data := _prop_to_dict(canister)
			data.cargo = canister.cargo
			data.contents = canister.contents.duplicate()
			changes.canisters.append(data)
		elif prop is CacheBuoy:
			changes.buoys.append(_buoy_to_dict(prop as CacheBuoy))

	_update_surveys(changes)
	changes.save(field.world_seed)


# Counts the ore cells seen around each beacon of this field. Read from the saved rocks, not the
# nodes: rocks far from the ship may be streamed out by now, their changes kept by the field.
# Chunks in cache buoys don't count: they're cargo, not a find.
func _update_surveys(changes: FieldChanges) -> void:
	for record in GameState.get_beacons_in_field(field.world_seed):
		var survey: Dictionary[int, int] = {}

		for rock in changes.rocks:
			var revealed: PackedInt32Array = rock.get("revealed", PackedInt32Array())

			if revealed.is_empty():
				continue

			var place: Transform2D = rock.get("transform", Transform2D.IDENTITY)

			if place.origin.distance_to(record.field_position) > SURVEY_RADIUS:
				continue

			var ore: int = rock.get("ore_type", -1)
			survey[ore] = survey.get(ore, 0) + int(revealed.size() / 2.0)

		record.survey = survey


func _update_beacon_positions() -> void:
	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		var beacon := node as Beacon

		if beacon != null and beacon.record != null and is_in_this_field(beacon.record):
			beacon.record.field_position = field.to_local(beacon.global_position)


# A towed net comes back open: its rocks float loose where they were, with its motion.
func _add_netted_rocks(bundle: NetBundle, changes: FieldChanges) -> void:
	for child in bundle.get_children():
		var rock := child as Asteroid

		if rock == null or rock.cells.is_empty():
			continue

		var velocity := SoftLink.velocity_at(bundle, rock.get_global_center())
		changes.rocks.append(FieldChanges.rock_to_dict(rock, field, Vector3(velocity.x, velocity.y, 0.0)))


func _buoy_to_dict(buoy: CacheBuoy) -> Dictionary:
	var data := _prop_to_dict(buoy)
	var chunks: Array[Dictionary] = []

	for chunk in buoy.chunks:
		if is_instance_valid(chunk) and not chunk.cells.is_empty():
			chunks.append(FieldChanges.rock_to_dict(chunk, buoy, Vector3.ZERO))

	data.chunks = chunks
	return data


func _prop_to_dict(prop: SpaceProp) -> Dictionary:
	return {
		"transform": field.global_transform.affine_inverse() * prop.global_transform,
		"velocity": prop.linear_velocity,
		"spin": prop.angular_velocity,
	}


func _get_motion(body: RigidBody2D) -> Vector3:
	return Vector3(body.linear_velocity.x, body.linear_velocity.y, body.angular_velocity)
