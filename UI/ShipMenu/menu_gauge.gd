class_name MenuGauge
extends Control

# A bar filled up to `ratio`, drawn by the current skin (MenuSkin.draw_gauge): segmented in Vector,
# one rounded fill in Meridian. Height comes from custom_minimum_size.y (MenuSkin.make_bar sets it).
# Not "MenuBar": Godot already has a MenuBar node.

var ratio: float = 0.0:
	set(value):
		ratio = clampf(value, 0.0, 1.0)
		queue_redraw()
var color: Color = Color.WHITE:
	set(value):
		color = value
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(40.0, 10.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	MenuSkin.get_current().draw_gauge(self, ratio, color)
