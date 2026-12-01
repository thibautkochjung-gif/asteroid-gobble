class_name CutterDrone
extends Node2D

# One of the Lyre's cutter drones, while it's out in space. CutterRig owns it and steers it: this
# node only flies where it's told (fly_to) and draws itself. Docked drones are drawn by the rig.
# Like the mules, cutters aren't physics bodies: they fly over the rocks and never collide.
# wear (0 to 1) only goes up while cutting. It comes back with the drone.

const MAX_SPEED: float = 200.0 # px/s relative to what it's flying to, close by
const FAR_SPEED_PER_PX: float = 0.3 # px/s added per px of distance: far away, it hurries
const ACCELERATION: float = 320.0 # px/s²
const BODY_COLOR := Color("e3cf9f")
const BODY_DARK := Color("9c8a63")
const CORE_COLOR := Color("4a3560")
const EMITTER_COLOR := Color("e9a07c")
const WORN_COLOR := Color(0.89, 0.33, 0.11)
const OUTLINE_COLOR := Color(0.06, 0.055, 0.07)

var velocity := Vector2.ZERO
var wear: float = 0.0
var facing := Vector2.RIGHT # Where the emitter points: at the other drone of the pair, along the beam
var is_cutting: bool = false # Lights the emitter

var _age: float = 0.0


func _ready() -> void:
	top_level = true
	z_index = 21 # Over the rocks and the mules


func _process(delta: float) -> void:
	_age += delta
	queue_redraw()


# Steers toward `target`, which moves at `target_velocity`, and arrives there at that speed.
# Moves the drone. Returns the distance left.
func fly_to(target: Vector2, target_velocity: Vector2, delta: float) -> float:
	var to_target := target - global_position
	var distance := to_target.length()
	var cruise := minf(MAX_SPEED + distance * FAR_SPEED_PER_PX, MAX_SPEED * 4.0)
	var speed := minf(cruise, sqrt(2.0 * ACCELERATION * distance))
	var wanted := target_velocity + to_target / maxf(distance, 0.001) * speed
	velocity = velocity.move_toward(wanted, ACCELERATION * 2.0 * delta)
	global_position += velocity * delta
	return distance


# Holds on a point of a moving rock: no easing, the beam must stay where it cuts.
func hold_at(target: Vector2, target_velocity: Vector2) -> void:
	global_position = target
	velocity = target_velocity


# A shadow, a champagne spindle (redder as it wears), a violet core, the rose emitter toward facing.
func _draw() -> void:
	draw_set_transform(Vector2.ZERO, facing.angle())
	var body := BODY_COLOR.lerp(WORN_COLOR, wear * 0.8)
	var points := CutterDrone.get_outline()
	draw_colored_polygon(_shifted(points, Vector2(3, 4).rotated(-facing.angle())), Color(0.0, 0.0, 0.0, 0.35))
	draw_colored_polygon(_grown(points, 1.0), OUTLINE_COLOR)
	draw_colored_polygon(points, body)
	draw_rect(Rect2(-5, 2, 10, 2), BODY_DARK)
	draw_rect(Rect2(-3, -1, 2, 2), CORE_COLOR)

	var glow := 0.6 + 0.4 * sin(_age * 30.0) if is_cutting else 0.0
	draw_rect(Rect2(5, -1, 2, 2), EMITTER_COLOR.lerp(Color.WHITE, glow * 0.6))

	if is_cutting:
		draw_circle(Vector2(7, 0), 3.0 + glow * 1.5, Color(EMITTER_COLOR, 0.3))

	draw_set_transform(Vector2.ZERO)


# The spindle, nose toward +x. Shared with the rig, which draws the docked drones the same way.
static func get_outline() -> PackedVector2Array:
	return PackedVector2Array([Vector2(-9, 0), Vector2(-4, -5), Vector2(5, -5), Vector2(9, 0), Vector2(5, 5), Vector2(-4, 5)])


static func _shifted(points: PackedVector2Array, offset: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()

	for point in points:
		out.append(point + offset)

	return out


static func _grown(points: PackedVector2Array, amount: float) -> PackedVector2Array:
	var out := PackedVector2Array()

	for point in points:
		out.append(point + point.normalized() * amount)

	return out
