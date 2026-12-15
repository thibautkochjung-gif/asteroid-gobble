class_name DropMap
extends Control

# The undock map: the belt seen from above (depth to the right), the mothership's route for the
# next run, and the survey's estimate of where the valuable ore is, drawn as contour bands.
# The player clicks anywhere to pick a drop point. The route leg nearest to it is used, being the
# cheapest (DropQuote).
#
# The survey estimate comes from the same belt the field will build (BeltSettings, BeltSampler),
# shifted and blurred by the survey's error: the office's cartography upgrades sharpen it
# (GameState.chart_level: Mk II and Mk III are the belt's survey levels 1 and 2, Mk IV adds a filter
# that draws one ore's concentration in its own colour).
# Prospectors' tips the player bought are marked where they point.
# Layers: this node draws the background and the depth grid, the Survey child the contour bands
# (survey_contours.gdshader), the Overlay child the route, the pin and the legends.

signal point_picked(km: Vector2)
signal clicked # The player clicked a point (point_picked also comes from pick() in code)

const STATION_KM: float = 4.0 # Width of the station's strip, left of depth 0
const RULER_HEIGHT: float = 20.0 # px, depth labels along the top
const RIGHT_MARGIN_KM: float = 8.0 # Room for the last depth label
const SURVEY_FINE_BLUR: float = 4.0 # km. Surveys sharper than this are sampled at 2 pixels per km, the others at 1
const SURVEY_DISPLAY_PER_KM: float = 4.0 # Pixels per km of the texture the shader draws
const VALUE_CURVE: float = 0.5 # Values are shown as (value / max) ^ this. Under 1: the shallow belt's levels still show, the deep belt being worth far more. Was 0.85 for a 100 km belt
const MAX_ZOOM_IN: float = 2.0 # The closest view: this many times the "fills the height" zoom
const ZOOM_STEP: float = 1.15 # Per mouse wheel notch
const PICK_MARGIN: float = 40.0 # px. A pick closer than this to the edge scrolls the view to it
const GRID_STEP_KM: int = 10
const LABEL_MIN_GAP: float = 56.0 # px between depth labels: they go every 10, 25, 50 or 100 km, whichever fits
const BACKGROUND := Color(0.016, 0.03, 0.022)
const GRID := Color(0.07, 0.11, 0.08)
const ROUTE_COLOR := HubStyle.TEXT
const TRANSFER_COLOR := HubStyle.BAD # The hop from the route to the drop point, like the drop point itself
const SURVEY_SHADER: Shader = preload("res://Hub/DropMap/survey_contours.gdshader")
const CHART_NAMES: Array[String] = ["Survey chart Mk I", "Survey chart Mk II", "Deep survey Mk III", "Assay overlay Mk IV"]
const ASSAY_LEVEL: int = 3 # The chart level (Mk IV) with the ore filter
const LEGEND_HEIGHT: float = 84.0 # px
const FILTER_HEIGHT: float = 26.0 # px

# The last survey textures: building them takes a fraction of a second, and the panel is opened
# again and again before a run. The value first, then one per valuable ore (Mk IV only).
static var _cached_layers: Array[ImageTexture] = []
static var _cached_key := Vector3i(-1, -1, -1) # (run seed, survey level, 1 with the ore layers)
static var _ore_filter: int = -1 # The ore the map shows on its own (CellMaterials.Id). -1: the value. Kept between openings

var route: BeltRoute
var run_seed: int = 0
var survey_level: int = 0 # The belt's survey level the chart shows. 0 = the station's basic survey
var chart_level: int = 0 # GameState.chart_level when the map was set up
var picked := Vector2.ZERO # km
var has_pick: bool = false

