class_name WreckSalvage
extends RefCounted

# A wreck: an Asteroid whose cells come from a hull (WreckTemplate) instead of rock.
# Frame cells are hull plating (CellMaterials.Id.HULL_PLATE). Inside each part, some cells are
# salvage (CellMaterials.SALVAGE), picked from that part's kind: rooms hold electronics, plasma
# cells and capacitor banks; cockpits nav cores, comms arrays and flight computers; thrusters drive
# motors, turbopumps and injectors; mounts actuators, servo winches and magnetic coils.
# Salvage is hidden inside the hull, like buried ore, until a cut exposes it.
#
# One WreckSalvage per wreck. Its chunks share it: they keep the wreck's cell coordinates, so
# part_of_cell and the paint still apply to them. Everything here comes from the hull, the seed,
# the condition and the richness: a saved wreck only stores those four (to_dict).
#
# Modules: each part of a wreck was a module of its hull (get_module_info: a room, a hardpoint or
# soft point, an engine nozzle, the cockpit's computer), with a condition rolled from the wreck's
# condition (CONDITION_RANGES, part_conditions). It shows as wear on the part's paint.
# A module is whole while none of its cells are missing or mangled (is_part_complete): only then can
# it be fitted (spares) once home. To get it home it has to be towed (net, rock bolter) or kept in a
# specimen room; the Parting beam frees it from the hull. extract_modules() says what a body brings
# home: its modules, and the rest (frame salvage, plating) as ore.
# The frame between the modules holds a little salvage too (FRAME_FILL), cable runs and crates:
# plain salvage, valued as below.
# Appraisal (AppraisalScanner): once appraised, a wreck and its pieces show their modules' outlines
# (AppraisalOverlay) and the hover readout lists them.
#
# What salvage is worth, by how it's taken out:
# - whole: a part brought home in one piece (specimen room, net, rock bolter, the Parting beam)
#   sells at full value. A piece of a part sells for less: each unit is worth
#   GRIND_KEEP ^ (share of the part that's missing) (get_part_factor). Missing half: 55 %.
# - torn off by the drill, a projectile or charges, or ground: most of it is wrecked. Each salvage
#   cell keeps its value with a GRIND_KEEP chance, otherwise it's plating (mangle,
#   get_ground_material). Ground parts are worth 30 % on average, never more than a piece kept whole.
# - smelted: CellMaterials.get_parts_yield, between the two.
# Cutting around a part with the laser or drones costs nothing. Cutting through it does: the cells
# it destroys are missing from that part.
#
# Conditions:
# - LIT: emergency lights still blink. Whole, so worth the most, but its plasma cells are live:
#   while the wreck is in one piece (Asteroid.is_live), destroying or tearing out a plasma cell may
#   make it pop (on_volatile_lost): a small blast that shoves the ship, chips its parts and takes a
#   bite out of the wreck. An annoyance, never lethal (ShipDamage.take_blast). A piece cut off is safe.
# - DARK: no life signs. Stripped: less salvage, and the hull is duller.
# - GUTTED: one to three parts are gone, torn out with the plating around them.
# - BLASTED: holes with scorched edges, and a few parts float around the hull (spawn).

enum Condition { LIT, DARK, GUTTED, BLASTED } # Saves store them as numbers: new ones go at the end

const ASTEROID_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")
const LIGHTS_SCRIPT: Script = preload("res://Asteroids/Wrecks/wreck_lights.gd")
const CONDITION_NAMES: Array[String] = ["Lit", "Dark", "Gutted", "Blasted"]
const CONDITION_WEIGHTS: Array[float] = [0.3, 0.3, 0.22, 0.18]
const GRIND_KEEP: float = 0.3 # Share of salvage that survives a tool tearing it out or the grinder (by chance, cell by cell)
const TRACE_ORE: int = CellMaterials.Id.IRON # Plating sells as traces of this, like rock (Asteroid.ore_type)

# What each kind of part holds: CellMaterials.Id -> weight.
const PART_LOOT: Array[Dictionary] = [
	{ CellMaterials.Id.ELECTRONICS: 4.0, CellMaterials.Id.PLASMA_CELL: 2.0, CellMaterials.Id.CAPACITOR_BANK: 3.0 }, # ROOM
	{ CellMaterials.Id.NAV_CORE: 2.0, CellMaterials.Id.COMMS_ARRAY: 3.0, CellMaterials.Id.FLIGHT_COMPUTER: 3.0 }, # COCKPIT
	{ CellMaterials.Id.DRIVE_MOTOR: 3.0, CellMaterials.Id.TURBOPUMP: 2.0, CellMaterials.Id.INJECTOR: 3.0 }, # THRUSTER
	{ CellMaterials.Id.ACTUATOR: 3.0, CellMaterials.Id.SERVO_WINCH: 3.0, CellMaterials.Id.MAG_COIL: 2.0 }, # MOUNT
]
const PART_FILL: Array[float] = [0.14, 0.32, 0.32, 0.32] # Share of a part's cells that are salvage, at richness 1. By PartKind
const MAX_FILL: float = 0.75
const DARK_FILL_FACTOR: float = 0.5 # A dark wreck was picked over
const MIN_CLUSTER: int = 2 # Salvage comes in clumps of one material
const MAX_CLUSTER: int = 7
const DARK_HULL_SHADE: float = 0.8
const MAX_SCORCH: float = 0.65

