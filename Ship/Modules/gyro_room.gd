class_name GyroRoom
extends Room

# A reaction wheel. It cancels the spin that lopsided thrust would give the ship: a strafe on the
# Bucket, a damaged engine on a twin-engine hull. It never turns the ship for the player: turning
# stays on the thrusters.
# ShipMovement works out the torque the translation burns put on the ship each physics frame,
# asks ShipRooms how much torque the gyros can give (get_max_torque, summed over every gyro room)
# and applies the opposite, capped. What's left over still spins the ship: a bigger room cancels more.
# A gyro is a spinning mass pushing back on the hull, so it uses apply_torque() rather than a force
# at an offset: there's nothing to push against outside the ship.

const SPOKE_COUNT: int = 3
const EFFORT_SMOOTHING: float = 6.0 # 1/s. The wheel speeds up and slows down instead of jumping

# Torque per texel of floor. Sized so the smallest slot in use (the Crab's 15x14 rear slot) still cancels
# the Crab's main burn with a drained drop tank on one side (about 28 500). A broken main engine needs a bigger room.
@export var torque_per_texel: float = 200.0

@export_group("Visuals")
@export var housing_color: Color = Color(0.2, 0.21, 0.24)
@export var rim_color: Color = Color(0.62, 0.6, 0.55)
@export var spoke_color: Color = Color(0.42, 0.41, 0.4)
@export var hub_color: Color = Color(0.85, 0.7, 0.25)
@export var idle_lamp_color: Color = Color(0.25, 0.4, 0.3)
@export var busy_lamp_color: Color = Color(0.95, 0.65, 0.2)
@export var full_lamp_color: Color = Color(0.95, 0.25, 0.2)
@export var idle_spin: float = 1.5 # rad/s, always turning
@export var effort_spin: float = 14.0 # rad/s added at full effort

var effort: float = 0.0 # 0..1, share of the room's torque in use this frame. Set by ShipRooms

var _shown_effort: float = 0.0 # Smoothed, for the drawing
var _angle: float = 0.0


func _process(delta: float) -> void:
	_shown_effort = lerpf(_shown_effort, effort, minf(1.0, EFFORT_SMOOTHING * delta))
	_angle = fposmod(_angle + (idle_spin + effort_spin * _shown_effort) * delta, TAU)
	queue_redraw()


func get_max_torque() -> float:
	return get_area_texels() * torque_per_texel


func get_fill_ratio() -> float:
	return effort


func get_status_text() -> String:
	if effort <= 0.01:
		return "Idle"

	if effort >= 0.99:
		return "At its limit"

	return "Correcting %d%%" % roundi(effort * 100.0)


# A housing, the wheel inside it (rim, spokes, hub), and a lamp: green idle, amber working,
# red when the wheel can't cancel all the spin.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)
	draw_rect(inner, housing_color)

	var center := Vector2(snap_texel(inner.get_center().x), snap_texel(inner.get_center().y))
	var radius := snap_texel(minf(inner.size.x, inner.size.y) * 0.5 - TEXEL)

	if radius < TEXEL * 2.0:
		return

	_draw_ring(center, radius)

	for i in SPOKE_COUNT:
		var direction := Vector2.from_angle(_angle + TAU * i / SPOKE_COUNT)
		_draw_texel_line(center, center + direction * (radius - TEXEL), spoke_color)

	draw_rect(Rect2(center - Vector2.ONE * TEXEL, Vector2.ONE * TEXEL * 2.0), hub_color)

	var lamp_color := idle_lamp_color

	if effort >= 0.99:
		lamp_color = full_lamp_color
	elif effort > 0.01:
		lamp_color = busy_lamp_color

	draw_rect(Rect2(inner.position, Vector2.ONE * TEXEL), lamp_color)


# One texel per step around the circle, so the rim keeps the pixel-art look.
func _draw_ring(center: Vector2, radius: float) -> void:
	var steps := maxi(12, ceili(TAU * radius / TEXEL))

	for i in steps:
		var point := center + Vector2.from_angle(TAU * i / steps) * radius
		draw_rect(Rect2(_snap_point(point) - Vector2.ONE * TEXEL * 0.5, Vector2.ONE * TEXEL), rim_color)


func _draw_texel_line(from: Vector2, to: Vector2, color: Color) -> void:
	var steps := maxi(1, ceili(from.distance_to(to) / TEXEL))

	for i in steps + 1:
		var point := from.lerp(to, float(i) / steps)
		draw_rect(Rect2(_snap_point(point) - Vector2.ONE * TEXEL * 0.5, Vector2.ONE * TEXEL), color)


func _snap_point(point: Vector2) -> Vector2:
	return Vector2(snap_texel(point.x), snap_texel(point.y))
