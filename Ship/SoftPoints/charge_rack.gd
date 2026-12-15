class_name ChargeRack
extends ItemRack

# Demolition charges, to split a rock where you choose.
# - key, then LMB: throw a charge outward. It sticks where it hits (see DemolitionCharge). Throw it into a
#   laser tunnel or a drill hole to plant it deep.
# - hold: detonate every charge this rack has planted.
# Charges don't tear chunks off. The charges on one rock, in throw order, draw a line: on
# detonation the rock splits along it, clean through. Two charges on opposite ends of a rock cut it
# straight between them; more charges bend the line at each one. The line's two ends carry on
# past the first and last charges until they leave the rock, so the cut always goes all the way
# across. The halves drift apart a little, away from the line (part_speed), the lighter one more.
# The crack itself isn't ruled straight: it zig-zags around that line (zigzag_* below), a new kink
# every few cells, a few cells to either side, and always passes through the charges.
# A lone charge on a rock has no line to cut along: it only blows its small crater.
# Each charge blows a small crater where it sits (min_crater_cells..max_crater_cells), for the
# flash and the dust; nothing flies off.
# The blast then pushes anything else close by (other rocks, props, the ship). It's an impulse:
# light bodies fly, heavy ones barely move. The split rock's pieces are left out: they part along
# the cut instead.
# Sound (SFX Style Guide): throwing a charge and its sticking are silent. Holding the key sends the
# signal: the cockpit beeps (cpu_charge_signal, fixed pitch so it's always recognised) and the
# charges go off SIGNAL_DELAY later. However many charges go off, there is one blast sound
# (space_charge_blast, Outside: muffled, fading with distance), at the middle of the charges.
# detonate() itself is immediate and silent until the blast: the test scripts call it directly.

signal detonated(split_count: int) # After a detonation: how many rocks it split (the tutorial watches it)

@export_group("Cut")
@export var part_speed: float = 14.0 # px/s the pieces of a split rock move apart, shared out by mass
@export var zigzag_min_step: float = 3.0 # Cells along the line between two kinks of the crack...
@export var zigzag_max_step: float = 6.0
@export var zigzag_min_offset: float = 1.0 # ...and cells to the side at each kink
@export var zigzag_max_offset: float = 3.5
@export_range(0.0, 1.0) var zigzag_flip_chance: float = 0.8 # Chance a kink goes to the other side from the last one

@export_group("Blast, per charge")
@export var min_crater_cells: int = 3 # Vaporized where the charge sits, soft or tough
@export var max_crater_cells: int = 5
@export var blast_radius: float = 50.0 # px. Bodies closer than this to a charge get pushed
@export var blast_impulse: float = 300.0 # Given to a body right on the charge, less further away. Speed = impulse / mass
@export var max_blast_speed: float = 80.0 # px/s. Cap, so tiny debris doesn't shoot off at thousands of px/s

@export_group("Screen shake")
@export var shake_base: float = 0.5 # Trauma for any detonation...
@export var shake_per_charge: float = 0.08 # ...plus this per charge...
@export var max_shake: float = 1.0 # ...up to this. The camera shakes with trauma² and decays fast: below 0.5 it barely shows

const LINE_SAMPLES_PER_CELL: float = 4.0 # Points tested per cell along the cut line
const SIGNAL_STREAMS: Array[AudioStream] = [preload("res://Ship/Sounds/cpu_charge_signal.wav")]
const BLAST_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/space_charge_blast_01.wav"),
	preload("res://Ship/Sounds/space_charge_blast_02.wav"),
	preload("res://Ship/Sounds/space_charge_blast_03.wav"),
	preload("res://Ship/Sounds/space_charge_blast_04.wav"),
]
const SIGNAL_VOLUME_DB: float = -10.0
const BLAST_VOLUME_DB: float = 0.0
const SIGNAL_DELAY: float = 0.24 # s from the hold to the blast: the length of the beep
const REPORT_WAIT_LIMIT: float = 5.0 # s. Reports a detonation after this even if a rock's pieces never came (the rock went away)

var _next_order: int = 0
var _signal_sound: SfxShot
var _detonation_pending: bool = false # The beep is playing, the charges go off when it ends


func _init() -> void:
	footprint = Rect2(0, -10, 8, 20)
	capacity = 10
	item_mass = 0.3
	launch_speed = 60.0
	item_color = Color(0.67, 0.36, 0.18)


