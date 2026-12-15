class_name MainMenu
extends Control

# The title screen, and the game's first scene. Union Ring Four turns on the right (the hub scene
# in backdrop mode), the menu sits on the left in the station's look (HubStyle), and the station's
# music plays (Music reads this scene as the hub).
# Continue loads the berth saved last (GameState.get_latest_berth) and has the focus, so Enter
# starts it. New game and Load game open the berths (BerthScreen), Credits its own window
# (CreditsScreen). Settings opens the pause menu's settings pages (PauseMenu.open_from_title).
# Send feedback opens the feedback form (Feedback), as F2 does.
# Escape closes an open window.
# Laid out on the station's 1280x720 stage, scaled like the hub (HubStyle.get_stage_scale) and
# pinned to the window's left edge. Windows are centred and shrunk to fit (UiFit).

const STATION_SCENE: PackedScene = preload("res://Hub/hub.tscn")
const DISCORD_URL: String = "" # TODO: the server's invite link. Empty: the button is greyed out
const STATION_CENTER_X: float = 0.63 # Share of the window's width
const STATION_ZOOM: float = 0.92
const MENU_LEFT: float = 72.0 # px of stage
const MENU_WIDTH: float = 300.0
const BUTTON_HEIGHT: float = 32.0
const TITLE_SIZE: int = 50
const SHADE_COLOR := Color(0.008, 0.014, 0.012, 0.88)

var _stage: Control
var _column: VBoxContainer
var _version: Label
var _windows: Control # The scrim and the open window, over everything
var _window: Control


func _ready() -> void:
	theme = HubStyle.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var station: Control = STATION_SCENE.instantiate()
	station.is_backdrop = true
	station.backdrop_center_x = STATION_CENTER_X
	station.backdrop_zoom = STATION_ZOOM
	add_child(station)

	_add_shade()

	_stage = Control.new()
	_stage.size = HubStyle.STAGE_SIZE
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	_column = VBoxContainer.new()
	_column.custom_minimum_size.x = MENU_WIDTH
	_column.add_theme_constant_override(&"separation", 6)
	_stage.add_child(_column)
	_column.minimum_size_changed.connect(_place_column)

	_version = HubStyle.caption(_get_version_text())
	add_child(_version)

	_windows = Control.new()
	_windows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_windows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_windows)

	_build_column()
	_fit()
	get_viewport().size_changed.connect(_fit)
	Settings.changed.connect(_on_setting_changed)
	Feedback.form_closed.connect(_build_column) # Takes the focus back


func _unhandled_input(event: InputEvent) -> void:
	if _window != null and event.is_action_pressed(&"ui_cancel"):
		_close_window()
		get_viewport().set_input_as_handled()


# --- Layout


func _fit() -> void:
	var view := get_viewport_rect().size
	var stage_scale := HubStyle.get_stage_scale(view)
	_stage.scale = Vector2(stage_scale, stage_scale)
	_stage.position = Vector2(0.0, (view.y - HubStyle.STAGE_SIZE.y * stage_scale) * 0.5)
	_place_column()

	_version.scale = Vector2(stage_scale, stage_scale)
	_version.reset_size()
	_version.position = view - (_version.size + Vector2(20.0, 14.0)) * stage_scale

	if _window != null:
		_fit_window()


func _on_setting_changed(key: StringName) -> void:
	if key == &"ui_scale":
		_fit()


# At the UI size (Settings.ui_scale), shrunk if it would leave the stage.
func _place_column() -> void:
	_column.reset_size()
	var shown := UiFit.shrink_to_fit(_column, HubStyle.STAGE_SIZE, Settings.ui_scale)
	_column.position = Vector2(MENU_LEFT, (HubStyle.STAGE_SIZE.y - shown.y) * 0.5)


