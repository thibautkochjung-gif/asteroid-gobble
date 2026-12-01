class_name UndockPanel
extends HubPanel

# Undock: pick a drop point on the map of today's mothership route, an insurance plan, refuel and
# rearm, see the total, board the mothership.
# The drop fee is shown as it is worked out (DropQuote): line fare for the depth × transfer for
# the distance to the route. The route leg nearest to the drop point is used: it's the cheapest.
# A player who can't pay for anything gets a free, uninsured drop anywhere it costs up to
# EconomyConfig.free_drop_max_fee.
# The other way to drop: a kept beacon (BeaconList, the "Beacons" tab over the map). Its fee is the
# line fare for its depth, with no transfer.
# Leaving with tanks or racks not full (fuel, ammo, beacons) asks for a second press.

const WIDTH: float = HubStyle.WIDE_WIDTH
const MAP_SIZE := Vector2(700.0, 520.0)
const DEFAULT_DEPTH: float = 20.0 # km. Where the pin starts: on the outbound leg

# The last pick, kept while the route is the same (closing and opening the panel).
static var _kept_pick := Vector2.ZERO
static var _kept_seed: int = -1
static var _kept_beacon: BeaconRecord # The last beacon picked, if the Beacons tab was the last one used

var _route: BeltRoute
var _drop: DropQuote
var _plan_group := ButtonGroup.new()
var _plan_buttons: Array[Button] = []
var _map: DropMap
var _map_frame: PanelContainer
var _beacon_list: BeaconList
var _mode_group := ButtonGroup.new()
var _map_button: Button
var _beacons_button: Button
var _side_title: Label
var _is_confirming: bool = false # Not full: the board button was pressed once
var _place: Label
var _hop: Label
var _fare_label: Label
var _fare_value: Label
var _transfer_label: Label
var _transfer_value: Label
var _fee_value: Label
var _fare_curve: CostCurve
var _transfer_curve: CostCurve
var _plan_info: Label
var _refit: CheckBox
var _warning: Label
var _total: Label
var _pickup: Label
var _office_note: Label # Newsletter bill and debt interest, when there are any
var _go: Button


func _init() -> void:
	super("UNDOCK", "Hub lift")
	custom_minimum_size = Vector2(WIDTH, 0)
	size = Vector2(WIDTH, 0)


