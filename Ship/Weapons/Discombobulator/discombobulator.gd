class_name Discombobulator
extends HardpointWeapon

# The Kestrel Harrier's built-in tool: the cyan ring around its mouth. Hold the button to charge
# it (charge_time); once charged, letting go sends a pulse out in a cone ahead of the mouth, and it
# shakes loose the outer layer of every rock it reaches. Let go too early and nothing happens. Each surface cell in the cone takes pulse_strength / hardness of damage: soft rock and
# gold come off in one pulse, tough rock, cobalt, platinum and iron in two, gems in more.
# A cell that comes off floats away on its own as a one-cell chunk. Sorting them is the magnetic
# picker's job and the grille's: this tool takes everything.
# Only the outer layer: the cells under it wait for the next pulse, nearest first, up to
# max_cells_per_pulse. Loose one-cell chunks are left alone.
# Fixed (no aim): point it with the ship. No ammo.

@export_group("Pulse")
@export var max_range: float = 140.0 # px from the muzzle
@export var cone_degrees: float = 60.0 # Full width
@export var pulse_strength: float = 2.0 # Damage per pulse = this / the cell's hardness. 1 shakes it loose
@export var max_cells_per_pulse: int = 32 # Nearest first
@export var drift_speed: float = 8.0 # px/s a loose cell gets, out of its rock, on top of the rock's own motion
@export var charge_time: float = 1.0 # s the button must be held before a release fires

@export_group("Look")
@export var wave_time: float = 0.35
@export var wave_color: Color = Color(0.42, 0.92, 0.95)
@export var flash_color: Color = Color(0.85, 1.0, 1.0)
@export var ring_rect: Rect2 = Rect2(0, -8, 16, 16) # The hull's emitter ring, in this node's space. Flashes on a pulse

var _charge: float = 0.0 # s held so far. 0 when not charging
var _is_charging: bool = false
var _wave_left: float = 0.0
var _loosened_at: PackedVector2Array = [] # Global positions of the cells the last pulse shook loose


func is_charged() -> bool:
	return _charge >= charge_time


# 0 to 1 while the button is held.
func get_charge_ratio() -> float:
	return clampf(_charge / charge_time, 0.0, 1.0) if charge_time > 0.0 else 1.0


func get_button_title() -> String:
	if _is_charging:
		return "CHARGED" if is_charged() else "CHARGING %d%%" % roundi(get_charge_ratio() * 100.0)

	return get_part_name()


func _process(delta: float) -> void:
	if _wave_left > 0.0:
		_wave_left = maxf(_wave_left - delta, 0.0)
		queue_redraw()

	if Input.is_action_just_pressed(fire_action):
		_start_charge()

	if _is_charging and Input.is_action_pressed(fire_action):
		_charge += delta * get_performance() # Damaged: slower charge
		queue_redraw()

	if _is_charging and not Input.is_action_pressed(fire_action):
		_release()


func _start_charge() -> void:
	if get_performance() <= 0.0:
		message.emit("damaged, no pulse")
		return

	_is_charging = true
	_charge = 0.0


func _release() -> void:
	var was_charged := is_charged()
	_is_charging = false
	_charge = 0.0
	queue_redraw()

	if not was_charged:
		message.emit("not charged: hold %.0f s" % charge_time)
		return

	_fire()


# The pulse itself, without the charge. Test tools call it directly.
func _fire() -> void:
	var count := _pulse()
	_wave_left = wave_time
	queue_redraw()

	if count == 0:
		message.emit("nothing in reach")


# Shakes loose the outer cells in the cone. Returns how many came off.
func _pulse() -> int:
	var from := muzzle.global_position
	var forward := get_forward()
	var half := deg_to_rad(cone_degrees) * 0.5
	var hits: Array[Dictionary] = []

	for rock in Asteroid.find_near(get_tree(), from + forward * max_range * 0.5, max_range * 0.5):
		if not rock.freeze and rock.cells.size() > 1:
			_collect_surface_cells(rock, from, forward, half, hits)

	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["distance"] < b["distance"])
	_loosened_at.clear()
	var strength := pulse_strength * get_performance()

	for hit in hits.slice(0, max_cells_per_pulse):
		var rock: Asteroid = hit["rock"]
		var cell: Vector2i = hit["cell"]

		if not is_instance_valid(rock) or not rock.cells.has(cell) or rock.cells.size() <= 1:
			continue

		if rock.add_damage(cell, strength / rock.get_hardness(cell)):
			_loosen(rock, cell)

	return _loosened_at.size()


