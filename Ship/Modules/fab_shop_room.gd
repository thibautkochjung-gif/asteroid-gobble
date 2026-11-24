class_name FabShopRoom
extends WorkRoom

# Makes consumables during a run out of rock cells from the ore bins (soft or tough, counted the same):
# projectile rounds, breaching lances, demolition charges, survey probes.
# Each product has a "keep it topped up" switch in the ship menu. When idle, the shop picks the
# switched-on product whose stores are the emptiest (share of their capacity), takes the rock for
# one batch up front, works on it, then puts it where it goes: rounds in the ammo stores
# (ShipHardpoints.add_ammo), lances in the breaching lance launchers, charges and probes in their racks.
# A product the ship has nowhere to put (no lance launcher, no charge rack) is never made.
# Beacons are never made aboard: they're bought at undock.

enum Product { ROUNDS, LANCE, CHARGE, PROBE }

const PRODUCT_NAMES := {
	Product.ROUNDS: "Rounds",
	Product.LANCE: "Breaching lance",
	Product.CHARGE: "Demolition charge",
	Product.PROBE: "Survey probe",
}
const TERMINAL_NAMES := {
	Product.ROUNDS: "ROUNDS",
	Product.LANCE: "LANCE",
	Product.CHARGE: "CHARGE",
	Product.PROBE: "PROBE",
}
const ROCK_IDS: Array[int] = [CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK]
const RETRY_TIME: float = 1.0 # s between two looks at the ore bins when there's no rock

@export var rounds_per_batch: int = 8
@export var rock_costs: Dictionary[int, int] = { Product.ROUNDS: 4, Product.LANCE: 12, Product.CHARGE: 8, Product.PROBE: 5 } # Rock cells per batch
@export var build_times: Dictionary[int, float] = { Product.ROUNDS: 10.0, Product.LANCE: 40.0, Product.CHARGE: 25.0, Product.PROBE: 20.0 } # s per batch at work speed 1

@export_group("Visuals")
@export var bench_color: Color = Color(0.25, 0.24, 0.26)
@export var hopper_color: Color = Color(0.16, 0.16, 0.18)
@export var rock_color: Color = Color(0.5, 0.47, 0.44)
@export var press_color: Color = Color(0.62, 0.6, 0.55)
@export var press_head_color: Color = Color(0.85, 0.7, 0.25)
@export var bar_back_color: Color = Color(0.12, 0.12, 0.14)
@export var bar_color: Color = Color(0.95, 0.65, 0.2)

var wanted: Dictionary[int, bool] = { Product.ROUNDS: true, Product.LANCE: true, Product.CHARGE: true, Product.PROBE: true } # Saved in the settings
var current: int = -1 # Product being made, -1 = none
var progress: float = 0.0 # 0..1 of the current batch

var _retry_left: float = 0.0
var _press_phase: float = 0.0 # For the drawing: the press goes up and down while working


func _process(delta: float) -> void:
	var was_working := is_working
	_work(delta)

	if is_working:
		_press_phase = fposmod(_press_phase + delta * 3.0, 1.0)
		queue_redraw()
	elif was_working:
		queue_redraw()


func _work(delta: float) -> void:
	is_working = false

	if not is_on:
		set_blocked(false, "")
		return

	if current < 0:
		_retry_left -= delta

		if _retry_left > 0.0:
			return

		_retry_left = RETRY_TIME
		_start_next()

		if current < 0:
			return

	is_working = true
	progress += delta * get_work_speed() / build_times.get(current, 20.0)

	if progress >= 1.0:
		_deliver(current)
		current = -1
		progress = 0.0
		_retry_left = 0.0


# Picks the emptiest product the player wants, among those the ore bins have enough rock for, and
# takes its rock. Nothing wanted: idle. Wanted but no rock for any of them: blocked (NO STOCK).
func _start_next() -> void:
	var candidates: Array[Vector2] = [] # x = product, y = how full its stores are

	for product in Product.values():
		if not wanted.get(product, false):
			continue

		var stock := get_stock(product)

		if stock.y > 0 and stock.x < stock.y:
			candidates.append(Vector2(product, float(stock.x) / stock.y))

	if candidates.is_empty():
		set_blocked(false, "")
		return

	candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y < b.y)

	for candidate in candidates:
		var product := int(candidate.x)

		if ship_rooms.take_ore_bin_material(ROCK_IDS, rock_costs.get(product, 1)):
			set_blocked(false, "")
			current = product
			progress = 0.0
			contents_changed.emit()
			return

	set_blocked(true, "Fab: out of rock")


# x = how many there are aboard, y = how many fit. y = 0: the ship can't carry this product.
func get_stock(product: int) -> Vector2i:
	match product:
		Product.ROUNDS:
			var hardpoints := _get_hardpoints()

			if hardpoints == null or hardpoints.get_magazine_capacity() <= 0: # No weapon fires rounds
				return Vector2i.ZERO

			return Vector2i(hardpoints.get_ammo(), hardpoints.get_ammo_capacity())
		Product.LANCE:
			var lances := Vector2i.ZERO

			for lance in _get_lances():
				lances += Vector2i(lance.stock, lance.stock_capacity)

			return lances

	var stock := Vector2i.ZERO

	for rack in _get_racks(product):
		stock += Vector2i(rack.count, rack.capacity)

	return stock


