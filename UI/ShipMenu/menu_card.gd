class_name MenuCard
extends PanelContainer

# A card: its box comes from the theme (PanelContainer), its extras from the current skin
# (MenuSkin.draw_card: corner brackets in Vector, nothing in Meridian). Put content in `body`.

var body := VBoxContainer.new()


func _init() -> void:
	body.add_theme_constant_override("separation", 8)
	add_child(body)


func _draw() -> void:
	MenuSkin.get_current().draw_card(self)
