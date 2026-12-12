class_name DropLoader
extends CanvasLayer

# The loading screen at the start of a run. RunLink adds it to the field scene: the game stays
# paused behind it until the field has spawned every rock around the drop-off spot
# (AsteroidField.is_loaded), so none pops in while the player watches. The field keeps running
# meanwhile (PROCESS_MODE_ALWAYS) and spawns faster (is_loading). Then the screen fades out and
# the game starts.
# Input is swallowed while loading: no pause menu or ship menu opening behind it.
#
# The picture: the mothership on its way to the drop point, seen from above, the player's ship
# lashed in its slot. The train is the real art (MothershipArt, MothershipLights) drawing a
# stand-in Mothership that never enters the world: only its layout is used. The player's ship is
# its real hull scene with its loadout, frozen (like the mechanic's ShipPreview). Both sit in their
# own SubViewport, a separate 2D world, so nothing in the field can touch them. Painted layers
# scroll past behind and in front at different speeds (ParallaxStrip), so the still train seems
# to fly. The view shakes a little (engine rumble) and drifts slowly. TrainGlow adds light around
# the reactor, the emitters, the running lights and the plumes.
# Built in code, in the station's Ring Terminal look (HubStyle).

const MIN_TIME: float = 0.5 # s. Long enough for the drop-off to place the ship (it's deferred)
const MAX_TIME: float = 30.0 # s. Past this, drop anyway: a stuck sector must not lock the game
const SETTLE_FRAMES: int = 3 # Frames the field must stay loaded in a row
const FADE_TIME: float = 0.4 # s
const BAR_SIZE := Vector2(360.0, 6.0)
const BAND_HEIGHT: float = 92.0 # The strip along the bottom: progress, drop, insurance
const BACKGROUND := Color(0.02, 0.024, 0.043)
const BAND_COLOR := Color(0.02, 0.031, 0.024, 0.86)
const VIEW := Rect2(-1340.0, -955.0, 3400.0, 1910.0) # The part of the train shown, in its own space (first car to cowcatcher). Scaled to cover the screen
const VIEW_ZOOM: float = 0.85 # Applied on top of the cover fit: below 1 shows a bit more around VIEW
const SHADOW_OFFSET := Vector2(34.0, 42.0) # The train's shadow on the dust below, in the train's space
const SHADOW_COLOR := Color(0.0, 0.0, 0.0, 0.35)
const SHAKE_SIZE: float = 0.8 # px on screen: engine rumble
const SHAKE_STEP: float = 0.1 # s to move to the next shake offset
const SWAY_SIZE: float = 3.0 # px on screen: a slow drift, so the train doesn't look pinned
const SWAY_PERIOD: float = 18.0 # s
const CALLOUT_MARGIN: float = 6.0 # px between the player's slot and its brackets
const BACKDROP_PATH := "res://UI/DropLoader/Backdrop/"

# The painted layers, far to near. Speed in the picture's px/s (they are 720 px tall, 2560 px
# wide and tile sideways). "front": in front of the train (rocks closer to the camera).
const LAYERS: Array[Dictionary] = [
	{ "file": "nebula.png", "speed": 6.4, "front": false },
	{ "file": "stars_far.png", "speed": 28.4, "front": false },
	{ "file": "stars_streaks.png", "speed": 284.0, "front": false },
	{ "file": "belt_haze.png", "speed": 427.0, "front": false },
	{ "file": "rocks_near.png", "speed": 1600.0, "front": true },
]

var field: AsteroidField # Set before add_child()

var _root: Control
var _status: Label
var _bar_fill: ColorRect
var _started_msec: int = 0
var _settled: int = 0
var _fade_left: float = -1.0 # s. -1: still loading
var _field_mode: Node.ProcessMode
var _progress: float = 0.0

var _viewport: SubViewport
var _camera: Camera2D
var _model: Mothership # Never in the tree: the art reads its layout
var _callout: Control
var _callout_tag: Control
var _time: float = 0.0
var _shake := Vector2.ZERO
var _shake_from := Vector2.ZERO
var _shake_to := Vector2.ZERO
var _shake_left: float = 0.0


