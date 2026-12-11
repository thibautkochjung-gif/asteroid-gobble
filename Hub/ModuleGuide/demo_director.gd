class_name DemoDirector
extends Node

# Plays one module demo inside a ModuleDemo's world: it presses the ship's input actions, points
# the "mouse" at things, spawns rocks, and says what the player would be doing (the caption).
# The scripts themselves are in ModuleDemos: coroutines that call this node and await its waits.
#
# Input: the ship's systems read the global Input singleton, so the presses here are global.
# Every action pressed is remembered and let go in release_all(), so nothing stays held when the
# demo restarts or closes. The hub doesn't read any of these actions.
# Mouse: the weapons read get_global_mouse_position(). In a SubViewport, that's the last mouse
# position pushed into it, so aim() pushes a mouse motion every physics step, and a moving rock
# stays under the "mouse".
# Waits: wait() counts this node's physics steps. Once this node is freed (the demo loops or
# closes), a script awaiting it never resumes: the scripts need no checks of their own.
# This node runs before everything else in its world (process_physics_priority), so a press made
# here is "just pressed" for every system that reads it in the same step.

signal stepped
signal caption_changed(text: String)

const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")
const CELL_SIZE: float = 4.0 # px, Asteroid.cell_size
const CLEAR_STEP: float = 6.0 # px a rock on the hull is moved out at a time
const MAX_CLEAR_STEPS: int = 30

var ship: RigidBody2D
var space: Node2D # Where things fly: the ship's parent
var viewport: SubViewport
var kind: int = 0 # ModuleCatalog.Kind
var type: int = 0 # The module shown
var slot_index: int = 0 # Where it's fitted on the demo ship
var tracked: Array[Node2D] = [] # What the camera keeps in view, with the ship

var _pressed: Dictionary[StringName, bool] = {}
var _aim_node: Node2D
var _aim_point := Vector2.ZERO
var _is_aiming: bool = false
var _elapsed: float = 0.0


func _init() -> void:
	process_physics_priority = -100


func _physics_process(delta: float) -> void:
	_elapsed += delta
	_push_mouse()
	stepped.emit()


func _exit_tree() -> void:
	release_all()


# --- Time


# Seconds of simulated time. Await it.
func wait(seconds: float) -> void:
	var end := _elapsed + seconds

	while _elapsed < end:
		await stepped


func say(text: String) -> void:
	caption_changed.emit(text)


# --- Input


func press(action: StringName) -> void:
	Input.action_press(action)
	_pressed[action] = true


func release(action: StringName) -> void:
	if not _pressed.has(action):
		return

	Input.action_release(action)
	_pressed.erase(action)


func release_all() -> void:
	for action in _pressed:
		Input.action_release(action)

	_pressed.clear()


# Holds the action down for `seconds`. Await it.
func hold(action: StringName, seconds: float) -> void:
	press(action)
	await wait(seconds)
	release(action)


# A short press: down for two physics steps, well under a soft point's hold time. Await it.
func tap(action: StringName) -> void:
	press(action)
	await stepped
	await stepped
	release(action)


# A soft point's use: its key arms it (the aim shows for a moment), then a click (LMB). Await it.
func use_soft_point(action: StringName) -> void:
	await tap(action)
	await wait(0.4)
	await tap(ShipSoftPoints.USE_ACTION)


# The action that uses the shown module: its hardpoint's fire action or its mount's key.
func get_use_action() -> StringName:
	if kind == ModuleCatalog.Kind.HARDPOINT:
		return get_hardpoints().get_fire_action(slot_index)

	if kind == ModuleCatalog.Kind.SOFT_POINT:
		return get_soft_points().get_action(slot_index)

	return &""


# --- Mouse


func aim_at(node: Node2D) -> void:
	_aim_node = node
	_is_aiming = true


func aim_at_point(global_point: Vector2) -> void:
	_aim_node = null
	_aim_point = global_point
	_is_aiming = true


# A point in the ship's space: "ahead and a bit to the left" stays that way as the ship turns.
func aim_ahead(ship_point: Vector2) -> void:
	aim_at_point(ship.to_global(ship_point))


