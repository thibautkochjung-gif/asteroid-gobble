class_name CutterRig
extends Node2D

# The Lyre's cutter drones: pairs strung together by a cutting beam. Built into the hull.
# Each pair docks across the horns (the Marker2D children, two per pair: "Pair1A", "Pair1B"...).
#
# Hold drone_mode (V). The hardpoints let go of the mouse buttons meanwhile.
# - LMB drag across a rock: a straight cut. The line is carried on through the whole rock, so the
#   rock splits in two along it.
# - RMB on ore the player can see (in the outer layers, or revealed by the precision scanner): a
#   lasso. The cut goes round the whole cluster, two cells clear of it, so the cluster comes out in
#   one piece.
# A free pair flies out, one drone at each end of the cut, and the beam between them eats the
# cells of the kerf one after the other, from one end to the other. Each cell takes CELL_TIME times
# its hardness: bigger rocks and harder rock take longer. Gems are never cut (the beam skips them).
# Once the kerf is closed, the rock splits by itself (Asteroid._split_disconnected_parts): nothing
# flies off but the pieces, which drift apart gently. The mules fetch them.
# With no pair free, the cut waits in a short queue.
#
# Wear: each drone wears while it cuts. A worn-out drone (wear 1) still flies home, but its pair
# can't go out again. Wear stays with the ship between runs (ShipLoadout.cutter_wear) and the
# mechanic charges for it with the hull repair (GameState.get_repair_cost).
#
# This node draws the docked drones and the dim string between a docked pair, in ship space. The
# beams, the kerf previews and the drones out in space are drawn in the field's space (_overlay).

enum State { DOCKED, OUTBOUND, CUTTING, RETURNING }

const ACTION: StringName = &"drone_mode"
const CELL_TIME: float = 0.06 # s per cell of hardness 1 (soft rock). A tough cell (3) takes 0.18 s
const WEAR_PER_SECOND: float = 1.0 / 900.0 # While cutting: 15 minutes of cutting per drone
const STAND_OFF: float = 12.0 # px between the end of a cut and its drone
const CUT_RANGE: float = 1800.0 # px from the ship: farther rocks can't be cut
const RECALL_RANGE: float = 2400.0 # px from the ship: farther, a pair gives up and comes home
const MAX_QUEUE: int = 3
const LASSO_MARGIN: int = 2 # Cells of rock left around the cluster
const LASSO_GAP: int = 2 # Ore cells this close (in cells) count as one cluster
const LASSO_SEARCH: int = 6 # Cells around the cursor searched for ore
const MAX_CLUSTER_CELLS: int = 900
const PREVIEW_INTERVAL: float = 0.12 # s between two lasso previews under the cursor
const STRING_COLOR := Color(0.89, 0.81, 0.62, 0.4)
const BEAM_CORE := Color("fff3dc")
const BEAM_GLOW := Color(0.91, 0.63, 0.49, 0.35)
const PREVIEW_COLOR := Color(0.89, 0.81, 0.62, 0.35)
const HINT_COLOR := Color("e3cf9f")


class Cut:
	var rock: Asteroid
	var cells: Array[Vector2i] = [] # The kerf, in order, in the rock's cells
	var ends: Array[Vector2] = [] # Where the two drones hold, in the rock's space (px)
	var index: int = 0 # Cells before this one are done
	var is_lasso: bool = false


class Pair:
	var docks: Array[Marker2D] = []
	var drones: Array[CutterDrone] = [null, null] # Out in space. Null: docked
	var wear: Array[float] = [0.0, 0.0] # Kept here while docked
	var state: State = State.DOCKED
	var cut: Cut

	func is_usable() -> bool:
		return wear[0] < 1.0 and wear[1] < 1.0


@export var ship: RigidBody2D
@export var rooms: ShipRooms # Messages go out through its room_message, to the cockpit terminal
@export var hardpoints: ShipHardpoints # Let go of the mouse in drone mode

var pairs: Array[Pair] = []
var is_drone_mode: bool = false

var _queue: Array[Cut] = []
var _overlay: Node2D
var _hint: Label
var _drag_from := Vector2.INF # Global. INF: not dragging
var _drag_preview: Cut
var _lasso_preview: Cut
var _preview_left: float = 0.0
var _preview_mouse := Vector2.INF