const POP_CHANCE: float = 0.35 # Per plasma cell lost on a lit wreck
const POP_RADIUS_CELLS: float = 3.0 # Cells of the wreck the pop destroys around the plasma cell
const POP_REACH: float = 110.0 # px. Bodies closer than this get pushed
const POP_KICK: float = 70.0 # px/s added to the ship at the blast, less farther away
const POP_HULL_SHARE: float = 0.03 # Of the ship's max hull, at the blast
const POP_PART_DAMAGE: float = 25.0 # PartHealth points, at the blast
const POP_COLOR := Color(0.95, 0.4, 0.85)
const FRAME_FILL: float = 0.05 # Share of the frame's own cells (outside every part) that are salvage, at richness 1
# Module condition by wreck condition (Condition order): [lowest, highest].
const CONDITION_RANGES: Array[Vector2] = [Vector2(0.4, 1.0), Vector2(0.2, 0.8), Vector2(0.05, 0.6), Vector2(0.05, 0.5)]
const WEAR_RUST := Color(0.42, 0.22, 0.1)
const WEAR_SCRATCH := Color(0.72, 0.7, 0.66)

var template: WreckTemplate
var hull_id: StringName
var wreck_seed: int = 0
var condition: int = Condition.LIT
var richness: float = 1.0
var part_of_cell: Dictionary[Vector2i, int] = {} # Cells that belong to a part. Plain frame cells aren't in it
var part_cells: PackedInt32Array = PackedInt32Array() # Cells each part had when the wreck was made: what "missing" counts from
var floating_parts: Array[int] = [] # BLASTED: parts that drift apart from the hull (spawn)
var light_cells: Array[Vector2i] = [] # LIT: where the emergency lights blink
var scorch: Dictionary[Vector2i, float] = {} # Texel -> how much darker, around a blast hole
var part_conditions: PackedFloat32Array = PackedFloat32Array() # Each part's module condition, 0..1. From the seed
var mangled: Dictionary[Vector2i, bool] = {} # Salvage cells a tool wrecked into plating: their module isn't whole any more. Saved
var appraised: bool = false # An appraisal scanner went over this wreck or a piece of it. Saved
var core_read: bool = false # Its data core was read (DataCore): it gives no second lead. Saved

var _popping: bool = false
var _module_names: PackedStringArray = PackedStringArray() # By part, see get_module_name(). Built on first use
var _module_info: Array[Dictionary] = [] # By part: { kind, type, slot, is_main }, see get_module_info(). Built with the names


# --- Making a wreck


# A wreck in space: its body, already added to `parent` at `at`, turning and drifting slowly.
# depth: 0 at the belt's edge, 1 at its deepest. Null if the hull has no baked template.
static func spawn(parent: Node, at: Vector2, id: StringName, seed_value: int, depth: float) -> Asteroid:
	var rolls := RandomNumberGenerator.new()
	rolls.seed = hash(seed_value + 17)
	var picked := rolls.rand_weighted(PackedFloat32Array(CONDITION_WEIGHTS))
	var rich := lerpf(0.8, 1.4, clampf(depth, 0.0, 1.0)) * rolls.randf_range(0.85, 1.15)
	var made := create(id, seed_value, picked, rich)

	if made.is_empty():
		return null

	var salvage: WreckSalvage = made.salvage
	var rock := salvage.make_body(made.cells)
	rock.position = at
	rock.rotation = rolls.randf_range(-PI, PI)
	rock.angular_velocity = rolls.randf_range(-0.04, 0.04)
	rock.linear_velocity = Vector2.from_angle(rolls.randf_range(-PI, PI)) * rolls.randf_range(0.0, 3.0)
	parent.add_child(rock)
	salvage.set_adrift(rock, rolls)
	return rock


# A hull for a wreck at this depth (0..1): small hulls near the surface, medium ones mid-belt, large
# ones deep. Only hulls with a baked template. &"" if there are none.
static func pick_hull(depth: float, rolls: RandomNumberGenerator) -> StringName:
	var size_weights := [maxf(0.05, 1.0 - 1.6 * depth), maxf(0.05, 1.0 - absf(depth - 0.45) * 1.6), maxf(0.0, (depth - 0.35) * 2.0)]
	var ids: Array[StringName] = []
	var weights := PackedFloat32Array()

	for hull in Edition.get_hulls(GameState.ECONOMY):
		var hull_template := WreckTemplate.load_for(hull.id)

		if hull_template == null:
			continue

		ids.append(hull.id)
		weights.append(size_weights[clampi(hull_template.size_class, 0, 2)])

	if ids.is_empty():
		return &""

	return ids[rolls.rand_weighted(weights)]


# { "salvage": WreckSalvage, "cells": Dictionary[Vector2i, int] }. Empty if the hull has no template.
static func create(id: StringName, seed_value: int, picked_condition: int, picked_richness: float) -> Dictionary:
	var hull_template := WreckTemplate.load_for(id)

	if hull_template == null:
		push_warning("WreckSalvage: no template for %s. Run _tools/wreck_bake.tscn" % id)
		return {}

	var salvage := WreckSalvage.new()
	salvage.template = hull_template
	salvage.hull_id = id
	salvage.wreck_seed = seed_value
	salvage.condition = picked_condition
	salvage.richness = picked_richness
	var cells := salvage._generate()
	return { "salvage": salvage, "cells": cells }


