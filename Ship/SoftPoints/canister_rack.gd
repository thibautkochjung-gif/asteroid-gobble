class_name CanisterRack
extends SoftPoint

# A canister for cargo, strapped on the hull. Two versions, one scene each:
# - the ingot canister (cargo = INGOTS) takes liquid ore from the ingot holds, in units;
# - the ore canister (cargo = ORE) takes raw cells from the ore bins, in cells.
# - key, then LMB: fill the canister with up to `capacity` out of the rooms and throw it overboard.
#   Ore is heavy: it's how to lighten a full ship in a hurry, or to leave a load behind
#   (next to a beacon) and come back for it.
# Touch the canister gently to take it back: its contents go back into the rooms, as much as
# fits. What doesn't fit stays in the canister, on the rack, where its weight counts.
# A rack only takes back its own kind of canister. The hold takes canisters in too (Hangar): the
# grinder's intake unpacks them, each cell where loose cells go (ShipRooms.store_loose_cell).
# A tap with cargo still in the stowed canister throws that cargo out with it.
# The ore canister is extra storage while it's on its rack (is_ore_storage): once the ore bins are
# full, ShipRooms puts raw cells in it, and counts them with the bins (cells, capacity, value at
# docking, the ship menu). The ingot canister only fills when tapped.
#
# Contents are a dictionary of amounts (see CargoCanister): ore id -> units for ingots,
# Vector2i(material, ore it counts as) -> cells for raw cells, the same entries as OreBinRoom.

@export var cargo: CargoCanister.Cargo = CargoCanister.Cargo.INGOTS
@export var capacity: float = 40.0 # Units of ingots, or cells of raw ore
@export var canister_mass: float = 1.0
@export var launch_speed: float = 20.0

@export_group("Look")
@export var liquid_color: Color = Color(0.8, 0.72, 0.56) # Also the colour of the raw cells in the ore canister

const ROCK_TRACE_YIELD: float = 0.1 # Ore canister cells sell like ore bin cells: keep equal to OreBinRoom.rock_trace_yield
const GEM_GRIT_YIELD: float = 0.3 # Keep equal to OreBinRoom.gem_grit_yield

var has_canister: bool = true
var stowed: Dictionary = {} # Cargo in the canister on the rack. Same keys as CargoCanister.contents


func _init() -> void:
	footprint = Rect2(0, -10, 12, 20)
	dry_mass = 1.0


func get_status_text() -> String:
	if not has_canister:
		return "no canister"

	var amount := CargoCanister.count(stowed)
	return "canister aboard" if amount <= 0.0 else "canister aboard, %.0f %s in it" % [amount, _get_unit_name()]


func get_aim_speed() -> float:
	return launch_speed if has_canister else 0.0


func get_controls_text() -> String:
	if not has_canister:
		return ""

	return "LMB: dump ingots" if cargo == CargoCanister.Cargo.INGOTS else "LMB: dump raw ore"


func restock() -> void:
	has_canister = true
	queue_redraw()


func accepts_prop(prop: SpaceProp) -> bool:
	return prop is CargoCanister and (prop as CargoCanister).cargo == cargo and not has_canister


func recover_prop(prop: SpaceProp) -> bool:
	if not accepts_prop(prop):
		return false

	var canister := prop as CargoCanister
	stowed = _store_in_rooms(canister.contents)
	var back_in_hold := canister.get_amount() - CargoCanister.count(stowed)
	has_canister = true
	prop.queue_free()
	queue_redraw()

	if stowed.is_empty():
		say("Canister recovered: %.0f %s back in the hold" % [back_in_hold, _get_unit_name()])
	else:
		say("Canister recovered: %.0f %s in the hold, %.0f kept in the canister" % [back_in_hold, _get_unit_name(), CargoCanister.count(stowed)])

	return true


func _on_tap() -> void:
	if not has_canister:
		say("Canister: none aboard")
		return

	var contents := stowed.duplicate()
	var room_left := capacity - CargoCanister.count(contents)

	if room_left > 0.0 and soft_points.rooms != null:
		var taken := _take_from_rooms(room_left)

		for key in taken:
			contents[key] = contents.get(key, 0.0) + taken[key]

	if CargoCanister.count(contents) <= 0.0:
		say("Canister: the %s are empty" % ("ingot holds" if cargo == CargoCanister.Cargo.INGOTS else "ore bins"))
		return

	var canister := CargoCanister.new()
	canister.cargo = cargo
	canister.empty_mass = canister_mass
	canister.fill(contents)

	stowed.clear()
	has_canister = false
	launch_prop(canister, get_tip() + get_outward() * (canister.radius + TEXEL), get_outward() * launch_speed)
	say("Canister: %.0f %s thrown overboard" % [canister.get_amount(), _get_unit_name()])
	queue_redraw()


# Up to `amount` out of the rooms this canister is for.
func _take_from_rooms(amount: float) -> Dictionary:
	var taken := {}

	if cargo == CargoCanister.Cargo.INGOTS:
		var ingots := soft_points.rooms.take_ingots(amount)

		for ore_id in ingots:
			taken[ore_id] = ingots[ore_id]

		return taken

	for entry in soft_points.rooms.take_ore_cells(floori(amount)):
		taken[entry] = taken.get(entry, 0.0) + 1.0

	return taken


