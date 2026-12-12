extends Node2D

# Dev tool: times the making of one-cell chunks (what the discombobulator does up to 32 times a
# pulse), phase by phase. Run this scene on its own (F6). Prints, then quits.

const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")
const COUNT: int = 200


func _ready() -> void:
	var camera := Camera2D.new()
	add_child(camera)
	await get_tree().create_timer(1.0).timeout # Lets the log capture attach first

	var rock: Asteroid = ASTEROID.instantiate()
	rock.generation_seed = 1234
	rock.radius_in_cells = 40
	add_child(rock)
	await get_tree().physics_frame
	print("chunk_bench: rock of %d cells" % rock.cells.size())

	var cell_list: Array[Vector2i] = []
	cell_list.assign(rock.cells.keys())
	var usec: Dictionary[String, int] = {}
	var t := 0

	for i in COUNT:
		var cell: Vector2i = cell_list[i * 7 % cell_list.size()]

		t = Time.get_ticks_usec()
		var scene: PackedScene = load(rock.scene_file_path)
		usec["load"] = usec.get("load", 0) + Time.get_ticks_usec() - t

		t = Time.get_ticks_usec()
		var chunk: Asteroid = scene.instantiate()
		usec["instantiate"] = usec.get("instantiate", 0) + Time.get_ticks_usec() - t

		t = Time.get_ticks_usec()
		var look := AsteroidLook.new([cell], rock.look_seed)
		usec["look_new"] = usec.get("look_new", 0) + Time.get_ticks_usec() - t

		t = Time.get_ticks_usec()
		look.copy_from(rock._look)
		usec["look_copy"] = usec.get("look_copy", 0) + Time.get_ticks_usec() - t

		var materials: Dictionary[Vector2i, int] = { cell: rock.cells[cell] }
		t = Time.get_ticks_usec()
		var band := AsteroidBlueprint.find_band(materials, rock.visible_depth)
		look.fill_cells(materials, band)
		usec["band_fill"] = usec.get("band_fill", 0) + Time.get_ticks_usec() - t

		t = Time.get_ticks_usec()
		look.create_gpu_resources()
		look.set_shades(rock.outline_color, rock.core_shade, rock.edge_shade)
		look.set_draw_rect(look.get_draw_rect(4.0))
		usec["gpu"] = usec.get("gpu", 0) + Time.get_ticks_usec() - t

		t = Time.get_ticks_usec()
		Asteroid.merge_cells([cell])
		usec["merge"] = usec.get("merge", 0) + Time.get_ticks_usec() - t

		# The real thing: a chunk added to the tree, its _ready() doing all of the above
		chunk.cell_size = rock.cell_size
		chunk.look_seed = rock.look_seed
		chunk.inherited_look = rock._look
		chunk.cells[cell] = rock.cells[cell]
		chunk.position = Vector2(2000 + i * 20, 0)
		t = Time.get_ticks_usec()
		add_child(chunk)
		usec["add_child"] = usec.get("add_child", 0) + Time.get_ticks_usec() - t

	for step in usec:
		print("chunk_bench: %-12s %6.1f us per chunk" % [step, usec[step] / float(COUNT)])

	# Whole detach, as the discombobulator does it, on surface cells
	var surface: Array[Vector2i] = []

	for cell in rock.cells:
		for step in Asteroid.NEIGHBOURS:
			if not rock.cells.has(cell + step):
				surface.append(cell)
				break

	t = Time.get_ticks_usec()
	var n := mini(64, surface.size())

	for i in n:
		rock.detach_cells([surface[i]], Vector2.ZERO, true)

	print("chunk_bench: detach_cells %6.1f us per cell (%d cells)" % [(Time.get_ticks_usec() - t) / float(n), n])
	t = Time.get_ticks_usec()
	rock._apply_cell_changes()
	print("chunk_bench: apply after %d detaches %6.1f us" % [n, Time.get_ticks_usec() - t])
	_bench_find_near()
	_bench_gpu(rock)
	_check_find_near()
	_check_cone(rock)
	_check_shared_textures()
	_check_merge()
	_bench_apply()
	get_tree().quit()


# find_near() against the plain may_be_near() loop it replaced: same rocks, same order.
func _check_find_near() -> void:
	var mismatches := 0

	for i in 500:
		var point := Vector2(randf_range(-600, 900), randf_range(-400, 400))
		var distance := randf_range(0.0, 300.0)
		var expected: Array[Asteroid] = []

		for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
			var asteroid := node as Asteroid

			if asteroid != null and asteroid.may_be_near(point, distance):
				expected.append(asteroid)

		if Asteroid.find_near(get_tree(), point, distance) != expected:
			mismatches += 1

	print("chunk_bench: CHECK find_near: %d mismatches in 500 queries" % mismatches)


