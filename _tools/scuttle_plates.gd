extends "res://_tools/early_hull_plates.gd"

# Dev tool (scuttle_preview only): the early_hull_plates shapes, plus round tanks.
# - "capsule": { rect, color, vertical?, band_every? } a tank with rounded ends. Horizontal: the
#   ends are on the left and right (the axis runs along the ship). Vertical: across the ship.
# - "disc": { center, radius, color } a spherical tank seen from above
# - "poly": { points, color, grime_rect? } any outline shape, for hulls that aren't boxes
# - "hazard": { rect } yellow and black blocks along the rect's long side
# - "speckle": { rect, colors, count } random texels: dirt, flaking paint, scorch
# - "streak": { from, length, color } a rust run, one texel wide, broken in places
# - "nozzles": {} the thruster housings (the main engine skipped: draw its bell as a "bell")


# One pass in list order (not the parent's pass, then ours), so items stack the way they're listed.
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
			"capsule":
				_draw_capsule(item["rect"], item["color"], item.get("vertical", false), item.get("band_every", 0.0))
			"disc":
				_draw_disc(item["center"], item["radius"], item["color"])
			"poly":
				_draw_poly(item["points"], item["color"], item.get("grime_rect", Rect2()))
			"hazard":
				_draw_hazard(item["rect"])
			"speckle":
				_draw_speckle(item["rect"], item["colors"], item["count"])
			"streak":
				_draw_streak(item["from"], item["length"], item["color"])
			"nozzles":
				_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return thruster.name != "Back Main"


func _draw_speckle(rect: Rect2, colors: Array, count: int) -> void:
	var columns := int(rect.size.x / TEXEL)
	var rows := int(rect.size.y / TEXEL)

	for i in count:
		var cell := Vector2(_rng.randi_range(0, columns - 1), _rng.randi_range(0, rows - 1))
		var color: Color = colors[_rng.randi_range(0, colors.size() - 1)]
		draw_rect(Rect2(rect.position + cell * TEXEL, Vector2(TEXEL, TEXEL)), color)


# Runs toward +y (the bottom of the screen in the previews), thinning out.
func _draw_streak(from: Vector2, length: float, color: Color) -> void:
	var start := (from / TEXEL).floor() * TEXEL
	var steps := int(length / TEXEL)

	for i in steps:
		if _rng.randf() < float(i) / steps * 0.7:
			continue

		draw_rect(Rect2(start + Vector2(0, i * TEXEL), Vector2(TEXEL, TEXEL)), color.darkened(float(i) / steps * 0.3))


func _draw_poly(points: PackedVector2Array, color: Color, grime_rect: Rect2) -> void:
	draw_colored_polygon(points, color)
	var closed := points.duplicate()
	closed.append(points[0])
	draw_polyline(closed, outline_color, TEXEL)

	if grime_rect.has_area():
		_draw_grime(grime_rect, int(grime_rect.get_area() / 120.0))


func _draw_hazard(rect: Rect2) -> void:
	draw_rect(rect.grow(TEXEL), outline_color)
	var along_x := rect.size.x >= rect.size.y
	var length := rect.size.x if along_x else rect.size.y
	var step := TEXEL * 3.0
	var t := 0.0

	while t < length:
		var block := minf(step, length - t)
		var color := stripe_color if int(t / step) % 2 == 0 else stripe_dark_color
		var cell := Rect2(rect.position.x + t, rect.position.y, block, rect.size.y) if along_x else Rect2(rect.position.x, rect.position.y + t, rect.size.x, block)
		draw_rect(cell, color)
		t += step


# Rows of texels across the tank's short side. Each row is cut back at both ends to make the round
# caps, shaded light on top and dark underneath like the plates. Bands (rings) every band_every px.
func _draw_capsule(rect: Rect2, color: Color, vertical: bool, band_every: float) -> void:
	_draw_capsule_rows(rect.grow(TEXEL), outline_color, vertical, false)
	_draw_capsule_rows(rect, color, vertical, true)

	if band_every <= 0.0:
		return

	var length := rect.size.y if vertical else rect.size.x
	var radius := (rect.size.x if vertical else rect.size.y) * 0.5
	var along := radius

	while along < length - radius:
		var band := Rect2(rect.position.x, rect.position.y + along, rect.size.x, TEXEL * 2.0) if vertical else Rect2(rect.position.x + along, rect.position.y, TEXEL * 2.0, rect.size.y)
		draw_rect(band, outline_color)
		var shine := Rect2(band.position.x + TEXEL, band.position.y, band.size.x - TEXEL * 2.0, TEXEL) if vertical else Rect2(band.position.x, band.position.y + TEXEL, TEXEL, band.size.y - TEXEL * 2.0)
		draw_rect(shine, pipe_color)
		along += band_every


func _draw_capsule_rows(rect: Rect2, color: Color, vertical: bool, shaded: bool) -> void:
	var length := rect.size.y if vertical else rect.size.x
	var width := rect.size.x if vertical else rect.size.y
	var radius := width * 0.5
	var rows := int(width / TEXEL)

	for row in rows:
		var offset := row * TEXEL + TEXEL * 0.5 - radius
		var inset := radius - sqrt(maxf(radius * radius - offset * offset, 0.0))
		inset = floorf(inset / TEXEL) * TEXEL
		var row_color := color

		if shaded:
			var t := float(row) / maxf(rows - 1, 1)

			if t < 0.2:
				row_color = color.lightened(0.2)
			elif t > 0.75:
				row_color = color.darkened(0.3)

		if vertical:
			draw_rect(Rect2(rect.position.x + row * TEXEL, rect.position.y + inset, TEXEL, length - inset * 2.0), row_color)
		else:
			draw_rect(Rect2(rect.position.x + inset, rect.position.y + row * TEXEL, length - inset * 2.0, TEXEL), row_color)

	if shaded:
		_draw_grime(rect.grow(-radius * 0.5), int(rect.get_area() / 160.0))


func _draw_disc(center: Vector2, radius: float, color: Color) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_capsule_rows(rect.grow(TEXEL), outline_color, false, false)
	_draw_capsule_rows(rect, color, false, true)

	# Hot spot, upper left, and a weld ring around the equator
	draw_rect(Rect2(center + Vector2(-radius * 0.5, -radius * 0.55), Vector2(TEXEL * 2.0, TEXEL)), color.lightened(0.45))
	draw_rect(Rect2(center.x - radius + TEXEL, center.y, radius * 2.0 - TEXEL * 2.0, TEXEL), color.darkened(0.45))
