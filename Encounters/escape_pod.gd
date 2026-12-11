class_name EscapePod
extends Node2D

# A pilot who punched out (NpcPilot.eject): a small capsule with a blinking light, drifting away
# from the wreck. Nothing to do with it: it fades out after a while.

const LIFETIME: float = 30.0
const FADE_TIME: float = 4.0

var velocity: Vector2 = Vector2.ZERO
var spin: float = 0.0

var _age: float = 0.0


static func launch(parent: Node, at: Vector2, start_velocity: Vector2) -> EscapePod:
	var pod := EscapePod.new()
	pod.velocity = start_velocity
	pod.spin = randf_range(-2.0, 2.0)
	parent.add_child(pod)
	pod.global_position = at
	pod.z_index = 2
	Fx.spawn_explosion(at, start_velocity.normalized(), Color(0.9, 0.7, 0.4), Vector2.ZERO)
	return pod


func _process(delta: float) -> void:
	_age += delta
	global_position += velocity * delta
	rotation += spin * delta
	spin = move_toward(spin, 0.0, delta * 0.3)
	modulate.a = clampf((LIFETIME - _age) / FADE_TIME, 0.0, 1.0)

	if _age >= LIFETIME:
		queue_free()

	queue_redraw()


func _draw() -> void:
	var body := Rect2(Vector2(-6.0, -4.0), Vector2(12.0, 8.0))
	draw_rect(body.grow(2.0), Color(0.06, 0.055, 0.07))
	draw_rect(body, Color(0.85, 0.82, 0.72))
	draw_rect(Rect2(Vector2(2.0, -2.0), Vector2(3.0, 4.0)), Color(0.3, 0.55, 0.7))

	if fmod(_age, 0.8) < 0.4:
		draw_circle(Vector2(-4.0, 0.0), 2.0, Color(1.0, 0.25, 0.2))
