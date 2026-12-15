class_name Asteroid
extends RigidBody2D

# Cells are plain data: a dictionary from cell coordinates to a material id (CellMaterials.Id).
# Collision uses a few dozen merged rectangles, registered on the body through a shape owner:
# no child nodes. One node or one shape per cell made every moving asteroid update thousands of
# transforms and broadphase entries each frame.
#
# Composition: about half the cells are tough rock, the rest soft rock, in patches and seams.
# Some asteroids (valuable_chance) also hold clusters of one ore. Every asteroid has an ore_type,
# even without ore cells: its rock carries traces of that ore, which the smelter recovers.
# ore_type is always a valuable ore. Water ice is the exception to "one ore per rock": about a
# quarter of all rocks hold small veins of it, whatever their ore_type (AsteroidBlueprint).
# Ice is seen and revealed like ore, but the ore count and the heat map only follow the valuable
# ore: ice alone doesn't make a rock worth mining. The scanners don't name it either.
# Ore can only be seen within visible_depth layers of open space (the "band"). Deeper ore is drawn
# as tough rock until cuts bring open space close enough. Once seen, it stays seen, in chunks too.
# The cells deeper than the band are the core: drawn darker, as a fog of war.
# Glowing gems (ruby, OreTraits.glows): a cut within GLOW_RANGE cells of a buried one lights it up
# (glowing_gems): it pulses red through the rock until it's revealed.
#
# Damage: the drill and the plasma gun wear cells down over time (add_damage). A cell keeps its
# damage for damage_memory_time after its last hit, so a tool that slips off and comes back
# picks up where it left off. Chunks keep the damage of the cells they take.
#
# Gas pockets: some rocks hold hollows full of gas (CellMaterials.GASES), drawn as tough rock until a
# scanner or a probe finds them. A pocket is a group of gas cells touching by a side. As long as it's
# sealed, a gas straw or a siphon can drain it (drain_pocket). Once open space touches one of its cells
# (a cut, a split, a cell destroyed), it's breached: its cells go at once, and what they held vents
# into space from the hole (GasField.vent), where the hangar can scoop it (HangarGas). A pocket under
# a single cell of rock hisses (gas_fizz): the player and the straws can tell it's there.
#
# Drawing lives in AsteroidLook and asteroid.gdshader. This script only tells them what changed.
#
# Wrecks are asteroids too (WreckSalvage): same cells, same tools, same physics. `salvage` holds
# what makes them wrecks (which part each cell belongs to, the hull's paint). Chunks of a wreck
# share it, since they keep their parent's cell coordinates.
#
# Generation lives in AsteroidBlueprint, seeded by generation_seed: the same seed always gives
# the same rock. The AsteroidField builds blueprints on worker threads and hands them over
# (blueprint). A hand-placed asteroid builds its own in _ready(), from its exports.
#
# Cuts are incremental: after a cut, only the cells around it are looked at (band, broken-off
# parts, collision rectangles). A giant holds ~72 000 cells; looping over all of them after every
# laser shot took close to two seconds.
#
# Big splits run on a worker thread (RockSplitJob). When a cut breaks a rock of ASYNC_SPLIT_MIN_CELLS
# or more, the cut shows at once, but the pieces part a few frames later: finding them and setting
# them up took up to half a second in one frame. Cells the rock loses meanwhile are replayed on the
# pieces. Smaller rocks split right away, as before.

signal shapes_rebuilt # After every rebuild of the collision rectangles (a cut, a split). The rock bolter copies them

const GROUP: StringName = &"asteroids"
const HEAT_GROUP: StringName = &"heat_scanned" # Rocks with heat_cells. ScanOverlay draws them
const APPRAISED_GROUP: StringName = &"appraised_wrecks" # Wrecks and their pieces an appraisal scanner went over (WreckSalvage.appraised). AppraisalOverlay draws them
const NEIGHBOURS: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
const ROW_KEY_OFFSET: int = 1 << 20 # Cell coordinates stay well within ±a million
const ROW_KEY_STRIDE: int = 1 << 22
const OVERLAP_PROBES: Array[Vector2] = [Vector2(0.5, 0.5), Vector2(0.2, 0.2), Vector2(0.8, 0.2), Vector2(0.2, 0.8), Vector2(0.8, 0.8)] # Points tested in each cell, in cell units (overlaps_cells_of)
const CLEAR_CHECK_INTERVAL: float = 0.2 # s between overlap checks while waiting to collide again
const GAS_PER_CELL: float = 1.0 # Units of gas a full pocket cell holds
const ASYNC_SPLIT_MIN_CELLS: int = 1500 # From this many cells, a split is worked out on a worker thread (RockSplitJob). Below, it costs less than a frame

@export var cell_size: float = 4.0
@export var radius_in_cells: int = 24
@export_range(0.0, 1.0) var shape_roughness: float = 0.35
@export var mass_per_cell: float = 0.1
@export var split_kick: float = 20.0 # px/s, pushes new chunks away from the parent
@export var min_chunk_cells: int = 1 # Smaller parts vanish instead of becoming chunks
@export var detach_spin: float = 2.0 # rad/s, random extra spin given to detached debris
@export var damage_memory_time: float = 30.0 # s. A damaged cell forgets its damage this long after its last hit

@export_group("Composition")
@export_range(0.0, 1.0) var valuable_chance: float = 0.3 # Share of asteroids that hold ore clusters
@export var force_valuable: bool = false # For testing: this asteroid always holds ore
@export_range(0.0, 1.0) var tough_ratio: float = 0.5
@export var rock_noise_frequency: float = 0.08 # Lower = bigger patches of tough and soft rock
@export_range(0.0, 1.0) var min_ore_ratio: float = 0.04 # Share of the cells that are ore, when there is ore
@export_range(0.0, 1.0) var max_ore_ratio: float = 0.08
@export var min_ore_clusters: int = 2
@export var max_ore_clusters: int = 4
@export var visible_depth: int = 5 # Layers of cells, counted from open space, in which ore can be seen
@export_range(0.0, 1.0) var gas_chance: float = 0.027 # Hand-placed rocks: chance of gas pockets. Field rocks get theirs from the field

@export_group("Look")
@export var min_elongation: float = 1.0 # Length / width of the generated shape
@export var max_elongation: float = 1.35
@export var craters_per_100_cells: float = 0.0 # 0 = no craters. Craters only show in the core
@export var min_crater_radius: float = 2.5 # In texels (2 px)
@export var max_crater_radius: float = 6.0
@export_range(0.0, 1.0) var crater_floor_shade: float = 0.86
@export_range(0.0, 1.0) var crater_rim_shade: float = 0.62
@export_range(0.0, 1.0) var core_shade: float = 0.6 # Brightness of the core, the cells deeper than the band
@export_range(0.0, 1.0) var edge_shade: float = 0.72 # Brightness of the texels along open space
@export var outline_color: Color = Color(0.06, 0.055, 0.07) # Same as the ship's

var cells: Dictionary[Vector2i, int] = {} # Cell -> CellMaterials.Id. Filled by the parent before add_child() when this is a chunk
var revealed_ore: Dictionary[Vector2i, bool] = {} # Ore cells the player has seen
var glowing_gems: Dictionary[Vector2i, bool] = {} # Buried gem cells lit up by a cut nearby (OreTraits.glows). Chunks keep them
var heat_cells: Dictionary[Vector2i, bool] = {} # Ore cells a basic scanner picked up: shown as a blurry heat map (ScanOverlay), not exactly
var scanned_cells: Dictionary[Vector2i, bool] = {} # Cells a scanner's sweep has crossed, ore or not. Chunks keep them
var scan_found_ore: bool = false # A scanner has found valuable ore or a gem in this rock (is_scan_find): crossed a cell, or covered the whole rock
var ore_type: int = CellMaterials.Id.IRON # Rolled at generation, inherited by chunks
var look_seed: int = 0 # Flecks, facets and cracks. Inherited by chunks
var inherited_look: AsteroidLook # Set by the parent before add_child() when this is a chunk
var damage: Dictionary[Vector2i, float] = {} # Cell -> share of the work needed to destroy it, 0..1
var generation_seed: int = 0 # 0 = random. Set it for a rock that comes out the same every time
var blueprint: AsteroidBlueprint # Set before add_child() by the AsteroidField: already built, on a thread
var field_id: int = -1 # Set by the AsteroidField: which planned rock this is. -1 = hand placed or a chunk
var charted: bool = false # The player has seen it (on screen once): it shows on the map. Chunks inherit it
var gas_left: Dictionary[Vector2i, float] = {} # Gas cells partly drained: units left. A gas cell not listed is full (GAS_PER_CELL). Chunks keep it
var gas_fizz: Dictionary[Vector2i, bool] = {} # Gas cells under a single cell of rock: they hiss (GasField). Chunks keep them
var scan_found_gas: bool = false # A scanner's sweep has crossed a gas cell of this rock
var ore_signal: bool = false # A sounding room's pulse picked up ore in it (SoundingRoom). The radar shows it apart
var was_cut: bool = false # True once a cell left this body. The AsteroidField keeps cut rocks loaded
var is_giant: bool = false # A field's giant: built with a heart (AsteroidBlueprint.heart_kind). Survey contracts count them. Chunks never are
var space_parent: Node # Where cut-off chunks go. Null = this body's parent. Set while the body rides on something (bolted to a ship by a RockBolter, held by a CacheBuoy): chunks go to space, not into the ship
var salvage: WreckSalvage # A wreck or a piece of one. Null for a rock. Chunks share their parent's
var is_live: bool = false # A lit wreck, still whole: losing a plasma cell may make it pop (WreckSalvage). Chunks are never live
var draw_offset: Vector2 = Vector2.ZERO: # Visual only (px): the physics body doesn't move. The Grinder shakes the chunk it works on with it
	set(value):
		if value == draw_offset:
			return

		draw_offset = value
		queue_redraw()

