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
# While it's on its way out, a chunk doesn't collide with the ship at all (a collision exception):
# it can't push the hull and can't jam in the mouth, whatever its size. It still collides with
# other rocks. It moves straight out at eject_speed, turning with the ship, and collides with the
# ship again once none of its collision rectangles touches the ship's shapes any more.
# A grille (grille_materials, the Kestrel Harrier's) only lets in chunks made of those materials
# alone: a chunk with a single other cell in it is turned back out of the mouth as it comes in.
# Small chunks it would refuse are also nudged away from the doorway when they sit just in front
# of it (grille_clear_distance), so loose rock doesn't pile up and block the mouth.
# Pushed-out chunks, and specimens jettisoned from a specimen room, are left alone (no capture, no
# feed rollers) until they've left the hold.
# A cargo canister in the hold unpacks into the rooms: raw cells where loose cells go
# (ShipRooms.store_loose_cell: ice to a smelter's water tank or an ice still, other cells to the ore
# bins, a smelter's pool or an ore canister still on its rack),
# ingots into the ingot holds. What doesn't fit stays in it;
# a canister whose cargo has nowhere to go at all shows NO ROOM FOR TYPE in the cockpit.
# Ramp doors (door_style RAMP, the CDS Collier's bow ramp): one plate across the whole doorway.
# Shut, it stands up across the mouth (the two door collisions close it). Lowering, it folds forward
# until it lies flat, ramp_length ahead of the door line; past halfway the collisions are off, so
# rocks slide in over it.
# Selling the hold (sells_hold_at_docking, the Collier): chunks still in the hold when the ship docks
# sell at the hub like cells in an ore bin with nothing thrown out (get_hold_ore_value, get_hold_stones).
# Securing chunks (stows_chunks, the Collier's well deck): a chunk entirely inside the hold is made
# fast to the deck once it has settled: the feed rollers first carry it to the back of the hold
# (stow_min_wait, stow_settle_speed), so a piece the grinder trims off at the doors doesn't get
# bolted down in the doorway and block it. A chunk that never settles is secured after stow_max_wait.
# Why secure them: a loose rock on a big deck would bump the walls and push the ship around, and
# the computer would fire the thrusters to cancel each push. So, as when a room takes a chunk, the
# ship takes the chunk's momentum (a perfectly inelastic catch). Then the chunk is handled like a
# rock on the rock bolter (same reasons, see RockBolter): it moves under the ship, frozen, collisions
# off, put back on its spot every step, and its collision rectangles are copied onto the ship's
# body, so a rock coming in bumps into it (and into the ship). ShipMass counts it.
# Secured chunks are aboard: no size limit for the grinder or for the sale. The grinder still
# works on them. Pieces it cuts off are secured where they are (stow, without a catch); pieces
# broken off by milling fall into space and are secured again once they settle. Clearing the
# hold lets every secured chunk go first.
# Gas: the hold scoops gas clouds through its open doors and pumps them into the gas bladders once
# the doors are shut and the hold is empty (HangarGas, the child node "Gas"). A chunk with gas
# pockets inside never goes to a room: its pockets pop as it comes in, and the gas fills the hold.
# This node sits at the ship's origin, so its local space is the ship's space.

signal door_toggled(is_open: bool)
signal stowed_mass_changed # A chunk was secured or let go: ShipMass updates at once (before the velocity is set)

enum DoorStyle { SALOON, RAMP }


# A chunk secured to the deck, and what it needs to be let go.
class Stowage:
	var space: Node # Its parent before: where it goes back, and where pieces cut off it go
	var spot: Transform2D # Its place in the ship's space
	var layer: int
	var mask: int
	var owners: Array[int] = [] # Its collision rectangles, copied onto the ship's body
	var on_rebuilt: Callable
	var on_leaving: Callable

const OUTLINE_COLOR := Color(0.06, 0.055, 0.07)
const EJECT_HIT_LIMIT: int = 8 # Results per shape query when checking if an ejected chunk still touches the ship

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
@export var door_style: DoorStyle = DoorStyle.SALOON
@export var ramp_length: float = 50.0 # RAMP: px ahead of the door line, lowered flat

