class_name PartingBeam
extends HardpointWeapon

# Takes a wreck apart where it floats (WreckSalvage), one whole module at a time. Hold the fire
# button and aim at a wreck:
# - on a module (room, cockpit, thruster, mount), the beam unfastens it: part_time_per_cell for each
#   of its cells, so a thruster is quick and a big room isn't. Once unfastened, the module comes off
#   as its own body, whole, and drifts gently away from the hull: tow it home (net, rock bolter),
#   bring it into a specimen room, or grind it like any chunk.
#   It can only come off along a clear path: sliding it straight out in one of four directions
#   (the wreck's own axes), by its own length, must not run into any other cell of the wreck. Cells
#   further on don't count: once it has slid its own length it's out of its berth, and a hull part
#   across open space is a bump for later, not a lock. The beam shows the way with the fewest cells
#   in it, and marks those cells in red: peel them first. Cells of another module can't be peeled:
#   free that module first (the terminal names it). Once a path is clear, an arrow shows where the
#   module will go.
# - on plating, it peels it off, cell by cell, fast (plate_time): to clear that path, or to reach a
#   module buried in the hull. Salvage in the frame (outside every module) comes off as a loose
#   piece instead of being destroyed.
# Careful work: a lit wreck's plasma cells never pop under the beam, and nothing it frees is
# mangled. Moving the beam to another module starts over. The beam does nothing to rock.
# Loose bits of the wreck (peeled salvage, small plating scraps, no module in them) don't stop the
# beam: it goes through them. Otherwise the salvage it peels out of a path drifts in front of the
# module and catches the beam, and the module never comes free.

const DIRECTIONS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
const BLOCKER_REFRESH: float = 0.25 # s between two path checks on the same module
const DEBRIS_MAX_CELLS: int = 6 # A wreck piece this small with no module in it is debris: the beam goes through
const RAY_HITS: int = 16 # Cells looked at along the ray, to see past debris

@export var max_range: float = 280.0
@export var part_time_per_cell: float = 0.05 # s
@export var plate_time: float = 0.06 # s per plating cell peeled off
@export var free_speed: float = 10.0 # px/s a freed module drifts away from the hull at
@export var loose_salvage_speed: float = 8.0 # px/s, a piece of frame salvage peeled off

@export_group("Visuals")
@export var beam_color: Color = Color(0.35, 0.95, 0.85, 0.85)
@export var idle_color: Color = Color(0.35, 0.95, 0.85, 0.3)
@export var mark_color: Color = Color(0.55, 1.0, 0.9, 0.9)
@export var blocker_color: Color = Color(1.0, 0.25, 0.2, 0.55)
@export var beam_width: float = 2.0

var progress: float = 0.0 # 0..1 on the current module

var _is_firing: bool = false
var _rock: Asteroid # What the beam is on
var _cell := Vector2i.ZERO
var _part: int = -1 # The module being unfastened, -1 for plating
var _length: float = 0.0 # px, where the beam stops
var _plate_timer: float = 0.0
var _pulse: float = 0.0
var _warned_blocked: bool = false
var _part_cells: Array[Vector2i] = [] # The module's cells in _rock
var _blockers: Array[Vector2i] = [] # Cells in the way, along _exit
var _exit := Vector2i.ZERO # Best way out, in the rock's cell axes. ZERO: none worked out yet
var _blocker_timer: float = 0.0
var _checked_cell_count: int = -1 # The rock's cell count at the last path check


func _ready() -> void:
	z_index = 1


func _process(delta: float) -> void:
	_pulse += delta
	_is_firing = Input.is_action_pressed(fire_action) and get_performance() > 0.0

	if not _is_firing:
		reset_aim(delta)
		_forget_target()
		queue_redraw()
		return

	update_aim(delta)
	_find_target()

	if is_instance_valid(_rock) and _rock.salvage != null:
		if _part >= 0:
			_work_on_module(delta)
		else:
			_peel_plating(delta)

	queue_redraw()


func get_cooldown_ratio() -> float:
	return progress


func _forget_target() -> void:
	_rock = null
	_part = -1
	progress = 0.0
	_warned_blocked = false
	_part_cells.clear()
	_blockers.clear()
	_exit = Vector2i.ZERO


func _find_target() -> void:
	var from := muzzle.global_position
	var hits := Asteroid.find_hits_on_ray(get_tree(), from, from + get_forward() * max_range, RAY_HITS)
	var hit := {}

	for candidate in hits:
		if not _is_debris(candidate["asteroid"]):
			hit = candidate
			break

	if hit.is_empty():
		_forget_target()
		_length = max_range
		return

	var rock: Asteroid = hit["asteroid"]
	var cell: Vector2i = hit["cell"]
	var part := _get_module_part(rock, cell)

	if rock != _rock or part != _part:
		_forget_target() # A new target: start over
		_plate_timer = 0.0

	_rock = rock
	_cell = cell
	_part = part
	_length = hit["distance"]