var _rects: Array[Rect2i] = [] # All cells merged into rectangles, in cell units. Used for collision
var _band: Dictionary[Vector2i, bool] = {} # Cells within visible_depth layers of open space. The others are the core
var _look: AsteroidLook
var _rect_shapes: Dictionary[Vector2i, RectangleShape2D] = {} # One resource per rectangle size, reused
var _changes_pending: bool = false
var _damage_memory_left: Dictionary[Vector2i, float] = {} # Cell -> seconds before it forgets its damage
var _rng := RandomNumberGenerator.new()
var _removed: Array[Vector2i] = [] # Cells gone since the last _apply_cell_changes()
var _cell_sum := Vector2.ZERO # Sum of the cell centres, in cell units. Kept up to date: the centre without a loop
var _bound_center := Vector2.ZERO # Cell units. The centre _bound_radius was measured from. Fixed: cells only go away
var _ore_count: int = 0 # Valuable ore cells left (ore_type), seen or not
var _stray_ore_count: int = 0 # Valuable ore cells of another type than ore_type (rare). For the scanners
var _ice_count: int = 0 # Water ice cells left, seen or not
var _gem_count: int = 0 # Gem cells left, seen or not
var _bound_radius: float = 0.0 # px, from the centre to the farthest cell at creation. Cells only go away, so it stays an upper bound
var _glow_cells: Array[Vector2i] = [] # Buried cells of glowing gems, not lit yet. Can hold cells gone since: checked when used
var _gas_count: int = 0 # Gas cells left, seen or not
var _lost_gas: Dictionary[Vector2i, Vector2] = {} # Gas cells destroyed since the last pass -> (gas id, units). Vented at the end of it
var _is_moving_cells: bool = false # _cut_out() moves cells to a chunk: they aren't lost
var _tell_gem: int = -1 # A gem in this rock whose dust shows on the drill (OreTraits.has_dust_tell). -1: none
var allow_split_job: bool = true # False: every split runs in the frame, however big the rock (tests compare both ways)
var prepared: RockSplitJob.Piece # Set by the parent before add_child() when this chunk comes out of a RockSplitJob: already set up
var _split_job: RockSplitJob # Running on a worker thread. Null when none
var _split_callbacks: Array[Callable] = [] # split_along() callers waiting on _split_job
var _split_log: Array[Vector2i] = [] # Cells lost while _split_job runs: replayed on the pieces
var _split_log_materials: Dictionary[Vector2i, int] = {} # Cells whose material changed while _split_job runs -> new material


func _ready() -> void:
	add_to_group(GROUP)

	if salvage != null and salvage.appraised:
		add_to_group(APPRAISED_GROUP)

	if not heat_cells.is_empty():
		add_to_group(HEAT_GROUP) # A chunk of a heat-scanned rock

	set_physics_process(false) # Only runs while a split job does (_physics_process)

	if cells.is_empty() and blueprint == null:
		blueprint = make_blueprint()
		blueprint.build()

	if prepared != null:
		_take_prepared()
	elif blueprint != null:
		_take_blueprint()
	else:
		_set_up_from_cells()

	_look.create_gpu_resources()
	_look.set_shades(outline_color, core_shade, edge_shade)
	_look.set_draw_rect(_look.get_draw_rect(cell_size))
	material = _look.material

	if prepared != null:
		_take_counts(prepared.counts)
		_measure_bounds()
	else:
		refresh_counts()

	_forget_gone_finds() # A saved flag can outlive its find
	_apply_shapes()
	_update_mass()
	queue_redraw()
	set_process(not damage.is_empty()) # Only runs while some cell remembers damage

	if _gas_count > 0:
		var gas_candidates: Array = cells.keys()

		if prepared != null:
			gas_candidates = prepared.gas_cells

		_check_gas_after_setup(gas_candidates)

	prepared = null # Done with it


# A blueprint from this asteroid's exports. Rolls the ore here, from generation_seed.
func make_blueprint() -> AsteroidBlueprint:
	var plan := AsteroidBlueprint.new()
	plan.generation_seed = generation_seed if generation_seed != 0 else randi()

	var rolls := RandomNumberGenerator.new()
	rolls.seed = hash(plan.generation_seed + 1)
	plan.ore_type = CellMaterials.pick_ore_type(rolls)

	if force_valuable or rolls.randf() < valuable_chance:
		plan.ore_ratio = rolls.randf_range(min_ore_ratio, max_ore_ratio)

	plan.gas_chance = gas_chance
	plan.helium_share = 0.25
	plan.vitriol_share = 0.15
	plan.radius_in_cells = radius_in_cells
	plan.shape_roughness = shape_roughness
	plan.min_elongation = min_elongation
	plan.max_elongation = max_elongation
	plan.tough_ratio = tough_ratio
	plan.rock_noise_frequency = rock_noise_frequency
	plan.visible_depth = visible_depth
	plan.min_ore_clusters = min_ore_clusters
	plan.max_ore_clusters = max_ore_clusters
	plan.craters_per_100_cells = craters_per_100_cells
	plan.min_crater_radius = min_crater_radius
	plan.max_crater_radius = max_crater_radius
	plan.crater_floor_shade = crater_floor_shade
	plan.crater_rim_shade = crater_rim_shade
	return plan


# Recounts the centre and the ore from scratch. Call it after changing `cells` by hand (tests).
func refresh_counts() -> void:
	_take_counts(count_cells(cells, ore_type, revealed_ore, glowing_gems))
	_measure_bounds()


# What refresh_counts() keeps, from scratch. Static: RockSplitJob calls it on a worker thread.
static func count_cells(materials: Dictionary[Vector2i, int], ore: int, revealed: Dictionary[Vector2i, bool], glowing: Dictionary[Vector2i, bool]) -> Dictionary:
	var cell_sum := Vector2.ZERO
	var ore_count := 0
	var stray_count := 0
	var ice_count := 0
	var gem_count := 0
	var gas_count := 0
	var glow_cells: Array[Vector2i] = []
	var tell_gem := -1

	for cell in materials:
		var id: int = materials[cell]
		cell_sum += Vector2(cell) + Vector2(0.5, 0.5)

		if id == ore:
			ore_count += 1
		elif CellMaterials.is_valuable_ore(id):
			stray_count += 1
		elif id == CellMaterials.Id.WATER_ICE:
			ice_count += 1
		elif CellMaterials.is_gas(id):
			gas_count += 1
		elif CellMaterials.is_gem(id):
			gem_count += 1

			if OreTraits.has_dust_tell(id):
				tell_gem = id

			if OreTraits.glows(id) and not revealed.has(cell) and not glowing.has(cell):
				glow_cells.append(cell)

	return { "cell_sum": cell_sum, "ore": ore_count, "stray": stray_count, "ice": ice_count, "gem": gem_count, "gas": gas_count, "glow_cells": glow_cells, "tell_gem": tell_gem }


func _take_counts(counts: Dictionary) -> void:
	_cell_sum = counts["cell_sum"]
	_ore_count = counts["ore"]
	_stray_ore_count = counts["stray"]
	_ice_count = counts["ice"]
	_gem_count = counts["gem"]
	_gas_count = counts["gas"]
	_glow_cells.assign(counts["glow_cells"])
	_tell_gem = counts["tell_gem"]


# The bound centre and radius, from the cells' centre and the rectangles.
func _measure_bounds() -> void:
	var center := _cell_sum / cells.size()
	var farthest := 0.0
	_bound_center = center

	for rect in _rects:
		for corner in [Vector2(rect.position), Vector2(rect.end), Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y)]:
			farthest = maxf(farthest, center.distance_to(corner))

	_bound_radius = farthest * cell_size


func _take_blueprint() -> void:
	cells = blueprint.cells
	ore_type = blueprint.ore_type
	look_seed = blueprint.look_seed
	revealed_ore = blueprint.revealed_ore
	visible_depth = blueprint.visible_depth
	_band = blueprint.band
	_look = blueprint.look
	_rects = blueprint.rects
	is_giant = blueprint.heart_kind != AsteroidBlueprint.Heart.NONE
	blueprint = null # Done with it


# A chunk out of a RockSplitJob: band, look and rectangles were made on the worker thread.
# The parent already handed over `cells` and the cells' flags.
func _take_prepared() -> void:
	_band = prepared.band
	_look = prepared.look
	_look.wreck = salvage
	_rects = prepared.rects
	inherited_look = null


# A chunk: the parent filled `cells` and handed over its look. Everything here is chunk-sized.
func _set_up_from_cells() -> void:
	_band = AsteroidBlueprint.find_band(cells, visible_depth)
	var newly_revealed: Array[Vector2i] = []

	for cell in _band:
		if CellMaterials.shows_in_band(cells[cell]) and not revealed_ore.has(cell):
			revealed_ore[cell] = true
			newly_revealed.append(cell)

	_look = AsteroidLook.new(cells.keys(), look_seed)
	_look.wreck = salvage

	if inherited_look == null:
		_look.paint_all(cells, revealed_ore, [], crater_floor_shade, crater_rim_shade)
	else:
		_look.copy_from(inherited_look)
		_look.repaint(newly_revealed, cells, revealed_ore, glowing_gems)
		inherited_look = null # Done with it: don't keep the parent's image alive

	_look.fill_cells(cells, _band)
	_rects = merge_cells(cells.keys())


# Counts down the damage memory. Runs only while some cell is damaged.
func _process(delta: float) -> void:
	for cell in _damage_memory_left.keys():
		_damage_memory_left[cell] -= delta

		if _damage_memory_left[cell] <= 0.0:
			_forget_damage(cell)

	if damage.is_empty():
		set_process(false)


# Waits on the split job. Runs only while there is one.
func _physics_process(_delta: float) -> void:
	if _split_job == null:
		set_physics_process(false)
		return

	if WorkerThreadPool.is_task_completed(_split_job.task):
		_finish_split_job()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _split_job != null:
		WorkerThreadPool.wait_for_task_completion(_split_job.task) # A task must be waited on, even if nobody wants its result


