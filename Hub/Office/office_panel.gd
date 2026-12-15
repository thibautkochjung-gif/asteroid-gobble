class_name OfficePanel
extends HubPanel

# The office's services, one tab each: cartography upgrades, the market newsletter, prospectors'
# tips, the credit line and the field notes (what the captain has learned about each ore, OreTraits). Opened from the office screen (OfficeScreen) on the tab of the thing
# the player clicked. The rules live in GameState; this only shows them and asks.

enum Tab { CHARTS, NEWSLETTER, LEADS, CREDIT, NOTES }

const WIDTH: float = HubStyle.WIDE_WIDTH
const TAB_NAMES: Array[String] = ["Cartography", "Newsletter", "Prospector tips", "Credit", "Field notes"]
const NOTES_LIST_WIDTH: float = 250.0
const NOTES_DETAIL_WIDTH: float = 680.0
const NOTES_SAMPLE_SIDE: float = 172.0
const NOTES_SCROLL_HEIGHT: float = 290.0 # The notes scroll under the header: a material can have up to 6
const SCREEN_BG := Color(0.05, 0.075, 0.045)

const CHART_NAMES: Array[String] = ["Mk I · Survey chart", "Mk II · Survey chart", "Mk III · Deep survey", "Mk IV · Assay overlay"]
const CHART_TEXTS: Array[String] = [
	"The belt's value in broad bands, shifted up to 8 km off. Comes with the office.",
	"Sharper bands, off by 3 km at most.",
	"Fine contours, right where the value is.",
	"Adds a filter that maps each ore on its own, so you can see where its regions are.",
]
const TIER_TEXTS: Array[String] = [
	"",
	"Up, down or flat for 3 ores.",
	"Every ore, with the size of the move.",
	"Same as Analyst, plus surges and slumps one run before they start.",
]
const DIRECTION_TEXTS := { 1: "▲ up", 0: "▬ flat", -1: "▼ down" }
const SIZE_TEXTS: Array[String] = ["under 8%", "8 to 18%", "over 18%"]
const CREDIT_STEPS: Array[int] = [1000, 5000, 10000, 25000]

var tab: Tab = Tab.CHARTS

var _tab_buttons: Array[Button] = []
var _content: VBoxContainer
var _selected_lead: ProspectorLead
var _credit_step: int = 5000
var notes_ore: int = CellMaterials.Id.IRON # The ore shown on the field notes tab


func _init(start_tab: Tab) -> void:
	super("CAPTAIN'S OFFICE", "Rim deck · next to Berth 6")
	tab = start_tab
	custom_minimum_size = Vector2(WIDTH, 0.0)
	size = custom_minimum_size


func _build() -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override(&"separation", 22)
	body.add_child(tabs)
	var group := ButtonGroup.new()

	for i in TAB_NAMES.size():
		var button := HubStyle.tab(TAB_NAMES[i], group)
		button.button_pressed = i == tab
		button.pressed.connect(show_tab.bind(i))
		tabs.add_child(button)
		_tab_buttons.append(button)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override(&"separation", 10)
	body.add_child(_content)

	GameState.credits_changed.connect(refresh)
	GameState.storage_changed.connect(refresh)
	GameState.office_changed.connect(refresh)


func show_tab(new_tab: int) -> void:
	tab = new_tab as Tab
	_tab_buttons[tab].button_pressed = true
	refresh()


func refresh() -> void:
	if _content == null:
		return

	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()

	match tab:
		Tab.CHARTS:
			_build_charts()
		Tab.NEWSLETTER:
			_build_newsletter()
		Tab.LEADS:
			_build_leads()
		Tab.CREDIT:
			_build_credit()
		Tab.NOTES:
			_build_notes()

	reset_size()


# --- Cartography


