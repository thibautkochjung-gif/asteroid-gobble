class_name DroneControl
extends Node2D

# The ship's mule dispatcher, and drone mode. ShipRooms makes one when a mule bay is installed.
#
# Jobs (every ASSIGN_INTERVAL): each mule bay's settings say whether its mules fetch, mine, or both
# (MuleBayRoom.get_settings). Idle mules out in space get the nearest job; with jobs left over,
# docked mules take off. With nothing to do, mules fly home.
# - Fetch: loose chunks (not field rocks) within FETCH_RANGE of the ship, small enough for the
#   mouth, with at least one material the bay's filter wants, as the player sees it (like the
#   grabber: hidden ore looks like rock). Not chunks already in the hold, or ones a mule gave up on
#   lately.
# - Mine: the marked cells, on the surface first (a mule digs in from the outside).
#
# Drone mode: hold drone_mode (V). The hardpoints let go of the mouse buttons meanwhile:
# LMB paints marks on the rock under the cursor, RMB rubs them out. Marks are drawn on the rocks.
# A piece that breaks off a rock loses its marks: mark it again. On a hull with cutter drones
# (CutterRig), drone mode belongs to the cutters: there, the mules only fetch.
#
# This node draws in the field's space (top_level), over the rocks.
#
# Towing around the hull (get_tow_goal): a chunk beside or behind the ship is first pulled out to
# a lane clear of the hull's side, then forward along it past the bow, then lined up with the mouth
# and pushed in. A chunk already ahead of the bow, or already in the mouth (between the open leaves,
# which stick out past the bow), goes straight in. The hull's outline is
# the box around the ship's collision shapes, arm tools included where they are now (an arm
# sticking out sideways blocks a chunk as well as the hull does). An arm reaching across the way
# into the mouth (the grabber, the drill) makes the mule wait in front until the way is clear.
#
# The throat (get_throat): on a hull whose mouth sits back between two arms of the hull (the
# Lyre's horns), the way in is a channel, measured from the collision shapes. A chunk inside the
# channel is first slid sideways onto the ship's axis, then pushed in: never out through a horn.
# A chunk too big for the narrowest part of the channel isn't fetched at all.

const ASSIGN_INTERVAL: float = 0.3 # s
const FETCH_RANGE: float = 1500.0 # px from the ship
const SKIP_TIME: float = 30.0 # s a chunk a mule gave up on is left alone
const BRUSH_RADIUS: float = 14.0 # px
const ACTION: StringName = &"drone_mode"
const LANE_MARGIN: float = 16.0 # px between a towed chunk and the hull's box
const HULL_REFRESH: float = 0.5 # s between two measures of the hull (arms swing, soft points come and go)
const THROAT_STEP: float = 4.0 # px between two measures of the throat
const THROAT_SLACK: float = 2.0 # px kept between a chunk and the throat's walls

enum TowStage { OUT_TO_LANE, ALONG_LANE, LINE_UP, IN, WAIT }

var rooms: ShipRooms
var hardpoints: ShipHardpoints # Optional: let go of the mouse in drone mode
var marks: Dictionary[Asteroid, Dictionary] = {} # Rock -> { cell: true }
var is_drone_mode: bool = false

var _assign_left: float = 0.0
var _skipped: Dictionary[Asteroid, float] = {} # Chunk -> s left
var _hint: Label
var _hull_rect := Rect2() # Ship space. See get_hull_rect()
var _hull_age: float = INF
var _throat := PackedFloat32Array() # See get_throat()
var _throat_age: float = INF


func _ready() -> void:
	top_level = true
	z_index = 19 # Just under the mules
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_hint = Label.new()
	_hint.text = "DRONE MODE   LMB mark   RMB erase"
	_hint.add_theme_color_override(&"font_color", Color(1.0, 0.85, 0.35))
	_hint.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0))
	_hint.add_theme_constant_override(&"outline_size", 4)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_hint.position.y = 72.0
	_hint.visible = false
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hint)