func _ready() -> void:
	z_index = 2 # Over the rooms
	var docks: Array[Marker2D] = []

	for child in get_children():
		if child is Marker2D:
			docks.append(child)

	for i in range(0, docks.size() - 1, 2):
		var pair := Pair.new()
		pair.docks = [docks[i], docks[i + 1]]
		pairs.append(pair)

	_overlay = Node2D.new()
	_overlay.top_level = true
	_overlay.z_index = 20
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)

	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_hint = Label.new()
	_hint.add_theme_color_override(&"font_color", HINT_COLOR)
	_hint.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0))
	_hint.add_theme_constant_override(&"outline_size", 4)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.position.y = 72.0
	_hint.visible = false
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hint)


func _physics_process(delta: float) -> void:
	_update_drone_mode(delta)

	for pair in pairs:
		match pair.state:
			State.OUTBOUND:
				_fly_out(pair, delta)
			State.CUTTING:
				_cut(pair, delta)
			State.RETURNING:
				_fly_home(pair, delta)

	_start_queued()
	queue_redraw()
	_overlay.queue_redraw()


# --- Wear, for RunLink


# One value per drone, pair by pair (Pair1A, Pair1B, Pair2A...). Drones out count as they are now.
func get_wears() -> Array[float]:
	var out: Array[float] = []

	for pair in pairs:
		for side in 2:
			var drone := pair.drones[side]
			out.append(drone.wear if drone != null else pair.wear[side])

	return out


func set_wears(values: Array) -> void:
	var i := 0

	for pair in pairs:
		for side in 2:
			if i < values.size():
				pair.wear[side] = clampf(float(values[i]), 0.0, 1.0)

			i += 1


func get_free_pair_count() -> int:
	var count := 0

	for pair in pairs:
		if pair.state == State.DOCKED and pair.is_usable():
			count += 1

	return count


# --- Input


func _update_drone_mode(delta: float) -> void:
	# Only in the field: the mechanic's preview shows the same ship in a viewport of its own
	var is_in_field := get_viewport() == get_tree().root
	var wants := is_in_field and InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION) and not get_tree().paused and not pairs.is_empty()

	if wants != is_drone_mode:
		is_drone_mode = wants
		_hint.visible = wants
		_drag_from = Vector2.INF
		_drag_preview = null
		_lasso_preview = null
		_preview_mouse = Vector2.INF

		if hardpoints != null:
			hardpoints.set_mouse_taken(wants)

	if not is_drone_mode:
		return

	_hint.text = _get_hint_text()
	var mouse := _overlay.get_global_mouse_position()
	_preview_left -= delta

	if _preview_left > 0.0 or mouse.distance_to(_preview_mouse) < 4.0:
		return

	_preview_left = PREVIEW_INTERVAL
	_preview_mouse = mouse

	if _drag_from != Vector2.INF:
		_drag_preview = plan_straight_cut(_drag_from, mouse)
		_lasso_preview = null
	else:
		_lasso_preview = plan_lasso(mouse)


func _input(event: InputEvent) -> void:
	if not is_drone_mode:
		return

	var button := event as InputEventMouseButton

	if button == null:
		return

	var mouse := _overlay.get_global_mouse_position()

	if button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_drag_from = mouse
		elif _drag_from != Vector2.INF:
			var from := _drag_from
			_drag_from = Vector2.INF
			_drag_preview = null
			_preview_mouse = Vector2.INF

			if from.distance_to(mouse) > 8.0:
				order(plan_straight_cut(from, mouse), "Nothing to cut along that line")

		get_viewport().set_input_as_handled()
	elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		order(plan_lasso(mouse), "No ore seen there: scan the rock first")
		get_viewport().set_input_as_handled()


func _get_hint_text() -> String:
	var lines: Array[String] = ["CUTTERS   LMB drag: cut through   RMB on ore: lasso"]
	var states: Array[String] = []

	for i in pairs.size():
		var pair := pairs[i]
		var wear := maxf(pair.wear[0], pair.wear[1])

		for drone in pair.drones:
			if drone != null:
				wear = maxf(wear, drone.wear)

		var doing := "docked"

		match pair.state:
			State.OUTBOUND:
				doing = "flying out"
			State.CUTTING:
				doing = "cutting %d%%" % roundi(100.0 * pair.cut.index / maxi(pair.cut.cells.size(), 1))
			State.RETURNING:
				doing = "coming home"

		if not pair.is_usable() and pair.state == State.DOCKED:
			doing = "worn out"

		states.append("Pair %d · %s · wear %d%%" % [i + 1, doing, roundi(wear * 100.0)])

	lines.append("   ".join(states))

	if not _queue.is_empty():
		lines.append("%d cut%s waiting" % [_queue.size(), "" if _queue.size() == 1 else "s"])

	return "\n".join(lines)