func _build_charts() -> void:
	var level := GameState.chart_level
	_content.add_child(HubStyle.strong("Your drop map now: %s" % CHART_NAMES[level], HubStyle.SUBHEAD_SIZE, HubStyle.ACCENT))
	_content.add_child(_wrapped(CHART_TEXTS[level], HubStyle.BODY_SIZE))

	for next in range(1, GameState.ECONOMY.chart_prices.size()):
		var card := _card()
		_content.add_child(card)
		var column := VBoxContainer.new()
		column.add_theme_constant_override(&"separation", 4)
		card.add_child(column)

		var top := HBoxContainer.new()
		column.add_child(top)
		var title := HubStyle.label(CHART_NAMES[next], HubStyle.SUBHEAD_SIZE, HubStyle.GOOD if next <= level else HubStyle.TEXT)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(title)

		if next <= level:
			top.add_child(HubStyle.caption("Installed", HubStyle.GOOD))
			column.add_child(HubStyle.label(CHART_TEXTS[next], HubStyle.SMALL_SIZE, HubStyle.DIM))
			continue

		top.add_child(HubStyle.label(HubStyle.format_credits(GameState.ECONOMY.chart_prices[next]), HubStyle.BODY_SIZE, HubStyle.ACCENT))
		column.add_child(HubStyle.label(CHART_TEXTS[next], HubStyle.SMALL_SIZE))

		var ores := GameState.get_chart_upgrade_ores(next)

		if next == level + 1:
			for ore_id in ores:
				column.add_child(_chart_ore_row(ore_id, ores[ore_id]))
		else:
			var needs := HBoxContainer.new()
			needs.add_theme_constant_override(&"separation", 14)
			column.add_child(needs)

			for ore_id in ores:
				needs.add_child(HubStyle.label("%s %d" % [CellMaterials.get_material(ore_id).display_name, ores[ore_id]], HubStyle.SMALL_SIZE, HubStyle.DIM))

		if next == level + 1:
			var buy := HubStyle.button("Upgrade", HubStyle.BUTTON_SIZE)
			buy.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			buy.custom_minimum_size.x = 120.0
			buy.disabled = not GameState.can_buy_chart(next)
			buy.tooltip_text = _get_chart_block_reason(next)
			buy.pressed.connect(func() -> void: GameState.buy_chart(next))
			column.add_child(buy)
		else:
			column.add_child(HubStyle.label("Needs %s first." % CHART_NAMES[next - 1].get_slice(" ·", 0), HubStyle.SMALL_SIZE, HubStyle.DIM))

	_content.add_child(HubStyle.label("Committed ore leaves your bay: the exchange can't sell it. The rest comes from the bay when you upgrade.", HubStyle.SMALL_SIZE, HubStyle.DIM))


# One ore of the next upgrade: how much is committed, how much the bay holds, and the buttons that
# move it between the two.
func _chart_ore_row(ore_id: int, needed: int) -> Control:
	var committed := floori(GameState.get_chart_committed(ore_id))
	var held := floori(GameState.get_stored(ore_id))
	var is_covered := committed >= needed
	var can_cover := committed + held >= needed
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)

	var color := HubStyle.GOOD if is_covered else HubStyle.TEXT if can_cover else HubStyle.BAD
	var text := "%s  %d / %d committed" % [CellMaterials.get_material(ore_id).display_name, committed, needed]
	var words := HubStyle.label(text + (" ✓" if is_covered else ""), HubStyle.SMALL_SIZE, color)
	words.custom_minimum_size.x = 230.0
	row.add_child(words)

	if not is_covered:
		row.add_child(HubStyle.label("%d in the bay" % held, HubStyle.SMALL_SIZE, HubStyle.DIM))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var to_commit := floori(minf(GameState.get_chart_ore_missing(ore_id), GameState.get_stored(ore_id)))

	if to_commit > 0:
		var commit := HubStyle.button("Commit %d" % to_commit, HubStyle.COMPACT_BUTTON_SIZE)
		commit.tooltip_text = "Takes it out of your bay so you don't sell it by mistake."
		commit.pressed.connect(func() -> void: GameState.commit_chart_ore(ore_id))
		row.add_child(commit)

	if committed > 0:
		var back := HubStyle.button("Take back", HubStyle.COMPACT_BUTTON_SIZE)
		back.tooltip_text = "Puts it back in your bay, where it can be sold."
		back.pressed.connect(func() -> void: GameState.release_chart_ore(ore_id))
		row.add_child(back)

	return row