func _push_mouse() -> void:
	if not _is_aiming or viewport == null:
		return

	if _aim_node != null and not is_instance_valid(_aim_node):
		_aim_node = null

	if _aim_node != null:
		_aim_point = _get_center(_aim_node)

	var motion := InputEventMouseMotion.new()
	motion.position = viewport.canvas_transform * _aim_point
	motion.global_position = motion.position
	viewport.push_input(motion, true)


# --- Things in the world


# A rock at a point of the ship's space (x ahead, y to the right). Same seed, same rock.
# has_gas: it holds gas pockets, already scanned (they show, and the straws know them).
func spawn_rock(ship_point: Vector2, radius_in_cells: int, rock_seed: int = 7, has_ore: bool = true, has_gas: bool = false) -> Asteroid:
	var rock: Asteroid = ROCK_SCENE.instantiate()
	rock.radius_in_cells = radius_in_cells
	rock.generation_seed = rock_seed
	rock.force_valuable = has_ore
	rock.valuable_chance = 1.0 if has_ore else 0.0
	rock.gas_chance = 1.0 if has_gas else 0.0
	rock.position = ship.to_global(ship_point)
	space.add_child(rock)
	rock.linear_velocity = ship.linear_velocity

	if has_gas:
		var all: Array[Vector2i] = []
		all.assign(rock.cells.keys())
		rock.mark_scanned(all)
		rock.reveal_ore_cells(all)

	track(rock)
	return rock


# A rock with a gem in it (a ruby), at a point of the ship's space. For the gem detector.
func spawn_gem_rock(ship_point: Vector2, radius_in_cells: int, rock_seed: int = 7) -> Asteroid:
	var rock: Asteroid = ROCK_SCENE.instantiate()
	rock.radius_in_cells = radius_in_cells
	rock.generation_seed = rock_seed
	rock.valuable_chance = 0.0
	rock.blueprint = rock.make_blueprint()
	rock.blueprint.gem_chance = 1.0
	rock.blueprint.ruby_share = 1.0
	rock.blueprint.build()
	rock.position = ship.to_global(ship_point)
	space.add_child(rock)
	rock.linear_velocity = ship.linear_velocity
	track(rock)
	return rock


# A rock whose surface is `gap` px from a point of the ship's space, along `direction` (ship space).
# Rocks are lumpy: the gap is measured on the rock as it came out, then the rock is moved to fit.
# Await it: it waits for the physics to check the rock is clear of the hull.
func spawn_rock_at_gap(ship_point: Vector2, direction: Vector2, gap: float, radius_in_cells: int, rock_seed: int = 7, has_ore: bool = true, has_gas: bool = false) -> Asteroid:
	direction = direction.normalized()
	var rock := spawn_rock(ship_point + direction * (gap + radius_in_cells * CELL_SIZE), radius_in_cells, rock_seed, has_ore, has_gas)
	var from := ship.to_global(ship_point)
	var outward := ship.global_transform.basis_xform(direction)

	for i in 2: # The closest point moves as the rock does: twice is close enough
		var surface_gap := rock.get_closest_point(from).distance_to(from)
		rock.global_position += outward * (gap - surface_gap)

	await _push_clear_of_ship(rock, outward)
	return rock


# Some mounts sit between wings or pods: a rock right off the mount can land on the hull. Held
# still, the rock is moved out step by step until it touches nothing of the ship. Await it.
func _push_clear_of_ship(rock: Asteroid, outward: Vector2) -> void:
	rock.freeze = true

	for i in MAX_CLEAR_STEPS:
		await stepped # The physics server knows the rock's shapes from the next step

		if not _touches_ship(rock):
			break

		rock.global_position += outward * CLEAR_STEP

	rock.freeze = false
	rock.linear_velocity = ship.linear_velocity


func _touches_ship(body: PhysicsBody2D) -> bool:
	var space_state := ship.get_world_2d().direct_space_state

	for child in ship.get_children():
		var collision := child as CollisionShape2D

		if collision == null or collision.shape == null or collision.disabled:
			continue

		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = collision.shape
		query.transform = collision.global_transform
		query.exclude = [ship.get_rid()]

		for hit in space_state.intersect_shape(query, 8):
			if hit["collider"] == body:
				return true

	return false


