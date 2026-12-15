class_name ShipRooms
extends Node2D

# Owns the swappable room slots (the RoomSlot children) and routes resources between rooms.
# Each slot has its own size; the room installed there takes that size, and its capacity with it.
# Other systems ask this node for fuel or cargo space instead of talking to rooms directly,
# so they keep working whatever the current layout is.
# Two kinds of cargo: ingots (smelted, liquid, in ingot holds) and raw cells (in ore bins).
# An ore canister on its rack (CanisterRack.is_ore_storage) is extra room for raw cells: cells go in
# once the bins are full, and it counts with the bins everywhere (cells, capacity, value, the ship
# menu). get_ore_canisters() finds them on the ship's soft points.
# Fuel: the fuel tank rooms, then the hull's own tanks (built_in_fuel_capacity, the Bucket's saddle
# tanks), which aren't a room and can't be swapped. Their weight sits at built_in_fuel_center.

signal layout_changed
signal room_message(text: String) # A room's message, for the cockpit terminal
signal sounding_pulse(reach: float) # A sounding room sent a pulse: the radar draws it

const ICE_IDS: Array[int] = [CellMaterials.Id.WATER_ICE]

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
	Room.Type.GAS_BLADDER: "res://Ship/Modules/gas_bladder_room.tscn",
}
const BALANCE_TIE: float = 0.01 # px. Two ore bins closer than this to the ideal balance count as a tie

@export var ship: RigidBody2D # Rooms with physics inside (the smelter) need the ship's motion
@export var starting_layout: Array[Room.Type] = [Room.Type.ORE_BIN, Room.Type.ORE_BIN, Room.Type.FUEL_TANK]
@export var built_in_fuel_capacity: float = 0.0 # The hull's own tanks. Set per ship: about 8.6 per unit of ShipMass.hull_mass (Bucket: 14 -> 120)
@export var built_in_fuel_center: Vector2 = Vector2.ZERO # Where their weight sits, in the ship's space (ShipMass)

var module_settings: Dictionary = {} # Settings key -> the room's settings. Set by ShipLoadout.apply()
var drone_control: DroneControl # Made with the first mule bay: dispatches the mules, runs drone mode
var slots: Array[RoomSlot] = []
var rooms: Array[Room] = [] # Same index as slots. null = empty slot
var built_in_fuel: float = 0.0
var starting_conditions: Array[float] = [] # By slot: each room's condition (ShipLoadout.conditions). Set by ShipLoadout.apply(). Missing: 1
var keeps_whole_modules: bool = true # Set by ShipLoadout.apply(): a chunk holding a whole wreck module only goes to a specimen room (find_receiver_for)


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
		rooms[slot_index] = null

		if old_room is MuleBayRoom:
			_drop_drone_control_if_unused()

	var room: Room = load(ROOM_SCENE_PATHS[type]).instantiate()
	room.ship_rooms = self
	room.size = slots[slot_index].size
	room.condition = starting_conditions[slot_index] if slot_index < starting_conditions.size() else 1.0
	room.opening_direction = slots[slot_index].get_opening_direction()
	room.is_vitrine = slots[slot_index].vitrine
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


# The last mule bay is gone: drone mode and the dispatcher go with it. Drone mode gives the mouse
# buttons back to the hardpoints first, or they'd stay dead.
func _drop_drone_control_if_unused() -> void:
	if drone_control == null:
		return

	for room in rooms:
		if room is MuleBayRoom:
			return

	drone_control.shut_down()
	remove_child(drone_control)
	drone_control.queue_free()
	drone_control = null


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
# first: a gem or a core sample must never end up in the smelter. Then the smelters' water tanks,
# for a chunk made only of ice: the furnaces need water before anything else gets ice. Then the ice
# stills, so a single ice cell feeds the still rather than an ore bin in an earlier slot.
func find_receiver_for(chunk: Asteroid) -> Room:
	for room in get_specimen_rooms():
		if room.can_accept_chunk(chunk):
			return room

	if keeps_whole(chunk):
		return null # Whole modules: specimen rooms only (ship menu, "Keep whole modules")

	if SmelterRoom.is_all_ice(chunk):
		for room in rooms:
			if room is SmelterRoom and room.can_accept_chunk(chunk):
				return room

	for room in rooms:
		if room is IceStillRoom and room.can_accept_chunk(chunk):
			return room

	for room in rooms:
		if room != null and room.takes_chunks() and room.can_accept_chunk(chunk):
			return room

	return null


