extends Node

# Test run for the shiny materials (platinum, gems) and the specimen room.
# Run this scene on its own ("Run Specific Scene", or F6 with it open). It changes nothing in
# main.tscn or in how the game normally starts.
#
# It builds main.tscn as a plain test run, with these changes made before it enters the tree:
# - the Bucket's rooms are TEST_LAYOUT (a specimen room in the big middle slot);
# - a second hardpoint pair on the same mounts (Tab to switch): basic scanner and precision scanner,
#   next to the usual laser and drill;
# - the loadout from the save isn't applied, so that layout stays.
# Then it hands over to it (change_scene_to_node): main is the current scene, as in any run.
# Once the clamps have let the ship go and the player has stopped (X), RockSpawner puts a platinum rock and
# one rock per gem in front of it, with ore and stones on their surface, loose gem pebbles small
# enough for the mouth, and farther ahead a rock with both gems buried in its core, for the scanners.

const MAIN_SCENE: String = "res://main.tscn"
const TEST_LAYOUT: Array[Room.Type] = [Room.Type.ORE_BIN, Room.Type.SPECIMEN, Room.Type.FUEL_TANK]
const TEST_HARDPOINTS: Array[HardpointWeapon.Type] = [
	HardpointWeapon.Type.LASER,
	HardpointWeapon.Type.DRILL,
	HardpointWeapon.Type.SCANNER,
	HardpointWeapon.Type.PRECISION_SCANNER,
]


func _ready() -> void:
	var main: Node = load(MAIN_SCENE).instantiate()
	(main.get_node("RunLink") as RunLink).use_loadout_in_test_runs = false
	(main.get_node("Player/Rooms") as ShipRooms).starting_layout = TEST_LAYOUT
	_add_scanner_pair(main.get_node("Player/Hardpoints") as ShipHardpoints)

	var spawner := RockSpawner.new()
	spawner.ship = main.get_node("Player") as RigidBody2D
	spawner.dispatch = main.get_node("MothershipDispatch") as MothershipDispatch
	main.add_child(spawner)

	get_tree().change_scene_to_node.call_deferred(main)


# Two more mounts on the same spots as the first pair: ShipHardpoints makes a pair of every two.
func _add_scanner_pair(hardpoints: ShipHardpoints) -> void:
	var mounts: Array[Node2D] = []

	for child in hardpoints.get_children():
		if child is Node2D:
			mounts.append(child)

	for i in 2:
		var mount := Node2D.new()
		mount.name = "TestScannerMount%d" % i
		mount.position = mounts[i].position
		hardpoints.add_child(mount)

	hardpoints.starting_layout = TEST_HARDPOINTS


class RockSpawner:
	extends Node

	const ASTEROID_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")
	const SPAWN_SPEED: float = 10.0 # px/s: the rocks appear, at rest, once the ship is this slow
	const AHEAD: float = 320.0 # px in front of the nose
	const SPACING: float = 260.0 # px between the rocks, across
	const PEBBLES_PER_GEM: int = 3

	var ship: RigidBody2D
	var dispatch: MothershipDispatch

	var _has_left_bay: bool = false
	var _is_done: bool = false


	func _ready() -> void:
		_watch_mothership.call_deferred() # The dispatch makes the train in a deferred call of its own


	func _watch_mothership() -> void:
		for child in get_parent().get_children():
			if child is Mothership:
				(child as Mothership).player_left_bay.connect(_on_left_bay)


	func _on_left_bay() -> void:
		_has_left_bay = true
		dispatch.message.emit("Test: stop the ship (X), the test rocks appear in front of you")


	func _physics_process(_delta: float) -> void:
		if _is_done or not _has_left_bay:
			return

		if ship.linear_velocity.length() < SPAWN_SPEED:
			_spawn()


	func _spawn() -> void:
		_is_done = true
		var forward := ship.global_transform.x
		var across := forward.orthogonal()
		var front := ship.global_position + forward * AHEAD

		_add_rock(make_rock(18.0, CellMaterials.Id.PLATINUM, 7, 2.6, 11), CellMaterials.Id.PLATINUM, front)

		var gems: Array[int] = [CellMaterials.Id.TANZANITE, CellMaterials.Id.RUBY]
		var sides: Array[float] = [1.0, -1.0]

		for i in gems.size():
			var at := front + across * SPACING * sides[i]
			_add_rock(make_rock(12.0, gems[i], 2, 2.2, 23 + i), CellMaterials.Id.GOLD, at)

			for p in PEBBLES_PER_GEM:
				var offset := across * (p - 1) * 45.0 - forward * 110.0
				_add_rock(make_pebble(gems[i], 40 + i * 10 + p), CellMaterials.Id.GOLD, at + offset)

		_add_rock(make_buried(14.0, 31), CellMaterials.Id.GOLD, front + forward * SPACING * 1.4)
		dispatch.message.emit("Test: platinum ahead, tanzanite and ruby on the sides, loose stones in front of them")
		dispatch.message.emit("Test: past the platinum, a rock with buried gems. Tab for the scanners")


	func _add_rock(cells: Dictionary[Vector2i, int], ore_type: int, at: Vector2) -> void:
		var rock: Asteroid = ASTEROID_SCENE.instantiate()
		rock.cells = cells
		rock.ore_type = ore_type
		rock.look_seed = randi()
		rock.position = at
		get_parent().add_child(rock)


	# A lumpy rock of tough and soft patches, with `clusters` patches of `find` on its surface
	# (in the visible band: seen from the start).
	static func make_rock(radius: float, find: int, clusters: int, cluster_radius: float, rock_seed: int) -> Dictionary[Vector2i, int]:
		var cells := _make_body(radius, rock_seed)

		for i in clusters:
			var angle := TAU * i / clusters + 0.3
			var center := Vector2.from_angle(angle) * (radius - 2.0)

			for cell in cells.keys():
				if Vector2(cell).distance_to(center) <= cluster_radius:
					cells[cell] = find

		return cells


	# A small chunk (well under the mouth's limit) with a stone in the middle.
	static func make_pebble(gem: int, rock_seed: int) -> Dictionary[Vector2i, int]:
		var cells := _make_body(3.4, rock_seed)

		for cell in cells.keys():
			if Vector2(cell).length() <= 1.6:
				cells[cell] = gem

		return cells


	# A plain-looking rock with an tanzanite and a ruby deep in its core, out of sight.
	static func make_buried(radius: float, rock_seed: int) -> Dictionary[Vector2i, int]:
		var cells := _make_body(radius, rock_seed)
		var stones: Dictionary[int, Vector2] = { CellMaterials.Id.TANZANITE: Vector2(-3.0, 0.0), CellMaterials.Id.RUBY: Vector2(3.0, 0.0) }

		for gem in stones:
			for cell in cells.keys():
				if Vector2(cell).distance_to(stones[gem]) <= 1.8:
					cells[cell] = gem

		return cells


	static func _make_body(radius: float, rock_seed: int) -> Dictionary[Vector2i, int]:
		var noise := FastNoiseLite.new()
		noise.seed = rock_seed
		noise.frequency = 0.12
		var cells: Dictionary[Vector2i, int] = {}
		var reach := ceili(radius * 1.25)

		for y in range(-reach, reach + 1):
			for x in range(-reach, reach + 1):
				var at := Vector2(x, y)
				var edge := radius * (1.0 + 0.15 * sin(at.angle() * 3.0 + rock_seed))

				if at.length() <= edge:
					cells[Vector2i(x, y)] = CellMaterials.Id.TOUGH_ROCK if noise.get_noise_2d(x, y) > 0.0 else CellMaterials.Id.SOFT_ROCK

		return cells