# The left of the screen darkens, so the menu reads over the station.
func _add_shade() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, SHADE_COLOR)
	gradient.set_color(1, Color(SHADE_COLOR, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0.35, 0.0)
	texture.fill_to = Vector2(1.0, 0.0)

	var shade := TextureRect.new()
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.anchor_right = 0.5
	shade.anchor_bottom = 1.0
	add_child(shade)


func _get_version_text() -> String:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	return "V%s · PROTOTYPE" % version if not version.is_empty() else "PROTOTYPE"


# --- The menu


func _build_column() -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()

	_column.add_child(_title_line("ASTEROID", HubStyle.TEXT))
	_column.add_child(_title_line("GOBBLE", HubStyle.LINE))
	_column.add_child(_gap(14.0))

	var latest: int = GameState.get_latest_berth()
	var has_saves := false

	for i in GameState.BERTH_COUNT:
		if GameState.has_berth_save(i):
			has_saves = true

	var first: Button

	if latest >= 0:
		first = _add_continue_card(latest)
		_column.add_child(_gap(2.0))

	var new_game := _menu_button(HubStyle.button("New game"))
	new_game.pressed.connect(_open_berths.bind(BerthScreen.Mode.NEW))
	_column.add_child(new_game)

	var load_game := _menu_button(HubStyle.button("Load game"))
	load_game.disabled = not has_saves
	load_game.pressed.connect(_open_berths.bind(BerthScreen.Mode.LOAD))
	_column.add_child(load_game)

	var settings := _menu_button(HubStyle.button("Settings"))
	settings.pressed.connect(PauseMenu.open_from_title)
	_column.add_child(settings)

	var credits := _menu_button(HubStyle.button("Credits"))
	credits.pressed.connect(_open_credits)
	_column.add_child(credits)

	var feedback := _menu_button(HubStyle.button("Send feedback"))
	feedback.pressed.connect(Feedback.open_form)
	_column.add_child(feedback)

	_column.add_child(_gap(8.0))

	var discord := _menu_button(HubStyle.button("Join the Discord"))
	discord.disabled = DISCORD_URL.is_empty()
	discord.tooltip_text = "Opens the invite in your browser" if not DISCORD_URL.is_empty() else "No invite link yet"
	discord.pressed.connect(OS.shell_open.bind(DISCORD_URL))
	_column.add_child(discord)

	var quit := _menu_button(HubStyle.danger("Quit"))
	quit.pressed.connect(get_tree().quit)
	_column.add_child(quit)

	if first == null:
		first = new_game

	if _window == null: # Under a window, the window keeps the focus
		first.grab_focus.call_deferred()


# The last save: its name, its ship and where it stands. Returns the Continue button.
func _add_continue_card(index: int) -> Button:
	var info: Dictionary = GameState.get_berth_info(index)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.PANEL_BG, HubStyle.FRAME, 1, 10))
	_column.add_child(card)

	var lines := VBoxContainer.new()
	lines.add_theme_constant_override(&"separation", 4)
	card.add_child(lines)

	var button := HubStyle.primary("Continue")
	button.pressed.connect(_continue.bind(index))
	lines.add_child(button)

	var hull := GameState.ECONOMY.get_hull((info.ship as ShipLoadout).hull_id)
	lines.add_child(HubStyle.strong(info.name, HubStyle.BODY_SIZE))
	var details := "%s · %s · run %d" % [hull.display_name, HubStyle.format_credits(info.credits), info.run_count]
	lines.add_child(HubStyle.label(details, HubStyle.SMALL_SIZE, HubStyle.MUTED))
	lines.add_child(HubStyle.caption("Berth %d · %s" % [index + 1, BerthScreen.format_saved_at(info.saved_at)]))
	return button


func _title_line(text: String, color: Color) -> Label:
	var result := HubStyle.strong(text, TITLE_SIZE, color)
	result.add_theme_color_override(&"font_shadow_color", Color.BLACK)
	result.add_theme_constant_override(&"shadow_offset_x", 4)
	result.add_theme_constant_override(&"shadow_offset_y", 4)
	result.add_theme_constant_override(&"line_spacing", -10)
	return result


func _menu_button(button: Button) -> Button:
	button.custom_minimum_size = Vector2(MENU_WIDTH, BUTTON_HEIGHT)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return button


func _gap(height: float) -> Control:
	var result := Control.new()
	result.custom_minimum_size.y = height
	return result


# --- Actions


func _continue(index: int) -> void:
	if GameState.load_berth(index):
		get_tree().change_scene_to_file(GameState.HUB_SCENE)
	else:
		_build_column() # The save broke since the menu was built: it's no longer offered


func _open_berths(mode: BerthScreen.Mode) -> void:
	var screen := BerthScreen.new(mode)
	screen.started.connect(func() -> void: get_tree().change_scene_to_file(GameState.HUB_SCENE))
	screen.berths_changed.connect(_build_column)
	_show_window(screen)


func _open_credits() -> void:
	_show_window(CreditsScreen.new())


# --- Windows


func _show_window(window: HubFrame) -> void:
	_close_window()

	var scrim := ColorRect.new()
	scrim.color = Color(0.0, 0.0, 0.0, 0.55)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.gui_input.connect(_on_scrim_input)
	_windows.add_child(scrim)

	_window = window
	window.close_requested.connect(_close_window)
	window.minimum_size_changed.connect(_fit_window.call_deferred)
	_windows.add_child(window)
	_fit_window.call_deferred()


func _close_window() -> void:
	for child in _windows.get_children():
		_windows.remove_child(child)
		child.queue_free()

	_window = null
	_build_column() # Takes the focus back


func _on_scrim_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton

	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		_close_window()


func _fit_window() -> void:
	if _window == null:
		return

	var view := get_viewport_rect().size
	_window.reset_size()
	var shown := UiFit.shrink_to_fit(_window, view, HubStyle.get_stage_scale(view) * Settings.ui_scale)
	_window.position = ((view - shown) * 0.5).round()
