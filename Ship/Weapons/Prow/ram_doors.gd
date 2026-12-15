class_name RamDoors
extends HardpointWeapon

# The CDS Bulwark's prow, built into the hull: two armoured doors hinged on the noses of the engine
# pods. The fire button shuts or opens them.
# - Shut: the doors meet in a flat V ahead of the bow. Rocks glance off them, and they cover the
#   mouth and every forward hardpoint (blocked_slots can't fire while the doors aren't fully open).
# - Open: they swing out and fold back flat along the outside of the pods. Nothing of them is left
#   ahead of the bow: the mouth, the guns and the nets are clear. Still armour: rocks that hit them
#   glance off too.
# The doors are two shapes on the ship's body (shape owners, like DeflectorProw's plate): ShipDamage
# hands their contacts to absorb_impact() instead of the hull.
#
# Ramming: shut, a rock hit at crack_speed or faster breaks around the point of impact: several
# chunks (chunks_min to chunks_max) come off, each one grown from the cell nearest the impact that's
# still in the rock. The faster the hit, the more chunks and the bigger they are (chip_cells). The
# chunks fly off outward, fanned out. Each ramming hit costs the doors one hit of wear.
# Wear: a crack, or a heavy rock (heavy_rock_mass) closing at heavy_impact_speed or faster, open or
# shut. Anything lighter or slower does nothing. After hits_to_buckle hits the doors jam open until
# repaired at the mechanic, so the ship can still mine.
#
# Same wear rules as DeflectorProw, on purpose: one is a bolt-on, the other comes with the hull.

const DOOR_PATH_PORT: NodePath = ^"PortDoor"
const DOOR_PATH_STARBOARD: NodePath = ^"StarboardDoor"

@export var blocked_slots: Array[int] = [0, 1, 2, 3] # Hardpoint slots behind the shut doors

@export_group("Doors")
@export var hinge: Vector2 = Vector2(0, -66) # Port hinge, in this node's space. The starboard one mirrors it
@export var door_points: PackedVector2Array = PackedVector2Array([
	Vector2(-6, -6), Vector2(8, -8), Vector2(80, 62), Vector2(80, 66), Vector2(64, 66), Vector2(-6, 8),
]) # Port door, shut, around its hinge. Its inner tip reaches the centreline
@export var open_degrees: float = -214.0 # Port door's swing from shut to open: out, then back along the pod. The starboard one turns the other way
@export var swing_time: float = 0.6 # s to open or shut

@export_group("Ram")
@export var crack_speed: float = 110.0 # px/s of closing speed for a hit to break rock
@export var full_crack_speed: float = 260.0 # px/s at which the chunk reaches chip_cells_max
@export var min_crack_mass: float = 30.0 # Lighter rocks just bounce off
@export var chip_cells_min: int = 16 # Cells per chunk, at crack_speed
@export var chip_cells_max: int = 120 # Cells per chunk, at full_crack_speed
@export var chunks_min: int = 5 # Chunks per hit, at crack_speed
@export var chunks_max: int = 8 # Chunks per hit, at full_crack_speed
@export var chip_speed: float = 35.0 # px/s the chunks leave their rock at, outward
@export var chip_spread_degrees: float = 70.0 # Whole fan the chunks fly off in, around the outward direction
@export var crack_shake: float = 0.2

@export_group("Wear")
@export var heavy_rock_mass: float = 150.0
@export var heavy_impact_speed: float = 160.0
@export var hits_to_buckle: int = 24 # Doubled from 12 on Dec. 12, 2026
@export var hit_shake: float = 0.3

@export_group("Look")
@export var outline_color: Color = Color(0.06, 0.055, 0.07)
@export var slab_color: Color = Color(0.27, 0.27, 0.28)
@export var stripe_color: Color = Color(0.85, 0.56, 0.16)
@export var stripe_dark_color: Color = Color(0.12, 0.11, 0.11)
@export var dent_color: Color = Color(0.08, 0.08, 0.09)
@export var flash_color: Color = Color(1.0, 0.86, 0.6)
@export var flash_time: float = 0.25
@export var stripes_from: float = 0.55 # Share of the door's length, from the hinge, where the hazard stripes start
@export var grime_colors: Array[Color] = [Color(0.09, 0.09, 0.1), Color(0.38, 0.2, 0.11), Color(0.28, 0.16, 0.1)]

