
class_name PlayerSettings
extends RefCounted

# Choices the player makes once. Kept apart from the save, so they survive a new game.
const PATH: String = "user://settings.cfg"
const SECTION: String = "warnings"


static func is_ballast_warning_seen() -> bool:
	var config := ConfigFile.new()
	config.load(PATH)
	return config.get_value(SECTION, "ballast_warning_seen", false)


static func mark_ballast_warning_seen() -> void:
	var config := ConfigFile.new()
	config.load(PATH)
	config.set_value(SECTION, "ballast_warning_seen", true)
	config.save(PATH)