func _build() -> void:
	var economy := GameState.ECONOMY
	_route = GameState.get_next_route()
	set_place("Hub lift · mothership turns at %d km" % roundi(_route.turnaround.x))

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 18)
	body.add_child(columns)

	var left := VBoxContainer.new()
	left.add_theme_constant_override(&"separation", 6)
	columns.add_child(left)

	var modes := HBoxContainer.new()
	modes.add_theme_constant_override(&"separation", 22)
	left.add_child(modes)
	_map_button = HubStyle.tab("Belt map · today's route", _mode_group)
	_map_button.pressed.connect(_show_map)
	modes.add_child(_map_button)
	_beacons_button = HubStyle.tab("", _mode_group)
	_beacons_button.pressed.connect(_show_beacons)
	modes.add_child(_beacons_button)
	_refresh_beacons_tab()

	_map = DropMap.new()
	_map.custom_minimum_size = MAP_SIZE
	_map.setup(_route, GameState.get_next_run_seed())
	_map.point_picked.connect(_on_point_picked)
	_map_frame = PanelContainer.new()
	_map_frame.add_theme_stylebox_override(&"panel", HubStyle.frame())
	_map_frame.add_child(_map)
	left.add_child(_map_frame)

	_beacon_list = BeaconList.new()
	_beacon_list.custom_minimum_size = MAP_SIZE + Vector2(2.0, 2.0) # Same as the map in its frame
	_beacon_list.visible = false
	_beacon_list.beacon_picked.connect(_on_beacon_picked)
	_beacon_list.beacon_unpicked.connect(_on_beacon_unpicked)
	left.add_child(_beacon_list)

	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override(&"separation", 8)
	columns.add_child(side)

	_side_title = HubStyle.caption("")
	side.add_child(_side_title)
	_place = HubStyle.strong("", HubStyle.HEADING_SIZE)
	_place.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_place)
	_hop = HubStyle.label("", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	_hop.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_hop)

	# The fee, worked out line by line.
	var ledger := PanelContainer.new()
	ledger.add_theme_stylebox_override(&"panel", HubStyle.card())
	side.add_child(ledger)
	var rows := GridContainer.new()
	rows.columns = 2
	rows.add_theme_constant_override(&"h_separation", 12)
	rows.add_theme_constant_override(&"v_separation", 2)
	ledger.add_child(rows)
	_fare_label = _add_row(rows, HubStyle.BODY_SIZE, HubStyle.TEXT)
	_fare_value = rows.get_child(-1) as Label
	_transfer_label = _add_row(rows, HubStyle.BODY_SIZE, HubStyle.GOOD)
	_transfer_label.add_theme_color_override(&"font_color", HubStyle.MUTED)
	_transfer_value = rows.get_child(-1) as Label
	var fee_label := _add_row(rows, HubStyle.SUBHEAD_SIZE, HubStyle.ACCENT)
	fee_label.text = "= Drop fee"
	fee_label.add_theme_font_override(&"font", HubStyle.strong_font())
	_fee_value = rows.get_child(-1) as Label

	var curves := HBoxContainer.new()
	curves.add_theme_constant_override(&"separation", 8)
	side.add_child(curves)
	_fare_curve = CostCurve.new()
	_fare_curve.title = "LINE FARE BY DEPTH"
	_fare_curve.curve = DropQuote.get_fare
	_fare_curve.x_max = economy.belt.depth_km
	_fare_curve.y_min = economy.drop_fare_top
	_fare_curve.y_max = DropQuote.get_fare(economy.belt.depth_km)
	_fare_curve.right_text = "%d km" % roundi(economy.belt.depth_km)
	_fare_curve.top_text = HubStyle.format_credits(roundi(_fare_curve.y_max))
	_fare_curve.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	curves.add_child(_fare_curve)
	_transfer_curve = CostCurve.new()
	_transfer_curve.title = "TRANSFER"
	_transfer_curve.curve = DropQuote.get_multiplier
	_transfer_curve.x_max = 15.0
	_transfer_curve.y_min = 1.0
	_transfer_curve.y_max = DropQuote.get_multiplier(15.0)
	_transfer_curve.color = HubStyle.LINE
	_transfer_curve.left_text = "on the route"
	_transfer_curve.right_text = "15 km off"
	_transfer_curve.top_text = "×%.1f" % DropQuote.get_multiplier(15.0)
	_transfer_curve.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	curves.add_child(_transfer_curve)

	side.add_child(HubStyle.caption("Insurance · cargo is never covered"))
	var plans := HBoxContainer.new()
	plans.add_theme_constant_override(&"separation", 0)
	side.add_child(plans)

	for i in economy.insurance_plans.size():
		var plan := economy.insurance_plans[i]
		var button := HubStyle.segment("%s · %s" % [plan.display_name, HubStyle.format_credits(GameState.get_premium(i))], _plan_group)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override(&"font_size", HubStyle.COMPACT_BUTTON_SIZE)
		button.toggled.connect(func(_on: bool) -> void: refresh())
		plans.add_child(button)
		_plan_buttons.append(button)

	_plan_buttons[0].button_pressed = true
	_plan_info = HubStyle.label("", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	_plan_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_plan_info)

	_refit = CheckBox.new()
	_refit.button_pressed = true
	_refit.toggled.connect(func(_on: bool) -> void: refresh())
	side.add_child(_refit)

	_warning = HubStyle.label("", HubStyle.SMALL_SIZE, HubStyle.BAD)
	_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_warning)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(spacer)

	side.add_child(HubStyle.rule())
	_total = HubStyle.strong("", HubStyle.HEADING_SIZE)
	_total.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_total)
	_pickup = HubStyle.label("", HubStyle.SMALL_SIZE, HubStyle.DIM)
	_pickup.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_pickup)
	_office_note = HubStyle.label("", HubStyle.SMALL_SIZE, HubStyle.DIM)
	_office_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_office_note)

	# The main button closes the right-hand column, across its whole width.
	_go = HubStyle.primary("BOARD THE MOTHERSHIP")
	_go.pressed.connect(_on_go)
	side.add_child(_go)

	GameState.credits_changed.connect(refresh)

	if _kept_beacon != null and GameState.beacons.has(_kept_beacon):
		_beacons_button.button_pressed = true
		_show_beacons()
	else:
		_map_button.button_pressed = true
		_show_map()