# One rectangle over the whole grid. The shader decides what each texel shows.
# The textures change, not the drawing: no queue_redraw() needed after a cut.
func _draw() -> void:
	draw_set_transform(draw_offset)
	draw_texture_rect(_look.get_texture(), _look.get_draw_rect(cell_size), false)


func remove_cell(cell: Vector2i) -> void:
	if not cells.has(cell):
		return

	var lost_id: int = cells[cell]
	_erase_cell(cell)

	if cells.is_empty():
		_vent_lost_gas()
		queue_free()
		return

	_request_changes()
	_check_volatile(cell, lost_id)


# True once the player changed this rock: cut, or crossed by a scanner. The AsteroidField keeps
# such rocks loaded, and saves them in fields with beacons (FieldChanges).
func has_player_changes() -> bool:
	return was_cut or not scanned_cells.is_empty() or not heat_cells.is_empty()


# Adds to a cell's damage (1 = destroyed) and restarts its memory.
# Returns true once the cell is destroyed. The caller decides what that means: the plasma gun
# vaporizes it, the drill breaks it off.
func add_damage(cell: Vector2i, amount: float) -> bool:
	if not cells.has(cell):
		return false

	damage[cell] = get_damage(cell) + amount
	_damage_memory_left[cell] = damage_memory_time
	set_process(true)
	return damage[cell] >= 1.0


func get_damage(cell: Vector2i) -> float:
	return damage.get(cell, 0.0)


func get_cell_global_position(cell: Vector2i) -> Vector2:
	return to_global((Vector2(cell) + Vector2(0.5, 0.5)) * cell_size)


func get_cell_material(cell: Vector2i) -> CellMaterial:
	return CellMaterials.get_material(cells[cell])


func get_hardness(cell: Vector2i) -> float:
	return get_cell_material(cell).hardness


# What the player sees at this cell: buried ore looks like tough rock.
func get_display_id(cell: Vector2i) -> int:
	return CellMaterials.get_display_id(cells[cell], revealed_ore.has(cell))


func get_cell_color(cell: Vector2i) -> Color:
	return CellMaterials.get_material(get_display_id(cell)).color


# True if this body still holds valuable ore cells, seen or not. Water ice doesn't count.
# For the scanner and the radar, later, the magnetic clamp (it only grips rocks with ore inside)
# and the claim contracts.
func has_ore_cells() -> bool:
	return _ore_count > 0


# True if this body still holds water ice cells, seen or not. For the fuel modules, later.
func has_ice_cells() -> bool:
	return _ice_count > 0


# What a scanner picks up: valuable ore (ore_type, or the odd cell of another) and gems. Not ice.
func is_scan_find(id: int) -> bool:
	return CellMaterials.is_valuable_ore(id) or CellMaterials.is_gem(id)


# True if this body still holds anything a scanner picks up (is_scan_find), seen or not.
func has_scan_finds() -> bool:
	return has_ore_cells() or _stray_ore_count > 0 or has_gem_cells()


# The valuable ores still in this body, seen or not: ore_type first if it's there, then any other
# (a rock can carry a few cells of a second ore). For the scanners.
func get_valuable_ore_types() -> Array[int]:
	var found: Array[int] = []

	if has_ore_cells():
		found.append(ore_type)

	if _stray_ore_count <= 0:
		return found

	for cell in cells:
		var id: int = cells[cell]

		if CellMaterials.is_valuable_ore(id) and not found.has(id):
			found.append(id)

	return found


# True if this body holds gem cells, seen or not. A chunk with a gem in it goes to a specimen room
# whole: the grinder, the smelter and the ore bins won't take it.
func has_gem_cells() -> bool:
	return _gem_count > 0


func get_gem_cell_count() -> int:
	return _gem_count


# A gem whose dust tints the drill's (tanzanite): one is still in this rock, seen or not. -1: none.
func get_dust_tell_gem() -> int:
	return _tell_gem if _gem_count > 0 else -1


# Each stone, one entry per group of gem cells touching by a side: x = gem id, y = its cells.
# Twins come out as two stones. only_revealed: the stones as far as the player has seen them.
func get_gem_stones(only_revealed: bool = false) -> Array[Vector2i]:
	var gem_cells: Dictionary[Vector2i, int] = {}

	var looked_at: Array = revealed_ore.keys() if only_revealed else cells.keys()

	for cell: Vector2i in looked_at:
		var id: int = cells.get(cell, -1)

		if id >= 0 and CellMaterials.is_gem(id):
			gem_cells[cell] = id

	var stones: Array[Vector2i] = []
	var done: Dictionary[Vector2i, bool] = {}

	for first in gem_cells:
		if done.has(first):
			continue

		var gem := gem_cells[first]
		var size := 0
		var frontier: Array[Vector2i] = [first]
		done[first] = true

		while not frontier.is_empty():
			var cell: Vector2i = frontier.pop_back()
			size += 1

			for offset in NEIGHBOURS:
				var neighbour := cell + offset

				if gem_cells.get(neighbour, -1) == gem and not done.has(neighbour):
					done[neighbour] = true
					frontier.append(neighbour)

		stones.append(Vector2i(gem, size))

	return stones


# Every kind of gem still in this body, seen or not, in CellMaterials.GEMS order.
func get_gem_types() -> Array[int]:
	var found: Array[int] = []

	if not has_gem_cells():
		return found

	for cell in cells:
		var id: int = cells[cell]

		if CellMaterials.is_gem(id) and not found.has(id):
			found.append(id)

	found.sort()
	return found


# The gem most of its gem cells are made of. -1 without gems.
func get_main_gem() -> int:
	var counts: Dictionary[int, int] = {}
	var best := -1

	for cell in cells:
		var id: int = cells[cell]

		if CellMaterials.is_gem(id):
			counts[id] = counts.get(id, 0) + 1

			if best < 0 or counts[id] > counts[best]:
				best = id

	return best


# Valuable ore cells the player has seen. revealed_ore also holds seen ice.
func get_revealed_ore_count() -> int:
	var count := 0

	for cell in revealed_ore:
		if cells.get(cell, -1) == ore_type:
			count += 1

	return count


# Gem cells the player has seen (a cut, a precision scanner), by gem: CellMaterials.Id -> cells.
func get_revealed_gem_cells() -> Dictionary[int, int]:
	var counts: Dictionary[int, int] = {}

	for cell in revealed_ore:
		var id: int = cells.get(cell, -1)

		if id >= 0 and CellMaterials.is_gem(id):
			counts[id] = counts.get(id, 0) + 1

	return counts


# A random cell among the candidates, soft ones much more likely (weight 1 / hardness²).
func pick_soft_cell(candidates: Array[Vector2i]) -> Vector2i:
	return candidates[_pick_soft_index(candidates)]


# Reveals every ore cell (ice included) within radius (px) of a global point, however deep. For the
# survey probe.
# Returns how many cells were revealed just now.
func reveal_ore_near(global_point: Vector2, radius: float) -> int:
	var center := to_local(global_point) / cell_size
	var radius_cells := radius / cell_size
	var newly_revealed: Array[Vector2i] = []

	for cell in cells:
		if not CellMaterials.is_hidden_when_buried(cells[cell]) or revealed_ore.has(cell):
			continue

		if (Vector2(cell) + Vector2(0.5, 0.5)).distance_squared_to(center) <= radius_cells * radius_cells:
			revealed_ore[cell] = true
			newly_revealed.append(cell)

	if not newly_revealed.is_empty():
		_look.repaint(newly_revealed, cells, revealed_ore, glowing_gems)

	return newly_revealed.size()


# Valuable ore cells left in this body, seen or not. For the precision scanner's estimate.
func get_ore_cell_count() -> int:
	return _ore_count


# Water ice cells left, seen or not.
func get_ice_cell_count() -> int:
	return _ice_count


# Reveals the ore cells (ice included) among these, however deep. For the precision scanner.
# Returns how many cells were revealed just now.
func reveal_ore_cells(cell_list: Array[Vector2i]) -> int:
	var newly_revealed: Array[Vector2i] = []

	for cell in cell_list:
		if not cells.has(cell) or not CellMaterials.is_hidden_when_buried(cells[cell]) or revealed_ore.has(cell):
			continue

		revealed_ore[cell] = true
		heat_cells.erase(cell) # Seen for real now: no need for the blur
		newly_revealed.append(cell)

	if not newly_revealed.is_empty():
		_look.repaint(newly_revealed, cells, revealed_ore, glowing_gems)

	return newly_revealed.size()


# Records the cells a scanner's sweep crossed. The scanners use it for how much of the rock they've
# covered, and whether they've met ore yet.
func mark_scanned(cell_list: Array[Vector2i]) -> void:
	for cell in cell_list:
		if not cells.has(cell):
			continue

		scanned_cells[cell] = true

		if is_scan_find(cells[cell]):
			scan_found_ore = true
		elif CellMaterials.is_gas(cells[cell]):
			scan_found_gas = true


# Share of the cells a scanner's sweep has crossed, 0..1.
func get_scan_coverage() -> float:
	if cells.is_empty():
		return 0.0

	return float(scanned_cells.size()) / cells.size()


# Marks the ore and gem cells among these as picked up by a basic scanner: ScanOverlay shows them as a
# blurry heat map. Stays for good, and chunks keep it. Returns how many cells were added.
func add_heat(cell_list: Array[Vector2i]) -> int:
	var added := 0

	for cell in cell_list:
		var id: int = cells.get(cell, -1)
		var is_hidden_find := id == ore_type or id >= 0 and (CellMaterials.is_gem(id) or CellMaterials.is_gas(id)) # Ore, gems or gas

		if not is_hidden_find or revealed_ore.has(cell) or heat_cells.has(cell):
			continue

		heat_cells[cell] = true
		added += 1

	if added > 0:
		add_to_group(HEAT_GROUP)

	return added