# Sends a free pair, or queues the cut. A null plan: tells the player why.
func order(cut: Cut, failure: String) -> bool:
	if cut == null:
		_say(failure)
		return false

	if ship.global_position.distance_to(cut.rock.get_global_center()) > CUT_RANGE:
		_say("Too far for the cutters")
		return false

	var pair := _get_free_pair()

	if pair != null:
		_launch(pair, cut)
		return true

	if not _has_usable_pair():
		_say("Every cutter pair is worn out")
		return false

	if _queue.size() >= MAX_QUEUE:
		_say("Cutters busy")
		return false

	_queue.append(cut)
	_say("Cut queued")
	return true


func _say(text: String) -> void:
	if rooms != null:
		rooms.room_message.emit(text)


# --- Planning


# A straight cut along the line through a and b (global), carried on through the whole rock that
# line crosses the most. Null if it crosses no rock.
func plan_straight_cut(a: Vector2, b: Vector2) -> Cut:
	var rock := _find_rock_on_segment(a, b)

	if rock == null:
		return null

	var size := rock.cell_size
	var la := rock.to_local(a) / size
	var lb := rock.to_local(b) / size
	var direction := (lb - la).normalized()
	var reach := _get_cell_reach(rock)
	var middle := (la + lb) * 0.5
	var line := _raster_line(middle - direction * reach, middle + direction * reach)
	var first := -1
	var last := -1

	for i in line.size():
		if rock.cells.has(line[i]):
			if first < 0:
				first = i

			last = i

	if first < 0:
		return null

	var cut := Cut.new()
	cut.rock = rock
	cut.cells.assign(line.slice(first, last + 1))
	var start := (Vector2(line[first]) + Vector2(0.5, 0.5)) * size
	var finish := (Vector2(line[last]) + Vector2(0.5, 0.5)) * size
	cut.ends = [start - direction * STAND_OFF, finish + direction * STAND_OFF]
	return cut


# A lasso round the ore cluster nearest the point (global), as far as the player can see it. Null
# without seen ore there, or if the cluster already sits alone.
func plan_lasso(at: Vector2) -> Cut:
	var rock := _find_rock_at(at)

	if rock == null:
		return null

	var cluster := _find_cluster(rock, rock.get_cell_near(at))

	if cluster.is_empty():
		return null

	# The cluster and LASSO_MARGIN cells of rock around it. The ring is the edge of that: cutting it
	# leaves the inside with no way out (no 4-neighbour of an inside cell is outside the set).
	var inside: Dictionary[Vector2i, bool] = {}

	for cell in cluster:
		for dx in range(-LASSO_MARGIN, LASSO_MARGIN + 1):
			for dy in range(-LASSO_MARGIN, LASSO_MARGIN + 1):
				inside[cell + Vector2i(dx, dy)] = true

	var center := Vector2.ZERO

	for cell in cluster:
		center += Vector2(cell) + Vector2(0.5, 0.5)

	center /= cluster.size()
	var outward := (center * rock.cell_size - rock.get_local_center()).normalized()

	if outward == Vector2.ZERO:
		outward = Vector2.RIGHT

	var ring: Array[Vector2i] = []

	for cell in inside:
		if not rock.cells.has(cell) or cluster.has(cell):
			continue

		for step in Asteroid.NEIGHBOURS:
			if not inside.has(cell + step):
				ring.append(cell)
				break

	if ring.is_empty():
		return null

	# Round the cluster from the side facing open space, so both drones end up on that side
	var start_angle := outward.angle()
	ring.sort_custom(func(p: Vector2i, q: Vector2i) -> bool:
		return _get_turn(p, center, start_angle) < _get_turn(q, center, start_angle))

	var cut := Cut.new()
	cut.rock = rock
	cut.cells = ring
	cut.is_lasso = true
	var size := rock.cell_size

	for cell: Vector2i in [ring[0], ring[ring.size() - 1]]:
		var point := (Vector2(cell) + Vector2(0.5, 0.5)) * size
		var away := (point / size - center).normalized()
		cut.ends.append(point + (away + outward).normalized() * STAND_OFF)

	return cut


