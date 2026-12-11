class_name ModuleDemo
extends Control

# A live preview of one module at work: the player's ship, with the module fitted, flies in its own
# little world (a SubViewport: its own physics, nothing from the hub) while a DemoDirector plays
# the module's script from ModuleDemos. When the script ends, the world is rebuilt and it plays
# again, so every loop starts from the same rocks and the same ship.
# The camera keeps the ship and whatever the script tracks in view, easing in and out.
# Hidden or stopped: the world is freed, and every action the demo pressed is let go.

signal caption_changed(text: String)

const LOOP_PAUSE: float = 1.2 # s between the end of a script and the next loop
const VIEW_MARGIN: float = 40.0 # px of screen kept around what's framed
const MIN_ZOOM: float = 0.3
const MAX_ZOOM: float = 2.5
const CAMERA_EASE: float = 3.0 # Higher: the camera catches up faster
const ROOM_FRAME_MARGIN: float = 16.0 # px of hull kept around the rooms in a room's demo
const CUE_MARGIN: float = 8.0 # px between the view's edge and the caption

var ship: RigidBody2D

var _viewport: SubViewport
var _space: Node2D
var _director: DemoDirector
var _loadout: ShipLoadout
var _kind: int = 0
var _slot_index: int = 0
var _type: int = 0
var _generation: int = 0 # Bumped at each restart: an old loop that wakes up sees it and stops
var _ship_radius: float = 60.0
var _center := Vector2.ZERO
var _zoom: float = 1.0
var _is_camera_set: bool = false
var _cue: PanelContainer # What the player would be doing right now, bottom left
var _cue_label: Label


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var holder := SubViewportContainer.new()
	holder.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST # Pixel art, inside a panel that samples smoothly for its text
	holder.stretch = true
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)

	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.physics_object_picking = false
	holder.add_child(_viewport)

	_cue = PanelContainer.new()
	_cue.add_theme_stylebox_override(&"panel", HubStyle.box(Color(0.0, 0.0, 0.0, 0.7), HubStyle.FAINT_LINE, 1, 6))
	_cue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cue.visible = false
	_cue.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_cue.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_cue.offset_left = CUE_MARGIN
	_cue.offset_right = CUE_MARGIN
	_cue.offset_top = -CUE_MARGIN
	_cue.offset_bottom = -CUE_MARGIN
	add_child(_cue)
	_cue_label = HubStyle.label("", 14, HubStyle.ACCENT)
	_cue.add_child(_cue_label)
	caption_changed.connect(_show_cue)

	visibility_changed.connect(_on_visibility_changed)


func _show_cue(text: String) -> void:
	_cue_label.text = text
	_cue.visible = not text.is_empty()
	# Collapsed to the corner: the minimum size grows it back up and right, around the new line
	_cue.offset_right = CUE_MARGIN
	_cue.offset_top = -CUE_MARGIN


# Shows `type` working in slot `slot_index` (of kind `kind`) of a ship like `loadout`.
func play(loadout: ShipLoadout, kind: int, slot_index: int, type: int) -> void:
	_loadout = loadout.copy()
	_kind = kind
	_slot_index = slot_index
	_type = type
	ModuleDemos.fit(_loadout, kind, slot_index, type)
	_restart()


func stop() -> void:
	_generation += 1
	_clear_world()


func _exit_tree() -> void:
	stop()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		stop()