func _get_chart_block_reason(level: int) -> String:
	if not GameState.can_afford(GameState.ECONOMY.chart_prices[level]):
		return "Not enough credits."

	var ores := GameState.get_chart_upgrade_ores(level)

	for ore_id in ores:
		if GameState.get_chart_committed(ore_id) + GameState.get_stored(ore_id) < ores[ore_id]:
			return "Not enough %s, committed and in your bay." % CellMaterials.get_material(ore_id).display_name.to_lower()

	return ""


# --- Newsletter


func _build_newsletter() -> void:
	var newsletter := GameState.newsletter
	var header := HBoxContainer.new()
	_content.add_child(header)
	var name_label := HubStyle.label("The Belt Ledger", HubStyle.HEADING_SIZE, HubStyle.ACCENT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_label)
	header.add_child(HubStyle.label("Paid at each undock. Switch or cancel any time.", HubStyle.SMALL_SIZE, HubStyle.DIM))

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override(&"separation", 10)
	_content.add_child(cards)

	for tier in range(1, Newsletter.TIER_NAMES.size()):
		var is_current := tier == newsletter.tier
		var card := _card(is_current)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cards.add_child(card)
		var column := VBoxContainer.new()
		column.add_theme_constant_override(&"separation", 4)
		card.add_child(column)

		var top := HBoxContainer.new()
		column.add_child(top)
		var title := HubStyle.label(Newsletter.TIER_NAMES[tier], HubStyle.SUBHEAD_SIZE, HubStyle.GOOD if is_current else HubStyle.TEXT)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(title)
		top.add_child(HubStyle.label(HubStyle.format_credits(Newsletter.get_price(tier)), HubStyle.BODY_SIZE, HubStyle.ACCENT))
		var text := _wrapped("%s Right about %d%% of the time." % [TIER_TEXTS[tier], roundi(Newsletter.get_accuracy(tier) * 100.0)], HubStyle.SMALL_SIZE)
		text.custom_minimum_size = Vector2(0.0, 58.0)
		column.add_child(text)

		if is_current:
			column.add_child(HubStyle.caption("Subscribed", HubStyle.GOOD))
			continue

		var pays_now := tier > newsletter.tier or not GameState.has_newsletter_issue()
		var button := HubStyle.button("Subscribe" if newsletter.tier == 0 else "Switch", HubStyle.COMPACT_BUTTON_SIZE)
		button.tooltip_text = "Pays for this issue now." if pays_now else "From the next undock. Keeps the issue you have."
		button.disabled = pays_now and not GameState.can_afford(Newsletter.get_price(tier))
		button.pressed.connect(func() -> void: GameState.set_newsletter_tier(tier))
		column.add_child(button)

	if newsletter.tier > 0:
		var cancel := HubStyle.danger("Cancel the subscription", HubStyle.COMPACT_BUTTON_SIZE)
		cancel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		cancel.tooltip_text = "Nothing more to pay. The issue you have stays readable."
		cancel.pressed.connect(func() -> void: GameState.set_newsletter_tier(0))
		_content.add_child(cancel)

	_content.add_child(_build_issue())


# The issue at hand, as printed on the terminal.
func _build_issue() -> Control:
	var screen := PanelContainer.new()
	screen.add_theme_stylebox_override(&"panel", HubStyle.box(SCREEN_BG, HubStyle.FAINT_LINE, 1, 12))
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 2)
	screen.add_child(column)
	var newsletter := GameState.newsletter
	var record := newsletter.record

	if not GameState.has_newsletter_issue():
		var text := "No issue at hand. Subscribe to read this run's." if newsletter.tier == 0 else "Your next issue comes when you're back from your next run."
		column.add_child(_mono(text, HubStyle.DIM))
	else:
		var issue := newsletter.issue
		var record_text := "last %d calls: %d right" % [record.size(), newsletter.get_record_hits()] if not record.is_empty() else "no record yet"
		column.add_child(_mono("ISSUE FOR RUN %d · %s EDITION · %s" % [issue.run + 1, Newsletter.TIER_NAMES[issue.tier].to_upper(), record_text], HubStyle.TEXT))
		column.add_child(_mono("─".repeat(64), CockpitPalette.SCOPE_GRID))

		for forecast in issue.calls:
			column.add_child(_mono(_get_call_text(forecast, issue.tier), _get_call_color(forecast)))

	column.add_child(_mono("Calls are about the market. Your own sales push prices down on top.", HubStyle.DIM))
	return screen