var is_shut: bool = false # What the player asked for
var heavy_hits: int = 0

var _open: float = 1.0 # 0 = shut, 1 = open
var _shapes: Array[ConvexPolygonShape2D] = []
var _shape_owners: Array[int] = []
var _doors: Array[Node2D] = []
var _art: Array = [] # Per door: [Rect2, Color] texel runs, around the hinge
var _dents: Array[Array] = [[], []] # Per door: points around the hinge
var _flash: float = 0.0
var _pending_cracks: Array[Dictionary] = [] # Taken from absorb_impact(), done in _physics_process()
var _is_blocking: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	get_part_health().changed.connect(_on_health_changed)
	_doors = [get_node(DOOR_PATH_PORT) as Node2D, get_node(DOOR_PATH_STARBOARD) as Node2D]

	for side in 2:
		var door := _doors[side]
		var points := _get_door_points(side)
		door.position = _get_hinge(side)
		door.draw.connect(_draw_door.bind(side))
		_art.append(_rasterize(points))

		var shape := ConvexPolygonShape2D.new()
		shape.set_point_cloud(points)
		_shapes.append(shape)

	_apply_angles()

	if ship == null:
		return

	for side in 2:
		var owner_id := ship.create_shape_owner(self)
		ship.shape_owner_add_shape(owner_id, _shapes[side])
		_shape_owners.append(owner_id)

	_apply_shapes()


func _exit_tree() -> void:
	if is_instance_valid(ship):
		for owner_id in _shape_owners:
			ship.remove_shape_owner(owner_id)

	_shape_owners.clear()

	if _is_blocking:
		_set_blocking(false)


func _process(delta: float) -> void:
	if Input.is_action_just_pressed(fire_action):
		_toggle()

	if _flash > 0.0:
		_flash = maxf(_flash - delta / flash_time, 0.0)
		_redraw_doors()


func _physics_process(delta: float) -> void:
	if get_part_health().is_broken():
		is_shut = false

	for crack in _pending_cracks:
		_crack(crack["rock"], crack["point"], crack["speed"])

	_pending_cracks.clear()

	var goal := 0.0 if is_shut else 1.0

	if _open != goal:
		_open = move_toward(_open, goal, delta / swing_time)
		_apply_angles()
		_apply_shapes()

	# Blocked from the moment they start to shut until they're fully open again
	var should_block := _open < 1.0

	if should_block != _is_blocking:
		_set_blocking(should_block)


# Called by ShipDamage when a body starts touching a door.
# impact: { speed, energy, other_mass, point, body }, see ShipDamage._measure_impact().
func absorb_impact(impact: Dictionary) -> void:
	var health := get_part_health()

	if health.is_broken():
		return

	var rock := impact.get("body") as Asteroid
	var cracks: bool = is_shut and _open <= 0.0 and rock != null and not rock.freeze and impact.speed >= crack_speed and impact.other_mass >= min_crack_mass
	var heavy: bool = impact.other_mass >= heavy_rock_mass and impact.speed >= heavy_impact_speed

	if cracks:
		_pending_cracks.append({ "rock": rock, "point": impact.point, "speed": impact.speed })

	if not cracks and not heavy:
		return

	heavy_hits += 1
	_add_dent(impact.point)
	_flash = 1.0
	Fx.shake(hit_shake if heavy else crack_shake)

	if heavy_hits >= hits_to_buckle:
		health.wear(INF)
		message.emit("jammed open, repair at the mechanic")
		return

	health.wear(health.max_points * (1.0 - PartHealth.BROKEN_RATIO) / hits_to_buckle)

	if heavy:
		message.emit("heavy hit, %d left" % [hits_to_buckle - heavy_hits])


func is_blocking() -> bool:
	return _is_blocking


func get_button_title() -> String:
	return "Doors shut" if is_shut else "Doors open"


# While swinging: dark until they're there, so the button shows them working.
func get_cooldown_ratio() -> float:
	var goal := 0.0 if is_shut else 1.0
	return absf(goal - _open)


