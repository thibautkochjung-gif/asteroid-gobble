extends CanvasLayer

# The pause menu, in the station's look (HubStyle, "Ring Terminal"). The pause action (Escape)
# opens it in the field and at the station when nothing else is open: as an autoload, this node is
# the last to get unhandled input, so the scene's own panels and menus see Escape first and close.
# It doesn't open over something that already paused the game (ship menu, prompts).
# The game behind fades: pause_backdrop.gdshader blurs, darkens and desaturates the frozen frame.
# Pages: the main one (resume, settings, controls, quit), Settings (Audio, Display, Accessibility
# tabs) and Controls (rebinding, Keybinds). Escape steps back a page, then resumes.
# In the field, a strip shows where the run stands. There's no saving in space: quitting a run
# (to the station, the main menu or the desktop) asks first, then cancels it (GameState.cancel_run()):
# the player is back as they were before undocking, fees refunded, everything from the run lost.
# A test run (F6) quits without touching the save.
# At the station, the game saves on its own: the quit buttons say "Save & quit" and save first,
# with no confirmation since nothing is lost.
# Closing the window (title bar, Alt+F4) goes through here too (_notification): at the station it
# saves and quits, in a run it opens this menu on the desktop confirmation.
# Debug builds only: a small DEV button in the field and at the station opens the developer menu
# (res://_dev/dev_menu.gd, loaded by path so release exports can leave it out: see
# addons/dev_tools_export). At the station, its field-only commands are greyed out.
# On the main menu, Escape doesn't open it: the menu's Settings button calls open_from_title(),
# which shows the same pages with Back instead of Resume and the quit buttons.
# Autoload: PauseMenu (this scene, after Settings). Everything is built in code.

enum Page { MAIN, SETTINGS, CONTROLS, DEV }

const PANEL_WIDTH: float = HubStyle.DIALOG_WIDTH
const LIST_HEIGHT: float = 360.0 # px of the controls list before it scrolls
const SETTINGS_HEIGHT: float = 322.0 # px: the longest settings tab (Accessibility, 7 rows)
const FADE_TIME: float = 0.18 # s, real time
const ROW_HEIGHT: float = 34.0
const BINDING_WIDTH: float = 128.0
const SLIDER_WIDTH: float = 220.0
const BACKDROP_SHADER: Shader = preload("res://UI/Pause/pause_backdrop.gdshader")
const SETTINGS_TABS: Array[String] = ["Audio", "Display", "Accessibility"]
const DEV_MENU_PATH: String = "res://_dev/dev_menu.gd"

var _page: Page = Page.MAIN
var _settings_tab: int = 0
var _confirming: StringName = &"" # &"hub", &"title" or &"desktop" while a quit waits for confirmation
var _from_title: bool = false # Opened by the main menu: settings only
var _was_paused: bool = false # The tree was already paused when the menu opened (the window was closed over a menu)
var _confirming_reset: bool = false
var _listening_action: StringName = &"" # Set while the player rebinds a key
var _listening_slot: int = 0
var _list_scroll: float = 0.0 # Kept across rebuilds of the controls list

var _backdrop_material := ShaderMaterial.new()
var _root: Control
var _panel: HubFrame
var _content: VBoxContainer
var _fit_pending: bool = false
var _owns_oversampling: bool = false # True when the pause menu set the viewport's text oversampling (in the field)
var _fade: Tween
var _dev_menu: GDScript # Null in release builds
var _dev_button: Button


func _ready() -> void:
	layer = 100 # Over the HUD and the menus, under Settings' colour filter
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	if OS.is_debug_build() and ResourceLoader.exists(DEV_MENU_PATH):
		_dev_menu = load(DEV_MENU_PATH)

	_build_frame()
	get_viewport().size_changed.connect(_fit_panel)
	get_tree().scene_changed.connect(_on_scene_changed)
	Settings.keybinds_changed.connect(_on_keybinds_changed)
	Settings.changed.connect(_on_setting_changed)
	Feedback.form_closed.connect(_on_feedback_closed)
	get_tree().set_auto_accept_quit(false) # _notification decides


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"pause"):
		return

	if visible:
		_step_back()
	elif not get_tree().paused and not _is_on_title():
		open()
	else:
		return

	get_viewport().set_input_as_handled()