func _deliver(product: int) -> void:
	match product:
		Product.ROUNDS:
			var hardpoints := _get_hardpoints()

			if hardpoints != null:
				hardpoints.add_ammo(rounds_per_batch)

			return
		Product.LANCE:
			for lance in _get_lances():
				if lance.stock < lance.stock_capacity:
					lance.stock += 1
					break
		_:
			for rack in _get_racks(product):
				if rack.count < rack.capacity:
					rack.count += 1
					rack.queue_redraw()
					break

	var stock := get_stock(product)
	message.emit("Fab: %s %d/%d" % [TERMINAL_NAMES[product].to_lower(), stock.x, stock.y])


func _get_hardpoints() -> ShipHardpoints:
	return ship_rooms.ship.get_node_or_null("Hardpoints") as ShipHardpoints


func _get_lances() -> Array[BreachingLance]:
	var lances: Array[BreachingLance] = []
	var hardpoints := _get_hardpoints()

	if hardpoints == null:
		return lances

	for i in hardpoints.get_slot_count():
		var weapon := hardpoints.get_weapon(i)

		if weapon is BreachingLance:
			lances.append(weapon)

	return lances


func _get_racks(product: int) -> Array[ItemRack]:
	var racks: Array[ItemRack] = []
	var soft_points := ship_rooms.ship.get_node_or_null("SoftPoints") as ShipSoftPoints

	if soft_points == null:
		return racks

	for i in soft_points.get_mount_count():
		var module := soft_points.get_module(i)

		if product == Product.CHARGE and module is ChargeRack:
			racks.append(module)
		elif product == Product.PROBE and module is ProbeRack:
			racks.append(module)

	return racks


func get_fill_ratio() -> float:
	return progress


func get_status_text() -> String:
	if not is_on:
		return "Off"

	if is_blocked:
		return "No rock"

	if current < 0:
		return "Idle"

	return "%s %d%%" % [PRODUCT_NAMES[current], roundi(progress * 100.0)]


func get_terminal_line() -> String:
	if not is_on:
		return ""

	if is_blocked:
		return "FAB NO STOCK"

	if current < 0:
		return ""

	return "FAB %s %d%%" % [TERMINAL_NAMES[current], roundi(progress * 100.0)]


# A batch in progress is lost with the room.
func clear_contents() -> void:
	current = -1
	progress = 0.0


func get_settings() -> Dictionary:
	var settings := super()
	var made: Array[int] = []

	for product in wanted:
		if wanted[product]:
			made.append(product)

	settings["made"] = made
	return settings


func apply_settings(settings: Dictionary) -> void:
	super(settings)

	if not settings.has("made"):
		return

	var made: Array[int] = []

	for product in settings.made:
		made.append(int(product)) # JSON gives floats back

	for product in Product.values():
		wanted[product] = made.has(product)


# A rock hopper against the back wall, the press in the middle, a progress bar along the floor.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)
	draw_rect(inner, bench_color)

	if inner.size.x < TEXEL * 8.0 or inner.size.y < TEXEL * 6.0:
		draw_lamp(inner.position)
		return

	# Hopper, filled with rock as long as there is some to take
	var hopper := Rect2(inner.position, Vector2(snap_texel(inner.size.x * 0.3), inner.size.y - TEXEL * 3.0))
	draw_rect(hopper, hopper_color)

	if not is_blocked:
		var rock := hopper.grow(-TEXEL)
		rock.position.y += snap_texel(rock.size.y * 0.4)
		rock.size.y = snap_texel(rock.size.y * 0.6)
		draw_rect(rock, rock_color)

	# Press: two posts and a head going up and down while working
	var press_left := hopper.end.x + TEXEL * 2.0
	var press := Rect2(press_left, inner.position.y, inner.end.x - press_left, inner.size.y - TEXEL * 3.0)
	draw_rect(Rect2(press.position, Vector2(TEXEL, press.size.y)), press_color)
	draw_rect(Rect2(press.end.x - TEXEL, press.position.y, TEXEL, press.size.y), press_color)
	var stroke := absf(sin(_press_phase * PI)) if is_working else 0.0
	var head_y := press.position.y + snap_texel((press.size.y - TEXEL * 3.0) * stroke)
	draw_rect(Rect2(press.position.x + TEXEL, head_y, press.size.x - TEXEL * 2.0, TEXEL * 2.0), press_head_color)

	# Progress along the floor
	var bar := Rect2(inner.position.x, inner.end.y - TEXEL * 2.0, inner.size.x, TEXEL * 2.0)
	draw_rect(bar, bar_back_color)
	draw_rect(Rect2(bar.position, Vector2(snap_texel(bar.size.x * progress), bar.size.y)), bar_color)

	draw_lamp(Vector2(inner.end.x - TEXEL, inner.position.y))
