class_name HudRadar
extends Control

# The radar scope: asteroids and props around the ship, north up, with a sweep that refreshes
# the blips like an old phosphor screen. The bezel and the dark glass are in the panel art.
# Centred in its rect; draws inside `radius`.
# Rocks with an ore signal (a sounding room's pulse found ore in them) show in yellow, and each
# pulse draws a ring going out from the ship.
# A rock's blip sits on the middle of its cells, not on its body's origin: a spinning rock would
# make its blip circle around.
# Wrecks (WreckSalvage) have their own signature, told apart by shape as well as colour (some brands
# tint the whole scope): a hollow diamond with a dot inside, larger than a rock's blip, which sends
# out a small echo ring each time the sweep passes it. A lit wreck still runs its emergency beacon:
# its diamond blinks in alarm colour. Pieces of a wreck smaller than wreck_min_cells show as
# ordinary blips, in the wreck colour.

const SWEEP_TRAIL: float = 0.9 # Radians of fading glow behind the sweep line
const SWEEP_TRAIL_STEPS: int = 12

@export var radius: float = 86.0
@export var world_range: float = 3200.0 # px of world from the centre to the edge of the scope
@export var sweep_period: float = 3.0 # Seconds per turn
@export var blip_size: float = 5.0
@export var prop_size: float = 3.0
@export var mothership_size: float = 9.0
@export var wreck_size: float = 11.0 # Diamond, tip to tip
@export var npc_size: float = 6.0 # Another pilot's arrow, centre to nose
@export var wreck_min_cells: int = 30 # Smaller pieces of a wreck get a plain blip
@export var wreck_echo_time: float = 0.35 # Share of a sweep turn the echo ring lasts after the sweep passes
@export var beacon_period: float = 0.6 # s, a lit wreck's emergency beacon
@export var faded_alpha: float = 0.3 # A blip's brightness just before the sweep comes round again
@export_range(0.0, 1.0) var interference: float = 0.0 # Set by Cockpit after a hit: static, lost and jumpy blips
@export var max_static_specks: int = 80
@export var pulse_time: float = 1.2 # s for a sounding pulse's ring to cross the scope
@export var refresh_rate: float = 20.0 # Redraws per second. A phosphor scope doesn't need every frame, and each redraw walks every rock

@export_group("Colours")
@export var scope_color: Color = CockpitPalette.SCOPE # Rocks, the sweep, the static
@export var grid_color: Color = CockpitPalette.SCOPE_GRID
@export var ore_color: Color = CockpitPalette.YELLOW_LIT # Rocks with an ore signal, sounding pulses, the mothership
@export var prop_color: Color = CockpitPalette.CREAM
@export var wreck_color: Color = Color(0.45, 0.85, 0.9) # Wrecks and their pieces
@export var beacon_color: Color = CockpitPalette.ALARM # A lit wreck's beacon
@export var ship_color: Color = CockpitPalette.YELLOW
@export var npc_color: Color = Color(0.9, 0.95, 1.0) # Other pilots (beacon_color while hostile)
@export var grid_width: float = 2.0
@export var rim_color: Color = Color.TRANSPARENT # A ring at the scope's edge. Garrow's is the bezel in the panel art

var ship: Node2D # Set by Cockpit

var _sweep_angle: float = 0.0
var _redraw_timer: float = 0.0
var _pulse_age: float = -1.0 # s since the last sounding pulse. -1: none showing
var _beacon_time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_sweep_angle = fmod(_sweep_angle + TAU * delta / sweep_period, TAU)
	_beacon_time = fmod(_beacon_time + delta, beacon_period)

	if _pulse_age >= 0.0:
		_pulse_age += delta

		if _pulse_age > pulse_time:
			_pulse_age = -1.0
	_redraw_timer -= delta

	if _redraw_timer <= 0.0:
		_redraw_timer = 1.0 / refresh_rate
		queue_redraw()


func _draw() -> void:
	var center := size / 2.0

	_draw_grid(center)
	_draw_sweep(center)

	if interference > 0.0:
		_draw_static(center)

	if ship == null:
		return

	if _pulse_age >= 0.0:
		var t := _pulse_age / pulse_time
		draw_arc(center, radius * t, 0.0, TAU, 48, Color(ore_color, 0.6 * (1.0 - t)), 2.0)

	for rock in Asteroid.find_near(get_tree(), ship.global_position, world_range * 1.2): # A bit past the rim: static jitters blips
		var pilot := NpcPilot.of(rock)

		if pilot != null:
			_draw_npc(center, pilot)
			continue

		if rock.salvage != null:
			if rock.cells.size() >= wreck_min_cells:
				_draw_wreck(center, rock)
			else:
				_draw_blip(center, rock.get_global_center(), blip_size, wreck_color)

			continue

		var color := ore_color if rock.ore_signal else scope_color
		_draw_blip(center, rock.get_global_center(), blip_size, color)

	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		_draw_blip(center, (node as Node2D).global_position, prop_size, prop_color)

	for node in get_tree().get_nodes_in_group(Mothership.GROUP):
		var mothership := node as Mothership

		if not mothership.get_marker_text().is_empty():
			_draw_pinned_blip(center, mothership.get_marker_position(), mothership_size, ore_color)

	_draw_ship_marker(center)


# A sounding room sent a pulse.
func show_pulse(_reach: float) -> void:
	_pulse_age = 0.0


func _draw_grid(center: Vector2) -> void:
	if rim_color.a > 0.0:
		draw_arc(center, radius, 0.0, TAU, 64, rim_color, grid_width)

	draw_arc(center, radius * 0.5, 0.0, TAU, 48, grid_color, grid_width)
	draw_line(center + Vector2(0.0, -radius), center + Vector2(0.0, radius), grid_color, grid_width)
	draw_line(center + Vector2(-radius, 0.0), center + Vector2(radius, 0.0), grid_color, grid_width)


