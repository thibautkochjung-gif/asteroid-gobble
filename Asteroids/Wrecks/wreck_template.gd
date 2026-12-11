class_name WreckTemplate
extends Resource

# A hull as a wreck: its paint, texel by texel, and which part each texel belongs to.
# Baked from the real hull scene by _tools/wreck_bake.tscn, one file per hull in Templates/.
# Bake again after changing a hull's art or layout: wrecks don't read the hull scenes at runtime.
# Texels are the hull art's 2 px texels, in the ship's own space: texel (0, 0) starts at the ship's
# origin. A wreck cell is 2×2 texels (Asteroid.cell_size = 4 px), so cell = floor(texel / 2).

enum PartKind { ROOM, COCKPIT, THRUSTER, MOUNT }

const FOLDER: String = "res://Asteroids/Wrecks/Templates"

@export var hull_id: StringName = &""
@export var size_class: int = 0 # 0 small, 1 medium, 2 large: the hull's mothership berth class (HullArt.berth_class)
@export var origin: Vector2i = Vector2i.ZERO # Texel of the images' top-left pixel, in the ship's texel coordinates
@export var art: Image # RGBA, one pixel per texel. Alpha 0: no hull
@export var part_map: Image # R8, one pixel per texel: part index + 1. 0: plain frame
@export var part_kinds: PackedInt32Array = PackedInt32Array() # PartKind, by part index
@export var part_names: PackedStringArray = PackedStringArray()


static func get_path_for(id: StringName) -> String:
	return "%s/%s.res" % [FOLDER, id]


static func load_for(id: StringName) -> WreckTemplate:
	var path := get_path_for(id)

	if not ResourceLoader.exists(path):
		return null

	return load(path) as WreckTemplate


func get_part_count() -> int:
	return part_kinds.size()


# Colour of a texel, in the ship's texel coordinates. Transparent outside the hull.
func get_texel(texel: Vector2i) -> Color:
	var pixel := texel - origin

	if pixel.x < 0 or pixel.y < 0 or pixel.x >= art.get_width() or pixel.y >= art.get_height():
		return Color(0.0, 0.0, 0.0, 0.0)

	return art.get_pixelv(pixel)


# Part index of a texel, -1 for plain frame or outside the hull.
func get_texel_part(texel: Vector2i) -> int:
	var pixel := texel - origin

	if pixel.x < 0 or pixel.y < 0 or pixel.x >= part_map.get_width() or pixel.y >= part_map.get_height():
		return -1

	return roundi(part_map.get_pixelv(pixel).r * 255.0) - 1