func _physics_process(delta: float) -> void:
	_purge_freed()
	_update_drone_mode()

	for chunk: Asteroid in _skipped.keys():
		_skipped[chunk] -= delta

		if _skipped[chunk] <= 0.0:
			_skipped.erase(chunk)

	_assign_left -= delta
	_hull_age += delta
	_throat_age += delta

	if _assign_left <= 0.0:
		_assign_left = ASSIGN_INTERVAL
		_forget_lost_marks()
		_assign_jobs()

	if is_drone_mode or not marks.is_empty():
		queue_redraw()


# Called by ShipRooms when the last mule bay is removed, right before this node goes.
func shut_down() -> void:
	if is_drone_mode and hardpoints != null:
		hardpoints.set_mouse_taken(false)

	is_drone_mode = false
	_hint.visible = false
	marks.clear()
	_skipped.clear()
	set_physics_process(false)


func get_bays() -> Array[MuleBayRoom]:
	var bays: Array[MuleBayRoom] = []

	for room in rooms.rooms:
		if room is MuleBayRoom and is_instance_valid(room) and not room.is_queued_for_deletion():
			bays.append(room)

	return bays


func skip_chunk(chunk: Asteroid, time: float = SKIP_TIME) -> void:
	_skipped[chunk] = time


func unmark(rock: Asteroid, cell: Vector2i) -> void:
	if marks.has(rock):
		marks[rock].erase(cell)

		if marks[rock].is_empty():
			marks.erase(rock)


func count_marked_cells() -> int:
	var total := 0

	for rock in marks:
		total += marks[rock].size()

	return total


# Sends every mule home.
func recall_all() -> void:
	for bay in get_bays():
		for drone in bay.out:
			drone.go_home()


# --- Towing around the hull


# Where a mule towing `chunk` should push it next, in global coordinates, and which leg of the
# trip that is (TowStage): { "point", "stage" }.
func get_tow_goal(chunk: Asteroid, hangar: Hangar) -> Dictionary:
	var ship := rooms.ship
	var hull := get_hull_rect()
	var at := ship.to_local(chunk.get_global_center())
	var radius := chunk.get_bound_radius()
	var margin := radius + LANE_MARGIN
	var bow := maxf(hull.end.x, hangar.door_line_x)
	var ahead_x := bow + margin # Far enough ahead of the bow to turn in toward the mouth
	var is_in_mouth := absf(at.y) < hangar.doorway_half_width and at.x >= hangar.get_hold_rect().position.x
	var throat := get_throat(hangar)
	var walls := _get_throat_width(throat, hangar, at.x)
	var is_in_throat := at.x > hangar.door_line_x and at.x < bow and walls < INF and absf(at.y) < walls

	# How far off the axis the chunk may be and still go straight in: the mouth, and the narrowest
	# part of the throat between the chunk and the doors.
	var narrowest := minf(hangar.doorway_half_width, _get_throat_narrowest(throat, hangar, minf(at.x, bow)))
	var tolerance := maxf(narrowest - radius - THROAT_SLACK, THROAT_SLACK)

	# Ahead of the bow, in the throat or in the mouth: onto the axis, then in.
	if at.x - radius >= bow or is_in_throat or is_in_mouth:
		if absf(at.y) > tolerance:
			# Ahead of the bow, turn in where there's room. In the throat, slide across where it is.
			var line_up_x := at.x if is_in_throat else maxf(at.x, ahead_x)
			return { "point": ship.to_global(Vector2(line_up_x, 0.0)), "stage": TowStage.LINE_UP }

		var inside := hangar.get_hold_rect().get_center() if hangar.open_amount > 0.9 else Vector2(hangar.door_line_x + margin, 0.0)
		var way_in := Rect2(inside.x, -radius - 4.0, maxf(at.x - inside.x, 0.0), radius * 2.0 + 8.0)

		if _is_arm_in(way_in):
			return { "point": ship.to_global(Vector2(maxf(at.x, ahead_x), 0.0)), "stage": TowStage.WAIT }

		return { "point": ship.to_global(inside), "stage": TowStage.IN }

	# Beside or behind: out to the lane on its own side, then forward along it.
	var side := 1.0 if at.y >= 0.0 else -1.0
	var lane_y := side * (maxf(absf(hull.position.y), absf(hull.end.y)) + margin)
	var is_behind := at.x + radius < hull.position.x

	if absf(at.y) < absf(lane_y) - 2.0 and not is_behind:
		return { "point": ship.to_global(Vector2(at.x, lane_y)), "stage": TowStage.OUT_TO_LANE }

	return { "point": ship.to_global(Vector2(ahead_x, lane_y)), "stage": TowStage.ALONG_LANE }


