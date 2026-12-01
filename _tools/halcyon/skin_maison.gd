extends "res://_tools/halcyon/halcyon_skin_base.gd"

# MOCKUP. Menu proposal A · Maison: the house style, kept classic. Deep violet lacquer, champagne
# hairlines, Italiana for the titles and Instrument Serif for the text. Same layout as the other
# brands (band on top), picked tab underlined like a signature, cards framed by a double hairline.


func _init() -> void:
	title_font = _font("italiana_regular.ttf")
	heading_font = _font("italiana_regular.ttf")
	body_font = _font("instrument_serif_regular.ttf")
	value_font = _font("dm_mono_regular.ttf")
	tab_font = _font("instrument_serif_regular.ttf")

	accent = Color("e3cf9f") # Champagne
	text = Color("f1e7d0")
	dim = Color("9d88a8")
	line = Color("4a3560")
	track = Color("120a1a")
	warn = Color("e9a07c")
	bad = Color("ff4f6a")
	on_accent = Color("1a0f22")
	stripe_color = Color("e3cf9f", 0.55)
	stripe_height = 1.0
	title_text = "Halcyon Instruments"
	prompt_title_text = "Mark this place"
	uppercase = false
	chip_marks = ["", ""]

	background = Color(0.086, 0.051, 0.122, 0.97)
	frame_color = Color("9c8a63")
	frame_width = 1
	band_color = Color(0.086, 0.051, 0.122, 0.0)
	card_color = Color("1d1229")
	card_border = Color("3a2a4c")
	button_color = Color("1d1229")
	band_text = Color("e3cf9f")
	band_dim = Color("9d88a8")
	tab_text = Color("9d88a8")
	tab_on_text = Color("e3cf9f")
	tab_style = &"underline"
	heading_size = 17
	side_margin = 30.0


# A second hairline inside each card, and a small lozenge on the top edge.
func draw_card(card: Control) -> void:
	var inner := Rect2(Vector2.ZERO, card.size).grow(-4.0)
	card.draw_rect(inner, Color(accent, 0.16), false, 1.0)
	var top := Vector2(card.size.x / 2.0, 0.0)
	card.draw_colored_polygon(PackedVector2Array([top + Vector2(0.0, -4.0), top + Vector2(4.0, 0.0), top + Vector2(0.0, 4.0), top + Vector2(-4.0, 0.0)]), Color(accent, 0.8))
