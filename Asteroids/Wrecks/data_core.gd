class_name DataCore
extends RefCounted

# Every wreck's cockpit holds a data core: its last log. Reading it gives a lead to another wreck
# (GameState.add_core_lead): a marker on the drop map, like a prospector's wreck tip, free.
# Only the Curator reads cores, two ways:
# - in place, with its core reader (CoreReader, a soft point): hold its key near the cockpit;
# - when the cockpit comes into one of its vitrines (SpecimenRoom, is_vitrine).
# The core is in the body holding at least half of the cockpit's cells (CORE_SHARE): a cockpit cut
# in two keeps its core in the bigger piece, and one torn to bits has lost it. A wreck's core is
# read once (WreckSalvage.core_read, shared by all its pieces).

const CORE_SHARE: float = 0.5


# The cockpit's part index, -1 if the wreck has none.
static func get_core_part(salvage: WreckSalvage) -> int:
	if salvage == null or salvage.template == null:
		return -1

	for part in salvage.template.get_part_count():
		if salvage.template.part_kinds[part] == WreckTemplate.PartKind.COCKPIT:
			return part

	return -1


# The core's cells in this body, empty if the core isn't here (or was already read).
static func get_core_cells(rock: Asteroid) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []

	if rock == null or rock.salvage == null or rock.salvage.core_read:
		return cells

	var part := get_core_part(rock.salvage)

	if part < 0:
		return cells

	for cell in rock.cells:
		if rock.salvage.part_of_cell.get(cell, -1) == part:
			cells.append(cell)

	if cells.size() < ceili(rock.salvage.part_cells[part] * CORE_SHARE):
		cells.clear()

	return cells


static func holds_core(rock: Asteroid) -> bool:
	return not get_core_cells(rock).is_empty()


# Global position of the middle of the core's cells. Only for a body that holds_core().
static func get_core_point(rock: Asteroid) -> Vector2:
	var cells := get_core_cells(rock)
	var sum := Vector2.ZERO

	for cell in cells:
		sum += rock.get_cell_global_position(cell)

	return sum / maxi(cells.size(), 1)


# The wreck's hull, without an article: "Bucket", not "The Bucket". For "a Bucket's core".
static func get_wreck_name(salvage: WreckSalvage) -> String:
	return salvage.get_hull_name().trim_prefix("The ")


# Reads the core: marks the wreck, adds the lead. Returns a line for the terminal.
static func read(rock: Asteroid) -> String:
	var salvage := rock.salvage
	salvage.core_read = true
	var lead := GameState.add_core_lead(get_wreck_name(salvage))

	if lead == null:
		return "Core read: the log is blank"

	return "Core read: last contact, a %s, %d km deep. On the drop map" % [lead.get_wreck_name(), roundi(lead.get_depth())]
