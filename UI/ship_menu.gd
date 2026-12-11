class_name ShipMenu
extends CanvasLayer

# The in-game ship menu. The ship_menu action (J) opens and closes it, Escape closes it, 1-8 pick a tab
# (physical keys: the same on AZERTY). The game is paused while it's open.
# Its look comes from the flown hull's brand (MenuSkin): Green screen for Garrow, Livery for Meridian,
# Vector for Kestrel, Surplus for CDS, Instrument for Halcyon. A skin may add a column on the right
# of every tab (MenuSkin.make_side_panel: Halcyon's assay), refreshed when the menu opens. When the
# brand changes between two openings, the whole menu is built again with the new skin.
# Layout, top to bottom: the band (header and tabs), the stripe, the body (the picked tab), the footer.
# Each skin paints those four parts (MenuBand, MenuBody, MenuFooter theme variations). A skin with
# tabs_below moves the tabs out of the band, under the footer.
# The map action (M) opens it on the Map tab, or switches to it; M on the Map tab closes the menu.
# Tabs (UI/ShipMenu/Tabs): Contracts, Modules, Hold, Ship, Comms, Beacons, Map, Field notes. Each is a ShipMenuTab that
# rebuilds itself in refresh(): when the menu opens, when its tab is picked, and after the player
# does something in it. Everything is built in code; the scene is just this node.
# process_mode is ALWAYS (set in the scene) so this node still gets input while the tree is paused.
# The pause menu (PauseMenu autoload) gets unhandled input after the scene, so this menu sees Escape
# first and can close itself.

const TAB_KEYS: Array[Key] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8]
const FRAME_SIZE := Vector2(1080.0, 600.0)
const SIDE_PANEL_GAP: int = 22 # Between the tab and the skin's side panel
const TABS_BELOW_GAP: int = 12 # Between the footer and the tabs, when the skin puts them there

@export var ship: RigidBody2D
@export var grinder: Grinder
@export var rooms: ShipRooms
@export var hardpoints: ShipHardpoints
@export var ship_damage: ShipDamage
@export var dispatch: MothershipDispatch
@export var cockpit: Cockpit

var current_tab: int = 0
var style: MenuSkin # The skin the menu is built with

var _root: Control
var _tabs: Array[ShipMenuTab] = []
var _tab_buttons: Array[Button] = []
var _ship_label: Label
var _frame: PanelContainer
var _side_panel: Control # The skin's column on the right of every tab, or null (MenuSkin.make_side_panel)


func _ready() -> void:
	visible = false
	get_viewport().size_changed.connect(_fit_frame)
	_build(MenuSkin.use_ship_brand(ship))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ship_menu"):
		if visible:
			_close()
		elif not get_tree().paused: # Not over the pause menu
			_open()

		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("map"):
		_toggle_map()
		get_viewport().set_input_as_handled()
		return

	if not visible:
		return

	if event.is_action_pressed("pause"):
		_close()
		get_viewport().set_input_as_handled()
		return

	var key := event as InputEventKey

	if key != null and key.pressed and not key.echo:
		var index := TAB_KEYS.find(key.physical_keycode)

		if index >= 0 and index < _tabs.size():
			show_tab(index)
			get_viewport().set_input_as_handled()


func show_tab(index: int) -> void:
	current_tab = index

	for i in _tabs.size():
		_tabs[i].visible = i == index
		_tab_buttons[i].set_pressed_no_signal(i == index)

	_tabs[index].refresh()


# M: open on the map, switch to it, or close it if it's already showing.
func _toggle_map() -> void:
	var map_index := -1

	for i in _tabs.size():
		if _tabs[i] is MapTab:
			map_index = i

	if visible and current_tab == map_index:
		_close()
	elif visible:
		show_tab(map_index)
	elif not get_tree().paused:
		current_tab = map_index
		_open()


func _open() -> void:
	var skin := MenuSkin.use_ship_brand(ship)

	if skin != style:
		_build(skin)

	get_tree().paused = true
	visible = true
	Feedback.log_event("ship_menu", "Opened")
	_ship_label.text = style.shout(GameState.get_hull().display_name if GameState.is_run_active else "Test run")
	_tab_buttons[0].text = _get_tab_text(0) # Contracts: shows how many are active
	show_tab(current_tab)

	if _side_panel != null and _side_panel.has_method(&"refresh"):
		_side_panel.call(&"refresh", self)


func _close() -> void:
	get_tree().paused = false
	visible = false
	get_viewport().gui_release_focus() # Otherwise Space would "click" the last focused button


# --- Layout


