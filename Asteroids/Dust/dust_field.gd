class_name DustField
extends Node2D

# Fine rock dust hanging in space. On its own it's hardly there: a faint haze, lit only by the far
# sun. A beam crossing it lights it up, though (LightScatter, Laser): that's the only way to see a
# beam from the side. One per world (viewport), made on demand (get_for), drawn in world space, like
# the GasField.
#
# Two kinds:
# - Kicked-up dust (kick_up): what a cut or a blast throws off a rock (Fx.spawn_vaporize,
#   Fx.spawn_explosion). A few puffs per burst, leaving the hole back toward the cut, with the rock's
#   momentum. They swell and thin out (DISSIPATION_TIME): a laser shot's cloud hangs around long
#   enough to show the beam of the next aim.
# - Dust banks: old, thin clouds that sit in the field. Laid out from the field's seeds on a grid
#   (BANK_GRID): the same field always has the same banks. Made around the view, dropped once far
#   from it. Only where there's an AsteroidField, in its world.
# Drawing: same as the GasField's cloud (one MultiMesh of quads, the same ring disc, tinted per
# puff), so dust and gas read as the same kind of thing. Dust is dull: it's drawn much fainter than
# gas, and banks fainter still.

const GROUP: StringName = &"dust_field"
const MAX_PUFFS: int = 240 # Kicked-up puffs. The oldest go first past this
const MAX_BANK_PUFFS: int = 600 # Bank puffs drawn at once. Only those near the view are drawn (_draw_cloud): room to spare
const FLOATS_PER_INSTANCE: int = 12 # 2D transform (8) + colour (4), MultiMesh buffer layout

const DISSIPATION_TIME: float = 9.0 # s. Density × e^(-t / this): a shot's cloud is mostly gone in 20 s
const MIN_DENSITY: float = 0.03 # A puff thinner than this is gone
const KICK_CELLS_PER_PUFF: float = 4.0 # A burst makes one puff per this many vaporized cells...
const KICK_MAX_PUFFS: int = 8 # ...up to this many
const KICK_MIN_DENSITY: float = 0.35
const KICK_MAX_DENSITY: float = 0.8
const KICK_SPEED: float = 16.0 # px/s, out of the hole (and a bit less sideways), on top of the rock's velocity
const KICK_THROW: float = 26.0 # px. How far back out of the hole a puff starts, at most: the plume hangs in front of the cut
const KICK_START_RADIUS: float = 9.0
const KICK_MAX_RADIUS: float = 52.0
const KICK_GROWTH: float = 5.0 # px/s
const KICK_ALPHA: float = 0.32 # Drawn alpha per unit of density

const BANK_GRID: float = 2048.0 # px. Banks are laid out per grid square (BANKS_PER_SQUARE)
const BANKS_PER_SQUARE: float = 1.05 # Mean banks per grid square: one, sometimes two
const BANK_MIN_PUFFS: int = 7
const BANK_MAX_PUFFS: int = 16
const BANK_LENGTH: float = 380.0 # px, standard deviation along the bank's long axis
const BANK_WIDTH: float = 120.0 # px, across it
const BANK_MIN_RADIUS: float = 70.0
const BANK_MAX_RADIUS: float = 170.0
const BANK_MIN_DENSITY: float = 0.25
const BANK_MAX_DENSITY: float = 0.6
const BANK_ALPHA: float = 0.2 # Drawn alpha per unit of density: old dust, barely there
const BANK_WANDER: float = 14.0 # px. Bank puffs sway this much around their spot
const BANK_WANDER_SPEED: float = 0.05 # rad/s
const BANK_FADE_IN: float = 1.5 # s. A bank that loads in sight doesn't pop
const BANK_LOAD_MARGIN: float = 1600.0 # px around the view
const BANK_UNLOAD_MARGIN: float = 3200.0
const BANK_COLORS: Array[Color] = [Color(0.5, 0.47, 0.44), Color(0.55, 0.47, 0.4), Color(0.44, 0.46, 0.5)] # Grey, rust, cold grey

static var _fields: Dictionary[int, WeakRef] = {} # Viewport instance id -> its field


class Puff:
	var position := Vector2.ZERO
	var velocity := Vector2.ZERO
	var radius: float = KICK_START_RADIUS
	var max_radius: float = KICK_MAX_RADIUS
	var density: float = 0.0
	var color := Color.GRAY
	var age: float = 0.0
	var anchor := Vector2.ZERO # Banks: the spot it sways around
	var phase: float = 0.0 # Banks: where in its sway it starts


var puffs: Array[Puff] = [] # Kicked-up dust

var _banks: Dictionary[Vector2i, Array] = {} # Grid square -> its bank's puffs (Array[Puff], empty: no bank there)
var _bank_seed: int = 0
var _bank_field: WeakRef # The AsteroidField the banks were laid out for
var _time: float = 0.0
var _cloud: MultiMeshInstance2D
var _buffer := PackedFloat32Array()
var _is_attaching: bool = false