# The discombobulator's cone search against the old one (copied below), on a turned rock, from many
# places and angles: the same cells with the same distances.
func _check_cone(rock: Asteroid) -> void:
	var disco := Discombobulator.new() # Not in the tree: only its exports and the search are used
	rock.rotation = 0.7
	rock.position = Vector2(-50, 30)
	var half := deg_to_rad(disco.cone_degrees) * 0.5
	var mismatches := 0
	var total := 0
	var old_usec := 0
	var new_usec := 0

	for i in 300:
		var angle := randf() * TAU
		var from := rock.get_global_center() + Vector2.from_angle(angle) * randf_range(20.0, 260.0)
		var forward := Vector2.from_angle(angle + PI + randf_range(-0.6, 0.6))
		var old_hits: Array[Dictionary] = []
		var new_hits: Array[Dictionary] = []
		var t := Time.get_ticks_usec()
		_old_collect(disco, rock, from, forward, half, old_hits)
		old_usec += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		disco._collect_surface_cells(rock, from, forward, half, new_hits)
		new_usec += Time.get_ticks_usec() - t
		total += old_hits.size()

		if old_hits != new_hits:
			mismatches += 1

	print("chunk_bench: CHECK cone: %d mismatches in 300 pulses (%d cells found), old %5.0f us, new %5.0f us per rock" % [mismatches, total, old_usec / 300.0, new_usec / 300.0])
	disco.free()


func _old_collect(disco: Discombobulator, rock: Asteroid, from: Vector2, forward: Vector2, half: float, hits: Array[Dictionary]) -> void:
	var max_range := disco.max_range
	var corners := [from, from + forward.rotated(-half) * max_range, from + forward.rotated(half) * max_range, from + forward * max_range]
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)

	for corner: Vector2 in corners:
		var local := rock.to_local(corner) / rock.cell_size
		low = low.min(local)
		high = high.max(local)

	for y in range(floori(low.y), ceili(high.y) + 1):
		for x in range(floori(low.x), ceili(high.x) + 1):
			var cell := Vector2i(x, y)

			if not rock.cells.has(cell) or not disco._is_on_surface(rock, cell):
				continue

			var offset := rock.get_cell_global_position(cell) - from
			var distance := offset.length()

			if distance <= max_range and absf(forward.angle_to(offset)) <= half:
				hits.append({ "rock": rock, "cell": cell, "distance": distance })


# merge_cells() against the old one (copied below): the same rectangles in the same order, on whole
# rocks and on scattered sets like the ones a cut leaves to re-merge.
func _check_merge() -> void:
	var mismatches := 0
	var old_usec := 0
	var new_usec := 0

	for i in 40:
		var rock: Asteroid = ASTEROID.instantiate()
		rock.generation_seed = 100 + i
		rock.radius_in_cells = 10 + i * 2
		var plan := rock.make_blueprint()
		plan.build()
		var cell_list: Array = plan.cells.keys()

		if i % 2 == 1: # Holes, like a cut leaves
			cell_list = cell_list.filter(func(_c: Vector2i) -> bool: return randf() > 0.1)

		var t := Time.get_ticks_usec()
		var expected := _old_merge_cells(cell_list)
		old_usec += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		var got := Asteroid.merge_cells(cell_list)
		new_usec += Time.get_ticks_usec() - t

		if got != expected:
			mismatches += 1

		rock.free()

	print("chunk_bench: CHECK merge_cells: %d mismatches in 40 rocks, old %5.0f us, new %5.0f us per rock" % [mismatches, old_usec / 40.0, new_usec / 40.0])