func refresh() -> void:
	if _go == null: # Pressing the default choices in _build() calls this before the panel is complete
		return

	if _drop == null:
		_show_no_drop()
		return

	var economy := GameState.ECONOMY
	_fare_label.text = "Line fare at %d km" % roundi(_drop.depth)
	_fare_value.text = HubStyle.format_credits(roundi(_drop.fare))
	_transfer_value.text = "×%.2f" % _drop.multiplier
	_fee_value.text = HubStyle.format_credits(_drop.fee)
	_fare_curve.set_marker(_drop.depth, HubStyle.format_credits(roundi(_drop.fare)))

	if _drop.beacon != null:
		_place.text = "Beacon %s · %d km into the belt" % [_drop.beacon.name, roundi(_drop.depth)]
		_hop.text = "Dropped on run %d. The mothership goes straight to it, wherever today's route runs." % _drop.beacon.run_number
		_transfer_label.text = "× Transfer: none at a beacon"
		_transfer_curve.set_marker(0.0, "×%.2f" % _drop.multiplier)
	else:
		_place.text = "%d km into the belt · %.1f km from the route" % [roundi(_drop.depth), _drop.hop.distance]
		_hop.text = "Hop off on the %s: the nearest leg, so the cheapest." % _drop.get_leg_text()
		_transfer_label.text = "× Transfer, %.1f km off the route" % _drop.hop.distance
		_transfer_curve.set_marker(_drop.hop.distance, "×%.2f" % _drop.multiplier)

	var plan_index := _get_pressed(_plan_buttons)
	_plan_info.text = economy.insurance_plans[plan_index].description

	var refit_cost := GameState.get_refit_cost()
	_refit.disabled = refit_cost <= 0
	_refit.text = "Refill: %s   %s" % [", ".join(_get_refill_parts()), HubStyle.format_credits(refit_cost)] if refit_cost > 0 else "Tanks and racks are full"

	var warnings: PackedStringArray = []

	if GameState.needs_repair():
		warnings.append("Hull at %d%%. The mechanic can patch it before you go." % roundi(GameState.hull_ratio * 100.0))

	if _is_leaving_short():
		warnings.append("Not full: %s." % ", ".join(_get_short_parts()))

	var fuel_warning := _get_fuel_warning()

	if not fuel_warning.is_empty():
		warnings.append(fuel_warning)

	_warning.text = "\n".join(warnings)
	_warning.visible = not warnings.is_empty()

	var refit := _refit.button_pressed and refit_cost > 0
	var cost := GameState.get_undock_cost(_drop, plan_index, refit)
	var pickup := roundi(_drop.fee * economy.pickup_fee_multiplier)
	_pickup.text = "Later, the pickup call: drop fee × %s = %s" % [str(economy.pickup_fee_multiplier), HubStyle.format_credits(pickup)]
	_office_note.text = "\n".join(_get_office_notes())
	_office_note.visible = not _office_note.text.is_empty()

	_is_confirming = false
	_go.text = "BOARD THE MOTHERSHIP"

	if GameState.is_broke():
		var is_free := GameState.is_free_drop(_drop, plan_index)
		_total.text = "Free drop: the Union pays for broke miners, uninsured, up to %s." % HubStyle.format_credits(economy.free_drop_max_fee)
		_go.disabled = not is_free
	elif GameState.can_afford(cost):
		_total.text = "Pay now %s · wallet %s" % [HubStyle.format_credits(cost), HubStyle.format_credits(GameState.credits)]
		_go.disabled = false
	else:
		_total.text = "Pay now %s. Not enough credits: sell some ore first." % HubStyle.format_credits(cost)
		_go.disabled = true


# A label and its value, right-aligned in the next column. Returns the label.
func _add_row(rows: GridContainer, font_size: int, value_color: Color) -> Label:
	var name_label := HubStyle.label("", font_size)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_child(name_label)
	var value := HubStyle.figure("", font_size, value_color)
	rows.add_child(value)
	return name_label


# On the outbound leg, DEFAULT_DEPTH km out.
func _get_default_pick() -> Vector2:
	for point in _route.outbound:
		if point.x >= DEFAULT_DEPTH:
			return point

	return _route.outbound[0]


func _get_pressed(buttons: Array[Button]) -> int:
	for i in buttons.size():
		if buttons[i].button_pressed:
			return i

	return 0


func _show_map() -> void:
	_map_frame.visible = true
	_beacon_list.visible = false
	_side_title.text = "Drop point · click the map".to_upper()
	_kept_beacon = null
	var seed_value := GameState.get_next_run_seed()
	_map.pick(_kept_pick if _kept_seed == seed_value else _get_default_pick())


func _show_beacons() -> void:
	_map_frame.visible = false
	_beacon_list.visible = true
	_side_title.text = "Beacon drop · pick a beacon".to_upper()
	_beacon_list.pick(_kept_beacon)

	if not _beacon_list.has_beacons():
		_on_beacon_unpicked()


func _on_point_picked(km: Vector2) -> void:
	_drop = DropQuote.create(_route, km)
	_kept_pick = km
	_kept_seed = GameState.get_next_run_seed()
	refresh()


