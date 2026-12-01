extends "res://_tools/halcyon/halcyon_skin_base.gd"

# MOCKUP. Menu proposal C · Instrument: smoked violet glass over a view that keeps moving. The
# menu slows time (×0.1) instead of pausing, and keeps an assay column of the built-in scanner on
# the right whatever the tab (both shown by the capture tool only). Jura, a thin technical face,
# for the text; champagne pills for the picked tab; rounded corners.


func _init() -> void:
	title_font = _font("italiana_regular.ttf")
	heading_font = _font("jura_medium.ttf")
	body_font = _font("jura_light.ttf")
	value_font = _font("dm_mono_regular.ttf")
	tab_font = _font("jura_medium.ttf")

	accent = Color("e3cf9f")
	text = Color("f1e7d0")
	dim = Color("a28fb0")
	line = Color(0.89, 0.81, 0.62, 0.22)
	track = Color(0.0, 0.0, 0.0, 0.3)
	warn = Color("e9a07c")
	bad = Color("ff4f6a")
	on_accent = Color("1a0f22")
	stripe_color = Color(0.89, 0.81, 0.62, 0.3)
	stripe_height = 1.0
	title_text = "Halcyon"
	prompt_title_text = "Mark this place"
	uppercase = false
	chip_marks = ["●  ", "○  "]

	background = Color(0.075, 0.04, 0.11, 0.8) # Smoked glass
	frame_color = Color(0.89, 0.81, 0.62, 0.45)
	frame_width = 1
	band_color = Color(0.0, 0.0, 0.0, 0.0)
	card_color = Color(0.0, 0.0, 0.0, 0.22)
	card_border = Color(0.89, 0.81, 0.62, 0.14)
	button_color = Color(0.0, 0.0, 0.0, 0.2)
	band_text = Color("e3cf9f")
	band_dim = Color("a28fb0")
	tab_text = Color("a28fb0")
	tab_on_text = Color("1a0f22")
	tab_on_fill = Color("e3cf9f")
	tab_style = &"pill"
	corner_radius = 8
	title_size = 28
	body_size = 15
	small_size = 13
	heading_size = 14
	tab_size = 15
	side_margin = 26.0


func draw_card(_card: Control) -> void:
	pass