func _ready() -> void:
	layer = 60 # Over the HUD, the menus and the prompts
	process_mode = Node.PROCESS_MODE_ALWAYS
	_started_msec = Time.get_ticks_msec()
	get_tree().paused = true

	if field != null:
		_field_mode = field.process_mode
		field.process_mode = Node.PROCESS_MODE_ALWAYS
		field.is_loading = true

	_build()


func _exit_tree() -> void:
	if is_instance_valid(_model):
		_model.free()


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_animate(delta)

	if _fade_left >= 0.0:
		_fade_left -= delta
		_root.modulate.a = clampf(_fade_left / FADE_TIME, 0.0, 1.0)

		if _fade_left <= 0.0:
			queue_free()

		return

	get_tree().paused = true # Something may have unpaused behind the screen
	_follow_ship()
	var elapsed := (Time.get_ticks_msec() - _started_msec) / 1000.0
	var is_done := field == null or field.is_loaded()
	_settled = _settled + 1 if is_done else 0
	_show_progress()

	if elapsed < MIN_TIME:
		return

	if _settled >= SETTLE_FRAMES or elapsed > MAX_TIME:
		_finish()


# The camera doesn't move while the tree is paused: put it on the ship, where the drop-off left
# it, so the field loads around the right spot.
func _follow_ship() -> void:
	var camera := get_viewport().get_camera_2d()

	if camera == null:
		return

	camera.reset_smoothing()
	camera.force_update_scroll()


func _finish() -> void:
	if field != null:
		field.process_mode = _field_mode
		field.is_loading = false

	get_tree().paused = false
	Feedback.log_event("in_space", "Field loaded, the ship is free")
	_set_progress(1.0)
	_status.text = "Clamps released"
	_fade_left = FADE_TIME


func _show_progress() -> void:
	if field == null:
		return

	var state := field.get_load_state()
	var sectors: int = maxi(state.sectors, 1)
	var rocks: int = state.rocks
	var pending: int = state.pending
	# Planning first (a third of the bar), then the rocks built and spawned.
	var planned := float(state.planned) / sectors
	var spawned: float = float(rocks) / maxi(rocks + pending, 1) if state.planned == state.sectors else 0.0
	# Never goes back: more sectors come into reach as the view settles.
	_set_progress(maxf(_progress, planned / 3.0 + spawned * 2.0 / 3.0))

	if state.planned < state.sectors:
		_status.text = "Charting the field   %d / %d sectors" % [state.planned, state.sectors]
	else:
		_status.text = "Plotting rocks   %d / %d" % [rocks, rocks + pending]


func _set_progress(ratio: float) -> void:
	_progress = clampf(ratio, 0.0, 1.0)
	_bar_fill.size.x = BAR_SIZE.x * _progress


# --- The picture


# Fits the view to the screen, shakes and sways it, keeps the callout on the player's slot.
func _animate(delta: float) -> void:
	_time += delta
	var view_size := Vector2(_viewport.size)

	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return

	var zoom := maxf(view_size.x / VIEW.size.x, view_size.y / VIEW.size.y) * VIEW_ZOOM
	_camera.zoom = Vector2(zoom, zoom)

	_shake_left -= delta

	if _shake_left <= 0.0:
		_shake_left = SHAKE_STEP
		_shake_from = _shake_to
		_shake_to = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * SHAKE_SIZE

	_shake = _shake_from.lerp(_shake_to, 1.0 - _shake_left / SHAKE_STEP)
	var angle := _time * TAU / SWAY_PERIOD
	var sway := Vector2(sin(angle), cos(angle * 0.77) * 0.6) * SWAY_SIZE
	_camera.offset = (sway + _shake) / zoom
	_place_callout(zoom, view_size)


