class_name Hangar
extends Node2D

# The saloon-style hangar doors at the nose, and the intake behind them.
# toggle_hangar opens or closes the doors. Each leaf swings outward around its hinge;
# fully open, the two leaves form a funnel that guides chunks into the mouth.
# The hold is the space behind the doors (the intake area). A chunk is in the hold as soon as any
# part of it is: like a woodchipper, a chunk can be half in, half out.
# A chunk in the hold is handed to the first room that can take it (ShipRooms.find_receiver_for):
# the smelter, the ore bin, the ice still... That goes on with the doors closed too.
# Never a chunk the grinder is about to throw out (Grinder.should_discard): triage comes first.
# A chunk too big for every such room waits until the Grinder cuts it down.
# Nothing here assumes a smelter: with no room taking chunks, they just wait in the hold.
# Chunks too wide for the mouth can't get in: the hull collision has a notch the width of the doorway.
# Clearing the hold (ship menu, clear_hold) opens the doors and pushes every chunk out of the mouth.
# A grille (grille_materials, the Kestrel Harrier's) only lets in chunks made of those materials
# alone: a chunk with a single other cell in it is turned back out of the mouth as it comes in.
# Small chunks it would refuse are also nudged away from the doorway when they sit just in front
# of it (grille_clear_distance), so loose rock doesn't pile up and block the mouth.
# Pushed-out chunks, and specimens jettisoned from a specimen room, are left alone (no capture, no
# feed rollers) until they've left the hold.
# A cargo canister in the hold unpacks into the rooms: raw cells where loose cells go
# (ShipRooms.store_loose_cell: ice to an ice still, then the ore bins, then a smelter's pool),
# ingots into the ingot holds. What doesn't fit stays in it;
# a canister whose cargo has nowhere to go at all shows NO ROOM FOR TYPE in the cockpit.
# This node sits at the ship's origin, so its local space is the ship's space.

signal door_toggled(is_open: bool)

@export_group("Nodes")
@export var ship: RigidBody2D
@export var rooms: ShipRooms
@export var intake: Area2D
@export var left_door_collision: CollisionShape2D # Rectangle as long as doorway_half_width
@export var right_door_collision: CollisionShape2D

@export_group("Doors")
@export var door_line_x: float = 90.0 # The hinges sit on this line
@export var doorway_half_width: float = 16.0 # Also the length of each leaf
@export var open_angle_degrees: float = 135.0 # How far each leaf swings out. 135 = 45° funnel
@export var door_open_time: float = 0.5
@export var leaf_thickness: float = 4.0
@export var toughness: float = 25.0 # Times a standard part's points (PartHealth). Thick armoured leaves

@export_group("Intake")
@export var max_chunk_cells: int = 80 # Safety net on top of the doorway width
@export var eject_speed: float = 40.0 # px/s out of the mouth, relative to the ship, when the hold is cleared
@export var eject_time: float = 3.0 # s of pushing after clear_hold()

@export_group("Grille")
@export var grille_materials: Array[int] = [] # CellMaterials.Id. Empty: no grille, anything that fits gets in
@export var grille_bounce_speed: float = 30.0 # px/s out of the mouth, relative to the ship, at least, for a chunk turned back
@export var grille_clear_distance: float = 24.0 # px in front of the door line where refused chunks get nudged away
@export var grille_clear_speed: float = 15.0 # px/s away from the mouth, relative to the ship, for those
@export var grille_color: Color = Color(0.12, 0.42, 0.48)

@export_group("Visuals")
@export var door_color: Color = Color(0.85, 0.64, 0.14)
@export var door_stripe_color: Color = Color(0.11, 0.11, 0.12)

var is_open: bool = false
var grinder: Grinder # Set by the grinder, if the ship has one
var open_amount: float = 0.0 # 0 closed, 1 fully open

var _health: PartHealth
var _ignored: Dictionary[Asteroid, bool] = {} # Chunks on their way out: not captured, not fed back in
var _eject_left: float = 0.0 # s of pushing left (clear_hold)
var _stuck_canisters: int = 0 # Canisters in the hold that couldn't unpack anything, last frame