func get_status_text() -> String:
	return "%d / %d, %d planted" % [count, capacity, _get_planted().size()]


func get_planted_count() -> int:
	return _get_planted().size()


func get_controls_text() -> String:
	return "LMB: throw  hold: detonate"


func has_hold_action() -> bool:
	return true


func _on_hold_started() -> void:
	_send_signal()


# The hold: beep, then detonate when the beep ends. Nothing planted: no beep, just the message.
# The timer's connection drops by itself if the rack is freed meanwhile (jettisoned, ship gone).
func _send_signal() -> void:
	if _detonation_pending:
		return

	if _get_planted().is_empty():
		detonate()
		return

	if _signal_sound == null:
		_signal_sound = SfxShot.make(SIGNAL_STREAMS, SIGNAL_VOLUME_DB)
		_signal_sound.pitch_jitter = 0.0
		_signal_sound.volume_jitter_db = 0.0
		add_child(_signal_sound)

	_signal_sound.play_take()
	_detonation_pending = true
	get_tree().create_timer(SIGNAL_DELAY).timeout.connect(_on_signal_received, CONNECT_ONE_SHOT)


func _on_signal_received() -> void:
	_detonation_pending = false
	detonate()


func detonate() -> void:
	var planted := _get_planted()

	if planted.is_empty():
		say("Charges: none planted on a rock")
		return

	var world := planted[0].get_parent() # Where the charges are: the blast sound goes there
	var middle := Vector2.ZERO

	var blast_points := PackedVector2Array()
	var by_rock: Dictionary[Asteroid, PackedVector2Array] = {} # Charge points per rock, in throw order

	for charge in planted:
		var rock := charge.get_rock()
		blast_points.append(charge.global_position)
		middle += charge.global_position / planted.size()

		if not by_rock.has(rock):
			by_rock[rock] = PackedVector2Array()

		by_rock[rock].append(charge.global_position)
		launched.erase(charge)
		charge.queue_free()

	var cut_rocks: Array[RigidBody2D] = [] # The blast doesn't push them: their pieces part along the cut (_part)
	# Pieces of a big rock come a few frames later (Asteroid.split_along): the detonation is reported
	# once every rock has answered. "waiting" starts at 1 for the loop below, so a rock that answers
	# at once can't report too early.
	var tally := { "planted": planted.size(), "split": 0, "lone": 0, "waiting": 1, "reported": false }

	for rock in by_rock:
		var points := by_rock[rock]

		for point in points:
			_blow_crater(rock, point)

		if not is_instance_valid(rock) or rock.cells.is_empty():
			continue

		if points.size() < 2:
			tally["lone"] += 1
			continue

		cut_rocks.append(rock)
		tally["waiting"] += 1
		_split_rock(rock, points, tally)

	_push_bodies.call_deferred(blast_points, cut_rocks)
	SfxOutside.play_at(world, middle, BLAST_STREAMS, BLAST_VOLUME_DB)
	Fx.shake(minf(shake_base + shake_per_charge * planted.size(), max_shake))
	get_tree().create_timer(REPORT_WAIT_LIMIT).timeout.connect(_report.bind(tally))
	_count_answer(tally)


# One rock answered (or the loop is done). The last answer reports.
func _count_answer(tally: Dictionary) -> void:
	tally["waiting"] -= 1

	if tally["waiting"] <= 0:
		_report(tally)


func _report(tally: Dictionary) -> void:
	if tally["reported"]:
		return

	tally["reported"] = true
	var split_count: int = tally["split"]

	if split_count > 0:
		say("Charges: %d detonated, %d rock%s split" % [tally["planted"], split_count, "" if split_count == 1 else "s"])
	elif tally["lone"] > 0:
		say("Charges: a cut needs two charges on the same rock")
	else:
		say("Charges: %d detonated, rock not cut through" % tally["planted"])

	detonated.emit(split_count)


func _make_item() -> SpaceProp:
	var charge := DemolitionCharge.new()
	charge.order = _next_order
	_next_order += 1
	return charge


func _is_my_item(prop: SpaceProp) -> bool:
	return prop is DemolitionCharge


