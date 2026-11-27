class_name ShipRooms
extends Node2D

# Owns the swappable room slots (the RoomSlot children) and routes resources between rooms.
# Each slot has its own size; the room installed there takes that size, and its capacity with it.
# Other systems ask this node for fuel or cargo space instead of talking to rooms directly,
# so they keep working whatever the current layout is.
# Two kinds of cargo: ingots (smelted, liquid, in ingot holds) and raw cells (in ore bins).
# Fuel: the fuel tank rooms, then the hull's own tanks (built_in_fuel_capacity, the Bucket's saddle
# tanks), which aren't a room and can't be swapped. Their weight sits at built_in_fuel_center.

signal layout_changed
signal room_message(text: String) # A room's message, for the cockpit terminal
signal sounding_pulse(reach: float) # A sounding room sent a pulse: the radar draws it

# Paths + load() rather than preload(): the room scripts reference ShipRooms,
# and loading lazily avoids a preload cycle.
const ROOM_SCENE_PATHS := {
	Room.Type.SMELTER: "res://Ship/Modules/smelter_room.tscn",
	Room.Type.INGOT_HOLD: "res://Ship/Modules/ingot_hold_room.tscn",
	Room.Type.FUEL_TANK: "res://Ship/Modules/fuel_tank_room.tscn",
	Room.Type.AMMO: "res://Ship/Modules/ammo_room.tscn",
	Room.Type.ORE_BIN: "res://Ship/Modules/ore_bin_room.tscn",
	Room.Type.FLASH_SMELTER: "res://Ship/Modules/flash_smelter_room.tscn",
	Room.Type.RECLAIM_SMELTER: "res://Ship/Modules/reclaim_smelter_room.tscn",
	Room.Type.GYRO: "res://Ship/Modules/gyro_room.tscn",
	Room.Type.FAB_SHOP: "res://Ship/Modules/fab_shop_room.tscn",
	Room.Type.ICE_STILL: "res://Ship/Modules/ice_still_room.tscn",
	Room.Type.SOUNDING: "res://Ship/Modules/sounding_room.tscn",
	Room.Type.REPAIR: "res://Ship/Modules/repair_room.tscn",
	Room.Type.SPECIMEN: "res://Ship/Modules/specimen_room.tscn",
	Room.Type.CACHE_CHUTE: "res://Ship/Modules/cache_chute_room.tscn",
	Room.Type.MULE_BAY: "res://Ship/Modules/mule_bay_room.tscn",
}

@export var ship: RigidBody2D # Rooms with physics inside (the smelter) need the ship's motion
@export var starting_layout: Array[Room.Type] = [Room.Type.ORE_BIN, Room.Type.ORE_BIN, Room.Type.FUEL_TANK]
@export var built_in_fuel_capacity: float = 0.0 # The hull's own tanks. Set per ship: about 8.6 per unit of ShipMass.hull_mass (Bucket: 14 -> 120)
@export var built_in_fuel_center: Vector2 = Vector2.ZERO # Where their weight sits, in the ship's space (ShipMass)

var module_settings: Dictionary = {} # Settings key -> the room's settings. Set by ShipLoadout.apply()
var drone_control: DroneControl # Made with the first mule bay: dispatches the mules, runs drone mode
var slots: Array[RoomSlot] = []
var rooms: Array[Room] = [] # Same index as slots. null = empty slot
var built_in_fuel: float = 0.0


func _ready() -> void:
	built_in_fuel = built_in_fuel_capacity

	for child in get_children():
		if child is RoomSlot:
			slots.append(child)

	rooms.resize(slots.size())

	for i in mini(slots.size(), starting_layout.size()):
		if starting_layout[i] < 0: # Empty slot (ShipLoadout.EMPTY)
			continue

		install_room(i, starting_layout[i])


