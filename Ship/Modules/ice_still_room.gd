class_name IceStillRoom
extends WorkRoom

# Turns water ice cells into fuel for the tanks, one cell at a time, as long as the tanks aren't full.
# The player keeps ice with the grinder's triage, like rock.
# Where the ice comes from, in this order:
# - Its own hopper, a few cells big (get_hopper_capacity). The hangar hands it single ice cells
#   straight from the hold, before any other room (ShipRooms.find_receiver_for), and loose ice cells
#   go there first too (the grinder's mill, cache canisters: ShipRooms.store_loose_cell).
#   So the still works without an ore bin.
# - Then the ore bins.
# With a smelter aboard, its water tank comes first: the still gets ice once the tank is full or
# not filling (ship menu, Modules tab).
# Switched off, the hopper takes nothing: the ice goes to the ore bins instead.
# About one fuel per cell: a front-slot ore bin full of ice (about 80 cells) fills the Bucket's tank.
# Bigger room, faster melt (WorkRoom.get_work_speed).

const ICE_IDS: Array[int] = [CellMaterials.Id.WATER_ICE]

@export var fuel_per_cell: float = 1.0
@export var seconds_per_cell: float = 2.0 # At work speed 1
@export var hopper_texels_per_cell: float = 40.0 # Floor per cell of ice in the hopper. The Bucket's front slot holds 11

@export_group("Visuals")
@export var vessel_color: Color = Color(0.2, 0.24, 0.28)
@export var water_color: Color = Color(0.45, 0.72, 0.9)
@export var bubble_color: Color = Color(0.8, 0.92, 1.0)
@export var coil_color: Color = Color(0.75, 0.42, 0.2)
@export var fuel_color: Color = Color(0.33, 0.77, 0.57)

var progress: float = 0.0 # 0..1 of the cell being melted
var has_cell: bool = false # A cell is in the vessel
var hopper: int = 0 # Ice cells waiting, taken loose from the hold

var _bubble_time: float = 0.0


func _process(delta: float) -> void:
	var was_working := is_working
	_work(delta)

	if is_working:
		_bubble_time += delta
		queue_redraw()
	elif was_working:
		queue_redraw()


func _work(delta: float) -> void:
	is_working = false

	if not is_on or ship_rooms.get_fuel() >= ship_rooms.get_fuel_capacity() - 0.01:
		set_blocked(false, "")
		return

	if not has_cell:
		if not _take_ice():
			set_blocked(true, "Still: out of ice")
			return

		set_blocked(false, "")
		has_cell = true
		progress = 0.0

	is_working = true
	progress += delta * get_work_speed() / seconds_per_cell

	if progress >= 1.0:
		ship_rooms.add_fuel(fuel_per_cell)
		has_cell = false
		progress = 0.0


# From the hopper first, then from the ore bins.
func _take_ice() -> bool:
	if hopper > 0:
		hopper -= 1
		contents_changed.emit()
		return true

	return ship_rooms.take_ore_bin_material(ICE_IDS, 1)


func get_fill_ratio() -> float:
	return progress


func get_hopper_capacity() -> int:
	return floori(get_area_texels() / hopper_texels_per_cell)


func get_status_text() -> String:
	var state := "Melting" if is_working else "Idle"

	if not is_on:
		state = "Off"
	elif is_blocked:
		state = "No ice"

	return "%s, hopper %d / %d" % [state, hopper, get_hopper_capacity()]


func get_terminal_line() -> String:
	if is_on and is_blocked:
		return "STILL NO ICE"

	return ""


func clear_contents() -> void:
	has_cell = false
	progress = 0.0
	hopper = 0
	contents_changed.emit()


# A loose ice cell (ShipRooms.store_loose_cell). False if the hopper is full or the still is off.
func store_ice_cell() -> bool:
	if not is_on or hopper >= get_hopper_capacity():
		return false

	hopper += 1
	contents_changed.emit()
	return true


# --- Taking chunks from the hold: single cells of water ice only, into the hopper.


func takes_chunks() -> bool:
	return true


func fits_chunk(chunk: Asteroid) -> bool:
	if not is_on or chunk.cells.size() != 1:
		return false

	return chunk.cells.values()[0] == CellMaterials.Id.WATER_ICE


func can_accept_chunk(chunk: Asteroid) -> bool:
	return fits_chunk(chunk) and hopper < get_hopper_capacity()


func receive_chunk(chunk: Asteroid) -> bool:
	if not can_accept_chunk(chunk):
		return false

	hopper += 1
	contents_changed.emit()
	chunk.remove_from_group(Asteroid.GROUP) # No more laser hits or second capture this frame
	chunk.queue_free()
	return true


# A vessel of water with a heating coil under it, bubbles while it works, and a fuel line out the front.
# The fuller the hopper, the higher the water.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)
	var vessel := Rect2(inner.position, Vector2(inner.size.x - TEXEL * 3.0, inner.size.y))
	draw_rect(vessel, vessel_color)

	var water := vessel.grow(-TEXEL)
	var level := 0.2 + 0.4 * hopper / maxf(get_hopper_capacity(), 1.0) + (0.1 if has_cell else 0.0) # The water rises with the hopper
	water.position.y += snap_texel(water.size.y * (1.0 - level))
	water.size.y = snap_texel(water.size.y * level)
	draw_rect(water, water_color)

	# Heating coil along the bottom
	var coil_y := vessel.end.y - TEXEL * 2.0
	var x := vessel.position.x + TEXEL

	while x < vessel.end.x - TEXEL:
		draw_rect(Rect2(x, coil_y, TEXEL, TEXEL), coil_color if is_working else coil_color.darkened(0.5))
		x += TEXEL * 2.0

	# Bubbles rising while it works
	if is_working:
		for i in 4:
			var t := fposmod(_bubble_time * 0.8 + i * 0.25, 1.0)
			var bx := water.position.x + snap_texel(water.size.x * (0.2 + 0.2 * i))
			var by := water.end.y - TEXEL * 2.0 - snap_texel((water.size.y - TEXEL * 2.0) * t)
			draw_rect(Rect2(bx, by, TEXEL, TEXEL), bubble_color)

	# Fuel line along the front wall
	draw_rect(Rect2(inner.end.x - TEXEL * 2.0, inner.position.y, TEXEL, inner.size.y), fuel_color.darkened(0.3 if not is_working else 0.0))
	draw_lamp(Vector2(inner.end.x - TEXEL, inner.position.y))
