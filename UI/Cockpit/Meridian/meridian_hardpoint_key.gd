@tool
class_name MeridianHardpointKey
extends HudHardpointButton

# A hardpoint's key in the Meridian cockpit: a rounded sky-blue key, the weapon on the left, the
# mouse button on the right. Same states as Garrow's push-button (HudHardpointButton), drawn the
# Meridian way: during a cooldown the sky fill grows back from the left; the pair that isn't
# active is drawn as plain grey keys.

const RADIUS: int = 8


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var face := MeridianPalette.SKY
	var ink := MeridianPalette.INK
	var key_ink := MeridianPalette.INK_SOFT
	var shown_title := title
	var refill := -1.0 # Share of the face filled back in during a cooldown; -1: no refill bar

	match state:
		State.FIRING:
			face = MeridianPalette.SKY_LIT
			_draw_box(rect.grow(3.0), Color(MeridianPalette.SKY_LIT, 0.18))
		State.COOLDOWN:
			face = MeridianPalette.RAISED
			ink = MeridianPalette.TEXT
			key_ink = MeridianPalette.DIM
			refill = 1.0 - cooldown
		State.BROKEN:
			face = MeridianPalette.BAD.darkened(0.45)
			ink = MeridianPalette.TEXT
			key_ink = MeridianPalette.DIM
			shown_title = "Broken"
		State.EMPTY:
			face = MeridianPalette.DEEP
			ink = MeridianPalette.DIMMER
			key_ink = MeridianPalette.DIMMER
			shown_title = "Empty"

	if not selected:
		# The other pair: LMB and RMB fire the active one
		face = MeridianPalette.RAISED if state != State.EMPTY else MeridianPalette.DEEP
		ink = MeridianPalette.DIM if state != State.EMPTY else MeridianPalette.DIMMER
		key_ink = MeridianPalette.DIMMER
		refill = -1.0

	_draw_box(rect, face)

	if refill > 0.0:
		_draw_box(Rect2(rect.position, Vector2(maxf(rect.size.x * refill, RADIUS * 2.0), rect.size.y)), Color(MeridianPalette.SKY, 0.45))

	var used_title_font := title_font if title_font != null else get_theme_default_font()
	var used_key_font := key_font if key_font != null else get_theme_default_font()
	var key_width := used_key_font.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, key_size).x
	var padding := 9.0
	var title_rect := Rect2(padding, 0.0, size.x - key_width - padding * 2.5, size.y)
	var fitted := HudText.fit_size(used_title_font, shown_title, title_rect.size.x, title_size)
	var title_baseline := (size.y + used_title_font.get_ascent(fitted) - used_title_font.get_descent(fitted)) / 2.0
	draw_string(used_title_font, Vector2(padding, title_baseline), shown_title, HORIZONTAL_ALIGNMENT_LEFT, title_rect.size.x, fitted, ink)

	var key_baseline := (size.y + used_key_font.get_ascent(key_size) - used_key_font.get_descent(key_size)) / 2.0
	draw_string(used_key_font, Vector2(size.x - padding - key_width, key_baseline), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, key_size, key_ink)


func _draw_box(rect: Rect2, color: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(RADIUS)
	draw_style_box(box, rect)