# The dust field of the node's world (its viewport), made if there's none yet. Same rules as
# GasField.get_for(): under the current scene in the main window, under the viewport in a sub-viewport.
static func get_for(node: Node) -> DustField:
	var viewport := node.get_viewport()
	var key := viewport.get_instance_id() if viewport != null else 0
	var known: WeakRef = _fields.get(key)
	var field := known.get_ref() as DustField if known != null else null

	if field != null and not field.is_queued_for_deletion():
		if field.is_inside_tree() or field._is_attaching:
			return field

		field.queue_free() # Lost on the way into the tree (a scene change): make a new one

	field = DustField.new()
	field.add_to_group(GROUP)
	_fields[key] = weakref(field)

	if viewport != null:
		field._is_attaching = true
		field._attach_to.call_deferred(viewport)

	return field


func _attach_to(viewport: Viewport) -> void:
	_is_attaching = false

	if get_parent() != null or not is_instance_valid(viewport) or not viewport.is_inside_tree():
		return

	var tree := viewport.get_tree()
	var parent: Node = viewport if viewport != tree.root else tree.current_scene

	if parent == null or parent.is_queued_for_deletion():
		return

	parent.add_child(self)


func _ready() -> void:
	top_level = true # World space, whatever the parent
	z_index = 3 # With the gas: over the rocks and the ships

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_colors = true
	multimesh.mesh = quad
	multimesh.instance_count = MAX_PUFFS + MAX_BANK_PUFFS
	multimesh.visible_instance_count = 0

	_cloud = MultiMeshInstance2D.new()
	_cloud.multimesh = multimesh
	_cloud.texture = GasField._make_disc_texture() # The gas's own disc: same look
	add_child(_cloud)
	_buffer.resize((MAX_PUFFS + MAX_BANK_PUFFS) * FLOATS_PER_INSTANCE)


# Dust thrown off a rock. points: where it comes from (global, the vaporized cells). out_direction:
# the way out of the hole (back toward the cut's source). velocity: the rock's, at the hole.
# cells: how much rock went, which sets how many puffs and how thick.
func kick_up(points: PackedVector2Array, color: Color, velocity: Vector2, out_direction: Vector2, cells: int) -> void:
	if points.is_empty() or cells <= 0:
		return

	var count := clampi(ceili(cells / KICK_CELLS_PER_PUFF), 1, KICK_MAX_PUFFS)
	var density := clampf(KICK_MIN_DENSITY + 0.04 * float(cells) / count, KICK_MIN_DENSITY, KICK_MAX_DENSITY)
	var out := out_direction.normalized() if out_direction.length_squared() > 0.0 else Vector2.ZERO

	for i in count:
		var puff := Puff.new()
		var spread := Vector2.from_angle(randf() * TAU)
		puff.position = points[randi() % points.size()] + out * randf_range(0.0, KICK_THROW) + spread * randf_range(0.0, 4.0)
		puff.velocity = velocity + out * randf_range(0.0, KICK_SPEED) + spread * randf_range(0.0, KICK_SPEED * 0.6)
		puff.radius = KICK_START_RADIUS * randf_range(0.8, 1.2)
		puff.max_radius = KICK_MAX_RADIUS * randf_range(0.75, 1.0)
		puff.density = density * randf_range(0.8, 1.1)
		puff.color = color.darkened(0.1)
		puffs.append(puff)

	while puffs.size() > MAX_PUFFS:
		puffs.remove_at(0)


# What this dust adds to a beam crossing it (LightScatter.sample).
func add_scatter(from: Vector2, direction: Vector2, length: float, density: PackedFloat32Array, weight: float) -> void:
	for puff in puffs:
		LightScatter.add_puff(density, from, direction, length, puff.position, puff.radius, puff.density * weight)

	for bank: Array in _banks.values():
		for puff: Puff in bank:
			LightScatter.add_puff(density, from, direction, length, puff.position, puff.radius, puff.density * _get_bank_fade(puff) * weight)


func _physics_process(delta: float) -> void:
	var fade := exp(-delta / DISSIPATION_TIME)
	var kept := 0

	for puff in puffs:
		puff.age += delta
		puff.position += puff.velocity * delta
		puff.radius = minf(puff.radius + KICK_GROWTH * delta, puff.max_radius)
		puff.density *= fade

		if puff.density >= MIN_DENSITY:
			puffs[kept] = puff
			kept += 1

	puffs.resize(kept)


func _process(delta: float) -> void:
	_time += delta
	_update_banks(delta)
	_draw_cloud()


# --- Banks


