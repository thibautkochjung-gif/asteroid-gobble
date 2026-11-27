extends Node

# Dev tool: flies the CDS Bulwark in the field and saves two frames, then quits.
# - cds_capture_cockpit.png: with the CDS cockpit.
# - cds_capture_clean.png: same frame, no cockpit (for mockups).
# Run this scene on its own ("Run Specific Scene"). Changes nothing in the save.

const HULL_PATH: String = "res://Ship/Hulls/bulwark.tscn"


func _ready() -> void:
	var field: Node = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(field, load(HULL_PATH))
	Cockpit.swap_in(field, &"cds")
	add_child(field)

	get_window().size = Vector2i(1600, 900)

	for _i in 240:
		await get_tree().process_frame

	_park_near_rock(field)

	for _i in 30:
		await get_tree().process_frame

	await _save("cockpit")
	var cockpit := Cockpit._find_cockpit(field)
	cockpit.visible = false

	for _i in 3:
		await get_tree().process_frame

	await _save("clean")
	get_tree().quit()


# Moves the ship next to the closest rock, away from the mothership, and stops it.
func _park_near_rock(field: Node) -> void:
	var ship := Cockpit._find_cockpit(field).ship
	var best: Node2D = null
	var best_distance := INF

	for rock in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var distance := ship.global_position.distance_to(rock.global_position)

		if distance > 900.0 and distance < best_distance:
			best = rock
			best_distance = distance

	if best == null:
		return

	ship.global_position = best.global_position + Vector2(-260, 120)
	ship.linear_velocity = Vector2.ZERO
	ship.angular_velocity = 0.0
	ship.rotation = -PI / 2.0 # Nose up the screen


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("res://_tools/cds_capture_%s.png" % shot_name)
