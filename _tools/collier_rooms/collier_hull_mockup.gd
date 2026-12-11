@tool
extends CollierHull

# Dev tool: the Collier hull art with the few hard-coded stern and body details made relative,
# so collier_rooms_capture.gd can stretch and widen the hull. Not used in the game.

@export var tallies_at: Vector2 = Vector2(-120, 60)

var _dx: float = 0.0


func _draw_stern() -> void:
	_dx = stern_points[0].x + 292.0
	var top := stern_points[1].y
	var bottom := stern_points[3].y
	var shape := _raster(stern_points, hull_color)
	_paint(shape, _get_stern_paint)
	_shade(shape)
	_grime(shape)

	for texel in shape.mask:
		if shape.border.has(texel):
			continue

		if _get_center(texel).x < engine_mount_x + 14.0 and _rng.randf() < 0.35:
			_canvas[texel] = heat_colors[_rng.randi_range(0, heat_colors.size() - 1)]

	_raster_plate(Rect2(-244 + _dx, top + 6.0, 40, 18), patch_color, true)
	_raster_plate(Rect2(-244 + _dx, bottom - 24.0, 40, 18), patch_color, true)
	_raster_plate(Rect2(-284 + _dx, bottom - 30.0, 28, 14), primer_color, false)

	for y: float in [-48.0, -40.0, 38.0, 46.0]:
		_fill(Rect2(-240 + _dx, y, 30, TEXEL), outline_color)

	_draw_iff_panel(iff_panel_rect)


func _get_stern_paint(at: Vector2, current: Color) -> Color:
	if at.x >= -262.0 + _dx and at.x < -252.0 + _dx:
		return band_color

	return current


func _draw_body() -> void:
	var shape := _raster(body_points, hull_color)
	_paint(shape, _get_body_paint)
	_shade(shape)
	_grime(shape)

	var bounds := Rect2(body_points[0], Vector2.ZERO)

	for point in body_points:
		bounds = bounds.expand(point)

	_draw_pipe(bounds.position.x + 4.0, bounds.end.x - 4.0, pipe_y)
	_draw_iff_mast(iff_mast_at)
	_stencil(iff_mast_at + Vector2(-14, 12), "IFF", bone_color.darkened(0.2), 1.0)
	_draw_tallies(tallies_at, 5, 12)