# While rebinding, the next key or mouse button goes to the action, before the buttons see it.
func _input(event: InputEvent) -> void:
	if not visible or _listening_action.is_empty():
		return

	var key := event as InputEventKey
	var mouse := event as InputEventMouseButton

	if key != null and key.pressed and not key.echo:
		get_viewport().set_input_as_handled()

		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
			_stop_listening()
		elif key.keycode == KEY_DELETE or key.keycode == KEY_BACKSPACE:
			_bind(null)
		else:
			_bind(Keybinds.make_binding(key))
	elif mouse != null and mouse.pressed:
		var binding := Keybinds.make_binding(mouse)

		if binding != null:
			get_viewport().set_input_as_handled()
			_bind(binding)


# The window's close button, Alt+F4.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_close_requested()


func _on_close_requested() -> void:
	var run_link := _get_run_link()

	if run_link == null or not GameState.is_run_active:
		if run_link == null and not _is_on_title():
			GameState.save_game()

		get_tree().quit()
		return

	if run_link.is_ending():
		return # Docking or lost: the station is a few seconds away. Closing there saves

	if not visible:
		open()

	_page = Page.MAIN
	_ask_quit(&"desktop")


func open() -> void:
	_from_title = false
	_open()


func open_from_title() -> void:
	_from_title = true
	_open()


func _is_on_title() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == GameState.TITLE_SCENE


func _open() -> void:
	Feedback.remember_screen() # The game as it is, before the menu covers it
	Feedback.log_event("paused")
	_page = Page.MAIN
	_panel.set_title("OPTIONS" if _from_title else "PAUSED")
	_confirming = &""
	_stop_listening(false)
	_was_paused = get_tree().paused
	get_tree().paused = true
	visible = true
	_owns_oversampling = get_viewport().oversampling_override == 0.0
	_fit_panel()
	_rebuild()
	_fade_in()


func close() -> void:
	_stop_listening(false)
	Feedback.forget_screen()
	visible = false
	get_tree().paused = _was_paused
	_was_paused = false

	if _owns_oversampling:
		get_viewport().oversampling_override = 0.0
		_owns_oversampling = false

	get_viewport().gui_release_focus() # Otherwise Space would "click" the last focused button


func _step_back() -> void:
	if not _listening_action.is_empty():
		_stop_listening()
	elif not _confirming.is_empty():
		_confirming = &""
		_rebuild()
	elif _page != Page.MAIN:
		_show_page(Page.MAIN)
	else:
		close()


func _show_page(page: Page) -> void:
	_page = page
	_confirming = &""
	_confirming_reset = false
	_list_scroll = 0.0
	_stop_listening(false)
	_rebuild()


func _on_scene_changed() -> void:
	# The new scene is already set up: if it sets the text oversampling itself (the hub), resetting
	# it here would undo that. Quitting through the menu closes it before the scene changes.
	_owns_oversampling = false

	if visible:
		close()


# The focus goes back to the menu's buttons.
func _on_feedback_closed() -> void:
	if visible:
		_rebuild()


func _on_setting_changed(key: StringName) -> void:
	if key == &"ui_scale":
		_queue_fit()


func _on_keybinds_changed() -> void:
	if visible and _page == Page.CONTROLS:
		_rebuild()


# --- Frame


