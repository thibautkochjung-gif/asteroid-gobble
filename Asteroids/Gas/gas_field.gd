class_name GasField
extends Node2D

# Gas loose in space, and the hiss of pockets close to the surface. One per scene, made on demand
# (get_for) as a child of the current scene, drawn in world space.
#
# An opened pocket (Asteroid._vent_pocket) becomes a vent: it rides on its rock at the hole and blows
# what the pocket held out over vent time (longer for a big pocket), as puffs. A puff leaves the hole
# with the rock's velocity there plus a push outward, drifts on, swells and thins out: its units
# fade away over time (DISSIPATION_TIME), so a cloud left alone is gone in half a minute or so.
# A ship venting a gas bladder (GasBladderRoom.vent_out) is a vent too, riding on the ship: faster
# and shorter, so the gas clears the hull.
# A vent or a puff that starts inside a ship's hold (a chunk popped in the hangar) goes straight into
# that hold's gas (HangarGas.add_gas): the doors are around it.
# The hangar takes puffs in through its open doors (take_in_hold). Doors shut, nothing gets in.
# Toxic gas (CellMaterial.is_toxic): a ship whose hull sits in a puff of it that still holds some
# gas loses TOXIC_HULL_SHARE of its hull per second (ShipDamage.corrode), and the cockpit says why.
# Hiss: the pockets an Asteroid lists in gas_fizz send out a wisp now and then. Only for the look:
# a hiss carries no gas.
# Drawing: every puff is one quad of a MultiMesh (a soft disc texture made in code, tinted per puff),
# so the whole cloud is one draw call. Drawing each puff with draw_circle cost a draw call and ~60
# triangles per ring, three rings a puff: a few hundred puffs brought the game down to 20 fps
# (_tools/gas_perf_check.tscn measures it). Toxic specks are a second MultiMesh.

const GROUP: StringName = &"gas_field"
const SPAWN_INTERVAL: float = 0.25 # s between two puffs of a vent. Fewer, bigger puffs: cheaper to draw and to move
const MIN_VENT_TIME: float = 6.0 # s. A small pocket empties this fast...
const MAX_VENT_TIME: float = 15.0 # ...a big one this slowly
const VENT_TIME_PER_UNIT: float = 0.2
const VENT_SPEED: float = 24.0 # px/s outward, relative to the rock
const VENT_SPREAD: float = 0.6 # rad, either side of the outward direction
const SHIP_VENT_TIME: float = 3.0 # s a bladder takes to empty, whatever it held
const SHIP_VENT_SPEED: float = 75.0 # px/s outward, relative to the ship: the gas must get clear of the hull
const SHIP_VENT_SPREAD: float = 0.25
const PUFF_START_RADIUS: float = 8.0
const PUFF_GROWTH: float = 5.0 # px/s
const PUFF_MAX_RADIUS: float = 44.0
const DISSIPATION_TIME: float = 11.0 # s. Units × e^(-t / this): about 7 % left after 30 s
const MIN_UNITS: float = 0.02 # A puff thinner than this is gone (barely visible by then)
const MAX_PUFFS: int = 400 # The oldest go first past this. Also the MultiMesh's size
const ABSORB_RATE: float = 4.0 # Share of a puff per second an open hold takes in, once the puff is inside
const TOXIC_MIN_UNITS: float = 0.015 # A toxic puff thinner than this doesn't hurt any more
const TOXIC_HULL_SHARE: float = 0.01 # Of the max hull, per second
const SHIP_REACH: float = 34.0 # px. Rough radius of a hull, for the toxic check
const HISS_INTERVAL: float = 0.35 # s between two wisps of a hissing rock
const HISS_LIFE: float = 1.3
const HISS_SPEED: float = 14.0
const DISC_SIZE: int = 64 # px, the puff texture
const DISC_RINGS: Array[Vector2] = [Vector2(0.3, 1.0), Vector2(0.62, 0.63), Vector2(1.0, 0.29)] # (radius share, alpha): the old three-ring look, flattened into one texture
const FLOATS_PER_INSTANCE: int = 12 # 2D transform (8) + colour (4), MultiMesh buffer layout
const SPECK_CHANCE: float = 0.25 # Per toxic puff, per frame