# Brackets around the player's slot and their tag above, in screen space over the picture.
func _place_callout(zoom: float, view_size: Vector2) -> void:
	var slot_xform: Transform2D = _model.player_slot.xform
	var slot_size: Vector2 = Mothership.SLOT_SIZE[_model.player_slot.cls]
	var view_center := _camera.position + _camera.offset
	var top_left := (slot_xform.origin - slot_size / 2.0 - view_center) * zoom + view_size / 2.0
	_callout.position = top_left - Vector2(CALLOUT_MARGIN, CALLOUT_MARGIN)
	_callout.size = slot_size * zoom + Vector2(CALLOUT_MARGIN, CALLOUT_MARGIN) * 2.0
	_callout_tag.position = _callout.position - Vector2(0.0, _callout_tag.size.y + 8.0)


func _build() -> void:
	_root = Control.new()
	_root.theme = HubStyle.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(background)

	_add_layers(false)
	_build_train()
	_add_layers(true)
	_build_callout()
	_build_header()
	_build_band()


func _add_layers(is_front: bool) -> void:
	for spec in LAYERS:
		if spec.front != is_front:
			continue

		var strip := ParallaxStrip.new()
		strip.texture = load(BACKDROP_PATH + spec.file) as Texture2D
		strip.speed = spec.speed
		_root.add_child(strip)


func _build_train() -> void:
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(holder)

	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = false
	_viewport.disable_3d = true
	holder.add_child(_viewport)

	var ship := _make_ship()
	_model = Mothership.new()
	_model.ship = ship # For the slot class and how the hull sits in it
	_model.build()
	_model.is_player_secured = true # Lashings drawn over the player's slot
	_model.slot_light = MothershipArt.LIGHT_GREEN # The chase toward the front

	var shadow := MothershipArt.new()
	shadow.model = _model
	shadow.position = SHADOW_OFFSET
	shadow.modulate = SHADOW_COLOR
	_viewport.add_child(shadow)

	var art := MothershipArt.new()
	art.model = _model
	_viewport.add_child(art)

	var slot_xform: Transform2D = _model.player_slot.xform
	ship.position = slot_xform.origin
	ship.rotation = _model.get_player_berth_rotation()
	_viewport.add_child(ship)
	_leave_groups(ship)

	var lights := MothershipLights.new()
	lights.model = _model
	_viewport.add_child(lights)
	_viewport.add_child(TrainGlow.new())

	_camera = Camera2D.new()
	_camera.position = VIEW.get_center()
	_viewport.add_child(_camera)
	_camera.make_current()


# The player's hull with its loadout, frozen: drawn, but nothing runs (like ShipPreview).
func _make_ship() -> RigidBody2D:
	var ship := GameState.get_hull().get_scene().instantiate() as RigidBody2D
	GameState.loadout.apply(ship)
	ship.freeze = true
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	var camera := ship.get_node_or_null(^"Camera2D") as Camera2D

	if camera != null:
		camera.enabled = false

	return ship


# The preview ship's parts join groups as they get ready (ShipDamage, HangarGas...). Out of them,
# so nothing in the field takes it for a ship in the field.
func _leave_groups(node: Node) -> void:
	for group in node.get_groups():
		if not String(group).begins_with("_"):
			node.remove_from_group(group)

	for child in node.get_children():
		_leave_groups(child)


func _build_callout() -> void:
	_callout = Brackets.new()
	_root.add_child(_callout)

	var tag := PanelContainer.new()
	tag.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.PANEL_BG, HubStyle.FRAME, 1, 6))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tag)
	_callout_tag = tag

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	tag.add_child(row)
	row.add_child(HubStyle.strong(GameState.get_hull().display_name))
	row.add_child(HubStyle.caption("Flat %d · slot %02d" % [_get_player_car_number(), _model.player_slot.number]))


# Cars are numbered from the locomotive back, like the stencils on their decks.
func _get_player_car_number() -> int:
	var slot_xform: Transform2D = _model.player_slot.xform
	var x := slot_xform.origin.x

	for i in _model.cars.size():
		var car: Dictionary = _model.cars[i]

		if x >= car.x0 and x <= car.x1:
			return i + 1

	return 1