func _get_call_text(forecast: Dictionary, tier: int) -> String:
	var ore := CellMaterials.get_material(forecast.ore).display_name.to_upper()
	var text: String = (ore + " ").rpad(14, ".") + " " + DIRECTION_TEXTS[forecast.dir]

	if tier >= 2 and forecast.dir != 0:
		text += ", " + SIZE_TEXTS[forecast.size]

	if forecast.swing > 0:
		text += "   · a surge is coming"
	elif forecast.swing < 0:
		text += "   · a slump is coming"

	return text


func _get_call_color(forecast: Dictionary) -> Color:
	if forecast.dir > 0:
		return HubStyle.GOOD

	if forecast.dir < 0:
		return HubStyle.BAD

	return HubStyle.TEXT


# --- Prospector tips


func _build_leads() -> void:
	var prospecting := GameState.prospecting
	var all_leads: Array[ProspectorLead] = []
	all_leads.append_array(prospecting.offers)
	all_leads.append_array(prospecting.owned)

	if _selected_lead == null or not all_leads.has(_selected_lead):
		_selected_lead = all_leads[0] if not all_leads.is_empty() else null

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 16)
	_content.add_child(columns)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(360.0, 0.0)
	left.add_theme_constant_override(&"separation", 6)
	columns.add_child(left)
	var group := ButtonGroup.new()
	left.add_child(HubStyle.caption("For sale · new tips after each run"))

	if prospecting.offers.is_empty():
		left.add_child(HubStyle.label("Nothing today.", HubStyle.BODY_SIZE, HubStyle.DIM))

	for lead in prospecting.offers:
		var text := "%s\n%s · depth band %d · %s" % [lead.get_title(), prospecting.get_confidence_name(lead), lead.get_band(), HubStyle.format_credits(lead.price)]
		left.add_child(_lead_button(lead, text, group))

	if not prospecting.owned.is_empty():
		left.add_child(HubStyle.caption("Yours · on your drop map"))

	for lead in prospecting.owned:
		var runs_left := GameState.get_lead_runs_left(lead)
		var text := "%s\n%d run%s left · %d km deep%s" % [lead.get_title(), runs_left, "s" if runs_left != 1 else "", roundi(lead.get_depth()), " · from a data core" if lead.is_from_core() else ""]
		left.add_child(_lead_button(lead, text, group))

	var detail := _card()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(detail)

	if _selected_lead == null:
		detail.add_child(HubStyle.label("No tips.", HubStyle.BODY_SIZE, HubStyle.DIM))
		return

	detail.add_child(_build_lead_detail(_selected_lead))


func _lead_button(lead: ProspectorLead, text: String, group: ButtonGroup) -> Button:
	var button := HubStyle.choice(text, group)
	button.custom_minimum_size = Vector2(0.0, 52.0)
	button.button_pressed = lead == _selected_lead
	button.pressed.connect(func() -> void:
		_selected_lead = lead
		refresh()
	)
	return button