# A small loose piece of a wreck with no module in it: salvage the beam peeled off, a plating scrap.
# Nothing for the beam to do there.
static func _is_debris(rock: Asteroid) -> bool:
	return rock.salvage != null and rock.cells.size() <= DEBRIS_MAX_CELLS and not WreckSalvage.has_module_cells(rock)


# The module this cell belongs to, or -1 for plating (or rock).
static func _get_module_part(rock: Asteroid, cell: Vector2i) -> int:
	if rock.salvage == null:
		return -1

	var part: int = rock.salvage.part_of_cell.get(cell, -1)

	if part < 0 or rock.salvage.get_module_info(part).kind < 0:
		return -1

	return part


func _work_on_module(delta: float) -> void:
	_blocker_timer -= delta

	if _part_cells.is_empty() or _blocker_timer <= 0.0 or _rock.cells.size() != _checked_cell_count:
		_check_path()

	if _part_cells.is_empty():
		return

	if _part_cells.size() >= _rock.cells.size():
		progress = 0.0 # Already free: nothing holds it
		return

	progress = minf(progress + delta * get_performance() / (part_time_per_cell * _part_cells.size()), 1.0)

	if progress < 1.0:
		return

	if not _blockers.is_empty():
		if not _warned_blocked:
			_warned_blocked = true
			message.emit(_get_blocked_text())

		return

	_free_module()


# The module's cells, and the way out with the fewest other cells in it (see the header).
# Sliding along +x by the module's own width, a cell of the wreck is in the way if it sits in a row
# the module has cells in, further along than the module's last cell back in that row, by no more
# than that width. Same for the other three ways.
func _check_path() -> void:
	_blocker_timer = BLOCKER_REFRESH
	_checked_cell_count = _rock.cells.size()
	_part_cells.clear()
	var in_part: Dictionary[Vector2i, bool] = {}

	for cell in _rock.cells:
		if _rock.salvage.part_of_cell.get(cell, -1) == _part:
			_part_cells.append(cell)
			in_part[cell] = true

	_blockers.clear()
	_exit = Vector2i.ZERO

	if _part_cells.is_empty():
		return

	var best: Array[Vector2i] = []
	var best_found := false

	for direction in DIRECTIONS:
		var blockers := _get_blockers(direction, in_part)

		if not best_found or blockers.size() < best.size():
			best = blockers
			best_found = true
			_exit = direction

	_blockers = best


