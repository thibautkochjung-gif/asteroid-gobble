@tool
extends EditorPlugin

# Keeps the developer tools (res://_dev/) out of release exports. Debug exports keep them.
# The game also checks OS.is_debug_build() before loading them: this plugin makes sure the files
# aren't even in the release package.

const DEV_FOLDER: String = "res://_dev/"

var _export_plugin := DevToolsExport.new()


func _enter_tree() -> void:
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)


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