@export_group("Intake")
@export var max_chunk_cells: int = 80 # Safety net on top of the doorway width
@export var eject_speed: float = 40.0 # px/s out of the mouth, relative to the ship, when the hold is cleared
@export var sells_hold_at_docking: bool = false # Chunks left in the hold sell at the hub (the Collier)
@export var stows_chunks: bool = false # Chunks entirely in the hold are secured to the deck (the Collier)
@export var stow_min_wait: float = 0.5 # s entirely inside before a chunk can be secured: the rollers get it moving
@export var stow_settle_speed: float = 4.0 # px/s relative to the deck: slower than this, the chunk has come to rest
@export var stow_max_wait: float = 6.0 # s entirely inside: secured then, settled or not
@export_range(0.0, 1.0) var rock_trace_yield: float = 0.1 # Selling the hold: ore units per rock cell. Keep equal to OreBinRoom.rock_trace_yield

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
var gas: HangarGas # Gas in the hold (see HangarGas). Made in _ready()
var open_amount: float = 0.0 # 0 closed, 1 fully open

var _health: PartHealth
var _ignored: Dictionary[Asteroid, bool] = {} # Chunks on their way out: not captured, not fed back in
var _ejecting: Dictionary[int, bool] = {} # Instance ids of chunks going out through the hull (clear_hold). Ids: a chunk can be freed on the way
var _stuck_canisters: int = 0 # Canisters in the hold that couldn't unpack anything, last frame
var _stowed: Dictionary[Asteroid, Stowage] = {} # Erased before a chunk leaves the tree: keys are never freed
var _settling: Dictionary[Asteroid, float] = {} # Chunks entirely inside, not secured yet -> s waited. Rebuilt every step


func _ready() -> void:
	_update_leaves()
	gas = HangarGas.new()
	gas.name = "Gas"
	gas.hangar = self
	add_child(gas)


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

	_hold_stowed()
	_bounce_off_grille()
	_forget_cleared()
	_push_out_ejected()
	_capture_chunks()
	_stow_chunks(delta)
	_unpack_canisters()


func _draw() -> void:
	if has_grille():
		_draw_grille()

	if door_style == DoorStyle.RAMP:
		_draw_ramp()
		return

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


# Shortest distance to either leaf (to the ramp's middle line, for a ramp).
func get_hit_distance(global_point: Vector2) -> float:
	var local := to_local(global_point)
	var best := INF

	if door_style == DoorStyle.RAMP:
		var x := door_line_x + _get_ramp_depth() * 0.5
		var closest := Geometry2D.get_closest_point_to_segment(local, Vector2(x, -doorway_half_width), Vector2(x, doorway_half_width))
		return closest.distance_to(local)

	for side in [-1.0, 1.0]:
		var hinge := _get_hinge(side)
		var leaf_end := hinge + Vector2.from_angle(_get_leaf_angle(side)) * doorway_half_width
		var closest := Geometry2D.get_closest_point_to_segment(local, hinge, leaf_end)
		best = minf(best, closest.distance_to(local))

	return best


# Where the wear marks go (DamageMarks), in global coordinates: the middle of each leaf.
func get_damage_points() -> PackedVector2Array:
	var points := PackedVector2Array()

	if door_style == DoorStyle.RAMP:
		var x := door_line_x + _get_ramp_depth() * 0.5
		points.append(to_global(Vector2(x, -doorway_half_width * 0.5)))
		points.append(to_global(Vector2(x, doorway_half_width * 0.5)))
		return points

	for side in [-1.0, 1.0]:
		var leaf_middle := _get_hinge(side) + Vector2.from_angle(_get_leaf_angle(side)) * doorway_half_width * 0.5
		points.append(to_global(leaf_middle))

	return points


# Chunks in the hold: any part of them inside the intake area (behind the door line), and the
# secured ones (their collisions are off, so the intake doesn't see them).
func get_chunks_inside() -> Array[Asteroid]:
	var inside: Array[Asteroid] = []

	for body in intake.get_overlapping_bodies():
		var chunk := body as Asteroid

		if chunk != null and chunk.is_in_group(Asteroid.GROUP):
			inside.append(chunk)

	for chunk in _stowed:
		if chunk.is_in_group(Asteroid.GROUP) and not chunk.is_queued_for_deletion():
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


