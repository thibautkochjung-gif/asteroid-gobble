class_name HubGuide
extends Node

# The station's onboarding (Tutorials and Help Menu doc, "Hub onboarding"). The hub never locks an
# area. It points instead:
# - one callout pulses at a time (`pulse`, drawn by the hub), in the order a new player needs it:
#   the exchange while there's a haul to sell, then undock, then the other areas as they become
#   useful (_get_next_pulse);
# - each panel shows a two-line card the first time it opens (HubPanel.add_banner). Most cards go
#   after one look; the exchange's stays until the first sale. Some tick themselves when the player
#   does the thing (a sale, a contract taken, a factory leased). The × closes any of them.
# The undock panel runs its own three-step drop map lesson (UndockPanel) and marks UNDOCK_ID.
# Everything shows once per save (GameState.tutorial_seen) and only with tips on (Settings.tips).
# Made by the hub, which tells it when a panel opens (on_panel_shown).

const MARKET_ID: String = "hub.market"
const UNDOCK_ID: String = "hub.undock"
const ABANDON_ID: String = "tip.abandon"
const PULSE_CHECK_INTERVAL: float = 0.5 # s
const DONE_TIME: float = 1.2 # s a ticked card stays
const GUILD_RETURNS: int = 2 # Runs finished before the guild is pointed at
const MECHANIC_CREDITS: int = 3000
const FACTORY_RANK: int = 2 # Leasing opens at guild rank II
const CARDS := {
	&"market": "Prices drop as you sell. They're frozen while you're out.",
	&"guild": "Contracts pay better than the market. Deliveries count straight from your hold.",
	&"mechanic": "Pick any module to see it working. Rooms take the size of their slot.",
	&"office": "Charts, a market newsletter, prospector leads, credit. And your field notes.",
	&"shipyard": "You keep every ship. Choose if the modules come along.",
	&"factory": "Factories run only while you're out. They feed on what's in your bay.",
}
const KEPT_UNTIL_DONE: Array[StringName] = [&"market"] # Cards that stay until their action is done
const ABANDON_TEXT: String = "Quitting a run is free, but the cargo is lost."

var hub: Node # Set before add_child(). Shows the notices (show_tip_notice)
var pulse: StringName = &"" # The callout that pulses, or none. The hub reads it every frame

var _timer: float = 0.0
var _card: PanelContainer
var _card_caption: Label
var _card_area: StringName = &""
var _card_panel: HubPanel


func _ready() -> void:
	GameState.sale_made.connect(_finish.bind(&"market", true))
	GameState.guild_changed.connect(_on_guild_changed)
	GameState.factories_changed.connect(_on_factories_changed)
	_update_pulse()

	if GameState.run_abandoned:
		GameState.run_abandoned = false

		if GameState.should_tip(ABANDON_ID):
			GameState.mark_seen(ABANDON_ID)
			GameState.save_game()
			hub.call(&"show_tip_notice", ABANDON_TEXT)


func _process(delta: float) -> void:
	_timer -= delta

	if _timer <= 0.0:
		_timer = PULSE_CHECK_INTERVAL
		_update_pulse()


# The hub opened a panel for this area (its callout id).
func on_panel_shown(area: StringName, panel: HubPanel) -> void:
	if not CARDS.has(area) or not GameState.should_tip(_get_id(area)):
		return

	_drop_card()
	_card = _make_card(CARDS[area])
	_card_area = area
	_card_panel = panel
	panel.add_banner(_card)
	panel.closed.connect(_on_panel_closed.bind(panel))


func _get_id(area: StringName) -> String:
	return "hub.%s" % area


# --- Pulse


func _update_pulse() -> void:
	pulse = _get_next_pulse()


func _get_next_pulse() -> StringName:
	if not Settings.tips:
		return &""

	var has_haul := not GameState.storage.is_empty() or not GameState.gems.is_empty()

	if has_haul and GameState.should_tip(MARKET_ID):
		return &"market"

	if GameState.should_tip(UNDOCK_ID):
		return &"undock"

	if GameState.run_count >= GUILD_RETURNS and GameState.should_tip(_get_id(&"guild")):
		return &"guild"

	if GameState.credits >= MECHANIC_CREDITS and GameState.should_tip(_get_id(&"mechanic")):
		return &"mechanic"

	if _has_field_notes() and GameState.should_tip(_get_id(&"office")):
		return &"office"

	if _can_afford_new_hull() and GameState.should_tip(_get_id(&"shipyard")):
		return &"shipyard"

	var has_factories := Edition.has_feature(Edition.Feature.FACTORIES)

	if has_factories and GameState.get_guild_rank() >= FACTORY_RANK and GameState.should_tip(_get_id(&"factory")):
		return &"factory"

	return &""


func _has_field_notes() -> bool:
	for ore_id in GameState.sold:
		if OreTraits.count_unlocked(ore_id, GameState.sold[ore_id]) > 0:
			return true

	return false


func _can_afford_new_hull() -> bool:
	var owned: Dictionary[StringName, bool] = {}

	for ship in GameState.ships:
		owned[ship.hull_id] = true

	for hull in GameState.ECONOMY.hulls:
		if not owned.has(hull.id) and hull.price > 0 and GameState.can_afford(hull.price):
			return true

	return false


# --- Cards


func _make_card(text: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.TAG_BG, HubStyle.WARN, 1, 10))

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	card.add_child(row)

	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 2)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	_card_caption = HubStyle.caption("Union dispatch", HubStyle.WARN)
	column.add_child(_card_caption)
	var line := HubStyle.label(text, HubStyle.BODY_SIZE, HubStyle.TEXT)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(line)

	var close := HubStyle.button("×", HubStyle.COMPACT_BUTTON_SIZE)
	close.tooltip_text = "Got it"
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(func() -> void: _finish(_card_area, false))
	row.add_child(close)
	return card


# The area's card is done with: by the player's action (ticked, then gone) or by the × (gone now).
func _finish(area: StringName, is_ticked: bool) -> void:
	var id := _get_id(area)

	if GameState.has_seen(id):
		return

	GameState.mark_seen(id)
	GameState.save_game()
	_update_pulse()

	if area != _card_area or not is_instance_valid(_card):
		return

	if not is_ticked:
		_drop_card()
		return

	if is_instance_valid(_card_caption):
		_card_caption.text = "DONE ✓"
		_card_caption.add_theme_color_override(&"font_color", HubStyle.GOOD)

	var ticked := _card
	_card = null
	_card_area = &""
	get_tree().create_timer(DONE_TIME).timeout.connect(func() -> void:
		if is_instance_valid(ticked):
			ticked.queue_free()
	)


func _drop_card() -> void:
	if is_instance_valid(_card):
		_card.queue_free()

	_card = null
	_card_area = &""
	_card_panel = null


# One look is enough for most cards.
func _on_panel_closed(panel: HubPanel) -> void:
	if panel != _card_panel:
		return

	var area := _card_area
	_card = null
	_card_area = &""
	_card_panel = null

	if area != &"" and not KEPT_UNTIL_DONE.has(area):
		GameState.mark_seen(_get_id(area))
		GameState.save_game()
		_update_pulse()


func _on_guild_changed() -> void:
	if not GameState.guild.active.is_empty():
		_finish(&"guild", true)


func _on_factories_changed() -> void:
	if not GameState.factories.list.is_empty():
		_finish(&"factory", true)