static func _get_turn(cell: Vector2i, center: Vector2, start_angle: float) -> float:
	var angle := (Vector2(cell) + Vector2(0.5, 0.5) - center).angle()
	return fposmod(angle - start_angle, TAU)


# Seen ore, ice or gem cells near `around`, then every seen one within LASSO_GAP of those.
func _find_cluster(rock: Asteroid, around: Vector2i) -> Dictionary[Vector2i, bool]:
	var cluster: Dictionary[Vector2i, bool] = {}
	var seed_cell := Vector2i.MAX
	var best := INF

	for dx in range(-LASSO_SEARCH, LASSO_SEARCH + 1):
		for dy in range(-LASSO_SEARCH, LASSO_SEARCH + 1):
			var cell := around + Vector2i(dx, dy)

			if _is_seen_ore(rock, cell) and Vector2(dx, dy).length() < best:
				best = Vector2(dx, dy).length()
				seed_cell = cell

	if seed_cell == Vector2i.MAX:
		return cluster

	var todo: Array[Vector2i] = [seed_cell]
	cluster[seed_cell] = true

	while not todo.is_empty() and cluster.size() < MAX_CLUSTER_CELLS:
		var cell: Vector2i = todo.pop_back()

		for dx in range(-LASSO_GAP, LASSO_GAP + 1):
			for dy in range(-LASSO_GAP, LASSO_GAP + 1):
				var next := cell + Vector2i(dx, dy)

				if not cluster.has(next) and _is_seen_ore(rock, next):
					cluster[next] = true
					todo.append(next)

	return cluster


static func _is_seen_ore(rock: Asteroid, cell: Vector2i) -> bool:
	return rock.cells.has(cell) and rock.revealed_ore.has(cell) and CellMaterials.is_hidden_when_buried(rock.cells[cell])


func _find_rock_at(at: Vector2) -> Asteroid:
	for rock in Asteroid.find_near(get_tree(), at, 8.0):
		if rock.is_queued_for_deletion():
			continue

		var cell := rock.get_cell_near(at)

		if rock.cells.has(cell) and rock.get_cell_global_position(cell).distance_to(at) < rock.cell_size * 3.0:
			return rock

	return null


# The rock with the most cells under the segment.
func _find_rock_on_segment(a: Vector2, b: Vector2) -> Asteroid:
	var best: Asteroid = null
	var best_count := 0

	for rock in Asteroid.find_near(get_tree(), (a + b) * 0.5, a.distance_to(b) * 0.5 + 8.0):
		if rock.is_queued_for_deletion():
			continue

		var count := 0

		for cell in _raster_line(rock.to_local(a) / rock.cell_size, rock.to_local(b) / rock.cell_size):
			if rock.cells.has(cell):
				count += 1

		if count > best_count:
			best = rock
			best_count = count

	return best


# Half the diagonal of the box around the rock's cells, from the cell (0, 0) side: enough to carry
# a line through the whole rock from any point in it.
static func _get_cell_reach(rock: Asteroid) -> float:
	return rock.get_bound_radius() / rock.cell_size * 2.0 + 4.0


