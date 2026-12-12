class_name Drill
extends HardpointWeapon

# Drill head on an articulated arm (see RobotArm for how the arm moves).
# The fire button turns it on or off.
# While on, the arm looks for the nearest reachable surface of an asteroid bigger than target_min_cells,
# in reach or nearly: it swings toward it and reaches out until the bit touches it.
# Each bite takes bite_time of contact, times the touched cell's hardness. Then a chunk around the
# touched cell (min_chunk_cells..max_chunk_cells, grown along soft rock) breaks off and drifts away
# sideways, on the side away from the ship. The drill never breaks off single cells.
# Wrecks: their cells count wreck_hardness_scale of their hardness. Hull plating is thin sheet,
# not solid stone: at full hardness a bite took 2.5 s.
# Among the spots in reach, the arm prefers seen ore, gems and salvage, then rock with such a cell
# further along the aim line but still within the arm's reach (buried_value_bonus: digging straight
# in gets to it), then the rock right next to them (near_value_bonus): it digs out what's worth
# something instead of the nearest bare rock. Ore past the reach along the line doesn't count: the
# bit could never get there from this spot. It only knows what the player sees: buried ore looks
# like rock to it too, but ore a scanner showed (revealed, or the basic scanner's heat map,
# Asteroid.heat_cells) and a glowing ruby (Asteroid.glowing_gems) show, so they count. Ice counts
# for less (ice_worth). Only the first rock along each aim line counts: ore on a rock behind
# another can't be touched from there.
# Gems count like ore: the drill goes for them and digs into them. Its bites pull gem cells in
# (gem_pull, Asteroid.grow_part) instead of growing around the hard stone, so a stone comes out
# whole when it fits in a bite. A bigger one can still split: that's the player's risk to take.
# Only spots the bit can touch get that preference. A spot just past the reach (search_margin)
# scores out_of_reach_penalty px worse and gets no value bonus: with nothing worth anything in
# reach, the arm drills the rock it can touch instead of stretching toward ore it can't.
# Chunks the drill broke off (DRILLED_CHUNK_META, for good, not just while fresh) come last: they
# score drilled_chunk_penalty px worse, so the arm only goes for one when nothing else is in reach.
# Otherwise it chased the pieces it had just cut instead of working the rock.
# The bit never cuts debris (bodies under target_min_cells) or a chunk it broke off less than
# fresh_chunk_time ago. It still stops against them. Cutting them shredded them into single cells
# that flew back into the arm and the doors and shoved the ship off the rock: a fresh chunk keeps
# the cut progress of its cells, so the next bites came at once.
# Progress is stored on the cell (Asteroid.add_damage), so losing contact doesn't reset it:
# the cell remembers its damage for Asteroid.damage_memory_time.
# The bit doesn't push the asteroid: it only stops the arm from reaching through it (limit_tip).
# Chunks don't push it either: a chunk ignores the rock it came from for separation_time, so its
# jagged edge can't snag on the hole as it drifts out. A bite never takes the whole rock.
# Other pilots' ships (NpcPilot) carry real drills too: is_npc_tool. Then `ship` is the NPC's hull,
# a wreck body; nobody's key runs it (the pilot sets is_running), the drill never targets or stops
# against its own hull, and the arm has no hitbox (the hull's shapes are rebuilt as it loses cells).
# Smoke and debris dust are rock-coloured, never ore-coloured: ore-coloured specks would look like
# ore cells flying off. The one exception is a tell: anywhere on a rock that holds a tanzanite
# (OreTraits.has_dust_tell), they're tinged with the gem's colour.

@export_group("Targeting")
@export var target_min_cells: int = 16 # "Over 15 cells". Smaller chunks are debris, not targets
@export var search_margin: float = 40.0 # Also targets asteroids this far beyond the arm's reach
@export var retarget_interval: float = 0.25
@export var nearby_margin: float = 120.0 # px past the search length. Rocks within get the bit's ray each frame; refreshed every retarget_interval
@export var scan_directions: int = 120 # Aim directions tested around the shoulder (120 = every 3°, under a cell apart at full reach: 72 skipped thin veins)
@export var turn_cost: float = 8.0 # px of extra distance per radian of turning, when comparing spots
@export var value_bonus: float = 150.0 # px off a spot's score when the bit would land on seen ore, a gem or salvage
@export var buried_value_bonus: float = 120.0 # px off when such a cell lies further along the aim line, within reach
@export var near_value_bonus: float = 100.0 # px off when such a cell is near (less the farther it is)
@export var near_value_cells: int = 4 # How far "near" goes, in cells
@export var ice_worth: float = 0.4 # Water ice counts this much of real ore
@export var gem_pull: float = 50.0 # A bite's growth weight for gem cells (soft rock: 1, tough: 1/9): bites take gems with them
@export var drilled_chunk_penalty: float = 1000.0 # px added to a spot on a chunk the drill broke off: more than any reach, so it's a last resort
@export var out_of_reach_penalty: float = 500.0 # px added to a spot past the arm's reach: more than any value bonus, less than drilled_chunk_penalty

