extends Node

# The player's settings: sound, display, accessibility and key bindings (Keybinds). Saved in the
# same file as PlayerSettings (user://settings.cfg), apart from the save game, so a new game keeps them.
# The pause menu changes them with set_setting() and set_binding(). Each change is saved at once.
# UI size (ui_scale) is the root window's content_scale_factor: the field's HUD and prompts grow
# with it on their own. Everything that fits itself to the screen (the station's stage, the pause
# menu, the main menu) multiplies its own scale by it, and ShipCamera divides its zoom by it so the
# world keeps its size. On the first launch it's picked from the screen (detect_ui_scale()) and the
# window opens maximized, at the screen's resolution.
# Gameplay reads them where they apply: the camera (screen_shake, camera_lean), SpeedFx
# (speed_effects, reduce_flashing), the cockpit (screen_shake, reduce_flashing), the fuel alert
# (reduce_flashing) and the trajectory computer (get_base_time_scale()).
# The colour filter is drawn here, on a layer above everything, the menus included.
# Game speed only applies in the field: the station always runs at normal speed.
# Autoload: Settings. Keep it before PauseMenu in the autoload list.

signal changed(key: StringName)
signal keybinds_changed

enum WindowMode { WINDOWED, FULLSCREEN, EXCLUSIVE }
enum ColorFilter { OFF, PROTANOPIA, DEUTERANOPIA, TRITANOPIA }

const PATH: String = PlayerSettings.PATH
const KEYBINDS_SECTION: String = "keybinds"
const FILTER_LAYER: int = 128 # Above every other layer
const COLOR_FILTER_SHADER: Shader = preload("res://UI/Pause/color_filter.gdshader")
const SILENT: float = 0.001 # Linear volume at or below which a bus is muted
const UI_SCALE_MIN: float = 0.75
const UI_SCALE_MAX: float = 1.5
const UI_SCALE_STEP: float = 0.05
# Auto UI size: screens shorter than this (inches, as Windows reports them, its display scaling
# included) get a bigger UI, up to AUTO_UI_SCALE_MAX. A desktop monitor stays at 100%.
const AUTO_UI_REFERENCE_HEIGHT: float = 9.0
const AUTO_UI_SCALE_MAX: float = 1.3

# Each saved setting: [file section, default].
const DEFAULTS := {
	&"master_volume": ["audio", 1.0],
	&"music_volume": ["audio", 0.8],
	&"sfx_volume": ["audio", 0.8],
	&"window_mode": ["display", WindowMode.WINDOWED],
	&"vsync": ["display", true],
	&"ui_scale": ["display", 1.0],
	&"screen_shake": ["accessibility", 1.0],
	&"speed_effects": ["accessibility", 1.0],
	&"camera_lean": ["accessibility", true],
	&"reduce_flashing": ["accessibility", false],
	&"color_filter": ["accessibility", ColorFilter.OFF],
	&"game_speed": ["accessibility", 1.0],
	&"tips": ["accessibility", true],
}
const BUSES := { &"master_volume": &"Master", &"music_volume": &"Music", &"sfx_volume": &"SFX" }

var master_volume: float = 1.0 # 0-1, linear
var music_volume: float = 0.8
var sfx_volume: float = 0.8
var window_mode: WindowMode = WindowMode.WINDOWED
var vsync: bool = true
var ui_scale: float = 1.0 # Size of the menus and HUD. 1 = as designed
var screen_shake: float = 1.0 # 0-1. Scales camera and cockpit shake
var speed_effects: float = 1.0 # 0-1. Scales SpeedFx's look (not its overspeed alert)
var camera_lean: bool = true # The view leans toward the mouse
var reduce_flashing: bool = false # No fast flicker or blinking alerts
var color_filter: ColorFilter = ColorFilter.OFF
var game_speed: float = 1.0 # Engine.time_scale in the field
var tips: bool = true # One-off tips in the field and first-visit cards at the station (FieldTips, HubGuide)

var _filter: ColorRect
var _fonts: Array[Font] = [] # Tuned by UiFonts. Held so the tuned resources stay loaded
var _filter_material := ShaderMaterial.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fonts = UiFonts.tune()
	Keybinds.capture_defaults()
	_build_filter()
	var saved := _load()

	if not saved.has(&"ui_scale"):
		ui_scale = detect_ui_scale()

	for key in DEFAULTS:
		# V-Sync is left as the engine set it unless the player chose otherwise
		if key == &"vsync" and not saved.has(key):
			continue

		_apply(key)

	# First launch: the UI size picked for this screen is kept from now on
	if not saved.has(&"ui_scale"):
		save()

	get_tree().scene_changed.connect(_apply_time_scale)