# A chunk holding a whole wreck module, on a ship that keeps whole modules (ship menu): it only goes
# to a specimen room, and the grinder leaves it alone (Grinder.is_kept_whole).
# Except when the ship has specimen rooms and none of them could take it, even empty: it would wait
# in the hold forever. Then it's a wreck section like any other, and the grinder grinds it if the
# triage keeps its cells. With no specimen room at all, it stays whole: the player tows it or clears it.
func keeps_whole(chunk: Asteroid) -> bool:
	if not keeps_whole_modules or not WreckSalvage.holds_whole_module(chunk):
		return false

	var specimen_rooms := get_specimen_rooms()

	if specimen_rooms.is_empty():
		return true

	for room in specimen_rooms:
		if room.fits_chunk(chunk):
			return true

	return false


# True if at least one room could take this chunk when empty.
func can_any_receiver_fit(chunk: Asteroid) -> bool:
	for room in rooms:
		if room != null and room.takes_chunks() and room.fits_chunk(chunk):
			return true

	return false


# Both kinds of cargo, gone (and the ice waiting in the stills' hoppers).
func empty_cargo() -> void:
	for room in rooms:
		if room is IngotHoldRoom or room is OreBinRoom or room is IceStillRoom or room is GasBladderRoom:
			room.clear_contents()


# Everything aboard that will sell at the hub: ingots, raw cells and what's still in the smelters alike.
# CellMaterials.Id of the ore -> units.
func get_ore_aboard() -> Dictionary[int, float]:
	var ore := get_ingots_by_ore()
	var raw := get_ore_bin_value()

	for ore_id in raw:
		ore[ore_id] = ore.get(ore_id, 0.0) + raw[ore_id]

	for room in rooms:
		if room is GasBladderRoom:
			var held := (room as GasBladderRoom).get_ore_value()

			for gas_id in held:
				ore[gas_id] = ore.get(gas_id, 0.0) + held[gas_id]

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


# --- Gas (gas bladder rooms)


func has_gas_bladder() -> bool:
	for room in rooms:
		if room is GasBladderRoom:
			return true

	return false


func get_gas_units() -> float:
	var total := 0.0

	for room in rooms:
		if room is GasBladderRoom:
			total += (room as GasBladderRoom).get_units()

	return total


func get_gas_capacity() -> float:
	var total := 0.0

	for room in rooms:
		if room is GasBladderRoom:
			total += (room as GasBladderRoom).capacity

	return total


func get_free_gas_units() -> float:
	return maxf(get_gas_capacity() - get_gas_units(), 0.0)


# Into the bladders. Returns the units that found room.
# One gas per bladder: first the bladders already holding this gas, then empty ones. Only when none
# is left does a bladder take a second kind, which spoils its whole load into mixed gas: a bladder
# already mixed if there is one, else the one with the cheapest load. A fractionating column
# aboard keeps the gases apart: then any bladder takes any gas.
func store_gas(gas_id: int, units: float) -> float:
	var separate := separates_gases()
	var stored := 0.0

	for pass_index in 2:
		for room in rooms:
			var bladder := room as GasBladderRoom

			if bladder == null or stored >= units:
				continue

			var fits := bladder.holds_only(gas_id) if pass_index == 0 else bladder.is_empty() or separate

			if fits:
				stored += bladder.store_gas(gas_id, units - stored, separate)

	while stored < units:
		var target := _get_bladder_to_spoil()

		if target == null:
			break

		var got := target.store_gas(gas_id, units - stored)

		if got <= 0.0:
			break

		stored += got

	return stored