var _belt: BeltSettings
var _scale := Vector2.ONE # px per km. Same on both axes: the map is never stretched
var _origin := Vector2.ZERO # px of the belt point (0, 0)
var _zoom: float = 0.0 # px per km. 0 = not laid out yet
var _view_center := Vector2.ZERO # km, the belt point in the middle of the view
var _has_view: bool = false
var _is_panning: bool = false
var _hover := Vector2.ZERO # km
var _has_hover: bool = false
var _survey: TextureRect
var _overlay: Control
var _filters: HBoxContainer # Mk IV: which layer the survey shows


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	_belt = GameState.ECONOMY.belt

	_survey = TextureRect.new()
	_survey.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_survey.stretch_mode = TextureRect.STRETCH_SCALE
	_survey.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_survey.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_survey)

	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)

	mouse_exited.connect(_on_mouse_exited)


func setup(belt_route: BeltRoute, seed_value: int) -> void:
	route = belt_route
	run_seed = seed_value
	chart_level = GameState.chart_level
	survey_level = mini(chart_level, _belt.survey_levels.size() - 1)

	if _has_ore_filter() and _filters == null:
		_make_filters()

	if _filters != null:
		_filters.visible = _has_ore_filter()

	_build_survey()
	_layout()


func pick(km: Vector2) -> void:
	picked = _clamp_to_belt(km)
	has_pick = true

	if _has_view and not _get_room().grow(-PICK_MARGIN).has_point(km_to_px(picked)):
		_view_center = picked
		_apply_view()

	_overlay.queue_redraw()
	point_picked.emit(picked)


func km_to_px(km: Vector2) -> Vector2:
	return _origin + km * _scale


func px_to_km(px: Vector2) -> Vector2:
	return (px - _origin) / _scale


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion

	if motion != null:
		if _is_panning:
			_view_center -= motion.relative / _zoom
			_apply_view()

		_hover = _clamp_to_belt(px_to_km(motion.position))
		_has_hover = true
		_overlay.queue_redraw()
		return

	var button := event as InputEventMouseButton

	if button == null:
		return

	match button.button_index:
		MOUSE_BUTTON_LEFT:
			if button.pressed:
				pick(px_to_km(button.position))
				clicked.emit()
				accept_event()
		MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
			_is_panning = button.pressed
			mouse_default_cursor_shape = Control.CURSOR_DRAG if _is_panning else Control.CURSOR_CROSS
			accept_event()
		MOUSE_BUTTON_WHEEL_UP:
			if button.pressed:
				_zoom_at(button.position, ZOOM_STEP)
				accept_event()
		MOUSE_BUTTON_WHEEL_DOWN:
			if button.pressed:
				_zoom_at(button.position, 1.0 / ZOOM_STEP)
				accept_event()


func _on_mouse_exited() -> void:
	_has_hover = false
	_is_panning = false
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	_overlay.queue_redraw()


# --- Layout


# One scale for both axes. The belt is about 4 times deeper than wide: the map opens zoomed so the
# belt fills the height, centred on the drop point, and the player scrolls along the depth (right
# or middle drag) and zooms with the wheel, out to the whole belt.
func _layout() -> void:
	if size.x <= 0.0 or size.y <= RULER_HEIGHT:
		return

	if not _has_view:
		_has_view = true
		_zoom = _get_fill_zoom()
		_view_center = picked if has_pick else Vector2(_belt.depth_km * 0.25, 0.0)

	_apply_view()


# Where the belt is drawn: under the ruler.
func _get_room() -> Rect2:
	return Rect2(0.0, RULER_HEIGHT, size.x, size.y - RULER_HEIGHT)


# The map's content in km: the station's strip, the belt, room for the last depth label.
func _get_span() -> Rect2:
	return Rect2(-STATION_KM, -_belt.width_km * 0.5, STATION_KM + _belt.depth_km + RIGHT_MARGIN_KM, _belt.width_km)


func _get_fit_zoom() -> float:
	var room := _get_room()
	var span := _get_span()
	return minf(room.size.x / span.size.x, room.size.y / span.size.y)


func _get_fill_zoom() -> float:
	return _get_room().size.y / _get_span().size.y