# Charges of this rack stuck on a rock, in throw order.
func _get_planted() -> Array[DemolitionCharge]:
	var planted: Array[DemolitionCharge] = []

	for item in get_launched():
		var charge := item as DemolitionCharge

		if charge != null and charge.is_stuck() and is_instance_valid(charge.get_rock()):
			planted.append(charge)

	planted.sort_custom(func(a: DemolitionCharge, b: DemolitionCharge) -> bool: return a.order < b.order)
	return planted


# --- Cutting


# Splits the rock along the line through the charge points (see the header). The pieces come now
# for a small rock, a few frames later for a big one (_on_rock_split).
func _split_rock(rock: Asteroid, points: PackedVector2Array, tally: Dictionary) -> void:
	var line := _extend_to_edges(rock, points)
	var crack := _get_line_cells(rock, _zigzag(rock, line))
	Fx.spawn_vaporize(RockFracture.get_points(rock, crack), (line[line.size() - 1] - line[0]).orthogonal().normalized(), rock.get_cell_color(rock.get_cell_near(points[0])), rock.linear_velocity)
	rock.split_along(crack, _on_rock_split.bind(rock, line, tally))


func _on_rock_split(new_pieces: Array[Asteroid], old_center: Vector2, old_velocity: Vector2, old_spin: float, rock: Asteroid, line: PackedVector2Array, tally: Dictionary) -> void:
	if not new_pieces.is_empty():
		tally["split"] += 1
		var pieces: Array[RigidBody2D] = []

		if is_instance_valid(rock) and not rock.cells.is_empty():
			pieces.append(rock)

		pieces.append_array(new_pieces)
		_part(pieces, line, old_center, old_velocity, old_spin)

	_count_answer(tally)


# The charge points, with the line carried on past the first and the last until it's clear of
# the rock. Global points.
func _extend_to_edges(rock: Asteroid, points: PackedVector2Array) -> PackedVector2Array:
	var reach := rock.get_bound_radius() * 2.0 + rock.cell_size * 2.0
	var first_direction := (points[0] - points[1]).normalized()
	var last := points.size() - 1
	var last_direction := (points[last] - points[last - 1]).normalized()
	var line := PackedVector2Array([points[0] + first_direction * reach])
	line.append_array(points)
	line.append(points[last] + last_direction * reach)
	return line


# The line with kinks added along each segment: the crack's path. The line's own points (the
# charges, the ends) stay where they are. Kinks fade out next to the charges, so the crack runs
# right through them. Global points.
func _zigzag(rock: Asteroid, line: PackedVector2Array) -> PackedVector2Array:
	var path := PackedVector2Array([line[0]])
	var side := 1.0 if randf() < 0.5 else -1.0

	for i in range(1, line.size()):
		var from := line[i - 1]
		var to := line[i]
		var length := from.distance_to(to)
		var along := (to - from) / maxf(length, 0.001)
		var across := along.orthogonal()
		var travelled := randf_range(zigzag_min_step, zigzag_max_step) * rock.cell_size

		while travelled < length - zigzag_min_step * rock.cell_size:
			if randf() < zigzag_flip_chance:
				side = -side

			var t := travelled / length
			var fade := minf(sin(t * PI) * 2.0, 1.0) # 0 at the segment's ends
			var offset := randf_range(zigzag_min_offset, zigzag_max_offset) * rock.cell_size * side * fade
			path.append(from + along * travelled + across * offset)
			travelled += randf_range(zigzag_min_step, zigzag_max_step) * rock.cell_size

		path.append(to)

	return path


# The rock's cells under the polyline, one after another. Cells only connect by their sides, so a
# line of cells touching by their corners still cuts (see RockFracture).
func _get_line_cells(rock: Asteroid, line: PackedVector2Array) -> Array[Vector2i]:
	var crack: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}

	for i in range(1, line.size()):
		var from := rock.to_local(line[i - 1]) / rock.cell_size
		var to := rock.to_local(line[i]) / rock.cell_size
		var steps := ceili(from.distance_to(to) * LINE_SAMPLES_PER_CELL)

		for step in steps + 1:
			var local := from.lerp(to, float(step) / maxf(steps, 1))
			var cell := Vector2i(floori(local.x), floori(local.y))

			if rock.cells.has(cell) and not seen.has(cell):
				seen[cell] = true
				crack.append(cell)

	return crack


