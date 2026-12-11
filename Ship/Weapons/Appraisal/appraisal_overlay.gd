class_name AppraisalOverlay
extends Node2D

# Outlines the modules of every appraised wreck and its pieces (Asteroid.APPRAISED_GROUP), each in
# its condition's colour (WreckSalvage.get_condition_color). One overlay for the whole world, in
# world space, created by the first appraisal scanner (ensure()). It stays when the scanner is
# swapped out: what was appraised stays appraised.
# The outline of a body is worked out again only when its cells change (cell count), then drawn
# each frame with the body's transform.

const LINE_WIDTH: float = 1.0
const SHADOW := Color(0.0, 0.0, 0.0, 0.55)

static var _instance: AppraisalOverlay

var _time: float = 0.0
var _outlines: Dictionary[int, Dictionary] = {} # Rock instance id -> { "count": cell count, "lines": Array of [Color, PackedVector2Array] }


static func ensure(tree: SceneTree) -> void:
	if is_instance_valid(_instance):
		return

	_instance = AppraisalOverlay.new()
	tree.current_scene.add_child.call_deferred(_instance)


func _ready() -> void:
	z_index = 3
	top_level = true


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var seen: Dictionary[int, bool] = {}
	var pulse := 0.75 + 0.25 * sin(_time * 3.0)

	for node in get_tree().get_nodes_in_group(Asteroid.APPRAISED_GROUP):
		var rock := node as Asteroid

		if rock == null or rock.salvage == null or rock.cells.is_empty():
			continue

		var id := rock.get_instance_id()
		seen[id] = true
		var outline := _get_outline(rock, id)
		draw_set_transform_matrix(rock.global_transform)

		for line: Array in outline.lines:
			var color: Color = line[0]
			var segments: PackedVector2Array = line[1]
			draw_multiline(segments, SHADOW, LINE_WIDTH + 1.0)
			draw_multiline(segments, Color(color, color.a * pulse), LINE_WIDTH)

	draw_set_transform_matrix(Transform2D.IDENTITY)

	for id in _outlines.keys():
		if not seen.has(id):
			_outlines.erase(id)


# Each module's edge: the sides of its cells that don't touch another cell of the same module.
func _get_outline(rock: Asteroid, id: int) -> Dictionary:
	var cached: Dictionary = _outlines.get(id, {})

	if cached.get("count", -1) == rock.cells.size():
		return cached

	var salvage := rock.salvage
	var parts := salvage.get_parts_in(rock)
	var lines: Array = []
	var size := rock.cell_size

	for part in parts:
		if salvage.get_module_info(part).kind < 0:
			continue

		var color := WreckSalvage.get_condition_color(salvage.get_part_condition(part), salvage.is_part_complete(rock, part, parts[part]))
		color.a = 0.9
		var in_part: Dictionary[Vector2i, bool] = {}

		for cell: Vector2i in parts[part]:
			in_part[cell] = true

		var segments := PackedVector2Array()

		for cell: Vector2i in parts[part]:
			var corner := Vector2(cell) * size
			# Cells sit at cell * size in the rock's space, like the collision rectangles
			if not in_part.has(cell + Vector2i.UP):
				segments.append_array([corner, corner + Vector2(size, 0.0)])

			if not in_part.has(cell + Vector2i.DOWN):
				segments.append_array([corner + Vector2(0.0, size), corner + Vector2(size, size)])

			if not in_part.has(cell + Vector2i.LEFT):
				segments.append_array([corner, corner + Vector2(0.0, size)])

			if not in_part.has(cell + Vector2i.RIGHT):
				segments.append_array([corner + Vector2(size, 0.0), corner + Vector2(size, size)])

		lines.append([color, segments])

	cached = { "count": rock.cells.size(), "lines": lines }
	_outlines[id] = cached
	return cached