func _zoom_at(at: Vector2, factor: float) -> void:
	var km := px_to_km(at)
	_zoom *= factor
	_clamp_zoom()
	var origin := at - km * _zoom
	_view_center = (_get_room().get_center() - origin) / _zoom
	_apply_view()


func _clamp_zoom() -> void:
	var fit := _get_fit_zoom()
	_zoom = clampf(_zoom, fit, maxf(_get_fill_zoom(), fit) * MAX_ZOOM_IN)


# Places the content around _view_center. On an axis where it's smaller than the view, it's
# centred; where it's larger, it always covers the view (no empty space past the belt's ends).
func _apply_view() -> void:
	_clamp_zoom()
	var room := _get_room()
	var span := _get_span()
	var content := span.size * _zoom
	_origin = room.get_center() - _view_center * _zoom

	for axis in 2:
		var content_start := _origin[axis] + span.position[axis] * _zoom

		if content[axis] <= room.size[axis]:
			content_start = room.position[axis] + (room.size[axis] - content[axis]) * 0.5
		else:
			content_start = clampf(content_start, room.end[axis] - content[axis], room.position[axis])

		_origin[axis] = content_start - span.position[axis] * _zoom

	_scale = Vector2(_zoom, _zoom)
	_view_center = px_to_km(room.get_center())
	_survey.position = km_to_px(Vector2(0.0, -_belt.width_km * 0.5))
	_survey.size = Vector2(_belt.depth_km, _belt.width_km) * _scale
	_place_filters()
	queue_redraw()
	_overlay.queue_redraw()


func _clamp_to_belt(km: Vector2) -> Vector2:
	var half := _belt.width_km * 0.5
	return Vector2(clampf(km.x, 0.5, Edition.get_max_depth_km(_belt)), clampf(km.y, -half, half))


# --- Survey


# The estimated value over the whole belt, shifted and blurred by the survey's error, as textures:
# the value, then (Mk IV) each valuable ore's concentration.
func _build_survey() -> void:
	var level := _get_level()
	var survey_material := ShaderMaterial.new()
	survey_material.shader = SURVEY_SHADER
	survey_material.set_shader_parameter(&"bands", level.z)
	_survey.material = survey_material

	var has_ores := _has_ore_filter()
	var key := Vector3i(run_seed, survey_level, 1 if has_ores else 0)

	if _cached_key != key:
		_cached_layers = _make_survey_textures(level, has_ores)
		_cached_key = key

	_show_layer()


# Puts the filter's layer on the map, in its colours.
func _show_layer() -> void:
	var filter := _get_filter()
	var colors := _get_layer_colors(filter)
	var survey_material := _survey.material as ShaderMaterial
	survey_material.set_shader_parameter(&"fill_color", colors[0])
	survey_material.set_shader_parameter(&"line_color", colors[1])
	_survey.texture = _cached_layers[0 if filter < 0 else CellMaterials.VALUABLE_ORES.find(filter) + 1]
	_overlay.queue_redraw()


func _get_level() -> Vector3:
	return _belt.survey_levels[clampi(survey_level, 0, _belt.survey_levels.size() - 1)]


func _has_ore_filter() -> bool:
	return chart_level >= ASSAY_LEVEL


# The ore the map shows on its own, -1 for the value. Always the value below Mk IV.
func _get_filter() -> int:
	return _ore_filter if _has_ore_filter() else -1


# Fill and line colours of a layer: the scope green for the value, the ore's own colour otherwise.
func _get_layer_colors(filter: int) -> Array[Color]:
	if filter < 0:
		return [HubStyle.LINE, HubStyle.ACCENT]

	var color := CellMaterials.get_material(filter).color
	return [color, color.lightened(0.35)]


