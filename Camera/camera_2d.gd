class_name ShipCamera
extends Camera2D

# Follows the ship it's a child of. On top of the player's own zoom (mouse wheel):
# - Mouse look: the view leans toward the mouse, so the player sees more of where they aim. The lean
#   is a share of the mouse's distance from the screen centre, capped so the ship never leaves the view.
# - Speed zoom: the faster the ship goes, the wider the view, so there's time to see what's coming.
# Both live outside target_zoom: the player's chosen zoom comes back as soon as the ship slows down.

@export var min_zoom: float = 0.3
@export var max_zoom: float = 2.0
@export var zoom_sensitivity: float = 0.1
@export var zoom_speed := 6.0 # How fast the zoom catches up with its target. Higher = snappier

@export_group("Mouse look")
@export var look_strength := 0.3 # Share of the mouse's distance from the screen centre the view leans by (horizontal)
@export var max_look_share := 0.35 # Cap, as a share of the half-screen (horizontal). Below 1, the ship stays in view
# The screen is wider than tall, so the same share gives a much shorter lean up and down, and work right above or
# below the ship ends up at the screen edge. The vertical axis gets its own, stronger values
@export var vertical_look_strength := 0.55
@export var vertical_max_look_share := 0.6
@export var look_speed := 5.0 # How fast the lean follows the mouse. Higher = snappier

@export_group("Speed zoom")
@export var speed_zoom_start := 140.0 # px/s. Below this, no extra zoom out
@export var speed_zoom_full := 566.0 # px/s. Full extra zoom out (ShipDamage's lethal_speed)
@export var max_speed_zoom_out := 0.25 # At full speed the zoom is multiplied by 1 - this (0.25: view 1.33x wider)
@export var speed_zoom_speed := 1.5 # How fast the speed zoom follows the speed. Low, so bumps don't make it pump
@export_group("")

@export var max_jitter_offset := 20.0
@export var jitter_decay_speed := 1.2 # Trauma lost per second. At 1.2, a full shake lasts ~0.8 s
@export var noise_gain := 2.0 # The noise mostly stays within ±0.3: this brings the jitter closer to max_jitter_offset
@export var max_decay_step := 1.0 / 30.0 # s. A long frame (a big explosion being built) doesn't eat the shake
@export var kick_decay_speed := 8.0
@export var noise_frequency := 4.0
@export var kick_relative_force := 0.1
@export var recoil_strength := 0.7
@export var recoil_stiffness := 300.0
@export var recoil_damping := 20.0


var target_zoom := Vector2.ONE # The player's own zoom (mouse wheel), before the speed zoom
var trauma := 0.0
var kick_offset := Vector2.ZERO
var noise := FastNoiseLite.new()
var noise_seed_x := 0.0
var noise_seed_y := 100.0  # offset so X and Y don't move in lockstep
var recoil_offset := Vector2.ZERO
var recoil_velocity := Vector2.ZERO
var ambient_trauma := 0.0 # Steady shake floor, doesn't decay. Set every frame by its owner (SpeedFx)
var look_offset := Vector2.ZERO # World px
var mouse_look_enabled := true # False: the view stays centred on the ship (the dev menu's clean view)
var speed_zoom_factor := 1.0 # Multiplies target_zoom. 1 at rest, 1 - max_speed_zoom_out at full speed
var _is_lost := false # Debug: true while the view has lost the ship (logged once per incident, see _check_lost)


func _ready() -> void:
	noise.frequency = noise_frequency
	zoom /= Settings.ui_scale # Starts at the right size rather than easing into it
	Fx.screenshake_requested.connect(_on_screenshake_requested)
	Fx.recoil_requested.connect(_on_recoil_requested)


