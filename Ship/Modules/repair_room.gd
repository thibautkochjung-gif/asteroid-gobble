class_name RepairRoom
extends WorkRoom

# Repairs the ship's parts during a run, using rock cells from the ore bins: thrusters, soft point
# modules, the hangar doors, the deflector prow. Never the hull. A broken part (0 points) comes back too.
#
# Which part: the player sorts the kinds of part by priority in the ship menu (high, normal, low).
# The shop works on the most urgent kind first, and within a kind on the part with the lowest share
# of its points. It sticks with that part until it reaches its next step, then looks again:
# first 20 % (the part works again, PartHealth.BROKEN_RATIO), then every 10 points of percentage.
# So a broken thruster is brought back to working order before a scratched one is polished.
#
# Each rock cell buys points_per_cell points of repair. Bigger room, faster repairs
# (WorkRoom.get_work_speed): a big room (about 1100 texels, the Meridian's big slots)
# gives a standard part (100 points) 1 point per second.

enum Kind { THRUSTERS, SOFT_POINTS, HARDPOINTS, DOORS, OTHER }
enum Priority { HIGH, NORMAL, LOW }

const KIND_NAMES := {
	Kind.THRUSTERS: "Thrusters",
	Kind.SOFT_POINTS: "Soft point modules",
	Kind.HARDPOINTS: "Hardpoint tools",
	Kind.DOORS: "Hangar doors",
	Kind.OTHER: "Other parts",
}
const PRIORITY_NAMES := { Priority.HIGH: "High", Priority.NORMAL: "Normal", Priority.LOW: "Low" }
const ROCK_IDS: Array[int] = [CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK]
const STEP_RATIO: float = 0.1 # Looks again every 10 points of percentage
const RETRY_TIME: float = 1.0 # s between two looks when there's nothing to do or no rock

@export var points_per_second: float = 0.4 # At work speed 1 (440 texels). A big room (1100 texels) gives 1 point per second
@export var points_per_cell: float = 10.0 # Repair bought by one rock cell

@export_group("Visuals")
@export var board_color: Color = Color(0.23, 0.2, 0.15) # Tool wall
@export var steel_color: Color = Color(0.6, 0.59, 0.56) # Tools, vise
@export var handle_color: Color = Color(0.69, 0.27, 0.23)
@export var wood_color: Color = Color(0.43, 0.35, 0.23)
@export var bench_color: Color = Color(0.29, 0.25, 0.22)
@export var part_color: Color = Color(0.43, 0.23, 0.13) # The part on the bench
@export var part_light_color: Color = Color(0.55, 0.35, 0.21)
@export var cart_color: Color = Color(0.42, 0.16, 0.13) # Gas cart
@export var oxygen_color: Color = Color(0.56, 0.64, 0.69)
@export var fuel_color: Color = Color(0.79, 0.64, 0.15)
@export var hose_color: Color = Color(0.32, 0.31, 0.33)
@export var spark_color: Color = Color(1.0, 0.85, 0.45)

var priorities: Dictionary[int, int] = { Kind.THRUSTERS: Priority.NORMAL, Kind.SOFT_POINTS: Priority.NORMAL, Kind.HARDPOINTS: Priority.NORMAL, Kind.DOORS: Priority.NORMAL, Kind.OTHER: Priority.NORMAL } # Saved in the settings
var target: Node = null # Part being repaired
var target_ratio: float = 0.0 # Share of its points at which the shop looks again

var _budget: float = 0.0 # Points already paid for with rock
var _retry_left: float = 0.0
var _spark_time: float = 0.0


func _process(delta: float) -> void:
	var was_working := is_working
	_work(delta)

	if is_working:
		_spark_time += delta
		queue_redraw()
	elif was_working:
		queue_redraw()


func _work(delta: float) -> void:
	is_working = false

	if not is_on:
		target = null
		set_blocked(false, "")
		return

	if not _is_target_valid():
		target = null
		_retry_left -= delta

		if _retry_left > 0.0:
			return

		_retry_left = RETRY_TIME
		_pick_target()

		if target == null:
			set_blocked(false, "")
			return

	var health := ShipDamage.get_health(target)
	var wanted := minf(points_per_second * get_work_speed() * delta, health.max_points * target_ratio - health.points)

	if _budget < wanted and not _buy_points():
		set_blocked(true, "Weld shop: out of rock")
		return

	set_blocked(false, "")
	is_working = true
	var given := minf(wanted, _budget)
	_budget -= given
	health.points = minf(health.points + given, health.max_points)
	health.changed.emit()

	if health.get_ratio() >= target_ratio - 0.0001:
		target = null
		_retry_left = 0.0