# The cells of the chunk whose centre is behind the door line (in the hold rectangle).
# A secured chunk is entirely aboard: all its cells.
func get_cells_in_hold(chunk: Asteroid) -> Array[Vector2i]:
	var inside: Array[Vector2i] = []

	if _stowed.has(chunk):
		inside.assign(chunk.cells.keys())
		return inside

	var hold := _get_behind_doors_rect()
	var to_here := global_transform.affine_inverse() * chunk.global_transform

	for cell in chunk.cells:
		var cell_center := (Vector2(cell) + Vector2(0.5, 0.5)) * chunk.cell_size

		if hold.has_point(to_here * cell_center):
			inside.append(cell)

	return inside


# True if at least one cell centre of the chunk is behind the door line. Stops at the first one.
func has_cell_in_hold(chunk: Asteroid) -> bool:
	if _stowed.has(chunk):
		return true

	var hold := _get_behind_doors_rect()
	var to_here := global_transform.affine_inverse() * chunk.global_transform

	for cell in chunk.cells:
		var cell_center := (Vector2(cell) + Vector2(0.5, 0.5)) * chunk.cell_size

		if hold.has_point(to_here * cell_center):
			return true

	return false


# True if every cell centre of the chunk is behind the door line: it's cargo, nothing of it sticks
# out. Stops at the first cell outside. ShipDamage doesn't count its bumps on the hold walls as hits.
func is_wholly_in_hold(chunk: Asteroid) -> bool:
	if _stowed.has(chunk):
		return true

	if chunk.cells.is_empty():
		return false

	var hold := _get_behind_doors_rect()
	var to_here := global_transform.affine_inverse() * chunk.global_transform

	for cell in chunk.cells:
		var cell_center := (Vector2(cell) + Vector2(0.5, 0.5)) * chunk.cell_size

		if not hold.has_point(to_here * cell_center):
			return false

	return true


# The hold, cut at the door line: nothing in front of the doors counts as behind them.
func _get_behind_doors_rect() -> Rect2:
	var hold := get_hold_rect()

	if hold.end.x > door_line_x:
		hold.size.x = maxf(door_line_x - hold.position.x, 0.0)

	return hold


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

		# A rock with gas inside can't go to the rooms: its pockets pop, and the gas fills the hold.
		if chunk.has_gas_cells() and has_cell_in_hold(chunk):
			chunk.breach_all_gas()
			continue

		if grinder != null and grinder.should_discard(chunk) and not grinder.is_kept_whole(chunk):
			continue

		var receiver := rooms.find_receiver_for(chunk)

		var was_stowed := _stowed.has(chunk) # Its mass is already the ship's: no catch

		# The chunk is freed at the end of the frame: its mass and velocity can still be read.
		if receiver != null and receiver.receive_chunk(chunk) and not was_stowed:
			_absorb_momentum(chunk)
		elif receiver == null and rooms.store_chunk_in_ore_canister(chunk) and not was_stowed:
			_absorb_momentum(chunk) # Full bins: a single cell goes to an ore canister on its rack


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
		if _stowed.has(chunk):
			_unstow(chunk)

		_ignored[chunk] = true
		chunk.add_collision_exception_with(ship) # On the chunk's side: the grabber manages the ship's own list
		_ejecting[chunk.get_instance_id()] = true

	return chunks.size()


# --- Selling the hold


# What the chunks in the hold would sell for, as if ground into an ore bin with nothing thrown out:
# see get_rocks_ore_value(). Gems aside (get_hold_stones).
# CellMaterials.Id of the ore -> units.
func get_hold_ore_value() -> Dictionary[int, float]:
	return get_rocks_ore_value(_get_chunks_to_sell(), rock_trace_yield)


# Wreck modules in the hold, for the station (see get_rocks_modules).
func get_hold_modules() -> Array[Dictionary]:
	return get_rocks_modules(_get_chunks_to_sell(), rock_trace_yield)


# The wreck modules in these rocks (WreckSalvage.list_modules entries): a net's catch, a wreck on the
# rock bolter, the Collier's deck.
static func get_rocks_modules(rocks: Array[Asteroid], trace_yield: float) -> Array[Dictionary]:
	var modules: Array[Dictionary] = []

	for rock in rocks:
		if is_instance_valid(rock) and rock.salvage != null:
			modules.append_array(rock.salvage.list_modules(rock, trace_yield))

	return modules


# The gems in the hold, as stones: see get_rocks_stones().
func get_hold_stones() -> Array[Vector2i]:
	return get_rocks_stones(_get_chunks_to_sell())