func _fit_frame() -> void:
	if _frame != null:
		UiFit.shrink_centered(_frame, get_viewport().get_visible_rect().size)


# Builds the whole menu with `skin`, replacing the previous one if there is one.
func _build(skin: MenuSkin) -> void:
	if _root != null:
		remove_child(_root)
		_root.queue_free()

	style = skin
	_tabs.clear()
	_tab_buttons.clear()

	_root = Control.new()
	_root.theme = style.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = style.veil_color
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	_frame = PanelContainer.new()
	_frame.theme_type_variation = &"MenuFrame"
	_frame.custom_minimum_size = FRAME_SIZE
	center.add_child(_frame)
	# A tab with a lot in it can make the frame grow: keep it on screen (UiFit).
	_frame.resized.connect(_fit_frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	_frame.add_child(column)

	_tabs = [ContractsTab.new(), ModulesTab.new(), HoldTab.new(), ShipTab.new(), CommsTab.new(), BeaconsTab.new(), MapTab.new(), FieldNotesTab.new()]
	column.add_child(_make_band())

	var stripe := ColorRect.new()
	stripe.color = style.stripe_color
	stripe.custom_minimum_size.y = style.stripe_height
	column.add_child(stripe)

	var body := PanelContainer.new()
	body.theme_type_variation = &"MenuBody"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_panel = style.make_side_panel()

	if _side_panel == null:
		body.add_child(pages)
	else:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", SIDE_PANEL_GAP)
		body.add_child(row)
		row.add_child(pages)
		row.add_child(_side_panel)
		_frame.custom_minimum_size.x = FRAME_SIZE.x + _side_panel.custom_minimum_size.x + SIDE_PANEL_GAP

	for tab in _tabs:
		tab.menu = self
		tab.visible = false
		pages.add_child(tab)

	var footer := PanelContainer.new()
	footer.theme_type_variation = &"MenuFooter"
	footer.add_child(_make_footer())
	column.add_child(footer)

	if style.tabs_below:
		var keys := MarginContainer.new()
		keys.add_theme_constant_override("margin_top", TABS_BELOW_GAP)
		keys.add_child(_make_tab_bar())
		column.add_child(keys)


# Header, and the tabs unless the skin puts them below.
func _make_band() -> PanelContainer:
	var band := PanelContainer.new()
	band.theme_type_variation = &"MenuBand"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	band.add_child(box)
	box.add_child(_make_header())

	if not style.tabs_below:
		box.add_child(_make_tab_bar())

	return band


func _make_header() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.add_child(style.make_label(style.title_text, &"MenuBandTitle"))
	_ship_label = style.make_label("", &"MenuBandSmall")
	row.add_child(_ship_label)
	row.add_child(style.make_spacer())
	row.add_child(style.make_lamp(style.warn, "Paused", &"MenuBandValue"))
	row.add_child(style.make_key(Cockpit.get_key_text(&"ship_menu"), &"MenuBandKey"))
	row.add_child(style.make_label(style.shout("Close"), &"MenuBandSmall"))
	return row


func _make_tab_bar() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var group := ButtonGroup.new()

	for i in _tabs.size():
		var button := Button.new()
		button.theme_type_variation = &"MenuTab"
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.text = _get_tab_text(i)
		button.pressed.connect(show_tab.bind(i))
		row.add_child(button)
		_tab_buttons.append(button)

	return row


func _get_tab_text(index: int) -> String:
	var text := "%d  %s" % [index + 1, style.shout(_tabs[index].get_title())]

	if _tabs[index] is ContractsTab and not GameState.guild.active.is_empty():
		text += " (%d)" % GameState.guild.active.size()

	return text


func _make_footer() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(style.make_key("1"))
	row.add_child(style.make_label("-", &"MenuSmall"))
	row.add_child(style.make_key(str(_tabs.size())))
	row.add_child(style.make_label(style.shout("Tabs"), &"MenuSmall"))
	var map_gap := Control.new()
	map_gap.custom_minimum_size.x = 12.0
	row.add_child(map_gap)
	row.add_child(style.make_key(Cockpit.get_key_text(&"map")))
	row.add_child(style.make_label(style.shout("Map"), &"MenuSmall"))
	var gap := Control.new()
	gap.custom_minimum_size.x = 12.0
	row.add_child(gap)
	row.add_child(style.make_key("Esc"))
	row.add_child(style.make_label(style.shout("Close"), &"MenuSmall"))
	row.add_child(style.make_spacer())
	row.add_child(style.make_label(style.shout("Prices frozen until docking"), &"MenuSmall"))
	return row
