@tool
class_name TexelHullArt
extends HullArt

# The hulls that are first rasterised on the 2 px texel grid, then drawn as horizontal runs (_flush),
# instead of being drawn shape by shape like the older hulls. Slanted edges come out as clean steps,
# and paint, barring and edge light can be set texel by texel. The Kestrel hulls use it.
# A hull fills _canvas with _raster, _paint, _shade, _grime, _fill and friends in its _draw(),
# then calls _flush() once. Anything drawn after _flush() goes on top of the canvas.

@export var intake: Area2D # The hangar's hold. Its rectangle shape is the mouth
@export var grime_density: float = 150.0 # Texels of paint per grime texel

var _canvas: Dictionary[Vector2i, Color] = {} # Texel -> colour, before _flush()


# The texels of one rasterised polygon. border: the ones on its edge, drawn in the outline colour.
class TexelShape:
	var mask: Dictionary[Vector2i, bool] = {}
	var border: Dictionary[Vector2i, bool] = {}


# Same answer as Hangar.get_hold_rect(), in the editor too (Hangar isn't a @tool script).
func _get_hold_rect() -> Rect2:
	if intake == null:
		return Rect2()

	for child in intake.get_children():
		var collision := child as CollisionShape2D

		if collision == null:
			continue

		var rectangle := collision.shape as RectangleShape2D

		if rectangle != null:
			var center := intake.position + collision.position
			return Rect2(center - rectangle.size * 0.5, rectangle.size)

	return Rect2()


# --- Texel canvas


# Fills the polygon's texels (centre inside): outline on its edge, fill_color inside.
func _raster(points: PackedVector2Array, fill_color: Color) -> TexelShape:
	var shape := TexelShape.new()
	var bounds := Rect2(points[0], Vector2.ZERO)

	for point in points:
		bounds = bounds.expand(point)

	var from := _to_texel(bounds.position) - Vector2i.ONE
	var to := _to_texel(bounds.end) + Vector2i.ONE

	for ty in range(from.y, to.y + 1):
		for tx in range(from.x, to.x + 1):
			var texel := Vector2i(tx, ty)

			if Geometry2D.is_point_in_polygon(_get_center(texel), points):
				shape.mask[texel] = true

	for texel in shape.mask:
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if not shape.mask.has(texel + step):
				shape.border[texel] = true
				break

	for texel in shape.mask:
		_canvas[texel] = outline_color if shape.border.has(texel) else fill_color

	return shape


# Repaints the inside of a shape. paint(centre, current colour) -> new colour.
func _paint(shape: TexelShape, paint: Callable) -> void:
	for texel in shape.mask:
		if not shape.border.has(texel):
			_canvas[texel] = paint.call(_get_center(texel), _canvas[texel])


# Light top edge, dark bottom edge, like every plate.
func _shade(shape: TexelShape) -> void:
	for texel in shape.mask:
		if shape.border.has(texel):
			continue

		if shape.border.has(texel + Vector2i.UP):
			_canvas[texel] = _canvas[texel].lightened(0.2)
		elif shape.border.has(texel + Vector2i.DOWN):
			_canvas[texel] = _canvas[texel].darkened(0.3)


func _grime(shape: TexelShape) -> void:
	if grime_colors.is_empty():
		return

	var inside: Array[Vector2i] = []

	for texel in shape.mask:
		if not shape.border.has(texel):
			inside.append(texel)

	if inside.is_empty():
		return

	for i in int(inside.size() / grime_density):
		var texel := inside[_rng.randi_range(0, inside.size() - 1)]
		_canvas[texel] = grime_colors[_rng.randi_range(0, grime_colors.size() - 1)]


# Every texel whose centre is in the rectangle.
func _fill(rect: Rect2, color: Color) -> void:
	var from := _to_texel(rect.position) - Vector2i.ONE
	var to := _to_texel(rect.end) + Vector2i.ONE

	for ty in range(from.y, to.y + 1):
		for tx in range(from.x, to.x + 1):
			var texel := Vector2i(tx, ty)
			var center := _get_center(texel)

			if center.x >= rect.position.x and center.x < rect.end.x and center.y >= rect.position.y and center.y < rect.end.y:
				_canvas[texel] = color


# Outline, fill, light top edge, dark bottom edge, rivets if asked.
func _raster_plate(rect: Rect2, color: Color, rivets: bool) -> void:
	_fill(rect, outline_color)
	var inner := rect.grow(-TEXEL)
	_fill(inner, color)
	_fill(Rect2(inner.position, Vector2(inner.size.x, TEXEL)), color.lightened(0.2))
	_fill(Rect2(inner.position.x, inner.end.y - TEXEL, inner.size.x, TEXEL), color.darkened(0.3))

	if not rivets or inner.size.y < TEXEL * 4.0:
		return

	var x := inner.position.x + TEXEL

	while x < inner.end.x - TEXEL:
		_fill(Rect2(x, inner.position.y + TEXEL, TEXEL, TEXEL), color.darkened(0.35))
		_fill(Rect2(x, inner.end.y - TEXEL * 2.0, TEXEL, TEXEL), color.darkened(0.35))
		x += TEXEL * 4.0


# An engine bell from mount_x (where it meets the hull) back to the thruster at exit, with ribs and a
# dark mouth. The bell points toward -x, like every main engine.
func _raster_bell_at(mount_x: float, exit: Vector2, mount_half_width: float, exit_half_width: float) -> void:
	var y := exit.y
	_raster(PackedVector2Array([
		Vector2(mount_x, y - mount_half_width),
		Vector2(exit.x, y - exit_half_width),
		Vector2(exit.x, y + exit_half_width),
		Vector2(mount_x, y + mount_half_width),
	]), engine_color)

	var length := mount_x - exit.x
	var x := mount_x - TEXEL * 2.0

	while x > exit.x + TEXEL:
		var half := lerpf(mount_half_width, exit_half_width, (mount_x - x) / length) - TEXEL
		_fill(Rect2(x, y - half, TEXEL, half * 2.0), engine_color.lightened(0.15))
		x -= TEXEL * 3.0

	_fill(Rect2(exit.x, y - exit_half_width + TEXEL, TEXEL * 2.0, exit_half_width * 2.0 - TEXEL * 2.0), engine_inside_color)


# Draws the canvas: one rect per run of same-coloured texels on a row.
func _flush() -> void:
	var texels := _canvas.keys()
	texels.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or a.y == b.y and a.x < b.x)

	var i := 0

	while i < texels.size():
		var start: Vector2i = texels[i]
		var color: Color = _canvas[start]
		var length := 1

		while i + length < texels.size():
			var next: Vector2i = texels[i + length]

			if next.y != start.y or next.x != start.x + length or _canvas[next] != color:
				break

			length += 1

		draw_rect(Rect2(Vector2(start) * TEXEL, Vector2(length * TEXEL, TEXEL)), color)
		i += length


func _to_texel(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / TEXEL), floori(point.y / TEXEL))


func _get_center(texel: Vector2i) -> Vector2:
	return (Vector2(texel) + Vector2(0.5, 0.5)) * TEXEL


# --- Helpers


func _mirrored(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()

	for point in points:
		out.append(Vector2(point.x, -point.y))

	return out


# Points from a (excluded) to b (included), with a tooth pushed out by `offset` halfway along each step.
func _get_teeth(a: Vector2, b: Vector2, count: int, offset: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()

	for i in count:
		out.append(a.lerp(b, (i + 0.5) / count) + offset)
		out.append(a.lerp(b, float(i + 1) / count))

	return out