# Removes the cells along a crack (a splitter's wedge, a lance's blast) and splits the rock along
# it, instead of waiting for the deferred pass: the caller pushes the pieces apart. This body keeps
# the biggest piece.
# on_split(pieces: Array[Asteroid], old_center: Vector2, old_velocity: Vector2, old_spin: float):
# the new pieces (not this body, empty if the crack didn't cut the rock through), and this body's
# centre, velocity and spin from before they left. Called right away for a small rock, a few frames
# later for a big one (RockSplitJob). Never called if this body goes away first, or if the caller does.
func split_along(crack: Array[Vector2i], on_split: Callable) -> void:
	var old_center := get_global_center()
	var old_velocity := linear_velocity
	var old_spin := angular_velocity

	for cell in crack:
		if cells.has(cell):
			_erase_cell(cell)

	if cells.is_empty():
		_vent_lost_gas()
		queue_free()
		return

	var pieces := _apply_cell_changes()

	if _split_job != null: # Started now, or already running: the pieces come later
		_split_callbacks.append(on_split)
		return

	on_split.call(pieces, old_center, old_velocity, old_spin)


# The cell at a global point, or the nearest one around it (within 2 cells). For anchors: a point
# on the surface (get_closest_point) sits on a cell's edge, and rounding can land just outside.
# May return a cell that isn't in `cells` if there's none around: check with cells.has().
func get_cell_near(global_point: Vector2) -> Vector2i:
	var local := to_local(global_point) / cell_size
	var guess := Vector2i(floori(local.x), floori(local.y))

	if cells.has(guess):
		return guess

	var best := guess
	var best_distance := INF

	for x in range(-2, 3):
		for y in range(-2, 3):
			var cell := guess + Vector2i(x, y)

			if not cells.has(cell):
				continue

			var distance := (Vector2(cell) + Vector2(0.5, 0.5)).distance_squared_to(local)

			if distance < best_distance:
				best_distance = distance
				best = cell

	return best


# The merged rectangles the collision is made of, in cell units.
func get_collision_rects() -> Array[Rect2i]:
	return _rects


# The shape used for a rectangle of this size (shared between rectangles of the same size).
func get_rect_shape(size_in_cells: Vector2i) -> RectangleShape2D:
	return _get_rect_shape(size_in_cells)


# Centre of all current cells. A chunk's origin is its parent's old origin, not its centre.
# From a running sum: no loop, cheap enough to call every frame on a giant.
func get_global_center() -> Vector2:
	if cells.is_empty():
		return global_position

	return to_global(_cell_sum / cells.size() * cell_size)


# Radius (px) of a circle around get_global_center() that holds every cell.
func get_bound_radius() -> float:
	return _bound_radius


# True if some cell may lie within `distance` of a global point. Cheap: a circle test.
func may_be_near(global_point: Vector2, distance: float) -> bool:
	var reach := _bound_radius + distance
	return get_global_center().distance_squared_to(global_point) <= reach * reach


# True if some cell may lie on the segment. Cheap: a circle test.
func may_cross(segment_start: Vector2, segment_end: Vector2) -> bool:
	var center := get_global_center()
	var closest := Geometry2D.get_closest_point_to_segment(center, segment_start, segment_end)
	return closest.distance_squared_to(center) <= _bound_radius * _bound_radius


# True if a cell of one body sits on a cell of the other. Walks the smaller body's cells: each one
# is tested at its centre and near its four corners, so a grazing touch along an edge doesn't count
# (the physics engine sorts that out gently). A circle test first: most pairs stop there.
func overlaps_cells_of(other: Asteroid) -> bool:
	if not is_instance_valid(other) or cells.is_empty() or other.cells.is_empty():
		return false

	var reach := _bound_radius + other.get_bound_radius()

	if get_global_center().distance_squared_to(other.get_global_center()) > reach * reach:
		return false

	var small: Asteroid = self if cells.size() <= other.cells.size() else other
	var big: Asteroid = other if small == self else self
	var to_big := big.global_transform.affine_inverse() * small.global_transform

	for cell in small.cells:
		for probe in OVERLAP_PROBES:
			var point := to_big * ((Vector2(cell) + probe) * small.cell_size) / big.cell_size

			if big.cells.has(Vector2i(floori(point.x), floori(point.y))):
				return true

	return false


# Collisions with `other` come back once the two no longer overlap, after `delay` at the earliest.
# Turning them back on while cells overlap makes the engine shove the bodies apart in one step:
# both fly off and spin wildly. A chunk that ended up inside its rock (the rock turned onto it,
# or its own spin swung it back in) stays a ghost until it's out.
# Not awaited by callers. Stops on its own if either body is freed.
func restore_collision_when_clear(other: Asteroid, delay: float) -> void:
	var tree := get_tree()

	if tree == null:
		return

	if delay > 0.0:
		await tree.create_timer(delay, false, true).timeout

	while is_instance_valid(other):
		if not overlaps_cells_of(other):
			remove_collision_exception_with(other)
			return

		await tree.create_timer(CLEAR_CHECK_INTERVAL, false, true).timeout


# Asteroids that may hold a cell within `distance` of a global point (a circle test, no cells).
# Use it before anything that walks cells or rectangles: with a field, there are hundreds of rocks.
# Several tools call it every physics step (the Harrier's grille and magnetic picker, the radar...),
# and every loose crumb adds a rock: the test is may_be_near()'s, written out here to save a call
# per rock. Keep the two in step.
static func find_near(tree: SceneTree, global_point: Vector2, distance: float) -> Array[Asteroid]:
	var found: Array[Asteroid] = []

	for node in tree.get_nodes_in_group(GROUP):
		var asteroid := node as Asteroid

		if asteroid == null:
			continue

		var count := asteroid.cells.size()
		var center := asteroid.global_position if count == 0 else asteroid.global_transform * (asteroid._cell_sum / count * asteroid.cell_size)
		var reach := asteroid._bound_radius + distance

		if center.distance_squared_to(global_point) <= reach * reach:
			found.append(asteroid)

	return found


func get_local_center() -> Vector2:
	return to_local(get_global_center())


# Returns the filled cells crossed by the segment, nearest first. max_count > 0 stops after that
# many (1 = just the first cell hit: most callers only need that).
# Only the part of the segment inside the rock's bounding circle is walked.
# Each hit: { "asteroid", "cell", "distance" (entry, px), "exit" (px) }
func get_cells_on_ray(ray_start: Vector2, ray_end: Vector2, max_count: int = 0) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []

	if cells.is_empty():
		return hits

	var to_local_space := global_transform.affine_inverse()
	var start := to_local_space * ray_start / cell_size # In "cell units"
	var end := to_local_space * ray_end / cell_size
	var length := start.distance_to(end)

	if length == 0.0:
		return hits

	var direction := (end - start) / length

	# Clip to the bounding circle, around the centre it was measured from (+ 1 cell, for safety)
	var radius := _bound_radius / cell_size + 1.0
	var to_start := start - _bound_center
	var b := direction.dot(to_start)
	var discriminant := b * b - (to_start.length_squared() - radius * radius)

	if discriminant < 0.0:
		return hits

	var root := sqrt(discriminant)
	var t_enter := maxf(-b - root, 0.0)
	var t_exit := minf(-b + root, length)

	if t_enter >= t_exit:
		return hits

	var origin := start + direction * t_enter
	var cell := Vector2i(floori(origin.x), floori(origin.y))

	var step_x := 1 if direction.x > 0.0 else -1
	var step_y := 1 if direction.y > 0.0 else -1
	var next_x := cell.x + 1 if step_x > 0 else cell.x
	var next_y := cell.y + 1 if step_y > 0 else cell.y
	var t_max_x := t_enter + (next_x - origin.x) / direction.x if direction.x != 0.0 else INF
	var t_max_y := t_enter + (next_y - origin.y) / direction.y if direction.y != 0.0 else INF
	var t_delta_x := absf(1.0 / direction.x) if direction.x != 0.0 else INF
	var t_delta_y := absf(1.0 / direction.y) if direction.y != 0.0 else INF

	var t := t_enter
	while t < t_exit:
		var t_next := minf(t_max_x, t_max_y)

		if cells.has(cell):
			hits.append({
				"asteroid": self,
				"cell": cell,
				"distance": t * cell_size,
				"exit": minf(t_next, length) * cell_size,
			})

			if max_count > 0 and hits.size() >= max_count:
				return hits

		if t_max_x < t_max_y:
			cell.x += step_x
			t_max_x += t_delta_x
		else:
			cell.y += step_y
			t_max_y += t_delta_y

		t = t_next

	return hits


# Every filled cell of every asteroid crossed by the segment, nearest first, at most max_count.
static func find_hits_on_ray(tree: SceneTree, ray_start: Vector2, ray_end: Vector2, max_count: int) -> Array[Dictionary]:
	var all: Array[Asteroid] = []
	all.assign(tree.get_nodes_in_group(GROUP))
	return find_hits_on_ray_among(all, ray_start, ray_end, max_count)


# Same, among these asteroids only (say, the ones find_near() returned a moment ago). For rays
# cast every frame: walking the whole field each time is what costs.
static func find_hits_on_ray_among(asteroids: Array[Asteroid], ray_start: Vector2, ray_end: Vector2, max_count: int) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []

	for asteroid in asteroids:
		if not is_instance_valid(asteroid) or not asteroid.may_cross(ray_start, ray_end):
			continue

		# Each rock's first max_count cells are enough: the overall first max_count are among them
		hits.append_array(asteroid.get_cells_on_ray(ray_start, ray_end, max_count))

	hits.sort_custom(_is_closer)
	return hits.slice(0, max_count)


# Point of this asteroid nearest to a global point. Uses the merged rectangles, not the cells:
# a few dozen checks instead of thousands.
func get_closest_point(global_point: Vector2) -> Vector2:
	var local_point := to_local(global_point) / cell_size
	var best := local_point
	var best_distance := INF

	for rect in _rects:
		var area := Rect2(rect)
		var candidate := local_point.clamp(area.position, area.end)
		var distance := candidate.distance_squared_to(local_point)

		if distance < best_distance:
			best_distance = distance
			best = candidate

	return to_global(best * cell_size)


