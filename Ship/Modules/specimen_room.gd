class_name SpecimenRoom
extends Room

# Keeps chunks whole:
# - gem chunks: the grinder, the smelter and the ore bins won't touch a chunk with a gem in it
#   (Asteroid.has_gem_cells). The hangar hands it here, with whatever rock is still stuck to it;
# - core samples: a chunk with enough seen cells of the ore an open Core sample contract asks for
#   (Contract.Type.CORE_SAMPLE) comes here before any other room can take it. Seen cells only:
#   otherwise a chunk quietly going to the specimen room would tell the player about hidden ore.
#   One sample per contract: once a stored chunk fills a contract, the next ones go to the grinder.
#   At docking the guild takes the sample (hand_in_samples); a sample no contract took is credited
#   as the ore in it, like raw cells (get_ore_value).
# - wreck sections: a chunk of a wreck with some of a module in it (WreckSalvage.has_module_cells),
#   named after its biggest module (WreckSalvage.describe_section). At docking its modules go home
#   (WreckSalvage.extract_modules, GameState._receive_salvaged_modules): whole ones to the spares,
#   whole thrusters to the salvage locker, broken ones taken apart for their parts (to storage).
#   The rest of the piece (frame salvage, plating)
#   counts as ore aboard (get_ore_value).
#   No room for it here: the grinder may grind it (its triage decides), with the usual loss, unless
#   it holds a whole module and the ship keeps whole modules (ShipRooms.keeps_whole_modules).
# In a vitrine (is_vitrine, the Curator's glass leaves): drawn as a glass case, no walls, the
# specimens seen through violet glass. A wreck section holding a wreck's data core
# (DataCore.holds_core) is read as it comes in: the player gets a lead to another wreck.
# Chunks are stored as they are, rock included, packed on the room's floor (a grid of cells): each
# goes to the first spot from the top-left corner where its shape fits, turned by quarter turns if
# that helps (the turn closest to how it came in is tried first). A chunk that fits nowhere stays
# out. Cutting the rock off a stone before bringing it in leaves room for more stones.
# A stored chunk is carried from the mouth to its spot (CarriedChunk, like the smelter's conveyor)
# and only drawn on its shelf once there. Its spot is taken from the moment it's accepted.
# Each specimen is the chunk's full data (FieldChanges.rock_to_dict), so the player can jettison it
# from the ship menu (Hold tab) and pick it up again. At the mothership, the stones go to the
# station's specimen locker (GameState.gems) and sell at the exchange, whole (CellMaterials.get_gem_value).

const ROCK_TRACE_YIELD: float = 0.1 # Keep equal to OreBinRoom.rock_trace_yield: a sample's rock sells like rock cells
const TURN_ORDER: Array[int] = [0, 1, 3, 2] # Quarter turns tried, from the one it came in with
const FIT_CACHE_SIZE: int = 64

@export var cell_size: float = 4.0 # Keep equal to Asteroid.cell_size: one cell of capacity per square of floor
@export var eject_speed: float = 25.0 # px/s, a jettisoned specimen leaves the mouth at this speed
@export var carry_speed: float = 40.0 # px/s from the mouth to its spot. Same as the smelter's conveyor
@export var carry_turn_speed: float = 3.0 # rad/s, turning to its spot on the way

@export_group("Visuals")
@export var shelf_color: Color = Color(0.2, 0.2, 0.24)
@export var glass_color: Color = Color(0.55, 0.7, 0.8, 0.25)
@export var vitrine_glass_color: Color = Color("1c1628")
@export var vitrine_tint_color: Color = Color(0.43, 0.35, 0.55, 0.28)
@export var vitrine_glint_color: Color = Color(0.43, 0.35, 0.55, 0.45)

# { "data": rock dict, "cells": all its cells, "gem": main gem id (-1: a sample), "gem_cells": its gem
#   cells, "stones": Array[Vector2i] one per stone (x gem id, y cells: twins are two stones), "seen": { ore id: seen cells }, "ore": { ore id: units it sells for as raw cells },
#   "placed": { floor cell: material id as seen }, "arrived": false while it's carried in }
var specimens: Array[Dictionary] = []

var _carrying: Array[Dictionary] = [] # { "chunk": CarriedChunk, "specimen": its entry in specimens }
var _contents_version: int = 0 # Goes up whenever specimens change: the fit cache is only good for one version
var _fit_cache: Dictionary = {} # "chunk id:cells:version:empty floor?" -> placement (see _find_placement)