static var _fields: Dictionary[int, WeakRef] = {} # Viewport instance id -> its field (the hub's module demos run in their own)


class Puff:
	var position := Vector2.ZERO
	var velocity := Vector2.ZERO
	var radius: float = PUFF_START_RADIUS
	var units: float = 0.0
	var gas: int = 0
	var age: float = 0.0
	var is_hiss: bool = false # A wisp of a hissing pocket: no gas in it, only for the look


class Vent:
	var rock: WeakRef # What it rides on: an Asteroid, or a ship venting its bladders
	var local_point := Vector2.ZERO
	var local_direction := Vector2.RIGHT
	var gas: int = 0
	var units_left: float = 0.0
	var rate: float = 1.0 # Units per second
	var timer: float = 0.0
	var last_position := Vector2.ZERO
	var last_velocity := Vector2.ZERO
	var last_direction := Vector2.RIGHT
	var speed: float = VENT_SPEED
	var spread: float = VENT_SPREAD


var puffs: Array[Puff] = []

var _vents: Array[Vent] = []
var _hissing: Dictionary[int, WeakRef] = {} # Instance id -> rock with gas_fizz
var _hiss_timer: float = 0.0
var _cloud: MultiMeshInstance2D
var _specks: MultiMeshInstance2D
var _cloud_buffer := PackedFloat32Array()
var _speck_buffer := PackedFloat32Array()
var _colors: Dictionary[int, Color] = {} # Gas id -> gas_color, so drawing doesn't look up materials
var _toxic: Dictionary[int, bool] = {}
var _is_attaching: bool = false # Made, waiting for _attach_to() to put it in the tree


# The gas field of the node's world (its viewport), made if there's none yet. In the main window it
# goes under the current scene, so it goes with it; in a sub-viewport, under the viewport.
# The field joins its parent a moment later (_attach_to, deferred). If that parent is gone by then (a
# scene change in the same frame, or no current scene at all mid-change), the field is lost: never in
# the tree, so it never moves or draws its gas. A lost field is dropped here and a new one made,
# instead of being handed out forever.
static func get_for(node: Node) -> GasField:
	var viewport := node.get_viewport()
	var key := viewport.get_instance_id() if viewport != null else 0
	var known: WeakRef = _fields.get(key)
	var field := known.get_ref() as GasField if known != null else null

	if field != null and not field.is_queued_for_deletion():
		if field.is_inside_tree() or field._is_attaching:
			return field

		push_warning("GasField: the field never made it into the scene, making a new one")
		field.queue_free()

	field = GasField.new()
	field.add_to_group(GROUP)
	_fields[key] = weakref(field)

	if viewport != null:
		field._is_attaching = true
		field._attach_to.call_deferred(viewport)

	return field


# Joins the viewport's world: under the viewport if it's a sub-viewport, under the current scene in
# the main window. The parent is picked now, not when the field was made: it may have changed since.
func _attach_to(viewport: Viewport) -> void:
	_is_attaching = false

	if get_parent() != null or not is_instance_valid(viewport) or not viewport.is_inside_tree():
		return

	var tree := viewport.get_tree()
	var parent: Node = viewport if viewport != tree.root else tree.current_scene

	if parent == null or parent.is_queued_for_deletion():
		return # Lost: the next get_for() makes a new field

	parent.add_child(self)


func _ready() -> void:
	top_level = true # World space, whatever the parent
	z_index = 3 # Over the rocks and the ships: the cloud wraps them
	_cloud = _make_layer(_make_disc_texture())
	_specks = _make_layer(null)
	_cloud_buffer.resize(MAX_PUFFS * FLOATS_PER_INSTANCE)
	_speck_buffer.resize(MAX_PUFFS * FLOATS_PER_INSTANCE)


# A quad per instance, room for MAX_PUFFS, none shown yet. No texture: plain white, tinted.
func _make_layer(texture: Texture2D) -> MultiMeshInstance2D:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_colors = true
	multimesh.mesh = quad
	multimesh.instance_count = MAX_PUFFS
	multimesh.visible_instance_count = 0

	var layer := MultiMeshInstance2D.new()
	layer.multimesh = multimesh
	layer.texture = texture
	add_child(layer)
	return layer


