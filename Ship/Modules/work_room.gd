class_name WorkRoom
extends Room

# Base for the rooms that work on their own during a run, eating cells from the ore bins:
# the fab shop and the weld shop (rock), the ice still (water ice).
# - Bigger room, faster work: get_work_speed() is 1 for a room of REFERENCE_AREA_TEXELS and scales
#   with the floor area.
# - An on/off switch in the ship menu (Modules tab). The fab shop and the weld shop share the
#   rock with no priority: the player turns one off to leave the rock to the other.
# - When it runs out of cells it says so once on the terminal (set_blocked), and its terminal line
#   reads NO STOCK until cells come back.

const REFERENCE_AREA_TEXELS: float = 440.0 # The Bucket's front slot (20x22 texels)

@export_group("Lamp")
@export var lamp_idle_color: Color = Color(0.25, 0.4, 0.3)
@export var lamp_working_color: Color = Color(0.95, 0.65, 0.2)
@export var lamp_blocked_color: Color = Color(0.95, 0.25, 0.2)
@export var lamp_off_color: Color = Color(0.18, 0.18, 0.2)

var is_working: bool = false # Busy on something this frame
var is_blocked: bool = false # Wants to work but has no cells to work with


func get_work_speed() -> float:
	return get_area_texels() / REFERENCE_AREA_TEXELS


func has_switch() -> bool:
	return true


# Says it once on the terminal when it runs dry, and redraws.
func set_blocked(blocked: bool, text: String) -> void:
	if blocked == is_blocked:
		return

	is_blocked = blocked

	if blocked:
		message.emit(text)

	queue_redraw()


# A one-texel lamp in the room's front corner: dark off, green idle, amber working, red blocked.
func draw_lamp(at: Vector2) -> void:
	var color := lamp_idle_color

	if not is_on:
		color = lamp_off_color
	elif is_blocked:
		color = lamp_blocked_color
	elif is_working:
		color = lamp_working_color

	draw_rect(Rect2(at, Vector2.ONE * TEXEL), color)