# Whether something aboard keeps gases apart in the bladders. A room does if it answers true to
# separates_gases(): the fractionating column (none sold yet; the Halcyon Alembic will have one built in).
func separates_gases() -> bool:
	for room in rooms:
		if room != null and room.has_method(&"separates_gases") and room.call(&"separates_gases"):
			return true

	return false


# The bladder that takes a gas it doesn't hold: one already mixed, else the cheapest load. Only
# bladders with room left.
func _get_bladder_to_spoil() -> GasBladderRoom:
	var best: GasBladderRoom = null

	for room in rooms:
		var bladder := room as GasBladderRoom

		if bladder == null or bladder.get_free_units() <= 0.0:
			continue

		if bladder.is_mixed():
			return bladder

		if best == null or bladder.get_load_value() < best.get_load_value():
			best = bladder

	return best


# --- Smelting


func get_smelter_cells() -> int:
	var total := 0

	for room in rooms:
		if room is SmelterRoom:
			total += (room as SmelterRoom).get_cells()

	return total


# A smelter's water tank is filling and has room (SmelterRoom.wants_water).
func smelters_want_water() -> bool:
	for room in rooms:
		if room is SmelterRoom and (room as SmelterRoom).wants_water():
			return true

	return false


# Somewhere ice could go besides the smelters' tanks: an ice still that's on, or an ore bin (kept
# there for steam thrusters, the stills and selling). Without one, ice the tanks can't take is dust.
func has_other_water_use() -> bool:
	if has_ore_bin():
		return true

	for room in rooms:
		if room is IceStillRoom and room.is_on:
			return true

	return false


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


# Ore canisters on their racks count with the bins.
func get_ore_bin_cells() -> int:
	var total := 0

	for room in rooms:
		if room is OreBinRoom:
			total += (room as OreBinRoom).get_cell_count()

	for rack in get_ore_canisters():
		total += rack.get_stowed_cells()

	return total


func get_ore_bin_capacity() -> int:
	var total := 0

	for room in rooms:
		if room is OreBinRoom:
			total += (room as OreBinRoom).get_capacity_cells()

	for rack in get_ore_canisters():
		total += rack.get_capacity_cells()

	return total


func get_free_ore_bin_cells() -> int:
	return get_ore_bin_capacity() - get_ore_bin_cells()


# How full the fullest store is: ore bins or ingot holds, whichever is closer to full. That's
# the one that stops the work when it fills (the grinder or the smelter waits). The cockpit's CARGO
# dial and the guild's speed trials (loaded ship) read this.
func get_cargo_ratio() -> float:
	var ratio := 0.0

	if get_ore_bin_capacity() > 0:
		ratio = float(get_ore_bin_cells()) / get_ore_bin_capacity()

	if get_ingot_capacity() > 0.0:
		ratio = maxf(ratio, get_ingot_units() / get_ingot_capacity())

	return clampf(ratio, 0.0, 1.0)


# Into the ore bin that keeps the ship best balanced (_pick_balanced_bin). With every bin full, into
# an ore canister on its rack, unless `use_canisters` is false. Returns false if there's no room.
func store_ore_cell(material_id: int, ore_type: int, use_canisters: bool = true) -> bool:
	var bins: Array[OreBinRoom] = []

	for room in rooms:
		if room is OreBinRoom and (room as OreBinRoom).get_free_cells() > 0:
			bins.append(room)

	if bins.is_empty():
		return use_canisters and store_in_ore_canister(material_id, ore_type)

	var target := bins[0] if bins.size() == 1 else _pick_balanced_bin(bins)
	return target.store_cell(material_id, ore_type)