func _ready() -> void:
	_update_leaves()


# Broken doors are jammed: the key does nothing, the leaves stay where they are.
func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("toggle_hangar") and not is_jammed():
		is_open = not is_open
		door_toggled.emit(is_open)


func _physics_process(delta: float) -> void:
	var target := 1.0 if is_open else 0.0
	var performance := get_part_health().get_performance() # Damaged: the leaves swing slower

	if open_amount != target and performance > 0.0:
		open_amount = move_toward(open_amount, target, delta / door_open_time * performance)
		_update_leaves()
		queue_redraw()

	_bounce_off_grille()
	_push_out_ejected(delta)
	_capture_chunks()
	_unpack_canisters()


func _draw() -> void:
	if has_grille():
		_draw_grille()

	_draw_leaf(-1.0)
	_draw_leaf(1.0)


# --- Damage (see ShipDamage). The doors are the part; the hold behind them takes no damage.


func get_part_health() -> PartHealth:
	if _health == null:
		_health = PartHealth.new(toughness)

	return _health


func get_part_name() -> String:
	return "Hangar doors"


func is_jammed() -> bool:
	return get_part_health().is_broken()


# Shortest distance to either leaf.
func get_hit_distance(global_point: Vector2) -> float:
	var local := to_local(global_point)
	var best := INF

	for side in [-1.0, 1.0]:
		var hinge := _get_hinge(side)
		var leaf_end := hinge + Vector2.from_angle(_get_leaf_angle(side)) * doorway_half_width
		var closest := Geometry2D.get_closest_point_to_segment(local, hinge, leaf_end)
		best = minf(best, closest.distance_to(local))

	return best


# Where the wear marks go (DamageMarks), in global coordinates: the middle of each leaf.
func get_damage_points() -> PackedVector2Array:
	var points := PackedVector2Array()

	for side in [-1.0, 1.0]:
		var leaf_middle := _get_hinge(side) + Vector2.from_angle(_get_leaf_angle(side)) * doorway_half_width * 0.5
		points.append(to_global(leaf_middle))

	return points


# Chunks in the hold: any part of them inside the intake area (behind the door line).
func get_chunks_inside() -> Array[Asteroid]:
	var inside: Array[Asteroid] = []

	for body in intake.get_overlapping_bodies():
		var chunk := body as Asteroid

		if chunk != null and chunk.is_in_group(Asteroid.GROUP):
			inside.append(chunk)

	return inside


# The hold (the intake area), in this node's space, which is the ship's space.
func get_hold_rect() -> Rect2:
	for child in intake.get_children():
		var collision := child as CollisionShape2D

		if collision == null:
			continue

		var rectangle := collision.shape as RectangleShape2D

		if rectangle != null:
			var center := intake.position + collision.position

			return Rect2(center - rectangle.size * 0.5, rectangle.size)

	return Rect2()


# Too big for every room that takes chunks, even empty: it has to be ground down first.
# With no such room there's nothing to measure against, so nothing is too big.
func is_too_big(chunk: Asteroid) -> bool:
	if not rooms.has_chunk_receivers():
		return false

	return chunk.cells.size() > max_chunk_cells or not rooms.can_any_receiver_fit(chunk)


func _capture_chunks() -> void:
	for chunk in get_chunks_inside():
		if chunk.cells.size() > max_chunk_cells or _ignored.has(chunk):
			continue

		if grinder != null and grinder.should_discard(chunk):
			continue

		var receiver := rooms.find_receiver_for(chunk)

		# The chunk is freed at the end of the frame: its mass and velocity can still be read.
		if receiver != null and receiver.receive_chunk(chunk):
			_absorb_momentum(chunk)


# --- Grille


func has_grille() -> bool:
	return not grille_materials.is_empty()


# True if the grille lets this chunk in: every cell is one of grille_materials. No grille: always.
func passes_grille(chunk: Asteroid) -> bool:
	if not has_grille():
		return true

	for id in chunk.cells.values():
		if not grille_materials.has(id):
			return false

	return true


