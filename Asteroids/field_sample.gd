class_name FieldSample
extends Control

# One material as the player meets it in space, for the field notes (FieldNotesTab, OfficePanel):
# a small chunk of rock with the material in it, painted by AsteroidLook and drawn with the asteroid
# shader, so metal sheen and gem glints look exactly as they do out there. It turns slowly.
# - Rocks: mostly that rock, with a few patches of the other.
# - Ores and ice: a vein of it in the rock, already seen.
# - Gems: a stone near the middle, already seen.
# Everything comes from a seed made of the material id: the same sample every time.
# The chunk is small enough to be all "band" (no darker core), like the chunks that come off a rock.

const CELL_SIZE: float = 4.0 # Same as Asteroid
const RADIUS: float = 7.0 # Cells
const STRETCH: float = 1.2 # Length / width
const ROUGHNESS: float = 0.28
const ORE_SHARE: float = 0.22 # Share of the cells that are ore, in an ore sample
const GEM_CELLS: int = 8
const MINOR_ROCK: float = 0.4 # Rock noise above this is the other rock, in a rock sample (~20%)
const SPIN_SPEED: float = 0.22 # rad/s
const BACKGROUND := Color(0.02, 0.025, 0.04)
const STAR_COLOR := Color(0.8, 0.85, 1.0, 0.5)
const STAR_COUNT: int = 14

var material_id: int

var _rock: SampleRock
var _stars: Array[Vector2] = [] # 0..1 in the control


func _init(id: int, side: float = 200.0) -> void:
	material_id = id
	custom_minimum_size = Vector2(side, side)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS # The ship menu pauses the game: keep turning

	var rng := RandomNumberGenerator.new()
	rng.seed = hash([id, "field sample stars"])

	for i in STAR_COUNT:
		_stars.append(Vector2(rng.randf(), rng.randf()))

	_rock = SampleRock.new()
	_rock.process_mode = Node.PROCESS_MODE_ALWAYS
	_rock.rotation = rng.randf() * TAU
	add_child(_rock)
	_rock.build(_make_cells(id), hash([id, "field sample look"]))
	resized.connect(_place_rock)


func _ready() -> void:
	_place_rock()


func _process(delta: float) -> void:
	_rock.rotation = wrapf(_rock.rotation + SPIN_SPEED * delta, 0.0, TAU)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)

	for star in _stars:
		draw_rect(Rect2((star * size).floor(), Vector2(2.0, 2.0)), STAR_COLOR)


# Centred, at the biggest whole scale that fits whatever way it turns: pixels stay square.
func _place_rock() -> void:
	_rock.position = (size * 0.5).floor()
	var diameter := (_rock.reach + 1.0) * 2.0 * CELL_SIZE # +1: the outline
	var fit := floorf(minf(size.x, size.y) / diameter)
	_rock.scale = Vector2.ONE * maxf(fit, 1.0)
	queue_redraw()


# A lumpy, slightly long chunk of rock around (0, 0), with the material in it.
func _make_cells(id: int) -> Dictionary[Vector2i, int]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([id, "field sample"])
	var shape_noise := FastNoiseLite.new()
	shape_noise.seed = rng.randi()
	shape_noise.frequency = 0.6
	var rock_noise := FastNoiseLite.new()
	rock_noise.seed = rng.randi()
	rock_noise.frequency = 0.16

	var cells: Dictionary[Vector2i, int] = {}
	var reach := ceili(RADIUS * STRETCH * (1.0 + ROUGHNESS))

	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			var point := Vector2(x, y) + Vector2(0.5, 0.5)
			var direction := point.normalized() if point.length() > 0.01 else Vector2.RIGHT
			var edge := RADIUS * (1.0 + ROUGHNESS * shape_noise.get_noise_2dv(direction * 3.0))

			if Vector2(point.x / STRETCH, point.y).length() > edge:
				continue

			var value := rock_noise.get_noise_2d(x, y)
			var rock := CellMaterials.Id.TOUGH_ROCK if value > 0.0 else CellMaterials.Id.SOFT_ROCK

			if id == CellMaterials.Id.SOFT_ROCK:
				rock = CellMaterials.Id.TOUGH_ROCK if value > MINOR_ROCK else CellMaterials.Id.SOFT_ROCK
			elif id == CellMaterials.Id.TOUGH_ROCK:
				rock = CellMaterials.Id.SOFT_ROCK if value > MINOR_ROCK else CellMaterials.Id.TOUGH_ROCK

			cells[Vector2i(x, y)] = rock

	if CellMaterials.is_gem(id):
		_grow_into(cells, _closest_cell(cells, Vector2.ZERO), GEM_CELLS, id, rng)
	elif CellMaterials.is_ore(id):
		var start := Vector2.from_angle(rng.randf() * TAU) * RADIUS * 0.35
		_grow_into(cells, _closest_cell(cells, start), roundi(cells.size() * ORE_SHARE), id, rng)

	return cells


func _closest_cell(cells: Dictionary[Vector2i, int], point: Vector2) -> Vector2i:
	var best := Vector2i.ZERO
	var best_distance := INF

	for cell in cells:
		var distance := Vector2(cell).distance_squared_to(point)

		if distance < best_distance:
			best_distance = distance
			best = cell

	return best


# A compact, irregular blob of `count` cells of `id`, grown from `start` in random directions.
func _grow_into(cells: Dictionary[Vector2i, int], start: Vector2i, count: int, id: int, rng: RandomNumberGenerator) -> void:
	var taken: Dictionary[Vector2i, bool] = { start: true }
	var frontier: Array[Vector2i] = [start]
	var placed := 0

	while placed < count and not frontier.is_empty():
		var cell: Vector2i = frontier.pop_at(rng.randi_range(0, frontier.size() - 1))
		cells[cell] = id
		placed += 1

		for offset in Asteroid.NEIGHBOURS:
			var neighbour := cell + offset

			if cells.has(neighbour) and not taken.has(neighbour):
				taken[neighbour] = true
				frontier.append(neighbour)


# The chunk itself: a Node2D, so the shader sees its turn (the sheen moves as it spins, like in space).
class SampleRock:
	extends Node2D

	var look: AsteroidLook
	var reach: float = 0.0 # Cells, from (0, 0) to the far corner of the farthest cell


	func build(cells: Dictionary[Vector2i, int], look_seed: int) -> void:
		var revealed: Dictionary[Vector2i, bool] = {}
		var band: Dictionary[Vector2i, bool] = {}

		for cell in cells:
			band[cell] = true
			reach = maxf(reach, (Vector2(cell) + Vector2(0.5, 0.5)).length() + 0.71)

			if CellMaterials.is_hidden_when_buried(cells[cell]):
				revealed[cell] = true

		look = AsteroidLook.new(cells.keys(), look_seed)
		look.paint_all(cells, revealed, [], 1.0, 1.0)
		look.fill_cells(cells, band)
		look.create_gpu_resources()
		look.set_shades(Color(0.06, 0.055, 0.07), 0.6, 0.72) # Asteroid's defaults
		look.set_draw_rect(look.get_draw_rect(CELL_SIZE))
		material = look.material
		queue_redraw()


	func _draw() -> void:
		draw_texture_rect(look.get_texture(), look.get_draw_rect(CELL_SIZE), false)
