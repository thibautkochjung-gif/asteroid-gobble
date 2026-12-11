extends Node2D

# Dev tool: the Keg next to the Bucket, in game (real scenes, frozen), saved to keg_check.png, then
# quits. Prints both ships' mass, centre of mass and fuel. Run this scene on its own.

const SHIPS: Array[String] = ["res://Ship/Hulls/bucket.tscn", "res://Ship/Hulls/keg.tscn"]


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.05, 0.07))

	var camera := Camera2D.new()
	add_child(camera)
	camera.make_current()
	camera.zoom = Vector2.ONE * 2.2

	for i in SHIPS.size():
		var ship := (load(SHIPS[i]) as PackedScene).instantiate() as RigidBody2D
		ship.freeze = true
		ship.get_node("Camera2D").free()
		ship.position = Vector2(-150.0 + i * 300.0, 0.0)
		add_child(ship)

	for _i in 10:
		await get_tree().process_frame

	for ship in get_children():
		if ship is RigidBody2D:
			var rooms := ship.get_node("Rooms") as ShipRooms
			print("KEG_CHECK %s mass=%.1f com=%s fuel=%.0f rooms=%d" % [ship.name, ship.mass, ship.center_of_mass, rooms.get_fuel_capacity() if rooms.has_method("get_fuel_capacity") else rooms.built_in_fuel_capacity, rooms.slots.size()])

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/keg_check.png")
	get_tree().quit()