func get_capacity_cells() -> int:
	var inner := get_inner_rect().grow(-TEXEL)
	return floori(inner.size.x / cell_size) * floori(inner.size.y / cell_size)


func get_used_cells() -> int:
	var used := 0

	for specimen in specimens:
		used += specimen.cells

	return used


func get_free_cells() -> int:
	return maxi(get_capacity_cells() - get_used_cells(), 0)


func get_fill_ratio() -> float:
	var capacity := get_capacity_cells()
	return float(get_used_cells()) / capacity if capacity > 0 else 0.0


func get_status_text() -> String:
	return "%d specimen%s · %d / %d cells" % [specimens.size(), "" if specimens.size() == 1 else "s", get_used_cells(), get_capacity_cells()]


func clear_contents() -> void:
	specimens.clear()

	for entry in _carrying:
		(entry.chunk as CarriedChunk).queue_free()

	_carrying.clear()
	_on_specimens_changed()


# x = gem id, y = gem cells, one entry per stone. For selling at the mothership.
func get_stones() -> Array[Vector2i]:
	var stones: Array[Vector2i] = []

	for specimen in specimens:
		if specimen.gem >= 0:
			stones.append_array(specimen.stones)

	return stones


# "Ruby 14 (star)", "Tanzanite 6 + 3": the stones of a specimen, for messages and the hold tab.
# "Drill 72%, Fuel tank (broken)": what a wreck piece brings home.
static func _describe_modules(modules: Array[Dictionary]) -> String:
	var words := PackedStringArray()

	for module in modules:
		words.append("%s %d%%" % [module.name, roundi(float(module.condition) * 100.0)] if module.complete else "%s (broken)" % module.name)

	return ", ".join(words) if not words.is_empty() else "wreck plating"


static func describe_stones(stones: Array[Vector2i]) -> String:
	if stones.is_empty():
		return ""

	var gem_name := CellMaterials.get_material(stones[0].x).display_name
	var sizes: Array[String] = []
	var has_star := false

	for stone in stones:
		sizes.append(str(stone.y))
		has_star = has_star or OreTraits.is_star(stone.x, stone.y)

	return "%s %s%s" % [gem_name, " + ".join(sizes), " (star)" if has_star else ""]


# The most seen cells of this ore in one stored sample. For the Core sample contracts.
func get_best_sample(ore_id: int) -> int:
	var best := 0

	for specimen in specimens:
		best = maxi(best, specimen.seen.get(ore_id, 0))

	return best


# Ore in the samples (not the stones, not the wreck sections), as raw cells would sell.
# CellMaterials.Id -> units.
func get_ore_value() -> Dictionary[int, float]:
	var value: Dictionary[int, float] = {}

	for specimen in specimens:
		if specimen.gem >= 0:
			continue

		for ore_id in specimen.ore:
			value[int(ore_id)] = value.get(int(ore_id), 0.0) + specimen.ore[ore_id]

	return value


# The guild takes one sample for each done Core sample contract: the smallest that fills it.
func hand_in_samples(contracts: Array[Contract]) -> void:
	for contract in contracts:
		if contract.type != Contract.Type.CORE_SAMPLE:
			continue

		var pick := -1

		for i in specimens.size():
			if specimens[i].seen.get(contract.ore_id, 0) >= contract.target and (pick < 0 or specimens[i].cells < specimens[pick].cells):
				pick = i

		if pick >= 0:
			specimens.remove_at(pick)

	_on_specimens_changed()


# Open Core sample contracts that no stored sample fills yet.
func _get_open_samples() -> Array[Contract]:
	var open: Array[Contract] = []

	for contract in GameState.guild.active:
		if contract.type == Contract.Type.CORE_SAMPLE and get_best_sample(contract.ore_id) < contract.target:
			open.append(contract)

	return open


# The open contract this chunk would fill, by its seen cells. Null if none.
func get_sample_contract(chunk: Asteroid) -> Contract:
	if chunk.has_gem_cells():
		return null

	for contract in _get_open_samples():
		if count_seen(chunk, contract.ore_id) >= contract.target:
			return contract

	return null