# White rings, more opaque toward the middle (DISC_RINGS), tinted by each puff's colour.
static func _make_disc_texture() -> ImageTexture:
	var image := Image.create(DISC_SIZE, DISC_SIZE, false, Image.FORMAT_RGBA8)
	var half := DISC_SIZE * 0.5

	for y in DISC_SIZE:
		for x in DISC_SIZE:
			var share := Vector2(x + 0.5 - half, y + 0.5 - half).length() / half
			var alpha := 0.0

			for ring in DISC_RINGS:
				if share <= ring.x:
					alpha = ring.y
					break

			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))

	return ImageTexture.create_from_image(image)


# An opened pocket: `units` of `gas` blow out of `cell` (a hole in the rock, or where the pocket was).
func vent(rock: Asteroid, cell: Vector2i, gas: int, units: float) -> void:
	var point := rock.get_cell_global_position(cell)
	var outward := point - rock.get_global_center()
	outward = outward.normalized() if outward.length() > 0.5 else Vector2.RIGHT.rotated(randf() * TAU)

	var vent_node := Vent.new()
	vent_node.rock = weakref(rock)
	vent_node.local_point = rock.to_local(point)
	vent_node.local_direction = rock.global_transform.basis_xform_inv(outward).normalized()
	vent_node.gas = gas
	vent_node.units_left = units
	vent_node.rate = units / clampf(MIN_VENT_TIME + units * VENT_TIME_PER_UNIT, MIN_VENT_TIME, MAX_VENT_TIME)
	vent_node.last_position = point
	vent_node.last_velocity = rock.get_velocity_at(point)
	vent_node.last_direction = outward
	_vents.append(vent_node)


# A ship dumps a bladder: `units` of `gas` blow out at `point` (global), along `outward`, riding on
# `ship` so the jet follows the hull while it lasts.
func vent_from_ship(ship: RigidBody2D, point: Vector2, outward: Vector2, gas: int, units: float) -> void:
	if units <= 0.0:
		return

	var vent_node := Vent.new()
	vent_node.rock = weakref(ship)
	vent_node.local_point = ship.to_local(point)
	vent_node.local_direction = ship.global_transform.basis_xform_inv(outward).normalized()
	vent_node.gas = gas
	vent_node.units_left = units
	vent_node.rate = units / SHIP_VENT_TIME
	vent_node.speed = SHIP_VENT_SPEED
	vent_node.spread = SHIP_VENT_SPREAD
	vent_node.last_position = point
	vent_node.last_velocity = _get_velocity_at(ship, point)
	vent_node.last_direction = outward.normalized()
	_vents.append(vent_node)


# Rocks with hissing pockets (Asteroid.gas_fizz).
func watch_fizz(rock: Asteroid) -> void:
	_hissing[rock.get_instance_id()] = weakref(rock)


# What an open hold takes in this step: the share of each puff inside `hold` (a rectangle in the
# space of `to_hold`, a global -> hold transform) that ABSORB_RATE gives. Gas id -> units.
func take_in_hold(to_hold: Transform2D, hold: Rect2, delta: float) -> Dictionary[int, float]:
	var taken: Dictionary[int, float] = {}
	var share := minf(ABSORB_RATE * delta, 1.0)

	for puff in puffs:
		if puff.is_hiss or puff.units <= 0.0:
			continue

		var at := to_hold * puff.position

		if not hold.grow(puff.radius * 0.5).has_point(at):
			continue

		var take := puff.units * share
		puff.units -= take
		taken[puff.gas] = taken.get(puff.gas, 0.0) + take

	return taken


# What this gas adds to a beam crossing it (LightScatter.sample): each puff as thick as its drawing
# shows it (see _process), 1 at the thickest. Wisps of a hiss carry no gas: they don't count.
func add_scatter(from: Vector2, direction: Vector2, length: float, density: PackedFloat32Array, weight: float) -> void:
	for puff in puffs:
		if puff.is_hiss:
			continue

		var strength := clampf(0.06 + puff.units * 0.9, 0.0, 0.42) / 0.42
		LightScatter.add_puff(density, from, direction, length, puff.position, puff.radius, strength * weight)