# How much room the way in leaves around the ship's axis: one half width per THROAT_STEP, from the
# door line out to the bow, in ship space. INF where no part of the hull is beside the axis. Arms
# and doors are left out (arms are handled by WAIT, open doors make a funnel). On a hull with its
# mouth at the bow this is all INF; on the Lyre it is the channel between the horns.
func get_throat(hangar: Hangar) -> PackedFloat32Array:
	if _throat_age < HULL_REFRESH:
		return _throat

	_throat_age = 0.0
	_throat.clear()
	var ship := rooms.ship
	var arms := ship.get_node_or_null("Hardpoints")
	var polygons: Array[PackedVector2Array] = []

	for owner_id in ship.get_shape_owners():
		if ship.is_shape_owner_disabled(owner_id):
			continue

		var owner_node := ship.shape_owner_get_owner(owner_id) as Node

		if owner_node == null or owner_node == hangar.left_door_collision or owner_node == hangar.right_door_collision:
			continue

		if arms != null and arms.is_ancestor_of(owner_node):
			continue

		var shape_transform := ship.shape_owner_get_transform(owner_id)

		for i in ship.shape_owner_get_shape_count(owner_id):
			polygons.append(shape_transform * _get_outline(ship.shape_owner_get_shape(owner_id, i)))

	var bow := get_hull_rect().end.x
	var x := hangar.door_line_x

	while x < bow:
		var strip := PackedVector2Array([Vector2(x, -10000.0), Vector2(x + THROAT_STEP, -10000.0), Vector2(x + THROAT_STEP, 10000.0), Vector2(x, 10000.0)])
		var width := INF

		for polygon in polygons:
			for piece in Geometry2D.intersect_polygons(polygon, strip):
				width = minf(width, _get_distance_to_axis(piece))

		_throat.append(width)
		x += THROAT_STEP

	return _throat


# The narrowest part of the throat between the door line and x (ship space). INF if none.
func get_throat_narrowest(hangar: Hangar, up_to_x: float = INF) -> float:
	return _get_throat_narrowest(get_throat(hangar), hangar, up_to_x)


static func _get_throat_width(throat: PackedFloat32Array, hangar: Hangar, x: float) -> float:
	var i := floori((x - hangar.door_line_x) / THROAT_STEP)

	if i < 0 or i >= throat.size():
		return INF

	return throat[i]


static func _get_throat_narrowest(throat: PackedFloat32Array, hangar: Hangar, up_to_x: float) -> float:
	var last := throat.size() - 1

	if not is_inf(up_to_x): # floori(INF) isn't a number
		last = mini(floori((up_to_x - hangar.door_line_x) / THROAT_STEP), last)

	var narrowest := INF

	for i in range(0, last + 1):
		narrowest = minf(narrowest, throat[i])

	return narrowest


# 0 if the piece crosses the axis, else how close it comes to it.
static func _get_distance_to_axis(piece: PackedVector2Array) -> float:
	var top := INF
	var bottom := -INF

	for point in piece:
		top = minf(top, point.y)
		bottom = maxf(bottom, point.y)

	if top <= 0.0 and bottom >= 0.0:
		return 0.0

	return minf(absf(top), absf(bottom))


static func _get_outline(shape: Shape2D) -> PackedVector2Array:
	var convex := shape as ConvexPolygonShape2D

	if convex != null:
		return convex.points

	var rect := shape.get_rect()
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])


# True if an arm tool's shape is in this box (ship space).
func _is_arm_in(box: Rect2) -> bool:
	var ship := rooms.ship
	var arms := ship.get_node_or_null("Hardpoints")

	if arms == null:
		return false

	for owner_id in ship.get_shape_owners():
		var owner_node := ship.shape_owner_get_owner(owner_id) as Node

		if owner_node == null or not arms.is_ancestor_of(owner_node):
			continue

		var shape_transform := ship.shape_owner_get_transform(owner_id)

		for i in ship.shape_owner_get_shape_count(owner_id):
			if box.intersects(shape_transform * ship.shape_owner_get_shape(owner_id, i).get_rect()):
				return true

	return false


