class_name LanceRound
extends Node2D

# One breaching lance, fired by a BreachingLance (its settings come from there).
# FLYING: straight on, no drag. Each frame it tests the segment it just flew, so it can't skip a
# thin rock.
# Hitting a rock, it drives in along its flight line: each cell costs its hardness out of the
# weapon's penetration_budget, and it stops on the last cell it can afford (or the last rock cell
# on its line, if it comes out the other side). The cells are pushed aside, not removed.
# ARMED: it rides on that cell (BodyAnchor) and blinks for fuse_time, then goes off:
# - a small crater around it, vaporized;
# - min_pieces to max_pieces cracks running out from it in evenly spread directions, each following
#   the weak rock (RockFracture). They cut the shell of the rock in that many big pieces;
# - a shatter zone around it (a lumpy disc, shatter_radius): it comes off the shell and breaks into
#   fragments of about shatter_piece_cells each, sized for a big ship's hold. That's how the lance
#   gets at the core of big rocks;
# - the shell pieces are pushed away from the blast (blast_speed, less for big ones). The fragments
#   only drift (shatter_speed), so they stay as a slow cloud by the rock, to be picked up.
# If its cell is cut away before the fuse ends, it falls out: a dud.
# Sound (SFX Style Guide): the hit and the blast happen on a rock away from the ship, so they're
# Outside sounds (SfxOutside: muffled, they fade with distance). The fuse is counted down by the
# cockpit panel (cpu_lance_fuse, relay ticks speeding up): not positional, and timed so its last
# tick lands on the blast whatever fuse_time is. A dud stops it, since the fuse player is a child
# of the lance. Only the player's ship carries lances, so the cockpit sound is always theirs.

enum State { FLYING, ARMED, SPENT } # SPENT: blown, out of sight, waiting for the rock's pieces (Asteroid.split_along)

const TEXEL: float = 2.0
const REFERENCE_PIECE_CELLS: float = 300.0 # A shell piece this big (or smaller) gets blast_speed. Bigger ones less
const DUST_EVERY: int = 3 # One dust puff per this many crack cells
const SHELL: int = -1 # Region of the cells outside the shatter zone
const SHATTER_EDGE_WOBBLE: float = 0.15 # The zone's edge goes in and out by this much of its radius
const SEED_TRIES: int = 6 # Candidates tried per fragment seed: the farthest from the others wins, so sizes stay even
const SEED_WEIGHT_SPREAD: float = 0.1 # Fragments grow from their seed at slightly different rates: curved borders
const HIT_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/tool_lance_hit_01.wav"),
	preload("res://Ship/Sounds/tool_lance_hit_02.wav"),
]
const BLAST_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/space_lance_blast_01.wav"),
	preload("res://Ship/Sounds/space_lance_blast_02.wav"),
	preload("res://Ship/Sounds/space_lance_blast_03.wav"),
	preload("res://Ship/Sounds/space_lance_blast_04.wav"),
]
const FUSE_STREAM: AudioStream = preload("res://Ship/Sounds/cpu_lance_fuse.wav")
const FUSE_SOUND_LENGTH: float = 1.5 # s from the file's first tick to the blast
const HIT_VOLUME_DB: float = -6.0
const BLAST_VOLUME_DB: float = 0.0 # Raised on request: the blast is the lance's payoff
const FUSE_VOLUME_DB: float = -10.0
const SPLIT_WAIT_LIMIT: float = 5.0 # s. A spent round frees itself after this even if the pieces never came (the rock went away)

var weapon: BreachingLance
var velocity: Vector2 = Vector2.ZERO
var lifetime: float = 1.0
var state: State = State.FLYING
var anchor: BodyAnchor

var _age: float = 0.0
var _fuse_left: float = 0.0
var _local_rotation: float = 0.0 # Relative to the rock, once armed
var _rng := RandomNumberGenerator.new()
var _fuse_sound: AudioStreamPlayer
var _fuse_sound_started: bool = false


func _ready() -> void:
	z_index = 2
	_rng.randomize()