# What rocks sell for whole at the mothership (the Collier's hold, nets in tow): an ore cell is one
# unit of its ore, buried or not; a rock cell trace_yield of its rock's ore, or one unit of rock if
# the station's factories keep rock (Factories.keeps_rock). Gems aside (get_rocks_stones).
# CellMaterials.Id of the ore -> units.
static func get_rocks_ore_value(rocks: Array[Asteroid], trace_yield: float) -> Dictionary[int, float]:
	var value: Dictionary[int, float] = {}
	var keeps_rock := GameState.factories.keeps_rock

	for rock in rocks:
		if not is_instance_valid(rock):
			continue

		if rock.salvage != null: # A wreck or a piece of one: its modules go home as modules (get_rocks_modules), the rest as ore
			var rest: Dictionary = rock.salvage.extract_modules(rock, trace_yield).rest

			for id in rest:
				value[id] = value.get(id, 0.0) + rest[id]

			continue

		for cell in rock.cells:
			var material_id: int = rock.cells[cell]

			if CellMaterials.is_gem(material_id):
				continue

			if CellMaterials.is_gas(material_id): # A sealed pocket sells with its gas
				value[material_id] = value.get(material_id, 0.0) + rock.get_gas_in_cell(cell)
			elif CellMaterials.is_ore(material_id):
				value[material_id] = value.get(material_id, 0.0) + 1.0
			elif keeps_rock and CellMaterials.is_rock(material_id):
				value[material_id] = value.get(material_id, 0.0) + 1.0
			else:
				value[rock.ore_type] = value.get(rock.ore_type, 0.0) + trace_yield

	return value


# The gems in these rocks, one entry per stone (gem id, cells), as the specimen room counts them:
# twins are two stones (Asteroid.get_gem_stones). Each sells whole, with its size bonus.
static func get_rocks_stones(rocks: Array[Asteroid]) -> Array[Vector2i]:
	var stones: Array[Vector2i] = []

	for rock in rocks:
		if is_instance_valid(rock):
			stones.append_array(rock.get_gem_stones())

	return stones


# In the hold and staying: not on their way out, not a whole asteroid nudging the mouth.
func _get_chunks_to_sell() -> Array[Asteroid]:
	var chunks: Array[Asteroid] = []

	for chunk in get_chunks_inside():
		if _ignored.has(chunk):
			continue

		if _stowed.has(chunk) or chunk.cells.size() <= max_chunk_cells:
			chunks.append(chunk)

	return chunks


# Leaves this chunk alone until it has left the hold.
func ignore_until_clear(chunk: Asteroid) -> void:
	_ignored[chunk] = true


# True for a chunk on its way out: the grinder's rollers leave it be too.
func is_ignored(chunk: Asteroid) -> bool:
	return _ignored.has(chunk)


# Chunks with a gem in them that no specimen room can take right now. For the cockpit.
# None when the grinder crushes gems (no specimen room): they aren't stuck, they're being ground.
func count_stranded_gems() -> int:
	if rooms.grinds_gems():
		return 0

	var count := 0

	for chunk in get_chunks_inside():
		if chunk.has_gem_cells() and not _ignored.has(chunk) and rooms.find_receiver_for(chunk) == null:
			count += 1

	return count


# Chunks that have left the hold go back to normal: captured and fed in again if they come back.
func _forget_cleared() -> void:
	if _ignored.is_empty():
		return

	var inside := get_chunks_inside()

	for key in _ignored.keys(): # Untyped: a freed chunk can't be assigned to an Asteroid variable
		if not is_instance_valid(key):
			_ignored.erase(key)
		elif not inside.has(key) and not _may_touch_hold(key):
			_ignored.erase(key) # Out: back to normal if it comes in again


# Chunks going out (clear_hold): straight out of the mouth at eject_speed, relative to the hull
# where the chunk is (its centre: a chunk's origin is its parent rock's, possibly far away), turning
# with the ship so it slides out the way it sits. No contact with the ship, so setting its speed
# can't push the hull. Once clear of the ship it collides with it again and drifts on as it is.
func _push_out_ejected() -> void:
	if _ejecting.is_empty():
		return

	var forward := global_transform.basis_xform(Vector2.RIGHT).normalized()

	for id in _ejecting.keys():
		var chunk := instance_from_id(id) as Asteroid

		if chunk == null or not chunk.is_inside_tree() or chunk.is_queued_for_deletion():
			_ejecting.erase(id)
			continue

		# Out of the hold (_forget_cleared) and clear of every ship shape: back to normal.
		# Both: a small chunk in the middle of the hold touches no shape at all.
		if not _ignored.has(chunk) and not _touches_ship(chunk):
			chunk.remove_collision_exception_with(ship)
			_ejecting.erase(id)
			continue

		chunk.linear_velocity = SoftLink.velocity_at(ship, chunk.get_global_center()) + forward * eject_speed
		chunk.angular_velocity = ship.angular_velocity