# The box around the ship's collision shapes, arm tools included, in ship space.
func get_hull_rect() -> Rect2:
	if _hull_age < HULL_REFRESH:
		return _hull_rect

	_hull_age = 0.0
	var ship := rooms.ship
	var box := Rect2()
	var is_first := true

	for owner_id in ship.get_shape_owners():
		var shape_transform := ship.shape_owner_get_transform(owner_id)

		for i in ship.shape_owner_get_shape_count(owner_id):
			var rect := shape_transform * ship.shape_owner_get_shape(owner_id, i).get_rect()
			box = rect if is_first else box.merge(rect)
			is_first = false

	_hull_rect = box
	return _hull_rect


# --- Drone mode


func _update_drone_mode() -> void:
	var wants := InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION) and not get_tree().paused and not get_bays().is_empty()

	# A hull with cutter drones (the Lyre) gives drone mode to them: its mules only fetch
	if rooms.ship != null and rooms.ship.has_node(^"CutterRig"):
		wants = false

	if wants != is_drone_mode:
		is_drone_mode = wants
		_hint.visible = wants

		if hardpoints != null:
			hardpoints.set_mouse_taken(wants)

	if not is_drone_mode:
		return

	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_paint(get_global_mouse_position(), true)
	elif Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_paint(get_global_mouse_position(), false)


func _paint(at: Vector2, is_marking: bool) -> void:
	for rock in Asteroid.find_near(get_tree(), at, BRUSH_RADIUS):
		var center := rock.get_cell_near(at)
		var cells := rock.get_cells_near(center, BRUSH_RADIUS / rock.cell_size)

		for cell in cells:
			if is_marking:
				if CellMaterials.is_gem(rock.cells[cell]):
					continue # Never dig a gem out

				if not marks.has(rock):
					marks[rock] = {}

				marks[rock][cell] = true
			else:
				unmark(rock, cell)


# Rocks and chunks freed since the last frame (ground, smelted, cut away). They must go before
# any typed loop reads the keys: assigning a freed object to an `Asteroid` variable is an error.
# A typed dictionary can't erase a freed key either (the key fails the type check), so both are
# rebuilt from the keys still alive.
func _purge_freed() -> void:
	var skipped: Dictionary[Asteroid, float] = {}

	for key in _skipped.keys():
		if is_instance_valid(key):
			skipped[key] = _skipped[key]

	_skipped = skipped
	var kept: Dictionary[Asteroid, Dictionary] = {}

	for key in marks.keys():
		if is_instance_valid(key) and not (key as Asteroid).is_queued_for_deletion():
			kept[key] = marks[key]

	marks = kept


func _forget_lost_marks() -> void:
	for rock: Asteroid in marks.keys():
		for cell: Vector2i in marks[rock].keys():
			if not rock.cells.has(cell):
				marks[rock].erase(cell) # Dug out, or broke off with a piece

		if marks[rock].is_empty():
			marks.erase(rock)


# --- Jobs


func _assign_jobs() -> void:
	for bay in get_bays():
		var settings := bay.get_settings()
		var fetches: Array[Asteroid] = _find_fetch_targets(bay) if settings.get("fetch", true) else []
		var mines: bool = settings.get("mine", true) and not marks.is_empty()

		for drone in bay.out:
			if not drone.is_idle():
				continue

			if not _give_job(drone, fetches, mines):
				drone.go_home()

		# Work left over: more mules take off.
		while bay.docked > 0 and (not fetches.is_empty() or mines and _has_free_mark()):
			var drone := bay.launch()

			if drone == null or not _give_job(drone, fetches, mines):
				if drone != null:
					drone.go_home()

				break

	queue_redraw()


# Fetching first: chunks floating away are lost, marks wait.
func _give_job(drone: Drone, fetches: Array[Asteroid], mines: bool) -> bool:
	if not fetches.is_empty():
		var nearest := fetches[0]

		for chunk in fetches:
			if chunk.get_global_center().distance_squared_to(drone.global_position) < nearest.get_global_center().distance_squared_to(drone.global_position):
				nearest = chunk

		fetches.erase(nearest)
		drone.fetch(nearest)
		return true

	if mines:
		var pick := _pick_mark(drone)

		if pick.has("rock"):
			drone.mine(pick.rock, pick.cell)
			return true

	return false