# Direction from the rock toward open space at this group of cells (global, normalized).
# The solid cells around the group (the group itself excluded) lie on the rock's side: their
# offsets add up to a vector pointing into the rock, so the opposite way is out. That works on
# the outer surface and inside a crater or a drill hole alike.
# If the neighbourhood is balanced (a lone chunk), falls back to "away from the asteroid's centre".
# Call it before detaching the group: it needs the cells still in place.
func get_outward_direction(part: Array[Vector2i], radius: int = 5) -> Vector2:
	var in_part: Dictionary[Vector2i, bool] = {}
	var center := Vector2.ZERO

	for cell in part:
		in_part[cell] = true
		center += Vector2(cell)

	center /= part.size()

	var origin := Vector2i(roundi(center.x), roundi(center.y))
	var into_rock := Vector2.ZERO

	for x in range(-radius, radius + 1):
		for y in range(-radius, radius + 1):
			var cell := origin + Vector2i(x, y)

			if not cells.has(cell) or in_part.has(cell):
				continue

			var offset := Vector2(cell) - center

			if offset.length() <= radius:
				into_rock += offset

	var outward := -into_rock

	if outward.length_squared() < 0.01:
		outward = (center + Vector2(0.5, 0.5)) * cell_size - get_local_center()

	if outward.length_squared() < 0.01:
		outward = Vector2.RIGHT

	return global_transform.basis_xform(outward).normalized()


func get_part_global_center(part: Array[Vector2i]) -> Vector2:
	return _get_global_center(part)


# Velocity of this body's material at a global point: linear + spin.
func get_velocity_at(global_point: Vector2) -> Vector2:
	var offset := global_point - get_global_center()
	return linear_velocity + Vector2(-angular_velocity * offset.y, angular_velocity * offset.x)


func get_cells_near(center: Vector2i, radius: float) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	var r := ceili(radius)

	for x in range(-r, r + 1):
		for y in range(-r, r + 1):
			var cell := center + Vector2i(x, y)

			if cells.has(cell) and Vector2(x, y).length() <= radius:
				found.append(cell)

	return found


# Up to `count` cells connected to `start` by a side, grown in random directions. Includes start.
# prefer_soft: the growth favours soft cells (weight 1 / hardness²), so breaks follow the soft
# seams and tough patches tend to stay attached.
# gem_weight (with prefer_soft): above 0, gem cells get this weight instead, whatever their
# hardness. The drill passes a high one: its bites take gems with them, a stone whole if it fits.
func grow_part(start: Vector2i, count: int, prefer_soft: bool = false, gem_weight: float = 0.0) -> Array[Vector2i]:
	var part: Array[Vector2i] = []

	if not cells.has(start):
		return part

	var taken: Dictionary[Vector2i, bool] = { start: true }
	var frontier: Array[Vector2i] = [start]

	while part.size() < count and not frontier.is_empty():
		var index := _pick_soft_index(frontier, gem_weight) if prefer_soft else _rng.randi_range(0, frontier.size() - 1)
		var cell: Vector2i = frontier.pop_at(index)
		part.append(cell)

		for offset in NEIGHBOURS:
			var neighbour := cell + offset

			if cells.has(neighbour) and not taken.has(neighbour):
				taken[neighbour] = true
				frontier.append(neighbour)

	return part


# Cuts `part` out of this asteroid and throws it as a new chunk at `velocity`.
# If `part` is the whole asteroid, the asteroid itself takes the velocity.
# Returns the new chunk, or null if no chunk was made.
# mangles: a tool tore the part off (drill, projectile, charges): salvage in it may be wrecked on
# the way (WreckSalvage.mangle). A clean cut (grinder, splitter) passes false.
func detach_cells(part: Array[Vector2i], velocity: Vector2, mangles: bool = false) -> Asteroid:
	if part.is_empty():
		return null

	var volatile_cells: Array[Vector2i] = []

	if mangles and salvage != null:
		salvage.mangle(self, part)

		if is_live:
			for cell in part:
				if CellMaterials.get_material(cells[cell]).is_volatile:
					volatile_cells.append(cell)

	if part.size() >= cells.size():
		linear_velocity = velocity
		return null

	var chunk := _cut_out(part)
	chunk.linear_velocity = velocity
	chunk.angular_velocity = angular_velocity + _rng.randf_range(-detach_spin, detach_spin)

	# Same deferred pass as remove_cell(): split what the cut disconnected, rebuild shapes and mass.
	_request_changes()

	for cell in volatile_cells:
		_check_volatile(cell, CellMaterials.Id.PLASMA_CELL)

	return chunk


# Changes what a cell is made of, and how it looks. For salvage wrecked by a tool (WreckSalvage.mangle).
func set_cell_material(cell: Vector2i, material_id: int) -> void:
	if not cells.has(cell) or cells[cell] == material_id:
		return

	cells[cell] = material_id
	_look.repaint([cell], cells, revealed_ore, glowing_gems)

	if _split_job != null:
		_split_log_materials[cell] = material_id


# A lit wreck just lost a cell: a plasma cell may pop.
func _check_volatile(cell: Vector2i, lost_id: int) -> void:
	if is_live and salvage != null and CellMaterials.get_material(lost_id).is_volatile:
		salvage.on_volatile_lost(self, cell)


# Cuts this body into two halves with the same number of cells (give or take one), across its
# longest axis, so both halves come out compact. The second half becomes a new chunk.
# The halves get pushed apart at separation_speed, each in its own direction. No cell is lost.
# Returns the new chunk, or null if there's nothing to cut (a single cell).
func split_in_halves(separation_speed: float) -> Asteroid:
	if cells.size() < 2:
		return null

	var axis := _get_long_axis()
	var sorted: Array[Vector2i] = []
	sorted.assign(cells.keys())
	sorted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return Vector2(a).dot(axis) < Vector2(b).dot(axis))

	var far_half := sorted.slice(floori(sorted.size() * 0.5))
	var push := global_transform.basis_xform(axis).normalized() * separation_speed * 0.5
	var spin := angular_velocity
	var half := detach_cells(far_half, linear_velocity + push)

	if half == null:
		return null

	half.angular_velocity = spin # No random extra spin: the halves sit in the hold
	linear_velocity -= push

	# Across the long axis, an odd shape can leave a half in pieces. Its deferred pass splits it.
	half._request_changes()
	return half


# Several cells can change in the same frame (laser penetration, a chunk breaking off):
# split, rebuild the shapes and update the mass once, after all of them.
# Deferred calls run before the next physics step, so the collision is never stale in physics.
func _request_changes() -> void:
	if not _changes_pending:
		_changes_pending = true
		_apply_cell_changes.call_deferred()


# Direction (in this body's space, normalized) along which the cells spread the most.
# It's the main axis of their spread: angle = atan2(2 Sxy, Sxx - Syy) / 2, from the covariance.
func _get_long_axis() -> Vector2:
	var center := Vector2.ZERO

	for cell in cells:
		center += Vector2(cell)

	center /= cells.size()

	var sxx := 0.0
	var sxy := 0.0
	var syy := 0.0

	for cell in cells:
		var offset := Vector2(cell) - center
		sxx += offset.x * offset.x
		sxy += offset.x * offset.y
		syy += offset.y * offset.y

	return Vector2.from_angle(0.5 * atan2(2.0 * sxy, sxx - syy))


# Index of a random candidate, soft ones much more likely (weight 1 / hardness²). gem_weight: see
# grow_part().
func _pick_soft_index(candidates: Array[Vector2i], gem_weight: float = 0.0) -> int:
	var weights := PackedFloat32Array()

	for cell in candidates:
		if gem_weight > 0.0 and CellMaterials.is_gem(cells[cell]):
			weights.append(gem_weight)
			continue

		var hardness := get_hardness(cell)
		weights.append(1.0 / (hardness * hardness))

	return _rng.rand_weighted(weights)


func _update_mass() -> void:
	mass = cells.size() * mass_per_cell


# Everything that follows from the cells gone since last time (_removed), worked out around them only.
# Returns the chunks that broke off (split_along uses them).
func _apply_cell_changes() -> Array[Asteroid]:
	_changes_pending = false

	if cells.is_empty():
		_vent_lost_gas()
		_removed.clear()
		return []

	if _gas_count > 0:
		_breach_pockets_by(0) # Before the split: an opened pocket's cells go too

	if cells.is_empty():
		_vent_lost_gas()
		_removed.clear()
		queue_free()
		return []

	var split_from := _removed.size()
	var broken_off: Array[Asteroid] = []
	var split_starts: Array[Vector2i] = []

	if _split_job != null:
		pass # The job's pieces don't know about these cells yet: they're replayed on them, and split there (_finish_split_job)
	elif allow_split_job and cells.size() >= ASYNC_SPLIT_MIN_CELLS:
		split_starts = _get_split_starts() # The job starts at the end of this pass, once the cut is fully done
	else:
		broken_off = _split_disconnected_parts() # Adds the cells of broken-off parts to _removed

	if _gas_count > 0:
		_breach_pockets_by(split_from) # Crumbs too small to be chunks are gone: what they touched is open
		_find_thin_walls()

	_vent_lost_gas()
	var newly_banded := _grow_band()
	var newly_revealed: Array[Vector2i] = []

	for cell in newly_banded:
		if CellMaterials.shows_in_band(cells[cell]) and not revealed_ore.has(cell):
			revealed_ore[cell] = true
			glowing_gems.erase(cell) # Seen now: it shines like a gem instead
			newly_revealed.append(cell)

	newly_revealed.append_array(_light_glowing_gems())
	_look.repaint(newly_revealed, cells, revealed_ore, glowing_gems)
	_look.patch_cells(_removed + newly_banded, cells, _band)
	_remerge_rects()
	_apply_shapes()
	_update_mass()
	_removed.clear()
	_forget_gone_finds()

	if split_starts.size() >= 2:
		_start_split_job(split_starts)

	return broken_off


# The scanners' finds stop counting once nothing of them is left in this body (mined out, cut off
# with a chunk, pocket drained): a basic scanner must never hint at something that isn't there.
func _forget_gone_finds() -> void:
	if not has_scan_finds():
		scan_found_ore = false

	if not has_gas_cells():
		scan_found_gas = false