func _build_frame() -> void:
	var copy := BackBufferCopy.new() # The screen as drawn so far, HUD included
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)

	_backdrop_material.shader = BACKDROP_SHADER
	var backdrop := ColorRect.new()
	backdrop.material = _backdrop_material
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP # The game behind doesn't get clicks
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	_root = Control.new() # Not a CenterContainer: containers reset their children's scale
	_root.theme = HubStyle.get_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	# The station's window, without a close button: Escape resumes.
	_panel = HubFrame.new("PAUSED", "", false)
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
	_panel.minimum_size_changed.connect(_queue_fit)
	_root.add_child(_panel)
	_content = _panel.content

	_dev_button = HubStyle.button("DEV", HubStyle.COMPACT_BUTTON_SIZE)
	_dev_button.custom_minimum_size = Vector2(40.0, 22.0)
	_dev_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dev_button.tooltip_text = "Developer menu (debug builds only)"
	_dev_button.pressed.connect(_show_page.bind(Page.DEV))
	_dev_button.visible = false
	_panel.title_bar.add_child(_dev_button)


func _fade_in() -> void:
	if _fade != null:
		_fade.kill()

	_backdrop_material.set_shader_parameter(&"amount", 0.0)
	_root.modulate.a = 0.0
	_fade = create_tween().set_parallel().set_ignore_time_scale()
	_fade.tween_method(_set_backdrop_amount, 0.0, 1.0, FADE_TIME)
	_fade.tween_property(_root, ^"modulate:a", 1.0, FADE_TIME)


func _set_backdrop_amount(amount: float) -> void:
	_backdrop_material.set_shader_parameter(&"amount", amount)


# Placing waits for the end of the frame, once the page's containers are laid out.
func _queue_fit() -> void:
	if _fit_pending:
		return

	_fit_pending = true
	_fit_panel.call_deferred()


# Shown at the station's scale (HubStyle.get_stage_scale), so its text matches the station's
# windows (the UI size included), shrunk further only if it still doesn't fit, and centred.
func _fit_panel() -> void:
	_fit_pending = false
	var view := get_viewport().get_visible_rect().size
	var stage_scale := HubStyle.get_stage_scale(view) * Settings.ui_scale
	_panel.reset_size() # A Control grows with its content but never shrinks back on its own
	var shown := UiFit.shrink_to_fit(_panel, view, stage_scale)
	_panel.position = ((view - shown) * 0.5).round()

	# At the station, the hub already rasterizes text at the stage's scale. In the field, this menu does.
	if visible and _owns_oversampling:
		HubStyle.sharpen_text(get_viewport(), stage_scale)


func _rebuild() -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()

	_panel.set_place(_get_place_text())
	_dev_button.visible = _dev_menu != null and not _from_title and _page != Page.DEV

	match _page:
		Page.MAIN:
			_build_main()
		Page.SETTINGS:
			_build_settings()
		Page.CONTROLS:
			_build_controls()
		Page.DEV:
			_build_dev()


# --- Main page


