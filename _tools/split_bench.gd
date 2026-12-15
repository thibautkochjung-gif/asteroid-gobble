extends Node2D

# Dev tool: big splits on a worker thread (RockSplitJob). Run this scene on its own. Logs to
# split_bench.log, then quits. Changes nothing in the game.
# 1. Frames: the breaching lance and two demolition charges on rocks of RADII cells, through the
#    game's own code. Logs the time of the hit itself, the worst frame after it, and how many frames
#    the pieces took to part.
# 2. Same result: the same cut on two copies of a rock, one split in the frame (allow_split_job off),
#    one on the thread. Every piece must hold the same cells, band, cells bytes, counts and flags,
#    and its rectangles must cover exactly its cells.
# 3. Late cuts: cells removed while the job runs. Same comparison against the in-frame split with the
#    same cells removed right after it.

const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")
const LANCE: PackedScene = preload("res://Ship/Weapons/Lance/breaching_lance.tscn")
const CHARGE_RACK: PackedScene = preload("res://Ship/SoftPoints/charge_rack.tscn")
const RADII: Array[int] = [40, 90, 150]
const COMPARE_RADII: Array[int] = [40, 90]
const WATCH_FRAMES: int = 90

var _log_lines := PackedStringArray()
var _weapon: BreachingLance
var _rack: ChargeRack