func install_room(slot_index: int, type: Room.Type) -> void:
	var old_room := rooms[slot_index]

	if old_room != null:
		if old_room.room_type == type:
			return

		old_room.clear_contents()
		slots[slot_index].remove_child(old_room)
		old_room.queue_free()

	var room: Room = load(ROOM_SCENE_PATHS[type]).instantiate()
	room.ship_rooms = self
	room.size = slots[slot_index].size
	room.opening_direction = slots[slot_index].get_opening_direction()
	room.settings_key = get_settings_key(slot_index, type)
	room.apply_settings(module_settings.get(room.settings_key, {}))
	room.message.connect(room_message.emit)

	if room is SoundingRoom:
		(room as SoundingRoom).pulsed.connect(sounding_pulse.emit)

	if room is MuleBayRoom and drone_control == null:
		drone_control = DroneControl.new()
		drone_control.rooms = self
		drone_control.hardpoints = ship.get_node_or_null("Hardpoints") as ShipHardpoints if ship != null else null
		add_child(drone_control)

	slots[slot_index].add_child(room)
	rooms[slot_index] = room
	layout_changed.emit()


# Where the ship menu saves a room's settings: one key per slot and room type, so a new room in the
# slot starts from its defaults.
static func get_settings_key(slot_index: int, type: int) -> String:
	return "room:%d:%d" % [slot_index, type]


func get_slot_count() -> int:
	return slots.size()


# In px.
func get_slot_size(slot_index: int) -> Vector2:
	return slots[slot_index].size


func get_room(slot_index: int) -> Room:
	return rooms[slot_index]


# --- Chunks from the hold
# Any room whose takes_chunks() is true can receive chunks (see Room): the smelter, the ore bin and
# the ice still (single cells only), the specimen room. A ship may have none.


func has_chunk_receivers() -> bool:
	for room in rooms:
		if room != null and room.takes_chunks():
			return true

	return false


# First room that can take this chunk right now, in slot order, or null. Specimen rooms are asked
# first: a gem or a core sample must never end up in the smelter. Then the ice stills, so a single
# ice cell feeds the still rather than an ore bin or a smelter in an earlier slot.
func find_receiver_for(chunk: Asteroid) -> Room:
	for room in get_specimen_rooms():
		if room.can_accept_chunk(chunk):
			return room

	for room in rooms:
		if room is IceStillRoom and room.can_accept_chunk(chunk):
			return room

	for room in rooms:
		if room != null and room.takes_chunks() and room.can_accept_chunk(chunk):
			return room

	return null


# True if at least one room could take this chunk when empty.
func can_any_receiver_fit(chunk: Asteroid) -> bool:
	for room in rooms:
		if room != null and room.takes_chunks() and room.fits_chunk(chunk):
			return true

	return false


# Both kinds of cargo, gone (and the ice waiting in the stills' hoppers).
func empty_cargo() -> void:
	for room in rooms:
		if room is IngotHoldRoom or room is OreBinRoom or room is IceStillRoom:
			room.clear_contents()


# Everything aboard that will sell at the hub: ingots, raw cells and what's still in the smelters alike.
# CellMaterials.Id of the ore -> units.
func get_ore_aboard() -> Dictionary[int, float]:
	var ore := get_ingots_by_ore()
	var raw := get_ore_bin_value()

	for ore_id in raw:
		ore[ore_id] = ore.get(ore_id, 0.0) + raw[ore_id]

	for room in get_specimen_rooms(): # Samples no contract took
		var samples := room.get_ore_value()

		for ore_id in samples:
			ore[ore_id] = ore.get(ore_id, 0.0) + samples[ore_id]

	for room in rooms:
		if room is IceStillRoom and (room as IceStillRoom).hopper > 0:
			var ice := CellMaterials.Id.WATER_ICE
			ore[ice] = ore.get(ice, 0.0) + (room as IceStillRoom).hopper

		if not room is SmelterRoom:
			continue

		var inside := (room as SmelterRoom).get_ore_inside()

		for ore_id in inside:
			ore[ore_id] = ore.get(ore_id, 0.0) + inside[ore_id]

	return ore


# --- Smelting


func get_smelter_cells() -> int:
	var total := 0

	for room in rooms:
		if room is SmelterRoom:
			total += (room as SmelterRoom).get_cells()

	return total


func get_smelter_capacity() -> int:
	var total := 0

	for room in rooms:
		if room is SmelterRoom:
			total += (room as SmelterRoom).get_capacity_cells()

	return total


# --- Ingots (ingot holds)


func get_free_ingot_units() -> float:
	var total := 0.0

	for room in rooms:
		if room is IngotHoldRoom:
			total += (room as IngotHoldRoom).get_free_cells()

	return total


