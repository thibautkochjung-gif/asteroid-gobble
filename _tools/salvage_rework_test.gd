extends Node2D

# Dev tool: the salvage rework (dec. 2026). A Commuter with an appraisal scanner and a Parting beam
# faces a lit Bucket wreck. Logs what the modules are, appraises the wreck, holds the beam on it,
# then checks what the freed pieces would bring home and the station's spares and disassembly
# numbers (without saving anything). Writes salvage_rework_test.log, saves pngs, then quits.

const HULL_ID: StringName = &"commuter"
const WRECK_HULL: StringName = &"bucket"

var _log_lines := PackedStringArray()
var _camera: Camera2D
var _ship: RigidBody2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	var loadout := GameState.make_ship(HULL_ID, true)
	loadout.hardpoints[0] = HardpointWeapon.Type.PARTING_BEAM
	loadout.hardpoints[1] = HardpointWeapon.Type.APPRAISAL_SCANNER
	loadout.set_condition(ModuleCatalog.Kind.HARDPOINT, 1, 0.5)
	_ship = GameState.ECONOMY.get_hull(HULL_ID).get_scene().instantiate()
	loadout.apply(_ship)
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	_ship.freeze = true
	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * 1.2
	add_child(_camera)
	_camera.make_current()

	for _i in 5:
		await get_tree().physics_frame

	var hardpoints: ShipHardpoints = _ship.get_node("Hardpoints")
	var beam := hardpoints.get_weapon(0) as PartingBeam
	var appraiser := hardpoints.get_weapon(1) as AppraisalScanner
	_write("beam %s, appraiser %s (performance %.2f)" % [beam != null, appraiser != null, appraiser.get_performance() if appraiser != null else -1.0])
	beam.aim_arc_degrees = 0.0
	appraiser.aim_arc_degrees = 0.0
	beam.message.connect(func(text: String) -> void: _write("  beam: " + text))
	appraiser.message.connect(func(text: String) -> void: _write("  appraiser: " + text))

	var at := beam.muzzle.global_position + Vector2(150.0, 0.0)
	var wreck := WreckSalvage.spawn(self, at, WRECK_HULL, 5, 0.5)
	wreck.rotation = 0.0
	wreck.angular_velocity = 0.0
	wreck.linear_velocity = Vector2.ZERO
	wreck.global_position += at - wreck.get_global_center()
	_write("wreck %s, %s, %d cells" % [wreck.salvage.get_hull_name(), wreck.salvage.get_condition_name(), wreck.cells.size()])

	for module in wreck.salvage.list_modules(wreck, 0.1):
		_write("  module %s kind %d type %d: %d%%, whole %s, units %d, value %.0f, quote %d" % [module.name, module.kind, module.type, roundi(module.condition * 100.0), module.complete, module.units, module.value, GameState.get_salvaged_module_quote(module)])

	for _i in 10:
		await get_tree().physics_frame

	var beam_spot := wreck.global_position
	wreck.global_position += appraiser.muzzle.global_position + Vector2(200.0, 0.0) - wreck.get_global_center() # In front of the appraiser for now
	Input.action_press(appraiser.fire_action)

	for i in 150:
		await get_tree().physics_frame

		if i % 50 == 0:
			_write("  scanning %s, progress %s, muzzle %s, forward %s, wreck at %s" % [appraiser.is_scanning, appraiser._progress.values(), appraiser.muzzle.global_position, appraiser.get_forward(), wreck.get_global_center()])

	Input.action_release(appraiser.fire_action)
	_write("appraised: %s, in group: %s" % [wreck.salvage.appraised, wreck.is_in_group(Asteroid.APPRAISED_GROUP)])
	await _save("salvage_rework_test_appraised")
	wreck.global_position = beam_spot

	Input.action_press(beam.fire_action)

	for second in 12:
		for _i in 60:
			await get_tree().physics_frame

		if second == 3:
			await _save("salvage_rework_test_beam")

	Input.action_release(beam.fire_action)
	await _save("salvage_rework_test_end")

	var modules: Array[Dictionary] = []
	var pieces := 0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or rock.salvage == null:
			continue

		pieces += 1
		var extracted := rock.salvage.extract_modules(rock, 0.1)
		_write("piece: %d cells, whole module %s, %d modules, rest %s" % [rock.cells.size(), WreckSalvage.holds_whole_module(rock), extracted.modules.size(), extracted.rest])
		modules.append_array(extracted.modules)

	_write("%d pieces" % pieces)
	_check_station(modules)
	var file := FileAccess.open("res://_tools/salvage_rework_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


# What the station would do with them, then everything put back as it was.
func _check_station(modules: Array[Dictionary]) -> void:
	var spares_before := GameState.spares.duplicate(true)
	var equipment_before := GameState.room_equipment.duplicate(true)
	var locker_before := GameState.salvaged.duplicate(true)
	GameState._receive_salvaged_modules(modules)

	for module in modules:
		_write("  %s -> %s" % [module.name, module.get("went", "?")])

	_write("spares %s" % GameState.spares)
	_write("equipment %s" % GameState.room_equipment)

	for entry in GameState.salvaged:
		_write("locker: %s quote %d, disassembly %s" % [entry.name, GameState.get_locker_quote(entry), GameState.get_locker_disassembly(entry)])

	for type in GameState.room_equipment:
		_write("equipment %d: sell %d, disassembly quote %d" % [type, GameState.get_equipment_sell_price(type), GameState.get_parts_quote(GameState.get_equipment_disassembly(type))])

	_write("room units slot 0: %d, fit cost ore bin: %d" % [GameState.get_room_units(0), GameState.get_fit_cost(ModuleCatalog.Kind.ROOM, 0, Room.Type.ORE_BIN)])
	_write("drill spare disassembly at 50%%: %s" % GameState.get_spare_disassembly(ModuleCatalog.Kind.HARDPOINT, HardpointWeapon.Type.DRILL, 0.5))
	_write("module repair cost now: %d" % GameState.get_module_repair_cost())
	GameState.spares = spares_before
	GameState.room_equipment = equipment_before
	GameState.salvaged = locker_before


func _save(shot_name: String) -> void:
	_camera.position = _ship.position + Vector2(140.0, 0.0)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)