# Puts the contents back into the rooms, as much as fits. Returns what didn't fit.
func _store_in_rooms(contents: Dictionary) -> Dictionary:
	var left := {}

	for key in contents:
		var amount: float = contents[key]
		var stored := 0.0

		if cargo == CargoCanister.Cargo.INGOTS:
			stored = soft_points.rooms.store_ingots(key, amount)
		else:
			var entry: Vector2i = key

			while stored < amount and soft_points.rooms.store_loose_cell(entry.x, entry.y):
				stored += 1.0

		if amount - stored > 0.001:
			left[key] = amount - stored

	return left


# --- Extra storage (the ore canister, on its rack)


func is_ore_storage() -> bool:
	return cargo == CargoCanister.Cargo.ORE and has_canister


func get_capacity_cells() -> int:
	return floori(capacity) if is_ore_storage() else 0


func get_stowed_cells() -> int:
	return roundi(CargoCanister.count(stowed)) if is_ore_storage() else 0


func get_free_cells() -> int:
	return maxi(get_capacity_cells() - get_stowed_cells(), 0)


# One raw cell, as an ore bin stores it (OreBinRoom.store_cell). False if full or not on the rack.
func store_cell(material_id: int, ore_type: int) -> bool:
	if get_free_cells() <= 0:
		return false

	var counts_as := material_id if CellMaterials.is_ore(material_id) or CellMaterials.is_gem(material_id) else ore_type
	var key := Vector2i(material_id, counts_as)
	stowed[key] = stowed.get(key, 0.0) + 1.0
	queue_redraw()
	return true


# What the stowed cells sell for, by the ore bin's rules (OreBinRoom.get_ore_value).
func get_ore_value() -> Dictionary[int, float]:
	var value: Dictionary[int, float] = {}

	if not is_ore_storage():
		return value

	var keeps_rock := GameState.factories.keeps_rock

	for key in stowed:
		var entry: Vector2i = key
		var cells: float = stowed[key]

		if keeps_rock and CellMaterials.is_rock(entry.x):
			value[entry.x] = value.get(entry.x, 0.0) + cells
		else:
			value[entry.y] = value.get(entry.y, 0.0) + cells * _get_cell_units(entry.x)

	return value


func get_cells_by_material() -> Dictionary[int, int]:
	var counts: Dictionary[int, int] = {}

	if not is_ore_storage():
		return counts

	for key in stowed:
		var entry: Vector2i = key
		counts[entry.x] = counts.get(entry.x, 0) + roundi(stowed[key])

	return counts


func count_material(material_ids: Array[int]) -> int:
	var total := 0
	var counts := get_cells_by_material()

	for material_id in material_ids:
		total += counts.get(material_id, 0)

	return total


# Takes up to max_cells of these materials out. Returns how many.
func take_material(material_ids: Array[int], max_cells: int) -> int:
	if not is_ore_storage():
		return 0

	var taken := 0

	for key in stowed.keys():
		var entry: Vector2i = key

		if taken >= max_cells or not material_ids.has(entry.x):
			continue

		var cells := mini(roundi(stowed[key]), max_cells - taken)
		taken += cells
		stowed[key] -= cells

		if stowed[key] < 0.5:
			stowed.erase(key)

	if taken > 0:
		queue_redraw()

	return taken


# Throws out every stowed cell of this material (ship menu). Returns how many.
func remove_material(material_id: int) -> int:
	var material_ids: Array[int] = [material_id]
	return take_material(material_ids, get_stowed_cells())


func _get_cell_units(material_id: int) -> float:
	if CellMaterials.is_ore(material_id):
		return 1.0

	if CellMaterials.is_gem(material_id):
		return GEM_GRIT_YIELD

	return ROCK_TRACE_YIELD


func _get_unit_name() -> String:
	return "u" if cargo == CargoCanister.Cargo.INGOTS else "cells"


func has_variable_mass() -> bool:
	return true


func _get_load_mass() -> float:
	if not has_canister:
		return 0.0

	return canister_mass + CargoCanister.count(stowed) * CargoCanister.get_mass_per_unit(cargo)


func _draw_module() -> void:
	_draw_plate(Rect2(footprint.position, Vector2(TEXEL * 3.0, footprint.size.y)), body_color) # Cradle

	if not has_canister:
		return

	var can := Rect2(footprint.position.x + TEXEL * 3.0, footprint.position.y + TEXEL, footprint.size.x - TEXEL * 3.0, footprint.size.y - TEXEL * 2.0)
	draw_rect(can, outline_color)

	var inner := can.grow(-TEXEL * 0.5)
	draw_rect(inner, liquid_color.darkened(0.5))

	var ratio := clampf(CargoCanister.count(stowed) / capacity, 0.0, 1.0)
	var level := snappedf(inner.size.y * ratio, TEXEL)
	draw_rect(Rect2(inner.position.x, inner.end.y - level, inner.size.x, level), liquid_color)

	if cargo == CargoCanister.Cargo.ORE:
		# Crate slats, so the ore canister reads differently from the ingot one
		var y := inner.position.y + TEXEL * 2.0

		while y < inner.end.y:
			draw_rect(Rect2(inner.position.x, y, inner.size.x, TEXEL * 0.5), outline_color)
			y += TEXEL * 3.0
