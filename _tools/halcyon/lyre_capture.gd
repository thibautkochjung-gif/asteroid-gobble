extends Node

# Dev tool: renders the three Lyre hull proposals, then quits. Changes nothing in the game.
# - captures/lyre_<name>_close.png: each hull alone, close up, on the field's dark blue.
# - captures/lyre_<name>_field.png: each hull in the real field beside a rock with ore, its drones
#   at work (A: a straight cut, B: a lasso around the ore, C: a straight cut and fetchers hauling).
# Run this scene on its own.

const OUT: String = "res://_tools/halcyon/captures/"
const MOCKUP := preload("res://_tools/halcyon/lyre_hull_mockup.gd")
const FX := preload("res://_tools/halcyon/lyre_field_fx.gd")
const NAMES: Array[String] = ["a_lyre", "b_bezel", "c_orchid"]
const CENTERS: Array[Vector2] = [Vector2(-8, -6), Vector2(-6, -38), Vector2(-8, 22)] # Middle of each hull's drawing
const CLOSE_ZOOM: float = 2.6
const FIELD_ZOOM: float = 1.6


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	get_window().size = Vector2i(1600, 900)

	await _capture_close_ups()
	await _capture_field()
	get_tree().quit()


func _capture_close_ups() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	var stage := Node2D.new()
	add_child(stage)
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * CLOSE_ZOOM
	stage.add_child(camera)
	camera.make_current()

	for i in NAMES.size():
		var hull: Node2D = MOCKUP.new()
		hull.set("variant", i)
		hull.position = -CENTERS[i]
		stage.add_child(hull)
		await _save("lyre_%s_close" % NAMES[i])
		hull.queue_free()

	stage.queue_free()
	await get_tree().process_frame


func _capture_field() -> void:
	var field: Node2D = load(GameState.FIELD_SCENE).instantiate()
	add_child(field)

	for _i in 200:
		await get_tree().process_frame

	var ship := field.get_node("Player") as RigidBody2D
	ship.freeze = true
	ship.visible = false
	(field.get_node("HUD") as CanvasLayer).visible = false

	var rock := _find_rock(ship)

	if rock == null:
		push_error("LyreCapture: no rock with ore near the ship")
		return

	rock.freeze = true
	var ore := _get_ore_cells(rock)
	rock.reveal_ore_cells(ore)

	var center := rock.get_global_center()
	var radius := rock.get_bound_radius()
	var toward_ship := Vector2(-1.0, 0.3).normalized()
	var ship_at := center + toward_ship * (radius + 190.0)

	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * FIELD_ZOOM
	field.add_child(camera)
	camera.global_position = (center + ship_at) * 0.5
	camera.make_current()

	for i in NAMES.size():
		var hull: Node2D = MOCKUP.new()
		hull.set("variant", i)
		hull.set("drones_out", true)
		hull.global_position = ship_at
		hull.rotation = (center - ship_at).angle()
		field.add_child(hull)

		var fx: Node2D = FX.new()
		field.add_child(fx)
		var mouth := ship_at + (center - ship_at).normalized() * 150.0

		match i:
			0:
				fx.set("beam", _straight_cut(rock, center, toward_ship, 0.3 * radius))
				fx.set("progress", 0.6)
			1:
				fx.set("beam", _lasso(rock, ore, center))
				fx.set("progress", 0.7)
			2:
				fx.set("beam", _straight_cut(rock, center, toward_ship.rotated(0.5), -0.1 * radius))
				fx.set("progress", 0.35)
				var fetchers: Array[Dictionary] = [
					{ "at": mouth.lerp(center, 0.25) + Vector2(0, -40), "chunk": true },
					{ "at": mouth.lerp(center, 0.6) + Vector2(10, 50), "chunk": false },
				]
				fx.set("fetchers", fetchers)

		await _save("lyre_%s_field" % NAMES[i])
		hull.queue_free()
		fx.queue_free()
		await get_tree().process_frame


# A medium rock with ore, near the ship, so the shot frames the hull and the rock together.
func _find_rock(ship: Node2D) -> Asteroid:
	var best: Asteroid = null
	var best_score := 0.0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or not rock.has_ore_cells():
			continue

		var radius := rock.get_bound_radius()
		var distance := ship.global_position.distance_to(rock.global_position)

		if radius < 110.0 or radius > 230.0 or distance > 2500.0:
			continue

		var score := rock.get_ore_cell_count() / (1.0 + distance / 1500.0)

		if score > best_score:
			best = rock
			best_score = score

	return best


func _get_ore_cells(rock: Asteroid) -> Array[Vector2i]:
	var out: Array[Vector2i] = []

	for cell in rock.cells:
		if rock.cells[cell] == rock.ore_type:
			out.append(cell)

	return out


# Across the rock, square to the ship's line, shifted by offset (px): the drones stand just off
# the surface at both ends.
func _straight_cut(rock: Asteroid, center: Vector2, toward_ship: Vector2, offset: float) -> PackedVector2Array:
	var across := toward_ship.orthogonal()
	var middle := center + toward_ship * offset
	var one_end := _get_surface(rock, middle, across)
	var other_end := _get_surface(rock, middle, -across)
	return PackedVector2Array([one_end + across * 16.0, other_end - across * 16.0])


# The last rock point going from `from` along direction (stops after 40 px of open space).
func _get_surface(rock: Asteroid, from: Vector2, direction: Vector2) -> Vector2:
	var point := from
	var last_inside := from

	for _i in 600:
		point += direction * 2.0

		if _is_rock_at(rock, point):
			last_inside = point
		elif point.distance_to(last_inside) > 40.0:
			break

	return last_inside


func _is_rock_at(rock: Asteroid, point: Vector2) -> bool:
	var local := rock.to_local(point) / rock.cell_size
	return rock.cells.has(Vector2i(floori(local.x), floori(local.y)))


# Around the densest ore cluster, open toward space: both ends stand off the surface.
func _lasso(rock: Asteroid, ore: Array[Vector2i], center: Vector2) -> PackedVector2Array:
	# The cluster nearest the surface: crowded ore cells, the farthest from the centre wins
	var best := ore[0]
	var best_score := -INF

	for cell in ore:
		var count := 0

		for other in ore:
			if cell.distance_squared_to(other) < 64:
				count += 1

		var score := count * 4.0 + rock.get_cell_global_position(cell).distance_to(center)

		if count >= 6 and score > best_score:
			best = cell
			best_score = score

	var cluster := PackedVector2Array()

	for cell in ore:
		if cell.distance_squared_to(best) < 100:
			cluster.append(rock.get_cell_global_position(cell))

	var middle := Vector2.ZERO

	for point in cluster:
		middle += point

	middle /= cluster.size()
	var reach := 0.0

	for point in cluster:
		reach = maxf(reach, middle.distance_to(point))

	reach += 12.0
	var outward := (middle - center).normalized()
	var gap := 0.55
	var path := PackedVector2Array()
	var start := outward.angle() + gap
	var steps := 28

	var first := middle + Vector2.RIGHT.rotated(start) * reach
	path.append(_get_surface(rock, first, outward) + outward * 16.0)

	for s in steps + 1:
		var angle := start + (TAU - gap * 2.0) * s / steps
		path.append(middle + Vector2.RIGHT.rotated(angle) * reach)

	var last := middle + Vector2.RIGHT.rotated(start + TAU - gap * 2.0) * reach
	path.append(_get_surface(rock, last, outward) + outward * 16.0)
	return path


func _save(file_name: String) -> void:
	for _i in 8:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(OUT + file_name + ".png")
