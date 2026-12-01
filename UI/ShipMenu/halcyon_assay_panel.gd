class_name HalcyonAssayPanel
extends MenuCard

# The ship menu's assay column on Halcyon hulls (HalcyonSkin.make_side_panel): what the built-in
# precision scanner reads in the rocks within reach, cell by cell, and where the richest one is.
# Stays on the right of every tab. Rebuilt each time the menu opens (refresh).

const WIDTH: float = 230.0
const MATERIALS: Array[int] = [
	CellMaterials.Id.PLATINUM,
	CellMaterials.Id.GOLD,
	CellMaterials.Id.COBALT,
	CellMaterials.Id.IRON,
	CellMaterials.Id.WATER_ICE,
	CellMaterials.Id.RUBY,
	CellMaterials.Id.TANZANITE,
]


func _init() -> void:
	super()
	custom_minimum_size.x = WIDTH
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN


func refresh(menu: ShipMenu) -> void:
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()

	var style := MenuSkin.get_current()
	var tip := "What the built-in precision scanner reads in the rocks around the ship, cell by cell."
	body.add_child(style.make_heading_row("Assay", tip))

	var cockpit := menu.cockpit as HalcyonCockpit

	if cockpit == null:
		body.add_child(style.make_label("No precision scanner", &"MenuSmall"))
		return

	var assay := cockpit.get_assay()
	var totals: Dictionary = assay["totals"]
	body.add_child(style.make_label("Cells in %d rocks within %.1f km" % [assay["rocks"], assay["range_km"]], &"MenuSmall"))

	for id in MATERIALS:
		var material := CellMaterials.get_material(id)
		var count: int = totals.get(id, 0)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(style.make_swatch(material.color))
		row.add_child(style.make_label(material.display_name, &"", style.text if count > 0 else style.dim))
		row.add_child(style.make_spacer())
		row.add_child(style.make_label(str(count) if count > 0 else "—", &"MenuValue", style.accent if count > 0 else style.dim))
		body.add_child(row)

	body.add_child(HSeparator.new())

	if not assay.has("best_type"):
		body.add_child(style.make_label("Nothing worth cutting in reach", &"MenuSmall"))
		return

	body.add_child(style.make_heading("Richest rock"))
	var best_name := CellMaterials.get_material(assay["best_type"]).display_name
	body.add_child(style.make_label("%s · %d m · %03d°" % [best_name, roundi(assay["best_distance"]), roundi(assay["best_bearing"])], &"MenuValue"))
	body.add_child(style.make_label("about %s" % MenuSkin.format_credits(roundi(assay["best_value"])), &"MenuSmall"))