func _get_blockers(direction: Vector2i, in_part: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	var is_horizontal := direction.x != 0
	var sign_along := direction.x if is_horizontal else direction.y
	var back_by_line: Dictionary[int, int] = {} # Row (or column) -> the module's rearmost cell along the way out
	var lowest: int = 0
	var highest: int = 0
	var is_first := true

	for cell in _part_cells:
		var line := cell.y if is_horizontal else cell.x
		var along := cell.x if is_horizontal else cell.y

		if not back_by_line.has(line) or along * sign_along < back_by_line[line] * sign_along:
			back_by_line[line] = along

		lowest = along if is_first else mini(lowest, along)
		highest = along if is_first else maxi(highest, along)
		is_first = false

	var slide := highest - lowest + 1 # Cells: after this, the module is clear of its berth

	var blockers: Array[Vector2i] = []

	for cell in _rock.cells:
		if in_part.has(cell):
			continue

		var line := cell.y if is_horizontal else cell.x

		if not back_by_line.has(line):
			continue

		var along := cell.x if is_horizontal else cell.y
		var ahead: int = (along - back_by_line[line]) * sign_along

		if ahead > 0 and ahead <= slide:
			blockers.append(cell)

	return blockers


# What's in the way: plating to peel, or another module to free first (the beam can't peel those).
func _get_blocked_text() -> String:
	for cell in _blockers:
		var part := _get_module_part(_rock, cell)

		if part >= 0:
			return "Parting beam: %s in the way, free it first" % _rock.salvage.get_module_name(part).to_lower()

	return "Parting beam: hull in the way, peel a path"


# The module comes off whole and drifts out along its clear path.
func _free_module() -> void:
	var rock := _rock
	var salvage := rock.salvage
	var cells := _part_cells.duplicate()
	var away := rock.global_transform.basis_xform(Vector2(_exit)).normalized()
	var center := rock.get_part_global_center(cells)
	var module_name := salvage.get_module_name(_part)
	var is_whole := salvage.is_part_complete(rock, _part, cells)
	var condition := salvage.get_part_condition(_part)
	var was_live := rock.is_live
	rock.is_live = false # Careful work: nothing pops
	rock.detach_cells(cells, rock.get_velocity_at(center) + away * free_speed, false)

	if is_instance_valid(rock):
		rock.is_live = was_live

	Fx.spawn_vaporize(PackedVector2Array([center]), -get_forward(), beam_color, rock.linear_velocity if is_instance_valid(rock) else Vector2.ZERO)
	var state := "%d%%" % roundi(condition * 100.0) if is_whole else "cells missing"
	message.emit("Parting beam: %s free (%s)" % [module_name.to_lower(), state])
	_forget_target()


func _peel_plating(delta: float) -> void:
	if not _rock.cells.has(_cell):
		return

	var material_id: int = _rock.cells[_cell]
	var is_salvage := CellMaterials.is_salvage(material_id)

	if material_id != CellMaterials.Id.HULL_PLATE and not is_salvage:
		return

	_plate_timer += delta * get_performance()

	if _plate_timer < plate_time:
		return

	_plate_timer = 0.0
	var at := _rock.get_cell_global_position(_cell)
	var was_live := _rock.is_live
	_rock.is_live = false
	var rock := _rock

	if is_salvage: # Frame salvage: it comes off as a loose piece, for the hold
		var out := (at - rock.get_global_center()).normalized()
		var piece: Array[Vector2i] = [_cell]
		rock.detach_cells(piece, rock.get_velocity_at(at) + out * loose_salvage_speed, false)
	else:
		rock.remove_cell(_cell)

	if is_instance_valid(rock):
		rock.is_live = was_live

	Fx.spawn_vaporize(PackedVector2Array([at]), -get_forward(), Color(0.6, 0.62, 0.66), Vector2.ZERO)


func _draw() -> void:
	if not _is_firing:
		return

	var start := to_local(muzzle.global_position)
	var direction := (to_local(muzzle.global_position + get_forward()) - start).normalized()
	var length := _length

	var flicker := 0.75 + 0.25 * sin(_pulse * 30.0)
	var has_wreck := is_instance_valid(_rock) and _rock.salvage != null
	var color := beam_color if has_wreck else idle_color
	color.a *= flicker
	var end := start + direction * length
	draw_line(start, end, Color(color, color.a * 0.35), beam_width * 3.0)
	draw_line(start, end, color, beam_width)

	if not has_wreck or _part < 0:
		return

	_draw_cells(_part_cells, Color(mark_color, 0.18))
	var blink := 0.6 + 0.4 * sin(_pulse * 8.0)
	_draw_cells(_blockers, Color(blocker_color, blocker_color.a * blink))

	var is_free := _part_cells.size() >= _rock.cells.size() # A module already off the hull

	if _blockers.is_empty() and _exit != Vector2i.ZERO and not _part_cells.is_empty() and not is_free:
		_draw_exit_arrow()

	# Progress: a ring closing around the beam's end
	var radius := 7.0
	draw_arc(end, radius, 0.0, TAU, 24, Color(mark_color, 0.25), 1.0)
	draw_arc(end, radius, -PI / 2.0, -PI / 2.0 + TAU * progress, 24, mark_color, 2.0)


# Squares over the rock's cells, turned with the rock.
func _draw_cells(cells: Array[Vector2i], color: Color) -> void:
	if cells.is_empty():
		return

	var half := _rock.cell_size * 0.5
	var basis_x := to_local(_rock.global_position + _rock.global_transform.x.normalized() * half) - to_local(_rock.global_position)
	var basis_y := to_local(_rock.global_position + _rock.global_transform.y.normalized() * half) - to_local(_rock.global_position)

	for cell in cells:
		var center := to_local(_rock.get_cell_global_position(cell))
		var corners := PackedVector2Array([center - basis_x - basis_y, center + basis_x - basis_y, center + basis_x + basis_y, center - basis_x + basis_y])
		draw_colored_polygon(corners, color)


# A clear way out: an arrow from the module's centre, along the path it will take.
func _draw_exit_arrow() -> void:
	var center := _rock.get_part_global_center(_part_cells)
	var away := _rock.global_transform.basis_xform(Vector2(_exit)).normalized()
	var from := to_local(center)
	var tip := to_local(center + away * 28.0)
	var side := (tip - from).normalized().orthogonal() * 4.0
	var back := tip - (tip - from).normalized() * 6.0
	var color := Color(mark_color, 0.8)
	draw_line(from, tip, color, 2.0)
	draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), color)