# The wreck modules stored here, for the station (WreckSalvage.list_modules entries).
func get_salvaged_modules() -> Array[Dictionary]:
	var modules: Array[Dictionary] = []

	for specimen in specimens:
		for module: Dictionary in specimen.get("modules", []):
			modules.append(module.duplicate(true))

	return modules


static func is_wreck_section(chunk: Asteroid) -> bool:
	return WreckSalvage.has_module_cells(chunk)


static func count_seen(chunk: Asteroid, ore_id: int) -> int:
	var count := 0

	for cell in chunk.revealed_ore:
		if chunk.cells.get(cell, -1) == ore_id:
			count += 1

	return count


# --- Taking chunks from the hold: chunks with a gem in them, whole.


func takes_chunks() -> bool:
	return true


# Would fit with the floor empty.
func fits_chunk(chunk: Asteroid) -> bool:
	if chunk.cells.size() > get_capacity_cells():
		return false

	if not chunk.has_gem_cells() and get_sample_contract(chunk) == null and not is_wreck_section(chunk):
		return false

	return not _get_cached_placement(chunk, false).is_empty()


func can_accept_chunk(chunk: Asteroid) -> bool:
	return fits_chunk(chunk) and not _get_cached_placement(chunk, true).is_empty()


func receive_chunk(chunk: Asteroid) -> bool:
	if not can_accept_chunk(chunk):
		return false

	# Worked out again here (not from the cache): the quarter turn tried first follows the chunk's
	# rotation right now.
	var placement := _find_placement(chunk.cells.keys(), _get_occupied(), _get_entry_turns(chunk))

	if placement.is_empty():
		return false

	var sample := get_sample_contract(chunk) # Before storing: once stored, it fills the contract
	var core_text := DataCore.read(chunk) if is_vitrine and DataCore.holds_core(chunk) else "" # Before the chunk is freed
	var data := FieldChanges.rock_to_dict(chunk, ship_rooms.ship, Vector3.ZERO)
	data.id = -1 # Back in space later, it's a chunk like any other, not a field rock
	var seen := {}
	var ore := {}

	for cell in chunk.cells:
		var id: int = chunk.cells[cell]

		if chunk.revealed_ore.has(cell):
			seen[id] = seen.get(id, 0) + 1

		if chunk.salvage != null:
			continue # Valued as a whole below

		var counts_as := id if CellMaterials.is_ore(id) else chunk.ore_type
		var units := 1.0 if CellMaterials.is_ore(id) else ROCK_TRACE_YIELD

		if not CellMaterials.is_gem(id):
			ore[counts_as] = ore.get(counts_as, 0.0) + units

	var modules: Array[Dictionary] = []

	if chunk.salvage != null: # Its modules go home as modules, the rest as ore
		var extracted := chunk.salvage.extract_modules(chunk, ROCK_TRACE_YIELD)
		modules.assign(extracted.modules)
		ore = extracted.rest

	var placed: Dictionary[Vector2i, int] = {}

	for floor_cell in placement.cells:
		var source: Vector2i = placement.cells[floor_cell]
		placed[floor_cell] = CellMaterials.get_display_id(chunk.cells[source], chunk.revealed_ore.has(source))

	var gem := chunk.get_main_gem() if chunk.has_gem_cells() else -1
	var stones := chunk.get_gem_stones()
	var specimen := { "data": data, "cells": chunk.cells.size(), "gem": gem, "gem_cells": chunk.get_gem_cell_count(), "stones": stones, "seen": seen, "ore": ore, "placed": placed, "arrived": false }

	if chunk.salvage != null and gem < 0:
		var section := chunk.salvage.describe_section(chunk)
		specimen.module = { "name": section.name, "intact": section.intact } # For the hold tab
		specimen.modules = modules
	specimens.append(specimen)
	_carry_in(chunk, placement, specimen)
	chunk.remove_from_group(Asteroid.GROUP) # No more laser hits or second capture this frame
	chunk.queue_free()
	_on_specimens_changed()

	if gem >= 0:
		message.emit("Specimen in: " + describe_stones(stones).to_lower())
	elif sample != null:
		message.emit("Sample kept: %s contract" % CellMaterials.get_material(sample.ore_id).display_name.to_lower())
	elif specimen.has("module"):
		message.emit("Kept: %s" % _describe_modules(modules))

	if not core_text.is_empty():
		message.emit(core_text)

	return true


