class_name MuleBayRoom
extends Room

# Houses mules: small drones that work around the ship on their own (Drone). They take off and land
# through the room's hatch, so the bay only fits a slot on the hull's edge (Room.NEEDS_OPENING).
# What they do is decided by the ship's DroneControl (one per ship, made by ShipRooms):
# - fetch: tow loose chunks the player wants (fetch filter, ship menu) to the ship's mouth;
# - mine: dig out the cells the player marked in drone mode (hold the drone_mode key).
# Bigger bay, more mules (get_capacity_for). Mules wear out as they work, never from bumps (they
# fly over the rocks: no collisions). A worn-out mule is lost; new ones are bought at undock.

const TEXELS_PER_DRONE: float = 150.0 # Floor area per mule
const MAX_DRONES: int = 6

@export_group("Visuals")
@export var pad_color: Color = Color(0.18, 0.18, 0.2)
@export var pad_mark_color: Color = Color(0.85, 0.64, 0.14)
@export var drone_color: Color = Color(0.62, 0.6, 0.55)
@export var worn_color: Color = Color(0.89, 0.33, 0.11)

var wear: Array[float] = [] # One per mule this bay owns, docked or out: 0 = new, 1 = worn out
var out: Array[Drone] = [] # Mules in space. Each keeps its own wear (Drone.wear) while out
var docked: int = 0 # Mules on their pads
var does_fetch: bool = true # Saved in the settings (ship menu)
var does_mine: bool = true
var skipped_materials: Array[int] = [] # Fetch filter, like the grabber's: CellMaterials.Id the mules leave alone


func _ready() -> void:
	super()
	docked = get_capacity()

	for i in docked:
		wear.append(0.0)


static func get_capacity_for(slot_size: Vector2) -> int:
	return clampi(floori(slot_size.x * slot_size.y / (TEXEL * TEXEL) / TEXELS_PER_DRONE), 1, MAX_DRONES)


func get_capacity() -> int:
	return get_capacity_for(size)


# Mules this bay still has, docked or out.
func get_drone_count() -> int:
	return docked + out.size()


func get_fill_ratio() -> float:
	return float(get_drone_count()) / get_capacity()


func get_status_text() -> String:
	return "%d mule%s · %d out" % [get_drone_count(), "" if get_drone_count() == 1 else "s", out.size()]


func get_terminal_line() -> String:
	if out.is_empty():
		return ""

	return "MULES %d OUT" % out.size()


func get_settings() -> Dictionary:
	return { "fetch": does_fetch, "mine": does_mine, "skipped": skipped_materials }


func apply_settings(settings: Dictionary) -> void:
	does_fetch = settings.get("fetch", true)
	does_mine = settings.get("mine", true)
	skipped_materials.clear()

	for id in settings.get("skipped", [CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK]):
		skipped_materials.append(int(id)) # JSON gives floats back


# The world point of the hatch, and the way out.
func get_hatch() -> Vector2:
	if opening_direction == Vector2.ZERO:
		return global_position

	return to_global(opening_direction * (size * 0.5).dot(opening_direction.abs()))


func get_outward() -> Vector2:
	if opening_direction == Vector2.ZERO:
		return ship_rooms.ship.global_transform.x

	return (get_hatch() - global_position).normalized()


# Sends a docked mule out. Null if none is docked.
func launch() -> Drone:
	if docked <= 0:
		return null

	var drone := Drone.new()
	drone.bay = self
	drone.wear = wear.pop_back()
	docked -= 1
	ship_rooms.ship.get_parent().add_child(drone)
	drone.global_position = get_hatch()
	drone.velocity = ship_rooms.ship.linear_velocity + get_outward() * Drone.LAUNCH_SPEED
	out.append(drone)
	contents_changed.emit()
	return drone


# A mule is back on its pad.
func land(drone: Drone) -> void:
	out.erase(drone)
	wear.append(drone.wear)
	docked += 1
	drone.queue_free()
	contents_changed.emit()


# A mule wore out in space: gone for good.
func lose(drone: Drone) -> void:
	out.erase(drone)
	message.emit("Mule worn out: lost")
	drone.queue_free()
	contents_changed.emit()


# Mules not bought at undock. RunLink takes them out at the start of a run.
func remove_drones(count: int) -> void:
	var taken := mini(count, docked)
	docked -= taken
	wear.resize(docked)
	contents_changed.emit()


# The bay is being swapped out (dev menu, mechanic): its mules go with it. Each lets go of what it
# holds and forgets the bay first, so nothing reads the freed room in the frames that follow.
func clear_contents() -> void:
	for drone in out:
		if is_instance_valid(drone):
			drone.detach()

	out.clear()
	docked = 0
	wear.clear()


# Pads in a row, a mule on each docked one (red when it's worn), and the hatch.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)
	draw_rect(inner, pad_color)

	var capacity := get_capacity()
	var columns := maxi(1, floori(inner.size.x / (TEXEL * 6.0)))
	var rows := ceili(float(capacity) / columns)
	var cell := Vector2(inner.size.x / columns, inner.size.y / maxi(rows, 1))

	for i in capacity:
		@warning_ignore("integer_division")
		var center := inner.position + Vector2(i % columns + 0.5, i / columns + 0.5) * cell
		center = Vector2(snap_texel(center.x), snap_texel(center.y))
		draw_rect(Rect2(center - Vector2.ONE * TEXEL * 2.0, Vector2.ONE * TEXEL * 4.0), pad_mark_color, false, 1.0)

		if i < docked:
			var color := drone_color.lerp(worn_color, wear[i] if i < wear.size() else 0.0)
			draw_rect(Rect2(center - Vector2.ONE * TEXEL, Vector2.ONE * TEXEL * 2.0), color)

	if opening_direction == Vector2.ZERO:
		return

	var rect := get_room_rect()
	var bar := Rect2()

	if opening_direction.x != 0.0:
		var x := rect.end.x - TEXEL if opening_direction.x > 0.0 else rect.position.x
		bar = Rect2(x, rect.get_center().y - TEXEL * 4.0, TEXEL, TEXEL * 8.0)
	else:
		var y := rect.end.y - TEXEL if opening_direction.y > 0.0 else rect.position.y
		bar = Rect2(rect.get_center().x - TEXEL * 4.0, y, TEXEL * 8.0, TEXEL)

	draw_rect(bar, pad_mark_color)