func _physics_process(delta: float) -> void:
	_age += delta

	match state:
		State.FLYING:
			_fly(delta)
		State.ARMED:
			_tick_fuse(delta)

	queue_redraw()


func _fly(delta: float) -> void:
	var from := global_position
	var to := from + velocity * delta
	var hits := Asteroid.find_hits_on_ray(get_tree(), from, to, 1)

	if hits.is_empty():
		global_position = to

		if _age > lifetime:
			queue_free()

		return

	_embed(hits[0]["asteroid"], from + velocity.normalized() * hits[0]["distance"])


func _embed(rock: Asteroid, entry: Vector2) -> void:
	var direction := velocity.normalized()
	var budget := weapon.penetration_budget if is_instance_valid(weapon) else 40.0
	var depth := weapon.max_depth if is_instance_valid(weapon) else 200.0
	var stop_cell := rock.get_cell_near(entry)

	for hit in rock.get_cells_on_ray(entry, entry + direction * depth):
		var cell: Vector2i = hit["cell"]
		var hardness := rock.get_hardness(cell)

		if hardness > budget:
			break

		budget -= hardness
		stop_cell = cell

	if not rock.cells.has(stop_cell):
		queue_free()
		return

	anchor = BodyAnchor.on_body(rock, rock.get_cell_global_position(stop_cell))
	_local_rotation = direction.angle() - rock.global_rotation
	_fuse_left = weapon.fuse_time if is_instance_valid(weapon) else 1.5
	state = State.ARMED
	global_position = anchor.get_global_position()
	Fx.spawn_vaporize(PackedVector2Array([entry]), -direction, rock.get_cell_color(stop_cell), rock.get_velocity_at(entry))
	SfxOutside.play_at(get_parent(), entry, HIT_STREAMS, HIT_VOLUME_DB)
	_fuse_sound = AudioStreamPlayer.new()
	_fuse_sound.stream = FUSE_STREAM
	_fuse_sound.bus = &"SFX"
	_fuse_sound.volume_db = FUSE_VOLUME_DB
	add_child(_fuse_sound)


func _tick_fuse(delta: float) -> void:
	if not anchor.resolve(get_tree()):
		queue_free() # Its cell was cut away: it fell out, a dud
		return

	global_position = anchor.get_global_position()
	rotation = anchor.body.global_rotation + _local_rotation
	_fuse_left -= delta
	_update_fuse_sound()

	if _fuse_left <= 0.0:
		_detonate(anchor.get_asteroid(), anchor.cell)


# Starts the ticking when FUSE_SOUND_LENGTH is left (later than the hit if the fuse is longer),
# or partway into the file if the fuse is shorter, so it always ends on the blast.
func _update_fuse_sound() -> void:
	if _fuse_sound_started or _fuse_left > FUSE_SOUND_LENGTH:
		return

	_fuse_sound_started = true
	_fuse_sound.play(maxf(FUSE_SOUND_LENGTH - _fuse_left, 0.0))