# Each piece keeps the motion it had as part of the rock, plus a push away from the cut: the
# segment of the line nearest to it. Lighter pieces move more, so the momentum doesn't change.
func _part(pieces: Array[RigidBody2D], line: PackedVector2Array, old_center: Vector2, old_velocity: Vector2, old_spin: float) -> void:
	var total_mass := 0.0

	for piece in pieces:
		total_mass += (piece as Asteroid).cells.size() * (piece as Asteroid).mass_per_cell

	for body in pieces:
		var piece := body as Asteroid

		if piece.freeze:
			continue

		var center := piece.get_global_center()
		var offset := center - old_center
		var carried := old_velocity + Vector2(-old_spin * offset.y, old_spin * offset.x)
		var away := _get_away_from_line(center, line)
		var piece_mass := piece.cells.size() * piece.mass_per_cell
		var share := 1.0 - piece_mass / total_mass if total_mass > 0.0 else 0.5
		piece.linear_velocity = carried + away * part_speed * share
		piece.angular_velocity = old_spin


# Unit vector from the nearest point of the line to `point`, across the line.
func _get_away_from_line(point: Vector2, line: PackedVector2Array) -> Vector2:
	var best := Vector2.ZERO
	var best_distance := INF

	for i in range(1, line.size()):
		var nearest := Geometry2D.get_closest_point_to_segment(point, line[i - 1], line[i])
		var distance := nearest.distance_to(point)

		if distance < best_distance:
			best_distance = distance
			var across := (line[i] - line[i - 1]).orthogonal().normalized()
			best = across if across.dot(point - nearest) >= 0.0 else -across

	return best


# A few cells vaporized where the charge sits, with the explosion's flash. Nothing flies off.
func _blow_crater(rock: Asteroid, at: Vector2) -> void:
	if not is_instance_valid(rock) or rock.cells.is_empty():
		return

	var center := rock.get_cell_near(at)

	if not rock.cells.has(center):
		return

	var crater := rock.grow_part(center, randi_range(min_crater_cells, max_crater_cells), true)
	var surface_out := rock.get_outward_direction(crater)
	Fx.spawn_explosion(at, surface_out, rock.get_cell_color(center), rock.get_velocity_at(at))
	_vaporize(rock, crater, INF, surface_out)


# Removes cells in order while the budget lasts. Each costs its hardness. Dust for each one.
# budget INF: removes them all.
func _vaporize(rock: Asteroid, cells: Array[Vector2i], budget: float, direction: Vector2) -> void:
	var points := PackedVector2Array()
	var dust_color := Color.GRAY
	var velocity := Vector2.ZERO

	for cell in cells:
		if not rock.cells.has(cell):
			continue

		var hardness := rock.get_hardness(cell)

		if hardness > budget:
			break

		budget -= hardness

		if points.is_empty():
			dust_color = rock.get_cell_color(cell)
			velocity = rock.get_velocity_at(rock.get_cell_global_position(cell))

		points.append(rock.get_cell_global_position(cell))
		rock.remove_cell(cell)

	Fx.spawn_vaporize(points, direction, dust_color, velocity)


# Pushes every free body near a blast point away from it. Closer = harder, heavier = slower.
# Skips the bodies in `skip`: the blasted rocks and their chunks. For a chunk torn from under the
# charge, "away from the charge" points back into the rock: pushing it would send it right back.
func _push_bodies(blast_points: PackedVector2Array, skip: Array[RigidBody2D]) -> void:
	var bodies: Array[RigidBody2D] = []

	for point in blast_points:
		for rock in Asteroid.find_near(get_tree(), point, blast_radius):
			if not bodies.has(rock):
				bodies.append(rock)

	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		bodies.append(node as RigidBody2D)

	if is_instance_valid(ship):
		bodies.append(ship)

	for body in bodies:
		if body == null or body.freeze or skip.has(body):
			continue

		var center := body.global_position

		if body is Asteroid:
			center = (body as Asteroid).get_global_center()

		var push := Vector2.ZERO

		for point in blast_points:
			var offset := center - point
			var distance := offset.length()

			if body is Asteroid:
				distance = (body as Asteroid).get_closest_point(point).distance_to(point)

			if distance > blast_radius:
				continue

			var strength := 1.0 - distance / blast_radius
			push += offset.normalized() * strength

		if push != Vector2.ZERO:
			var speed_change := push * blast_impulse / body.mass
			body.apply_central_impulse(speed_change.limit_length(max_blast_speed) * body.mass)