# A body for these cells, not in the tree yet.
func make_body(cells: Dictionary[Vector2i, int]) -> Asteroid:
	var rock := ASTEROID_SCENE.instantiate() as Asteroid
	rock.cells = cells
	rock.salvage = self
	rock.ore_type = TRACE_ORE
	rock.look_seed = wreck_seed
	rock.visible_depth = 1 # Salvage shows once its cell is on the surface
	rock.is_live = condition == Condition.LIT
	rock.was_cut = true # Not a field rock: the field must never swap it for a blueprint
	return rock


# After the wreck is in the tree: lights for a lit one, floating parts for a blasted one.
func set_adrift(rock: Asteroid, rolls: RandomNumberGenerator) -> void:
	if condition == Condition.LIT:
		add_lights(rock)

	for part in floating_parts:
		var piece: Array[Vector2i] = []

		for cell in rock.cells:
			if part_of_cell.get(cell, -1) == part:
				piece.append(cell)

		if piece.is_empty() or piece.size() >= rock.cells.size():
			continue

		var away := (rock.get_part_global_center(piece) - rock.get_global_center()).normalized()
		var drift := away.rotated(rolls.randf_range(-0.6, 0.6)) * rolls.randf_range(4.0, 12.0)
		rock.detach_cells(piece, rock.linear_velocity + drift)


func add_lights(rock: Asteroid) -> void:
	var lights := Node2D.new()
	lights.set_script(LIGHTS_SCRIPT)
	lights.name = "WreckLights"
	rock.add_child(lights)


func _generate() -> Dictionary[Vector2i, int]:
	var rolls := RandomNumberGenerator.new()
	rolls.seed = hash(wreck_seed)
	var cells := _rasterize()
	var part_lists := _list_parts(cells)
	part_cells.resize(template.get_part_count())

	for part in part_lists.size():
		part_cells[part] = part_lists[part].size() # Before any damage: a part that lost cells isn't a whole module

	_roll_conditions()

	if condition == Condition.GUTTED:
		_gut(cells, part_lists, rolls)

	var fill_factor := richness * (DARK_FILL_FACTOR if condition == Condition.DARK else 1.0)

	for part in part_lists.size():
		if not part_lists[part].is_empty():
			_fill_part(cells, part_lists[part], template.part_kinds[part], fill_factor, rolls)

	_fill_frame(cells, fill_factor, rolls)

	if condition == Condition.BLASTED:
		_blast(cells, part_lists, rolls)
	elif condition == Condition.LIT:
		_place_lights(cells, rolls)

	return cells


# Every cell with at least half its texels on the hull is plating, for now.
func _rasterize() -> Dictionary[Vector2i, int]:
	var cells: Dictionary[Vector2i, int] = {}
	var first_cell := Vector2i(floori(template.origin.x / 2.0), floori(template.origin.y / 2.0))
	var end := template.origin + template.art.get_size()
	var last_cell := Vector2i(floori((end.x - 1) / 2.0), floori((end.y - 1) / 2.0))

	for y in range(first_cell.y, last_cell.y + 1):
		for x in range(first_cell.x, last_cell.x + 1):
			var cell := Vector2i(x, y)
			var filled := 0
			var votes: Dictionary[int, int] = {}

			for offset in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var texel: Vector2i = cell * 2 + offset

				if template.get_texel(texel).a < 0.5:
					continue

				filled += 1
				var part := template.get_texel_part(texel)

				if part >= 0:
					votes[part] = votes.get(part, 0) + 1

			if filled < 2:
				continue

			cells[cell] = CellMaterials.Id.HULL_PLATE
			var best := -1

			for part in votes:
				if best < 0 or votes[part] > votes[best]:
					best = part

			if best >= 0:
				part_of_cell[cell] = best

	return cells


func _list_parts(cells: Dictionary[Vector2i, int]) -> Array[Array]:
	var lists: Array[Array] = []

	for _i in template.get_part_count():
		lists.append([])

	for cell in cells:
		if part_of_cell.has(cell):
			lists[part_of_cell[cell]].append(cell)

	for list in lists:
		list.sort() # Dictionary order isn't something to build a seed on

	return lists


# GUTTED: a few parts torn out, with ragged plating around the holes.
func _gut(cells: Dictionary[Vector2i, int], part_lists: Array[Array], rolls: RandomNumberGenerator) -> void:
	var candidates: Array[int] = []

	for part in part_lists.size():
		if part_lists[part].size() >= 4:
			candidates.append(part)

	if candidates.size() < 2:
		return

	var count := mini(rolls.randi_range(1, 3), candidates.size() - 1)

	for _i in count:
		var part: int = candidates.pop_at(rolls.randi_range(0, candidates.size() - 1))

		for cell: Vector2i in part_lists[part]:
			_tear_around(cells, cell, rolls.randf_range(0.5, 2.2))

		part_lists[part].clear()

	for part in part_lists.size():
		part_lists[part] = part_lists[part].filter(func(cell: Vector2i) -> bool: return cells.has(cell))