# With two ore bins or more, each cell goes where it leaves the centre of mass closest to where it
# would sit with every bin empty, so the cargo upsets the ship's handling as little as possible.
# The fill ratio breaks ties (two bins mirrored on each side of the ship take turns), then slot order.
# Without a ShipMass to weigh the ship, cells just go to the emptiest bin.
func _pick_balanced_bin(candidates: Array[OreBinRoom]) -> OreBinRoom:
	var ship_mass: ShipMass = null

	if ship != null:
		ship_mass = ship.get_node_or_null(^"ShipMass") as ShipMass

	if ship_mass == null:
		return _pick_emptiest_bin(candidates)

	var total := ship_mass.get_total_mass()
	var weighted := ship_mass.get_center_of_mass() * total

	# The ship with every ore bin empty: the balance to keep
	var dry_total := total
	var dry_weighted := weighted

	for room in rooms:
		if room is OreBinRoom:
			var bin := room as OreBinRoom
			var bin_mass := bin.get_cell_count() * ShipMass.ORE_CELL_MASS
			dry_total -= bin_mass
			dry_weighted -= _get_bin_load_point(bin, bin.get_cell_count()) * bin_mass

	var dry_center := dry_weighted / dry_total
	var best: OreBinRoom = null
	var best_offset := INF

	for bin in candidates:
		var count := bin.get_cell_count()
		var bin_mass := count * ShipMass.ORE_CELL_MASS
		var new_weighted := weighted - _get_bin_load_point(bin, count) * bin_mass
		new_weighted += _get_bin_load_point(bin, count + 1) * (bin_mass + ShipMass.ORE_CELL_MASS)
		var offset := (new_weighted / (total + ShipMass.ORE_CELL_MASS)).distance_to(dry_center)

		if best == null or offset < best_offset - BALANCE_TIE:
			best = bin
			best_offset = offset
		elif offset < best_offset + BALANCE_TIE and bin.get_fill_ratio() < best.get_fill_ratio():
			best = bin
			best_offset = offset

	return best


func _pick_emptiest_bin(candidates: Array[OreBinRoom]) -> OreBinRoom:
	var best := candidates[0]

	for bin in candidates:
		if bin.get_fill_ratio() < best.get_fill_ratio():
			best = bin

	return best


# Where a bin's load would sit with this many cells inside, in the ship's space (same as ShipMass).
func _get_bin_load_point(bin: OreBinRoom, cell_count: int) -> Vector2:
	return ship.to_local(bin.to_global(bin.get_contents_center_for(cell_count)))


# Into the first smelter with room in its pool that takes this material. False if none can take it.
func pour_into_smelters(material_id: int, ore_type: int) -> bool:
	for room in rooms:
		if room is SmelterRoom and (room as SmelterRoom).pour_cell(material_id, ore_type):
			return true

	return false


# A loose cell, no longer part of a chunk (the grinder's mill, a cache canister). Water ice goes to
# the smelters' water tanks first, then the ice stills' hoppers. Then the ore bins, then a smelter
# that takes this material (never ice), then an ore canister on its rack. False if nothing has room for it.
func store_loose_cell(material_id: int, ore_type: int) -> bool:
	if CellMaterials.is_gem(material_id):
		return store_ore_cell(material_id, ore_type) # Crushed gems: ore bins only, never a smelter

	if material_id == CellMaterials.Id.WATER_ICE:
		for room in rooms:
			if room is SmelterRoom and (room as SmelterRoom).store_water_cell():
				return true

		for room in rooms:
			if room is IceStillRoom and (room as IceStillRoom).store_ice_cell():
				return true

	if store_ore_cell(material_id, ore_type, false):
		return true

	if pour_into_smelters(material_id, ore_type):
		return true

	return store_in_ore_canister(material_id, ore_type)


# Could a loose cell of this material be stored aboard, if everything were empty? The grinder
# leaves alone a chunk with no such cell: cutting it up would only clutter the hold.
func can_store_loose(material_id: int) -> bool:
	if CellMaterials.is_gem(material_id):
		return grinds_gems()

	if material_id == CellMaterials.Id.WATER_ICE and smelters_want_water():
		return true

	if has_ore_bin() or not get_ore_canisters().is_empty():
		return true

	for room in rooms:
		if room is SmelterRoom and (room as SmelterRoom).accepts_material(material_id):
			return true

		if room is IceStillRoom and room.is_on and material_id == CellMaterials.Id.WATER_ICE:
			return true

	return false