func _restart() -> void:
	_generation += 1
	_clear_world()

	if _loadout == null:
		return

	_space = Node2D.new()
	_space.name = "Space"
	_viewport.add_child(_space)

	var hull := GameState.ECONOMY.get_hull(_loadout.hull_id)
	ship = hull.get_scene().instantiate()
	_loadout.apply(ship)
	var camera := ship.get_node_or_null("Camera2D") as Camera2D

	if camera != null:
		camera.enabled = false # The view is set here

	_space.add_child(ship)
	(ship.get_node("Hardpoints") as ShipHardpoints).set_mouse_taken(true) # Clicks in the hub never fire the demo's weapons
	_ship_radius = _measure_rooms_radius() if _kind == ModuleCatalog.Kind.ROOM else _measure_ship_radius()

	_director = DemoDirector.new()
	_director.name = "Director"
	_director.ship = ship
	_director.space = _space
	_director.viewport = _viewport
	_director.kind = _kind
	_director.type = _type
	_director.slot_index = _slot_index
	_director.caption_changed.connect(func(text: String) -> void: caption_changed.emit(text))
	_space.add_child(_director)

	_is_camera_set = false
	caption_changed.emit("")
	_run_loop(_director, _generation)


func _run_loop(director: DemoDirector, generation: int) -> void:
	await ModuleDemos.play(director)

	if generation != _generation:
		return

	director.release_all()
	await get_tree().create_timer(LOOP_PAUSE).timeout

	if generation == _generation and is_visible_in_tree():
		_restart()


func _clear_world() -> void:
	if _director != null and is_instance_valid(_director):
		_director.release_all()

	_director = null
	ship = null

	if _space != null and is_instance_valid(_space):
		_viewport.remove_child(_space)
		_space.queue_free()

	_space = null


# --- Camera


func _process(delta: float) -> void:
	if ship == null or not is_instance_valid(ship) or size.x <= 0.0 or size.y <= 0.0:
		return

	var bounds := _get_framed_bounds()
	var room := (size - Vector2.ONE * VIEW_MARGIN * 2.0).max(Vector2.ONE)
	var wanted_zoom := clampf(minf(room.x / bounds.size.x, room.y / bounds.size.y), MIN_ZOOM, MAX_ZOOM)
	var wanted_center := bounds.get_center()

	if not _is_camera_set:
		_center = wanted_center
		_zoom = wanted_zoom
		_is_camera_set = true
	else:
		var weight := 1.0 - exp(-CAMERA_EASE * delta)
		_center = _center.lerp(wanted_center, weight)
		_zoom = lerpf(_zoom, wanted_zoom, weight)

	_viewport.canvas_transform = Transform2D(0.0, Vector2(_zoom, _zoom), 0.0, size * 0.5 - _center * _zoom)


# The ship and everything the director tracks, in world space.
func _get_framed_bounds() -> Rect2:
	var center := ship.global_position
	var bounds := Rect2(center - Vector2.ONE * _ship_radius, Vector2.ONE * _ship_radius * 2.0)

	if _director == null or not is_instance_valid(_director):
		return bounds

	for node in _director.tracked:
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue

		var radius := 16.0
		var point := node.global_position

		if node is Asteroid:
			radius = (node as Asteroid).get_bound_radius()
			point = (node as Asteroid).get_global_center()

		bounds = bounds.merge(Rect2(point - Vector2.ONE * radius, Vector2.ONE * radius * 2.0))

	return bounds


# Rooms work inside the hull: their demos frame the rooms and the hold, not the wings and pods.
func _measure_rooms_radius() -> float:
	var radius := 40.0
	var hangar := ship.get_node_or_null("Hangar") as Hangar

	if hangar != null:
		radius = maxf(radius, absf(hangar.door_line_x) + ROOM_FRAME_MARGIN)

	for child in ship.get_node("Rooms").get_children():
		var slot := child as RoomSlot

		if slot != null:
			radius = maxf(radius, slot.position.length() + slot.size.length() * 0.5 + ROOM_FRAME_MARGIN)

	return radius


# Farthest corner of the ship's collision shapes from its origin.
func _measure_ship_radius() -> float:
	var radius := 40.0

	for child in ship.get_children():
		var collision := child as CollisionShape2D

		if collision == null or collision.shape == null:
			continue

		var rect := collision.transform * collision.shape.get_rect()

		for corner in [rect.position, rect.end, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y)]:
			radius = maxf(radius, (corner as Vector2).length())

	return radius
