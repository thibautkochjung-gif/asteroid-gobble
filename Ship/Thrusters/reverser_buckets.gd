class_name ReverserBuckets
extends Node2D

# The Brakeman's clamshell reversers (ThrusterModel.reverse_ratio), drawn on the main engine's exit.
# Stowed, the two buckets lie along the bell's sides. Braking, they swing shut behind the nozzle
# and the flow spills out of their lips, forward and outward (Thruster adds those two flames).
# In the thruster's space: +x is where the exhaust goes, so the hull is on the -x side.
# Drawn above the hull (z_index), on 2 px texels like the hulls.
# The hydraulics are heard through the hull: a heavy clunk as they swing shut, a lighter one opening.

const TEXEL: float = 2.0
const SWING_SPEED: float = 5.0 # Closed share per second
const CLOSE_STREAMS: Array[AudioStream] = [preload("res://Ship/Sounds/eng_reverser_close.wav")]
const OPEN_STREAMS: Array[AudioStream] = [preload("res://Ship/Sounds/eng_reverser_open.wav")]
const SOUND_VOLUME_DB: float = -4.0

@export var exit_half_width: float = 12.0 # Half the bell's mouth (the hull's engine_exit_half_width)
@export var bucket_color: Color = Color(0.83, 0.64, 0.16)
@export var bucket_dark_color: Color = Color(0.54, 0.42, 0.09)
@export var outline_color: Color = Color(0.06, 0.055, 0.07)
@export var hinge_color: Color = Color(0.17, 0.17, 0.19)

var closed: float = 0.0 # 0 stowed, 1 shut behind the nozzle

var _is_closing: bool = false
var _close_sound: SfxShot
var _open_sound: SfxShot


func _ready() -> void:
	z_index = 1
	_close_sound = SfxShot.make(CLOSE_STREAMS, SOUND_VOLUME_DB)
	_open_sound = SfxShot.make(OPEN_STREAMS, SOUND_VOLUME_DB)
	add_child(_close_sound)
	add_child(_open_sound)


# Swings toward shut while the reverser pushes, back to stowed otherwise.
func update_closed(is_reversing: bool, delta: float) -> void:
	var target := 1.0 if is_reversing else 0.0

	if is_reversing != _is_closing:
		_is_closing = is_reversing
		_play_swing()

	if is_equal_approx(closed, target):
		return

	closed = move_toward(closed, target, SWING_SPEED * delta)
	queue_redraw()


# The swing that starts now drowns out the one it interrupts.
func _play_swing() -> void:
	if _is_closing:
		_open_sound.stop()
		_close_sound.play_take()
	else:
		_close_sound.stop()
		_open_sound.play_take()


# True once the buckets are closed enough to turn the flow.
func is_shut() -> bool:
	return closed > 0.8


# Where a lip is, for the reverser flame on that side (side: -1 or 1).
func get_lip(side: float) -> Vector2:
	return Vector2(-TEXEL, side * (exit_half_width + TEXEL * 3.0))


func _draw() -> void:
	for side: float in [-1.0, 1.0]:
		var hinge := Vector2(TEXEL * 0.5, side * (exit_half_width + TEXEL * 1.5))
		var stowed_tip := Vector2(-exit_half_width, side * (exit_half_width + TEXEL * 2.5))
		var shut_tip := Vector2(exit_half_width * 0.9, side * TEXEL * 1.5)
		var tip := stowed_tip.lerp(shut_tip, closed)
		_draw_bucket(hinge, tip, side)


# A thick plate from the hinge to the tip, its outer face lit, its inner face in shade.
func _draw_bucket(hinge: Vector2, tip: Vector2, side: float) -> void:
	var along := (tip - hinge).normalized()
	var outward := Vector2(along.y, -along.x)

	if outward.y * side < 0.0:
		outward = -outward

	var thickness := TEXEL * 2.0
	var plate := PackedVector2Array([hinge, tip, tip + outward * thickness, hinge + outward * thickness])
	var shade := PackedVector2Array([hinge, tip, tip + outward * TEXEL * 0.75, hinge + outward * TEXEL * 0.75])
	var rim := PackedVector2Array([hinge - outward * TEXEL * 0.5, tip - outward * TEXEL * 0.5, tip + outward * (thickness + TEXEL * 0.5), hinge + outward * (thickness + TEXEL * 0.5)])
	draw_colored_polygon(rim, outline_color)
	draw_colored_polygon(plate, bucket_color)
	draw_colored_polygon(shade, bucket_dark_color)
	draw_rect(Rect2(hinge - Vector2(TEXEL * 1.5, TEXEL * 1.5), Vector2(TEXEL * 3.0, TEXEL * 3.0)), hinge_color)