func _tear_around(cells: Dictionary[Vector2i, int], center: Vector2i, radius: float) -> void:
	var reach := ceili(radius)

	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			if Vector2(x, y).length() <= radius:
				cells.erase(center + Vector2i(x, y))


func _fill_part(cells: Dictionary[Vector2i, int], part_list: Array, kind: int, fill_factor: float, rolls: RandomNumberGenerator) -> void:
	var target := roundi(part_list.size() * minf(PART_FILL[kind] * fill_factor, MAX_FILL))

	if target <= 0:
		return

	var loot: Dictionary = PART_LOOT[kind]
	var materials: Array = loot.keys()
	var weights := PackedFloat32Array(loot.values())
	var in_part: Dictionary[Vector2i, bool] = {}
	var inside: Array[Vector2i] = [] # Away from the surface: salvage shouldn't stud the outside of the hull

	for cell: Vector2i in part_list:
		in_part[cell] = true

	for cell: Vector2i in part_list:
		if _is_inside(cells, cell):
			inside.append(cell)

	var seeds: Array[Vector2i] = []

	if inside.size() >= target:
		seeds = inside
	else:
		seeds.assign(part_list)

	var placed := 0
	var tries := 0

	while placed < target and tries < target * 4:
		tries += 1
		var start: Vector2i = seeds[rolls.randi_range(0, seeds.size() - 1)]

		if cells[start] != CellMaterials.Id.HULL_PLATE:
			continue

		var material_id: int = materials[rolls.rand_weighted(weights)]
		var size := mini(rolls.randi_range(MIN_CLUSTER, MAX_CLUSTER), target - placed)
		var queue: Array[Vector2i] = [start]

		while not queue.is_empty() and size > 0:
			var cell: Vector2i = queue.pop_front()

			if not in_part.has(cell) or cells.get(cell, -1) != CellMaterials.Id.HULL_PLATE:
				continue

			cells[cell] = material_id
			placed += 1
			size -= 1

			for step in Asteroid.NEIGHBOURS:
				if rolls.randf() < 0.75:
					queue.append(cell + step)


# A few clumps of salvage in the frame, outside every part: cable runs, crates. Any kind of part.
func _fill_frame(cells: Dictionary[Vector2i, int], fill_factor: float, rolls: RandomNumberGenerator) -> void:
	var frame: Array[Vector2i] = []

	for cell in cells:
		if not part_of_cell.has(cell) and cells[cell] == CellMaterials.Id.HULL_PLATE and _is_inside(cells, cell):
			frame.append(cell)

	frame.sort()
	var target := roundi(frame.size() * minf(FRAME_FILL * fill_factor, MAX_FILL))

	if target <= 0:
		return

	var in_frame: Dictionary[Vector2i, bool] = {}

	for cell in frame:
		in_frame[cell] = true

	var placed := 0
	var tries := 0

	while placed < target and tries < target * 4:
		tries += 1
		var start: Vector2i = frame[rolls.randi_range(0, frame.size() - 1)]

		if cells[start] != CellMaterials.Id.HULL_PLATE:
			continue

		var loot: Dictionary = PART_LOOT[rolls.randi_range(0, PART_LOOT.size() - 1)]
		var material_id: int = loot.keys()[rolls.rand_weighted(PackedFloat32Array(loot.values()))]
		var size := mini(rolls.randi_range(MIN_CLUSTER, MAX_CLUSTER - 3), target - placed)
		var queue: Array[Vector2i] = [start]

		while not queue.is_empty() and size > 0:
			var cell: Vector2i = queue.pop_front()

			if not in_frame.has(cell) or cells.get(cell, -1) != CellMaterials.Id.HULL_PLATE:
				continue

			cells[cell] = material_id
			placed += 1
			size -= 1

			for step in Asteroid.NEIGHBOURS:
				if rolls.randf() < 0.6:
					queue.append(cell + step)


# Each part's module condition, from the seed and the wreck's condition (CONDITION_RANGES).
func _roll_conditions() -> void:
	var rolls := RandomNumberGenerator.new()
	rolls.seed = hash(wreck_seed + 211)
	var span: Vector2 = CONDITION_RANGES[clampi(condition, 0, CONDITION_RANGES.size() - 1)]
	part_conditions.resize(template.get_part_count())

	for part in part_conditions.size():
		part_conditions[part] = snappedf(rolls.randf_range(span.x, span.y), 0.01)


func _is_inside(cells: Dictionary[Vector2i, int], cell: Vector2i) -> bool:
	for step in Asteroid.NEIGHBOURS:
		if not cells.has(cell + step):
			return false

	return true


# BLASTED: blast holes with scorched rims, and a few small parts adrift.
func _blast(cells: Dictionary[Vector2i, int], part_lists: Array[Array], rolls: RandomNumberGenerator) -> void:
	var cell_list: Array[Vector2i] = []
	cell_list.assign(cells.keys())
	cell_list.sort()
	var holes := rolls.randi_range(2, 5)

	for _i in holes:
		var center := cell_list[rolls.randi_range(0, cell_list.size() - 1)]
		var radius := rolls.randf_range(1.5, 4.5)
		_tear_around(cells, center, radius)
		_scorch_around(center, radius + 4.0)

	var small_parts: Array[int] = []

	for part in part_lists.size():
		var kind := template.part_kinds[part]

		if kind != WreckTemplate.PartKind.ROOM and kind != WreckTemplate.PartKind.COCKPIT and part_lists[part].size() >= 3:
			small_parts.append(part)

	for _i in mini(rolls.randi_range(1, 3), small_parts.size()):
		floating_parts.append(small_parts.pop_at(rolls.randi_range(0, small_parts.size() - 1)))