# The blast shows and sounds now. The pieces part now for a small rock, a few frames later for a big
# one (Asteroid.split_along): the round waits for them out of sight, then pushes them and goes.
func _detonate(rock: Asteroid, center: Vector2i) -> void:
	if rock == null or not rock.cells.has(center):
		queue_free()
		return

	var blast_at := rock.get_cell_global_position(center)
	var crater := rock.grow_part(center, weapon.crater_cells, true)
	var cut: Array[Vector2i] = crater.duplicate()
	var dust := RockFracture.get_points(rock, crater)
	var piece_count := _rng.randi_range(weapon.min_pieces, weapon.max_pieces)
	var start_angle := _rng.randf() * TAU

	for i in piece_count:
		var angle := start_angle + TAU * i / piece_count + _rng.randf_range(-0.3, 0.3)
		var crack := RockFracture.trace(rock, center, Vector2.from_angle(angle), _rng, 3.0, 0.25)

		for j in range(0, crack.size(), DUST_EVERY):
			if rock.cells.has(crack[j]):
				dust.append(rock.get_cell_global_position(crack[j]))

		cut.append_array(crack)

	var zone := _get_shatter_zone(rock, center, weapon.shatter_radius / rock.cell_size)
	var shatter_cuts := _get_shatter_cuts(rock, zone)

	for j in range(0, shatter_cuts.size(), DUST_EVERY):
		dust.append(rock.get_cell_global_position(shatter_cuts[j]))

	cut.append_array(shatter_cuts)

	var dust_color := rock.get_cell_color(center)
	var old_center := rock.get_global_center()
	var old_velocity := rock.linear_velocity
	var out_of_rock := (blast_at - old_center).normalized() if blast_at != old_center else Vector2.RIGHT

	Fx.spawn_explosion(blast_at, out_of_rock, dust_color, old_velocity)
	SfxOutside.play_at(get_parent(), blast_at, BLAST_STREAMS, BLAST_VOLUME_DB)
	Fx.spawn_vaporize(dust, out_of_rock, dust_color, old_velocity)
	Fx.shake(weapon.blast_shake)

	state = State.SPENT
	hide()
	get_tree().create_timer(SPLIT_WAIT_LIMIT).timeout.connect(queue_free)
	rock.split_along(cut, _push_pieces.bind(rock, rock.to_local(blast_at), zone))


# Shell pieces fly off the blast, fragments of the shatter zone drift off slower. Then the round is done.
func _push_pieces(new_pieces: Array[Asteroid], old_center: Vector2, old_velocity: Vector2, old_spin: float, rock: Asteroid, blast_local: Vector2, zone: Dictionary[Vector2i, int]) -> void:
	queue_free()

	if not is_instance_valid(weapon):
		return

	var pieces: Array[Asteroid] = new_pieces.duplicate()
	var blast_at := old_center

	if is_instance_valid(rock):
		blast_at = rock.to_global(blast_local)

		if not rock.cells.is_empty():
			pieces.append(rock)

	for piece in pieces:
		if piece.freeze:
			continue

		var piece_center := piece.get_global_center()
		var offset := piece_center - old_center
		var carried := old_velocity + Vector2(-old_spin * offset.y, old_spin * offset.x)
		var away := (piece_center - blast_at).normalized()
		var speed := 0.0

		if _is_fragment(piece, zone):
			speed = weapon.shatter_speed * _rng.randf_range(0.5, 1.0)
		else:
			speed = weapon.blast_speed * clampf(sqrt(REFERENCE_PIECE_CELLS / maxf(piece.cells.size(), 1.0)), 0.3, 1.0)

		piece.linear_velocity = carried + away * speed
		piece.angular_velocity = old_spin + _rng.randf_range(-0.3, 0.3)


# Cells of the rock inside a lumpy disc around center (radius in cells). The edge goes in and out
# with the angle, so the hole left in the shell isn't a clean circle.
# Every cell starts in the SHELL region: _get_shatter_cuts() gives them their fragment.
func _get_shatter_zone(rock: Asteroid, center: Vector2i, radius: float) -> Dictionary[Vector2i, int]:
	var zone: Dictionary[Vector2i, int] = {}
	var phase_a := _rng.randf() * TAU
	var phase_b := _rng.randf() * TAU

	for cell in rock.get_cells_near(center, radius * (1.0 + SHATTER_EDGE_WOBBLE)):
		var offset := Vector2(cell - center)
		var angle := offset.angle()
		var wobble := 0.6 * sin(3.0 * angle + phase_a) + 0.4 * sin(5.0 * angle + phase_b)

		if offset.length() <= radius * (1.0 + SHATTER_EDGE_WOBBLE * wobble):
			zone[cell] = SHELL

	return zone