# Wear marks go on the doors' middles.
func get_damage_points() -> PackedVector2Array:
	var points := PackedVector2Array()

	for side in 2:
		var door := _doors[side]
		var middle := Vector2.ZERO

		for point in _get_door_points(side):
			middle += point

		points.append(door.to_global(middle / door_points.size()))

	return points


func _toggle() -> void:
	if get_part_health().is_broken():
		message.emit("jammed open, repair at the mechanic")
		return

	is_shut = not is_shut


func _set_blocking(is_blocked: bool) -> void:
	_is_blocking = is_blocked
	var hardpoints := get_parent().get_parent() as ShipHardpoints

	if hardpoints != null:
		hardpoints.set_slots_blocked(blocked_slots, is_blocked)


# --- Doors


# side 0 = port, 1 = starboard (mirrored).
func _get_hinge(side: int) -> Vector2:
	return hinge if side == 0 else Vector2(hinge.x, -hinge.y)


func _get_door_points(side: int) -> PackedVector2Array:
	if side == 0:
		return door_points

	var mirrored := PackedVector2Array()

	for point in door_points:
		mirrored.append(Vector2(point.x, -point.y))

	return mirrored


func _apply_angles() -> void:
	var angle := deg_to_rad(open_degrees) * smoothstep(0.0, 1.0, _open)
	_doors[0].rotation = angle
	_doors[1].rotation = -angle


func _apply_shapes() -> void:
	if ship == null:
		return

	for side in _shape_owners.size():
		ship.shape_owner_set_transform(_shape_owners[side], _doors[side].get_relative_transform_to_parent(ship))


# --- Ram


# Breaks several chunks off the rock around the point of impact: more and bigger for a faster hit.
# Each chunk grows from the cell nearest the impact still in the rock, so they eat a crater into
# it. Stops early once the rock is too small to lose another chunk (it keeps at least as many
# cells as the chunk would take).
func _crack(rock: Asteroid, point: Vector2, speed: float) -> void:
	if not is_instance_valid(rock) or rock.freeze:
		return

	var impact_cell := rock.get_cell_near(point)

	if not rock.cells.has(impact_cell):
		return

	var strength := clampf((speed - crack_speed) / (full_crack_speed - crack_speed), 0.0, 1.0)
	var size := roundi(lerpf(chip_cells_min, chip_cells_max, strength) * get_performance())
	var chunk_count := roundi(lerpf(chunks_min, chunks_max, strength))

	if size < 2:
		return

	var dust_color := rock.get_cell_color(impact_cell)
	var crater_radius := sqrt(size * chunk_count) * 1.5 # Cells: wide enough to find every chunk a start
	var spread := deg_to_rad(chip_spread_degrees)

	for i in chunk_count:
		if not is_instance_valid(rock) or rock.cells.size() < size * 2:
			break

		var start := _get_nearest_cell(rock, impact_cell, crater_radius)

		if not rock.cells.has(start):
			break

		var part := rock.grow_part(start, size, false)
		var dust := RockFracture.get_points(rock, part)
		var out_of_rock := rock.get_outward_direction(part, 3)
		var fan := lerpf(-spread * 0.5, spread * 0.5, (i + 0.5) / chunk_count) if chunk_count > 1 else 0.0
		var velocity := rock.get_velocity_at(point) + out_of_rock.rotated(fan) * chip_speed

		for broken in part:
			rock.damage.erase(broken) # The chunk starts whole

		rock.detach_cells(part, velocity, true)
		Fx.spawn_vaporize(dust, out_of_rock, dust_color, velocity)


# The rock's cell closest to `center` (which may already be gone), within radius cells. center
# itself if nothing is found: the caller checks with cells.has().
func _get_nearest_cell(rock: Asteroid, center: Vector2i, radius: float) -> Vector2i:
	var best := center
	var best_distance := INF

	for cell in rock.get_cells_near(center, radius):
		var distance := Vector2(cell - center).length_squared()

		if distance < best_distance:
			best_distance = distance
			best = cell

	return best


# --- Look. Each door is drawn on its own node, which turns on the hinge.