# Puts a specimen back in space, out of the mouth, moving away from the ship. Returns the chunk.
func jettison(index: int) -> Asteroid:
	if index < 0 or index >= specimens.size():
		return null

	var field := AsteroidField.find(get_tree())
	var ship := ship_rooms.ship
	var hangar := ship.get_node_or_null("Hangar") as Hangar

	if field == null or hangar == null:
		return null

	var specimen: Dictionary = specimens.pop_at(index)
	_drop_carried(specimen)
	_on_specimens_changed()
	var rock := FieldChanges.rock_from_dict(field.asteroid_scene, specimen.data)

	if rock == null:
		return null

	rock.charted = true
	field.add_child(rock)
	var forward := ship.global_transform.x.normalized()
	var mouth := ship.to_global(Vector2(hangar.door_line_x, 0.0))
	rock.global_position += mouth - rock.get_global_center() + forward * (rock.get_bound_radius() + hangar.leaf_thickness)
	rock.global_rotation = ship.global_rotation
	rock.linear_velocity = ship.linear_velocity + forward * eject_speed
	rock.can_sleep = false
	hangar.ignore_until_clear(rock) # Don't take it straight back in
	return rock


# --- Carrying in, and packing


func _physics_process(_delta: float) -> void:
	for entry in _carrying.duplicate():
		var chunk: CarriedChunk = entry.chunk

		if not chunk.has_arrived():
			continue

		entry.specimen.arrived = true
		chunk.queue_free()
		_carrying.erase(entry)

	if not specimens.is_empty():
		queue_redraw() # The stones glint


# A stand-in that looks like the chunk did at the doors, sent to its spot on the floor.
func _carry_in(chunk: Asteroid, placement: Dictionary, specimen: Dictionary) -> void:
	var carried := CarriedChunk.create_from(chunk)
	carried.speed = carry_speed
	carried.turn_speed = carry_turn_speed
	carried.target_rotation = placement.turns * PI * 0.5
	add_child(carried)
	carried.global_position = chunk.get_global_center()
	carried.global_rotation = chunk.global_rotation

	# Where its origin must be for its cells to land on their floor cells: worked out from one cell.
	var floor_cell: Vector2i = placement.cells.keys()[0]
	var source: Vector2i = placement.cells[floor_cell]
	var spot := _get_floor_origin() + (Vector2(floor_cell) + Vector2(0.5, 0.5)) * cell_size
	var from_origin := (Vector2(source) + Vector2(0.5, 0.5)) * carried.cell_size - carried.pivot
	carried.target = spot - from_origin.rotated(carried.target_rotation)
	_carrying.append({ "chunk": carried, "specimen": specimen })


# A specimen leaving before it got to its spot (jettisoned): its stand-in goes too.
func _drop_carried(specimen: Dictionary) -> void:
	for entry in _carrying.duplicate():
		if entry.specimen == specimen:
			(entry.chunk as CarriedChunk).queue_free()
			_carrying.erase(entry)


func _on_specimens_changed() -> void:
	_contents_version += 1
	_fit_cache.clear()
	contents_changed.emit()
	queue_redraw()


# Top-left corner of the floor grid, in this room's space.
func _get_floor_origin() -> Vector2:
	return get_inner_rect().grow(-TEXEL).position


func _get_floor_size() -> Vector2i:
	var inner := get_inner_rect().grow(-TEXEL)
	return Vector2i(floori(inner.size.x / cell_size), floori(inner.size.y / cell_size))


func _get_occupied() -> Dictionary[Vector2i, bool]:
	var occupied: Dictionary[Vector2i, bool] = {}

	for specimen in specimens:
		for floor_cell in specimen.placed:
			occupied[floor_cell] = true

	return occupied


# The quarter turn closest to how the chunk sits in this room right now.
func _get_entry_turns(chunk: Asteroid) -> int:
	return posmod(roundi(angle_difference(global_rotation, chunk.global_rotation) / (PI * 0.5)), 4)


# The hangar asks every frame while a chunk is in the hold: the search is kept per chunk.
func _get_cached_placement(chunk: Asteroid, is_floor_used: bool) -> Dictionary:
	var key := "%d:%d:%d:%s" % [chunk.get_instance_id(), chunk.cells.size(), _contents_version, is_floor_used]

	if not _fit_cache.has(key):
		if _fit_cache.size() >= FIT_CACHE_SIZE:
			_fit_cache.clear()

		_fit_cache[key] = _find_placement(chunk.cells.keys(), _get_occupied() if is_floor_used else {}, 0)

	return _fit_cache[key]