func _process(delta: float) -> void:
	target_zoom.x = clampf(target_zoom.x, min_zoom, max_zoom)
	target_zoom.y = clampf(target_zoom.y, min_zoom, max_zoom)

	_update_speed_zoom(delta)
	var final_zoom := maxf(target_zoom.x * speed_zoom_factor, min_zoom) # Never wider than the widest manual zoom (the tractor beam's release distance relies on it)
	final_zoom /= Settings.ui_scale # A bigger UI scales the whole window up: zooming out by as much keeps the world's size
	zoom = zoom.lerp(Vector2(final_zoom, final_zoom), 1.0 - exp(-zoom_speed * delta))

	_update_look_offset(delta)

	trauma = maxf(trauma - jitter_decay_speed * minf(delta, max_decay_step), 0.0)

	kick_offset = kick_offset.lerp(Vector2.ZERO, kick_decay_speed * delta)
	var spring_force := -recoil_stiffness * recoil_offset
	var damping_force := -recoil_damping * recoil_velocity
	recoil_velocity += (spring_force + damping_force) * delta
	recoil_offset += recoil_velocity * delta

	# Jitter: noise-driven, scaled by trauma squared
	var shaking := maxf(trauma, ambient_trauma)
	var shake_amount := shaking * shaking * 4.0
	noise_seed_x += delta * 60.0
	noise_seed_y += delta * 60.0
	var jitter_x := clampf(noise.get_noise_1d(noise_seed_x) * noise_gain, -1.0, 1.0) * max_jitter_offset * shake_amount
	var jitter_y := clampf(noise.get_noise_1d(noise_seed_y) * noise_gain, -1.0, 1.0) * max_jitter_offset * shake_amount

	var shake_offset := (Vector2(jitter_x, jitter_y) + kick_offset + recoil_offset) * Settings.screen_shake
	offset = look_offset + shake_offset
	_check_lost()


# Debug (12 Dec 2026): the view once lost the CDS Bulwark mid-flight, the ship ending up off screen
# while it still flew. Logs the camera's state once when the ship leaves the view, to find out why.
func _check_lost() -> void:
	var ship := get_parent() as Node2D

	if not enabled or ship == null or not ship.is_inside_tree():
		return

	var view_half := get_viewport().get_visible_rect().size / 2.0 / zoom
	var gap := get_screen_center_position() - ship.global_position
	var current := get_viewport().get_camera_2d()
	var lost := absf(gap.x) > view_half.x or absf(gap.y) > view_half.y or current != self

	if lost and not _is_lost:
		push_warning("ShipCamera lost the ship: current camera %s, top_level %s, position %s, offset %s (look %s, kick %s, recoil %s), zoom %s, gap %s, ship at %s, ship freeze %s" % [
			str(current.get_path()) if current != null else "none", top_level, position, offset, look_offset, kick_offset, recoil_offset, zoom, gap, ship.global_position, ship.get("freeze")])

	_is_lost = lost


func _update_speed_zoom(delta: float) -> void:
	var ship := get_parent() as RigidBody2D
	var speed := 0.0 if ship == null or ship.freeze else ship.linear_velocity.length() # Frozen: pulled into a mothership slot, not flying

	var target_factor := 1.0 - max_speed_zoom_out * smoothstep(speed_zoom_start, speed_zoom_full, speed)
	speed_zoom_factor = lerpf(speed_zoom_factor, target_factor, 1.0 - exp(-speed_zoom_speed * delta))


func _update_look_offset(delta: float) -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var half_size := viewport_size / 2.0
	var from_centre := get_viewport().get_mouse_position() - half_size

	# Screen px. Capped on an ellipse that fits the screen's shape, with each axis's own share
	var lean := Vector2(from_centre.x * look_strength, from_centre.y * vertical_look_strength)
	var max_lean := Vector2(half_size.x * max_look_share, half_size.y * vertical_max_look_share)
	var lean_on_ellipse := Vector2(lean.x / max_lean.x, lean.y / max_lean.y)

	if lean_on_ellipse.length() > 1.0:
		lean /= lean_on_ellipse.length()

	# offset is in world units: a screen px is 1 / zoom world px
	var target_offset := lean / zoom if Settings.camera_lean and mouse_look_enabled else Vector2.ZERO
	look_offset = look_offset.lerp(target_offset, 1.0 - exp(-look_speed * delta))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			target_zoom += Vector2(zoom_sensitivity, zoom_sensitivity)

		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target_zoom -= Vector2(zoom_sensitivity, zoom_sensitivity)


func _on_screenshake_requested(amount: float, direction: Vector2) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)
	kick_offset += direction * (max_jitter_offset * kick_relative_force) * amount


func _on_recoil_requested(amount: float, direction: Vector2) -> void:
	recoil_velocity += direction * (max_jitter_offset * kick_relative_force) * amount * recoil_strength


# The camera's widest zoom, as set on the camera (the UI size included): what the view can show
# at most is the viewport's visible rect / this.
func get_widest_zoom() -> float:
	return min_zoom / Settings.ui_scale


func set_ambient_trauma(amount: float) -> void:
	ambient_trauma = clampf(amount, 0.0, 1.0)