# One rock cell's worth of repair. False if the ore bins have no rock.
func _buy_points() -> bool:
	if not ship_rooms.take_ore_bin_material(ROCK_IDS, 1):
		return false

	_budget += points_per_cell
	return true


# The damaged part to work on, and the share of its points to bring it to before looking again.
func _pick_target() -> void:
	var best: Node = null
	var best_priority := Priority.LOW + 1
	var best_ratio := 1.0

	for part in _get_parts():
		var health := ShipDamage.get_health(part)
		var ratio := health.get_ratio()

		if ratio >= 1.0 or health.is_invulnerable:
			continue

		var priority: int = priorities.get(get_kind(part), Priority.NORMAL)

		if priority < best_priority or priority == best_priority and ratio < best_ratio:
			best = part
			best_priority = priority
			best_ratio = ratio

	target = best

	if best == null:
		return

	target_ratio = get_next_step(best_ratio)
	contents_changed.emit()


# The next step above `ratio`: 20 % (the part works again), then every 10 %.
static func get_next_step(ratio: float) -> float:
	if ratio < PartHealth.BROKEN_RATIO:
		return PartHealth.BROKEN_RATIO

	return minf(floorf(ratio / STEP_RATIO + 0.0001) * STEP_RATIO + STEP_RATIO, 1.0)


static func get_kind(part: Node) -> Kind:
	if part is Thruster:
		return Kind.THRUSTERS

	if part is SoftPoint:
		return Kind.SOFT_POINTS

	if part is HardpointWeapon:
		return Kind.HARDPOINTS

	if part is Hangar:
		return Kind.DOORS

	return Kind.OTHER


func _is_target_valid() -> bool:
	if target == null or not is_instance_valid(target) or not ship_rooms.ship.is_ancestor_of(target):
		return false

	return ShipDamage.get_health(target).get_ratio() < target_ratio


func _get_parts() -> Array[Node]:
	var damage := ship_rooms.ship.get_node_or_null("ShipDamage") as ShipDamage

	if damage == null:
		return []

	return damage.get_parts()


# Damaged parts the shop could work on, for the menu and the terminal.
func count_damaged_parts() -> int:
	var count := 0

	for part in _get_parts():
		var health := ShipDamage.get_health(part)

		if health.get_ratio() < 1.0 and not health.is_invulnerable:
			count += 1

	return count


func get_fill_ratio() -> float:
	if target == null or not is_instance_valid(target):
		return 0.0

	return ShipDamage.get_health(target).get_ratio()


func get_status_text() -> String:
	if not is_on:
		return "Off"

	if is_blocked:
		return "No rock"

	if target == null or not is_instance_valid(target):
		return "Idle"

	return "%s %d%%" % [ShipDamage.get_part_name(target), roundi(get_fill_ratio() * 100.0)]


func get_terminal_line() -> String:
	if not is_on:
		return ""

	if is_blocked:
		return "REPAIR NO STOCK"

	if target == null or not is_instance_valid(target):
		return ""

	return "REPAIR %d%%" % roundi(get_fill_ratio() * 100.0)


func clear_contents() -> void:
	target = null
	_budget = 0.0


func get_settings() -> Dictionary:
	var settings := super()
	var saved := {}

	for kind in priorities:
		saved[str(kind)] = priorities[kind]

	settings["priorities"] = saved
	return settings


func apply_settings(settings: Dictionary) -> void:
	super(settings)
	var saved: Dictionary = settings.get("priorities", {})

	for key in saved:
		priorities[int(key)] = int(saved[key]) # JSON gives strings and floats back