# Chunks the grille turns away: left alone like a chunk on its way out (no capture, no rollers),
# and sent back out of the mouth. The part of their speed going into the hold is turned around.
func _bounce_off_grille() -> void:
	if not has_grille():
		return

	var forward := global_transform.basis_xform(Vector2.RIGHT).normalized()

	for chunk in get_chunks_inside():
		if _ignored.has(chunk) or passes_grille(chunk):
			continue

		_ignored[chunk] = true
		_send_out(chunk, forward, grille_bounce_speed, true)

	# In front of the doorway: refused chunks small enough to have come in get nudged away
	var mouth := to_global(Vector2(door_line_x, 0.0))

	for chunk in Asteroid.find_near(get_tree(), mouth + forward * grille_clear_distance * 0.5, grille_clear_distance):
		if chunk.freeze or chunk.cells.size() > max_chunk_cells or passes_grille(chunk):
			continue

		var local := to_local(chunk.get_global_center())

		if local.x < door_line_x or local.x > door_line_x + grille_clear_distance or absf(local.y) > doorway_half_width * 2.0:
			continue

		_send_out(chunk, forward, grille_clear_speed, false)


# Sets the chunk's speed along the hangar's axis, relative to the ship, to at least `speed` out of
# the mouth. turn_around: a chunk coming in has that part of its speed reversed instead of stopped.
func _send_out(chunk: Asteroid, forward: Vector2, speed: float, turn_around: bool) -> void:
	var ship_velocity := SoftLink.velocity_at(ship, chunk.get_global_center())
	var relative := chunk.linear_velocity - ship_velocity
	var along := relative.dot(forward)
	var outward := maxf(absf(along) if turn_around else along, speed)
	chunk.linear_velocity = ship_velocity + relative - forward * along + forward * outward


# --- Clearing the hold


# Opens the doors and pushes every chunk in the hold out of the mouth. Returns how many chunks go
# out, or -1 if the doors are jammed shut.
func clear_hold() -> int:
	var chunks := get_chunks_inside()

	if chunks.is_empty():
		return 0

	if is_jammed() and open_amount < 0.5:
		return -1

	if not is_open and not is_jammed():
		is_open = true
		door_toggled.emit(true)

	for chunk in chunks:
		_ignored[chunk] = true

	_eject_left = eject_time
	return chunks.size()


# Leaves this chunk alone until it has left the hold.
func ignore_until_clear(chunk: Asteroid) -> void:
	_ignored[chunk] = true


# True for a chunk on its way out: the grinder's rollers leave it be too.
func is_ignored(chunk: Asteroid) -> bool:
	return _ignored.has(chunk)


# Chunks with a gem in them that no specimen room can take right now. For the cockpit.
func count_stranded_gems() -> int:
	var count := 0

	for chunk in get_chunks_inside():
		if chunk.has_gem_cells() and not _ignored.has(chunk) and rooms.find_receiver_for(chunk) == null:
			count += 1

	return count


func _push_out_ejected(delta: float) -> void:
	if _ignored.is_empty():
		return

	var inside := get_chunks_inside()

	for key in _ignored.keys(): # Untyped: a freed chunk can't be assigned to an Asteroid variable
		if not is_instance_valid(key) or not inside.has(key):
			_ignored.erase(key) # Out (or gone): back to normal if it comes in again

	if _eject_left <= 0.0:
		return

	_eject_left -= delta
	var forward := global_transform.basis_xform(Vector2.RIGHT).normalized()

	for chunk: Asteroid in _ignored.keys():
		var arm := chunk.global_position - ship.global_position
		var ship_velocity := ship.linear_velocity + arm.orthogonal() * -ship.angular_velocity # The hull's own speed at the chunk
		chunk.linear_velocity = ship_velocity + forward * eject_speed


# --- Cargo canisters


func get_canisters_inside() -> Array[CargoCanister]:
	var inside: Array[CargoCanister] = []

	for body in intake.get_overlapping_bodies():
		var canister := body as CargoCanister

		if canister != null and not canister.is_flying() and not canister.is_queued_for_deletion():
			inside.append(canister)

	return inside