func _make_survey_textures(level: Vector3, has_ores: bool) -> Array[ImageTexture]:
	var sampler := BeltSampler.new(_belt, run_seed, Vector2.ZERO)
	var error := FastNoiseLite.new()
	error.seed = run_seed + 1
	error.frequency = 0.05
	var pixels_per_km := 2.0 if level.y < SURVEY_FINE_BLUR else 1.0
	var width := ceili(_belt.depth_km * pixels_per_km)
	var height := ceili(_belt.width_km * pixels_per_km)
	var blur_size := maxf(level.y, 0.5) * pixels_per_km

	# Depth's share is common knowledge (deeper pays): only the rich and poor areas, and the ores'
	# regions, are shifted by the survey's error.
	var ores: Array[int] = []

	if has_ores:
		ores = CellMaterials.VALUABLE_ORES

	var layer_values: Array[PackedFloat32Array] = []

	for k in ores.size() + 1:
		var values := PackedFloat32Array()
		values.resize(width * height)
		layer_values.append(values)

	var by_depth := PackedFloat32Array()
	var depths := PackedFloat32Array()

	for x in width:
		depths.append((x + 0.5) / pixels_per_km)
		by_depth.append(_belt.get_depth_amount(depths[x]))

	for y in height:
		for x in width:
			var km := Vector2(x + 0.5, y + 0.5) / pixels_per_km - Vector2(0.0, _belt.width_km * 0.5)
			var shift := Vector2(error.get_noise_2dv(km), error.get_noise_3d(km.x, km.y, 50.0)) * level.x * 2.0
			var amount := by_depth[x] * _belt.get_richness_factor(sampler.get_richness_at_km(km + shift))
			var weights := sampler.get_ore_weights_at_km(depths[x], km + shift)
			var index := y * width + x
			layer_values[0][index] = _belt.get_mix_value(weights) * amount

			for k in ores.size():
				layer_values[k + 1][index] = _belt.get_ore_share(weights, ores[k]) * amount

	var layers: Array[ImageTexture] = []

	for values in layer_values:
		layers.append(_make_layer(values, width, height, blur_size))

	return layers


# One layer, scaled to its own top (each ore fills the bands, however rare it is), then blurred.
func _make_layer(values: PackedFloat32Array, width: int, height: int, blur_size: float) -> ImageTexture:
	var top := 0.0

	for value in values:
		top = maxf(top, value)

	var image := Image.create_empty(width, height, false, Image.FORMAT_RF)

	for y in height:
		for x in width:
			var value := values[y * width + x]
			image.set_pixel(x, y, Color(pow(value / top, VALUE_CURVE) if top > 0.0 else 0.0, 0.0, 0.0))

	# Blur: down to one pixel per blur distance, then up smoothly to a size where the contour lines
	# come out round.
	image.resize(maxi(roundi(width / blur_size), 2), maxi(roundi(height / blur_size), 2), Image.INTERPOLATE_BILINEAR)
	image.resize(ceili(_belt.depth_km * SURVEY_DISPLAY_PER_KM), ceili(_belt.width_km * SURVEY_DISPLAY_PER_KM), Image.INTERPOLATE_CUBIC)
	return ImageTexture.create_from_image(image)


# --- Ore filter (Mk IV)


# A row of toggles above the legend: the value, then each valuable ore in its colour.
func _make_filters() -> void:
	_filters = HBoxContainer.new()
	_filters.add_theme_constant_override(&"separation", 4)
	var group := ButtonGroup.new()
	var choices: Array[int] = [-1]
	choices.append_array(CellMaterials.VALUABLE_ORES)

	for ore in choices:
		var text := "VALUE" if ore < 0 else CellMaterials.get_material(ore).display_name.to_upper()
		var button := HubStyle.segment(text, group)
		button.custom_minimum_size = Vector2(0.0, FILTER_HEIGHT)
		button.add_theme_font_size_override(&"font_size", HubStyle.COMPACT_BUTTON_SIZE)
		button.focus_mode = Control.FOCUS_NONE
		button.button_pressed = ore == _ore_filter

		if ore >= 0:
			var color := _get_layer_colors(ore)[1]

			for color_name in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color", &"font_focus_color"]:
				button.add_theme_color_override(color_name, color)

		button.pressed.connect(_on_filter_pressed.bind(ore))
		_filters.add_child(button)

	add_child(_filters)