# A cut (_removed) within GLOW_RANGE cells of a buried glowing gem lights it up, and all the other
# glowing cells of the rock with it: a rock holds one such stone, so the whole stone glows at once.
# Returns the cells lit now, to repaint.
func _light_glowing_gems() -> Array[Vector2i]:
	var lit: Array[Vector2i] = []
	var waiting: Array[Vector2i] = []

	for cell in _glow_cells:
		if cells.has(cell) and not revealed_ore.has(cell) and not glowing_gems.has(cell):
			waiting.append(cell)

	_glow_cells = waiting

	if _glow_cells.is_empty() or _removed.is_empty() or not _is_cut_near(_glow_cells):
		return lit

	for cell in _glow_cells:
		glowing_gems[cell] = true
		lit.append(cell)

	_glow_cells.clear()
	return lit


# True if a cell of _removed is within GLOW_RANGE of one of these cells. A big break (a chunk of
# thousands of cells) looks around each target instead of going through every removed cell.
func _is_cut_near(targets: Array[Vector2i]) -> bool:
	var reach := OreTraits.GLOW_RANGE
	var reach_squared := reach * reach

	if _removed.size() * targets.size() <= 20000:
		for target in targets:
			for cell in _removed:
				if Vector2(cell - target).length_squared() <= reach_squared:
					return true

		return false

	var removed_set: Dictionary[Vector2i, bool] = {}

	for cell in _removed:
		removed_set[cell] = true

	var steps := floori(reach)

	for target in targets:
		for y in range(-steps, steps + 1):
			for x in range(-steps, steps + 1):
				if x * x + y * y <= reach_squared and removed_set.has(target + Vector2i(x, y)):
					return true

	return false


# A cut opens the rock: cells near the hole may now be within visible_depth layers of open space.
# The band only grows (a cut never fills space), so a short search from the hole's edge is enough.
# Returns the cells that just joined the band.
func _grow_band() -> Array[Vector2i]:
	var added: Array[Vector2i] = []
	var reached: Dictionary[Vector2i, bool] = {}
	var layer_cells: Array[Vector2i] = []

	for cell in _removed:
		_band.erase(cell)

		for offset in NEIGHBOURS:
			var neighbour := cell + offset

			if cells.has(neighbour) and not reached.has(neighbour):
				reached[neighbour] = true
				layer_cells.append(neighbour)

	var layer := 1

	while not layer_cells.is_empty():
		for cell in layer_cells:
			if not _band.has(cell):
				_band[cell] = true
				added.append(cell)

		if layer >= visible_depth:
			break

		var next_layer: Array[Vector2i] = []

		for cell in layer_cells:
			for offset in NEIGHBOURS:
				var neighbour := cell + offset

				if cells.has(neighbour) and not reached.has(neighbour):
					reached[neighbour] = true
					next_layer.append(neighbour)

		layer_cells = next_layer
		layer += 1

	return added


# Rectangles never overlap, so each removed cell belonged to exactly one. Only those rectangles
# are merged again, from the cells they still hold. The others stay as they are.
# The result can hold a few more rectangles than a full merge would: it can't join a new
# rectangle with an untouched one. Cheap compared with merging tens of thousands of cells.
func _remerge_rects() -> void:
	var removed_by_row: Dictionary[int, Array] = {}

	for cell in _removed:
		if not removed_by_row.has(cell.y):
			removed_by_row[cell.y] = []

		removed_by_row[cell.y].append(cell.x)

	var kept: Array[Rect2i] = []
	var loose := PackedInt64Array() # Row keys (see merge_cells) of the cells left in the touched rectangles

	for rect in _rects:
		if not _rect_lost_cells(rect, removed_by_row):
			kept.append(rect)
			continue

		for y in range(rect.position.y, rect.end.y):
			var row_key := (y + ROW_KEY_OFFSET) * ROW_KEY_STRIDE + ROW_KEY_OFFSET

			for x in range(rect.position.x, rect.end.x):
				if cells.has(Vector2i(x, y)):
					loose.append(row_key + x)

	if not loose.is_empty():
		loose.sort()
		kept.append_array(_merge_sorted_keys(loose))

	_rects = kept


static func _rect_lost_cells(rect: Rect2i, removed_by_row: Dictionary[int, Array]) -> bool:
	for y in range(rect.position.y, rect.end.y):
		if not removed_by_row.has(y):
			continue

		for x in removed_by_row[y]:
			if x >= rect.position.x and x < rect.end.x:
				return true

	return false


# Replaces every collision shape with one rectangle per merged rectangle.
# Each rectangle gets its own shape owner, whose transform puts the shape on the rectangle's centre.
# This matters: Godot computes the centre of mass (and inertia) from the shapes' origins,
# weighted by area. Shapes with their geometry offset from their origin give a wrong centre of mass.
func _apply_shapes() -> void:
	for owner_id in get_shape_owners():
		remove_shape_owner(owner_id)

	for rect in _rects:
		var owner_id := create_shape_owner(self)
		var center := (Vector2(rect.position) + Vector2(rect.size) * 0.5) * cell_size
		shape_owner_set_transform(owner_id, Transform2D(0.0, center))
		shape_owner_add_shape(owner_id, _get_rect_shape(rect.size))

	shapes_rebuilt.emit()


func _get_rect_shape(size_in_cells: Vector2i) -> RectangleShape2D:
	if not _rect_shapes.has(size_in_cells):
		var shape := RectangleShape2D.new()
		shape.size = Vector2(size_in_cells) * cell_size
		_rect_shapes[size_in_cells] = shape

	return _rect_shapes[size_in_cells]


# Merges cells into rectangles: horizontal runs first, then a run grows downward
# while the next row has a run with exactly the same start and width.
# A round asteroid of ~1800 cells becomes roughly 50-100 rectangles.
# Static so SmelterChunk (cells inside the smelter) can use it too.
# Untyped Array on purpose: accepts both Array[Vector2i] and cells.keys().
# Each cell is packed in one integer, its row key (ROW_KEY_OFFSET, ROW_KEY_STRIDE), so the engine
# sorts them row by row, left to right: ten times faster than sort_custom() on a giant.
static func merge_cells(cell_list: Array) -> Array[Rect2i]:
	var keys := PackedInt64Array()
	keys.resize(cell_list.size())
	var i := 0

	for cell: Vector2i in cell_list:
		keys[i] = (cell.y + ROW_KEY_OFFSET) * ROW_KEY_STRIDE + cell.x + ROW_KEY_OFFSET
		i += 1

	keys.sort()
	return _merge_sorted_keys(keys)


# merge_cells() on cells already packed into row keys and sorted. Works on the keys
# directly: a cut on a giant re-merges thousands of cells, and turning each back into a Vector2i
# first doubled the cost. The cell to the right of a key is the key + 1.
static func _merge_sorted_keys(keys: PackedInt64Array) -> Array[Rect2i]:
	var rects: Array[Rect2i] = []

	if keys.is_empty():
		return rects

	var count := keys.size()
	var open: Dictionary[Vector2i, int] = {} # (start x, width) -> rect ending on the previous row
	var next_open: Dictionary[Vector2i, int] = {}
	@warning_ignore("integer_division")
	var row: int = keys[0] / ROW_KEY_STRIDE - ROW_KEY_OFFSET - 2
	var i := 0

	while i < count:
		var start_key := keys[i]
		var width := 1

		while i + width < count and keys[i + width] == start_key + width:
			width += 1

		i += width
		@warning_ignore("integer_division")
		var start := Vector2i(start_key % ROW_KEY_STRIDE - ROW_KEY_OFFSET, start_key / ROW_KEY_STRIDE - ROW_KEY_OFFSET)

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


# Cells grouped by how they look (CellMaterials.get_display_id), each group merged into rectangles.
# Display material id -> Array[Rect2i]. Static: SmelterChunk uses it (chunks in the smelter are drawn flat).
static func merge_cells_by_look(materials: Dictionary[Vector2i, int], revealed: Dictionary[Vector2i, bool]) -> Dictionary[int, Array]:
	var groups: Dictionary[int, Array] = {}

	for cell in materials:
		var id := CellMaterials.get_display_id(materials[cell], revealed.has(cell))

		if not groups.has(id):
			groups[id] = []

		groups[id].append(cell)

	var merged: Dictionary[int, Array] = {}

	for id in groups:
		merged[id] = merge_cells(groups[id])

	return merged


# Returns the chunks it made.
func _split_disconnected_parts() -> Array[Asteroid]:
	var chunks: Array[Asteroid] = []
	var parts := _find_broken_off_parts()

	if parts.is_empty():
		return chunks

	var parent_center := get_global_center() # Before the parts leave

	for part: Array[Vector2i] in parts:
		if part.size() >= min_chunk_cells:
			chunks.append(_spawn_chunk(part, parent_center))
		else:
			_erase_cells(part)

	return chunks


# A cut can break the rock in pieces. Only the cells around the cut can tell: a search starts
# from each of them, all side by side, one cell per turn. Searches that meet are in the same piece
# and merge. A search that runs out of cells has walked a whole piece. Once a single search is
# still running, the rest of the rock is one piece: no need to walk it.
# The pieces run out in order of size, smallest first, so the one left is the biggest: it stays
# in this body. Returns the pieces that leave.
func _find_broken_off_parts() -> Array[Array]:
	return find_parts(cells, _get_split_starts())


# The cells next to the cut (_removed), each once: where the search for pieces starts.
func _get_split_starts() -> Array[Vector2i]:
	var starts: Array[Vector2i] = []
	var listed: Dictionary[Vector2i, bool] = {}

	for cell in _removed:
		for offset in NEIGHBOURS:
			var neighbour := cell + offset

			if cells.has(neighbour) and not listed.has(neighbour):
				listed[neighbour] = true
				starts.append(neighbour)

	return starts