# True while any of the chunk's collision rectangles overlaps one of the ship's shapes (hull,
# doors, arm hitboxes). Only runs for the few seconds a chunk takes to get out.
func _touches_ship(chunk: Asteroid) -> bool:
	var query := PhysicsShapeQueryParameters2D.new()
	query.collision_mask = ship.collision_layer
	query.collide_with_areas = false
	query.exclude = [chunk.get_rid()]
	var space := ship.get_world_2d().direct_space_state

	for rect in chunk.get_collision_rects():
		var center := (Vector2(rect.position) + Vector2(rect.size) * 0.5) * chunk.cell_size
		query.shape = chunk.get_rect_shape(rect.size)
		query.transform = chunk.global_transform * Transform2D(0.0, center)

		for hit in space.intersect_shape(query, EJECT_HIT_LIMIT):
			if hit["collider"] == ship:
				return true

	return false


# Could any part of the chunk be in the hold? Goes by its bounding circle, not the intake: a chunk
# just let go (clear_hold) only gets its collisions back on the next physics step.
func _may_touch_hold(chunk: Asteroid) -> bool:
	var hold := get_hold_rect()
	var reach := chunk.get_bound_radius() + chunk.cell_size
	return hold.grow(reach).has_point(to_local(chunk.get_global_center()))


# --- Securing chunks to the deck (stows_chunks)


func is_stowed(chunk: Asteroid) -> bool:
	return _stowed.has(chunk)


# Mass of the secured chunks (ShipMass).
func get_stowed_mass() -> float:
	var total := 0.0

	for chunk in _stowed:
		if not chunk.is_queued_for_deletion():
			total += _get_chunk_mass(chunk)

	return total


# Sum of each secured chunk's mass times its centre, in the ship's space (ShipMass).
func get_stowed_weighted_sum() -> Vector2:
	var sum := Vector2.ZERO

	for chunk in _stowed:
		if not chunk.is_queued_for_deletion() and not chunk.cells.is_empty():
			sum += ship.to_local(chunk.get_global_center()) * _get_chunk_mass(chunk)

	return sum


# Secures the chunk to the deck. catch: the ship takes the chunk's momentum, like a room taking it.
# Without a catch (a piece the grinder just cut off a secured chunk), the chunk only follows.
# The catch uses the chunk's mass in space: aboard, it then weighs as cargo (_get_chunk_mass).
func stow(chunk: Asteroid, catch: bool) -> void:
	var chunk_mass := chunk.cells.size() * chunk.mass_per_cell
	var total_mass := ship.mass + chunk_mass
	var pair_velocity := (ship.linear_velocity * ship.mass + chunk.linear_velocity * chunk_mass) / total_mass
	var pair_spin := ship.angular_velocity * ship.mass / total_mass # Approximate, like the rock bolter's

	var stowage := Stowage.new()
	stowage.space = chunk.get_parent()
	stowage.layer = chunk.collision_layer
	stowage.mask = chunk.collision_mask

	chunk.space_parent = stowage.space
	chunk.collision_layer = 0
	chunk.collision_mask = 0
	chunk.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
	chunk.freeze = true
	chunk.reparent(ship, true)
	stowage.spot = chunk.transform
	_stowed[chunk] = stowage

	# Connected after reparent(): leaving the tree to move counts as leaving it.
	stowage.on_rebuilt = _rebuild_mirror.bind(chunk)
	stowage.on_leaving = _on_stowed_chunk_leaving.bind(chunk)
	chunk.shapes_rebuilt.connect(stowage.on_rebuilt)
	chunk.tree_exiting.connect(stowage.on_leaving)
	_rebuild_mirror(chunk)

	# The centre of mass moves into the pair first: the velocity set next is the pair's centre's.
	stowed_mass_changed.emit()

	if catch:
		ship.linear_velocity = pair_velocity
		ship.angular_velocity = pair_spin

	_match_ship_motion(chunk)