func _old_merge_cells(cell_list: Array) -> Array[Rect2i]:
	var keys := PackedInt64Array()

	for cell: Vector2i in cell_list:
		keys.append((cell.y + Asteroid.ROW_KEY_OFFSET) * Asteroid.ROW_KEY_STRIDE + cell.x + Asteroid.ROW_KEY_OFFSET)

	keys.sort()
	var sorted: Array[Vector2i] = []

	for key in keys:
		@warning_ignore("integer_division")
		sorted.append(Vector2i(key % Asteroid.ROW_KEY_STRIDE - Asteroid.ROW_KEY_OFFSET, key / Asteroid.ROW_KEY_STRIDE - Asteroid.ROW_KEY_OFFSET))

	var rects: Array[Rect2i] = []
	var open: Dictionary[Vector2i, int] = {}
	var next_open: Dictionary[Vector2i, int] = {}
	var row := sorted[0].y - 2
	var i := 0

	while i < sorted.size():
		var start := sorted[i]
		var width := 1

		while i + width < sorted.size() and sorted[i + width] == start + Vector2i(width, 0):
			width += 1

		i += width

		if start.y != row:
			if start.y == row + 1:
				open = next_open
			else:
				open = {}

			next_open = {}
			row = start.y

		var run_key := Vector2i(start.x, width)
		var index: int

		if open.has(run_key):
			index = open[run_key]
			open.erase(run_key)
			var grown := rects[index]
			grown.size.y += 1
			rects[index] = grown
		else:
			index = rects.size()
			rects.append(Rect2i(start.x, start.y, width, 1))

		next_open[run_key] = index

	return rects


# Crumbs share their small textures, and a crumb that changes gets its own copy: the others keep
# theirs as they were.
func _check_shared_textures() -> void:
	var a := AsteroidLook.new([Vector2i(3, 3)], 9)
	var b := AsteroidLook.new([Vector2i(8, 1)], 9)
	var materials: Dictionary[Vector2i, int] = { Vector2i(3, 3): CellMaterials.Id.IRON }
	var band: Dictionary[Vector2i, bool] = { Vector2i(3, 3): true }
	a.fill_cells(materials, band)
	b.fill_cells({ Vector2i(8, 1): CellMaterials.Id.IRON }, { Vector2i(8, 1): true })
	a.create_gpu_resources()
	b.create_gpu_resources()
	var shared: bool = a._cells_texture == b._cells_texture and a._shine_texture == b._shine_texture
	var before := b._cells_texture.get_image().get_data()
	a.patch_cells([Vector2i(3, 3)], {}, {}) # a's cell gone: a must get its own cells texture
	var b_kept: bool = b._cells_texture.get_image().get_data() == before
	var a_own: bool = a._cells_texture != b._cells_texture and a.material.get_shader_parameter("cells") == a._cells_texture
	print("chunk_bench: CHECK shared textures: shared=%s, other kept=%s, copy on write=%s" % [shared, b_kept, a_own])


func _bench_find_near() -> void:
	var tree := get_tree()
	var n := tree.get_nodes_in_group(Asteroid.GROUP).size()
	var t := Time.get_ticks_usec()

	for _i in 50:
		Asteroid.find_near(tree, Vector2(300, 0), 100.0)

	print("chunk_bench: find_near over %d rocks: %5.0f us" % [n, (Time.get_ticks_usec() - t) / 50.0])

	t = Time.get_ticks_usec()

	for _i in 50:
		tree.get_nodes_in_group(Asteroid.GROUP)

	print("chunk_bench:   get_nodes_in_group alone: %5.0f us" % [(Time.get_ticks_usec() - t) / 50.0])

	t = Time.get_ticks_usec()

	for _i in 50:
		for node in tree.get_nodes_in_group(Asteroid.GROUP):
			var asteroid := node as Asteroid

			if asteroid == null:
				continue

			asteroid.get_global_center()

	print("chunk_bench:   loop + get_global_center: %5.0f us" % [(Time.get_ticks_usec() - t) / 50.0])

	t = Time.get_ticks_usec()

	for _i in 50:
		for node in tree.get_nodes_in_group(Asteroid.GROUP):
			var asteroid := node as Asteroid

			if asteroid == null:
				continue

			var p := asteroid.global_position

	print("chunk_bench:   loop + global_position: %5.0f us" % [(Time.get_ticks_usec() - t) / 50.0])


func _bench_gpu(rock: Asteroid) -> void:
	var look := AsteroidLook.new([rock.cells.keys()[0]], rock.look_seed)
	var image := look.get_look_image()
	var t := Time.get_ticks_usec()

	for _i in 100:
		ImageTexture.create_from_image(image)

	print("chunk_bench: one 6x6 ImageTexture: %5.1f us" % [(Time.get_ticks_usec() - t) / 100.0])
	t = Time.get_ticks_usec()

	for _i in 100:
		var material := ShaderMaterial.new()
		material.shader = AsteroidLook.SHADER

	print("chunk_bench: one ShaderMaterial: %5.1f us" % [(Time.get_ticks_usec() - t) / 100.0])
	t = Time.get_ticks_usec()

	for _i in 100:
		AsteroidLook.new([Vector2i.ZERO], 5)

	print("chunk_bench: AsteroidLook.new, one cell: %5.1f us" % [(Time.get_ticks_usec() - t) / 100.0])
	t = Time.get_ticks_usec()

	for _i in 100:
		FastNoiseLite.new()

	print("chunk_bench: FastNoiseLite.new: %5.1f us" % [(Time.get_ticks_usec() - t) / 100.0])