# The sweep: a bright line and a fan of thin wedges fading out behind it.
func _draw_sweep(center: Vector2) -> void:
	for step in SWEEP_TRAIL_STEPS:
		var end_angle := _sweep_angle - SWEEP_TRAIL * step / SWEEP_TRAIL_STEPS
		var start_angle := end_angle - SWEEP_TRAIL / SWEEP_TRAIL_STEPS
		var alpha := 0.16 * (1.0 - float(step) / SWEEP_TRAIL_STEPS)
		var wedge := PackedVector2Array([center, center + Vector2.from_angle(start_angle) * radius, center + Vector2.from_angle(end_angle) * radius])
		draw_colored_polygon(wedge, Color(scope_color, alpha))

	draw_line(center, center + Vector2.from_angle(_sweep_angle) * radius, Color(scope_color, 0.5), 1.5)


func _draw_blip(center: Vector2, world_position: Vector2, blip: float, color: Color) -> void:
	var offset := (world_position - ship.global_position) / world_range * radius

	if interference > 0.0:
		if randf() < interference * 0.6:
			return # Lost in the static this frame

		offset += Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * interference * 8.0

	if offset.length() > radius - blip:
		return

	# Freshly swept blips are bright, then fade until the sweep comes round again.
	var since_swept := fposmod(_sweep_angle - offset.angle(), TAU) / TAU
	var alpha := lerpf(1.0, faded_alpha, since_swept)
	var at := center + offset
	draw_rect(Rect2(at - Vector2.ONE * blip / 2.0, Vector2.ONE * blip), Color(color, alpha))


# A wreck's signature: a hollow diamond with a dot, and an echo ring just after the sweep passes.
# Same static and fading as the other blips.
func _draw_wreck(center: Vector2, rock: Asteroid) -> void:
	var offset := (rock.get_global_center() - ship.global_position) / world_range * radius

	if interference > 0.0:
		if randf() < interference * 0.6:
			return

		offset += Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * interference * 8.0

	var half := wreck_size / 2.0

	if offset.length() > radius - half:
		return

	var since_swept := fposmod(_sweep_angle - offset.angle(), TAU) / TAU
	var alpha := lerpf(1.0, faded_alpha, since_swept)
	var at := center + offset
	var color := wreck_color

	if rock.is_live and _beacon_time < beacon_period * 0.5:
		color = beacon_color
		alpha = 1.0 # A beacon doesn't wait for the sweep

	var diamond := PackedVector2Array([at + Vector2(0.0, -half), at + Vector2(half, 0.0), at + Vector2(0.0, half), at + Vector2(-half, 0.0), at + Vector2(0.0, -half)])
	draw_polyline(diamond, Color(color, alpha), 2.0)
	draw_rect(Rect2(at - Vector2.ONE, Vector2.ONE * 2.0), Color(color, alpha))

	if since_swept < wreck_echo_time:
		var t := since_swept / wreck_echo_time
		draw_arc(at, half + t * half * 1.6, 0.0, TAU, 20, Color(wreck_color, 0.7 * (1.0 - t)), 1.0)


# Another pilot's ship (encounters): a small arrow along its heading. Alarm-coloured while it's
# hostile, and then it shows whether the sweep has passed or not.
func _draw_npc(center: Vector2, pilot: NpcPilot) -> void:
	var offset := (pilot.get_center() - ship.global_position) / world_range * radius

	if interference > 0.0:
		if randf() < interference * 0.6:
			return

		offset += Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * interference * 8.0

	if offset.length() > radius - npc_size:
		return

	var since_swept := fposmod(_sweep_angle - offset.angle(), TAU) / TAU
	var alpha := lerpf(1.0, faded_alpha, since_swept)
	var color := npc_color

	if pilot.is_hostile:
		color = beacon_color
		alpha = 1.0

	var at := center + offset
	var nose := Vector2.from_angle(pilot.body.rotation)
	var side := nose.orthogonal()
	var points := PackedVector2Array([at + nose * npc_size, at - nose * npc_size * 0.6 + side * npc_size * 0.6, at - nose * npc_size * 0.6 - side * npc_size * 0.6])
	draw_colored_polygon(points, Color(color, alpha))


# Always shown: out of range, it sits on the rim, hollow, in its direction. Not swept, not jammed.
func _draw_pinned_blip(center: Vector2, world_position: Vector2, blip: float, color: Color) -> void:
	var offset := (world_position - ship.global_position) / world_range * radius
	var rim := radius - blip
	var is_out := offset.length() > rim

	if is_out:
		offset = offset.normalized() * rim

	var rect := Rect2(center + offset - Vector2.ONE * blip / 2.0, Vector2.ONE * blip)
	draw_rect(rect, color, not is_out, 2.0 if is_out else -1.0)


func _draw_static(center: Vector2) -> void:
	for i in roundi(interference * max_static_specks):
		var at := center + Vector2.from_angle(randf() * TAU) * radius * sqrt(randf())
		draw_rect(Rect2(at, Vector2(2.0, 2.0)), Color(scope_color, randf() * 0.6))


func _draw_ship_marker(center: Vector2) -> void:
	var forward := Vector2.from_angle(ship.global_rotation)
	var side := forward.orthogonal()
	var marker := PackedVector2Array([center + forward * 8.0, center - forward * 5.0 + side * 5.0, center - forward * 2.0, center - forward * 5.0 - side * 5.0])
	draw_colored_polygon(marker, ship_color)