func _scorch_around(center_cell: Vector2i, radius_cells: float) -> void:
	var center := (Vector2(center_cell) + Vector2(0.5, 0.5)) * 2.0
	var radius := radius_cells * 2.0
	var reach := ceili(radius)

	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			var texel := Vector2i(floori(center.x) + x, floori(center.y) + y)
			var distance := (Vector2(texel) + Vector2(0.5, 0.5)).distance_to(center)

			if distance > radius:
				continue

			var noise := float(posmod(hash(Vector3i(texel.x, texel.y, wreck_seed)), 100)) / 100.0
			var amount := MAX_SCORCH * (1.0 - distance / radius) * lerpf(0.6, 1.2, noise)
			scorch[texel] = clampf(maxf(scorch.get(texel, 0.0), amount), 0.0, MAX_SCORCH)


# LIT: a few lights along the hull's outline, spread out.
func _place_lights(cells: Dictionary[Vector2i, int], rolls: RandomNumberGenerator) -> void:
	var edge: Array[Vector2i] = []

	for cell in cells:
		if not _is_inside(cells, cell):
			edge.append(cell)

	edge.sort()
	var count := rolls.randi_range(3, 6)
	var min_gap := 6.0

	for _i in count * 6:
		if light_cells.size() >= count or edge.is_empty():
			break

		var cell := edge[rolls.randi_range(0, edge.size() - 1)]
		var is_apart := true

		for light in light_cells:
			if Vector2(light).distance_to(Vector2(cell)) < min_gap:
				is_apart = false

		if is_apart:
			light_cells.append(cell)


# --- Looks


# The hull's paint at this texel (AsteroidLook), darkened by scorch, and duller on a dark wreck.
func get_texel_color(texel: Vector2i) -> Color:
	var color := template.get_texel(texel)

	if color.a < 0.5:
		color = Color(0.3, 0.3, 0.32)

	color.a = 1.0

	if condition == Condition.DARK:
		color = color.darkened(1.0 - DARK_HULL_SHADE)

	color = _apply_wear(color, texel)

	if scorch.has(texel):
		color = color.lerp(Color(0.08, 0.06, 0.05), scorch[texel])

	return color


# A worn module looks it: darker paint, rust blooms and bright scratches, more of them the lower
# its condition. Fixed per texel (hashed), so the paint doesn't flicker as the look repaints.
func _apply_wear(color: Color, texel: Vector2i) -> Color:
	var part := template.get_texel_part(texel)

	if part < 0 or part >= part_conditions.size():
		return color

	var wear := 1.0 - part_conditions[part]

	if wear <= 0.02:
		return color

	color = color.darkened(wear * 0.3)
	var rust_noise := float(posmod(hash(Vector3i(texel.x / 2, texel.y / 2, wreck_seed + 7)), 1000)) / 1000.0 # Rust comes in 2×2 blooms
	var scratch_noise := float(posmod(hash(Vector3i(texel.x, texel.y, wreck_seed + 13)), 1000)) / 1000.0

	if rust_noise < wear * 0.55:
		color = color.lerp(WEAR_RUST, 0.35 + wear * 0.35)

	if scratch_noise < wear * 0.12:
		color = color.lerp(WEAR_SCRATCH, 0.6)

	return color


func get_hull_name() -> String:
	var hull := GameState.ECONOMY.get_hull(hull_id)
	return hull.display_name if hull != null else String(hull_id)


func get_condition_name() -> String:
	return CONDITION_NAMES[condition]


# --- Module names
# Each part of a wreck was a module of its hull: a room, a hardpoint or soft point tool, an engine,
# the cockpit's computer. Its name is what the player sees for a section kept whole. A slot the hull
# comes with a module in (its starting layout) had that module; any other slot had one picked from
# the seed among what the mechanic sells, so the same wreck always names its parts the same way.


# "Flash smelter", "Drill", "Hammer main engine", "Trajectory computer".
func get_module_name(part: int) -> String:
	if _module_names.is_empty():
		_name_modules()

	return _module_names[part] if part >= 0 and part < _module_names.size() else "Hull section"