# Lets a secured chunk go, moving as it moved on the ship.
func _unstow(chunk: Asteroid) -> void:
	var stowage := _stowed[chunk]
	_clear_mirror(stowage)
	_stowed.erase(chunk)
	chunk.shapes_rebuilt.disconnect(stowage.on_rebuilt)
	chunk.tree_exiting.disconnect(stowage.on_leaving)

	var velocity := SoftLink.velocity_at(ship, chunk.get_global_center())
	var space: Node = stowage.space if is_instance_valid(stowage.space) else ship.get_parent()

	chunk.reparent(space, true)
	chunk.space_parent = null
	chunk.freeze = false
	chunk.collision_layer = stowage.layer
	chunk.collision_mask = stowage.mask
	chunk.linear_velocity = velocity
	chunk.angular_velocity = ship.angular_velocity
	stowed_mass_changed.emit() # The ship keeps its motion: the chunk leaves at the hull's speed


# Chunks entirely inside the hold get secured once they've come to rest (see stow_min_wait).
# Frozen ones belong to something else (the grabber).
func _stow_chunks(delta: float) -> void:
	if not stows_chunks:
		return

	var hold := get_hold_rect()

	if not hold.has_area():
		return

	var still_settling: Dictionary[Asteroid, float] = {}

	for chunk in get_chunks_inside():
		if _stowed.has(chunk) or _ignored.has(chunk) or chunk.freeze or chunk.cells.is_empty():
			continue

		if not _is_entirely_in(chunk, hold):
			continue

		var waited: float = _settling.get(chunk, 0.0) + delta
		var is_settled := waited >= stow_min_wait and _is_at_rest(chunk)

		if waited < stow_max_wait and not is_settled:
			still_settling[chunk] = waited
			continue

		stow(chunk, true)

	_settling = still_settling # Drops the chunks that left, were taken or were freed


# True if the chunk barely moves relative to the deck under it.
func _is_at_rest(chunk: Asteroid) -> bool:
	var deck_velocity := SoftLink.velocity_at(ship, chunk.get_global_center())
	return chunk.linear_velocity.distance_to(deck_velocity) < stow_settle_speed


# Every cell of the chunk inside the hold rectangle (this node's space).
# The bounding circle settles most cases without going through the cells.
func _is_entirely_in(chunk: Asteroid, hold: Rect2) -> bool:
	var center := to_local(chunk.get_global_center())
	var radius := chunk.get_bound_radius()

	if not hold.grow(radius).has_point(center):
		return false

	var core := hold.grow(-radius) # Negative size when the chunk is wider than the hold

	if core.size.x > 0.0 and core.size.y > 0.0 and core.has_point(center):
		return true

	var to_here := global_transform.affine_inverse() * chunk.global_transform
	var inner := hold.grow(-chunk.cell_size * 0.5)

	for cell in chunk.cells:
		var cell_center := (Vector2(cell) + Vector2(0.5, 0.5)) * chunk.cell_size

		if not inner.has_point(to_here * cell_center):
			return false

	return true


# Every physics step: the secured chunks go back on their spot (Godot doesn't reliably carry a
# frozen body with its parent), with the hull's motion there. Pieces cut off them start with it.
func _hold_stowed() -> void:
	for chunk in _stowed:
		chunk.transform = _stowed[chunk].spot
		_match_ship_motion(chunk)


func _match_ship_motion(chunk: Asteroid) -> void:
	chunk.linear_velocity = SoftLink.velocity_at(ship, chunk.get_global_center())
	chunk.angular_velocity = ship.angular_velocity


# The chunk's collision rectangles, copied onto the ship's body. Rebuilt after every cut or milled cell.
func _rebuild_mirror(chunk: Asteroid) -> void:
	var stowage: Stowage = _stowed.get(chunk)

	if stowage == null:
		return

	_clear_mirror(stowage)

	for rect in chunk.get_collision_rects():
		var center := (Vector2(rect.position) + Vector2(rect.size) * 0.5) * chunk.cell_size
		var owner_id := ship.create_shape_owner(chunk)
		ship.shape_owner_set_transform(owner_id, stowage.spot * Transform2D(0.0, center))
		ship.shape_owner_add_shape(owner_id, chunk.get_rect_shape(rect.size))
		stowage.owners.append(owner_id)