func _build_lead_detail(lead: ProspectorLead) -> Control:
	var prospecting := GameState.prospecting
	var is_owned := prospecting.owned.has(lead)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 8)
	column.add_child(HubStyle.label(lead.get_title(), HubStyle.HEADING_SIZE, HubStyle.ACCENT))
	column.add_child(HubStyle.label(("Read from %s" if lead.is_from_core() else "A tip from %s") % prospecting.get_name(lead), HubStyle.SMALL_SIZE, HubStyle.DIM))

	var note := PanelContainer.new()
	note.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.WELL_BG, HubStyle.FAINT_LINE, 1, 10))
	var note_text := _mono("\"%s\"" % prospecting.get_note(lead), HubStyle.TEXT)
	note_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_child(note_text)
	column.add_child(note)

	var facts := GridContainer.new()
	facts.columns = 2
	facts.add_theme_constant_override(&"h_separation", 30)
	facts.add_theme_constant_override(&"v_separation", 4)
	column.add_child(facts)

	var ores: PackedStringArray = []

	if lead.is_gem_tip():
		ores.append(CellMaterials.get_material(lead.gem).display_name)

	for i in lead.ores.size():
		var ore_name := CellMaterials.get_material(lead.ores[i]).display_name
		ores.append(ore_name if i == 0 else "maybe " + ore_name.to_lower())

	var rocks := "lots of small rocks"

	if lead.size == ProspectorLead.Size.BIG_ROCKS:
		rocks = "%d big rocks" % lead.big_rock_count
	elif lead.size == ProspectorLead.Size.GIANT:
		rocks = "one giant"

	var band := lead.get_band()
	var band_km := GameState.ECONOMY.belt.depth_km / ProspectorLead.DEPTH_BANDS
	if lead.is_wreck_tip():
		_add_fact(facts, "Wreck", lead.get_wreck_name())
	else:
		_add_fact(facts, "Gem" if lead.is_gem_tip() else "Ore", ", ".join(ores))
		_add_fact(facts, "Rocks", rocks)

	_add_fact(facts, "Depth band", "%d of %d (%d to %d km)" % [band, ProspectorLead.DEPTH_BANDS, roundi((band - 1) * band_km), roundi(band * band_km)])

	if not lead.is_from_core(): # A core's log is no one's word
		var confidence := prospecting.get_confidence(lead)
		var record := prospecting.get_record(lead.prospector)
		var pips := "■".repeat(confidence) + "□".repeat(5 - confidence)
		_add_fact(facts, "Confidence", "%s  %s" % [pips, prospecting.get_confidence_name(lead)])
		_add_fact(facts, "Their record", "%d of their last %d tips were real" % [record.x, record.y])

	if is_owned:
		var runs_left := GameState.get_lead_runs_left(lead)
		var where := "Marked on the drop map: %d km deep, %d km across." % [roundi(lead.km.x), roundi(lead.km.y)]
		column.add_child(_wrapped("%s %d run%s left before the rocks drift off." % [where, runs_left, "s" if runs_left != 1 else ""], HubStyle.BODY_SIZE, HubStyle.GOOD))
		return column

	var buy := HubStyle.primary("BUY THE LOCATION · %s" % HubStyle.format_credits(lead.price))
	buy.disabled = not GameState.can_afford(lead.price)
	buy.pressed.connect(func() -> void: GameState.buy_lead(lead))
	var hint := _wrapped("Puts a marker on the drop map. Rocks drift: the tip lasts %d runs." % GameState.ECONOMY.lead_lifetime_runs, HubStyle.SMALL_SIZE, HubStyle.DIM)
	column.add_child(HubPanel.make_footer(buy, hint))
	return column


func _add_fact(grid: GridContainer, title: String, value: String) -> void:
	grid.add_child(HubStyle.caption(title))
	grid.add_child(HubStyle.label(value, HubStyle.BODY_SIZE))


# --- Credit