func _on_beacon_picked(record: BeaconRecord) -> void:
	_drop = DropQuote.create_for_beacon(record)
	_kept_beacon = record
	_refresh_beacons_tab()
	refresh()


func _on_beacon_unpicked() -> void:
	_drop = null
	_kept_beacon = null
	_refresh_beacons_tab()
	refresh()


func _refresh_beacons_tab() -> void:
	_beacons_button.text = "Beacons · %d/%d" % [GameState.beacons.size(), GameState.MAX_BEACONS]


# Nothing to drop at: the Beacons tab with no beacon left.
func _show_no_drop() -> void:
	_place.text = "No beacon to drop at"
	_hop.text = "Pick the belt map to choose a drop point."
	_fare_label.text = ""
	_fare_value.text = ""
	_transfer_label.text = ""
	_transfer_value.text = ""
	_fee_value.text = ""
	_total.text = ""
	_pickup.text = ""
	_go.disabled = true


# The office's part of leaving: the newsletter's next issue, the debt's interest.
func _get_office_notes() -> PackedStringArray:
	var notes: PackedStringArray = []

	if GameState.newsletter.tier > 0:
		notes.append("Includes The Belt Ledger (%s), %s: the issue you'll read when you're back." % [Newsletter.TIER_NAMES[GameState.newsletter.tier], HubStyle.format_credits(GameState.get_newsletter_bill())])

	if GameState.debt > 0:
		notes.append("Interest: %s added to your debt (%s) as you leave." % [HubStyle.format_credits(GameState.get_interest()), HubStyle.format_credits(GameState.debt)])

	return notes


# A ship without a fuel tank only has its drop tanks: once they're dry, nothing fires.
# Hulls with their own tanks (the Bucket's saddle tanks) always have some fuel.
func _get_fuel_warning() -> String:
	if GameState.loadout.rooms.has(Room.Type.FUEL_TANK) or GameState.get_hull_layout().built_in_fuel > 0.0:
		return ""

	if GameState.loadout.soft_points.has(SoftPoint.Type.DROP_TANK):
		return "No fuel tank aboard: the drop tanks are all your fuel. When they run dry, no thruster fires."

	return "No fuel tank and no drop tank: the thrusters won't fire."


# What the refill buys, for the check box.
func _get_refill_parts() -> PackedStringArray:
	var parts: PackedStringArray = []

	if GameState.fuel_missing > GameState.DUST:
		parts.append("fuel")

	if GameState.ammo_missing > 0:
		parts.append("%d rounds" % GameState.ammo_missing)

	if GameState.get_beacons_missing() > 0:
		parts.append("%d beacon%s" % [GameState.get_beacons_missing(), "s" if GameState.get_beacons_missing() > 1 else ""])

	if GameState.get_canisters_missing() > 0:
		parts.append("%d canister%s" % [GameState.get_canisters_missing(), "s" if GameState.get_canisters_missing() > 1 else ""])

	if GameState.get_drones_missing() > 0:
		parts.append("%d mule%s" % [GameState.get_drones_missing(), "s" if GameState.get_drones_missing() > 1 else ""])

	return parts


func _is_leaving_short() -> bool:
	return not _refit.button_pressed and GameState.get_refit_cost() > 0


# What's missing if the player leaves without the refill.
func _get_short_parts() -> PackedStringArray:
	var parts: PackedStringArray = []

	if GameState.fuel_missing > GameState.DUST:
		parts.append("fuel %d units short" % ceili(GameState.fuel_missing))

	if GameState.ammo_missing > 0:
		parts.append("%d rounds short" % GameState.ammo_missing)

	if GameState.get_beacons_missing() > 0:
		var capacity := GameState.get_beacon_capacity()
		parts.append("beacons %d / %d" % [capacity - GameState.get_beacons_missing(), capacity])

	if GameState.get_canisters_missing() > 0:
		var canister_capacity := GameState.get_canister_capacity()
		parts.append("canisters %d / %d" % [canister_capacity - GameState.get_canisters_missing(), canister_capacity])

	if GameState.get_drones_missing() > 0:
		var drone_capacity := GameState.get_drone_capacity()
		parts.append("mules %d / %d" % [drone_capacity - GameState.get_drones_missing(), drone_capacity])

	return parts


func _on_go() -> void:
	if _drop == null:
		return

	# Leaving short: the first press only asks.
	if _is_leaving_short() and not _is_confirming:
		_is_confirming = true
		_go.text = "NOT FULL. BOARD ANYWAY?"
		return

	var refit := _refit.button_pressed and GameState.get_refit_cost() > 0
	GameState.start_run(_drop, _get_pressed(_plan_buttons), refit)
