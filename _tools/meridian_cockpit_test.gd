extends Node

# Dev tool: flies a Meridian hull in the field with the Meridian cockpit, without going through the
# hub (a plain test run, F6, always has the Bucket and Garrow's cockpit). Changes nothing in the save.
# Run this scene on its own ("Run Specific Scene"). Pick the hull in the inspector.

@export_file("*.tscn") var hull_path: String = "res://Ship/Hulls/meridian.tscn"


func _ready() -> void:
	var field: Node = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(field, load(hull_path))
	Cockpit.swap_in(field, &"meridian")
	add_child(field)