# See _find_broken_off_parts(). Static: RockSplitJob calls it on a worker thread, on a copy of the cells.
static func find_parts(materials: Dictionary[Vector2i, int], starts: Array[Vector2i]) -> Array[Array]:
	var parts: Array[Array] = []
	var seen: Dictionary[Vector2i, int] = {} # Cell -> the search that reached it first

	if starts.size() < 2:
		return parts

	for i in starts.size():
		seen[starts[i]] = i

	var merged_into: Array[int] = [] # Search -> the search it merged into (itself if it didn't)
	var frontiers: Array[Array] = []
	var walked: Array[Array] = []

	for i in starts.size():
		merged_into.append(i)
		frontiers.append([starts[i]])
		walked.append([starts[i]])

	var running := starts.size()
	var finished: Array[int] = []
	var live: Array[int] = [] # Searches still running, in order. Rebuilt each turn: a big cut starts hundreds of searches, and near the end only two or three are left

	for i in starts.size():
		live.append(i)

	while running > 1:
		var still_live: Array[int] = []

		for i in live:
			if merged_into[i] != i or frontiers[i].is_empty():
				continue

			var cell: Vector2i = frontiers[i].pop_back()

			for offset in NEIGHBOURS:
				var neighbour := cell + offset

				if not materials.has(neighbour):
					continue

				if not seen.has(neighbour):
					seen[neighbour] = i
					frontiers[i].append(neighbour)
					walked[i].append(neighbour)
					continue

				var other := _find_search(merged_into, seen[neighbour])

				if other != i:
					merged_into[other] = i
					frontiers[i].append_array(frontiers[other])
					walked[i].append_array(walked[other])
					frontiers[other].clear()
					walked[other].clear()
					running -= 1

			if frontiers[i].is_empty():
				finished.append(i)
				running -= 1
			else:
				still_live.append(i)

			if running <= 1:
				break

		live = still_live

	if running == 0:
		# Every piece was walked to the end: the biggest stays.
		var biggest := finished[0]

		for i in finished:
			if walked[i].size() > walked[biggest].size():
				biggest = i

		finished.erase(biggest)

	for i in finished:
		var part: Array[Vector2i] = []
		part.assign(walked[i])
		parts.append(part)

	return parts


# --- Splits on a worker thread (RockSplitJob)


# The cut is done (cells gone, band, textures, shapes): the rest runs on copies.
func _start_split_job(starts: Array[Vector2i]) -> void:
	var job := RockSplitJob.new()
	job.cells = cells.duplicate()
	job.band = _band.duplicate()
	job.revealed = revealed_ore.duplicate()
	job.glowing = glowing_gems.duplicate()
	job.look = _look.copy_for_thread()
	job.starts = starts
	job.ore_type = ore_type
	job.min_chunk_cells = min_chunk_cells
	job.task = WorkerThreadPool.add_task(job.run, false, "Split asteroid")
	_split_job = job
	set_physics_process(true)


func _finish_split_job() -> void:
	var job := _split_job
	WorkerThreadPool.wait_for_task_completion(job.task)
	_split_job = null
	set_physics_process(false)

	var callbacks := _split_callbacks
	var lost := _split_log
	var changed := _split_log_materials
	_split_callbacks = []
	_split_log = []
	_split_log_materials = {}

	var old_center := get_global_center()
	var old_velocity := linear_velocity
	var old_spin := angular_velocity
	var chunks: Array[Asteroid] = []

	if not job.owner.is_empty():
		chunks = _take_split(job, old_center)

	# What happened to the rock meanwhile, on the piece that now holds each cell
	var bodies: Array[Asteroid] = [self]
	bodies.append_array(chunks)

	for cell in changed:
		var body := _get_holder(bodies, job.owner, cell)

		if body != null:
			body.set_cell_material(cell, changed[cell])

	for cell in lost:
		var body := _get_holder(bodies, job.owner, cell)

		if body != null:
			body._replay_loss(cell)

	for on_split in callbacks:
		if on_split.is_valid():
			on_split.call(chunks, old_center, old_velocity, old_spin)


# This body keeps what stays, as the job worked it out. The pieces that leave become chunks.
func _take_split(job: RockSplitJob, old_center: Vector2) -> Array[Asteroid]:
	cells = job.cells
	_band = job.band
	_rects = job.rects
	_take_counts(job.counts)
	_look.set_cells_data(job.look.get_cells_data())

	for cell in job.crumb_gas:
		_lost_gas[cell] = Vector2(job.crumb_gas[cell], get_gas_in_cell(cell))

	var chunks: Array[Asteroid] = []

	for piece in job.pieces:
		var chunk := _new_chunk()
		chunk.prepared = piece
		chunk.cells = piece.cells
		var center: Vector2 = piece.counts["cell_sum"] / piece.cells.size()
		var offset := to_global(center * cell_size) - old_center
		chunk.linear_velocity = linear_velocity + Vector2(-angular_velocity * offset.y, angular_velocity * offset.x) + offset.normalized() * split_kick
		chunk.angular_velocity = angular_velocity
		chunks.append(chunk)

	# Flags of the cells that leave go with them. Crumbs lose theirs
	_hand_over(revealed_ore, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c.revealed_ore))
	_hand_over(glowing_gems, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c.glowing_gems))
	_hand_over(heat_cells, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c.heat_cells))
	_hand_over(scanned_cells, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c.scanned_cells))
	_hand_over(damage, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c.damage))
	_hand_over(_damage_memory_left, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c._damage_memory_left))
	_hand_over(gas_left, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c.gas_left))
	_hand_over(gas_fizz, job.owner, chunks.map(func(c: Asteroid) -> Dictionary: return c.gas_fizz))

	var space := _get_space()

	for chunk in chunks:
		chunk._find_scan_finds()
		space.add_child(chunk)

	_apply_shapes()
	_update_mass()
	_forget_gone_finds()
	_vent_lost_gas()
	return chunks


# Moves the entries of cells that left to their chunk's dictionary (same index as in job.owner).
static func _hand_over(source: Dictionary, owner: Dictionary[Vector2i, int], targets: Array) -> void:
	for cell: Vector2i in source.keys():
		var index: int = owner.get(cell, -2)

		if index == -2:
			continue

		if index >= 0:
			var target: Dictionary = targets[index]
			target[cell] = source[cell]

		source.erase(cell)


# A chunk out of a job: its scanned cells came with it. Did a scanner find something in them?
func _find_scan_finds() -> void:
	for cell in scanned_cells:
		if is_scan_find(cells[cell]):
			scan_found_ore = true
		elif CellMaterials.is_gas(cells[cell]):
			scan_found_gas = true

		if scan_found_ore and scan_found_gas:
			return


# The body that holds this cell since the split: this one, or the chunk of job.owner. Null for a crumb.
# bodies: this one first, then the chunks in job order.
static func _get_holder(bodies: Array[Asteroid], owner: Dictionary[Vector2i, int], cell: Vector2i) -> Asteroid:
	var index: int = owner.get(cell, -2) # -2: it stayed

	if index == -1:
		return null

	var body := bodies[index + 1] if index >= 0 else bodies[0]
	return body if is_instance_valid(body) else null


# A cell this rock lost while a job ran. Its gas already vented then. If the copy brought it
# back, it goes again. Either way the cell goes through the deferred pass (it may split the piece).
func _replay_loss(cell: Vector2i) -> void:
	if cells.has(cell):
		_is_moving_cells = true
		_erase_cell(cell)
		_is_moving_cells = false
	else:
		_removed.append(cell)

	if cells.is_empty():
		queue_free()
		return

	_request_changes()


static func _find_search(merged_into: Array[int], search: int) -> int:
	while merged_into[search] != search:
		search = merged_into[search]

	return search


# The chunk copies this body's transform and keeps the same cell coordinates,
# so every cell stays exactly where it was on screen.
func _spawn_chunk(part: Array[Vector2i], parent_center: Vector2) -> Asteroid:
	# Same local coordinates and same transform: the chunk's centre can be computed from here.
	var offset := _get_global_center(part) - parent_center
	var chunk := _cut_out(part)
	var spin_velocity := Vector2(-angular_velocity * offset.y, angular_velocity * offset.x)
	var kick := offset.normalized() * split_kick

	chunk.linear_velocity = linear_velocity + spin_velocity + kick
	chunk.angular_velocity = angular_velocity
	return chunk


# Moves these cells (their materials, and which ore has been seen) out of this body into a new
# chunk, exactly where they were. The caller gives the chunk its velocity.
func _cut_out(part: Array[Vector2i]) -> Asteroid:
	var chunk := _new_chunk()
	chunk.inherited_look = _look

	for cell in part:
		chunk.cells[cell] = cells[cell]

		if revealed_ore.has(cell):
			chunk.revealed_ore[cell] = true

		if heat_cells.has(cell):
			chunk.heat_cells[cell] = true

		if glowing_gems.has(cell):
			chunk.glowing_gems[cell] = true

		if scanned_cells.has(cell):
			chunk.scanned_cells[cell] = true

			if is_scan_find(cells[cell]):
				chunk.scan_found_ore = true
			elif CellMaterials.is_gas(cells[cell]):
				chunk.scan_found_gas = true

		if damage.has(cell):
			chunk.damage[cell] = damage[cell]
			chunk._damage_memory_left[cell] = _damage_memory_left[cell]

		if gas_left.has(cell):
			chunk.gas_left[cell] = gas_left[cell]

		if gas_fizz.has(cell):
			chunk.gas_fizz[cell] = true

	_is_moving_cells = true
	_erase_cells(part)
	_is_moving_cells = false
	_get_space().add_child(chunk)
	return chunk


# Where cut-off chunks go: space, even while this body rides on something (space_parent).
func _get_space() -> Node:
	return space_parent if is_instance_valid(space_parent) else get_parent()


