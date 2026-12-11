class_name Edition
extends RefCounted

# Which edition of the game is running: the full game, or the demo. One project builds both.
# - Exported builds: the export preset's custom feature "demo" makes a demo. Without it, full game.
# - Runs from the editor: the project setting EDITOR_SETTING picks (Project Settings, or the
#   FULL / DEMO button in the editor's top bar, added by the Dev tools plugin).
# Everything the demo leaves out is gated here: callers ask Edition, never the config.

enum Feature { WRECKS, GAS, FACTORIES, ENCOUNTERS }

const DEMO_FEATURE: String = "demo"
const EDITOR_SETTING: String = "asteroid_gobble/edition/demo_in_editor"
const DEMO_CONFIG_PATH: String = "res://Edition/demo_edition.tres"

static var _resolved: bool = false
static var _config: EditionConfig # Null = full game


static func is_demo() -> bool:
	_resolve()
	return _config != null


static func get_edition_name() -> String:
	return "demo" if is_demo() else "full"


# The hulls this edition holds, in the economy's order: what the shipyard sells and wrecks are
# made of. EconomyConfig.get_hull() still finds any hull, so nothing breaks on an unknown id.
static func get_hulls(economy: EconomyConfig) -> Array[HullDefinition]:
	if not is_demo():
		return economy.hulls

	var kept: Array[HullDefinition] = []

	for hull in economy.hulls:
		if _config.hulls.has(hull.id):
			kept.append(hull)

	return kept


static func allows_hull(id: StringName) -> bool:
	return not is_demo() or _config.hulls.has(id)


static func allows_module(kind: ModuleCatalog.Kind, type: int) -> bool:
	if not is_demo():
		return true

	match kind:
		ModuleCatalog.Kind.ROOM:
			return _config.rooms.has(type)
		ModuleCatalog.Kind.HARDPOINT:
			return _config.hardpoints.has(type)
		ModuleCatalog.Kind.SOFT_POINT:
			return _config.soft_points.has(type)
		ModuleCatalog.Kind.COMPUTER:
			return _config.computers.has(type)
		ModuleCatalog.Kind.GRINDER:
			return _config.grinders.has(type)
		ModuleCatalog.Kind.MAIN_THRUSTER, ModuleCatalog.Kind.RCS_THRUSTER:
			return _config.thrusters.has(type)

	return true


static func has_feature(feature: Feature) -> bool:
	if not is_demo():
		return true

	match feature:
		Feature.WRECKS:
			return _config.wrecks
		Feature.GAS:
			return _config.gas
		Feature.FACTORIES:
			return _config.factories
		Feature.ENCOUNTERS:
			return _config.encounters

	return true


# The deepest drop point (km): the belt's far edge, or less in the demo.
static func get_max_depth_km(belt: BeltSettings) -> float:
	if not is_demo():
		return belt.depth_km

	return minf(belt.depth_km, _config.max_depth_km)


# Whether the exchange lists this material. Gas, factory goods and salvage go with their systems.
static func is_traded(material_id: int) -> bool:
	if CellMaterials.is_gas(material_id):
		return has_feature(Feature.GAS)

	if CellMaterials.is_product(material_id):
		return has_feature(Feature.FACTORIES)

	if CellMaterials.is_salvage(material_id):
		return has_feature(Feature.WRECKS)

	return true


# A small label in the top right corner, over everything. Nothing in the full game.
static func add_watermark(root: Node) -> void:
	if not is_demo() or _config.watermark.is_empty():
		return

	var layer := CanvasLayer.new()
	layer.name = "EditionWatermark"
	layer.layer = 128
	var label := Label.new()
	label.text = _config.watermark
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.modulate = Color(1.0, 1.0, 1.0, 0.45)
	label.add_theme_font_size_override(&"font_size", 13)
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	label.offset_left = -80.0
	label.offset_top = 4.0
	label.offset_right = -8.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	layer.add_child(label)
	root.add_child.call_deferred(layer)


static func _resolve() -> void:
	if _resolved:
		return

	_resolved = true
	var demo := false

	if OS.has_feature(DEMO_FEATURE):
		demo = true
	elif OS.has_feature("editor"):
		demo = ProjectSettings.get_setting(EDITOR_SETTING, false)

	if not demo:
		return

	_config = load(DEMO_CONFIG_PATH) as EditionConfig

	if _config == null:
		push_error("Edition: can't load %s, running the full game" % DEMO_CONFIG_PATH)