# A loose chunk of given cells (cell -> CellMaterials.Id), at a point of the ship's space.
func spawn_chunk(chunk_cells: Dictionary[Vector2i, int], ship_point: Vector2) -> Asteroid:
	var chunk: Asteroid = ROCK_SCENE.instantiate()
	chunk.cells = chunk_cells
	chunk.ore_type = _first_ore(chunk_cells)
	var spot := ship.to_global(ship_point)
	chunk.position = spot
	chunk.rotation = ship.rotation
	space.add_child(chunk)
	chunk.global_position += spot - chunk.get_global_center() # Its cells start at its origin: centre them on the spot
	chunk.linear_velocity = ship.linear_velocity
	return chunk


# A block of `size` cells, `material` everywhere but a ring of `rim` around it, for chunks.
static func make_cells(size: Vector2i, material: int, rim: int = CellMaterials.Id.SOFT_ROCK) -> Dictionary[Vector2i, int]:
	var result: Dictionary[Vector2i, int] = {}

	for x in size.x:
		for y in size.y:
			var is_edge := x == 0 or y == 0 or x == size.x - 1 or y == size.y - 1
			result[Vector2i(x, y)] = rim if is_edge else material

	return result


# Puts a chunk straight into the hold, behind the doors, where the rooms pick it up. Holds differ a
# lot (the Sparrowhawk's takes 3 x 3 cells, the Collier's a boulder): the chunk is cut down to fit.
func drop_in_hold(size: Vector2i, material: int, rim: int = CellMaterials.Id.SOFT_ROCK) -> Asteroid:
	var hangar := ship.get_node_or_null("Hangar") as Hangar

	if hangar == null:
		return null

	var hold_rect := hangar.get_hold_rect()
	var room := Vector2i((hold_rect.size / CELL_SIZE).floor()) - Vector2i.ONE
	size = size.clamp(Vector2i.ONE, room.max(Vector2i.ONE))

	if size.x < 3 or size.y < 3:
		rim = material # Too small for a rim: all of it is the material shown

	return spawn_chunk(make_cells(size, material, rim), hold_rect.get_center())


func track(node: Node2D) -> void:
	if not tracked.has(node):
		tracked.append(node)


func untrack(node: Node2D) -> void:
	tracked.erase(node)


# --- The ship's systems


func get_hardpoints() -> ShipHardpoints:
	return ship.get_node("Hardpoints") as ShipHardpoints


func get_soft_points() -> ShipSoftPoints:
	return ship.get_node("SoftPoints") as ShipSoftPoints


func get_rooms() -> ShipRooms:
	return ship.get_node("Rooms") as ShipRooms


func get_weapon() -> HardpointWeapon:
	return get_hardpoints().get_weapon(slot_index)


func get_module() -> SoftPoint:
	return get_soft_points().get_module(slot_index)


func get_room() -> Room:
	return get_rooms().get_room(slot_index)


# The slot's position, in the ship's space: where the shown module sits.
func get_slot_point() -> Vector2:
	var node: Node2D = null

	match kind:
		ModuleCatalog.Kind.HARDPOINT:
			node = get_hardpoints().slots[slot_index]
		ModuleCatalog.Kind.SOFT_POINT:
			node = get_soft_points().mounts[slot_index]
		ModuleCatalog.Kind.ROOM:
			node = get_room()

	return ship.to_local(node.global_position) if node != null else Vector2.ZERO


# Which side of the ship the slot is on: -1 left, 1 right, 0 on the axis.
func get_slot_side() -> float:
	var point := get_slot_point()

	if absf(point.y) < 4.0:
		return 0.0

	return signf(point.y)


static func _get_center(node: Node2D) -> Vector2:
	if node is Asteroid:
		return (node as Asteroid).get_global_center()

	return node.global_position


static func _first_ore(chunk_cells: Dictionary[Vector2i, int]) -> int:
	for cell in chunk_cells:
		if CellMaterials.is_valuable_ore(chunk_cells[cell]):
			return chunk_cells[cell]

	return CellMaterials.Id.IRON
