class_name FieldSurvey
extends RefCounted

# What the map knows about the rocks of one field.
# A rock is charted once it has been on screen (AsteroidField._chart_rocks sets Asteroid.charted).
# Loaded rocks are read live when the map asks (AsteroidField.get_chart). This class only keeps
# the field rocks the player has seen, by field id, so they stay on the map once their sector is
# unloaded: an untouched rock comes back from its seed, the same as it was seen.
# Chunks and changed rocks never unload, so they don't need an entry.
#
# What the player knows about a rock's ore (OreState):
# - KNOWN: ore cells seen, by eye or with the precision scanner. Type and amount are exact.
# - POSSIBLE: a basic scanner picked up ore. Only its one to three guesses are known (Scanner.guess_ores).
# - NONE: a scanner covered the whole rock and found nothing.
# - SIGNAL: a sounding room's pulse picked up ore in it. No type, no amount.
# - UNKNOWN: nothing seen.
# A sounding room's pulse also charts rocks the player never saw (add_sounded).

enum OreState { UNKNOWN, NONE, POSSIBLE, KNOWN, SIGNAL } # Saved as numbers: new states go at the end

# Same share of a rock as Scanner.full_coverage: past it, "no ore" is a real answer.
const FULL_SCAN_COVERAGE: float = 0.95

var _entries: Dictionary[int, Entry] = {}


# One rock as the map sees it. Positions in the field's space (px).
class Entry:
	var id: int = -1 # Field id, -1 for a chunk
	var position := Vector2.ZERO
	var radius: float = 0.0 # px
	var ore_state: OreState = OreState.UNKNOWN
	var ore_type: int = -1 # KNOWN only
	var ore_cells: int = 0 # KNOWN only: ore cells seen
	var guesses: Array[int] = [] # POSSIBLE only

	# True if this rock has, or may have, one of `ores`.
	func has_any(ores: Dictionary[int, bool], include_possible: bool) -> bool:
		if ore_state == OreState.KNOWN:
			return ores.has(ore_type)

		if ore_state == OreState.POSSIBLE and include_possible:
			for ore in guesses:
				if ores.has(ore):
					return true

		return false

	func to_dict() -> Dictionary:
		return {
			"id": id,
			"position": position,
			"radius": radius,
			"state": ore_state,
			"ore": ore_type,
			"cells": ore_cells,
			"guesses": guesses,
		}

	static func from_dict(data: Dictionary) -> Entry:
		var entry := Entry.new()
		entry.id = data.get("id", -1)
		entry.position = data.get("position", Vector2.ZERO)
		entry.radius = data.get("radius", 0.0)
		entry.ore_state = data.get("state", OreState.UNKNOWN)
		entry.ore_type = data.get("ore", -1)
		entry.ore_cells = data.get("cells", 0)
		entry.guesses.assign(data.get("guesses", []))
		return entry


# What the player knows about `rock` right now. `space`: the field.
static func describe(rock: Asteroid, space: Node2D) -> Entry:
	var entry := Entry.new()
	entry.id = rock.field_id
	entry.position = space.to_local(rock.get_global_center())
	entry.radius = rock.get_bound_radius()

	var found := rock.get_revealed_ore_count() # Valuable ore only: seen ice doesn't make it KNOWN

	if found > 0:
		entry.ore_state = OreState.KNOWN
		entry.ore_type = rock.ore_type
		entry.ore_cells = found
	elif not rock.heat_cells.is_empty() or rock.scan_found_ore:
		entry.ore_state = OreState.POSSIBLE
		entry.guesses = Scanner.guess_ores(rock)
	elif rock.get_scan_coverage() >= FULL_SCAN_COVERAGE:
		entry.ore_state = OreState.NONE
	elif rock.ore_signal:
		entry.ore_state = OreState.SIGNAL

	return entry


func has(id: int) -> bool:
	return _entries.has(id)


func add(rock: Asteroid, space: Node2D) -> void:
	_entries[rock.field_id] = describe(rock, space)


# A rock the sounding room's pulse found before it was ever loaded (or after it unloaded), from its
# plan. Knowledge already there is kept: the pulse only turns UNKNOWN into SIGNAL.
# Returns true if this added an ore signal the map didn't have.
func add_sounded(id: int, position: Vector2, radius: float, has_ore: bool) -> bool:
	var entry: Entry = _entries.get(id)

	if entry == null:
		entry = Entry.new()
		entry.id = id
		entry.position = position
		entry.radius = radius
		_entries[id] = entry

	if has_ore and entry.ore_state == OreState.UNKNOWN:
		entry.ore_state = OreState.SIGNAL
		return true

	return false


# True if the map knows this rock as an ore signal.
func is_signal(id: int) -> bool:
	var entry: Entry = _entries.get(id)
	return entry != null and entry.ore_state == OreState.SIGNAL


# The rock left the field for good (destroyed, grabbed, smelted).
func erase(id: int) -> void:
	_entries.erase(id)


func get_entry(id: int) -> Entry:
	return _entries.get(id)


func get_ids() -> Array[int]:
	return _entries.keys()


func to_array() -> Array[Dictionary]:
	var list: Array[Dictionary] = []

	for entry: Entry in _entries.values():
		list.append(entry.to_dict())

	return list


func load_array(list: Array[Dictionary]) -> void:
	for data in list:
		var entry := Entry.from_dict(data)
		_entries[entry.id] = entry