# The cells on the line from a to b (cell units), 8-connected: removing them splits a rock in two.
static func _raster_line(a: Vector2, b: Vector2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var steps := maxi(ceili(maxf(absf(b.x - a.x), absf(b.y - a.y))), 1)

	for i in steps + 1:
		var point := a.lerp(b, float(i) / steps)
		var cell := Vector2i(floori(point.x), floori(point.y))

		if out.is_empty() or out[out.size() - 1] != cell:
			out.append(cell)

	return out


# --- Pairs at work


func _get_free_pair() -> Pair:
	for pair in pairs:
		if pair.state == State.DOCKED and pair.is_usable():
			return pair

	return null


func _has_usable_pair() -> bool:
	for pair in pairs:
		if pair.is_usable():
			return true

	return false


func _start_queued() -> void:
	while not _queue.is_empty():
		var cut: Cut = _queue[0]

		if not _is_rock_valid(cut.rock):
			_queue.pop_front()
			continue

		var pair := _get_free_pair()

		if pair == null:
			return

		_queue.pop_front()
		_launch(pair, cut)


func _launch(pair: Pair, cut: Cut) -> void:
	pair.cut = cut
	pair.state = State.OUTBOUND

	for side in 2:
		var drone := CutterDrone.new()
		drone.wear = pair.wear[side]
		ship.get_parent().add_child(drone)
		drone.global_position = ship.to_global(pair.docks[side].position)
		drone.velocity = ship.linear_velocity
		pair.drones[side] = drone


func _fly_out(pair: Pair, delta: float) -> void:
	var cut := pair.cut

	if not _is_rock_valid(cut.rock):
		_send_home(pair)
		return

	var arrived := true

	for side in 2:
		var target := cut.rock.to_global(cut.ends[side])
		var drone := pair.drones[side]
		var distance := drone.fly_to(target, cut.rock.get_velocity_at(target), delta)
		drone.facing = _get_facing(pair, side)
		arrived = arrived and distance < 4.0

	if arrived:
		pair.state = State.CUTTING


func _cut(pair: Pair, delta: float) -> void:
	var cut := pair.cut

	if not _is_rock_valid(cut.rock):
		_send_home(pair)
		return

	if ship.global_position.distance_to(cut.rock.get_global_center()) > RECALL_RANGE:
		_say("Cutters out of range: coming home")
		_send_home(pair)
		return

	for side in 2:
		var drone := pair.drones[side]
		var target := cut.rock.to_global(cut.ends[side])
		drone.hold_at(target, cut.rock.get_velocity_at(target))
		drone.facing = _get_facing(pair, side)
		drone.is_cutting = true
		drone.wear = minf(drone.wear + WEAR_PER_SECOND * delta, 1.0)

	# Cells gone already (cut by something else, broke off with a piece) and gems are passed over
	while cut.index < cut.cells.size() and not _is_cuttable(cut.rock, cut.cells[cut.index]):
		cut.index += 1

	if cut.index >= cut.cells.size():
		_say("Lasso cut: cluster free" if cut.is_lasso else "Cut through")
		_send_home(pair)
		return

	var cell := cut.cells[cut.index]

	if cut.rock.add_damage(cell, delta / (CELL_TIME * cut.rock.get_hardness(cell))):
		var at := cut.rock.get_cell_global_position(cell)
		Fx.spawn_vaporize(PackedVector2Array([at]), Vector2.from_angle(randf() * TAU), cut.rock.get_cell_color(cell), cut.rock.get_velocity_at(at))
		cut.rock.remove_cell(cell)
		cut.index += 1

	if pair.drones[0].wear >= 1.0 or pair.drones[1].wear >= 1.0:
		_say("Cutter worn out: pair coming home")
		_send_home(pair)


func _is_cuttable(rock: Asteroid, cell: Vector2i) -> bool:
	return rock.cells.has(cell) and not CellMaterials.is_gem(rock.cells[cell])


func _send_home(pair: Pair) -> void:
	pair.state = State.RETURNING
	pair.cut = null

	for drone in pair.drones:
		if drone != null:
			drone.is_cutting = false


func _fly_home(pair: Pair, delta: float) -> void:
	for side in 2:
		var drone := pair.drones[side]

		if drone == null:
			continue

		var dock := ship.to_global(pair.docks[side].position)
		var dock_velocity := ship.linear_velocity + (dock - ship.global_position).orthogonal() * -ship.angular_velocity
		drone.facing = drone.velocity.normalized() if drone.velocity.length() > 10.0 else drone.facing

		if drone.fly_to(dock, dock_velocity, delta) < 4.0:
			pair.wear[side] = drone.wear
			pair.drones[side] = null
			drone.queue_free()

	if pair.drones[0] == null and pair.drones[1] == null:
		pair.state = State.DOCKED


# Each drone of a pair points at the other one.
func _get_facing(pair: Pair, side: int) -> Vector2:
	var me := pair.drones[side]
	var other := pair.drones[1 - side]

	if me == null or other == null or me.global_position.is_equal_approx(other.global_position):
		return Vector2.RIGHT

	return (other.global_position - me.global_position).normalized()


static func _is_rock_valid(rock: Asteroid) -> bool:
	return rock != null and is_instance_valid(rock) and not rock.is_queued_for_deletion() and not rock.cells.is_empty()


# --- Look


# Docked drones, each facing its partner, and the dim string between a docked pair. Ship space.
func _draw() -> void:
	for pair in pairs:
		var a := pair.docks[0].position
		var b := pair.docks[1].position

		if pair.drones[0] == null and pair.drones[1] == null:
			_draw_dashed(a, b, STRING_COLOR)

		for side in 2:
			if pair.drones[side] != null:
				continue

			var at := pair.docks[side].position
			var facing := ((b if side == 0 else a) - at).normalized()
			_draw_docked(at, facing, pair.wear[side])


func _draw_docked(at: Vector2, facing: Vector2, wear: float) -> void:
	draw_set_transform(at, facing.angle())
	var points := CutterDrone.get_outline()
	draw_colored_polygon(CutterDrone._grown(points, 1.0), CutterDrone.OUTLINE_COLOR)
	draw_colored_polygon(points, CutterDrone.BODY_COLOR.lerp(CutterDrone.WORN_COLOR, wear * 0.8))
	draw_rect(Rect2(-5, 2, 10, 2), CutterDrone.BODY_DARK)
	draw_rect(Rect2(-3, -1, 2, 2), CutterDrone.CORE_COLOR)
	draw_rect(Rect2(5, -1, 2, 2), CutterDrone.EMITTER_COLOR if wear < 1.0 else CutterDrone.WORN_COLOR)
	draw_set_transform(Vector2.ZERO)


func _draw_dashed(a: Vector2, b: Vector2, color: Color) -> void:
	var length := a.distance_to(b)
	var step := 6.0
	var t := 0.0

	while t < length:
		draw_line(a.lerp(b, t / length), a.lerp(b, minf(t + step * 0.5, length) / length), color, 2.0)
		t += step


# Field space: the beams at work, the planned kerfs, the drag line.
func _draw_overlay() -> void:
	for pair in pairs:
		if pair.cut == null or pair.state == State.DOCKED:
			continue

		if pair.state == State.OUTBOUND:
			_draw_kerf(pair.cut, PREVIEW_COLOR)
		elif pair.state == State.CUTTING:
			_draw_beam(pair)

	for cut in _queue:
		if _is_rock_valid(cut.rock):
			_draw_kerf(cut, PREVIEW_COLOR)

	if not is_drone_mode:
		return

	var mouse := _overlay.get_global_mouse_position()

	if _drag_from != Vector2.INF:
		_overlay.draw_line(_drag_from, mouse, HINT_COLOR, 1.0)

		if _drag_preview != null and _is_rock_valid(_drag_preview.rock):
			_draw_kerf(_drag_preview, PREVIEW_COLOR)
	elif _lasso_preview != null and _is_rock_valid(_lasso_preview.rock):
		_draw_kerf(_lasso_preview, PREVIEW_COLOR)


# The cells a cut will remove, as faint squares on the rock.
func _draw_kerf(cut: Cut, color: Color) -> void:
	_overlay.draw_set_transform_matrix(cut.rock.global_transform)

	for i in range(cut.index, cut.cells.size()):
		var cell := cut.cells[i]

		if cut.rock.cells.has(cell):
			_overlay.draw_rect(Rect2(Vector2(cell) * cut.rock.cell_size, Vector2.ONE * cut.rock.cell_size), color)

	_overlay.draw_set_transform_matrix(Transform2D.IDENTITY)


# The beam: from one drone along what's left of the kerf to the other, glow under a bright core,
# sparks where it bites.
func _draw_beam(pair: Pair) -> void:
	var cut := pair.cut
	var points := PackedVector2Array([pair.drones[0].global_position])

	for i in range(cut.index, cut.cells.size()):
		points.append(cut.rock.get_cell_global_position(cut.cells[i]))

	points.append(pair.drones[1].global_position)
	_overlay.draw_polyline(points, BEAM_GLOW, 5.0)
	_overlay.draw_polyline(points, BEAM_CORE, 2.0)

	if cut.index < cut.cells.size():
		var front := cut.rock.get_cell_global_position(cut.cells[cut.index])
		var time := Time.get_ticks_msec() / 1000.0

		for i in 5:
			var spark := Vector2.from_angle(time * 19.0 + i * 1.3) * (3.0 + fmod(time * 40.0 + i * 3.0, 6.0))
			_overlay.draw_rect(Rect2(front + spark, Vector2.ONE * 2.0), BEAM_CORE if i % 2 == 0 else CutterDrone.EMITTER_COLOR)
