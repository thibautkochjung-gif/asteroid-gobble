extends Node2D

# Dev tool: checks the Halcyon Curator outside the game, logs to curator_test.log, saves
# captures/curator_test_*.png, then quits. Changes no save.
# 1. The ship alone: rooms (the two vitrines), soft points (the core reader), mass.
# 2. A wreck beside it: the core reader finds its core and reads it in place (key hold simulated).
# 3. A second wreck put straight into the port vitrine: its core is read as it comes in.

const HULL: PackedScene = preload("res://Ship/Hulls/curator.tscn")
const WRECK_ID: StringName = &"bucket"

var _log_lines := PackedStringArray()
var _ship: RigidBody2D
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_ship = HULL.instantiate()
	_ship.freeze = true
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false

	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * 2.4
	_camera.position = Vector2(-20, -10)
	add_child(_camera)
	_camera.make_current()

	for _i in 20:
		await get_tree().physics_frame

	var rooms: ShipRooms = _ship.get_node("Rooms")

	for room in rooms.rooms:
		if room == null:
			_write("room: none")
			continue

		var text := "room: %s, size %s, vitrine %s" % [room.get_script().get_global_name(), room.size, room.is_vitrine]

		if room is SpecimenRoom:
			text += ", %d cells" % (room as SpecimenRoom).get_capacity_cells()

		_write(text)

	var soft_points: ShipSoftPoints = _ship.get_node("SoftPoints")

	for module in soft_points.modules:
		_write("soft point: %s" % (module.get_type_name() if module != null else "empty"))

	var mass: ShipMass = _ship.get_node("ShipMass")
	_write("mass %.1f, centre %s" % [_ship.mass, _ship.center_of_mass])
	var leads_before := GameState.prospecting.owned.size()
	await _save("curator_test_ship")

	# 2. Core read in place
	var reader := soft_points.modules[2] as CoreReader
	var wreck := WreckSalvage.spawn(self, Vector2(40, 170), WRECK_ID, 11, 0.4)
	wreck.freeze = true
	wreck.rotation = 0.0
	wreck.linear_velocity = Vector2.ZERO
	wreck.angular_velocity = 0.0

	for _i in 10:
		await get_tree().physics_frame

	_write("wreck: %d cells, holds core %s, core at %s, %.0f px from the pivot (reach %.0f)" % [wreck.cells.size(), DataCore.holds_core(wreck), DataCore.get_core_point(wreck), reader._get_core_distance(wreck), reader.get_reach()])
	reader._find_target()
	_write("reader target found: %s, hold action %s" % [reader._target != null, reader.has_hold_action()])
	reader._on_hold_started()
	_camera.zoom = Vector2.ONE * 1.6
	_camera.position = Vector2(0, 60)

	for i in 300:
		reader._on_holding(1.0 / 60.0)
		await get_tree().process_frame

		if i == 120:
			await _save("curator_test_reading")

		if not reader._reading:
			break

	_write("after reading: core read %s, leads %d -> %d" % [wreck.salvage.core_read, leads_before, GameState.prospecting.owned.size()])

	if GameState.prospecting.owned.size() > leads_before:
		var lead: ProspectorLead = GameState.prospecting.owned.back()
		_write("lead: %s, %d km deep, from %s, expires after run %d (now %d), name '%s'" % [lead.get_title(), roundi(lead.get_depth()), lead.core_source, lead.expires_after_run, GameState.run_count, GameState.prospecting.get_name(lead)])
		_write("note: %s" % GameState.prospecting.get_note(lead))

	reader._find_target()
	_write("second look, target: %s" % (reader._target != null))
	wreck.queue_free()

	# 3. Into the port vitrine
	var vitrine := rooms.rooms[3] as SpecimenRoom
	var whole := WreckSalvage.spawn(self, Vector2(300, 0), WRECK_ID, 23, 0.4)

	for _i in 5:
		await get_tree().physics_frame

	_write("second wreck: %d cells, fits whole %s" % [whole.cells.size(), vitrine.fits_chunk(whole)])
	# A cut-out section: the cockpit and the cells around it, as the laser would leave it
	var core_cells := DataCore.get_core_cells(whole)
	var piece_cells: Dictionary[Vector2i, int] = {}

	for cell in whole.cells:
		for core_cell in core_cells:
			if cell.distance_squared_to(core_cell) <= 9:
				piece_cells[cell] = whole.cells[cell]
				break

	var second := whole.salvage.make_body(piece_cells)
	second.position = Vector2(300, 0)
	add_child(second)
	whole.queue_free()

	for _i in 5:
		await get_tree().physics_frame

	_write("cockpit section: %d cells, fits %s, can accept %s, holds core %s" % [second.cells.size(), vitrine.fits_chunk(second), vitrine.can_accept_chunk(second), DataCore.holds_core(second)])
	vitrine.message.connect(func(text: String) -> void: _write("vitrine says: " + text))
	var taken := vitrine.receive_chunk(second)
	_write("received: %s, leads now %d" % [taken, GameState.prospecting.owned.size()])
	_camera.zoom = Vector2.ONE * 2.4
	_camera.position = Vector2(-20, -10)

	for _i in 900:
		await get_tree().physics_frame

	await _save("curator_test_vitrine")
	var file := FileAccess.open("res://_tools/halcyon/curator_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


func _write(text: String) -> void:
	print(text)
	_log_lines.append(text)


func _save(file_name: String) -> void:
	for _i in 4:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/halcyon/captures/%s.png" % file_name)