func _name_modules() -> void:
	var rolls := RandomNumberGenerator.new()
	rolls.seed = hash(wreck_seed + 101)
	var layout := GameState.get_hull_layout(hull_id)
	var thruster_models: Dictionary[int, int] = {} # Kind -> model: one set of engines and one of RCS per ship
	_module_names.resize(template.get_part_count())

	_module_info.clear()

	for part in template.get_part_count():
		var part_name: String = template.part_names[part]
		var module := ""
		var info := { "kind": -1, "type": -1, "slot": -1, "is_main": false }

		match template.part_kinds[part]:
			WreckTemplate.PartKind.ROOM:
				var index := part_name.trim_prefix("Room ").to_int() - 1
				var type := _pick_type(ModuleCatalog.Kind.ROOM, layout.starting_rooms, index, rolls)
				module = ModuleCatalog.get_type_name(ModuleCatalog.Kind.ROOM, type)
				info = { "kind": ModuleCatalog.Kind.ROOM, "type": type, "slot": index, "is_main": false }
			WreckTemplate.PartKind.MOUNT:
				var node_name := part_name.trim_prefix("Mount ")
				var index: int = layout.hardpoint_names.find(node_name)

				if index >= 0:
					var type := _pick_type(ModuleCatalog.Kind.HARDPOINT, layout.starting_hardpoints, index, rolls)
					module = ModuleCatalog.get_type_name(ModuleCatalog.Kind.HARDPOINT, type)
					info = { "kind": ModuleCatalog.Kind.HARDPOINT, "type": type, "slot": index, "is_main": false }
				else:
					index = layout.soft_point_names.find(node_name)
					var type := _pick_type(ModuleCatalog.Kind.SOFT_POINT, layout.starting_soft_points, index, rolls)
					module = ModuleCatalog.get_type_name(ModuleCatalog.Kind.SOFT_POINT, type)
					info = { "kind": ModuleCatalog.Kind.SOFT_POINT, "type": type, "slot": index, "is_main": false }
			WreckTemplate.PartKind.THRUSTER:
				var is_main: bool = layout.main_thruster_names.has(part_name.trim_prefix("Thruster "))
				var kind := ModuleCatalog.Kind.MAIN_THRUSTER if is_main else ModuleCatalog.Kind.RCS_THRUSTER
				if not thruster_models.has(kind):
					thruster_models[kind] = _pick_type(kind, [], -1, rolls)

				var type := thruster_models[kind]
				module = "%s %s" % [ModuleCatalog.get_type_name(kind, type), "main engine" if is_main else "RCS thruster"]
				info = { "kind": kind, "type": type, "slot": -1, "is_main": is_main }
			WreckTemplate.PartKind.COCKPIT:
				var type := _pick_type(ModuleCatalog.Kind.COMPUTER, [], -1, rolls)
				module = ModuleCatalog.get_type_name(ModuleCatalog.Kind.COMPUTER, type)
				info = { "kind": ModuleCatalog.Kind.COMPUTER, "type": type, "slot": -1, "is_main": false }

		_module_names[part] = module if not module.is_empty() else "Hull section"
		_module_info.append(info)


# The hull's starting module in that slot, or one the mechanic sells, picked with `rolls`.
func _pick_type(kind: ModuleCatalog.Kind, starting: Array, index: int, rolls: RandomNumberGenerator) -> int:
	if index >= 0 and index < starting.size() and starting[index] != ShipLoadout.EMPTY:
		return starting[index]

	var types: Array = ModuleCatalog.get_types(kind).filter(func(type: int) -> bool: return GameState.is_for_sale(kind, type) and not (kind == ModuleCatalog.Kind.SOFT_POINT and type == SoftPoint.Type.BALLAST))
	return types[rolls.randi_range(0, types.size() - 1)] if not types.is_empty() else 0


# --- Modules in a body (the wreck or a piece of it)


# The module a part was: { kind: ModuleCatalog.Kind, type, slot: its slot on the hull (rooms,
# hardpoints, soft points; -1 otherwise), is_main: a main engine nozzle }. kind -1: plain section.
func get_module_info(part: int) -> Dictionary:
	if _module_names.is_empty():
		_name_modules()

	return _module_info[part] if part >= 0 and part < _module_info.size() else { "kind": -1, "type": -1, "slot": -1, "is_main": false }


func get_part_condition(part: int) -> float:
	return part_conditions[part] if part >= 0 and part < part_conditions.size() else 1.0


# Part index -> its cells in this body.
func get_parts_in(rock: Asteroid) -> Dictionary[int, Array]:
	var parts: Dictionary[int, Array] = {}

	for cell in rock.cells:
		var part: int = part_of_cell.get(cell, -1)

		if part < 0:
			continue

		if not parts.has(part):
			parts[part] = []

		parts[part].append(cell)

	return parts


# Whole: every cell the part had when the wreck was made is in this body, and no tool wrecked any of
# its salvage. Only a whole module can be fitted.
func is_part_complete(rock: Asteroid, part: int, part_list: Array = []) -> bool:
	if part < 0 or part >= part_cells.size() or get_module_info(part).kind < 0:
		return false

	if part_list.is_empty():
		part_list = get_parts_in(rock).get(part, [])

	if part_list.size() < part_cells[part]:
		return false

	for cell in part_list:
		if mangled.has(cell):
			return false

	return true


# Condition colour of a module, for the appraisal: green good, yellow fair, orange poor, red bad,
# black when it can't be fitted (cells missing).
static func get_condition_color(module_condition: float, is_complete: bool) -> Color:
	if not is_complete:
		return Color(0.06, 0.06, 0.07)

	if module_condition >= 0.8:
		return Color(0.35, 0.85, 0.35)

	if module_condition >= 0.55:
		return Color(0.95, 0.85, 0.25)

	if module_condition >= 0.3:
		return Color(0.98, 0.55, 0.15)

	return Color(0.9, 0.2, 0.15)