func _physics_process(delta: float) -> void:
	_run_vents(delta)
	_move_puffs(delta)
	_hiss(delta)
	_corrode_ships(delta)


func _run_vents(delta: float) -> void:
	var running: Array[Vent] = []

	for vent_node in _vents:
		var source := vent_node.rock.get_ref() as RigidBody2D

		# A rock gone (smelted, ground, vaporized): the gas keeps coming out where it was.
		if source != null and source.is_inside_tree():
			vent_node.last_position = source.to_global(vent_node.local_point)
			vent_node.last_velocity = _get_velocity_at(source, vent_node.last_position)
			vent_node.last_direction = source.global_transform.basis_xform(vent_node.local_direction).normalized()

		vent_node.timer -= delta

		while vent_node.timer <= 0.0 and vent_node.units_left > 0.0:
			vent_node.timer += SPAWN_INTERVAL
			var units := minf(vent_node.rate * SPAWN_INTERVAL, vent_node.units_left)
			vent_node.units_left -= units
			var direction := vent_node.last_direction.rotated(randf_range(-vent_node.spread, vent_node.spread))
			_release(vent_node.gas, units, vent_node.last_position + direction * 2.0, vent_node.last_velocity + direction * vent_node.speed * randf_range(0.6, 1.2))

		if vent_node.units_left > 0.0:
			running.append(vent_node)

	_vents = running


# A rock knows its own (Asteroid.get_velocity_at); a ship is any spinning body.
static func _get_velocity_at(body: RigidBody2D, point: Vector2) -> Vector2:
	if body is Asteroid:
		return (body as Asteroid).get_velocity_at(point)

	var offset := point - body.global_position
	return body.linear_velocity + Vector2(-offset.y, offset.x) * body.angular_velocity


# One puff of gas, or straight into a hold if it starts inside one.
func _release(gas: int, units: float, at: Vector2, velocity: Vector2) -> void:
	var hold := HangarGas.find_at(get_tree(), at)

	if hold != null:
		hold.add_gas(gas, units)
		return

	var puff := Puff.new()
	puff.position = at
	puff.velocity = velocity
	puff.units = units
	puff.gas = gas
	puffs.append(puff)

	if puffs.size() > MAX_PUFFS:
		puffs.remove_at(0)


# Moves, swells and thins every puff. The ones gone are squeezed out in place: no new array each step.
func _move_puffs(delta: float) -> void:
	var fade := exp(-delta / DISSIPATION_TIME)
	var growth := PUFF_GROWTH * delta
	var kept := 0

	for puff in puffs:
		puff.age += delta
		puff.position += puff.velocity * delta
		var is_alive: bool

		if puff.is_hiss:
			puff.radius += growth * 0.4
			is_alive = puff.age < HISS_LIFE
		else:
			puff.radius = minf(puff.radius + growth, PUFF_MAX_RADIUS)
			puff.units *= fade
			is_alive = puff.units >= MIN_UNITS

		if is_alive:
			puffs[kept] = puff
			kept += 1

	puffs.resize(kept)


func _hiss(delta: float) -> void:
	if _hissing.is_empty():
		return

	_hiss_timer -= delta

	if _hiss_timer > 0.0:
		return

	_hiss_timer = HISS_INTERVAL

	for id in _hissing.keys():
		var rock := _hissing[id].get_ref() as Asteroid

		if rock == null or not rock.is_inside_tree() or rock.gas_fizz.is_empty():
			_hissing.erase(id)
			continue

		var cell: Vector2i = rock.gas_fizz.keys().pick_random()

		if not rock.cells.has(cell):
			rock.gas_fizz.erase(cell)
			continue

		var at := rock.get_cell_global_position(cell)
		var outward := (at - rock.get_global_center()).normalized()
		var puff := Puff.new()
		puff.is_hiss = true
		puff.position = at + outward * rock.cell_size
		puff.velocity = rock.get_velocity_at(at) + outward.rotated(randf_range(-0.4, 0.4)) * HISS_SPEED
		puff.radius = 1.5
		puff.gas = rock.cells[cell]
		puffs.append(puff)

		if puffs.size() > MAX_PUFFS:
			puffs.remove_at(0)