func _build_main() -> void:
	var run_link := _get_run_link()

	if run_link != null and GameState.is_run_active:
		_content.add_child(_build_run_strip(run_link))

	if not _confirming.is_empty():
		_build_confirmation(run_link)
		return

	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", 8)
	_content.add_child(buttons)

	if _from_title:
		_build_title_main(buttons)
		return

	var resume := HubStyle.primary("Resume")
	resume.pressed.connect(close)
	buttons.add_child(resume)
	resume.grab_focus.call_deferred()

	var settings := HubStyle.button("Settings", HubStyle.BUTTON_SIZE)
	settings.custom_minimum_size.y = ROW_HEIGHT
	settings.pressed.connect(_show_page.bind(Page.SETTINGS))
	buttons.add_child(settings)

	var controls := HubStyle.button("Controls", HubStyle.BUTTON_SIZE)
	controls.custom_minimum_size.y = ROW_HEIGHT
	controls.pressed.connect(_show_page.bind(Page.CONTROLS))
	buttons.add_child(controls)

	buttons.add_child(_make_feedback_button())

	buttons.add_child(HubStyle.rule(HubStyle.RULE))
	var can_quit := run_link == null or not run_link.is_ending()
	var at_station := run_link == null
	var note := HubStyle.label(_get_save_note(run_link), HubStyle.SMALL_SIZE, HubStyle.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	buttons.add_child(note)

	if run_link != null:
		var to_hub := HubStyle.danger("Quit to hub", HubStyle.BUTTON_SIZE)
		to_hub.custom_minimum_size.y = ROW_HEIGHT
		to_hub.disabled = not can_quit
		to_hub.pressed.connect(_ask_quit.bind(&"hub"))
		buttons.add_child(to_hub)

	var to_title := HubStyle.danger("Save & quit to main menu" if at_station else "Quit to main menu", HubStyle.BUTTON_SIZE)
	to_title.custom_minimum_size.y = ROW_HEIGHT
	to_title.disabled = not can_quit
	to_title.pressed.connect(_ask_quit.bind(&"title"))
	buttons.add_child(to_title)

	var to_desktop := HubStyle.danger("Save & quit to desktop" if at_station else "Quit to desktop", HubStyle.BUTTON_SIZE)
	to_desktop.custom_minimum_size.y = ROW_HEIGHT
	to_desktop.disabled = not can_quit
	to_desktop.pressed.connect(_ask_quit.bind(&"desktop"))
	buttons.add_child(to_desktop)


func _make_feedback_button() -> Button:
	var key := Keybinds.get_action_text(&"feedback")
	var result := HubStyle.button("Send feedback (%s)" % key if key != "?" else "Send feedback", HubStyle.BUTTON_SIZE)
	result.custom_minimum_size.y = ROW_HEIGHT
	result.pressed.connect(Feedback.open_form)
	return result


func _get_save_note(run_link: RunLink) -> String:
	if run_link == null:
		return "The game saves automatically at the station."

	if not GameState.is_run_active:
		return "Test run: nothing is saved."

	return "No saving in space. Quitting cancels this run."


# From the main menu: the settings pages, and Back.
func _build_title_main(buttons: VBoxContainer) -> void:
	for page: Page in [Page.SETTINGS, Page.CONTROLS]:
		var button := HubStyle.button("Settings" if page == Page.SETTINGS else "Controls", HubStyle.BUTTON_SIZE)
		button.custom_minimum_size.y = ROW_HEIGHT
		button.pressed.connect(_show_page.bind(page))
		buttons.add_child(button)

		if page == Page.SETTINGS:
			button.grab_focus.call_deferred()

	buttons.add_child(HubStyle.rule(HubStyle.RULE))
	var back := HubStyle.button("Back", HubStyle.BUTTON_SIZE)
	back.custom_minimum_size.y = ROW_HEIGHT
	back.pressed.connect(close)
	buttons.add_child(back)


# Fuel, hull and cargo, as they stand.
func _build_run_strip(run_link: RunLink) -> Control:
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override(&"panel", HubStyle.card())

	var items := HBoxContainer.new()
	items.add_theme_constant_override(&"separation", 24)
	strip.add_child(items)

	var rooms := run_link.ship_rooms
	var fuel_capacity := rooms.get_fuel_capacity()
	var fuel := rooms.get_fuel() / fuel_capacity if fuel_capacity > 0.0 else 0.0
	var hull := run_link.ship_damage.get_hull_ratio()
	_add_figure(items, "Fuel", "%d%%" % roundi(fuel * 100.0), HubStyle.BAD if fuel < 0.2 else HubStyle.TEXT)
	_add_figure(items, "Hull", "%d%%" % roundi(hull * 100.0), HubStyle.BAD if hull < 0.5 else HubStyle.TEXT)
	_add_figure(items, "Ore aboard", "%d u" % roundi(run_link.get_ore_units()), HubStyle.TEXT)
	_add_figure(items, "Run", "#%d" % GameState.run_count, HubStyle.TEXT)
	return strip


func _add_figure(parent: Container, caption_text: String, value: String, color: Color) -> void:
	var pair := VBoxContainer.new()
	pair.add_theme_constant_override(&"separation", 2)
	pair.add_child(HubStyle.caption(caption_text))
	var figure := HubStyle.figure(value, HubStyle.SUBHEAD_SIZE, color)
	figure.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	pair.add_child(figure)
	parent.add_child(pair)


# At the station there's nothing to lose: no confirmation, it saves and quits.
func _ask_quit(where: StringName) -> void:
	if _get_run_link() == null:
		_quit(where)
		return

	_confirming = where
	_rebuild()


func _build_confirmation(run_link: RunLink) -> void:
	var is_run := run_link != null and GameState.is_run_active
	var questions := { &"hub": "Back to the station?", &"title": "Back to the main menu?", &"desktop": "Quit the game?" }
	var question: String = questions[_confirming]
	var detail := ""

	if is_run:
		var units := roundi(run_link.get_ore_units())
		detail = "You can't save in space. If you leave now, this run is cancelled: you'll be back at the station as you were before undocking, with the undock fees refunded."
		detail += " Everything from this run is lost: the cargo aboard"
		detail += " (%d u)" % units if units > 0 else ""
		detail += ", beacons placed and contract progress."
	elif run_link != null:
		detail = "Test run: nothing is saved."

	_content.add_child(HubStyle.strong(question, HubStyle.HEADING_SIZE))

	if not detail.is_empty():
		var detail_label := HubStyle.label(detail, HubStyle.BODY_SIZE, HubStyle.MUTED)
		detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_content.add_child(detail_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	_content.add_child(row)

	var stay := HubStyle.button("Stay", HubStyle.BUTTON_SIZE)
	stay.custom_minimum_size = Vector2(110.0, ROW_HEIGHT)
	stay.pressed.connect(_step_back)
	row.add_child(stay)

	var labels := { &"hub": "Quit to hub", &"title": "Quit to main menu", &"desktop": "Quit to desktop" }
	var quit := HubStyle.danger(labels[_confirming], HubStyle.BUTTON_SIZE)
	quit.custom_minimum_size = Vector2(160.0, ROW_HEIGHT)
	quit.pressed.connect(_quit.bind(_confirming))
	row.add_child(quit)
	stay.grab_focus.call_deferred()


func _quit(where: StringName) -> void:
	var run_link := _get_run_link()
	_was_paused = false # The scene goes: whatever paused it under the menu goes with it
	close()

	if run_link != null and GameState.is_run_active:
		GameState.cancel_run() # Back to before the undock, as saved then
	elif run_link == null:
		GameState.save_game()

	match where:
		&"hub":
			get_tree().change_scene_to_file(GameState.HUB_SCENE)
		&"title":
			get_tree().change_scene_to_file(GameState.TITLE_SCENE)
		&"desktop":
			get_tree().quit()


# --- Developer page (debug builds only)


func _build_dev() -> void:
	var run_link := _get_run_link()

	if _dev_menu == null or _from_title:
		_page = Page.MAIN
		_build_main()
		return

	var note := "swaps last for this sortie" if run_link != null else "changes are saved"
	_content.add_child(HubStyle.caption("Developer tools · %s" % note, HubStyle.BAD))
	var scroll: ScrollContainer = _dev_menu.call(&"build", _content, run_link, _rebuild)
	scroll.set_deferred(&"scroll_vertical", roundi(_list_scroll))
	scroll.get_v_scroll_bar().value_changed.connect(func(value: float) -> void: _list_scroll = value)
	_add_back_footer()


# --- Settings page


func _build_settings() -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override(&"separation", 18)
	_content.add_child(tabs)
	var group := ButtonGroup.new()

	for i in SETTINGS_TABS.size():
		var tab := HubStyle.tab(SETTINGS_TABS[i], group)
		tab.button_pressed = i == _settings_tab
		tab.pressed.connect(_show_settings_tab.bind(i))
		tabs.add_child(tab)

	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 0)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size.y = SETTINGS_HEIGHT # Same panel height on every tab
	_content.add_child(list)

	match _settings_tab:
		0:
			_add_slider_row(list, "Master volume", "", &"master_volume")
			_add_slider_row(list, "Music", "", &"music_volume")
			_add_slider_row(list, "Effects", "", &"sfx_volume")
		1:
			_add_choice_row(list, "Window", "", &"window_mode", ["Windowed", "Fullscreen", "Exclusive"], [Settings.WindowMode.WINDOWED, Settings.WindowMode.FULLSCREEN, Settings.WindowMode.EXCLUSIVE], ["", "", "Exclusive fullscreen: can lower input lag, slower to switch windows."])
			_add_ui_scale_row(list)
			_add_choice_row(list, "V-Sync", "Locks the frame rate to the screen's refresh rate and stops tearing.", &"vsync", ["On", "Off"], [true, false])
		2:
			_add_slider_row(list, "Screen shake", "Camera and cockpit shake from hits, recoil and speed.", &"screen_shake")
			_add_slider_row(list, "Speed effects", "Blur, streaking dust and rumble at high speed. The overspeed alert stays.", &"speed_effects")
			_add_choice_row(list, "Camera lean", "The view leans toward the mouse.", &"camera_lean", ["On", "Off"], [true, false])
			_add_choice_row(list, "Reduce flashing", "Cockpit lights stop flickering on hits. Alerts glow instead of blinking.", &"reduce_flashing", ["Off", "On"], [false, true])
			_add_choice_row(list, "Colour filter", "Shifts colours so ores stay easy to tell apart.", &"color_filter", ["Off", "Protan", "Deutan", "Tritan"], [Settings.ColorFilter.OFF, Settings.ColorFilter.PROTANOPIA, Settings.ColorFilter.DEUTERANOPIA, Settings.ColorFilter.TRITANOPIA], ["", "Protanopia: red-weak", "Deuteranopia: green-weak", "Tritanopia: blue-weak"])
			_add_choice_row(list, "Game speed", "Slows the whole game in the field. The station runs at normal speed.", &"game_speed", ["100%", "85%", "70%", "50%"], [1.0, 0.85, 0.7, 0.5])
			_add_choice_row(list, "Tips", "One-off tips from dispatch in the field, and a short card the first time you open each part of the station.", &"tips", ["On", "Off"], [true, false])

	_add_back_footer()


func _show_settings_tab(index: int) -> void:
	_settings_tab = index
	_rebuild()


func _add_slider_row(list: Container, text: String, tip: String, key: StringName) -> void:
	var items := _add_row(list, text, tip)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = Settings.get(key)
	slider.custom_minimum_size = Vector2(SLIDER_WIDTH, 0.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	items.add_child(slider)

	var figure := HubStyle.figure(_percent(slider.value), HubStyle.SMALL_SIZE)
	figure.custom_minimum_size = Vector2(48.0, 0.0)
	items.add_child(figure)

	slider.value_changed.connect(func(value: float) -> void:
		figure.text = _percent(value)
		Settings.set_setting(key, value)
	)


# UI size: applied when the slider is let go (the menu itself changes size with it, under the
# mouse) or at once from the keyboard. AUTO goes back to the size picked for this screen.
func _add_ui_scale_row(list: Container) -> void:
	var items := _add_row(list, "UI size", "Size of the menus, the station's windows and the HUD. The world keeps its size.")

	var slider := HSlider.new()
	slider.min_value = Settings.UI_SCALE_MIN
	slider.max_value = Settings.UI_SCALE_MAX
	slider.step = Settings.UI_SCALE_STEP
	slider.value = Settings.ui_scale
	slider.custom_minimum_size = Vector2(SLIDER_WIDTH - 54.0, 0.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	items.add_child(slider)

	var figure := HubStyle.figure(_percent(slider.value), HubStyle.SMALL_SIZE)
	figure.custom_minimum_size = Vector2(48.0, 0.0)
	items.add_child(figure)

	var auto := HubStyle.button("AUTO", HubStyle.COMPACT_BUTTON_SIZE)
	auto.custom_minimum_size = Vector2(46.0, 22.0)
	auto.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	auto.tooltip_text = "The size picked for this screen (%s)" % _percent(Settings.detect_ui_scale())
	items.add_child(auto)

	var drag := { "active": false }
	slider.drag_started.connect(func() -> void: drag.active = true)
	slider.drag_ended.connect(func(_changed: bool) -> void:
		drag.active = false
		Settings.set_setting(&"ui_scale", slider.value)
	)
	slider.value_changed.connect(func(value: float) -> void:
		figure.text = _percent(value)

		if not drag.active:
			Settings.set_setting(&"ui_scale", value)
	)
	auto.pressed.connect(func() -> void:
		slider.set_value_no_signal(Settings.detect_ui_scale())
		figure.text = _percent(slider.value)
		Settings.set_setting(&"ui_scale", slider.value)
	)


func _add_choice_row(list: Container, text: String, tip: String, key: StringName, labels: Array, values: Array, tips: Array = []) -> void:
	var items := _add_row(list, text, tip)
	var group := ButtonGroup.new()
	var current: Variant = Settings.get(key)

	var segments := HBoxContainer.new()
	segments.add_theme_constant_override(&"separation", 4)
	items.add_child(segments)

	for i in labels.size():
		var segment := HubStyle.segment(labels[i], group)
		segment.custom_minimum_size.x = 64.0
		segment.button_pressed = is_equal_approx(float(current), float(values[i])) if current is float else current == values[i]
		segment.tooltip_text = tips[i] if i < tips.size() else ""
		segment.pressed.connect(Settings.set_setting.bind(key, values[i]))
		segments.add_child(segment)


# A line of a settings list: the name (with its tooltip) on the left. Returns the box to add the
# setting's control to.
func _add_row(list: Container, text: String, tip: String) -> HBoxContainer:
	var line := PanelContainer.new()
	line.add_theme_stylebox_override(&"panel", HubStyle.row(6))
	list.add_child(line)

	var items := HBoxContainer.new()
	items.add_theme_constant_override(&"separation", 10)
	items.custom_minimum_size.y = ROW_HEIGHT
	line.add_child(items)

	var name_label := HubStyle.label(text, HubStyle.BODY_SIZE)
	items.add_child(name_label)

	if not tip.is_empty():
		var info := HubStyle.figure("(?)", HubStyle.SMALL_SIZE, HubStyle.DIM)
		info.tooltip_text = tip
		info.mouse_filter = Control.MOUSE_FILTER_PASS
		info.mouse_default_cursor_shape = Control.CURSOR_HELP
		items.add_child(info)

	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	items.add_child(gap)
	return items


func _percent(value: float) -> String:
	return "%d%%" % roundi(value * 100.0)


func _add_back_footer(extra: Array[Control] = []) -> void:
	_content.add_child(HubStyle.rule(HubStyle.RULE))
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 10)
	_content.add_child(footer)

	var back := HubStyle.button("Back", HubStyle.BUTTON_SIZE)
	back.custom_minimum_size = Vector2(90.0, ROW_HEIGHT)
	back.pressed.connect(_show_page.bind(Page.MAIN))
	footer.add_child(back)

	for control in extra:
		footer.add_child(control)


# --- Controls page


func _build_controls() -> void:
	var scroll := HubStyle.scroll(LIST_HEIGHT)
	_content.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 0)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 8)
	list.add_child(head)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)

	for title in ["Key", "Alternate"]:
		var caption := HubStyle.caption(title)
		caption.custom_minimum_size.x = BINDING_WIDTH
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(caption)

	for section in Keybinds.SECTIONS:
		var heading := HubStyle.caption(section.name, HubStyle.LINE)
		heading.custom_minimum_size.y = 30.0
		heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		list.add_child(heading)

		for entry in section.actions:
			if InputMap.has_action(entry[0]):
				_add_binding_row(list, entry[0], entry[1])

	# Keep the list where it was when a row was rebound
	scroll.set_deferred(&"scroll_vertical", roundi(_list_scroll))
	scroll.get_v_scroll_bar().value_changed.connect(func(value: float) -> void: _list_scroll = value)

	var hint := HubStyle.label("Press a key or a mouse button. Esc cancels, Delete clears.", HubStyle.SMALL_SIZE, HubStyle.ACCENT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.visible = not _listening_action.is_empty()

	var reset := HubStyle.danger("Sure? Reset all" if _confirming_reset else "Reset all", HubStyle.BUTTON_SIZE)
	reset.custom_minimum_size.y = ROW_HEIGHT
	reset.visible = _listening_action.is_empty()
	reset.pressed.connect(_on_reset_pressed)

	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.visible = _listening_action.is_empty()
	_add_back_footer([hint, gap, reset])


func _add_binding_row(list: Container, action: StringName, text: String) -> void:
	var line := PanelContainer.new()
	line.add_theme_stylebox_override(&"panel", HubStyle.row(3))
	list.add_child(line)

	var items := HBoxContainer.new()
	items.add_theme_constant_override(&"separation", 8)
	line.add_child(items)

	var name_label := HubStyle.label(text, HubStyle.BODY_SIZE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	items.add_child(name_label)
	var clashes: Array[String] = []

	for slot in Keybinds.SLOTS:
		var event := Keybinds.get_event(action, slot)
		var is_listening := _listening_action == action and _listening_slot == slot
		var button_text := "…" if is_listening else Keybinds.get_event_text(event)
		var binding := HubStyle.button(button_text if not button_text.is_empty() else "—", HubStyle.COMPACT_BUTTON_SIZE)
		binding.custom_minimum_size = Vector2(BINDING_WIDTH, 28.0)
		binding.clip_text = true

		if is_listening:
			binding.add_theme_stylebox_override(&"normal", HubStyle.box(Color(HubStyle.LINE, 0.2), HubStyle.ACCENT, 1, 6))

		for other in Keybinds.get_conflicts(action, event):
			clashes.append("%s is also %s" % [Keybinds.get_event_text(event), Keybinds.get_action_name(other)])

		binding.pressed.connect(_start_listening.bind(action, slot))
		items.add_child(binding)

	if not clashes.is_empty():
		name_label.text += "  (!)"
		name_label.add_theme_color_override(&"font_color", HubStyle.BAD)
		name_label.tooltip_text = "\n".join(clashes)
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS


# Called when a binding button is released, so the click itself isn't taken as the new binding.
func _start_listening(action: StringName, slot: int) -> void:
	_listening_action = action
	_listening_slot = slot
	_confirming_reset = false
	_rebuild()


func _stop_listening(rebuild: bool = true) -> void:
	if _listening_action.is_empty():
		return

	_listening_action = &""

	if rebuild:
		_rebuild()


func _bind(event: InputEvent) -> void:
	var action := _listening_action
	var slot := _listening_slot
	_listening_action = &""

	# Already in the other slot: nothing to change
	if event != null and Keybinds.is_same_input(event, Keybinds.get_event(action, 1 - slot)):
		_rebuild()
		return

	Settings.set_binding(action, slot, event) # Rebuilds the page (keybinds_changed)


func _on_reset_pressed() -> void:
	if _confirming_reset:
		_confirming_reset = false
		Settings.reset_bindings()
	else:
		_confirming_reset = true
		_rebuild()


# --- Helpers


func _get_run_link() -> RunLink:
	var scene := get_tree().current_scene
	return scene.get_node_or_null(^"RunLink") as RunLink if scene != null else null


func _get_place_text() -> String:
	var run_link := _get_run_link()

	if run_link == null:
		return "Union Ring Four"

	return GameState.get_run_place_text()