func get_ingot_units() -> float:
	var total := 0.0

	for room in rooms:
		if room is IngotHoldRoom:
			total += (room as IngotHoldRoom).stored_cells

	return total


func get_ingot_capacity() -> float:
	var total := 0.0

	for room in rooms:
		if room is IngotHoldRoom:
			total += (room as IngotHoldRoom).get_capacity_cells()

	return total


# Units of each ore across all ingot holds. CellMaterials.Id -> units.
func get_ingots_by_ore() -> Dictionary[int, float]:
	var totals: Dictionary[int, float] = {}

	for room in rooms:
		if room is IngotHoldRoom:
			var by_ore := (room as IngotHoldRoom).stored_by_ore

			for ore_id in by_ore:
				totals[ore_id] = totals.get(ore_id, 0.0) + by_ore[ore_id]

	return totals


# Fills the ingot holds in slot order. Returns how many units were stored.
func store_ingots(ore_id: int, units: float) -> float:
	var stored := 0.0

	for room in rooms:
		if stored >= units:
			break

		if room is IngotHoldRoom:
			stored += (room as IngotHoldRoom).store(ore_id, units - stored)

	return stored


# Takes up to max_units out of the ingot holds, every ore in proportion to how much there is.
# Returns what was taken: CellMaterials.Id -> units.
func take_ingots(max_units: float) -> Dictionary[int, float]:
	var taken: Dictionary[int, float] = {}
	var total := get_ingot_units()

	if total <= 0.0 or max_units <= 0.0:
		return taken

	var share := minf(max_units / total, 1.0)

	for room in rooms:
		if not room is IngotHoldRoom:
			continue

		var hold := room as IngotHoldRoom

		for ore_id in hold.stored_by_ore.keys():
			var units := hold.take(ore_id, hold.stored_by_ore[ore_id] * share)
			taken[ore_id] = taken.get(ore_id, 0.0) + units

	return taken


# --- Raw cells (ore bins)


func has_ore_bin() -> bool:
	for room in rooms:
		if room is OreBinRoom:
			return true

	return false


func get_ore_bin_cells() -> int:
	var total := 0

	for room in rooms:
		if room is OreBinRoom:
			total += (room as OreBinRoom).get_cell_count()

	return total


func get_ore_bin_capacity() -> int:
	var total := 0

	for room in rooms:
		if room is OreBinRoom:
			total += (room as OreBinRoom).get_capacity_cells()

	return total


func get_free_ore_bin_cells() -> int:
	return get_ore_bin_capacity() - get_ore_bin_cells()


# Into the first ore bin with room, in slot order. Returns false if they're all full.
func store_ore_cell(material_id: int, ore_type: int) -> bool:
	for room in rooms:
		if room is OreBinRoom and (room as OreBinRoom).store_cell(material_id, ore_type):
			return true

	return false


# Into the first smelter with room in its pool that takes this material. False if none can take it.
func pour_into_smelters(material_id: int, ore_type: int) -> bool:
	for room in rooms:
		if room is SmelterRoom and (room as SmelterRoom).pour_cell(material_id, ore_type):
			return true

	return false


# A loose cell, no longer part of a chunk (the grinder's mill, a cache canister). Water ice goes to
# the ice stills' hoppers first. Then the ore bins, then a smelter that takes this material.
# False if nothing has room for it.
func store_loose_cell(material_id: int, ore_type: int) -> bool:
	if CellMaterials.is_gem(material_id):
		return store_ore_cell(material_id, ore_type) # Crushed gems: ore bins only, never a smelter

	if material_id == CellMaterials.Id.WATER_ICE:
		for room in rooms:
			if room is IceStillRoom and (room as IceStillRoom).store_ice_cell():
				return true

	if store_ore_cell(material_id, ore_type):
		return true

	return pour_into_smelters(material_id, ore_type)


# Could a loose cell of this material be stored aboard, if everything were empty? The grinder
# leaves alone a chunk with no such cell: cutting it up would only clutter the hold.
func can_store_loose(material_id: int) -> bool:
	if CellMaterials.is_gem(material_id):
		return grinds_gems()

	if has_ore_bin():
		return true

	for room in rooms:
		if room is SmelterRoom and (room as SmelterRoom).accepts_material(material_id):
			return true

		if room is IceStillRoom and room.is_on and material_id == CellMaterials.Id.WATER_ICE:
			return true

	return false


