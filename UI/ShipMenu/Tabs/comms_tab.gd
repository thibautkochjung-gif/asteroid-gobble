class_name CommsTab
extends ShipMenuTab

# The mothership: call her (same as the call key), where she is and how long she waits. The run's
# insurance. The station's factories, which work while the player is out. And the whole radio log
# of the run: the cockpit terminal only keeps the last lines.

func get_title() -> String:
	return "Comms"


func refresh() -> void:
	clear()

	var left := add_column()
	_add_contacts(left)
	_add_mothership(left)
	_add_insurance(left)
	_add_factories(left)

	var right := add_column(440.0)
	_add_log(right)


func _add_mothership(column: VBoxContainer) -> void:
	var dispatch := menu.dispatch
	var card := add_card(column)

	if dispatch == null:
		card.body.add_child(style.make_heading_row("Mothership"))
		card.body.add_child(style.make_label("No radio contact in this scene.", &"MenuSmall"))
		return

	var pickup := dispatch.get_pickup()
	var status := _get_status(dispatch, pickup)
	var tip := "She turns up already moving, away from you or across your path, and waits %d minutes. Miss her and you pay again." % roundi(dispatch.wait_time / 60.0)
	card.body.add_child(style.make_heading_row("Mothership", tip, style.make_lamp(status.color, status.text)))

	var call_button := Button.new()
	call_button.theme_type_variation = &"MenuBig"
	call_button.text = style.shout("Call the mothership") if pickup == null else style.shout("Mothership called")
	call_button.disabled = not dispatch.can_call()
	call_button.focus_mode = Control.FOCUS_NONE
	call_button.pressed.connect(_on_call_pressed)
	card.body.add_child(call_button)
	card.body.add_child(make_line("Pickup fee", MenuSkin.format_credits(dispatch.call_fee), style.accent))

	# Dry tanks: the recovery tug. The button is explicit about the cargo, so no prompt here.
	if dispatch.is_stranded:
		var recovery_button := Button.new()
		recovery_button.theme_type_variation = &"MenuBig"
		recovery_button.text = style.shout("Call the recovery tug")
		recovery_button.disabled = not dispatch.can_call_recovery()
		recovery_button.focus_mode = Control.FOCUS_NONE
		recovery_button.pressed.connect(_on_recovery_pressed)
		card.body.add_child(recovery_button)
		card.body.add_child(make_line("Recovery fee, cargo lost", MenuSkin.format_credits(dispatch.get_recovery_fee()), style.bad))

	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 10)
	var distance := "-"
	var time_left := "-"

	if pickup != null:
		distance = "%d km" % roundi(menu.ship.global_position.distance_to(pickup.get_marker_position()) / 1000.0)
		var seconds := ceili(pickup.time_left)
		time_left = "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]

	stats.add_child(_make_stat("Distance", distance))
	stats.add_child(_make_stat("Waits", time_left))
	stats.add_child(_make_stat("Status", status.text))
	card.body.add_child(stats)


# Other pilots on the channel (CommsChannel): who, what they last said, whether they wait for an
# answer. Answering happens in flight, on the comms panel: this menu pauses the game.
func _add_contacts(column: VBoxContainer) -> void:
	var comms := CommsChannel.find(menu.get_tree())

	if comms == null or comms.contacts.is_empty():
		return

	var card := add_card(column)
	var key := Cockpit.get_key_text(CommsPanel.ACTION)
	var tip := "Other pilots talking to you. Close this menu and press %s to answer them: the radio doesn't wait for a paused game." % key
	card.body.add_child(style.make_heading_row("On the channel", tip))

	for contact in comms.contacts:
		var state := "Hostile" if contact.is_hostile else "Waits for an answer" if not contact.replies.is_empty() else "Talking"
		var color := style.bad if contact.is_hostile else style.warn if not contact.replies.is_empty() else style.accent
		card.body.add_child(make_line(contact.callsign, state, color))

		if not contact.lines.is_empty():
			var last := style.make_label(contact.lines[contact.lines.size() - 1], &"MenuSmall")
			last.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			card.body.add_child(last)


