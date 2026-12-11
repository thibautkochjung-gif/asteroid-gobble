class_name FieldChanges
extends RefCounted

# What the player changed in a field that has beacons (BeaconRecord): rocks that left the field,
# rocks they cut or scanned, loose chunks, and props left behind (cargo canisters, cache buoys with
# the chunks they hold). The beacons themselves are kept in GameState.
# Written when a run in that field ends, one compressed file per field, named after its world seed.
# Untouched rocks aren't saved: the seed gives them back.
#
# Rocks are saved whole, cell by cell, not as a difference from their blueprint. Restoring one
# doesn't need its blueprint, so it can be placed as soon as the field starts, wherever it drifted.
# Cells go in a PackedInt32Array (x, y, material, x, y, material...): a giant is ~72 000 cells.

const VERSION: int = 1

static var folder: String = "" # The loaded berth's fields folder (GameState). Empty: nothing is read or written

var gone: Array[int] = [] # Field ids (AsteroidSectorPlanner.Spec.id) of rocks that must not come back
var rocks: Array[Dictionary] = [] # Cut or scanned field rocks, and chunks. See rock_to_dict()
var canisters: Array[Dictionary] = []
var buoys: Array[Dictionary] = []
var survey: Array[Dictionary] = [] # Field rocks the player has seen, for the map (FieldSurvey)
var wrecks_built: Array[String] = [] # Wrecks the field built (AsteroidField._wrecks_built): in `rocks` now, or gone


static func get_file_path(world_seed: int) -> String:
	return "%s/%d.bin" % [folder, world_seed]


# An empty set of changes if the field was never saved, or if the file can't be read.
static func load_field(world_seed: int) -> FieldChanges:
	var changes := FieldChanges.new()
	var path := get_file_path(world_seed)

	if folder.is_empty() or not FileAccess.file_exists(path):
		return changes

	var file := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)

	if file == null:
		push_warning("FieldChanges: can't read %s" % path)
		return changes

	var data: Variant = file.get_var()

	if not data is Dictionary or data.get("version", 0) != VERSION:
		push_warning("FieldChanges: %s is not a field save this version reads" % path)
		return changes

	changes.gone.assign(data.get("gone", []))
	changes.rocks.assign(data.get("rocks", []))
	changes.canisters.assign(data.get("canisters", []))
	changes.buoys.assign(data.get("buoys", []))
	changes.survey.assign(data.get("survey", []))
	changes.wrecks_built.assign(data.get("wrecks_built", []))
	return changes


func save(world_seed: int) -> void:
	if folder.is_empty():
		return

	DirAccess.make_dir_recursive_absolute(folder)
	var path := get_file_path(world_seed)
	var file := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)

	if file == null:
		push_warning("FieldChanges: can't write %s" % path)
		return

	file.store_var({ "version": VERSION, "gone": gone, "rocks": rocks, "canisters": canisters, "buoys": buoys, "survey": survey, "wrecks_built": wrecks_built })


static func erase(world_seed: int) -> void:
	var path := get_file_path(world_seed)

	if not folder.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


# A new game: no field is kept.
static func erase_all() -> void:
	if folder.is_empty() or not DirAccess.dir_exists_absolute(folder):
		return

	for file_name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute("%s/%s" % [folder, file_name])


# --- Rocks


# A rock or a chunk as plain data. Its transform is saved in `space`'s frame (the field, or the
# buoy that holds it). `motion`: velocity (x, y) and spin (z). A parked rock is frozen: the field
# keeps its real motion aside.
static func rock_to_dict(rock: Asteroid, space: Node2D, motion: Vector3) -> Dictionary:
	var cells := PackedInt32Array()
	cells.resize(rock.cells.size() * 3)
	var i := 0

	for cell in rock.cells:
		cells[i] = cell.x
		cells[i + 1] = cell.y
		cells[i + 2] = rock.cells[cell]
		i += 3

	var data := {
		"id": rock.field_id,
		"cells": cells,
		"revealed": _pack(rock.revealed_ore),
		"heat": _pack(rock.heat_cells),
		"scanned": _pack(rock.scanned_cells),
		"found_ore": rock.scan_found_ore,
		"was_cut": rock.was_cut,
		"ore_type": rock.ore_type,
		"look_seed": rock.look_seed,
		"transform": space.global_transform.affine_inverse() * rock.global_transform,
		"velocity": Vector2(motion.x, motion.y),
		"spin": motion.z,
	}

	if rock.salvage != null:
		data["wreck"] = rock.salvage.to_dict()
		data["live"] = rock.is_live

	return data


# A rock out of saved data, not in the tree yet. Its transform is in the frame it was saved in:
# add it to that node. Null if the data has no cells.
static func rock_from_dict(scene: PackedScene, data: Dictionary) -> Asteroid:
	var cells: PackedInt32Array = data.get("cells", PackedInt32Array())

	if cells.is_empty():
		return null

	var rock := scene.instantiate() as Asteroid
	rock.field_id = data.get("id", -1)
	rock.ore_type = data.get("ore_type", rock.ore_type)
	rock.look_seed = data.get("look_seed", 0)
	rock.was_cut = data.get("was_cut", true)
	rock.scan_found_ore = data.get("found_ore", false)

	for i in range(0, cells.size(), 3):
		rock.cells[Vector2i(cells[i], cells[i + 1])] = cells[i + 2]

	_unpack(data.get("revealed", PackedInt32Array()), rock.revealed_ore)
	_unpack(data.get("heat", PackedInt32Array()), rock.heat_cells)
	_unpack(data.get("scanned", PackedInt32Array()), rock.scanned_cells)
	rock.transform = data.get("transform", Transform2D.IDENTITY)
	rock.linear_velocity = data.get("velocity", Vector2.ZERO)
	rock.angular_velocity = data.get("spin", 0.0)

	if data.has("wreck"):
		rock.salvage = WreckSalvage.from_dict(data["wreck"])
		rock.is_live = data.get("live", false) and rock.salvage != null

		if rock.is_live:
			rock.salvage.add_lights(rock)

	return rock


# A set of cells (x, y, x, y...).
static func _pack(cell_set: Dictionary[Vector2i, bool]) -> PackedInt32Array:
	var packed := PackedInt32Array()
	packed.resize(cell_set.size() * 2)
	var i := 0

	for cell in cell_set:
		packed[i] = cell.x
		packed[i + 1] = cell.y
		i += 2

	return packed


static func _unpack(packed: PackedInt32Array, into: Dictionary[Vector2i, bool]) -> void:
	for i in range(0, packed.size(), 2):
		into[Vector2i(packed[i], packed[i + 1])] = true