func _build_credit() -> void:
	var debt := GameState.debt
	var limit := GameState.get_credit_limit()
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 16)
	_content.add_child(columns)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override(&"separation", 8)
	columns.add_child(left)

	var owed := _card()
	left.add_child(owed)
	var owed_column := VBoxContainer.new()
	owed.add_child(owed_column)
	owed_column.add_child(HubStyle.caption("You owe"))
	owed_column.add_child(HubStyle.strong(HubStyle.format_credits(debt), HubStyle.DISPLAY_SIZE, HubStyle.BAD if debt > 0 else HubStyle.GOOD))
	var interest := "Interest: %d%% per run, added to the debt when you undock." % roundi(GameState.ECONOMY.credit_interest * 100.0)

	if debt > 0:
		interest += " Next undock adds %s." % HubStyle.format_credits(GameState.get_interest())

	owed_column.add_child(_wrapped(interest, HubStyle.SMALL_SIZE))

	var line := _card()
	left.add_child(line)
	var line_column := VBoxContainer.new()
	line_column.add_theme_constant_override(&"separation", 4)
	line.add_child(line_column)
	var limit_row := HBoxContainer.new()
	line_column.add_child(limit_row)
	var limit_label := HubStyle.label("Credit limit", HubStyle.BODY_SIZE)
	limit_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	limit_row.add_child(limit_label)
	limit_row.add_child(HubStyle.label(HubStyle.format_credits(limit), HubStyle.BODY_SIZE))
	line_column.add_child(_bar(float(debt) / maxf(limit, 1.0)))
	line_column.add_child(HubStyle.label("%s, plus what your ships would sell for (%s)." % [HubStyle.format_credits(GameState.ECONOMY.credit_base_limit), HubStyle.format_credits(GameState.get_fleet_resale_value())], HubStyle.SMALL_SIZE, HubStyle.DIM))

	if debt > limit:
		line_column.add_child(_wrapped("Over your limit: no more credit until you're back under it.", HubStyle.SMALL_SIZE, HubStyle.BAD))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override(&"separation", 8)
	columns.add_child(right)
	right.add_child(HubStyle.caption("Amount"))
	var steps := HBoxContainer.new()
	steps.add_theme_constant_override(&"separation", 0)
	right.add_child(steps)
	var group := ButtonGroup.new()

	for step in CREDIT_STEPS:
		var choice := HubStyle.segment(HubStyle.format_credits(step), group)
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.button_pressed = step == _credit_step
		choice.pressed.connect(func() -> void:
			_credit_step = step
			refresh()
		)
		steps.add_child(choice)

	var available := GameState.get_available_credit()
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 6)
	right.add_child(actions)
	var borrow := HubStyle.button("Borrow %s" % HubStyle.format_credits(_credit_step), HubStyle.BUTTON_SIZE)
	borrow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	borrow.disabled = _credit_step > available
	borrow.pressed.connect(func() -> void: GameState.borrow(_credit_step))
	actions.add_child(borrow)
	var repay := HubStyle.button("Repay %s" % HubStyle.format_credits(mini(_credit_step, debt)), HubStyle.BUTTON_SIZE)
	repay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repay.disabled = debt <= 0 or GameState.credits <= 0
	repay.pressed.connect(func() -> void: GameState.repay(_credit_step))
	actions.add_child(repay)

	var all_actions := HBoxContainer.new()
	all_actions.add_theme_constant_override(&"separation", 6)
	right.add_child(all_actions)
	var borrow_max := HubStyle.button("Borrow all · %s" % HubStyle.format_credits(available), HubStyle.COMPACT_BUTTON_SIZE)
	borrow_max.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	borrow_max.disabled = available <= 0
	borrow_max.pressed.connect(func() -> void: GameState.borrow(GameState.get_available_credit()))
	all_actions.add_child(borrow_max)
	var repay_all := HubStyle.button("Repay all", HubStyle.COMPACT_BUTTON_SIZE)
	repay_all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repay_all.disabled = debt <= 0 or GameState.credits <= 0
	repay_all.tooltip_text = "Pays back as much as your wallet allows."
	repay_all.pressed.connect(func() -> void: GameState.repay(GameState.debt))
	all_actions.add_child(repay_all)
	right.add_child(HubStyle.label("Available: %s" % HubStyle.format_credits(available), HubStyle.SMALL_SIZE, HubStyle.DIM))

	if debt > 0:
		right.add_child(_wrapped("If you pay nothing back: %s after 5 runs, %s after 10." % [HubStyle.format_credits(_project_debt(5)), HubStyle.format_credits(_project_debt(10))], HubStyle.SMALL_SIZE, HubStyle.DIM))


# The debt after `runs` undocks with no repayment, interest rounded up each time as in the game.
func _project_debt(runs: int) -> int:
	var debt := GameState.debt

	for i in runs:
		debt += ceili(debt * GameState.ECONOMY.credit_interest)

	return debt


# --- Field notes