func _place_filters() -> void:
	if _filters == null:
		return

	_filters.size = _filters.get_combined_minimum_size()
	_filters.position = Vector2(8.0, size.y - LEGEND_HEIGHT - 14.0 - _filters.size.y)


func _on_filter_pressed(ore: int) -> void:
	_ore_filter = ore
	_show_layer()


# --- Drawing


# Background, depth grid and ruler. The survey and the overlay come on top.
func _draw() -> void:
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
	var top := km_to_px(Vector2(0.0, -_belt.width_km * 0.5)).y
	var bottom := km_to_px(Vector2(0.0, _belt.width_km * 0.5)).y

	var label_step := _get_label_step()

	for depth in range(0, int(_belt.depth_km) + 1, GRID_STEP_KM):
		var x := km_to_px(Vector2(depth, 0.0)).x
		draw_line(Vector2(x, top), Vector2(x, bottom), GRID, 1.0)

		if depth % label_step == 0:
			draw_string(font, Vector2(x + 3.0, 14.0), "%d km" % depth, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HubStyle.DIM)

	for across in range(-30, 31, 10):
		var y := km_to_px(Vector2(0.0, across)).y
		draw_line(Vector2(km_to_px(Vector2.ZERO).x, y), Vector2(km_to_px(Vector2(_belt.depth_km, 0.0)).x, y), GRID, 1.0)

	_draw_scroll_bar()


# Under the ruler: which part of the belt's depth is in view, when it doesn't all fit.
func _draw_scroll_bar() -> void:
	var span := _get_span()
	var content_width := span.size.x * _zoom

	if content_width <= size.x + 1.0:
		return

	var track := Rect2(4.0, RULER_HEIGHT - 4.0, size.x - 8.0, 3.0)
	var start := (px_to_km(Vector2.ZERO).x - span.position.x) / span.size.x
	var end := (px_to_km(Vector2(size.x, 0.0)).x - span.position.x) / span.size.x
	draw_rect(track, GRID)
	draw_rect(Rect2(track.position.x + track.size.x * start, track.position.y, track.size.x * (end - start), track.size.y), HubStyle.DIM)


# The smallest depth step whose labels don't run into each other.
func _get_label_step() -> int:
	for step in [10, 25, 50, 100]:
		if step * _scale.x >= LABEL_MIN_GAP:
			return step

	return 100


func _draw_overlay() -> void:
	if route == null:
		return

	_draw_station()
	_draw_route()
	_draw_leads()
	_draw_locked_depths()

	if _has_hover:
		_draw_hover()

	if has_pick:
		_draw_pick()

	_draw_legends()
	_draw_tag("WHEEL: ZOOM · RIGHT-DRAG: SCROLL", size - Vector2(230.0, 26.0))


# The demo's belt ends early: what lies deeper is shaded and can't be picked.
func _draw_locked_depths() -> void:
	var max_depth := Edition.get_max_depth_km(_belt)

	if max_depth >= _belt.depth_km:
		return

	var top_left := km_to_px(Vector2(max_depth, -_belt.width_km * 0.5))
	var bottom_right := km_to_px(Vector2(_belt.depth_km, _belt.width_km * 0.5))
	_overlay.draw_rect(Rect2(top_left, bottom_right - top_left), Color(BACKGROUND, 0.8))
	_overlay.draw_line(top_left, Vector2(top_left.x, bottom_right.y), HubStyle.DIM, 2.0)

	if top_left.x > size.x - 40.0:
		return # Its edge is off to the right: no tag, it would land on something else

	_draw_tag("DEEPER BELT · FULL GAME", Vector2(top_left.x + 10.0, (top_left.y + bottom_right.y) * 0.5))


