extends Node2D

# Dev tool: wreck salvage, no input needed. Logs to wreck_test.log, saves wreck_test_*.png, then quits.
# 1. A lit Commuter wreck next to a Bucket: cells, salvage, value whole.
# 2. Laser-style cut around a part (free) and through it (costs value).
# 3. Drill-style tear-out: most salvage wrecked.
# 4. Plasma cells on a live wreck: pops happen, the ship is pushed, never destroyed.
# 5. Smelting for parts, the parting beam's take, and a save round trip.

const SHIP: PackedScene = preload("res://Ship/Hulls/bucket.tscn")

var _log_lines := PackedStringArray()
var _ship: RigidBody2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_ship = SHIP.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * 1.2
	camera.position = Vector2(260, 0)
	add_child(camera)
	camera.make_current()

	for _i in 5:
		await get_tree().physics_frame

	# --- 1. Whole
	var made := WreckSalvage.create(&"commuter", 42, WreckSalvage.Condition.LIT, 1.0)
	var salvage: WreckSalvage = made.salvage
	var wreck := salvage.make_body(made.cells)
	wreck.position = Vector2(420, 0)
	add_child(wreck)
	salvage.add_lights(wreck)
	var value := {}
	salvage.add_value(wreck, value, 0.1)
	_write("1. commuter lit: %d cells, %d salvage, %d parts, worth whole %d cr" % [wreck.cells.size(), WreckSalvage.count_salvage(wreck), salvage.template.get_part_count(), _credits(value)])

	for kind in 4:
		var count := 0

		for part in salvage.template.get_part_count():
			if salvage.template.part_kinds[part] == kind:
				count += 1

		_write("   parts of kind %d: %d" % [kind, count])

	for _i in 10:
		await get_tree().physics_frame

	await _save("wreck_test_whole")

	# --- 2. Cuts
	var room := _find_part(salvage, wreck, WreckTemplate.PartKind.ROOM)
	var room_cells := _part_cells(salvage, wreck, room)
	var before: float = salvage.get_part_factors(wreck).get(room, 1.0)
	var half: Array[Vector2i] = room_cells.slice(0, room_cells.size() / 2)

	for cell in half:
		wreck.remove_cell(cell)

	var after: float = salvage.get_part_factors(wreck).get(room, 1.0)
	_write("2. cut through half of %s: factor %.2f -> %.2f (expected %.2f)" % [salvage.template.part_names[room], before, after, pow(WreckSalvage.GRIND_KEEP, 0.5)])

	# --- 3. Tear-out
	var thruster := _find_part(salvage, wreck, WreckTemplate.PartKind.THRUSTER)
	var torn := _part_cells(salvage, wreck, thruster)
	var salvage_before := 0

	for cell in torn:
		if CellMaterials.is_salvage(wreck.cells[cell]):
			salvage_before += 1

	wreck.is_live = false
	var chunk := wreck.detach_cells(torn, Vector2.ZERO, true)
	wreck.is_live = true
	var salvage_after := WreckSalvage.count_salvage(chunk) if chunk != null else -1
	_write("3. drill tore out %s: %d salvage cells -> %d survived (expect ~%d %%)" % [salvage.template.part_names[thruster], salvage_before, salvage_after, roundi(WreckSalvage.GRIND_KEEP * 100.0)])

	# --- 4. Plasma
	var damage := _ship.get_node("ShipDamage") as ShipDamage
	var hull_before := damage.hull
	var pops := 0
	var plasma: Array[Vector2i] = []

	for cell in wreck.cells:
		if wreck.cells[cell] == CellMaterials.Id.PLASMA_CELL:
			plasma.append(cell)

	_ship.global_position = wreck.get_cell_global_position(plasma[0]) + Vector2(-60, 0) if not plasma.is_empty() else _ship.global_position

	for cell in plasma:
		if not wreck.cells.has(cell):
			continue

		var cells_before := wreck.cells.size()
		wreck.remove_cell(cell)

		if cells_before - wreck.cells.size() > 1:
			pops += 1

	_write("4. %d plasma cells lost, %d pops, hull %.0f -> %.0f of %.0f, destroyed: %s" % [plasma.size(), pops, hull_before, damage.hull, damage.max_hull, damage.is_destroyed])

	for _i in 30:
		await get_tree().physics_frame

	await _save("wreck_test_pops")

	# --- 5. Parts, beam, save
	var parts := CellMaterials.get_parts_yield(CellMaterials.Id.NAV_CORE)
	var parts_value := 0.0

	for metal in parts:
		parts_value += parts[metal] * CellMaterials.get_material(metal).value

	_write("5. nav core %.0f cr whole, %.0f cr smelted for parts (%s), %.0f cr ground on average" % [CellMaterials.get_material(CellMaterials.Id.NAV_CORE).value, parts_value, parts, CellMaterials.get_material(CellMaterials.Id.NAV_CORE).value * WreckSalvage.GRIND_KEEP])

	var data := FieldChanges.rock_to_dict(wreck, self, Vector3.ZERO)
	var back := FieldChanges.rock_from_dict(load("res://Asteroids/asteroid.tscn"), data)
	add_child(back)
	back.position += Vector2(0, 260)
	var back_value := {}
	back.salvage.add_value(back, back_value, 0.1)
	var wreck_value := {}
	wreck.salvage.add_value(wreck, wreck_value, 0.1)
	_write("   save round trip: %d cells, live %s, worth %d cr (was %d cr)" % [back.cells.size(), back.is_live, _credits(back_value), _credits(wreck_value)])

	for _i in 10:
		await get_tree().physics_frame

	await _save("wreck_test_saved")

	var hulls := PackedStringArray()
	var rolls := RandomNumberGenerator.new()
	rolls.seed = 3

	for depth in [0.05, 0.5, 0.95]:
		var picks := {}

		for _i in 200:
			var id := WreckSalvage.pick_hull(depth, rolls)
			picks[id] = picks.get(id, 0) + 1

		hulls.append("depth %.2f: %s" % [depth, picks])

	_write("   hulls by depth: " + " | ".join(hulls))
	_flush()
	get_tree().quit()


func _find_part(salvage: WreckSalvage, wreck: Asteroid, kind: int) -> int:
	var best := -1
	var best_count := 0

	for part in salvage.template.get_part_count():
		if salvage.template.part_kinds[part] != kind:
			continue

		var count := _part_cells(salvage, wreck, part).size()

		if count > best_count:
			best = part
			best_count = count

	return best


func _part_cells(salvage: WreckSalvage, wreck: Asteroid, part: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []

	for cell in wreck.cells:
		if salvage.part_of_cell.get(cell, -1) == part:
			cells.append(cell)

	cells.sort()
	return cells


func _credits(value: Dictionary) -> int:
	var total := 0.0

	for id in value:
		total += value[id] * CellMaterials.get_material(id).value

	return roundi(total)


func _save(file_name: String) -> void:
	for _i in 3:
		await RenderingServer.frame_post_draw

	get_viewport().get_texture().get_image().save_png("res://_tools/captures/%s.png" % file_name)


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)


func _flush() -> void:
	var file := FileAccess.open("res://_tools/wreck_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
