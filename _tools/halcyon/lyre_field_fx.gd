@tool
extends "res://_tools/halcyon/lyre_hull_mockup.gd"

# MOCKUP. The Lyre's drones at work, drawn over the field on the same texel grid: a cutter pair at
# the two ends of a beam (straight or lasso), the kerf behind the cut, sparks at its front, and
# fetchers on their way. Place this node at the world origin, unrotated: all points are global.

const BEAM_CORE := Color("fff3dc")
const BEAM_GLOW := Color(0.91, 0.63, 0.49, 0.38)
const KERF := Color(0.03, 0.02, 0.04)

var beam: PackedVector2Array = PackedVector2Array() # The cut's path, drone to drone
var progress: float = 0.5 # Share of the path already cut
var fetchers: Array[Dictionary] = [] # { "at": Vector2, "chunk": bool }
var chunk_color: Color = Color(0.42, 0.4, 0.44)


func _draw() -> void:
	_rng.seed = 11
	_canvas.clear()

	if beam.size() >= 2:
		_draw_beam()

	for fetcher in fetchers:
		var at: Vector2 = fetcher["at"]

		if fetcher["chunk"]:
			var chunk := _raster(_circle(at + Vector2(0, 9), 6.0, 7), chunk_color)
			_shade(chunk)

		_draw_fetcher(at, false)

	_flush()


func _draw_beam() -> void:
	var dense := _resample(beam, TEXEL * 0.5)
	var cut_to := int(dense.size() * progress)

	# Glow on both sides, then the kerf (its dark lips) on the part already cut, then the core
	for i in dense.size():
		var normal := _normal_at(dense, i)
		_set_texel(dense[i] + normal * TEXEL, BEAM_GLOW)
		_set_texel(dense[i] - normal * TEXEL, BEAM_GLOW)

	for i in cut_to:
		var normal := _normal_at(dense, i)
		_set_texel(dense[i] + normal * TEXEL * 1.5, KERF)
		_set_texel(dense[i] - normal * TEXEL * 1.5, KERF)

	for i in dense.size():
		_set_texel(dense[i], BEAM_CORE)

	# Sparks where the beam is biting
	var front := dense[clampi(cut_to, 0, dense.size() - 1)]

	for i in 9:
		var offset := Vector2(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9))
		_set_texel(front + offset, IVORY if i % 2 == 0 else ROSE)

	_draw_cutter(beam[0], beam[1] - beam[0])
	_draw_cutter(beam[beam.size() - 1], beam[beam.size() - 2] - beam[beam.size() - 1])


# The polyline, one point every `step` px.
func _resample(line: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array([line[0]])

	for i in line.size() - 1:
		var length := line[i].distance_to(line[i + 1])
		var count := maxi(ceili(length / step), 1)

		for s in range(1, count + 1):
			out.append(line[i].lerp(line[i + 1], float(s) / count))

	return out