func _update_banks(delta: float) -> void:
	var field := AsteroidField.find(get_tree())

	if field == null or field.get_viewport() != get_viewport():
		_banks.clear()
		return

	var known: AsteroidField = _bank_field.get_ref() if _bank_field != null else null

	if known != field:
		_banks.clear() # A new field: new banks
		_bank_field = weakref(field)
		_bank_seed = hash(Vector3i(field.world_seed, field.run_seed, 6007))

	var view := _get_view_rect()

	if view.size == Vector2.ZERO:
		return

	var origin := field.global_position
	var wanted := view.grow(BANK_LOAD_MARGIN)
	var first := Vector2i(((wanted.position - origin) / BANK_GRID).floor())
	var last := Vector2i(((wanted.end - origin) / BANK_GRID).floor())

	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			var square := Vector2i(x, y)

			if not _banks.has(square):
				_banks[square] = _make_bank(square, origin)

	var keep := view.grow(BANK_UNLOAD_MARGIN)

	for square: Vector2i in _banks.keys():
		var rect := Rect2(origin + Vector2(square) * BANK_GRID, Vector2.ONE * BANK_GRID)

		if not keep.intersects(rect):
			_banks.erase(square)

	for bank: Array in _banks.values():
		for puff: Puff in bank:
			puff.age += delta
			var sway := _time * BANK_WANDER_SPEED + puff.phase
			puff.position = puff.anchor + Vector2(sin(sway), cos(sway * 0.8 + 1.3)) * BANK_WANDER


# One grid square's banks, from the seeds: BANKS_PER_SQUARE on average (the whole part always, the
# rest as a chance), all their puffs in one list.
func _make_bank(square: Vector2i, origin: Vector2) -> Array[Puff]:
	var puffs_here: Array[Puff] = []
	var rolls := RandomNumberGenerator.new()
	rolls.seed = hash(Vector3i(square.x, square.y, _bank_seed))
	var count := floori(BANKS_PER_SQUARE)

	if rolls.randf() < BANKS_PER_SQUARE - count:
		count += 1

	for i in count:
		_add_bank(puffs_here, square, origin, rolls)

	return puffs_here


# A long, thin streak of puffs somewhere in the square, thickest in the middle.
func _add_bank(bank: Array[Puff], square: Vector2i, origin: Vector2, rolls: RandomNumberGenerator) -> void:
	var center := origin + (Vector2(square) + Vector2(rolls.randf_range(0.15, 0.85), rolls.randf_range(0.15, 0.85))) * BANK_GRID
	var axis := Vector2.from_angle(rolls.randf() * TAU)
	var color: Color = BANK_COLORS[rolls.randi() % BANK_COLORS.size()]

	for i in rolls.randi_range(BANK_MIN_PUFFS, BANK_MAX_PUFFS):
		var along := rolls.randfn(0.0, BANK_LENGTH)
		var across := rolls.randfn(0.0, BANK_WIDTH)
		var puff := Puff.new()
		puff.anchor = center + axis * along + axis.orthogonal() * across
		puff.position = puff.anchor
		puff.radius = rolls.randf_range(BANK_MIN_RADIUS, BANK_MAX_RADIUS)
		puff.max_radius = puff.radius
		var thinning := clampf(1.0 - absf(along) / (BANK_LENGTH * 2.5), 0.3, 1.0) # Thinner toward the ends
		puff.density = rolls.randf_range(BANK_MIN_DENSITY, BANK_MAX_DENSITY) * thinning
		puff.color = color.lightened(rolls.randf_range(-0.06, 0.06))
		puff.phase = rolls.randf() * TAU
		bank.append(puff)


func _get_bank_fade(puff: Puff) -> float:
	return clampf(puff.age / BANK_FADE_IN, 0.0, 1.0)


func _get_view_rect() -> Rect2:
	var camera := get_viewport().get_camera_2d()

	if camera == null:
		return Rect2()

	var size := get_viewport().get_visible_rect().size / camera.zoom
	return Rect2(camera.get_screen_center_position() - size * 0.5, size)


# --- Drawing (see GasField._process: same buffer layout, same culling box fix)


func _draw_cloud() -> void:
	var count := 0
	var bounds := Rect2()
	var view := _get_view_rect().grow(BANK_MAX_RADIUS + BANK_WANDER) # Off-screen banks stay loaded but aren't drawn

	for bank: Array in _banks.values():
		for puff: Puff in bank:
			if count >= MAX_BANK_PUFFS:
				break

			if view.size != Vector2.ZERO and not view.has_point(puff.position):
				continue

			bounds = _write_puff(count, puff, BANK_ALPHA * _get_bank_fade(puff), bounds)
			count += 1

	for puff in puffs:
		bounds = _write_puff(count, puff, KICK_ALPHA, bounds)
		count += 1

	if count > 0:
		_cloud.multimesh.buffer = _buffer
		_cloud.multimesh.custom_aabb = AABB(Vector3(bounds.position.x, bounds.position.y, -1.0), Vector3(bounds.size.x, bounds.size.y, 2.0))

	_cloud.multimesh.visible_instance_count = count


# Returns the bounds grown to hold this puff.
func _write_puff(index: int, puff: Puff, alpha_per_density: float, bounds: Rect2) -> Rect2:
	var color := puff.color
	color.a = clampf(puff.density * alpha_per_density, 0.0, 1.0)
	GasField._write_instance(_buffer, index, puff.position, puff.radius * 2.0, color)
	var rect := Rect2(puff.position - Vector2.ONE * puff.radius, Vector2.ONE * puff.radius * 2.0)
	return rect if index == 0 else bounds.merge(rect)
