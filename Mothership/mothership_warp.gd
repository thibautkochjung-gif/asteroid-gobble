class_name MothershipWarp
extends Node

# The jump back to the hub, played once the player is lashed down. The train holds a moment, spools
# its drive (the engines flare, the camera rumbles), then bolts away along its heading. The camera
# stops following the ship at the burst: the train, with the player aboard, shoots off the screen
# and leaves a streak behind. A white flash, then a fade to black, then finished.
# The train moves itself: this node sets Mothership.warp_speed, warp_glow and warp_trail.
# Collisions are off for the whole sequence (the train's, the ship's): nothing gets shoved at warp speed.

signal finished

const HOLD_TIME: float = 0.6 # s, lashed down before the drive spools up
const SPOOL_TIME: float = 1.4 # s, engines flaring, camera rumbling
const FADE_START: float = 1.1 # s after the burst, the screen starts going black
const FADE_TIME: float = 0.5 # s
const FLASH_TIME: float = 0.35 # s, the white flash at the burst
const FLASH_ALPHA: float = 0.35 # Light: the train must stay visible as it pulls away
const WARP_JERK: float = 30000.0 # px/s³. warp_speed = this × t² / 2 after the burst: the train covers ~600 px in 0.5 s (it visibly pulls away), ~5 000 px in 1 s, then it is gone
const MAX_RUMBLE: float = 0.55 # ShipCamera ambient trauma at the end of the spool

var _train: Mothership
var _time: float = 0.0
var _has_burst: bool = false
var _is_done: bool = false
var _camera: Camera2D
var _flash: ColorRect


func _ready() -> void:
	_train = get_parent() as Mothership
	assert(_train != null, "MothershipWarp: a child of the Mothership")

	var layer := CanvasLayer.new()
	layer.layer = 100 # Over the cockpit
	layer.add_to_group(&"screen_fx") # Part of the picture, not the HUD: the dev clean view keeps it
	add_child(layer)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1.0, 1.0, 1.0, 0.0)
	layer.add_child(_flash)

	_camera = get_viewport().get_camera_2d()


func _physics_process(delta: float) -> void:
	if _is_done:
		return

	_time += delta
	var spool := clampf((_time - HOLD_TIME) / SPOOL_TIME, 0.0, 1.0)
	_train.warp_glow = spool * spool

	if not _has_burst:
		_set_rumble(spool * MAX_RUMBLE)

		if spool >= 1.0:
			_burst()

		return

	var since := _time - HOLD_TIME - SPOOL_TIME
	_train.warp_speed = WARP_JERK * since * since * 0.5
	_train.warp_trail += _train.warp_speed * delta
	_set_rumble(maxf(MAX_RUMBLE * (1.0 - since / 0.4), 0.0))

	var flash := FLASH_ALPHA * maxf(1.0 - since / FLASH_TIME, 0.0)
	var fade := clampf((since - FADE_START) / FADE_TIME, 0.0, 1.0)
	_flash.color = Color.WHITE.lerp(Color.BLACK, minf(fade * 2.0, 1.0))
	_flash.color.a = maxf(flash, fade)

	if fade >= 1.0:
		_is_done = true
		finished.emit()


# The camera stays where it is, the train and the ship leave.
func _burst() -> void:
	_has_burst = true
	Fx.shake(0.6)
	_train.message.emit("Mothership: jump")

	if _camera != null:
		var at := _camera.global_position
		_camera.top_level = true
		_camera.global_position = at

	var ship := _train.ship
	ship.collision_layer = 0
	ship.collision_mask = 0

	# Masks, not monitoring: the hangar keeps asking its areas what's inside every frame
	for area in ship.find_children("*", "Area2D", true, false):
		(area as Area2D).collision_mask = 0


func _set_rumble(amount: float) -> void:
	if _camera is ShipCamera:
		(_camera as ShipCamera).set_ambient_trauma(amount)
