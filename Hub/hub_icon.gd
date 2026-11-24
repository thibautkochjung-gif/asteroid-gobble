class_name HubIcon
extends Control

# A small glyph drawn in code, for buttons that show only an icon. Ignores the mouse: the button under it gets the clicks.
enum Glyph { BALANCE, CLOSE }

var glyph: Glyph = Glyph.BALANCE
var glyph_color: Color = Color.WHITE


func _init(kind: Glyph = Glyph.BALANCE, color: Color = Color.WHITE) -> void:
	glyph = kind
	glyph_color = color
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _draw() -> void:
	var centre := size * 0.5
	var r := minf(size.x, size.y) * 0.32

	match glyph:
		Glyph.BALANCE:
			draw_line(centre + Vector2(0.0, -r), centre + Vector2(0.0, r), glyph_color, 2.0)
			draw_line(centre + Vector2(-r, -r * 0.6), centre + Vector2(r, -r * 0.6), glyph_color, 2.0)
			draw_line(centre + Vector2(-r * 0.6, r), centre + Vector2(r * 0.6, r), glyph_color, 2.0)
			draw_circle(centre + Vector2(0.0, -r), 3.0, glyph_color)
		Glyph.CLOSE:
			draw_line(centre + Vector2(-r, -r), centre + Vector2(r, r), glyph_color, 2.5)
			draw_line(centre + Vector2(r, -r), centre + Vector2(-r, r), glyph_color, 2.5)