func _clear_mirror(stowage: Stowage) -> void:
	if is_instance_valid(ship):
		for owner_id in stowage.owners:
			ship.remove_shape_owner(owner_id)

	stowage.owners.clear()


# A secured chunk is freed: ground up, thrown out, taken by a room.
# ShipMass catches up on its own: the ship keeps its velocity either way.
# Rocks are only ever freed with queue_free(): a chunk that isn't queued is just moving with the
# ship (the whole ship leaving the tree, or moved in it), and stays secured.
func _on_stowed_chunk_leaving(chunk: Asteroid) -> void:
	var stowage: Stowage = _stowed.get(chunk)

	if stowage == null or not chunk.is_queued_for_deletion():
		return

	_clear_mirror(stowage)
	_stowed.erase(chunk)


# Secured to the deck, a chunk is cargo: it weighs what its cells would weigh in an ore bin.
func _get_chunk_mass(chunk: Asteroid) -> float:
	return chunk.cells.size() * ShipMass.ORE_CELL_MASS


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
	if door_style == DoorStyle.RAMP:
		_place_ramp_collisions()
		return

	_place_leaf_collision(left_door_collision, -1.0)
	_place_leaf_collision(right_door_collision, 1.0)


# The ramp standing up closes the doorway like two shut leaves. Lowered past halfway, it's out of the way.
func _place_ramp_collisions() -> void:
	for side: float in [-1.0, 1.0]:
		var collision := left_door_collision if side < 0.0 else right_door_collision
		var angle: float = -side * PI * 0.5
		collision.position = _get_hinge(side) + Vector2.from_angle(angle) * doorway_half_width * 0.5
		collision.rotation = angle
		collision.set_deferred(&"disabled", open_amount >= 0.5)


# How far ahead of the door line the ramp reaches, seen from above: a thick plate when it stands up,
# ramp_length when it lies flat. On the 2 px grid.
func _get_ramp_depth() -> float:
	var depth := lerpf(leaf_thickness * 2.0, ramp_length, sin(open_amount * PI * 0.5))
	return snappedf(depth, 2.0)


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


# One plate across the doorway: treads across it, a hazard lip on its front edge, hinge knuckles at
# the door line and a hydraulic ram on each side.
func _draw_ramp() -> void:
	var depth := _get_ramp_depth()
	var half := doorway_half_width
	var x := door_line_x
	var tread_color := door_color.darkened(0.35)

	# Rams: a dark cylinder from the hull, a bright rod out to the ramp's front corners
	if depth > leaf_thickness * 2.0:
		for side: float in [-1.0, 1.0]:
			var y: float = (half + 4.0) * side
			draw_rect(Rect2(x - 20.0, y - 3.0, 20.0, 6.0), OUTLINE_COLOR)
			draw_rect(Rect2(x - 18.0, y - 2.0, 16.0, 4.0), door_color.lightened(0.1))
			draw_line(Vector2(x - 2.0, y), Vector2(x + depth - 4.0, (half - 2.0) * side), door_stripe_color.lightened(0.5), 2.0)

	draw_rect(Rect2(x, -half - 2.0, depth, half * 2.0 + 4.0), OUTLINE_COLOR)
	draw_rect(Rect2(x + 2.0, -half, depth - 4.0, half * 2.0), door_color)
	draw_rect(Rect2(x + 2.0, -half, depth - 4.0, 2.0), door_color.lightened(0.2))
	draw_rect(Rect2(x + 2.0, half - 2.0, depth - 4.0, 2.0), door_color.darkened(0.3))

	var tread_x := x + 6.0

	while tread_x < x + depth - 8.0:
		draw_rect(Rect2(tread_x, -half + 4.0, 2.0, half * 2.0 - 8.0), tread_color)
		tread_x += 6.0

	var lip_y := -half

	while lip_y < half:
		var is_stripe := posmod(floori(lip_y / 4.0), 2) == 0
		draw_rect(Rect2(x + depth - 6.0, lip_y, 4.0, 2.0), door_stripe_color if is_stripe else OUTLINE_COLOR)
		lip_y += 2.0

	var knuckle_y := -half + 4.0

	while knuckle_y < half - 4.0:
		draw_rect(Rect2(x - 2.0, knuckle_y, 6.0, 6.0), door_color.lightened(0.1))
		draw_rect(Rect2(x - 2.0, knuckle_y, 6.0, 2.0), OUTLINE_COLOR)
		knuckle_y += 14.0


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