func _ready() -> void:
	var camera := Camera2D.new()
	add_child(camera)
	camera.zoom = Vector2(0.4, 0.4)
	camera.make_current()
	await get_tree().create_timer(0.5).timeout

	_weapon = LANCE.instantiate()
	_rack = CHARGE_RACK.instantiate()

	await _time_hit_parts(150)

	for radius in RADII:
		await _time_lance(radius)
		await _time_charges(radius)

	for radius in COMPARE_RADII:
		await _compare(radius, false)

	await _compare(90, true)
	_weapon.free()
	_rack.free()
	var file := FileAccess.open("res://_tools/split_bench.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


func _log(line: String) -> void:
	print("split_bench: " + line)
	_log_lines.append(line)


# --- 1. Frames


func _time_lance(radius: int) -> void:
	var rock := await _fresh_rock(radius, true)
	var center := rock.get_cell_near(rock.get_global_center())
	var lance := LanceRound.new()
	lance.weapon = _weapon
	add_child(lance)
	lance._rng.seed = 99
	var before := _get_rocks().size()
	var t := Time.get_ticks_usec()
	lance._detonate(rock, center)
	await _watch("lance r%d (%d cells)" % [radius, rock.cells.size()], _ms(t), before)


func _time_charges(radius: int) -> void:
	var rock := await _fresh_rock(radius, true)
	var middle := rock.get_global_center()
	var reach := radius * rock.cell_size * 0.5
	var points := PackedVector2Array([middle + Vector2(-reach, 7.0), middle + Vector2(reach, -7.0)])
	var label := "charges r%d (%d cells)" % [radius, rock.cells.size()]
	seed(99)
	var before := _get_rocks().size()
	var t := Time.get_ticks_usec()

	for point in points:
		_rack._blow_crater(rock, point)

	_rack._split_rock(rock, points, { "planted": 2, "split": 0, "lone": 0, "waiting": 1, "reported": false })
	await _watch(label, _ms(t), before)


func _watch(label: String, hit_ms: float, rocks_before: int) -> void:
	var worst := 0.0
	var parted_after := 0 if _get_rocks().size() > rocks_before else -1

	for i in WATCH_FRAMES:
		var t := Time.get_ticks_usec()
		await get_tree().process_frame
		worst = maxf(worst, _ms(t))

		if parted_after == -1 and _get_rocks().size() > rocks_before:
			parted_after = i + 1

	_log("%s: hit %.1f ms, worst frame after it %.1f ms, pieces parted after %d frames, %d bodies" % [label, hit_ms, worst, parted_after, _get_rocks().size()])


# What the frame of the hit pays on a giant, part by part.
func _time_hit_parts(radius: int) -> void:
	var rock := await _fresh_rock(radius, true)
	var t := Time.get_ticks_usec()
	var cells_copy := rock.cells.duplicate()
	_log("hit parts r%d: cells.duplicate %.1f ms (%d)" % [radius, _ms(t), cells_copy.size()])
	t = Time.get_ticks_usec()
	var band_copy := rock._band.duplicate()
	_log("hit parts r%d: band.duplicate %.1f ms (%d)" % [radius, _ms(t), band_copy.size()])
	t = Time.get_ticks_usec()
	rock._look.copy_for_thread()
	_log("hit parts r%d: look copy_for_thread %.1f ms" % [radius, _ms(t)])
	var cut := _make_cut(rock)
	t = Time.get_ticks_usec()

	for cell in cut:
		if rock.cells.has(cell):
			rock._erase_cell(cell)

	rock.allow_split_job = false
	var starts := rock._get_split_starts()
	_log("hit parts r%d: erase cut + starts %.1f ms (%d cut, %d starts)" % [radius, _ms(t), cut.size(), starts.size()])
	rock._removed.clear()
	rock.allow_split_job = true


# --- 2 and 3. Same result


func _compare(radius: int, late_cuts: bool) -> void:
	var label := "compare r%d%s" % [radius, " with late cuts" if late_cuts else ""]
	var reference := await _split_and_describe(radius, false, late_cuts)
	var threaded := await _split_and_describe(radius, true, late_cuts)
	var mismatches := PackedStringArray()

	for key in reference:
		if not threaded.has(key):
			mismatches.append("piece %s missing" % key)
			continue

		for field in reference[key]:
			if reference[key][field] != threaded[key][field]:
				mismatches.append("piece %s: %s %s vs %s" % [key, field, reference[key][field], threaded[key][field]])

	for key in threaded:
		if not reference.has(key):
			mismatches.append("piece %s extra" % key)

	_log("%s: %d pieces in frame, %d on thread, %d mismatches" % [label, reference.size(), threaded.size(), mismatches.size()])

	for line in mismatches.slice(0, 12):
		_log("    " + line)


func _split_and_describe(radius: int, on_thread: bool, late_cuts: bool) -> Dictionary:
	var rock := await _fresh_rock(radius, on_thread)
	_mark_flags(rock)
	var cut := _make_cut(rock)
	var late: Array[Vector2i] = []

	if late_cuts:
		late = _get_late_cells(rock, cut)

	rock.split_along(cut, func(_p: Array[Asteroid], _c: Vector2, _v: Vector2, _s: float) -> void: pass)

	if late_cuts and on_thread and rock._split_job == null:
		_log("    WARNING: job already done before the late cuts")

	for cell: Vector2i in late:
		for body in _get_rocks():
			if body.cells.has(cell):
				body.remove_cell(cell)
				break

	for _i in 600:
		await get_tree().physics_frame

		if _get_rocks().all(func(r: Asteroid) -> bool: return r._split_job == null and not r._changes_pending):
			break

	for _i in 3:
		await get_tree().physics_frame

	var described := {}

	for body in _get_rocks():
		var info := _describe(body)
		described[info["key"]] = info

	return described


# Every 7th cell scanned, every 11th heat-scanned, every 13th damaged: flags must follow their cells.
func _mark_flags(rock: Asteroid) -> void:
	var listed: Array[Vector2i] = []
	listed.assign(rock.cells.keys())
	var scanned: Array[Vector2i] = []
	var heat: Array[Vector2i] = []

	for i in listed.size():
		if i % 7 == 0:
			scanned.append(listed[i])

		if i % 11 == 0:
			heat.append(listed[i])

		if i % 13 == 0:
			rock.add_damage(listed[i], 0.3)

	rock.mark_scanned(scanned)
	rock.add_heat(heat)


# Four cracks from the middle and a lance's shatter zone: many pieces, big and small. Seeded.
func _make_cut(rock: Asteroid) -> Array[Vector2i]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var center := rock.get_cell_near(rock.get_global_center())
	var cut: Array[Vector2i] = []

	for i in 4:
		cut.append_array(RockFracture.trace(rock, center, Vector2.from_angle(0.3 + TAU * i / 4.0), rng, 3.0, 0.25))

	var lance := LanceRound.new()
	lance.weapon = _weapon
	lance._rng.seed = 7
	var zone := lance._get_shatter_zone(rock, center, _weapon.shatter_radius / rock.cell_size)
	cut.append_array(lance._get_shatter_cuts(rock, zone))
	lance.free()
	return cut


# A full column of cells a third of the way out: it cuts through whatever piece it crosses.
func _get_late_cells(rock: Asteroid, cut: Array[Vector2i]) -> Array[Vector2i]:
	var column := rock.get_cell_near(rock.get_global_center()).x + roundi(rock.radius_in_cells / 3.0)
	var late: Array[Vector2i] = []

	for cell in rock.cells:
		if cell.x == column and not cut.has(cell):
			late.append(cell)

	return late


func _describe(body: Asteroid) -> Dictionary:
	var listed: Array[Vector2i] = []
	listed.assign(body.cells.keys())
	listed.sort()
	var materials := PackedInt32Array()

	for cell in listed:
		materials.append(body.cells[cell])

	var band: Array[Vector2i] = []
	band.assign(body._band.keys())
	band.sort()
	var cover := 0
	var stray := 0

	for rect in body._rects:
		cover += rect.get_area()

		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				if not body.cells.has(Vector2i(x, y)):
					stray += 1

	return {
		"key": str(listed[0]),
		"cells": "%d %d" % [listed.size(), (str(listed) + str(materials)).hash()],
		"band": "%d %d" % [band.size(), str(band).hash()],
		"bytes": body._look.get_cells_data().hex_encode().hash(),
		"rects cover": "%d of %d, %d outside" % [cover, listed.size(), stray],
		"counts": [body._ore_count, body._stray_ore_count, body._ice_count, body._gem_count, body._gas_count, body._cell_sum],
		"flags": [body.revealed_ore.size(), body.glowing_gems.size(), body.heat_cells.size(), body.scanned_cells.size(), body.damage.size(), body.gas_left.size(), body.gas_fizz.size()],
		"finds": [body.scan_found_ore, body.scan_found_gas],
		"mass": body.mass,
	}


# --- Helpers


func _fresh_rock(radius: int, on_thread: bool) -> Asteroid:
	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		node.free()

	var rock: Asteroid = ASTEROID.instantiate()
	rock.generation_seed = 4000 + radius
	rock.radius_in_cells = radius
	rock.allow_split_job = on_thread
	add_child(rock)

	for _i in 10:
		await get_tree().physics_frame

	rock.linear_velocity = Vector2.ZERO
	rock.angular_velocity = 0.0
	return rock


func _get_rocks() -> Array[Asteroid]:
	var rocks: Array[Asteroid] = []

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		if not node.is_queued_for_deletion():
			rocks.append(node as Asteroid)

	return rocks


func _ms(since_usec: int) -> float:
	return (Time.get_ticks_usec() - since_usec) / 1000.0