# A chunk with this body's settings, exactly where this body is. No cells yet, not in the tree.
func _new_chunk() -> Asteroid:
	var chunk: Asteroid = load(scene_file_path).instantiate()
	chunk.cell_size = cell_size
	chunk.mass_per_cell = mass_per_cell
	chunk.visible_depth = visible_depth
	chunk.ore_type = ore_type
	chunk.look_seed = look_seed
	chunk.core_shade = core_shade
	chunk.edge_shade = edge_shade
	chunk.outline_color = outline_color
	chunk.charted = charted
	chunk.salvage = salvage # Never live: a piece cut off a lit wreck is safe
	chunk.allow_split_job = allow_split_job

	var space := _get_space()
	var space_2d := space as Node2D

	if space == get_parent():
		chunk.transform = transform # Same parent node, so local transform = same place
	elif space_2d != null:
		chunk.transform = space_2d.global_transform.affine_inverse() * global_transform
	else:
		chunk.transform = global_transform

	return chunk


func _erase_cells(part: Array[Vector2i]) -> void:
	for cell in part:
		_erase_cell(cell)


# Every removal goes through here: it keeps the centre and the ore count up to date, and lists
# the cell for the next _apply_cell_changes().
func _erase_cell(cell: Vector2i) -> void:
	if cells[cell] == ore_type:
		_ore_count -= 1
	elif CellMaterials.is_valuable_ore(cells[cell]):
		_stray_ore_count -= 1
	elif cells[cell] == CellMaterials.Id.WATER_ICE:
		_ice_count -= 1
	elif CellMaterials.is_gem(cells[cell]):
		_gem_count -= 1
	elif CellMaterials.is_gas(cells[cell]):
		_gas_count -= 1

		if not _is_moving_cells:
			_lost_gas[cell] = Vector2(cells[cell], get_gas_in_cell(cell))

		gas_left.erase(cell)
		gas_fizz.erase(cell)

	_cell_sum -= Vector2(cell) + Vector2(0.5, 0.5)
	cells.erase(cell)
	revealed_ore.erase(cell)
	glowing_gems.erase(cell)
	heat_cells.erase(cell)
	scanned_cells.erase(cell)
	_forget_damage(cell)
	_removed.append(cell)
	was_cut = true

	if _split_job != null:
		_split_log.append(cell)


func _forget_damage(cell: Vector2i) -> void:
	damage.erase(cell)
	_damage_memory_left.erase(cell)


# Untyped Array on purpose: accepts both Array[Vector2i] and cells.keys().
func _get_global_center(cell_list: Array) -> Vector2:
	var sum := Vector2.ZERO

	for cell in cell_list:
		sum += Vector2(cell) + Vector2(0.5, 0.5)

	return to_global(sum / cell_list.size() * cell_size)


static func _is_closer(a: Dictionary, b: Dictionary) -> bool:
	return a["distance"] < b["distance"]


# --- Gas pockets (see the header and CellMaterials.GASES)


func has_gas_cells() -> bool:
	return _gas_count > 0


# Units of gas a pocket cell still holds.
func get_gas_in_cell(cell: Vector2i) -> float:
	return gas_left.get(cell, GAS_PER_CELL)


# Every pocket in this body: groups of gas cells of the same gas, touching by a side.
func get_gas_pockets() -> Array[Array]:
	var pockets: Array[Array] = []

	if _gas_count <= 0:
		return pockets

	var seen: Dictionary[Vector2i, bool] = {}

	for cell in cells:
		if seen.has(cell) or not CellMaterials.is_gas(cells[cell]):
			continue

		var pocket := get_pocket_at(cell)

		for pocket_cell in pocket:
			seen[pocket_cell] = true

		pockets.append(pocket)

	return pockets


# The pocket this gas cell belongs to. Empty if the cell holds no gas.
func get_pocket_at(start: Vector2i) -> Array[Vector2i]:
	var pocket: Array[Vector2i] = []

	if not cells.has(start) or not CellMaterials.is_gas(cells[start]):
		return pocket

	var gas: int = cells[start]
	var reached: Dictionary[Vector2i, bool] = { start: true }
	pocket.append(start)
	var i := 0

	while i < pocket.size():
		for offset in NEIGHBOURS:
			var neighbour := pocket[i] + offset

			if not reached.has(neighbour) and cells.get(neighbour, -1) == gas:
				reached[neighbour] = true
				pocket.append(neighbour)

		i += 1

	return pocket


func get_pocket_units(pocket: Array) -> float:
	var units := 0.0

	for cell: Vector2i in pocket:
		if cells.has(cell):
			units += get_gas_in_cell(cell)

	return units


# The pocket's gas (CellMaterials.Id), -1 if it's gone.
func get_pocket_gas(pocket: Array) -> int:
	for cell: Vector2i in pocket:
		if cells.has(cell):
			return cells[cell]

	return -1


# The player knows of it: a scanner saw it (heat or revealed), a probe revealed it, or it hisses.
func is_pocket_known(pocket: Array) -> bool:
	for cell: Vector2i in pocket:
		if revealed_ore.has(cell) or heat_cells.has(cell) or gas_fizz.has(cell):
			return true

	return false


func get_known_pockets() -> Array[Array]:
	var known: Array[Array] = []

	for pocket in get_gas_pockets():
		if is_pocket_known(pocket):
			known.append(pocket)

	return known


# Gas cells the player has seen (precision scanner, probe), by gas: units. For the precision readout.
func get_revealed_gas() -> Dictionary[int, float]:
	var found: Dictionary[int, float] = {}

	if _gas_count <= 0:
		return found

	for cell in revealed_ore:
		var id: int = cells.get(cell, -1)

		if id >= 0 and CellMaterials.is_gas(id):
			found[id] = found.get(id, 0.0) + get_gas_in_cell(cell)

	return found


# Takes up to `units` out of a sealed pocket (a straw, a siphon). The pocket stays sealed: an empty
# pocket's cells go quietly, leaving a hollow. Returns the units taken.
func drain_pocket(pocket: Array, units: float) -> float:
	var taken := 0.0

	for cell: Vector2i in pocket:
		if taken >= units:
			break

		if not cells.has(cell):
			continue

		var left := get_gas_in_cell(cell)
		var take := minf(left, units - taken)
		gas_left[cell] = left - take
		taken += take

	if get_pocket_units(pocket) <= 0.001:
		_is_moving_cells = true # Empty: nothing is lost

		for cell: Vector2i in pocket:
			if cells.has(cell):
				_erase_cell(cell)

		_is_moving_cells = false

		if cells.is_empty():
			queue_free()
		else:
			_request_changes()

	return taken


# Opens every pocket at once, venting where each one sits. For a chunk brought into the hold: the
# hold's machinery can't handle a rock with gas inside, so the pockets pop and the gas fills the hold.
func breach_all_gas() -> void:
	for pocket in get_gas_pockets():
		_vent_pocket(pocket, pocket[0])

	if cells.is_empty():
		queue_free()
	else:
		_request_changes()


# Pockets with a cell next to a cell gone since `from_index` in _removed are open now: they vent.
func _breach_pockets_by(from_index: int) -> void:
	var end := _removed.size()

	for i in range(from_index, end):
		var hole := _removed[i]

		for offset in NEIGHBOURS:
			var neighbour := hole + offset

			if cells.has(neighbour) and CellMaterials.is_gas(cells[neighbour]):
				_vent_pocket(get_pocket_at(neighbour), hole)


# Gas cells with only one rock cell between them and a hole just made: they start hissing.
func _find_thin_walls() -> void:
	var found := false

	for hole in _removed:
		for offset in NEIGHBOURS:
			var wall := hole + offset

			if not cells.has(wall) or CellMaterials.is_gas(cells[wall]):
				continue

			for offset_2 in NEIGHBOURS:
				var behind := wall + offset_2

				if cells.has(behind) and CellMaterials.is_gas(cells[behind]) and not gas_fizz.has(behind):
					gas_fizz[behind] = true
					found = true

	if found:
		GasField.get_for(self).watch_fizz(self)


# A chunk starts with its parent's cells: gas cells on its edge are open, those one cell in hiss.
# candidates: cells that may be gas (every cell, or a prepared chunk's gas cells).
func _check_gas_after_setup(candidates: Array) -> void:
	var opened := false

	for cell: Vector2i in candidates:
		if not cells.has(cell) or not CellMaterials.is_gas(cells[cell]):
			continue

		for offset in NEIGHBOURS:
			var neighbour: Vector2i = cell + offset

			if not cells.has(neighbour):
				_vent_pocket(get_pocket_at(cell), neighbour)
				opened = true
				break

	if opened:
		if cells.is_empty():
			queue_free()
			return

		_request_changes()

	for cell: Vector2i in candidates:
		if not cells.has(cell) or not CellMaterials.is_gas(cells[cell]):
			continue

		for offset in NEIGHBOURS:
			var wall: Vector2i = cell + offset

			if cells.has(wall) and _touches_space(wall):
				gas_fizz[cell] = true

	if not gas_fizz.is_empty():
		GasField.get_for(self).watch_fizz(self)


func _touches_space(cell: Vector2i) -> bool:
	for offset in NEIGHBOURS:
		if not cells.has(cell + offset):
			return true

	return false


# The pocket's cells go at once, and what they held vents from the hole.
func _vent_pocket(pocket: Array, hole: Vector2i) -> void:
	if pocket.is_empty():
		return

	var gas := get_pocket_gas(pocket)
	var units := get_pocket_units(pocket)
	_is_moving_cells = true # Vented here, not lost

	for cell: Vector2i in pocket:
		if cells.has(cell):
			_erase_cell(cell)

	_is_moving_cells = false

	if _lost_gas.has(hole): # The hole was a cell of this pocket
		units += _lost_gas[hole].y
		_lost_gas.erase(hole)

	if gas >= 0 and units > 0.0:
		GasField.get_for(self).vent(self, hole, gas, units)


# Gas cells destroyed outright, whose pocket wasn't vented with them (a one-cell pocket, the last
# cell of a body): what they held escapes where they were.
func _vent_lost_gas() -> void:
	if _lost_gas.is_empty():
		return

	var field := GasField.get_for(self)

	for cell in _lost_gas:
		var lost := _lost_gas[cell]

		if lost.y > 0.0:
			field.vent(self, cell, int(lost.x), lost.y)

	_lost_gas.clear()
