class_name SoundingRoom
extends Room

# A long-range ore sounder. Every pulse_interval it sends a pulse out to get_reach(): every rock in
# range shows on the map (even ones the player never saw), and the ones holding valuable ore are
# marked as ore signals, with no type or amount. The radar shows the signals apart from the other
# rocks. The scanners then tell what's inside (FieldSurvey).
# Bigger room, longer reach. Water ice doesn't count as ore.
# The work is done by the field (AsteroidField.sound): it knows the rocks, loaded or not.

signal pulsed(reach: float) # For the radar: draws the pulse going out

@export var pulse_interval: float = 4.0 # s
@export var base_reach: float = 2000.0 # px (1 px = 1 m)
@export var reach_per_texel: float = 8.0 # The Bucket's front slot (440 texels) reaches about 5.5 km

@export_group("Visuals")
@export var console_color: Color = Color(0.13, 0.15, 0.16)
@export var dish_color: Color = Color(0.62, 0.6, 0.55)
@export var screen_color: Color = Color(0.05, 0.12, 0.08)
@export var ring_color: Color = Color(0.45, 0.95, 0.55)

var signals_found: int = 0 # New ore signals over the run, for the status text

var _time_left: float = 1.0 # First pulse soon after the run starts
var _since_pulse: float = 99.0 # s, for the ring on the screen


func _process(delta: float) -> void:
	_since_pulse += delta
	_time_left -= delta

	if _time_left <= 0.0:
		_time_left = pulse_interval
		_pulse()

	if _since_pulse < 1.5:
		queue_redraw()


func get_reach() -> float:
	return base_reach + get_area_texels() * reach_per_texel


func _pulse() -> void:
	var field := AsteroidField.find(get_tree())

	if field == null or ship_rooms == null or ship_rooms.ship == null:
		return

	_since_pulse = 0.0
	var found := field.sound(ship_rooms.ship.global_position, get_reach())

	if found > 0:
		signals_found += found
		message.emit("Sounding: %d new ore signal%s" % [found, "s" if found > 1 else ""])

	pulsed.emit(get_reach())


func get_status_text() -> String:
	return "Reach %.1f km · %d signals" % [get_reach() / BeltSettings.PX_PER_KM, signals_found]


# A dish against the back wall, and a small scope that shows the pulse going out.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)
	draw_rect(inner, console_color)

	var side := minf(inner.size.x, inner.size.y)
	var screen := Rect2(inner.get_center() - Vector2.ONE * snap_texel(side * 0.35), Vector2.ONE * snap_texel(side * 0.7))
	draw_rect(screen, screen_color)

	var center := screen.get_center()
	draw_rect(Rect2(center - Vector2.ONE * TEXEL * 0.5, Vector2.ONE * TEXEL), ring_color)

	if _since_pulse < 1.5:
		var t := _since_pulse / 1.5
		var radius := snap_texel(screen.size.x * 0.5 * t)
		var color := Color(ring_color, 1.0 - t)
		var steps := maxi(8, ceili(TAU * radius / TEXEL))

		for i in steps:
			var point := center + Vector2.from_angle(TAU * i / steps) * radius
			draw_rect(Rect2(Vector2(snap_texel(point.x), snap_texel(point.y)) - Vector2.ONE * TEXEL * 0.5, Vector2.ONE * TEXEL), color)

	# Dish on the back wall
	var dish := Rect2(inner.position.x, center.y - TEXEL * 3.0, TEXEL * 2.0, TEXEL * 6.0)
	draw_rect(dish, dish_color)