func set_setting(key: StringName, value: Variant) -> void:
	assert(DEFAULTS.has(key), "Settings: unknown setting %s" % key)
	set(key, value)
	_apply(key)
	save()
	changed.emit(key)


func set_binding(action: StringName, slot: int, event: InputEvent) -> void:
	Keybinds.set_event(action, slot, event)
	save()
	keybinds_changed.emit()


func reset_bindings() -> void:
	Keybinds.reset_all()
	save()
	keybinds_changed.emit()


# The time scale the game runs at when nothing slows it down. The trajectory computer slows
# relative to this and comes back to it.
func get_base_time_scale() -> float:
	return game_speed if is_in_field() else 1.0


# The UI size that suits the main screen: 100% on a desktop monitor, up to AUTO_UI_SCALE_MAX on a
# small one (laptop, handheld). The window already fills the screen, at any resolution (the
# "canvas_items" stretch), so only the screen's physical height matters here.
func detect_ui_scale() -> float:
	var screen := DisplayServer.window_get_current_screen()
	var dpi := DisplayServer.screen_get_dpi(screen)
	var height_px := DisplayServer.screen_get_size(screen).y

	if dpi <= 0 or height_px <= 0:
		return 1.0

	var height_inches := float(height_px) / dpi
	var wanted := AUTO_UI_REFERENCE_HEIGHT / height_inches
	return snappedf(clampf(wanted, 1.0, AUTO_UI_SCALE_MAX), UI_SCALE_STEP)


func is_in_field() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.has_node(^"RunLink")


func save() -> void:
	var config := ConfigFile.new()
	config.load(PATH) # Keeps PlayerSettings' sections

	for key in DEFAULTS:
		config.set_value(DEFAULTS[key][0], key, get(key))

	if config.has_section(KEYBINDS_SECTION):
		config.erase_section(KEYBINDS_SECTION)

	var overrides := Keybinds.get_overrides()

	for action in overrides:
		config.set_value(KEYBINDS_SECTION, action, overrides[action])

	config.save(PATH)


# Returns the keys found in the file.
func _load() -> Array[StringName]:
	var found: Array[StringName] = []
	var config := ConfigFile.new()

	if config.load(PATH) != OK:
		return found

	for key in DEFAULTS:
		var section: String = DEFAULTS[key][0]

		if config.has_section_key(section, key):
			set(key, config.get_value(section, key))
			found.append(key)

	if config.has_section(KEYBINDS_SECTION):
		var overrides := {}

		for action in config.get_section_keys(KEYBINDS_SECTION):
			overrides[action] = config.get_value(KEYBINDS_SECTION, action)

		Keybinds.apply_overrides(overrides)

	return found


func _apply(key: StringName) -> void:
	match key:
		&"master_volume", &"music_volume", &"sfx_volume":
			_apply_volume(BUSES[key], get(key))
		&"window_mode":
			_apply_window_mode()
		&"ui_scale":
			ui_scale = clampf(ui_scale, UI_SCALE_MIN, UI_SCALE_MAX)
			get_tree().root.content_scale_factor = ui_scale
		&"vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
		&"color_filter":
			_filter.visible = color_filter != ColorFilter.OFF
			_filter_material.set_shader_parameter(&"mode", color_filter)
		&"game_speed":
			_apply_time_scale()


func _apply_volume(bus_name: StringName, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)

	if index < 0:
		return

	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, SILENT)))
	AudioServer.set_bus_mute(index, volume <= SILENT)


# Windowed opens maximized: the window fills the screen at its resolution, and the player can still
# make it smaller. A game run inside the editor's Game tab keeps the editor's size.
func _apply_window_mode() -> void:
	if Engine.is_embedded_in_editor():
		return

	match window_mode:
		WindowMode.WINDOWED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		WindowMode.FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		WindowMode.EXCLUSIVE:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)


func _apply_time_scale() -> void:
	Engine.time_scale = get_base_time_scale()


func _build_filter() -> void:
	var layer := CanvasLayer.new()
	layer.layer = FILTER_LAYER
	add_child(layer)

	var copy := BackBufferCopy.new() # The screen as drawn so far, the pause menu included
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	layer.add_child(copy)

	_filter_material.shader = COLOR_FILTER_SHADER
	_filter = ColorRect.new()
	_filter.material = _filter_material
	_filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_filter.visible = false
	layer.add_child(_filter)