func _draw_station() -> void:
	var font := get_theme_default_font()
	var rect := Rect2(km_to_px(Vector2(-STATION_KM, -_belt.width_km * 0.5)), Vector2(STATION_KM, _belt.width_km) * _scale)
	_overlay.draw_rect(rect, Color(HubStyle.LINE, 0.08))
	_overlay.draw_rect(Rect2(Vector2(rect.end.x - 2.0, rect.position.y), Vector2(2.0, rect.size.y)), HubStyle.LINE)

	var text := "UNION RING FOUR"
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_overlay.draw_set_transform(Vector2(rect.get_center().x + 5.0, rect.get_center().y + text_width * 0.5), -PI * 0.5)
	_overlay.draw_string(font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, HubStyle.LINE)
	_overlay.draw_set_transform(Vector2.ZERO)


func _draw_route() -> void:
	var outbound := _to_px(route.outbound)
	var inbound := _to_px(route.inbound)
	_overlay.draw_polyline(outbound, CockpitPalette.OUTLINE, 6.0, true)
	_overlay.draw_polyline(inbound, CockpitPalette.OUTLINE, 6.0, true)
	_overlay.draw_polyline(outbound, ROUTE_COLOR, 3.0, true)
	_draw_dashed_polyline(inbound, 12.0, 6.0, ROUTE_COLOR, 3.0)
	_draw_chevrons(outbound)
	_draw_chevrons(inbound)

	# Near the station, clear of the default drop point (20 km out).
	@warning_ignore("integer_division")
	_draw_tag("OUTBOUND", outbound[outbound.size() / 14] + Vector2(-20.0, -26.0))
	@warning_ignore("integer_division")
	_draw_tag("RETURN", inbound[inbound.size() - 1 - inbound.size() / 14] + Vector2(-20.0, 10.0))
	var tip := km_to_px(route.turnaround)
	_draw_tag("TURNS AT %d km" % roundi(route.turnaround.x), tip + Vector2(-60.0, -34.0) if tip.y > size.y * 0.5 else tip + Vector2(-60.0, 18.0))


func _draw_hover() -> void:
	var quote := DropQuote.create(route, _hover)
	var at := km_to_px(_hover)
	var hop := km_to_px(quote.hop.point)
	var ghost := Color(TRANSFER_COLOR, 0.5)
	_overlay.draw_dashed_line(at, hop, ghost, 1.5, 4.0)
	_draw_crosshair(at, Color(HubStyle.TEXT, 0.6), 10.0)

	if has_pick and at.distance_to(km_to_px(picked)) < 4.0:
		return

	var lines: Array[String] = ["%d km deep, %.1f km off" % [roundi(quote.depth), quote.hop.distance], HubStyle.format_credits(quote.fee)]
	_draw_box(lines, at + Vector2(16.0, 12.0), [HubStyle.TEXT, HubStyle.ACCENT])


func _draw_pick() -> void:
	var quote := DropQuote.create(route, picked)
	var at := km_to_px(picked)
	var hop := km_to_px(quote.hop.point)
	_overlay.draw_dashed_line(at, hop, TRANSFER_COLOR, 2.5, 5.0)

	# The hop: a diamond on the route, and the heading the ship leaves with.
	var diamond := PackedVector2Array([hop + Vector2(0.0, -8.0), hop + Vector2(8.0, 0.0), hop + Vector2(0.0, 8.0), hop + Vector2(-8.0, 0.0)])
	_overlay.draw_colored_polygon(diamond, TRANSFER_COLOR)
	diamond.append(diamond[0])
	_overlay.draw_polyline(diamond, CockpitPalette.OUTLINE, 2.0)

	_draw_crosshair(at, HubStyle.TEXT, 16.0)
	_overlay.draw_circle(at, 4.0, HubStyle.BAD)
	_overlay.draw_circle(at, 4.0, CockpitPalette.OUTLINE, false, 1.5)