# The rock's deferred pass after a pulse-like cut: 32 surface cells off a fresh rock, timed by part.
func _bench_apply() -> void:
	var rock: Asteroid = ASTEROID.instantiate()
	rock.generation_seed = 777
	rock.radius_in_cells = 60
	rock.position = Vector2(-3000, 0)
	add_child(rock)
	var surface: Array[Vector2i] = []

	for cell in rock.cells:
		if cell.x > 0 and absi(cell.y) < 20:
			for step in Asteroid.NEIGHBOURS:
				if not rock.cells.has(cell + step):
					surface.append(cell)
					break

	surface = surface.slice(0, 32)

	for cell in surface:
		rock.detach_cells([cell], Vector2.ZERO, true)

	var t := Time.get_ticks_usec()
	var parts := rock._find_broken_off_parts()
	print("chunk_bench: rock of %d cells, %d cut: find_broken_off_parts %5.0f us (%d parts)" % [rock.cells.size(), surface.size(), Time.get_ticks_usec() - t, parts.size()])
	t = Time.get_ticks_usec()
	var banded := rock._grow_band()
	print("chunk_bench:   grow_band %5.0f us" % [Time.get_ticks_usec() - t])
	t = Time.get_ticks_usec()
	rock._look.patch_cells(rock._removed + banded, rock.cells, rock._band)
	print("chunk_bench:   patch_cells %5.0f us" % [Time.get_ticks_usec() - t])
	t = Time.get_ticks_usec()
	var removed_by_row: Dictionary[int, Array] = {}

	for cell in rock._removed:
		if not removed_by_row.has(cell.y):
			removed_by_row[cell.y] = []

		removed_by_row[cell.y].append(cell.x)

	var loose: Array[Vector2i] = []
	var touched := 0

	for rect in rock._rects:
		if not Asteroid._rect_lost_cells(rect, removed_by_row):
			continue

		touched += 1

		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				var cell := Vector2i(x, y)

				if rock.cells.has(cell):
					loose.append(cell)

	print("chunk_bench:   remerge: listing %5.0f us (%d of %d rects touched, %d loose cells)" % [Time.get_ticks_usec() - t, touched, rock._rects.size(), loose.size()])
	t = Time.get_ticks_usec()
	var merged := Asteroid.merge_cells(loose)
	print("chunk_bench:   remerge: merge_cells %5.0f us (%d rects)" % [Time.get_ticks_usec() - t, merged.size()])
	var expected_rects: Array[Rect2i] = []

	for rect in rock._rects:
		if not Asteroid._rect_lost_cells(rect, removed_by_row):
			expected_rects.append(rect)

	expected_rects.append_array(_old_merge_cells(loose))
	t = Time.get_ticks_usec()
	rock._remerge_rects()
	print("chunk_bench:   remerge_rects %5.0f us (%d rects), same as before: %s" % [Time.get_ticks_usec() - t, rock._rects.size(), rock._rects == expected_rects])
	t = Time.get_ticks_usec()
	rock._apply_shapes()
	print("chunk_bench:   apply_shapes %5.0f us" % [Time.get_ticks_usec() - t])
	rock._removed.clear()


# Physics time per step with what's in the scene now: the engine alone, no game scripts.
func _measure_physics(label: String) -> void:
	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var chunk := node as Asteroid

		if chunk.cells.size() == 1:
			chunk.position = Vector2(randf_range(-160, 160), randf_range(-160, 160)) + Vector2(460, 0)
			chunk.linear_velocity = Vector2.from_angle(randf() * TAU) * 8.0

	for _i in 30:
		await get_tree().physics_frame

	var total := 0.0

	for _i in 120:
		await get_tree().physics_frame
		total += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0

	print("chunk_bench: %s: physics %5.2f ms per step, active %d, pairs %d" % [label, total / 120.0, Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS), Performance.get_monitor(Performance.PHYSICS_2D_COLLISION_PAIRS)])