@export_group("Bite")
@export var bite_time: float = 0.5 # Contact time needed to break a chunk off a soft-rock cell. Times the hardness
@export var contact_tolerance: float = 2.0 # px between the tip and a cell that still counts as contact
@export var min_chunk_cells: int = 6 # Was 2 (x3)
@export var max_chunk_cells: int = 24 # Was 8 (x3)
@export var wreck_hardness_scale: float = 0.4 # Hull plating (5) bites in 1 s, salvage (2-4) in 0.4-0.8 s

@export_group("Debris")
@export var eject_speed: float = 40.0 # px/s, relative to the drilled asteroid
@export var eject_min_angle_degrees: float = 55.0 # Off the surface's outward direction, to the side away from the ship (was 30: chunks slid back into the arm)
@export var eject_max_angle_degrees: float = 80.0 # Keep under 90: debris then always moves away from the rock (was 60)
@export var separation_time: float = 1.5 # s the chunk and its rock don't collide at least, so the chunk clears the hole. Longer if it's still inside the rock
@export var fresh_chunk_time: float = 3.0 # s a chunk the bit broke off can't be cut, so it drifts clear first


@export_group("Visuals")
@export var frames_per_second: float = 16.0

const DRILLED_CHUNK_META: StringName = &"drilled_chunk" # On a chunk the drill broke off

var is_running: bool = false
var target: Asteroid
var is_npc_tool: bool = false # Set before add_child: on another pilot's ship (see the header)

var _target_angle: float = 0.0 # Where the arm aims to reach the target, from the last scan
var _retarget_timer: float = 0.0
var _nearby: Array[Asteroid] = [] # Rocks the bit's ray is cast against. The whole field would cost too much each frame
var _nearby_timer: float = 0.0
var _work_color: Color = Color.GRAY # Colour of the cell being cut, for the smoke
var _animation_time: float = 0.0
var _fresh_chunks: Dictionary[Asteroid, float] = {} # Chunk the bit broke off -> s left before it may be cut

@onready var arm: RobotArm = $Arm
@onready var head_sprite: Sprite2D = $Arm/Head/Sprite
@onready var sparks: CPUParticles2D = $Sparks
@onready var smoke: CPUParticles2D = $Smoke


func _init() -> void:
	toughness = 2.0 # Heavy industrial arm: sturdier than a standard part


func _ready() -> void:
	if is_npc_tool:
		arm.has_hitbox = false
		arm.avoid_hull = false

	arm.setup(ship)


func _process(delta: float) -> void:
	if not is_npc_tool and Input.is_action_just_pressed(fire_action):
		is_running = not is_running

	_animate(delta)


func _physics_process(delta: float) -> void:
	var performance := get_performance() # Damaged: the arm moves and the bit cuts slower
	_age_fresh_chunks(delta)

	arm.speed_scale = performance

	# Off and folded: nothing to aim at or touch. Skips the ray and the pose search, the costly parts.
	# (A rock drifting onto the folded bit no longer pushes it back: the arm's hitboxes still collide.)
	if not is_running and arm.is_at_rest():
		target = null
		_update_effects(false, Vector2.ZERO, Vector2.ZERO)
		return

	arm.refresh_hull()

	if is_running:
		_update_target(delta)
	else:
		target = null

	if is_instance_valid(target):
		arm.move(delta, _target_angle, arm.max_reach)
	else:
		arm.move_home(delta)

	_refresh_nearby(delta)
	var forward := arm.get_direction()
	var ray_end := global_position + forward * arm.max_reach
	var hits := Asteroid.find_hits_on_ray_among(_nearby, global_position, ray_end, 1)
	var contact_distance := INF

	if not hits.is_empty():
		contact_distance = hits[0]["distance"]

	# Never past the first cell on the aim line: if an asteroid comes closer, the arm is pushed back.
	arm.limit_tip(contact_distance)

	var is_touching := contact_distance <= arm.tip_distance + contact_tolerance
	var is_working := is_touching and is_running and performance > 0.0
	var contact_point := global_position + forward * contact_distance
	_update_effects(is_working, contact_point, forward)

	if not is_working:
		return

	var cut_rock: Asteroid = hits[0]["asteroid"]

	if last_cuts.size() != 1 or last_cuts[0] != cut_rock:
		var cut_rocks: Array[Asteroid] = [cut_rock]
		note_cut(cut_rocks)
	else:
		last_cut_msec = Time.get_ticks_msec()

	_work(delta * performance, hits[0])