# A body with at least one whole module (a thruster included). The grinder and the ore bins leave it
# alone when the ship keeps whole modules (ShipLoadout.keeps_whole_modules).
static func holds_whole_module(rock: Asteroid) -> bool:
	if rock == null or rock.salvage == null:
		return false

	var parts := rock.salvage.get_parts_in(rock)

	for part in parts:
		if rock.salvage.is_part_complete(rock, part, parts[part]):
			return true

	return false


# A body with some of a module in it: the specimen room keeps it.
static func has_module_cells(rock: Asteroid) -> bool:
	if rock == null or rock.salvage == null:
		return false

	for cell in rock.cells:
		var part: int = rock.salvage.part_of_cell.get(cell, -1)

		if part >= 0 and rock.salvage.get_module_info(part).kind >= 0:
			return true

	return false


# Every module in this body, for the appraisal readout and the station. One entry per part present:
# { part, name, hull, kind, type, condition, complete, units, value, parts }
# - units: rooms only, the room equipment it gives (its slot's cells, GameState.get_room_units);
# - value: thrusters only, one nozzle's price on its hull (GameState.get_nozzle_price);
# - parts: what its cells give taken apart, salvage at its part's factor plus plating traces
#   (CellMaterials.Id -> units), for a module with cells missing.
func list_modules(rock: Asteroid, trace_yield: float) -> Array[Dictionary]:
	var modules: Array[Dictionary] = []
	var factors := get_part_factors(rock)
	var parts := get_parts_in(rock)
	var sorted_parts: Array = parts.keys()
	sorted_parts.sort()

	for part in sorted_parts:
		var info := get_module_info(part)

		if info.kind < 0:
			continue

		var value: Dictionary[int, float] = {}

		for cell in parts[part]:
			var material_id: int = rock.cells[cell]

			if CellMaterials.is_salvage(material_id):
				value[material_id] = value.get(material_id, 0.0) + factors.get(part, 1.0)
			else:
				value[rock.ore_type] = value.get(rock.ore_type, 0.0) + trace_yield

		var entry := {
			"part": part,
			"name": get_module_name(part),
			"hull": get_hull_name(),
			"kind": info.kind,
			"type": info.type,
			"condition": get_part_condition(part),
			"complete": is_part_complete(rock, part, parts[part]),
			"units": 0,
			"value": 0.0,
			"parts": value,
		}

		if info.kind == ModuleCatalog.Kind.ROOM:
			entry.units = GameState.get_room_units(info.slot, hull_id)
		elif ModuleCatalog.is_thruster_kind(info.kind):
			entry.value = float(GameState.get_nozzle_price(info.kind, info.type, hull_id))

		modules.append(entry)

	return modules


# What a body brings home: { "modules": list_modules(), "rest": everything outside the modules
# (frame salvage at full value, plating as traces), CellMaterials.Id -> units }.
func extract_modules(rock: Asteroid, trace_yield: float) -> Dictionary:
	var rest: Dictionary[int, float] = {}

	for cell in rock.cells:
		var part: int = part_of_cell.get(cell, -1)

		if part >= 0 and get_module_info(part).kind >= 0:
			continue

		var material_id: int = rock.cells[cell]

		if CellMaterials.is_salvage(material_id):
			rest[material_id] = rest.get(material_id, 0.0) + 1.0
		else:
			rest[rock.ore_type] = rest.get(rock.ore_type, 0.0) + trace_yield

	return { "modules": list_modules(rock, trace_yield), "rest": rest }


# A short name for a piece kept in the specimen room: its biggest module ("Drill", "Flash smelter
# + 1 more"), or plating. "intact": that module's share of cells still there.
func describe_section(rock: Asteroid) -> Dictionary:
	var parts := get_parts_in(rock)
	var main := -1

	for part in parts:
		if get_module_info(part).kind >= 0 and (main < 0 or parts[part].size() > parts[main].size()):
			main = part

	if main < 0:
		return { "name": "%s plating" % get_hull_name(), "intact": 0.0 }

	var module := get_module_name(main)
	var others := parts.size() - 1

	if others > 0:
		module += " + %d more" % others

	var intact := clampf(float(parts[main].size()) / maxi(part_cells[main], 1), 0.0, 1.0)
	return { "name": module, "intact": intact }


# The appraisal scanner went over it: the wreck and every piece of it show their modules.
func appraise(tree: SceneTree) -> void:
	if appraised:
		return

	appraised = true

	for node in tree.get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock != null and rock.salvage == self:
			rock.add_to_group(Asteroid.APPRAISED_GROUP)


# The parts of `kind` modules hold (PART_LOOT), for disassembly: CellMaterials.Id -> weight.
static func get_loot_for_kind(kind: int) -> Dictionary:
	match kind:
		ModuleCatalog.Kind.ROOM:
			return PART_LOOT[WreckTemplate.PartKind.ROOM]
		ModuleCatalog.Kind.COMPUTER:
			return PART_LOOT[WreckTemplate.PartKind.COCKPIT]
		ModuleCatalog.Kind.MAIN_THRUSTER, ModuleCatalog.Kind.RCS_THRUSTER:
			return PART_LOOT[WreckTemplate.PartKind.THRUSTER]

	return PART_LOOT[WreckTemplate.PartKind.MOUNT]


# --- Value