func _build_notes() -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 18)
	_content.add_child(columns)

	var well := PanelContainer.new()
	well.add_theme_stylebox_override(&"panel", HubStyle.well())
	well.custom_minimum_size = Vector2(NOTES_LIST_WIDTH, 0.0)
	columns.add_child(well)
	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 0)
	well.add_child(list)

	for note_group in OreTraits.get_note_groups():
		list.add_child(_notes_caption(note_group.name))

		for id: int in note_group.ids:
			list.add_child(_notes_row(id))

	if not Edition.has_feature(Edition.Feature.GAS):
		list.add_child(_notes_caption("Gases"))
		list.add_child(_notes_locked_row("Full game only"))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_child(spacer)
	list.add_child(HubStyle.rule(HubStyle.RULE))
	var hint := _wrapped("Notes open as you sell ore, at the exchange or to the guild.", HubStyle.SMALL_SIZE, HubStyle.DIM)
	hint.custom_minimum_size = Vector2(NOTES_LIST_WIDTH - 24.0, 0.0)
	list.add_child(hint)

	var detail := VBoxContainer.new()
	detail.custom_minimum_size = Vector2(NOTES_DETAIL_WIDTH, 0.0)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override(&"separation", 8)
	columns.add_child(detail)
	_build_notes_detail(detail)


func _notes_caption(text: String) -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 12)
	margin.add_theme_constant_override(&"margin_top", 8)
	margin.add_theme_constant_override(&"margin_bottom", 4)
	margin.add_child(HubStyle.caption(text))
	return margin


# A greyed line under a caption, for a group of materials this edition leaves out (Edition).
func _notes_locked_row(text: String) -> Control:
	var margin := MarginContainer.new()
	margin.custom_minimum_size = Vector2(0.0, 34.0)
	margin.add_theme_constant_override(&"margin_left", 12)
	var label := HubStyle.label(text, HubStyle.BODY_SIZE, HubStyle.MUTED)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	margin.add_child(label)
	return margin