func _build_header() -> void:
	var header := VBoxContainer.new()
	header.add_theme_constant_override(&"separation", 2)
	header.position = Vector2(40.0, 32.0)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(header)
	header.add_child(HubStyle.caption(_get_line_text(), HubStyle.LINE))
	var run := "Run %d" % GameState.run_count if GameState.is_run_active else "Test run"
	header.add_child(HubStyle.strong(run, HubStyle.DISPLAY_SIZE))


func _build_band() -> void:
	var band := PanelContainer.new()
	var style := HubStyle.box(BAND_COLOR, HubStyle.FAINT_LINE, 0, 0)
	style.border_width_top = 1
	style.content_margin_left = 40
	style.content_margin_right = 40
	band.add_theme_stylebox_override(&"panel", style)
	band.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	band.offset_top = -BAND_HEIGHT
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(band)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	band.add_child(row)

	var progress := VBoxContainer.new()
	progress.alignment = BoxContainer.ALIGNMENT_CENTER
	progress.add_theme_constant_override(&"separation", 10)
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(progress)

	_status = HubStyle.label("Charting the field", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	_status.add_theme_font_override(&"font", HubStyle.mono_font())
	progress.add_child(_status)

	var track := ColorRect.new()
	track.color = Color(0.0, 0.0, 0.0, 0.5)
	track.custom_minimum_size = BAR_SIZE
	track.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	progress.add_child(track)
	_bar_fill = ColorRect.new()
	_bar_fill.color = HubStyle.LINE
	_bar_fill.size = Vector2(0.0, BAR_SIZE.y)
	track.add_child(_bar_fill)

	var facts := HBoxContainer.new()
	facts.alignment = BoxContainer.ALIGNMENT_END
	facts.add_theme_constant_override(&"separation", 40)
	row.add_child(facts)
	facts.add_child(_fact("Drop", _get_drop_text()))
	facts.add_child(_fact("Insurance", _get_insurance_text()))


func _fact(title: String, value: String) -> Control:
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 2)
	var caption := HubStyle.caption(title)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(caption)
	var text := HubStyle.strong(value, HubStyle.HEADING_SIZE)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(text)
	return column


# --- Run facts


func _get_line_text() -> String:
	var drop: DropQuote = GameState.run_drop if GameState.is_run_active else null

	if drop == null:
		return "Hauler 7 · test field"

	if GameState.is_shakedown:
		return "Hauler 7 · shakedown run"

	if drop.hop == null:
		return "Hauler 7 · beacon run"

	return "Hauler 7 · outbound line" if drop.hop.leg == BeltRoute.Leg.OUTBOUND else "Hauler 7 · return leg"


# Same wording as the undock panel.
func _get_drop_text() -> String:
	var drop: DropQuote = GameState.run_drop if GameState.is_run_active else null

	if drop == null:
		return "Starter cluster"

	if GameState.is_shakedown:
		return "Union test field · %d km into the belt" % roundi(drop.depth)

	if drop.beacon != null:
		return "Beacon %s · %d km into the belt" % [drop.beacon.name, roundi(drop.depth)]

	return "%d km into the belt · %.1f km from the route" % [roundi(drop.depth), drop.hop.distance]


func _get_insurance_text() -> String:
	if not GameState.is_run_active:
		return "None"

	var plan: InsurancePlan = GameState.ECONOMY.insurance_plans[GameState.run_insurance_index]
	return plan.display_name


# Four corner brackets around the player's slot, in the Ring Terminal green.
class Brackets:
	extends Control

	const ARM: float = 14.0 # px, each corner's arms
	const WIDTH: float = 2.0 # px


	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE


	func _process(_delta: float) -> void:
		queue_redraw()


	func _draw() -> void:
		var corners := [Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)]

		for corner: Vector2 in corners:
			var out_x := -1.0 if corner.x > 0.0 else 1.0
			var out_y := -1.0 if corner.y > 0.0 else 1.0
			draw_line(corner, corner + Vector2(ARM * out_x, 0.0), HubStyle.LINE, WIDTH)
			draw_line(corner, corner + Vector2(0.0, ARM * out_y), HubStyle.LINE, WIDTH)