# Every cell of the rock on open space (a side with no cell), in range and inside the cone.
# Only walks the cells under the cone's bounding box, in the rock's own grid: a giant holds tens
# of thousands of cells. Cells plainly out of range (in the rock's grid, a cell of margin) are
# skipped before any lookup; the rest get the exact test, in global space.
func _collect_surface_cells(rock: Asteroid, from: Vector2, forward: Vector2, half: float, hits: Array[Dictionary]) -> void:
	var corners := [from, from + forward.rotated(-half) * max_range, from + forward.rotated(half) * max_range, from + forward * max_range]
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)

	for corner: Vector2 in corners:
		var local := rock.to_local(corner) / rock.cell_size
		low = low.min(local)
		high = high.max(local)

	var rock_transform := rock.global_transform
	var rock_scale := rock_transform.get_scale()
	var near_from := rock.to_local(from) / rock.cell_size - Vector2(0.5, 0.5) # Cell coordinates whose centre is `from`
	var near_reach := max_range / (minf(absf(rock_scale.x), absf(rock_scale.y)) * rock.cell_size) + 1.0 # In cells
	# The cone's edges in the rock's grid. Only for a rock that isn't stretched (angles kept) and a
	# cone narrower than a half-turn: otherwise every cell in range gets the exact test.
	var check_edges := half < PI * 0.5 and is_equal_approx(absf(rock_scale.x), absf(rock_scale.y)) and is_zero_approx(rock_transform.get_skew())
	var local_forward := rock_transform.basis_xform_inv(forward).normalized()
	var left_edge := local_forward.rotated(-half)
	var right_edge := local_forward.rotated(half)

	for y in range(floori(low.y), ceili(high.y) + 1):
		for x in range(floori(low.x), ceili(high.x) + 1):
			var from_cone := Vector2(x, y) - near_from

			if from_cone.length_squared() > near_reach * near_reach:
				continue

			# Outside an edge by more than a cell: can't be in the cone, skip the lookups
			if check_edges and (left_edge.cross(from_cone) < -1.0 or from_cone.cross(right_edge) < -1.0):
				continue

			var cell := Vector2i(x, y)

			if not rock.cells.has(cell) or not _is_on_surface(rock, cell):
				continue

			var offset := rock_transform * ((Vector2(cell) + Vector2(0.5, 0.5)) * rock.cell_size) - from
			var distance := offset.length()

			if distance <= max_range and absf(forward.angle_to(offset)) <= half:
				hits.append({ "rock": rock, "cell": cell, "distance": distance })


func _is_on_surface(rock: Asteroid, cell: Vector2i) -> bool:
	for step in Asteroid.NEIGHBOURS:
		if not rock.cells.has(cell + step):
			return true

	return false


# The cell leaves its rock as a one-cell chunk, drifting out of it.
func _loosen(rock: Asteroid, cell: Vector2i) -> void:
	var at := rock.get_cell_global_position(cell)
	var out_of_rock := rock.get_outward_direction([cell], 2)
	rock.damage.erase(cell) # The chunk starts whole
	rock.detach_cells([cell], rock.get_velocity_at(at) + out_of_rock * drift_speed, true)
	_loosened_at.append(at)


# --- Look


func _draw() -> void:
	if _is_charging:
		_draw_charge()

	if _wave_left <= 0.0:
		return

	var progress := 1.0 - _wave_left / wave_time
	var fade := 1.0 - progress
	var half := deg_to_rad(cone_degrees) * 0.5
	var tip := muzzle.position

	# The ring flashes
	var flash := flash_color
	flash.a = fade
	draw_rect(ring_rect, flash, false, 2.0)

	# The wave: an arc travelling out across the cone, and a faint fill behind it
	var wave := wave_color
	wave.a = 0.8 * fade
	var radius := max_range * progress
	draw_arc(tip, radius, -half, half, 16, wave, 2.0)
	draw_arc(tip, radius * 0.8, -half, half, 16, Color(wave, wave.a * 0.4), 1.0)

	var fill := wave_color
	fill.a = 0.08 * fade
	var points := PackedVector2Array([tip])

	for i in 9:
		points.append(tip + Vector2.from_angle(lerpf(-half, half, i / 8.0)) * radius)

	if radius > 2.0:
		draw_colored_polygon(points, fill)

	# A spark on every cell that came off
	for at in _loosened_at:
		draw_rect(Rect2(to_local(at) - Vector2(2, 2), Vector2(4, 4)), flash)


# The ring fills up while charging, then blinks and shows the cone once it's ready.
func _draw_charge() -> void:
	var ratio := get_charge_ratio()
	var glow := wave_color
	glow.a = 0.25 + 0.5 * ratio
	draw_rect(ring_rect, glow, false, 1.0 + ratio)

	if not is_charged():
		return

	var blink := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.02)
	var edge := flash_color
	edge.a = 0.35 + 0.4 * blink
	draw_rect(ring_rect, edge, false, 2.0)

	var half := deg_to_rad(cone_degrees) * 0.5
	var tip := muzzle.position
	var outline := wave_color
	outline.a = 0.25

	for side in [-half, half]:
		draw_dashed_line(tip, tip + Vector2.from_angle(side) * max_range, outline, 1.0, 4.0)

	draw_arc(tip, max_range, -half, half, 16, outline, 1.0)
