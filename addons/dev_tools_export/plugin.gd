@tool
extends EditorPlugin

# Developer conveniences for the editor:
# - Keeps the developer tools (res://_dev/) out of release exports. Debug exports keep them.
#   The game also checks OS.is_debug_build() before loading them: this plugin makes sure the
#   files aren't even in the release package.
# - The FULL / DEMO button in the editor's top bar: which edition the game runs as when played
#   from the editor (Edition.EDITOR_SETTING). Exports ignore it: their "demo" feature decides.

const DEV_FOLDER: String = "res://_dev/"
const EDITION_SETTING: String = "asteroid_gobble/edition/demo_in_editor" # Same as Edition.EDITOR_SETTING
const FULL_COLOR := Color(0.55, 0.85, 0.6)
const DEMO_COLOR := Color(1.0, 0.72, 0.3)

var _export_plugin := DevToolsExport.new()
var _edition_button: Button


func _enter_tree() -> void:
	add_export_plugin(_export_plugin)

	if not ProjectSettings.has_setting(EDITION_SETTING):
		ProjectSettings.set_setting(EDITION_SETTING, false)

	ProjectSettings.set_initial_value(EDITION_SETTING, false)
	ProjectSettings.add_property_info({ "name": EDITION_SETTING, "type": TYPE_BOOL })

	_edition_button = Button.new()
	_edition_button.flat = true
	_edition_button.focus_mode = Control.FOCUS_NONE
	_edition_button.tooltip_text = "Edition the game runs as when played from the editor. Click to switch.\nExports ignore this: the export preset's \"demo\" feature makes a demo."
	_edition_button.pressed.connect(_on_edition_pressed)
	add_control_to_container(CONTAINER_TOOLBAR, _edition_button)
	ProjectSettings.settings_changed.connect(_refresh_edition_button)
	_refresh_edition_button()


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)

	if ProjectSettings.settings_changed.is_connected(_refresh_edition_button):
		ProjectSettings.settings_changed.disconnect(_refresh_edition_button)

	if _edition_button != null:
		remove_control_from_container(CONTAINER_TOOLBAR, _edition_button)
		_edition_button.queue_free()
		_edition_button = null


func _on_edition_pressed() -> void:
	ProjectSettings.set_setting(EDITION_SETTING, not _is_demo())
	ProjectSettings.save()
	_refresh_edition_button()


func _refresh_edition_button() -> void:
	if _edition_button == null:
		return

	var demo := _is_demo()
	_edition_button.text = "DEMO" if demo else "FULL"
	_edition_button.add_theme_color_override(&"font_color", DEMO_COLOR if demo else FULL_COLOR)


func _is_demo() -> bool:
	return ProjectSettings.get_setting(EDITION_SETTING, false)


class DevToolsExport:
	extends EditorExportPlugin

	var _is_debug: bool = false


	func _get_name() -> String:
		return "DevToolsExport"


	func _export_begin(_features: PackedStringArray, is_debug: bool, _path: String, _flags: int) -> void:
		_is_debug = is_debug


	func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
		if not _is_debug and path.begins_with(DEV_FOLDER):
			skip()