func _get_status(dispatch: MothershipDispatch, pickup: Mothership) -> Dictionary:
	if dispatch.is_home:
		return { "text": "Docked", "color": style.accent }

	if pickup == null:
		return { "text": "Not called", "color": style.dim }

	match pickup.state:
		Mothership.State.LEAVING:
			return { "text": "Leaving", "color": style.bad }
		Mothership.State.DOCKING:
			return { "text": "Docking", "color": style.accent }

	return { "text": "Waiting", "color": style.warn }


func _make_stat(title: String, value: String) -> MenuCard:
	var card := MenuCard.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.body.add_child(style.make_label(title, &"MenuSmall"))
	card.body.add_child(style.make_label(value, &"MenuValue"))
	return card


func _on_call_pressed() -> void:
	menu.dispatch.call_pickup()
	refresh()


func _on_recovery_pressed() -> void:
	menu.dispatch.call_recovery()
	refresh()


func _add_insurance(column: VBoxContainer) -> void:
	var card := add_card(column)

	if not GameState.is_run_active:
		card.body.add_child(style.make_heading_row("Insurance", "", style.make_label("None (test run)", &"MenuValue")))
		return

	var plan := GameState.ECONOMY.insurance_plans[GameState.run_insurance_index]
	card.body.add_child(style.make_heading_row("Insurance", plan.description, style.make_label(plan.display_name, &"MenuValue", style.accent)))


func _add_log(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.body.add_child(style.make_heading_row("Radio log", "Everything the cockpit terminal showed this run."))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.body.add_child(scroll)

	var lines: Array[String] = []

	if menu.cockpit != null:
		lines = menu.cockpit.get_history()

	var log_label := style.make_label("\n".join(PackedStringArray(lines)) if not lines.is_empty() else "Nothing yet.", &"MenuSmall", style.accent)
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(log_label)

	# Newest at the bottom: scroll down once the label has its height.
	var bar := scroll.get_v_scroll_bar()
	bar.changed.connect(func() -> void: scroll.scroll_vertical = int(bar.max_value), CONNECT_ONE_SHOT)


# One line per factory: what it makes, how it's doing, and how long the bay feeds it.
func _add_factories(column: VBoxContainer) -> void:
	var factories := GameState.factories

	if factories.list.is_empty():
		return

	var card := add_card(column)
	var tip := "They work while you're out here, from what's in your bay at the station. The game being paused stops them."
	card.body.add_child(style.make_heading_row("Station factories", tip))

	if not GameState.is_run_active:
		card.body.add_child(style.make_label("Test run: the factories don't work.", &"MenuSmall"))
		return

	for i in factories.list.size():
		var factory := factories.list[i]
		var recipe := factories.get_factory_recipe(factory)
		var state := factories.describe(factory, GameState.storage, GameState.credits, true)
		var colors := [style.dim, style.accent, style.warn, style.bad]
		var words := "%d  %s" % [i + 1, recipe.get_display_name() if recipe != null else "Idle"]
		var value := str(state.text)

		if recipe != null and state.tone != Factories.Tone.BAD:
			value += " · " + _get_supply_text(recipe)

		card.body.add_child(make_line(words, value, colors[state.tone]))


# How long the bay can keep the factories with this recipe going: its scarcest input.
func _get_supply_text(recipe: FactoryRecipe) -> String:
	var minutes := INF
	var scarcest := -1

	for input_id in recipe.inputs:
		var left := GameState.factories.get_minutes_left(GameState.storage, input_id)

		if left < minutes:
			minutes = left
			scarcest = input_id

	if scarcest < 0 or is_inf(minutes):
		return ""

	return "%s lasts %d min" % [FactoryRecipe.get_input_name(scarcest).to_lower(), floori(minutes)]

