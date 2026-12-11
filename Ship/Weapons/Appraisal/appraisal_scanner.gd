class_name AppraisalScanner
extends HardpointWeapon

# Tells what a wreck is worth taking apart. Hold the fire button: a scan line sweeps a narrow cone
# ahead of the muzzle, like the ore scanner's. A wreck (or a piece of one) the line stays on for
# appraise_time is appraised (WreckSalvage.appraise), for good, with every piece cut from it:
# - AppraisalOverlay outlines each module on it, coloured by condition (WreckSalvage.get_condition_color:
#   green good, yellow fair, orange poor, red bad, black when cells are missing);
# - the flight computer's hover readout (RockReadout) lists its modules and their condition.
# It sees nothing in rock.

const TEXEL: float = 2.0
const FADE_STEPS: int = 6

@export var max_range: float = 700.0
@export var cone_degrees: float = 18.0
@export var sweep_speed: float = 2.4 # rad/s of the sweep's back-and-forth (sine phase)
@export var rays_per_frame: int = 4
@export var appraise_time: float = 0.8 # s of the line on a wreck

@export_group("Look")
@export var beam_color: Color = Color(1.0, 0.72, 0.3)

var is_scanning: bool = false

var _phase: float = 0.0
var _time: float = 0.0
var _progress: Dictionary[WreckSalvage, float] = {} # Wreck -> s the line has spent on it


func _ready() -> void:
	AppraisalOverlay.ensure(get_tree())


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _physics_process(delta: float) -> void:
	is_scanning = Input.is_action_pressed(fire_action) and get_performance() > 0.0

	if not is_scanning:
		reset_aim(delta)
		return

	update_aim(delta)
	var strength := get_performance()
	_phase += sweep_speed * delta
	var from := muzzle.global_position
	var forward := get_forward()
	var rocks := Asteroid.find_near(get_tree(), from + forward * max_range * 0.5, max_range * 0.5)
	var touched: Dictionary[WreckSalvage, bool] = {}
	var half_cone := deg_to_rad(cone_degrees) * 0.5

	for i in rays_per_frame:
		var angle := get_sweep_angle() + randf_range(-half_cone, half_cone) * 0.15
		var to := from + forward.rotated(angle) * max_range

		for rock in rocks:
			if not is_instance_valid(rock) or rock.salvage == null or rock.salvage.appraised or touched.has(rock.salvage):
				continue

			if rock.may_cross(from, to) and not rock.get_cells_on_ray(from, to, 1).is_empty():
				touched[rock.salvage] = true

	for salvage in touched:
		_progress[salvage] = _progress.get(salvage, 0.0) + delta * strength

		if _progress[salvage] >= appraise_time:
			_progress.erase(salvage)
			salvage.appraise(get_tree())
			message.emit("Appraised: %s wreck" % salvage.get_hull_name().to_lower())


func get_sweep_angle() -> float:
	return sin(_phase) * deg_to_rad(cone_degrees) * 0.5


func _draw() -> void:
	if is_scanning:
		_draw_beam()

	_draw_body()


func _draw_beam() -> void:
	var half_cone := deg_to_rad(cone_degrees) * 0.5
	var edge := Color(beam_color, 0.16)
	_draw_fading_ray(-half_cone, edge, 1.0)
	_draw_fading_ray(half_cone, edge, 1.0)
	_draw_fading_ray(get_sweep_angle(), Color(beam_color, 0.8), 2.0)


func _draw_fading_ray(angle: float, color: Color, width: float) -> void:
	var direction := Vector2.from_angle(angle)
	var points := PackedVector2Array()
	var colors := PackedColorArray()

	for i in FADE_STEPS + 1:
		var share := float(i) / FADE_STEPS
		var faded := color
		faded.a *= 1.0 - share * share
		points.append(muzzle.position + direction * max_range * share)
		colors.append(faded)

	draw_polyline_colors(points, colors, width)


# A squat grey housing with a brass loupe on its nose, and a tally of lamps that ticks while it reads.
func _draw_body() -> void:
	var housing := Rect2(-TEXEL * 2.0, -TEXEL * 2.5, muzzle.position.x, TEXEL * 5.0)
	draw_rect(housing.grow(TEXEL * 0.5), CockpitPalette.OUTLINE)
	draw_rect(housing, Color(0.34, 0.33, 0.31))
	draw_rect(Rect2(housing.position, Vector2(housing.size.x, TEXEL)), Color(0.46, 0.45, 0.42))
	var loupe := Rect2(housing.end.x - TEXEL * 0.5, -TEXEL * 2.0, TEXEL * 2.0, TEXEL * 4.0)
	draw_rect(loupe.grow(TEXEL * 0.5), CockpitPalette.OUTLINE)
	draw_rect(loupe, Color(0.72, 0.55, 0.22))
	draw_rect(Rect2(loupe.position.x + TEXEL * 0.5, loupe.position.y + TEXEL, TEXEL, TEXEL * 2.0), beam_color if is_scanning else Color(0.3, 0.24, 0.14))

	for i in 3:
		var is_lit := is_scanning and int(_time * 5.0) % 3 == i
		draw_rect(Rect2(TEXEL * (i * 2.0 - 1.0), TEXEL * 0.5, TEXEL, TEXEL), beam_color if is_lit else Color(0.2, 0.16, 0.1))
