extends Control

# MOCKUP. Base of the three Halcyon cockpit faces: fonts, drawing helpers and the layout hooks the
# mock cockpit calls. Each proposal extends it and draws `view` in _draw().

const PALETTE := preload("res://_tools/halcyon/halcyon_palette.gd")

@export var display: Font # Italiana: big numerals and titles
@export var serif: Font # Instrument Serif: labels
@export var italic: Font # Instrument Serif italic: the log, captions
@export var mono: Font # DM Mono: small figures
@export var thin: Font # Jura light: scales

var view: Dictionary = {}

var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_time += delta


# Puts the radar and the log where this face wants them.
func place(_cockpit: Control) -> void:
	pass


func get_free_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2(Vector2.ZERO, cockpit_size)


func get_key_hints_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2((cockpit_size.x - 800.0) / 2.0, cockpit_size.y - 140.0, 800.0, 48.0)


func get_contracts_position(cockpit: Control) -> Vector2:
	return Vector2(cockpit.size.x - 24.0 - HudContracts.WIDTH, 200.0)


# --- Helpers


func _text(font: Font, at: Vector2, words: String, font_size: int, color: Color, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string(font, at, words, alignment, width, font_size, color)


func _text_width(font: Font, words: String, font_size: int) -> float:
	return font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x


func _line(from: Vector2, to: Vector2, color: Color, width: float = 1.0) -> void:
	draw_line(from, to, color, width, true)


func _ring(center: Vector2, radius: float, color: Color, width: float = 1.0) -> void:
	draw_arc(center, radius, 0.0, TAU, 96, color, width, true)


# Angles in degrees, 0 = up the screen, clockwise.
func _arc(center: Vector2, radius: float, from_degrees: float, to_degrees: float, color: Color, width: float = 1.0) -> void:
	var steps := maxi(int(absf(to_degrees - from_degrees) / 3.0), 4)
	draw_arc(center, radius, deg_to_rad(from_degrees - 90.0), deg_to_rad(to_degrees - 90.0), steps, color, width, true)


func _polar(center: Vector2, radius: float, degrees: float) -> Vector2:
	return center + Vector2.from_angle(deg_to_rad(degrees - 90.0)) * radius


func _blink(color: Color, period: float = 0.5) -> Color:
	return color if fmod(_time, period * 2.0) < period else Color(color, 0.25)


func _state_color(state: int) -> Color:
	match state:
		HudAnnunciator.State.CAUTION:
			return PALETTE.ROSE
		HudAnnunciator.State.ALARM:
			return _blink(PALETTE.CRIMSON)

	return PALETTE.PLUM


func _is_lit(state: int) -> bool:
	return state != HudAnnunciator.State.OFF


func _status_color(state: StringName) -> Color:
	match state:
		&"on":
			return PALETTE.CHAMPAGNE
		&"warn":
			return PALETTE.ROSE
		&"bad":
			return _blink(PALETTE.CRIMSON)

	return PALETTE.PLUM


func _key_color(state: StringName) -> Color:
	match state:
		&"ready", &"engaged", &"firing":
			return PALETTE.CHAMPAGNE
		&"cooldown":
			return PALETTE.CHAMPAGNE_DIM
		&"broken":
			return _blink(PALETTE.CRIMSON)

	return PALETTE.PLUM


func _material_name(id: int) -> String:
	return CellMaterials.get_material(id).display_name


func _material_color(id: int) -> Color:
	return CellMaterials.get_material(id).color


# World point to this face's space (the cockpit is scaled to the design size).
func _to_face(world: Vector2) -> Vector2:
	var canvas: Transform2D = view.get("canvas", Transform2D.IDENTITY)
	return canvas * world / get_parent().scale.x


# Major and minor tick steps (m/s) for a speed scale up to tape_max: about 7 numerals.
func _speed_steps(tape_max: float) -> Vector2:
	for major: float in [20.0, 50.0, 100.0, 200.0, 500.0]:
		if tape_max / major <= 7.0:
			return Vector2(major, major / 5.0)

	return Vector2(1000.0, 200.0)


# Screen px (in this face's space) per world px.
func _world_scale() -> float:
	var canvas: Transform2D = view.get("canvas", Transform2D.IDENTITY)
	return canvas.get_scale().x / get_parent().scale.x


static func format_credits(amount: float) -> String:
	var digits := str(roundi(amount))
	var grouped := ""

	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			grouped += " "

		grouped += digits[i]

	return grouped + " cr"
