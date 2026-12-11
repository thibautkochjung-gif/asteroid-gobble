class_name RepoPanel
extends HubPanel

# After the shakedown run's report: Meridian's credit desk takes the Commuter back. The player is
# left with an old Bucket and the haul (GameState._repossess_shakedown_ship already did it: this
# only tells the story). Shown once, by the hub, when the report closes.

var _hull_name: String


func _init(hull_name: String) -> void:
	super("REPOSSESSED", "Berth 6 · Meridian Lines Credit")
	_hull_name = hull_name


func _build() -> void:
	body.add_child(HubStyle.caption("Recovery notice · account C-27 4471", HubStyle.WARN))
	body.add_child(HubStyle.strong("%s · taken back" % _hull_name, HubStyle.HEADING_SIZE, HubStyle.BAD))

	for text: String in [
		"You pop the canopy at berth 6 and climb down. A woman in a Meridian jacket is waiting at the foot of the ladder, a tablet under her arm and a yard tug idling behind her.",
		"\"Account C-27 4471? You're five payments behind on the Commuter, and the shakedown was the last run your plan covered.\" She doesn't wait for an answer. The tug crew is already unbolting the drill arm.",
		"\"The ore's yours. Cargo was never part of the loan.\" She signs you off, and the Commuter rolls away to the Meridian hangar with the laser, the charges and the rock bolter still on.",
		"The yard foreman watches it go, then points at a dented Garrow Bucket against the far wall. One drill, two empty soft points, and she pulls to the left. \"Nobody's claimed her in a year. She's yours.\"",
	]:
		body.add_child(_paragraph(text))

	body.add_child(HubStyle.rule())
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	body.add_child(row)
	row.add_child(HubStyle.swatch(HubStyle.WARN))
	var note := HubStyle.label("Sell the haul at the exchange, then get back out there.", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(note)

	var take := HubStyle.primary("TAKE THE BUCKET")
	take.pressed.connect(close_panel)
	add_footer(take)


func _paragraph(text: String) -> Label:
	var label := HubStyle.label(text, HubStyle.BODY_SIZE, HubStyle.TEXT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = PANEL_WIDTH - 40.0
	return label