# The first spot, from the top-left corner, where the chunk's shape fits on the free floor, trying
# quarter turns from first_turns on. { "turns": 0..3, "cells": { floor cell: chunk cell } }, or {}
# if it fits nowhere.
func _find_placement(chunk_cells: Array, occupied: Dictionary, first_turns: int) -> Dictionary:
	var floor_size := _get_floor_size()

	for step in TURN_ORDER:
		var turns := (first_turns + step) % 4
		var shape := _turn_shape(chunk_cells, turns)
		var shape_size: Vector2i = shape.size

		for y in floor_size.y - shape_size.y + 1:
			for x in floor_size.x - shape_size.x + 1:
				var offset := Vector2i(x, y)

				if _is_free(shape.cells, offset, occupied):
					var cells: Dictionary[Vector2i, Vector2i] = {}

					for cell in shape.cells:
						cells[cell + offset] = shape.cells[cell]

					return { "turns": turns, "cells": cells }

	return {}


static func _is_free(shape_cells: Dictionary, offset: Vector2i, occupied: Dictionary) -> bool:
	for cell in shape_cells:
		if occupied.has(cell + offset):
			return false

	return true


# The chunk's cells turned by quarter turns (the same way a node turned by turns * 90° shows them),
# moved so the smallest x and y are 0. { "cells": { shape cell: chunk cell }, "size": Vector2i }
static func _turn_shape(chunk_cells: Array, turns: int) -> Dictionary:
	var turned: Dictionary[Vector2i, Vector2i] = {}
	var low := Vector2i(1 << 30, 1 << 30)
	var high := -low

	for cell: Vector2i in chunk_cells:
		var center := (Vector2(cell) + Vector2(0.5, 0.5)).rotated(turns * PI * 0.5)
		var spot := Vector2i(roundi(center.x - 0.5), roundi(center.y - 0.5))
		turned[spot] = cell
		low = low.min(spot)
		high = high.max(spot)

	var cells: Dictionary[Vector2i, Vector2i] = {}

	for spot in turned:
		cells[spot - low] = turned[spot]

	return { "cells": cells, "size": high - low + Vector2i.ONE }


# --- Look


# The stored chunks on their shelf, as they came in, behind glass. Gems glint now and then.
# A vitrine has no walls: the hull's gilt frame is around it.
func _draw_shell() -> void:
	if not is_vitrine:
		super()
		return

	draw_rect(get_room_rect(), vitrine_glass_color)


func _draw_contents() -> void:
	if is_vitrine:
		_draw_vitrine_contents()
		return

	var inner := get_inner_rect().grow(-TEXEL)
	draw_rect(inner, shelf_color)
	_draw_specimens()
	draw_rect(inner, glass_color)


# The stored chunks on the floor, the gems glinting now and then.
func _draw_specimens() -> void:
	var origin := _get_floor_origin()
	var time := Time.get_ticks_msec() / 1000.0

	for specimen in specimens:
		if not specimen.arrived:
			continue

		for floor_cell: Vector2i in specimen.placed:
			var id: int = specimen.placed[floor_cell]
			var color := CellMaterials.get_material(id).color

			if CellMaterials.is_gem(id) and fmod(time * 0.7 + floor_cell.x * 0.37 + floor_cell.y * 0.61, 3.0) < 0.12:
				color = color.lerp(Color.WHITE, 0.8)

			draw_rect(Rect2(origin + Vector2(floor_cell) * cell_size, Vector2.ONE * cell_size), color)


# The specimens on dark glass, under a violet tint, with the same diagonal glints as the hull's glass.
func _draw_vitrine_contents() -> void:
	var rect := get_room_rect()
	_draw_specimens()
	draw_rect(rect, vitrine_tint_color)
	var x := rect.position.x - rect.size.y

	while x < rect.end.x:
		for i in int(rect.size.y / TEXEL):
			var at := Vector2(x + i * TEXEL, rect.end.y - (i + 1) * TEXEL)

			if rect.has_point(at):
				draw_rect(Rect2(at, Vector2.ONE * TEXEL), vitrine_glint_color)

		x += 70.0