# Canisters in the hold whose cargo has no room aboard. For the cockpit (NO ROOM FOR TYPE).
func count_stuck_canisters() -> int:
	return _stuck_canisters


func _unpack_canisters() -> void:
	_stuck_canisters = 0

	for canister in get_canisters_inside():
		var left := {}
		var stored_any := false

		for key in canister.contents:
			var amount: float = canister.contents[key]
			var stored := _store(canister.cargo, key, amount)
			stored_any = stored_any or stored > 0.0

			if amount - stored > 0.001:
				left[key] = amount - stored

		if left.is_empty():
			_absorb_momentum_of(canister) # The cargo's momentum comes aboard with it
			canister.queue_free()
			continue

		if stored_any:
			canister.fill(left)
		else:
			_stuck_canisters += 1


# Puts `amount` of one kind of cargo into the rooms. Returns how much went in.
func _store(cargo: CargoCanister.Cargo, key: Variant, amount: float) -> float:
	if cargo == CargoCanister.Cargo.INGOTS:
		return rooms.store_ingots(key, amount)

	var entry: Vector2i = key
	var stored := 0.0

	while stored < amount:
		if not rooms.store_loose_cell(entry.x, entry.y):
			break

		stored += 1.0

	return stored


func _absorb_momentum_of(body: RigidBody2D) -> void:
	var total_mass := ship.mass + body.mass
	ship.linear_velocity = (ship.linear_velocity * ship.mass + body.linear_velocity * body.mass) / total_mass


# The chunk becomes part of the ship's load, so from now on they move as one: momentum is
# conserved (a perfectly inelastic catch). Without this, a chunk caught while moving would take
# its momentum away with it, and the ship would keep drifting from the pushes the chunk gave it.
# ShipMass adds the chunk's mass to the ship on the next frame.
func _absorb_momentum(chunk: Asteroid) -> void:
	var total_mass := ship.mass + chunk.mass
	ship.linear_velocity = (ship.linear_velocity * ship.mass + chunk.linear_velocity * chunk.mass) / total_mass


# side: -1 for the left leaf (hinge at negative y), +1 for the right leaf.
func _get_hinge(side: float) -> Vector2:
	return Vector2(door_line_x, doorway_half_width * side)


# Closed, a leaf points at the doorway's centre. Opening swings it through the front, outward.
func _get_leaf_angle(side: float) -> float:
	var closed_angle := -side * PI * 0.5
	return closed_angle + side * deg_to_rad(open_angle_degrees) * open_amount


func _update_leaves() -> void:
	_place_leaf_collision(left_door_collision, -1.0)
	_place_leaf_collision(right_door_collision, 1.0)


# The shape is centred on the leaf, so it sits half a leaf away from the hinge.
func _place_leaf_collision(collision: CollisionShape2D, side: float) -> void:
	var angle := _get_leaf_angle(side)
	collision.position = _get_hinge(side) + Vector2.from_angle(angle) * doorway_half_width * 0.5
	collision.rotation = angle


# Bars across the doorway, just behind the door line.
func _draw_grille() -> void:
	var x := door_line_x - 2.0
	var y := -doorway_half_width

	while y < doorway_half_width:
		draw_rect(Rect2(x, y, 2.0, minf(2.0, doorway_half_width - y)), grille_color)
		y += 4.0


func _draw_leaf(side: float) -> void:
	var half_thickness := leaf_thickness * 0.5
	draw_set_transform(_get_hinge(side), _get_leaf_angle(side))
	draw_rect(Rect2(0.0, -half_thickness, doorway_half_width, leaf_thickness), door_color)

	var x := 4.0

	while x < doorway_half_width:
		var stripe_length := minf(4.0, doorway_half_width - x)
		draw_rect(Rect2(x, -half_thickness, stripe_length, leaf_thickness), door_stripe_color)
		x += 8.0

	draw_set_transform(Vector2.ZERO)
