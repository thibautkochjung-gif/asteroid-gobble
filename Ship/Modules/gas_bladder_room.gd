class_name GasBladderRoom
extends Room

# Stores gas: what the gas straws and siphons drain from pockets, and what the hold pumps in
# (HangarGas). Up to a capacity that comes from the room's size.
# One gas per bladder. A second kind pumped in spoils the whole load into low-grade mixed gas
# (CellMaterials.Id.MIXED_GAS). ShipRooms.store_gas only lets that happen when no other bladder can
# take the gas. With a fractionating column aboard (ShipRooms.separates_gases), any mix is fine.
# Sold at the hub with the rest of the cargo (ShipRooms.get_ore_aboard). Gas weighs next to
# nothing: it doesn't count in the ship's mass.
# Drawn as rubber bladders strapped side by side, slack when empty, swelling as they fill, tinted
# with what they hold.

const ELLIPSE_POINTS: int = 20

@export var capacity_per_texel: float = 0.12 # The Bucket's middle slot (32x30 texels) holds about 115 units
@export var bag_width_texels: int = 12 # Rough width of one bladder: sets how many fit side by side

@export_group("Visuals")
@export var empty_color: Color = Color(0.25, 0.24, 0.27)
@export var bag_outline_color: Color = Color(0.08, 0.075, 0.09)
@export var strap_color: Color = Color(0.55, 0.42, 0.18)
@export var valve_color: Color = Color(0.62, 0.6, 0.56)

var capacity: float = 0.0 # Set from the size in _ready
var contents: Dictionary[int, float] = {} # CellMaterials.Id of a gas -> units


func _ready() -> void:
	super()
	capacity = get_area_texels() * capacity_per_texel


func get_units() -> float:
	var total := 0.0

	for id in contents:
		total += contents[id]

	return total


func get_free_units() -> float:
	return maxf(capacity - get_units(), 0.0)


func is_empty() -> bool:
	return get_units() <= 0.0


# Holds this gas and nothing else.
func holds_only(id: int) -> bool:
	return contents.size() == 1 and contents.has(id) and contents[id] > 0.0


func is_mixed() -> bool:
	return holds_only(CellMaterials.Id.MIXED_GAS)


# What the load would sell for at base price. ShipRooms spoils the cheapest load first.
func get_load_value() -> float:
	var total := 0.0

	for id in contents:
		total += contents[id] * CellMaterials.get_material(id).value

	return total


# Returns the units that found room. separate: a fractionating column keeps the gases apart, so
# nothing gets mixed.
func store_gas(id: int, units: float, separate: bool = false) -> float:
	var taken := minf(units, get_free_units())

	if taken <= 0.0:
		return 0.0

	if not separate and not is_empty() and not holds_only(id):
		_spoil()
		id = CellMaterials.Id.MIXED_GAS

	contents[id] = contents.get(id, 0.0) + taken
	contents_changed.emit()
	return taken


# The whole load turns to mixed gas.
func _spoil() -> void:
	if is_mixed():
		return

	var total := get_units()
	contents.clear()
	contents[CellMaterials.Id.MIXED_GAS] = total
	message.emit("gases mixed in a bladder: low grade")


# What sells at the hub: gas id -> units.
func get_ore_value() -> Dictionary[int, float]:
	return contents.duplicate()


func get_fill_ratio() -> float:
	return get_units() / capacity if capacity > 0.0 else 0.0


func get_status_text() -> String:
	return "%d / %d %s" % [floori(get_units()), roundi(capacity), _get_load_name().to_lower()]


func get_terminal_line() -> String:
	return "GAS %d/%d" % [floori(get_units()), roundi(capacity)]


# "Helium-3", "Mixed gas", or "gas" when empty or holding several (with a fractionating column).
func _get_load_name() -> String:
	if contents.size() == 1:
		return CellMaterials.get_material(contents.keys()[0]).display_name

	return "gas"


# Dumps the whole load overboard (the hold tab's VENT): it blows out of the hull on the room's side
# over a few seconds (GasField.vent_from_ship), as a cloud like any other. Toxic gas vented next
# to the hull eats at it like any toxic cloud, so the player had better fly clear.
# Returns the units vented.
func vent_out() -> float:
	var total := get_units()
	var ship := ship_rooms.ship if ship_rooms != null else null

	if total <= 0.0 or ship == null:
		return 0.0

	var center := to_global(get_inner_rect().get_center())
	var outward := center - ship.global_position

	if outward.length() < TEXEL * 4.0:
		outward = -ship.global_transform.x # A room at the ship's centre vents astern

	var field := GasField.get_for(self)

	for id in contents:
		field.vent_from_ship(ship, center, outward.normalized(), id, contents[id])

	contents.clear()
	contents_changed.emit()
	message.emit("bladder vented: %d u overboard" % floori(total))
	return total


func clear_contents() -> void:
	contents.clear()
	contents_changed.emit()


# The mix of what's inside, or the rubber's grey when empty.
func _get_gas_color() -> Color:
	var total := get_units()

	if total <= 0.0:
		return empty_color

	var color := Color(0.0, 0.0, 0.0, 0.0)

	for id in contents:
		color += CellMaterials.get_material(id).color * (contents[id] / total)

	return empty_color.lerp(color, 0.85)


# Bladders side by side, each an oval that swells with the fill, a strap across its middle and a
# valve on top.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)
	var bag_count := maxi(1, roundi(inner.size.x / (bag_width_texels * TEXEL)))
	var slot_width := inner.size.x / bag_count
	var swell := lerpf(0.45, 1.0, clampf(get_fill_ratio(), 0.0, 1.0))
	var color := _get_gas_color()

	for i in bag_count:
		var center := Vector2(inner.position.x + slot_width * (i + 0.5), inner.get_center().y).snapped(Vector2(TEXEL, TEXEL))
		var full := Vector2(slot_width * 0.5 - TEXEL, inner.size.y * 0.5 - TEXEL * 2.0)
		var radii := Vector2(full.x * lerpf(0.7, 1.0, swell), full.y * swell)
		draw_colored_polygon(_ellipse(center, radii + Vector2(TEXEL, TEXEL)), bag_outline_color)
		draw_colored_polygon(_ellipse(center, radii), color)
		draw_colored_polygon(_ellipse(center + Vector2(-radii.x * 0.3, -radii.y * 0.35), radii * 0.25), color.lightened(0.25))
		draw_rect(Rect2(center.x - radii.x, center.y - TEXEL, radii.x * 2.0, TEXEL * 2.0), strap_color)
		var valve_top := center.y - radii.y - TEXEL * 3.0
		draw_rect(Rect2(center.x - TEXEL, maxf(valve_top, inner.position.y), TEXEL * 2.0, TEXEL * 2.0), valve_color)


func _ellipse(center: Vector2, radii: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()

	for i in ELLIPSE_POINTS:
		var angle := TAU * i / ELLIPSE_POINTS
		points.append(center + Vector2(cos(angle) * radii.x, sin(angle) * radii.y))

	return points