# What a wreck or a piece of one sells for whole (specimen room, nets, rock bolter, the Collier's
# deck), added to `value` (CellMaterials.Id -> units). Salvage counts at its part's factor; plating
# and anything else as traces of the rock's ore_type, trace_yield per cell.
func add_value(rock: Asteroid, value: Dictionary, trace_yield: float) -> void:
	var factors := get_part_factors(rock)

	for cell in rock.cells:
		var material_id: int = rock.cells[cell]

		if CellMaterials.is_salvage(material_id):
			var part: int = part_of_cell.get(cell, -1)
			value[material_id] = value.get(material_id, 0.0) + factors.get(part, 1.0)
		else:
			value[rock.ore_type] = value.get(rock.ore_type, 0.0) + trace_yield


# Part index -> what a unit of its salvage is worth in this body: 1 for a whole part, less the more
# of it is missing (GRIND_KEEP ^ missing share).
func get_part_factors(rock: Asteroid) -> Dictionary[int, float]:
	var counts: Dictionary[int, int] = {}

	for cell in rock.cells:
		var part: int = part_of_cell.get(cell, -1)

		if part >= 0:
			counts[part] = counts.get(part, 0) + 1

	var factors: Dictionary[int, float] = {}

	for part in counts:
		var missing := 1.0 - float(counts[part]) / maxi(part_cells[part], 1)
		factors[part] = pow(GRIND_KEEP, clampf(missing, 0.0, 1.0))

	return factors


# Salvage cells in a body, by material.
static func count_salvage(rock: Asteroid) -> int:
	var count := 0

	for cell in rock.cells:
		if CellMaterials.is_salvage(rock.cells[cell]):
			count += 1

	return count


# --- Tools


# A tool tore these cells out (drill, projectile, charges): each salvage cell survives with a
# GRIND_KEEP chance, otherwise it's wrecked into plating. Before the cells leave the rock, so the
# chunk shows what's left.
func mangle(rock: Asteroid, part: Array[Vector2i]) -> void:
	for cell in part:
		if rock.cells.has(cell) and CellMaterials.is_salvage(rock.cells[cell]) and randf() >= GRIND_KEEP:
			rock.set_cell_material(cell, CellMaterials.Id.HULL_PLATE)
			mangled[cell] = true


# What the grinder's mill makes of this cell: salvage survives with a GRIND_KEEP chance.
# `keep`: the chance a salvage cell survives. The grinder passes its model's (GrinderModel.salvage_keep).
func get_ground_material(rock: Asteroid, cell: Vector2i, keep: float = GRIND_KEEP) -> int:
	var material_id: int = rock.cells[cell]

	if CellMaterials.is_salvage(material_id) and randf() >= keep:
		return CellMaterials.Id.HULL_PLATE

	return material_id


# A lit wreck lost a plasma cell (destroyed, or torn out by a tool). It may pop.
func on_volatile_lost(rock: Asteroid, cell: Vector2i) -> void:
	if _popping or randf() >= POP_CHANCE:
		return

	_popping = true
	var at := rock.get_cell_global_position(cell)
	var away := (at - rock.get_global_center()).normalized()
	Fx.spawn_explosion(at, away, POP_COLOR, rock.linear_velocity)
	Fx.shake(0.25)

	for lost in rock.get_cells_near(cell, POP_RADIUS_CELLS):
		rock.remove_cell(lost)

	_push_around(rock, at)
	_popping = false


func _push_around(rock: Asteroid, at: Vector2) -> void:
	var tree := rock.get_tree()

	if tree == null:
		return

	for node in tree.get_nodes_in_group(ShipDamage.GROUP):
		var damage := node as ShipDamage

		if damage == null or not is_instance_valid(damage.ship):
			continue

		var offset := damage.ship.global_position - at
		var reach := 1.0 - offset.length() / POP_REACH

		if reach <= 0.0:
			continue

		damage.ship.linear_velocity += offset.normalized() * POP_KICK * reach
		damage.take_blast(at, POP_HULL_SHARE * reach, POP_PART_DAMAGE)

	for other in Asteroid.find_near(tree, at, POP_REACH):
		if other == rock or other.freeze:
			continue

		var offset := other.get_global_center() - at
		var reach := 1.0 - offset.length() / POP_REACH

		if reach > 0.0:
			other.linear_velocity += offset.normalized() * POP_KICK * reach


# --- Saving


func to_dict() -> Dictionary:
	var mangled_list := []

	for cell in mangled:
		mangled_list.append([cell.x, cell.y])

	return { "hull": String(hull_id), "seed": wreck_seed, "condition": condition, "richness": richness, "appraised": appraised, "core_read": core_read, "mangled": mangled_list }


# The same wreck's parts and paint, from to_dict(). The cells come from the save, not from here.
static func from_dict(data: Dictionary) -> WreckSalvage:
	var made := create(StringName(data.get("hull", "")), data.get("seed", 0), data.get("condition", Condition.DARK), data.get("richness", 1.0))
	var salvage: WreckSalvage = made.get("salvage", null)

	if salvage != null:
		salvage.appraised = bool(data.get("appraised", false))
		salvage.core_read = bool(data.get("core_read", false))

		for pair in data.get("mangled", []):
			salvage.mangled[Vector2i(int(pair[0]), int(pair[1]))] = true

	return salvage
