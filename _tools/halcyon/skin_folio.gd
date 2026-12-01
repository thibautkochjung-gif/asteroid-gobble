extends "res://_tools/halcyon/halcyon_skin_base.gd"

# MOCKUP. Menu proposal B · Folio: the menu as a calibration certificate. Ivory paper and violet
# ink for the pages, a deep violet spine on the left carrying the tabs as roman numerals (the
# capture tool moves the tabs there: ShipMenu has no side rail yet). The picked tab is a paper
# bookmark joined to the page.


func _init() -> void:
	title_font = _font("italiana_regular.ttf")
	heading_font = _font("instrument_serif_italic.ttf")
	body_font = _font("instrument_serif_regular.ttf")
	value_font = _font("dm_mono_regular.ttf")
	tab_font = _font("instrument_serif_regular.ttf")

	accent = Color("5b2d86") # Amethyst ink
	text = Color("2a1838")
	dim = Color("7d6b84")
	line = Color("c9b991")
	track = Color("e2d5b6")
	warn = Color("b3622a")
	bad = Color("b8233a")
	on_accent = Color("f3ead3")
	stripe_color = Color("2a1838")
	stripe_height = 0.0
	title_text = "Halcyon Instruments"
	prompt_title_text = "Mark this place"
	uppercase = false
	chip_marks = ["✓  ", "    "]

	background = Color("efe5cc") # Paper
	frame_color = Color("2a1838")
	frame_width = 1
	band_color = Color("1b1026")
	card_color = Color("e7dbbd")
	card_border = Color("cdbd95")
	button_color = Color("e7dbbd")
	band_text = Color("e3cf9f")
	band_dim = Color("a893b0")
	tab_text = Color("b6a2bd")
	tab_on_text = Color("2a1838")
	tab_on_fill = Color("efe5cc")
	tab_style = &"plate"
	heading_size = 19
	side_margin = 30.0


# A ruled top edge, like a form.
func draw_card(card: Control) -> void:
	card.draw_line(Vector2(0.0, 0.5), Vector2(card.size.x, 0.5), text, 2.0)
