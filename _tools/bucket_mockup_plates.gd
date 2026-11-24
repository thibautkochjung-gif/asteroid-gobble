extends HullArt

# Dev tool (bucket_mini_preview only): extra plates drawn with the hull's own pixel language, to try
# hull shapes before ShipHull can draw them. Each plate: { "rect": Rect2, "color": Color,
# "window": bool, "bands": bool }.

var plates: Array[Dictionary] = []


func _draw() -> void:
	_rng.seed = grime_seed

	for plate in plates:
		var rect: Rect2 = plate["rect"]
		_draw_plate(rect, plate["color"])

		if plate.get("bands", false):
			_draw_bands(rect)

		if plate.get("window", false):
			_draw_windows(rect)


# Two straps across a tank.
func _draw_bands(rect: Rect2) -> void:
	var x := rect.position.x + TEXEL * 6.0

	while x < rect.end.x - TEXEL * 3.0:
		draw_rect(Rect2(x, rect.position.y, TEXEL * 2.0, rect.size.y), outline_color)
		draw_rect(Rect2(x, rect.position.y + TEXEL, TEXEL, rect.size.y - TEXEL * 2.0), pipe_color)
		x += TEXEL * 12.0


# A strip of windows along both long edges.
func _draw_windows(rect: Rect2) -> void:
	for y: float in [rect.position.y + TEXEL * 2.0, rect.end.y - TEXEL * 5.0]:
		var x := rect.position.x + TEXEL * 3.0

		while x < rect.end.x - TEXEL * 5.0:
			draw_rect(Rect2(x, y, TEXEL * 3.0, TEXEL * 3.0), glass_dark_color)
			draw_rect(Rect2(x + TEXEL, y + TEXEL, TEXEL, TEXEL), glass_color)
			x += TEXEL * 4.0