# Splits the zone in fragments of about shatter_piece_cells each and returns the cells to remove.
# Each zone cell goes to its nearest seed (weighted a little per seed, so borders curve). Where two
# neighbouring cells sit in different regions (two fragments, or a fragment and the shell), the one
# with the higher region is cut. So borders are one cell thick, and no fragment stays stuck to
# another or to the shell (cells only hold by their sides).
# Fills in each zone cell's fragment index.
func _get_shatter_cuts(rock: Asteroid, zone: Dictionary[Vector2i, int]) -> Array[Vector2i]:
	var cuts: Array[Vector2i] = []

	if zone.is_empty():
		return cuts

	var fragment_count := maxi(roundi(float(zone.size()) / maxf(weapon.shatter_piece_cells, 1.0)), 1)
	var seeds := _pick_seeds(zone.keys(), fragment_count)
	var weights: Array[float] = []

	for i in seeds.size():
		weights.append(_rng.randf_range(1.0 - SEED_WEIGHT_SPREAD, 1.0 + SEED_WEIGHT_SPREAD))

	for cell in zone:
		zone[cell] = _get_nearest_seed(cell, seeds, weights)

	for cell in zone:
		var region := zone[cell]

		for offset in Asteroid.NEIGHBOURS:
			var neighbour := cell + offset

			if not rock.cells.has(neighbour):
				continue

			var other: int = zone.get(neighbour, SHELL)

			if other < region:
				cuts.append(cell)
				break

	return cuts


# count cells among candidates, spread out: each new seed is the best of a few random tries, the one
# farthest from the seeds already picked.
func _pick_seeds(candidates: Array, count: int) -> Array[Vector2i]:
	var seeds: Array[Vector2i] = [candidates[_rng.randi_range(0, candidates.size() - 1)]]

	while seeds.size() < count:
		var best: Vector2i = seeds[0]
		var best_gap := -1.0

		for i in SEED_TRIES:
			var candidate: Vector2i = candidates[_rng.randi_range(0, candidates.size() - 1)]
			var gap := INF

			for seed_cell in seeds:
				gap = minf(gap, Vector2(candidate - seed_cell).length_squared())

			if gap > best_gap:
				best_gap = gap
				best = candidate

		seeds.append(best)

	return seeds


func _get_nearest_seed(cell: Vector2i, seeds: Array[Vector2i], weights: Array[float]) -> int:
	var nearest := 0
	var best_distance := INF

	for i in seeds.size():
		var distance := Vector2(cell - seeds[i]).length() * weights[i]

		if distance < best_distance:
			best_distance = distance
			nearest = i

	return nearest


# Pieces are either all zone cells or all shell cells (the cuts keep them apart), and they keep
# their parent's cell coordinates: one cell tells.
func _is_fragment(piece: Asteroid, zone: Dictionary[Vector2i, int]) -> bool:
	for cell in piece.cells:
		return zone.has(cell)

	return false


# A steel shaft with a red light, blinking faster as the fuse runs out.
func _draw() -> void:
	var shaft := Rect2(-TEXEL * 6.0, -TEXEL * 0.75, TEXEL * 7.0, TEXEL * 1.5)
	draw_rect(shaft.grow(TEXEL * 0.5), Color(0.06, 0.055, 0.07))
	draw_rect(shaft, Color(0.84, 0.82, 0.77))
	draw_colored_polygon(PackedVector2Array([Vector2(TEXEL * 3.0, 0.0), Vector2(TEXEL, -TEXEL), Vector2(TEXEL, TEXEL)]), Color(0.66, 0.63, 0.59))

	if state != State.ARMED:
		return

	var fuse := weapon.fuse_time if is_instance_valid(weapon) else 1.5
	var rate := lerpf(12.0, 3.0, _fuse_left / fuse) # Blinks per second
	var is_on := fmod(_age * rate, 1.0) < 0.5
	var tail := Vector2(-TEXEL * 6.0, 0.0)
	draw_rect(Rect2(tail - Vector2(TEXEL, TEXEL), Vector2(TEXEL * 2.0, TEXEL * 2.0)), Color(0.06, 0.055, 0.07))
	draw_rect(Rect2(tail - Vector2(TEXEL, TEXEL) * 0.5, Vector2(TEXEL, TEXEL)), Color(1.0, 0.2, 0.12) if is_on else Color(0.35, 0.08, 0.06))

	if is_on:
		draw_circle(tail, TEXEL * 4.0, Color(1.0, 0.2, 0.12, 0.25))