func _draw_legends() -> void:
	var font := get_theme_default_font()
	var level_name: String = CHART_NAMES[clampi(chart_level, 0, CHART_NAMES.size() - 1)]
	var error_km := _get_level().x
	var note := "%s, ±%d km" % [level_name, roundi(error_km)] if error_km > 0.0 else level_name
	var filter := _get_filter()
	var title := "ESTIMATED ORE VALUE" if filter < 0 else "%s CONCENTRATION" % CellMaterials.get_material(filter).display_name.to_upper()
	var bar_width := 150.0
	var padding := 10.0
	var note_width := font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var box_width := maxf(bar_width, maxf(note_width, font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)) + padding * 2.0
	var box := Rect2(Vector2(8.0, size.y - LEGEND_HEIGHT - 8.0), Vector2(box_width, LEGEND_HEIGHT))
	_overlay.draw_rect(box, Color(BACKGROUND, 0.92))
	_overlay.draw_rect(box, HubStyle.FAINT_LINE, false, 1.0)
	var x := box.position.x + padding
	_overlay.draw_string(font, Vector2(x, box.position.y + 18.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, HubStyle.TEXT)

	var bar := Rect2(Vector2(x, box.position.y + 26.0), Vector2(bar_width, 12.0))
	var colors := _get_layer_colors(filter)
	var low := Color(colors[0], 0.0)
	var high := Color(colors[1], 0.8)
	_overlay.draw_polygon(PackedVector2Array([bar.position, Vector2(bar.end.x, bar.position.y), bar.end, Vector2(bar.position.x, bar.end.y)]), PackedColorArray([low, high, high, low]))
	_overlay.draw_rect(bar, HubStyle.FAINT_LINE, false, 1.0)
	_overlay.draw_string(font, Vector2(x, bar.end.y + 14.0), "LESS", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, HubStyle.DIM)
	_overlay.draw_string(font, Vector2(bar.end.x - font.get_string_size("MORE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x, bar.end.y + 14.0), "MORE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, HubStyle.DIM)
	_overlay.draw_string(font, Vector2(x, box.end.y - 8.0), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HubStyle.DIM)

	# Route key, next to it.
	var key := Rect2(Vector2(box.end.x + 8.0, box.position.y + 26.0), Vector2(0.0, 58.0))
	var labels: Array[String] = ["Mothership, outbound", "Mothership, return"]
	key.size.x = font.get_string_size(labels[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 60.0 + padding
	_overlay.draw_rect(key, Color(BACKGROUND, 0.92))
	_overlay.draw_rect(key, HubStyle.FAINT_LINE, false, 1.0)
	var line_y := key.position.y + 18.0
	_overlay.draw_line(Vector2(key.position.x + padding, line_y), Vector2(key.position.x + 44.0, line_y), ROUTE_COLOR, 3.0)
	_overlay.draw_string(font, Vector2(key.position.x + 52.0, line_y + 4.0), labels[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HubStyle.TEXT)
	line_y += 22.0
	_draw_dashed_polyline(PackedVector2Array([Vector2(key.position.x + padding, line_y), Vector2(key.position.x + 44.0, line_y)]), 8.0, 4.0, ROUTE_COLOR, 3.0)
	_overlay.draw_string(font, Vector2(key.position.x + 52.0, line_y + 4.0), labels[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HubStyle.TEXT)


# Prospectors' tips the player bought: where each one points, its ore and the runs left.
func _draw_leads() -> void:
	for lead in GameState.prospecting.owned:
		var runs_left := GameState.get_lead_runs_left(lead)

		if runs_left <= 0:
			continue

		var at := km_to_px(lead.km)
		var diamond := PackedVector2Array([at + Vector2(0.0, -9.0), at + Vector2(9.0, 0.0), at + Vector2(0.0, 9.0), at + Vector2(-9.0, 0.0), at + Vector2(0.0, -9.0)])
		_overlay.draw_polyline(diamond, CockpitPalette.OUTLINE, 5.0)
		_overlay.draw_polyline(diamond, HubStyle.WARN, 2.5) # Bought tips: amber, apart from the drop point
		_overlay.draw_circle(at, 2.5, HubStyle.WARN)
		var ore := "WRECK" if lead.is_wreck_tip() else CellMaterials.get_material(lead.get_find()).display_name.to_upper()
		_draw_tag("TIP: %s · %d RUN%s" % [ore, runs_left, "S" if runs_left > 1 else ""], at + Vector2(-40.0, 14.0))


# --- Drawing helpers


func _to_px(line: PackedVector2Array) -> PackedVector2Array:
	var points := PackedVector2Array()

	for km in line:
		points.append(km_to_px(km))

	return points


func _draw_crosshair(at: Vector2, color: Color, radius: float) -> void:
	_overlay.draw_arc(at, radius, 0.0, TAU, 24, color, 2.0, true)

	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_overlay.draw_line(at + direction * (radius + 2.0), at + direction * (radius + 8.0), color, 2.0)


# Dashes that run on across the points, not restarting at each one.
func _draw_dashed_polyline(points: PackedVector2Array, dash: float, gap: float, color: Color, width: float) -> void:
	var period := dash + gap
	var travelled := 0.0

	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var length := a.distance_to(b)
		var along := 0.0

		while along < length:
			var phase := fmod(travelled + along, period)
			var step := minf((dash - phase) if phase < dash else (period - phase), length - along)

			if phase < dash:
				_overlay.draw_line(a.lerp(b, along / length), a.lerp(b, (along + step) / length), color, width)

			along += maxf(step, 0.01)

		travelled += length


# Small arrows along a leg, pointing the way the mothership travels.
func _draw_chevrons(points: PackedVector2Array) -> void:
	var spacing := 90.0
	var travelled := 0.0
	var next := spacing * 0.5

	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var length := a.distance_to(b)

		while next <= travelled + length:
			var at := a.lerp(b, (next - travelled) / length)
			var forward := (b - a).normalized()
			var side := forward.orthogonal()
			_overlay.draw_polyline(PackedVector2Array([at - forward * 5.0 + side * 5.0, at + forward * 3.0, at - forward * 5.0 - side * 5.0]), CockpitPalette.OUTLINE, 2.5)
			next += spacing

		travelled += length


# A small dark tag with a label, sized to its text.
func _draw_tag(text: String, at: Vector2) -> void:
	var font := HubStyle.mono_font()
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var rect := Rect2(at, text_size + Vector2(12.0, 4.0))
	rect.position = rect.position.clamp(Vector2(2.0, RULER_HEIGHT + 2.0), size - rect.size - Vector2(2.0, 2.0))
	_overlay.draw_rect(rect, Color(BACKGROUND, 0.9))
	_overlay.draw_rect(rect, Color(HubStyle.TEXT, 0.45), false, 1.0)
	_overlay.draw_string(font, rect.position + Vector2(6.0, text_size.y - 2.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HubStyle.TEXT)


# A dark box with a few lines of text, kept inside the map.
func _draw_box(lines: Array[String], at: Vector2, colors: Array[Color]) -> void:
	var font := get_theme_default_font()
	var line_height := 17.0
	var width := 0.0

	for line in lines:
		width = maxf(width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)

	var rect := Rect2(at, Vector2(width + 16.0, lines.size() * line_height + 8.0))

	if rect.end.x > size.x - 4.0:
		rect.position.x = at.x - rect.size.x - 32.0

	if rect.end.y > size.y - 4.0:
		rect.position.y = at.y - rect.size.y - 24.0

	_overlay.draw_rect(rect, Color(BACKGROUND, 0.94))
	_overlay.draw_rect(rect, HubStyle.FAINT_LINE, false, 1.0)

	for i in lines.size():
		_overlay.draw_string(font, rect.position + Vector2(8.0, 4.0 + line_height * (i + 1) - 4.0), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, colors[i])