# Takes up to max_cells out of the ore bins, last slot first. Same entries as OreBinRoom.contents.
# Never out of the ore canisters: the canister rack fills its canister with this.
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

	for rack in get_ore_canisters():
		var value := rack.get_ore_value()

		for ore_id in value:
			totals[ore_id] = totals.get(ore_id, 0.0) + value[ore_id]

	return totals


# Throws out every cell of this material from the ore bins and the ore canisters. Returns how many.
func dump_material(material_id: int) -> int:
	var removed := 0

	for room in rooms:
		if room is OreBinRoom:
			removed += (room as OreBinRoom).remove_material(material_id)

	for rack in get_ore_canisters():
		removed += rack.remove_material(material_id)

	return removed


# Cells of these materials across the ore bins and the ore canisters.
func count_ore_bin_material(material_ids: Array[int]) -> int:
	var total := 0

	for room in rooms:
		if room is OreBinRoom:
			total += (room as OreBinRoom).count_material(material_ids)

	for rack in get_ore_canisters():
		total += rack.count_material(material_ids)

	return total


# Takes exactly `count` cells of these materials out of the ore canisters first (the overflow),
# then the ore bins, last slot first, or none at all if there aren't that many. Returns true if it took them.
func take_ore_bin_material(material_ids: Array[int], count: int) -> bool:
	if count_ore_bin_material(material_ids) < count:
		return false

	var taken := 0

	for rack in get_ore_canisters():
		if taken >= count:
			break

		taken += rack.take_material(material_ids, count - taken)

	for i in range(rooms.size() - 1, -1, -1):
		if taken >= count:
			break

		if rooms[i] is OreBinRoom:
			taken += (rooms[i] as OreBinRoom).take_material(material_ids, count - taken)

	return true


# CellMaterials.Id -> cells, across all ore bins and ore canisters.
func get_ore_bin_by_material() -> Dictionary[int, int]:
	var totals: Dictionary[int, int] = {}

	for room in rooms:
		if room is OreBinRoom:
			var counts := (room as OreBinRoom).get_cells_by_material()

			for material_id in counts:
				totals[material_id] = totals.get(material_id, 0) + counts[material_id]

	for rack in get_ore_canisters():
		var counts := rack.get_cells_by_material()

		for material_id in counts:
			totals[material_id] = totals.get(material_id, 0) + counts[material_id]

	return totals


# --- Ore canisters (CanisterRack): extra room for raw cells while they sit on their racks


# The ship's ore canisters that are on their racks. None on a ship without soft points (previews).
func get_ore_canisters() -> Array[CanisterRack]:
	var racks: Array[CanisterRack] = []
	var soft_points := get_parent().get_node_or_null(^"SoftPoints") as ShipSoftPoints

	if soft_points == null:
		return racks

	for module in soft_points.modules:
		var rack := module as CanisterRack

		if rack != null and rack.is_ore_storage():
			racks.append(rack)

	return racks


# Into the first ore canister with room. False if they're all full, or there are none.
func store_in_ore_canister(material_id: int, ore_type: int) -> bool:
	for rack in get_ore_canisters():
		if rack.store_cell(material_id, ore_type):
			return true

	return false


# A one-cell chunk that no room can take right now (full ore bins) goes into an ore canister, as it
# would into a bin. Never a gem (specimen rooms) or a piece of a wreck. Frees the chunk if it went in.
func store_chunk_in_ore_canister(chunk: Asteroid) -> bool:
	if chunk.cells.size() != 1 or chunk.has_gem_cells() or chunk.salvage != null:
		return false

	var cell: Vector2i = chunk.cells.keys()[0]

	if not store_in_ore_canister(chunk.cells[cell], chunk.ore_type):
		return false

	chunk.remove_from_group(Asteroid.GROUP) # No more laser hits or second capture this frame
	chunk.queue_free()
	return true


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


# Wreck sections kept whole in the specimen rooms (SpecimenRoom.get_salvaged_modules).
func get_salvaged_modules() -> Array[Dictionary]:
	var modules: Array[Dictionary] = []

	for room in get_specimen_rooms():
		modules.append_array(room.get_salvaged_modules())

	return modules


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