func get_hit_distance(global_point: Vector2) -> float:
	return arm.get_hit_distance(global_point)


func get_damage_points() -> PackedVector2Array:
	return arm.get_damage_points()


# --- Targeting


func _refresh_nearby(delta: float) -> void:
	_nearby_timer -= delta

	if _nearby_timer > 0.0:
		return

	_nearby_timer = retarget_interval
	_nearby = Asteroid.find_near(get_tree(), global_position, arm.max_reach + search_margin + nearby_margin)

	if is_npc_tool:
		_nearby.erase(ship as Asteroid) # An NPC's own hull is an Asteroid body: never the bit's


func _update_target(delta: float) -> void:
	_retarget_timer -= delta

	if _retarget_timer > 0.0 and is_instance_valid(target):
		return

	_retarget_timer = retarget_interval
	target = null

	var search_length := arm.max_reach + search_margin
	var candidates: Array[Asteroid] = []

	for asteroid in Asteroid.find_near(get_tree(), global_position, search_length):
		if asteroid == ship or not _can_cut(asteroid): # Fresh chunks too: chasing one, the arm shoved it back into its rock
			continue

		if is_npc_tool and NpcPilot.of(asteroid) != null:
			continue # A pilot's drill leaves crewed ships alone

		if global_position.distance_to(asteroid.get_closest_point(global_position)) <= search_length:
			candidates.append(asteroid)

	if candidates.is_empty():
		return

	var found := arm.find_reachable(candidates, search_length, scan_directions, turn_cost, _get_value_bonus, out_of_reach_penalty)

	if not found.is_empty():
		target = found["asteroid"]
		_target_angle = found["angle"]


# px off a spot's score: the bit lands on a cell worth something, digs toward one within reach, or
# lands next to one. Negative on a chunk the drill broke off (see the header).
func _get_value_bonus(asteroid: Asteroid, cell: Vector2i, ray_start: Vector2, reach_end: Vector2) -> float:
	var penalty := drilled_chunk_penalty if asteroid.has_meta(DRILLED_CHUNK_META) else 0.0
	var bonus := _get_worth_bonus(asteroid, cell)

	if bonus < value_bonus:
		bonus = maxf(bonus, _get_line_bonus(asteroid, ray_start, reach_end))

	return bonus - penalty


# The best cell along the aim line, up to the arm's reach (reach_end): the bit digs straight in there.
func _get_line_bonus(asteroid: Asteroid, ray_start: Vector2, reach_end: Vector2) -> float:
	var best := 0.0

	for hit in asteroid.get_cells_on_ray(ray_start, reach_end):
		best = maxf(best, _get_cell_worth(asteroid, hit["cell"]))

		if best >= 1.0:
			break

	return buried_value_bonus * best


func _get_worth_bonus(asteroid: Asteroid, cell: Vector2i) -> float:
	var own := _get_cell_worth(asteroid, cell)

	if own > 0.0:
		return value_bonus * own

	var best := 0.0

	for x in range(-near_value_cells, near_value_cells + 1):
		for y in range(-near_value_cells, near_value_cells + 1):
			var other := cell + Vector2i(x, y)

			if other == cell or not asteroid.cells.has(other):
				continue

			var worth := _get_cell_worth(asteroid, other)

			if worth <= 0.0:
				continue

			var steps := maxi(absi(x), absi(y))
			var closeness := 1.0 - float(steps - 1) / near_value_cells
			best = maxf(best, worth * closeness)

	return near_value_bonus * best


# 0 for rock (or ore the player can't see), ice_worth for ice, 1 for seen ore, gems (glowing ones
# too), ore on a scanner's heat map and salvage.
func _get_cell_worth(asteroid: Asteroid, cell: Vector2i) -> float:
	if asteroid.glowing_gems.has(cell) or asteroid.heat_cells.has(cell):
		return 1.0

	var display_id := asteroid.get_display_id(cell)

	if display_id == CellMaterials.Id.WATER_ICE:
		return ice_worth

	var cell_material := CellMaterials.get_material(display_id)
	return 1.0 if cell_material.is_ore or cell_material.is_gem else 0.0


# --- Cutting


# Damage goes to the touched cell. If the asteroid spins, the bit moves on to other cells,
# and each one keeps what it already took.
func _work(delta: float, hit: Dictionary) -> void:
	var asteroid: Asteroid = hit["asteroid"]
	var cell: Vector2i = hit["cell"]
	_work_color = _get_dust_color(asteroid, cell)

	if not _can_cut(asteroid):
		return

	var hardness := asteroid.get_hardness(cell)

	if asteroid.salvage != null:
		hardness *= wreck_hardness_scale

	if asteroid.add_damage(cell, delta / (bite_time * hardness)):
		_bite(hit)