# Takes up to max_cells out of the ore bins, last slot first. Same entries as OreBinRoom.contents.
func take_ore_cells(max_cells: int) -> Array[Vector2i]:
	var taken: Array[Vector2i] = []

	for i in range(rooms.size() - 1, -1, -1):
		if taken.size() >= max_cells:
			break

		if rooms[i] is OreBinRoom:
			taken.append_array((rooms[i] as OreBinRoom).take_cells(max_cells - taken.size()))

	return taken


# What the raw cells will sell for. CellMaterials.Id of the ore -> units.
func get_ore_bin_value() -> Dictionary[int, float]:
	var totals: Dictionary[int, float] = {}

	for room in rooms:
		if room is OreBinRoom:
			var value := (room as OreBinRoom).get_ore_value()

			for ore_id in value:
				totals[ore_id] = totals.get(ore_id, 0.0) + value[ore_id]

	return totals


# Throws out every cell of this material from the ore bins. Returns how many.
func dump_material(material_id: int) -> int:
	var removed := 0

	for room in rooms:
		if room is OreBinRoom:
			removed += (room as OreBinRoom).remove_material(material_id)

	return removed


# Cells of these materials across the ore bins.
func count_ore_bin_material(material_ids: Array[int]) -> int:
	var total := 0

	for room in rooms:
		if room is OreBinRoom:
			total += (room as OreBinRoom).count_material(material_ids)

	return total


# Takes exactly `count` cells of these materials out of the ore bins, last slot first, or none at
# all if there aren't that many. Returns true if it took them.
func take_ore_bin_material(material_ids: Array[int], count: int) -> bool:
	if count_ore_bin_material(material_ids) < count:
		return false

	var taken := 0

	for i in range(rooms.size() - 1, -1, -1):
		if taken >= count:
			break

		if rooms[i] is OreBinRoom:
			taken += (rooms[i] as OreBinRoom).take_material(material_ids, count - taken)

	return true


# CellMaterials.Id -> cells, across all ore bins.
func get_ore_bin_by_material() -> Dictionary[int, int]:
	var totals: Dictionary[int, int] = {}

	for room in rooms:
		if room is OreBinRoom:
			var counts := (room as OreBinRoom).get_cells_by_material()

			for material_id in counts:
				totals[material_id] = totals.get(material_id, 0) + counts[material_id]

	return totals


# --- Fuel


func get_fuel() -> float:
	var total := built_in_fuel

	for room in rooms:
		if room is FuelTankRoom:
			total += (room as FuelTankRoom).fuel

	return total


func get_fuel_capacity() -> float:
	var total := built_in_fuel_capacity

	for room in rooms:
		if room is FuelTankRoom:
			total += (room as FuelTankRoom).capacity

	return total


# Empties the tanks in slot order, then the hull's own. Returns how much fuel was actually given.
func draw_fuel(amount: float) -> float:
	var granted := 0.0

	for room in rooms:
		if granted >= amount:
			break

		if room is FuelTankRoom:
			granted += (room as FuelTankRoom).draw_fuel(amount - granted)

	var from_hull := clampf(amount - granted, 0.0, built_in_fuel)
	built_in_fuel -= from_hull
	return granted + from_hull


# Fills the tanks in slot order, then the hull's own (the ice still). Returns how much fuel found room.
func add_fuel(amount: float) -> float:
	var taken := 0.0

	for room in rooms:
		if taken >= amount:
			break

		if room is FuelTankRoom:
			taken += (room as FuelTankRoom).add_fuel(amount - taken)

	var into_hull := clampf(amount - taken, 0.0, built_in_fuel_capacity - built_in_fuel)
	built_in_fuel += into_hull
	return taken + into_hull


func refuel() -> void:
	built_in_fuel = built_in_fuel_capacity

	for room in rooms:
		if room is FuelTankRoom:
			(room as FuelTankRoom).refuel()


# --- Ammo (ShipHardpoints draws from here)


func get_ammo() -> int:
	var total := 0

	for room in rooms:
		if room is AmmoRoom:
			total += (room as AmmoRoom).rounds

	return total