func _find_fetch_targets(bay: MuleBayRoom) -> Array[Asteroid]:
	var ship := rooms.ship
	var hangar := ship.get_node_or_null("Hangar") as Hangar
	var found: Array[Asteroid] = []

	if hangar == null:
		return found

	var in_hold := hangar.get_chunks_inside()
	var taken := _get_taken_chunks()
	var skipped: Array = bay.get_settings().get("skipped", [])
	var throat := get_throat_narrowest(hangar) # Chunks too big for it would get stuck on the way in

	for chunk in Asteroid.find_near(get_tree(), ship.global_position, FETCH_RANGE):
		if chunk.field_id >= 0 or chunk.cells.size() > hangar.max_chunk_cells or chunk.is_queued_for_deletion():
			continue

		if in_hold.has(chunk) or hangar.is_ignored(chunk) or _skipped.has(chunk) or taken.has(chunk) or marks.has(chunk):
			continue

		if chunk.get_global_center().distance_to(ship.global_position) > FETCH_RANGE:
			continue

		if chunk.get_bound_radius() + THROAT_SLACK > throat:
			continue

		if _is_wanted(chunk, skipped):
			found.append(chunk)

	return found


# At least one cell of a material the filter doesn't skip, as the player sees it.
static func _is_wanted(chunk: Asteroid, skipped: Array) -> bool:
	for cell in chunk.cells:
		if not skipped.has(chunk.get_display_id(cell)):
			return true

	return false


func _get_taken_chunks() -> Dictionary[Asteroid, bool]:
	var taken: Dictionary[Asteroid, bool] = {}

	for bay in get_bays():
		for drone in bay.out:
			if drone.job == Drone.Job.FETCH and drone.chunk != null:
				taken[drone.chunk] = true

	return taken


func _get_taken_cells() -> Dictionary[String, bool]:
	var taken: Dictionary[String, bool] = {}

	for bay in get_bays():
		for drone in bay.out:
			if drone.job == Drone.Job.MINE and drone.rock != null:
				taken[_cell_key(drone.rock, drone.cell)] = true

	return taken


static func _cell_key(rock: Asteroid, cell: Vector2i) -> String:
	return "%d:%d:%d" % [rock.get_instance_id(), cell.x, cell.y]


func _has_free_mark() -> bool:
	var taken := _get_taken_cells()

	for rock in marks:
		for cell in marks[rock]:
			if not taken.has(_cell_key(rock, cell)):
				return true

	return false


# The nearest marked cell on a rock's surface that no other mule is on. { rock, cell } or {}.
func _pick_mark(drone: Drone) -> Dictionary:
	var taken := _get_taken_cells()
	var best := {}
	var best_distance := INF

	for rock: Asteroid in marks:
		for cell: Vector2i in marks[rock]:
			if taken.has(_cell_key(rock, cell)) or not _is_on_surface(rock, cell):
				continue

			var distance := rock.get_cell_global_position(cell).distance_squared_to(drone.global_position)

			if distance < best_distance:
				best_distance = distance
				best = { "rock": rock, "cell": cell }

	return best


static func _is_on_surface(rock: Asteroid, cell: Vector2i) -> bool:
	for offset in Asteroid.NEIGHBOURS:
		if not rock.cells.has(cell + offset):
			return true

	return false


# --- Look


func _draw() -> void:
	for key in marks: # Untyped: a rock may have been freed since the last physics frame
		if not is_instance_valid(key):
			continue

		var rock := key as Asteroid
		draw_set_transform_matrix(rock.global_transform)

		for cell: Vector2i in marks[rock]:
			var corner := Vector2(cell) * rock.cell_size
			draw_rect(Rect2(corner, Vector2.ONE * rock.cell_size), Color(1.0, 0.85, 0.35, 0.35))

	draw_set_transform_matrix(Transform2D.IDENTITY)

	if is_drone_mode:
		draw_arc(get_global_mouse_position(), BRUSH_RADIUS, 0.0, TAU, 24, Color(1.0, 0.85, 0.35, 0.9), 1.0)