# Debris and fresh chunks only stop the bit (see the header).
func _can_cut(asteroid: Asteroid) -> bool:
	return asteroid.cells.size() >= target_min_cells and not _fresh_chunks.has(asteroid)


func _age_fresh_chunks(delta: float) -> void:
	if _fresh_chunks.is_empty():
		return

	# Rebuilt rather than erased in place: a freed chunk fails the typed dictionary's key check, so
	# it can be neither read nor erased, only left out
	var kept: Dictionary[Asteroid, float] = {}

	for chunk in _fresh_chunks.keys():
		if not is_instance_valid(chunk):
			continue

		var left: float = _fresh_chunks[chunk] - delta

		if left > 0.0:
			kept[chunk] = left

	_fresh_chunks = kept


func _bite(hit: Dictionary) -> void:
	var asteroid: Asteroid = hit["asteroid"]
	var cell: Vector2i = hit["cell"]
	# At most half the rock: taking all of it would throw the whole rock at eject_speed
	# (A crumb of 1-3 cells still loses at least one)
	var size := maxi(mini(randi_range(min_chunk_cells, max_chunk_cells), asteroid.cells.size() / 2), 1)
	var part := asteroid.grow_part(cell, size, true, gem_pull)

	if part.is_empty():
		return
	var contact := asteroid.get_cell_global_position(cell)
	var outward := asteroid.get_outward_direction(part)
	var part_velocity := asteroid.get_velocity_at(asteroid.get_part_global_center(part))
	var velocity := part_velocity + _get_eject_direction(outward, contact) * eject_speed

	Fx.spawn_vaporize(PackedVector2Array([contact]), get_forward(), _get_dust_color(asteroid, cell), asteroid.get_velocity_at(contact))
	var chunk := asteroid.detach_cells(part, velocity, true)

	if chunk != null:
		_nearby.append(chunk) # Right at the bit: the ray must see it before the next refresh
		_fresh_chunks[chunk] = fresh_chunk_time
		chunk.set_meta(DRILLED_CHUNK_META, true)
		# One exception is enough: Godot skips the pair if either body lists the other.
		# It stays until the chunk is clear of the rock, not just for separation_time (see Asteroid).
		chunk.add_collision_exception_with(asteroid)
		chunk.restore_collision_when_clear(asteroid, separation_time)


# The cell's rock colour. Ore (seen or not) gives the tough rock's colour, like buried ore looks.
# Tinged with the colour of a dust-tell gem the rock holds, wherever the bite.
func _get_dust_color(asteroid: Asteroid, cell: Vector2i) -> Color:
	var display_id := asteroid.get_display_id(cell)

	if CellMaterials.is_ore(display_id):
		display_id = CellMaterials.HIDDEN_ORE_LOOK

	var color := CellMaterials.get_material(display_id).color
	var tell_gem := asteroid.get_dust_tell_gem()

	if tell_gem >= 0:
		color = color.lerp(CellMaterials.get_material(tell_gem).color, OreTraits.DUST_TINT)

	return color


# Out of the rock, tilted to one side so the debris also clears the bit's line
# (the outward direction at the cut usually points straight back at the drill). The side away from
# the ship's centre: toward it, the chunk slid along the bow into the doors and the arm.
func _get_eject_direction(outward: Vector2, contact: Vector2) -> Vector2:
	var angle := deg_to_rad(randf_range(eject_min_angle_degrees, eject_max_angle_degrees))
	var away_from_ship := contact - ship.global_position

	if outward.rotated(-angle).dot(away_from_ship) > outward.rotated(angle).dot(away_from_ship):
		angle = -angle

	return outward.rotated(angle)


# --- Visuals


# Emitters use world coordinates (local_coords off): particles stay where they were emitted.
# Sparks spray back along the arm, smoke takes the asteroid's colour.
func _update_effects(is_working: bool, contact_point: Vector2, forward: Vector2) -> void:
	# Only on change: setting these every frame isn't free
	if sparks.emitting != is_working:
		sparks.emitting = is_working
		smoke.emitting = is_working

	if not is_working:
		return

	sparks.global_position = contact_point
	sparks.global_rotation = forward.angle() + PI
	smoke.global_position = contact_point
	var smoke_color := _work_color.lightened(0.2)

	if smoke.color != smoke_color:
		smoke.color = smoke_color


func _animate(delta: float) -> void:
	if not is_running:
		head_sprite.frame = 0
		return

	_animation_time += delta
	head_sprite.frame = int(_animation_time * frames_per_second) % head_sprite.hframes
