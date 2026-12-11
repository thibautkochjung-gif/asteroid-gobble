extends Control

# Dev tool: shows the mechanic panel with a few salvaged spares, room equipment and locker modules
# (put in GameState for the capture, taken out after, never saved), saves mechanic_capture_*.png and quits.


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	var spares_before := GameState.spares.duplicate(true)
	var equipment_before := GameState.room_equipment.duplicate(true)
	var locker_before := GameState.salvaged.duplicate(true)
	var conditions_before := GameState.loadout.conditions.duplicate(true)
	GameState._add_spare(ModuleCatalog.Kind.HARDPOINT, HardpointWeapon.Type.DRILL, 0.56)
	GameState._add_spare(ModuleCatalog.Kind.SOFT_POINT, SoftPoint.Type.FLARE_RACK, 0.76)
	GameState._add_spare(ModuleCatalog.Kind.COMPUTER, ComputerModule.Type.TRIM, 0.33)
	GameState.add_equipment(Room.Type.ORE_BIN, 66, 0.47)
	GameState.salvaged.append({ "name": "Vector main engine", "hull": "The Bucket", "kind": ModuleCatalog.Kind.MAIN_THRUSTER, "type": ThrusterModel.Type.VECTOR, "condition": 0.33, "complete": true, "value": 6300.0, "parts": {} })
	GameState.salvaged.append({ "name": "Fuel tank", "hull": "The Bucket", "kind": ModuleCatalog.Kind.ROOM, "type": Room.Type.FUEL_TANK, "condition": 0.4, "complete": false, "value": 0.0, "parts": { CellMaterials.Id.ELECTRONICS: 2.0, CellMaterials.Id.IRON: 3.0 } })
	GameState.loadout.set_condition(ModuleCatalog.Kind.HARDPOINT, 0, 0.42)

	var panel := MechanicPanel.new()
	add_child(panel)

	for _i in 20:
		await get_tree().process_frame

	await _save("mechanic_capture_fitting")
	panel._on_view_pressed(true)

	for _i in 10:
		await get_tree().process_frame

	await _save("mechanic_capture_disassembly")
	GameState.spares = spares_before
	GameState.room_equipment = equipment_before
	GameState.salvaged = locker_before
	GameState.loadout.conditions = conditions_before
	get_tree().quit()


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)
