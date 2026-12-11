extends HullArt

# Dev tool (early_hull_preview only): extra shapes drawn in the hulls' pixel language, to try hull
# ideas before a real hull script exists. Each item is a Dictionary with a "kind":
# - "plate": { rect, color, bands?, window? }
# - "girder": { rect } an open frame with cross braces, nothing inside
# - "cable": { from, to } a tow line
# - "bell": { mount_x, exit, mount_half, exit_half } an extra engine bell
# - "seam": { from, to } a line of weld beads

var items: Array[Dictionary] = []


func _draw() -> void:
	_rng.seed = grime_seed

	for item in items:
		match item["kind"]:
			"plate":
				_draw_extra_plate(item)
			"girder":
				_draw_girder(item["rect"])
			"cable":
				_draw_cable(item["from"], item["to"])
			"bell":
				_draw_bell(item["mount_x"], item["exit"], item["mount_half"], item["exit_half"])
			"seam":
				_draw_seam(item["from"], item["to"])


func _draw_extra_plate(item: Dictionary) -> void:
	var rect: Rect2 = item["rect"]
	_draw_plate(rect, item["color"])

	if item.get("bands", false):
		var x := rect.position.x + TEXEL * 4.0

		while x < rect.end.x - TEXEL * 3.0:
			draw_rect(Rect2(x, rect.position.y, TEXEL * 2.0, rect.size.y), outline_color)
			draw_rect(Rect2(x, rect.position.y + TEXEL, TEXEL, rect.size.y - TEXEL * 2.0), pipe_color)
			x += TEXEL * 10.0

	if item.get("window", false):
		var y := rect.position.y + TEXEL * 2.0
		var x := rect.position.x + TEXEL * 3.0

		while x < rect.end.x - TEXEL * 5.0:
			draw_rect(Rect2(x, y, TEXEL * 3.0, TEXEL * 3.0), glass_dark_color)
			draw_rect(Rect2(x + TEXEL, y + TEXEL, TEXEL, TEXEL), glass_color)
			x += TEXEL * 4.0


# Two rails along the long sides, ribs across, and an X in each bay, stepped on the texel grid.
func _draw_girder(rect: Rect2) -> void:
	var bay := TEXEL * 10.0
	var rails := [rect.position.y, rect.end.y - TEXEL * 3.0]

	for y: float in rails:
		draw_rect(Rect2(rect.position.x, y, rect.size.x, TEXEL * 3.0), outline_color)
		draw_rect(Rect2(rect.position.x, y + TEXEL, rect.size.x, TEXEL), pipe_color)

	var x := rect.position.x

	while x <= rect.end.x - TEXEL * 3.0:
		draw_rect(Rect2(x, rect.position.y, TEXEL * 3.0, rect.size.y), outline_color)
		draw_rect(Rect2(x + TEXEL, rect.position.y + TEXEL, TEXEL, rect.size.y - TEXEL * 2.0), pipe_dark_color)

		if x + bay <= rect.end.x:
			_draw_stepped(Vector2(x + TEXEL * 2.0, rect.position.y + TEXEL * 2.0), Vector2(x + bay, rect.end.y - TEXEL * 2.0))
			_draw_stepped(Vector2(x + TEXEL * 2.0, rect.end.y - TEXEL * 2.0), Vector2(x + bay, rect.position.y + TEXEL * 2.0))

		x += bay


func _draw_stepped(from: Vector2, to: Vector2) -> void:
	var steps := int(maxf(absf(to.x - from.x), absf(to.y - from.y)) / TEXEL)

	for i in steps + 1:
		var point := from.lerp(to, float(i) / maxf(steps, 1))
		var cell := (point / TEXEL).floor() * TEXEL
		draw_rect(Rect2(cell, Vector2(TEXEL, TEXEL)), pipe_dark_color)


func _draw_cable(from: Vector2, to: Vector2) -> void:
	var steps := int(from.distance_to(to) / TEXEL)

	for i in steps + 1:
		var point := from.lerp(to, float(i) / maxf(steps, 1))
		var cell := (point / TEXEL).floor() * TEXEL
		draw_rect(Rect2(cell - Vector2(TEXEL, TEXEL) * 0.5, Vector2(TEXEL, TEXEL) * 2.0), outline_color)

	for i in steps + 1:
		var point := from.lerp(to, float(i) / maxf(steps, 1))
		var cell := (point / TEXEL).floor() * TEXEL
		draw_rect(Rect2(cell, Vector2(TEXEL, TEXEL)), stripe_color if i % 6 < 3 else pipe_color)


func _draw_seam(from: Vector2, to: Vector2) -> void:
	var steps := int(from.distance_to(to) / (TEXEL * 2.0))

	for i in steps + 1:
		var point := from.lerp(to, float(i) / maxf(steps, 1))
		var cell := (point / TEXEL).floor() * TEXEL
		draw_rect(Rect2(cell, Vector2(TEXEL, TEXEL)), primer_color if i % 2 == 0 else primer_color.darkened(0.4))