func _redraw_doors() -> void:
	for door in _doors:
		door.queue_redraw()


# The door's texels, as runs of one colour per row: outline on the edge, slab inside, a light top
# edge and a dark bottom edge, hazard stripes toward the tip, some dirt. Done once: the door turns
# with its node, the texels with it.
func _rasterize(points: PackedVector2Array) -> Array:
	var bounds := Rect2(points[0], Vector2.ZERO)

	for point in points:
		bounds = bounds.expand(point)

	var texel := HullArt.TEXEL
	var from := Vector2i(floori(bounds.position.x / texel) - 1, floori(bounds.position.y / texel) - 1)
	var to := Vector2i(ceili(bounds.end.x / texel) + 1, ceili(bounds.end.y / texel) + 1)
	var mask: Dictionary[Vector2i, bool] = {}

	for ty in range(from.y, to.y + 1):
		for tx in range(from.x, to.x + 1):
			var center := (Vector2(tx, ty) + Vector2(0.5, 0.5)) * texel

			if Geometry2D.is_point_in_polygon(center, points):
				mask[Vector2i(tx, ty)] = true

	var reach := 0.0

	for point in points:
		reach = maxf(reach, point.length())

	_rng.seed = 17
	var colors: Dictionary[Vector2i, Color] = {}

	for key in mask:
		colors[key] = _get_texel_color(key, mask, reach)

	# Runs of the same colour along each row
	var keys := colors.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or a.y == b.y and a.x < b.x)
	var runs: Array = []
	var i := 0

	while i < keys.size():
		var start: Vector2i = keys[i]
		var color: Color = colors[start]
		var length := 1

		while i + length < keys.size():
			var next: Vector2i = keys[i + length]

			if next.y != start.y or next.x != start.x + length or colors[next] != color:
				break

			length += 1

		runs.append([Rect2(Vector2(start) * texel, Vector2(length * texel, texel)), color])
		i += length

	return runs


func _get_texel_color(key: Vector2i, mask: Dictionary[Vector2i, bool], reach: float) -> Color:
	for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if not mask.has(key + step):
			return outline_color

	var center := (Vector2(key) + Vector2(0.5, 0.5)) * HullArt.TEXEL
	var color := slab_color

	if center.length() > reach * stripes_from:
		color = stripe_color if posmod(floori((absf(center.y) - center.x) / 6.0), 2) == 0 else stripe_dark_color

	if not mask.has(key + Vector2i.UP + Vector2i.UP):
		return color.lightened(0.2)

	if not mask.has(key + Vector2i.DOWN + Vector2i.DOWN):
		return color.darkened(0.3)

	if _rng.randf() < 0.04:
		return grime_colors[_rng.randi_range(0, grime_colors.size() - 1)]

	return color


func _draw_door(side: int) -> void:
	var door := _doors[side]

	for run: Array in _art[side]:
		door.draw_rect(run[0], run[1])

	for dent: Vector2 in _dents[side]:
		door.draw_rect(Rect2(dent - Vector2.ONE * HullArt.TEXEL, Vector2.ONE * HullArt.TEXEL * 2.0), dent_color)

	if _flash > 0.0:
		door.draw_colored_polygon(_get_door_points(side), Color(flash_color, _flash * 0.6))


# On the door nearest the hit, at the hit, nudged toward the door's middle so it shows on the slab.
func _add_dent(global_point: Vector2) -> void:
	var best_side := 0
	var best_distance := INF

	for side in 2:
		var distance := _doors[side].global_position.distance_to(global_point)

		if distance < best_distance:
			best_distance = distance
			best_side = side

	var door := _doors[best_side]
	var middle := Vector2.ZERO

	for point in _get_door_points(best_side):
		middle += point

	middle /= door_points.size()
	var at := door.to_local(global_point).lerp(middle, 0.2)
	_dents[best_side].append(at.snapped(Vector2.ONE * HullArt.TEXEL))
	_redraw_doors()


func _on_health_changed() -> void:
	if get_part_health().get_ratio() < 1.0:
		return

	# Repaired
	heavy_hits = 0
	_dents = [[], []]
	_redraw_doors()
