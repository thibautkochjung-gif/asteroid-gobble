class_name DemoCompletePanel
extends HubPanel

# The demo's last word: every hull and module it holds has been owned (GameState.is_demo_complete).
# Shown once per save by the hub, when no other panel is open. The save carries on as before.


func _init() -> void:
	super("DEMO COMPLETE", "Union Ring Four · dispatch")


func _build() -> void:
	body.add_child(HubStyle.caption("All demo content unlocked", HubStyle.GOOD))
	body.add_child(HubStyle.strong("Thanks for playing the demo", HubStyle.HEADING_SIZE))

	for text: String in [
		"You've owned every hull and every module this demo has. That's all of its content unlocked.",
		"Your save keeps going: the belt is still out there, so fly as long as you like.",
		"The full game goes deeper into the belt, with more ships and modules, wrecks to salvage, gas to harvest and factories at the station.",
	]:
		body.add_child(_paragraph(text))

	body.add_child(HubStyle.rule())
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	body.add_child(row)
	row.add_child(HubStyle.swatch(HubStyle.GOOD))
	var note := HubStyle.label("Tell us what you thought: the pause menu has a feedback button.", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(note)

	var keep_flying := HubStyle.primary("KEEP FLYING")
	keep_flying.pressed.connect(close_panel)
	add_footer(keep_flying)


func _paragraph(text: String) -> Label:
	var label := HubStyle.label(text, HubStyle.BODY_SIZE, HubStyle.TEXT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = PANEL_WIDTH - 40.0
	return label