func _corrode_ships(delta: float) -> void:
	for node in get_tree().get_nodes_in_group(ShipDamage.GROUP):
		var damage := node as ShipDamage

		if damage == null or damage.ship == null or damage.is_destroyed:
			continue

		var center := damage.ship.global_position

		for puff in puffs:
			if puff.is_hiss or puff.units < TOXIC_MIN_UNITS or not CellMaterials.get_material(puff.gas).is_toxic:
				continue

			var reach := puff.radius + SHIP_REACH

			if puff.position.distance_squared_to(center) <= reach * reach:
				damage.corrode(TOXIC_HULL_SHARE * delta)
				break


# Once a frame: every puff into the cloud's buffer, then the buffer into the MultiMesh in one go.
# Toxic gas crackles: bright specks that come and go, in the second layer.
func _process(_delta: float) -> void:
	var count := mini(puffs.size(), MAX_PUFFS)
	var specks := 0
	var bounds := Rect2()

	for i in count:
		var puff := puffs[i]
		var puff_rect := Rect2(puff.position - Vector2.ONE * puff.radius, Vector2.ONE * puff.radius * 2.0)
		bounds = puff_rect if i == 0 else bounds.merge(puff_rect)
		var color := _get_gas_color(puff.gas)
		var strength := 0.0

		if puff.is_hiss:
			color.a = 0.55 * (1.0 - puff.age / HISS_LIFE)
		else:
			# What the three old rings added up to in the middle, for this much gas
			strength = clampf(0.06 + puff.units * 0.9, 0.0, 0.42)
			color.a = 1.0 - (1.0 - strength * 0.45) * (1.0 - strength * 0.6) * (1.0 - strength * 0.8)

		_write_instance(_cloud_buffer, i, puff.position, puff.radius * 2.0, color)

		if not puff.is_hiss and _is_gas_toxic(puff.gas) and randf() < SPECK_CHANCE:
			var speck := puff.position + Vector2.from_angle(randf() * TAU) * randf() * puff.radius * 0.8
			_write_instance(_speck_buffer, specks, speck.floor() + Vector2.ONE, 2.0, Color(0.95, 1.0, 0.4, minf(strength * 2.0, 0.9)))
			specks += 1

	_flush(_cloud, _cloud_buffer, count, bounds)
	_flush(_specks, _speck_buffer, specks, bounds)


func _get_gas_color(gas: int) -> Color:
	if not _colors.has(gas):
		_colors[gas] = CellMaterials.get_material(gas).gas_color

	return _colors[gas]


func _is_gas_toxic(gas: int) -> bool:
	if not _toxic.has(gas):
		_toxic[gas] = CellMaterials.get_material(gas).is_toxic

	return _toxic[gas]


# A square of side `size` centred on `at`, unrotated. MultiMesh 2D layout: basis x.x, y.x, pad,
# origin x, basis x.y, y.y, pad, origin y, then the colour.
static func _write_instance(buffer: PackedFloat32Array, index: int, at: Vector2, size: float, color: Color) -> void:
	var base := index * FLOATS_PER_INSTANCE
	buffer[base] = size
	buffer[base + 1] = 0.0
	buffer[base + 2] = 0.0
	buffer[base + 3] = at.x
	buffer[base + 4] = 0.0
	buffer[base + 5] = size
	buffer[base + 6] = 0.0
	buffer[base + 7] = at.y
	buffer[base + 8] = color.r
	buffer[base + 9] = color.g
	buffer[base + 10] = color.b
	buffer[base + 11] = color.a


# The bounds matter: Godot culls the whole layer by the MultiMesh's box, and doesn't work it out
# again from a buffer set by hand. Left alone, the box stayed around the world origin, and a cloud
# far from it (any real drop) was culled: no gas on screen, though it was there (it hurt the hull,
# the hangar took it in).
func _flush(layer: MultiMeshInstance2D, buffer: PackedFloat32Array, count: int, bounds: Rect2) -> void:
	if count > 0:
		layer.multimesh.buffer = buffer
		layer.multimesh.custom_aabb = AABB(Vector3(bounds.position.x, bounds.position.y, -1.0), Vector3(bounds.size.x, bounds.size.y, 2.0))

	layer.multimesh.visible_instance_count = count
