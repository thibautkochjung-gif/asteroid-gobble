extends Node2D

# Dev tool: a wreck too big for the Collier's hold drifts into the open doors. Logs what the grinder
# and the hangar do with it each second to hold_wreck_test.log, saves hold_wreck_test_*.png, then quits.

const HULL: PackedScene = preload("res://Ship/Hulls/collier.tscn")
const WRECK_ID: StringName = &"crab"

var _log_lines := PackedStringArray()
var _ship: RigidBody2D
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	var hangar: Hangar = _ship.get_node("Hangar")
	var grinder: Grinder = _ship.get_node("Grinder")

	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * 1.0
	add_child(_camera)
	_camera.make_current()

	for _i in 10:
		await get_tree().physics_frame

	hangar.is_open = true
	hangar.door_toggled.emit(true)

	for _i in 120:
		await get_tree().physics_frame

	_write("hold %s, door line %.0f" % [hangar.get_hold_rect(), hangar.door_line_x])
	var rooms: ShipRooms = _ship.get_node("Rooms")

	for room in rooms.rooms:
		_write("room: %s, takes chunks %s" % [room.get_script().get_global_name() if room else "none", room.takes_chunks() if room else false])
	var wreck := WreckSalvage.spawn(self, Vector2(520, -40), WRECK_ID, 3, 0.5)
	wreck.rotation = 0.0
	wreck.angular_velocity = 0.0
	wreck.linear_velocity = Vector2(-60, 0)
	_write("wreck %s: %d cells" % [WRECK_ID, wreck.cells.size()])

	for second in 20:
		for _i in 60:
			await get_tree().physics_frame

		_log_state(second + 1, hangar, grinder)

		if second == 10 or second == 25:
			await _save("hold_wreck_test_%d" % (second + 1))

	await _save("hold_wreck_test_end")
	var file := FileAccess.open("res://_tools/hold_wreck_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


func _log_state(second: int, hangar: Hangar, grinder: Grinder) -> void:
	var parts := PackedStringArray()

	for chunk in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := chunk as Asteroid

		if rock == null or rock.cells.is_empty():
			continue

		var flags := PackedStringArray()
		flags.append("%d cells" % rock.cells.size())
		flags.append("in hold %d" % hangar.get_cells_in_hold(rock).size())

		if hangar.is_stowed(rock):
			flags.append("stowed")

		if rock.freeze:
			flags.append("frozen")

		if hangar.is_too_big(rock):
			flags.append("too big")

		if grinder._is_stranded_salvage(rock):
			flags.append("stranded")

		if not grinder._has_cell_to_keep(rock):
			flags.append("NOTHING TO KEEP")

		if grinder.should_discard(rock):
			flags.append("discard")

		if hangar.is_ignored(rock):
			flags.append("ignored")

		for room in (_ship.get_node("Rooms") as ShipRooms).rooms:
			if room != null and room.takes_chunks():
				flags.append("%s fits %s accepts %s" % [room.get_script().get_global_name(), room.fits_chunk(rock), room.can_accept_chunk(rock)])

		if rock.has_gem_cells():
			flags.append("gems")

		flags.append("v %.1f" % rock.linear_velocity.length())
		flags.append("at %s" % _ship.to_local(rock.get_global_center()).round())
		parts.append("[" + ", ".join(flags) + "]")

	var target: Asteroid = grinder._target if is_instance_valid(grinder._target) else null
	_write("t+%d s: grinder %s, target %s | %s" % [second, grinder.get_status_text(), str(target.cells.size()) if target else "none", " ".join(parts)])


func _save(shot_name: String) -> void:
	_camera.position = _ship.position + Vector2(80, 0)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)