# One ore in the list: its colour, its name and how many of its notes are open.
func _notes_row(ore_id: int) -> Button:
	var is_selected := ore_id == notes_ore
	var total := OreTraits.get_notes(ore_id).size()
	var open := OreTraits.count_unlocked(ore_id, GameState.get_sold(ore_id))

	var row := Button.new()
	row.custom_minimum_size = Vector2(0.0, 34.0)
	row.focus_mode = Control.FOCUS_NONE
	var normal := HubStyle.picked(0) if is_selected else HubStyle.box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0)
	row.add_theme_stylebox_override(&"normal", normal)
	row.add_theme_stylebox_override(&"hover", normal if is_selected else HubStyle.hovered(0))
	row.add_theme_stylebox_override(&"pressed", normal)
	row.pressed.connect(func() -> void:
		notes_ore = ore_id
		refresh()
	)

	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", 10)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 12.0
	line.offset_right = -12.0
	row.add_child(line)

	var ore_material := CellMaterials.get_material(ore_id)
	var swatch := HubStyle.swatch(ore_material.color, ore_material.is_gem)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(swatch)
	var name_label := HubStyle.label(ore_material.display_name, HubStyle.BODY_SIZE, HubStyle.ACCENT if is_selected else HubStyle.TEXT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.size_flags_vertical = Control.SIZE_FILL
	line.add_child(name_label)
	var count_color := HubStyle.GOOD if open == total else (HubStyle.MUTED if open == 0 else HubStyle.TEXT)
	var count := HubStyle.figure("%d / %d" % [open, total], HubStyle.SMALL_SIZE, count_color)
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count.size_flags_vertical = Control.SIZE_FILL
	line.add_child(count)
	return row


func _build_notes_detail(detail: VBoxContainer) -> void:
	var ore_id := notes_ore
	var ore_material := CellMaterials.get_material(ore_id)
	var is_gem := ore_material.is_gem
	var sold := GameState.get_sold(ore_id)

	var is_known := OreTraits.is_always_known(ore_id)

	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 14)
	detail.add_child(header)
	header.add_child(FieldSample.new(ore_id, NOTES_SAMPLE_SIDE))

	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override(&"separation", 2)
	header.add_child(names)
	names.add_child(HubStyle.strong(ore_material.display_name, HubStyle.HEADING_SIZE))
	var value_text := "Ore · %d cr per unit" % roundi(ore_material.value)

	if is_gem:
		value_text = "Gem · from %d cr per cell" % roundi(ore_material.value)
	elif is_known:
		value_text = "Rock · traces of its asteroid's ore"

	names.add_child(_mono(value_text, HubStyle.DIM))
	names.add_child(_wrapped(OreTraits.describe_hardness(ore_id), HubStyle.SMALL_SIZE, HubStyle.DIM))

	if not is_known:
		var tally := VBoxContainer.new()
		tally.add_theme_constant_override(&"separation", 0)
		header.add_child(tally)
		var tally_caption := HubStyle.caption("Gem cells sold" if is_gem else "Units sold")
		tally_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		tally.add_child(tally_caption)
		tally.add_child(HubStyle.figure(str(floori(sold)), HubStyle.HEADING_SIZE, HubStyle.ACCENT))

	detail.add_child(HubStyle.rule())

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, NOTES_SCROLL_HEIGHT)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail.add_child(scroll)
	var cards := VBoxContainer.new()
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override(&"separation", 8)
	scroll.add_child(cards)

	var notes := OreTraits.get_notes(ore_id)
	var next_shown := false

	for i in notes.size():
		var note: Dictionary = notes[i]
		var is_open: bool = sold >= note.at or is_known
		var card := PanelContainer.new()
		card.add_theme_stylebox_override(&"panel", HubStyle.card() if is_open else _locked_card())
		cards.add_child(card)
		var column := VBoxContainer.new()
		column.add_theme_constant_override(&"separation", 4)
		card.add_child(column)

		var top := HBoxContainer.new()
		column.add_child(top)
		var caption := HubStyle.caption("Note %d · %s" % [i + 1, note.kind], HubStyle.GOOD if is_open else HubStyle.DIM)
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(caption)
		var when := "known" if is_known else ("unlocked at %d sold" if is_open else "at %d sold") % note.at
		top.add_child(_mono(when, HubStyle.DIM))

		if is_open:
			column.add_child(HubStyle.strong(note.title, HubStyle.SUBHEAD_SIZE))
			column.add_child(_wrapped(note.text, HubStyle.SMALL_SIZE))

			if note.has("link"):
				column.add_child(_note_link(note.link))

			continue

		column.add_child(HubStyle.strong("Not known yet", HubStyle.SUBHEAD_SIZE, HubStyle.MUTED))

		if next_shown:
			continue

		next_shown = true
		var progress := HBoxContainer.new()
		progress.add_theme_constant_override(&"separation", 12)
		column.add_child(progress)
		var bar := _bar(sold / note.at, HubStyle.LINE)
		bar.custom_minimum_size.y = 6.0
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		progress.add_child(bar)
		progress.add_child(_mono("%d / %d · %d more" % [floori(sold), note.at, ceili(note.at - sold)], HubStyle.GOOD))


# A button that opens the notes of the ore a note points to.
func _note_link(ore_id: int) -> Control:
	var linked := CellMaterials.get_material(ore_id)
	var button := HubStyle.button("Open %s" % linked.display_name, HubStyle.COMPACT_BUTTON_SIZE)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(func() -> void:
		notes_ore = ore_id
		refresh()
	)
	return button


func _locked_card() -> StyleBoxFlat:
	var style := HubStyle.box(Color.TRANSPARENT, Color(HubStyle.LINE, 0.25), 1, 12)
	return style


# --- Helpers


func _card(is_lit: bool = false) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", HubStyle.card(is_lit))
	return card


func _wrapped(text: String, font_size: int, color: Color = HubStyle.TEXT) -> Label:
	var label := HubStyle.label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _mono(text: String, color: Color) -> Label:
	var label := HubStyle.label(text, HubStyle.SMALL_SIZE, color)
	label.add_theme_font_override(&"font", HubStyle.mono_font())
	return label


# A filled bar, 0 to 1, red by default.
func _bar(ratio: float, color: Color = HubStyle.BAD) -> Control:
	var back := ColorRect.new()
	back.color = Color(1.0, 1.0, 1.0, 0.06)
	back.custom_minimum_size = Vector2(0.0, 12.0)
	var fill := ColorRect.new()
	fill.color = color
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(fill)
	back.resized.connect(func() -> void: fill.size = Vector2(back.size.x * clampf(ratio, 0.0, 1.0), back.size.y))
	return back
