extends Node

# Dev tool: loads every script in the project fresh and lists the ones that fail to parse, then quits.
# Output in the console and in parse_check.log.


func _ready() -> void:
	var failed := PackedStringArray()
	var count := 0

	for path in _find_scripts("res://"):
		count += 1
		var script := load(path) as GDScript

		if script == null or not script.can_instantiate():
			failed.append(path)

	var report := "%d scripts, %d failed: %s" % [count, failed.size(), ", ".join(failed)]
	print(report)
	var file := FileAccess.open("res://_tools/parse_check.log", FileAccess.WRITE)
	file.store_string(report + "\n")
	get_tree().quit()


func _find_scripts(folder: String) -> PackedStringArray:
	var found := PackedStringArray()

	for sub in DirAccess.get_directories_at(folder):
		if sub.begins_with(".") or sub == "addons":
			continue

		found.append_array(_find_scripts(folder.path_join(sub)))

	for file_name in DirAccess.get_files_at(folder):
		if file_name.ends_with(".gd"):
			found.append(folder.path_join(file_name))

	return found