func get_ammo_capacity() -> int:
	var total := 0

	for room in rooms:
		if room is AmmoRoom:
			total += (room as AmmoRoom).capacity

	return total


# Empties the ammo rooms in slot order. Returns how many rounds were given.
func draw_ammo(count: int) -> int:
	var granted := 0

	for room in rooms:
		if granted >= count:
			break

		if room is AmmoRoom:
			granted += (room as AmmoRoom).draw_ammo(count - granted)

	return granted


# Fills the ammo rooms in slot order. Returns how many rounds they took.
func add_ammo(count: int) -> int:
	var taken := 0

	for room in rooms:
		if taken >= count:
			break

		if room is AmmoRoom:
			taken += (room as AmmoRoom).add_ammo(count - taken)

	return taken


func restock_ammo() -> void:
	for room in rooms:
		if room is AmmoRoom:
			(room as AmmoRoom).restock()


# --- Specimens (gem chunks, kept whole)


# No specimen room to keep gems whole, but an ore bin: the grinder crushes gems into grit
# (OreBinRoom.gem_grit_yield) rather than leave them in the hold. A full specimen room doesn't count:
# the gem waits for room there.
func grinds_gems() -> bool:
	return has_ore_bin() and not has_specimen_room()


func has_specimen_room() -> bool:
	for room in rooms:
		if room is SpecimenRoom:
			return true

	return false


func get_specimen_rooms() -> Array[SpecimenRoom]:
	var found: Array[SpecimenRoom] = []

	for room in rooms:
		if room is SpecimenRoom:
			found.append(room)

	return found


func get_best_sample(ore_id: int) -> int:
	var best := 0

	for room in get_specimen_rooms():
		best = maxi(best, room.get_best_sample(ore_id))

	return best


# At docking: the guild takes a sample for each done Core sample contract.
func hand_in_samples(contracts: Array[Contract]) -> void:
	var done: Array[Contract] = []
	done.assign(contracts.filter(func(contract: Contract) -> bool: return contract.is_done()))

	for room in get_specimen_rooms():
		room.hand_in_samples(done)


# Every stone aboard: x = gem id, y = gem cells.
func get_stones() -> Array[Vector2i]:
	var stones: Array[Vector2i] = []

	for room in get_specimen_rooms():
		stones.append_array(room.get_stones())

	return stones


# --- Cache chutes


func get_canister_count() -> int:
	var total := 0

	for room in rooms:
		if room is CacheChuteRoom:
			total += (room as CacheChuteRoom).canisters

	return total


func get_canister_capacity() -> int:
	var total := 0

	for room in rooms:
		if room is CacheChuteRoom:
			total += (room as CacheChuteRoom).get_capacity()

	return total


# Canisters not bought at undock. RunLink takes them out at the start of a run.
func remove_canisters(count: int) -> void:
	for room in rooms:
		if count <= 0:
			return

		if room is CacheChuteRoom:
			var chute := room as CacheChuteRoom
			var taken := mini(count, chute.canisters)
			chute.remove_canisters(taken)
			count -= taken


# --- Mule bays


func get_drone_count() -> int:
	var total := 0

	for room in rooms:
		if room is MuleBayRoom:
			total += (room as MuleBayRoom).get_drone_count()

	return total


func get_drone_capacity() -> int:
	var total := 0

	for room in rooms:
		if room is MuleBayRoom:
			total += (room as MuleBayRoom).get_capacity()

	return total


# Mules not bought at undock. RunLink takes them out at the start of a run.
func remove_drones(count: int) -> void:
	for room in rooms:
		if count <= 0:
			return

		if room is MuleBayRoom:
			var bay := room as MuleBayRoom
			var taken := mini(count, bay.docked)
			bay.remove_drones(taken)
			count -= taken


# --- Gyros (ShipMovement asks for their torque)


# Torque all gyro rooms can give together. 0 without a gyro.
func get_gyro_torque() -> float:
	var total := 0.0

	for room in rooms:
		if room is GyroRoom:
			total += room.get_max_torque()

	return total


# Share of the gyros' torque in use this frame, 0..1. Every gyro shares the work evenly.
func set_gyro_effort(effort: float) -> void:
	for room in rooms:
		if room is GyroRoom:
			room.effort = effort