# A tool wall against the back, a bench in the middle with a vise and the part being worked on,
# a gas cart in the front corner with its hose to the bench. Sparks fly on the part while it works.
func _draw_contents() -> void:
	var inner := get_inner_rect().grow(-TEXEL)

	# Tool wall along the back (-x)
	var wall := Rect2(inner.position, Vector2(snap_texel(maxf(TEXEL * 4.0, inner.size.x * 0.15)), inner.size.y))
	draw_rect(wall, board_color)
	_draw_tools(wall)

	# Bench in the middle of the floor that's left
	var floor_left := Rect2(wall.end.x + TEXEL, inner.position.y, inner.end.x - wall.end.x - TEXEL, inner.size.y)
	var bench_width := snap_texel(maxf(TEXEL * 3.0, floor_left.size.x * 0.55))
	var bench_size := Vector2(bench_width, snap_texel(clampf(floor_left.size.y * 0.45, TEXEL * 3.0, bench_width))) # No taller than wide
	var bench_at := floor_left.get_center() - bench_size * 0.5
	var bench := Rect2(Vector2(snap_texel(bench_at.x), snap_texel(bench_at.y)), bench_size)

	# Gas cart in the front corner, its hose running to the bench. Small rooms have no space for it
	if inner.size.x >= TEXEL * 14.0:
		var cart := Rect2(inner.end - Vector2.ONE * TEXEL * 3.0, Vector2.ONE * TEXEL * 3.0)
		_draw_texel_line(Vector2(cart.position.x, cart.position.y + TEXEL), Vector2(bench.end.x - TEXEL, bench.end.y), hose_color)
		draw_rect(cart, cart_color)
		draw_rect(Rect2(cart.position + Vector2(0.0, TEXEL), Vector2(TEXEL, TEXEL * 2.0)), oxygen_color)
		draw_rect(Rect2(cart.position + Vector2(TEXEL * 2.0, TEXEL), Vector2(TEXEL, TEXEL * 2.0)), fuel_color)

	draw_rect(bench, bench_color)

	# Vise on the bench's edge, the part in the middle of the bench
	var vise_x := snap_texel(bench.get_center().x - TEXEL * 2.0)
	draw_rect(Rect2(vise_x, bench.position.y - TEXEL, TEXEL * 4.0, TEXEL * 2.0), steel_color)
	var part_size := Vector2(snap_texel(maxf(TEXEL, bench.size.x * 0.4)), snap_texel(maxf(TEXEL, bench.size.y * 0.35)))
	var part_at := bench.get_center() - part_size * 0.5 + Vector2(0.0, TEXEL)
	var part := Rect2(Vector2(snap_texel(part_at.x), snap_texel(part_at.y)), part_size)
	draw_rect(part, part_color)
	draw_rect(Rect2(part.end.x, snap_texel(part.get_center().y - TEXEL * 0.5), TEXEL, TEXEL), part_light_color)

	if is_working:
		var tip := Vector2(snap_texel(part.get_center().x), part.position.y)

		for i in 3:
			var angle := _spark_time * 9.0 + i * 2.1
			var offset := Vector2.from_angle(angle) * TEXEL * (1.0 + fposmod(_spark_time * 5.0 + i, 2.0))
			draw_rect(Rect2(Vector2(snap_texel(tip.x + offset.x), snap_texel(tip.y + offset.y)), Vector2.ONE * TEXEL), spark_color)

	draw_lamp(Vector2(inner.end.x - TEXEL, inner.position.y))


# Tools hung on the wall, top to bottom: a spanner, two screwdrivers, a hammer, a pair of clamps,
# then again. Each takes 4 texels, with 2 between them.
func _draw_tools(wall: Rect2) -> void:
	var x := wall.position.x + TEXEL
	var width := wall.size.x - TEXEL * 2.0
	var middle := snap_texel(x + width * 0.5 - TEXEL * 0.5)
	var y := wall.position.y + TEXEL
	var index := 0

	while y + TEXEL * 4.0 <= wall.end.y - TEXEL:
		match index % 4:
			0:
				draw_rect(Rect2(x, y, width, TEXEL), steel_color)
				draw_rect(Rect2(middle, y + TEXEL, TEXEL, TEXEL * 3.0), steel_color)
			1:
				draw_rect(Rect2(x, y, TEXEL, TEXEL * 2.0), handle_color)
				draw_rect(Rect2(x, y + TEXEL * 2.0, TEXEL, TEXEL * 2.0), steel_color)

				if width >= TEXEL * 3.0:
					draw_rect(Rect2(x + TEXEL * 2.0, y, TEXEL, TEXEL * 2.0), wood_color)
					draw_rect(Rect2(x + TEXEL * 2.0, y + TEXEL * 2.0, TEXEL, TEXEL * 2.0), steel_color)
			2:
				draw_rect(Rect2(x, y, width, TEXEL * 2.0), steel_color)
				draw_rect(Rect2(middle, y + TEXEL * 2.0, TEXEL, TEXEL * 2.0), wood_color)
			3:
				draw_rect(Rect2(x, y, width, TEXEL), steel_color)
				draw_rect(Rect2(x, y + TEXEL * 2.0, width, TEXEL), steel_color)

		y += TEXEL * 6.0
		index += 1


# One texel wide, from `from` to `to`.
func _draw_texel_line(from: Vector2, to: Vector2, color: Color) -> void:
	var steps := maxi(1, ceili(from.distance_to(to) / TEXEL))

	for i in steps + 1:
		var point := from.lerp(to, float(i) / steps)
		draw_rect(Rect2(Vector2(snap_texel(point.x), snap_texel(point.y)), Vector2.ONE * TEXEL), color)
