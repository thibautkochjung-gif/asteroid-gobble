class_name HullDefinition
extends Resource

# A hull the shipyard sells (or the one the player starts with). The scene must follow the hull
# layout described in ShipLoadout.
# The scene is stored as a path and loaded on demand: economy.tres is preloaded by GameState at
# startup, and a PackedScene here would drag every hull and its scripts into that preload.

@export var id: StringName = &"bucket"
@export var display_name: String = "The Bucket"
@export var brand: StringName = &"garrow" # Picks the ship menu's look (MenuSkin.for_brand)
@export_multiline var description: String = ""
@export_file("*.tscn") var scene_path: String = ""
@export var price: int = 8000
@export var integrated_computer: bool = false # The computer comes with the hull: the mechanic can't swap it
@export var iff_pickup: bool = false # Old fleet IFF codes: the pickup heads for the ship (MothershipDispatch.intercept), at half the fee


func get_scene() -> PackedScene:
	return load(scene_path)
