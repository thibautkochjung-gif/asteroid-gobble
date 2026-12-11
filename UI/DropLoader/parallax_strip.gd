class_name ParallaxStrip
extends Control

# One layer of the loading screen's backdrop (DropLoader): a painted picture that tiles sideways,
# scrolled to the left at its own speed. Layers at different speeds slide past each other, so the
# still mothership in front of them seems to fly. Scaled to the control's height.

var texture: Texture2D
var speed: float = 0.0 # px/s in the picture's own pixels: scaled with the height like the picture

var _offset: float = 0.0 # px on screen, how far the tiles have moved


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR # Painted, not pixel art: smooth when scaled
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	if texture == null:
		return

	var tile_width := _get_tile_width()
	_offset = fmod(_offset + speed * _get_ratio() * delta, tile_width)
	queue_redraw()


func _draw() -> void:
	if texture == null:
		return

	var tile_width := _get_tile_width()
	var x := -_offset

	while x < size.x:
		draw_texture_rect(texture, Rect2(x, 0.0, tile_width, size.y), false)
		x += tile_width


# Screen px per picture px.
func _get_ratio() -> float:
	return size.y / texture.get_height()


func _get_tile_width() -> float:
	return maxf(texture.get_width() * _get_ratio(), 1.0)
