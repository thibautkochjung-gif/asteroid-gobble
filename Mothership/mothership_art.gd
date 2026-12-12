class_name MothershipArt
extends Node2D

# The parts of the mothership that don't move: flatbeds with their parked ships and lashings,
# the locomotive (the Iron Horse, a steam engine) and its cowcatcher. Drawn once; the train calls
# queue_redraw() when the player's slot changes. Pixel language of ShipHull: 2 px texels, outlined
# plates, light top edge, dark bottom edge, rivets, grime. Light comes from the top left: raised
# parts cast a shadow down and to the right. Placeholder art, drawn in code.

const TEXEL: float = 2.0

const OUTLINE := Color(0.06, 0.055, 0.07) # Same as the ship's and the rocks'
const DARK := Color(0.21, 0.2, 0.22)
const GRAY := Color(0.31, 0.3, 0.31)
const BARE := Color(0.48, 0.47, 0.45)
const CABIN := Color(0.33, 0.35, 0.24)
const GLASS_DARK := Color(0.2, 0.39, 0.47)
const PRIMER := Color(0.67, 0.36, 0.18)
const STRIPE := Color(0.83, 0.64, 0.16)
const STRIPE_DARK := Color(0.12, 0.11, 0.11)
const PIPE := Color(0.54, 0.5, 0.45)
const PIPE_DARK := Color(0.36, 0.34, 0.31)
const ENGINE := Color(0.26, 0.27, 0.31)
const ENGINE_INSIDE := Color(0.09, 0.09, 0.13)
const NOZZLE := Color(0.59, 0.59, 0.63)
const STRAP := Color(0.78, 0.45, 0.12)
const SHADOW := Color(0.0, 0.0, 0.0, 0.35)
const GRIME: Array[Color] = [Color(0.19, 0.18, 0.18), Color(0.38, 0.24, 0.16), Color(0.25, 0.24, 0.23)]
const FLEET_PAINTS: Array[Color] = [Color(0.22, 0.38, 0.38), Color(0.28, 0.33, 0.42), Color(0.36, 0.37, 0.22), Color(0.46, 0.24, 0.15), Color(0.31, 0.3, 0.31), Color(0.55, 0.42, 0.18)]
const LIGHT_GREEN := Color(0.4, 0.95, 0.35)
const LIGHT_AMBER := Color(1.0, 0.62, 0.15)
const LIGHT_RED := Color(0.85, 0.22, 0.14)

# Locomotive livery: black and yellow, steel fittings
const BOILER := Color(0.14, 0.14, 0.15)
const SMOKEBOX := Color(0.07, 0.07, 0.08)
const TRIM := Color(0.07, 0.07, 0.08)
const ACCENT := Color(0.93, 0.72, 0.1)
const STEEL := Color(0.62, 0.62, 0.66)
const GLOW := Color(1.0, 0.95, 0.75)
const EMBER := Color(1.0, 0.55, 0.2)
const TYRE := Color(0.2, 0.2, 0.22)
const COAL := Color(0.07, 0.065, 0.07)
const ORE: Array[Color] = [Color(0.13, 0.12, 0.13), Color(0.18, 0.17, 0.18), Color(0.24, 0.23, 0.24), Color(0.1, 0.1, 0.11)]

const BODY_SCALE: float = 1.5 # The locomotive's body is drawn in a 1000 px design space, this much bigger
const STACK := Vector2(1425, 0) # The stack (reactor vent), in the train's space
const HEADLAMP := Vector2(1560, 0)

const FLATBED := Color(0.73, 0.56, 0.14) # Rail yellow

var model: Mothership # The train to draw. Null: the parent. The loading screen (DropLoader) sets a stand-in that isn't in the world
var _rng := RandomNumberGenerator.new()


func _draw() -> void:
	var train := _get_train()

	if train == null:
		return

	_rng.seed = 11 # Same grime every redraw
	_draw_flatbeds(train)
	_draw_locomotive()


# The train to draw: the model if one is set, else the parent.
func _get_train() -> Mothership:
	if model != null:
		return model

	return get_parent() as Mothership


# --- Flatbeds


func _draw_flatbeds(train: Mothership) -> void:
	for i in train.cars.size():
		var car := train.cars[i]
		var x0: float = car.x0
		var x1: float = car.x1
		var half: float = car.half

		# Drawbar to the car ahead
		var ahead_x := 0.0 if i == 0 else float(train.cars[i - 1].x0)
		_plate(Rect2(x1 - 10.0, -16, ahead_x - x1 + 20.0, 32), DARK, 0.2)
		draw_circle(Vector2((x1 + ahead_x) / 2.0, 0), 14.0, PIPE_DARK)

		# Open deck: cross members, girders, end beams
		var x := x0 + 30.0

		while x < x1 - 30.0:
			_plate(Rect2(x, -half, 12, half * 2.0), DARK, 0.1)
			x += 80.0

		_plate(Rect2(x0, -half, x1 - x0, 20), FLATBED, 0.4)
		_plate(Rect2(x0, half - 20.0, x1 - x0, 20), FLATBED, 0.4)

		if car.cls != "L":
			_plate(Rect2(x0, -10, x1 - x0, 20), DARK, 0.3)

		_plate(Rect2(x0, -half, 26, half * 2.0), DARK, 0.3)
		_plate(Rect2(x1 - 26.0, -half, 26, half * 2.0), DARK, 0.3)
		_stripes(Rect2(x0 + 4.0, -half, 18, half * 2.0), 16.0, STRIPE, STRIPE_DARK)

		for slot in train.slots:
			var slot_x: float = slot.xform.origin.x

			if slot_x < x0 or slot_x > x1:
				continue

			_draw_slot(train, slot, half)

		_stencil(Vector2(x0 + 40.0, half + 100.0), "%s-CLASS FLAT %d" % [car.cls, i + 1], 30, STRIPE.darkened(0.1))


func _draw_slot(train: Mothership, slot: Dictionary, car_half: float) -> void:
	var cls: String = slot.cls
	var slot_size: Vector2 = Mothership.SLOT_SIZE[cls]
	var is_player: bool = slot.is_player
	draw_set_transform_matrix(slot.xform)

	for saddle_x in [-slot_size.x * 0.28, slot_size.x * 0.22]:
		_plate(Rect2(saddle_x - 14.0, -slot_size.y / 2.0, 28, slot_size.y), PIPE_DARK, 0.2)

	if not is_player:
		_draw_parked(cls, slot.number)
		draw_circle(Vector2(-slot_size.x / 2.0 + 8.0, -slot_size.y / 2.0 + 8.0), 5.0, LIGHT_RED.darkened(0.3))

	_draw_lashing(cls, is_player and not train.is_player_secured)
	draw_set_transform_matrix(Transform2D.IDENTITY)

	var slot_xform: Transform2D = slot.xform
	var slot_y := slot_xform.origin.y
	var label_y := -car_half - 12.0 if slot_y <= 0.0 else car_half + 40.0
	_stencil(Vector2(slot_xform.origin.x - slot_size.x / 2.0 + 10.0, label_y), "%02d" % slot.number, 30, STRIPE.darkened(0.1))


# Winches on the frame, cables to the hull, ratchet straps over it, clamp pads on its flanks.
# An empty slot: clamps open, straps hanging loose, cables reeled in.
func _draw_lashing(cls: String, is_empty: bool) -> void:
	var slot: Vector2 = Mothership.SLOT_SIZE[cls]
	var ship_size: Vector2 = Mothership.SHIP_SIZE[cls]
	var half_slot := slot / 2.0
	var half_ship := ship_size / 2.0

	for x_ratio in [-0.3, 0.12]:
		for side: float in [-1.0, 1.0]:
			var x: float = ship_size.x * x_ratio
			var reach := half_ship.y * 0.92 if not is_empty else half_slot.y - 16.0
			var from_y := side * half_slot.y
			var to_y := side * reach
			_plate(Rect2(x - 7.0, minf(from_y, to_y), 14, absf(to_y - from_y)), PIPE_DARK, 0.0)
			_plate(Rect2(x - 16.0, to_y - (0.0 if side > 0.0 else 8.0), 32, 8), DARK, 0.0)

	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var winch: Vector2 = corner * (half_slot - Vector2(24, 4))
		_plate(Rect2(winch - Vector2(16, 12), Vector2(32, 24)), DARK, 0.0)
		draw_rect(Rect2(winch - Vector2(10, 6), Vector2(20, 12)), PIPE)
		draw_rect(Rect2(winch - Vector2(10, 1), Vector2(20, 2)), PIPE_DARK)

		if not is_empty:
			var anchor: Vector2 = corner * half_ship * Vector2(0.62, 0.78)
			draw_line(winch, anchor, OUTLINE, 5.0)
			draw_line(winch, anchor, NOZZLE, 2.0)
			draw_rect(Rect2(anchor - Vector2(4, 4), Vector2(8, 8)), STRIPE)

	var strap_width := 8.0 * clampf(ship_size.x / 230.0, 1.0, 2.0)

	for x_ratio in [-0.08, 0.3]:
		var x: float = ship_size.x * x_ratio

		if is_empty:
			draw_rect(Rect2(x - strap_width / 2.0, -half_slot.y, strap_width, 26), OUTLINE)
			draw_rect(Rect2(x - strap_width / 2.0 + 2.0, -half_slot.y, strap_width - 4.0, 24), STRAP)
		else:
			draw_rect(Rect2(x - strap_width / 2.0, -half_slot.y + 4.0, strap_width, slot.y - 8.0), OUTLINE)
			draw_rect(Rect2(x - strap_width / 2.0 + 2.0, -half_slot.y + 4.0, strap_width - 4.0, slot.y - 8.0), STRAP)
			draw_rect(Rect2(x - strap_width / 2.0 - 2.0, half_ship.y + 4.0, strap_width + 4.0, 10), STRIPE_DARK)
			draw_rect(Rect2(x - strap_width / 2.0, half_ship.y + 6.0, strap_width, 6), STRIPE)


func _draw_parked(cls: String, seed_value: int) -> void:
	if cls == "S":
		_draw_small_ship(seed_value)
	else:
		var ship_size: Vector2 = Mothership.SHIP_SIZE[cls]
		_draw_big_ship(ship_size.x, ship_size.y, seed_value)


# A small miner: the Bucket's layout, other paint jobs.
func _draw_small_ship(seed_value: int) -> void:
	var paint := FLEET_PAINTS[seed_value % FLEET_PAINTS.size()]
	var second := DARK if seed_value % 2 == 0 else GRAY
	var cabin_side := -1.0 if seed_value % 3 != 0 else 1.0

	for side: float in [-1.0, 1.0]:
		draw_rect(Rect2(-86, minf(side * 18.0, side * 42.0), 8, 24), OUTLINE)
		draw_rect(Rect2(-84, minf(side * 18.0, side * 42.0), 4, 24), PIPE)

	_draw_bell(Vector2(-96, 0), Vector2(-116, 0), 12.0, 18.0)
	_plate(Rect2(-96, -18, 20, 36), DARK, 1.0)
	_plate(Rect2(-80, -28, 40, 56), second, 1.0)
	_plate(Rect2(-46, -36, 72, 72), paint, 1.0)
	_plate(Rect2(22, -28, 52, 56), second if seed_value % 4 != 1 else paint, 1.0)
	_plate(Rect2(-30, cabin_side * 43.0 - 7.0, 36, 14), CABIN, 0.5)
	draw_rect(Rect2(-24, cabin_side * 43.0 - 3.0, 24, 6), GLASS_DARK)

	for side: float in [-1.0, 1.0]:
		var prong := Rect2(72, -32 if side < 0.0 else 16, 38, 16)
		_plate(prong, BARE if seed_value % 5 == 2 and side < 0.0 else paint, 0.5)

	if seed_value % 4 == 3:
		draw_rect(Rect2(-36, 18, 16, 12), PRIMER)


# Placeholder for the medium and large classes, in the Bucket's layout and plates.
func _draw_big_ship(length: float, width: float, seed_value: int) -> void:
	var paint := FLEET_PAINTS[seed_value % FLEET_PAINTS.size()]
	var second := DARK if seed_value % 2 == 0 else GRAY
	var l := length / 2.0
	var w := width / 2.0
	var engines := 2 if width < 250.0 else 3

	for k in engines:
		var y := lerpf(-w * 0.45, w * 0.45, float(k) / (engines - 1))
		_draw_bell(Vector2(-l + 30.0, y), Vector2(-l, y), w * 0.14, w * 0.22)

	_plate(Rect2(-l + 30.0, -w * 0.72, length * 0.1, w * 1.44), DARK, 0.8)
	_plate(Rect2(-l * 0.72, -w * 0.7, length * 0.28, w * 1.4), second, 0.8)
	_plate(Rect2(-l * 0.18, -w, length * 0.38, w * 2.0), paint, 0.8)
	_plate(Rect2(l * 0.56, -w * 0.7, length * 0.18, w * 1.4), second if seed_value % 4 != 1 else paint, 0.8)

	for side: float in [-1.0, 1.0]:
		var y0 := -w * 0.7 if side < 0.0 else w * 0.3
		_plate(Rect2(l * 0.74, y0, length * 0.13, w * 0.4), paint, 0.5)

	var cabin_side := -1.0 if seed_value % 3 != 0 else 1.0
	var cabin := Rect2(-l * 0.1, cabin_side * w * 1.06 - w * 0.12, length * 0.16, w * 0.24)
	_plate(cabin, CABIN, 0.4)
	draw_rect(Rect2(cabin.position.x + 6.0, cabin.position.y + cabin.size.y * 0.3, cabin.size.x - 12.0, cabin.size.y * 0.4), GLASS_DARK)


# --- Locomotive: the Iron Horse
# A steam engine, black and yellow (the house livery). From the back: coupler, tender (an ore
# bunker with embers), cab, boiler with bands and domes, the stack (the reactor vent, glowing),
# smokebox, headlamp. Drivers and side rods outboard, cylinders at the front corners. Two engine
# pods against the tender, one bell each, canted outward so the plumes miss the cars. Ahead, the
# cowcatcher: the prow that takes the rocks, as wide as the pods.
# The body is drawn in a 1000 px design space scaled by BODY_SCALE (geometry only: texels,
# outlines and rivets keep their size). The pods and the cowcatcher are in the train's space.


func _draw_locomotive() -> void:
	_draw_coupler()
	_draw_engine_pods()
	_draw_tender()
	_draw_running_gear()
	_draw_cab()
	_draw_boiler()
	_draw_cowcatcher()
	_draw_headlamp()
	_stencil(_v(486, 105), "HAULER 7", 30, STEEL) # On the starboard running board


func _draw_coupler() -> void:
	var yoke := PackedVector2Array()

	for point in [Vector2(40, -50), Vector2(0, -30), Vector2(-20, -16), Vector2(-20, 16), Vector2(0, 30), Vector2(40, 50)]:
		yoke.append(_v(point.x, point.y))

	_shadow_polygon(yoke)
	_polygon_plate(yoke, TRIM)
	draw_circle(_v(-6, 0), _k(16), OUTLINE)
	draw_circle(_v(-6, 0), _k(12), STEEL)


# Little boilers hugging the tender, steel bands, a yellow collar at the back, one canted bell.
func _draw_engine_pods() -> void:
	for side: float in [-1.0, 1.0]:
		var y := side * Mothership.POD_Y
		var half := Mothership.POD_HALF

		# Stub pylons from the tender
		for pylon_x in [90.0, 250.0]:
			var pylon := Rect2(pylon_x, 176.0 if side > 0.0 else -214.0, 40, 38)
			_shadow(pylon)
			_plate(pylon, ACCENT, 0.2)

		draw_set_transform_matrix(Mothership.get_engine_mount(side))
		_draw_bell(Vector2.ZERO, Vector2(-Mothership.ENGINE_BELL_LENGTH, 0), 44.0, 62.0)
		draw_set_transform_matrix(Transform2D.IDENTITY)

		var x0 := Mothership.POD_X0
		var nose_x := Mothership.POD_X1 - half
		_shadow(Rect2(x0, y - half, Mothership.POD_X1 - x0, half * 2.0))
		# Rounded nose: the cylinder below covers the back half of these
		draw_circle(Vector2(nose_x, y), half + TEXEL, OUTLINE)
		draw_circle(Vector2(nose_x, y), half, BOILER.darkened(0.3))
		_ellipse(Vector2(nose_x - half * 0.05, y - half * 0.12), Vector2(half * 0.85, half * 0.72), BOILER)
		_ellipse(Vector2(nose_x - half * 0.1, y - half * 0.38), Vector2(half * 0.5, half * 0.22), BOILER.lightened(0.25))
		_cylinder_x(x0, y, nose_x - x0 + TEXEL, half, BOILER)

		for band_x in [60.0, 150.0, 240.0]:
			draw_rect(Rect2(band_x - 5.0, y - half, 10, half * 2.0), OUTLINE)
			_cylinder_x(band_x - 3.0, y, 6.0, half - TEXEL, STEEL)

		draw_rect(Rect2(x0, y - half, 12, half * 2.0), OUTLINE)
		_cylinder_x(x0 + 2.0, y, 8.0, half - TEXEL, ACCENT)

	for light in get_running_lights():
		var color := LIGHT_RED if light.y < 0.0 else LIGHT_GREEN
		draw_circle(light, 14.0, Color(color, 0.2))
		draw_circle(light, 7.0, color)


# Tender: an ore bunker with a few embers, yellow valances, the water hatch.
func _draw_tender() -> void:
	var tender := _r(20, -124, 270, 248)
	_shadow(tender)
	_plate(tender, BOILER, 0.3)
	_plate(_r(20, -124, 270, 14), ACCENT, 0.2)
	_plate(_r(20, 110, 270, 14), ACCENT, 0.2)

	var bunker := _r(44, -92, 170, 184)
	draw_rect(bunker, OUTLINE)
	draw_rect(bunker.grow(-TEXEL), COAL)

	for i in 520:
		var x := 48.0 + _rng.randf() * 156.0
		var y := -88.0 + _rng.randf() * 170.0
		var size: float = [4.0, 6.0, 6.0, 8.0, 10.0][_rng.randi_range(0, 4)]
		var tone: Color = ORE[_rng.randi_range(0, ORE.size() - 1)]
		draw_rect(_r(x, y, size, size), tone)
		draw_rect(_r(x, y, size, 2), tone.lightened(0.15))

	for i in 14:
		var at := Vector2(54.0 + _rng.randf() * 146.0, -82.0 + _rng.randf() * 160.0)
		draw_rect(_r(at.x, at.y, 4, 4), EMBER)
		draw_circle(_v(at.x + 2.0, at.y + 2.0), _k(7), Color(EMBER, 0.18))

	for wall_y in [-98.0, 92.0]:
		_plate(_r(38, wall_y, 182, 8), BOILER.darkened(0.2), 0.2)

	_dome(_v(258, 0), _k(22), BOILER.darkened(0.1))
	draw_circle(_v(258, 0), _k(10), OUTLINE)
	draw_circle(_v(258, 0), _k(7), STEEL)


# Running boards under the boiler, the drivers' tops outboard, side rods, cylinders.
func _draw_running_gear() -> void:
	for side: float in [-1.0, 1.0]:
		var board_y := 80.0 if side > 0.0 else -118.0
		_plate(_r(450, board_y, 560, 38), DARK, 0.3)
		_plate(_r(450, board_y + 28.0 if side > 0.0 else board_y, 560, 10), ACCENT, 0.1)

	for side: float in [-1.0, 1.0]:
		for wheel_x in [560.0, 690.0, 820.0]:
			var y0 := 120.0 if side > 0.0 else -150.0
			var tyre := _r(wheel_x - 58.0, y0, 116, 30)
			_shadow(tyre)
			draw_rect(tyre, OUTLINE)
			draw_rect(_r(wheel_x - 56.0, y0 + 2.0, 112, 26), TYRE)
			draw_rect(_r(wheel_x - 44.0, y0 + 6.0, 88, 18), ACCENT)

			for spoke_x in range(-40, 44, 12):
				draw_rect(_r(wheel_x + spoke_x, y0 + 6.0, 2, 18), ACCENT.darkened(0.35))

			draw_rect(_r(wheel_x - 6.0, y0 + 8.0, 12, 14), STEEL)

		var rod_y := side * 162.0
		_strut(_v(540, rod_y), _v(840, rod_y), _k(8), PIPE)
		_strut(_v(690, side * 158.0), _v(930, side * 150.0), _k(10), NOZZLE)

		for pin_x in [540.0, 690.0, 840.0]:
			draw_circle(_v(pin_x, rod_y), _k(7), OUTLINE)
			draw_circle(_v(pin_x, rod_y), _k(5), STEEL)

		var cylinder_y := side * 150.0
		_shadow(_r(900, cylinder_y - 26.0, 100, 52))
		_cylinder_x(_k(900), _k(cylinder_y), _k(100), _k(26), BOILER)

		for cap_x in [900.0, 992.0]:
			draw_rect(_r(cap_x, cylinder_y - 26.0, 8, 52), OUTLINE)
			_cylinder_x(_k(cap_x + 2.0), _k(cylinder_y), _k(4), _k(24), STEEL)


# The cab sits at the back of the boiler, like the real thing: roof vent, spectacle windows on its
# front either side of the boiler, the firebox glowing through a roof hatch.
func _draw_cab() -> void:
	var cab := _r(300, -140, 170, 280)
	_shadow(cab)
	_smooth_plate(cab, BOILER)
	_smooth_plate(_r(304, -136, 162, 14), ACCENT)
	_smooth_plate(_r(304, 122, 162, 14), ACCENT)
	_smooth_plate(_r(330, -40, 100, 80), BOILER.darkened(0.15))

	for k in 5:
		draw_rect(_r(340.0 + k * 18.0, -32, 8, 64), SMOKEBOX.darkened(0.2))

	for side: float in [-1.0, 1.0]:
		var y0 := 88.0 if side > 0.0 else -122.0
		draw_rect(_r(456, y0, 12, 34), OUTLINE)
		draw_rect(_r(458, y0 + 2.0, 8, 30), GLASS_DARK)
		draw_rect(_r(458, y0 + 2.0, 8, 6), GLASS_DARK.lightened(0.4))

	draw_circle(_v(340, 92), _k(16), Color(EMBER, 0.2))
	draw_circle(_v(340, 92), _k(9), OUTLINE)
	draw_circle(_v(340, 92), _k(6), EMBER)


func _draw_boiler() -> void:
	_shadow(_r(470, -82, 430, 164))
	_cylinder_x(_k(470), 0.0, _k(430), _k(82), BOILER)

	for band_x in [520.0, 620.0, 720.0, 820.0]:
		draw_rect(_r(band_x - 4.0, -82, 8, 164), OUTLINE)
		_cylinder_x(_k(band_x - 2.0), 0.0, _k(4), _k(80), STEEL)

	# Handrails
	for side: float in [-1.0, 1.0]:
		draw_line(_v(480, side * 70.0), _v(960, side * 70.0), OUTLINE, _k(6))
		draw_line(_v(480, side * 70.0), _v(960, side * 70.0), STEEL, _k(2))

		for post_x in range(500, 960, 70):
			draw_rect(_r(post_x - 2.0, side * 70.0 - 3.0, 4, 6), OUTLINE)

	# Smokebox, domes, whistle, safety valves
	_cylinder_x(_k(900), 0.0, _k(100), _k(84), SMOKEBOX)
	_dome(_v(600, 0), _k(30), BOILER)
	_dome(_v(745, 0), _k(36), STEEL)
	draw_circle(_v(745, 0), _k(10), STEEL.darkened(0.3))

	for valve_y in [-18.0, 18.0]:
		_dome(_v(505, valve_y), _k(10), STEEL)

	_dome(_v(530, 0), _k(8), STEEL)

	# The stack: the reactor vent. MothershipLights adds the flicker and the sparks
	var stack := STACK
	draw_circle(stack + _v(8, 10), _k(36), SHADOW)
	draw_circle(stack, _k(38), OUTLINE)
	draw_circle(stack, _k(35), BOILER)
	draw_circle(stack, _k(29), BOILER.darkened(0.3))
	draw_arc(stack, _k(32), PI, PI * 1.5, 16, BOILER.lightened(0.25), _k(4))
	draw_circle(stack, _k(26), OUTLINE)
	draw_circle(stack, _k(23), GLOW.darkened(0.5))
	draw_circle(stack, _k(16), EMBER)
	draw_circle(stack, _k(9), GLOW)

	# Smokebox door and its number
	_smooth_plate(_r(1000, -64, 16, 128), SMOKEBOX)
	draw_rect(_r(1004, -12, 8, 24), STEEL)
	_stencil(_v(998, 110), "7", 39, STEEL)


# The prow that takes the rocks. Bars fore and aft, each running from the buffer beam to the V.
func _draw_cowcatcher() -> void:
	var back_x := Mothership.PROW_BACK_X
	var half := Mothership.PROW_HALF
	var tip := Vector2(Mothership.PROW_TIP_X, 0.0)

	for side: float in [-1.0, 1.0]:
		_strut(Vector2(1490, side * 150.0), Vector2(back_x + 6.0, side * 250.0), 18.0, ACCENT)

	_strut(Vector2(1500, 0), Vector2(back_x + 20.0, 0), 22.0, ACCENT)
	_shadow_polygon(PackedVector2Array([Vector2(back_x, -half), tip, Vector2(back_x, half)]))

	var bar_y := -half + 24.0

	while bar_y < half - 10.0:
		_draw_cowcatcher_bar(bar_y - 8.0, bar_y + 8.0, OUTLINE)
		_draw_cowcatcher_bar(bar_y - 6.0, bar_y + 6.0, ACCENT)
		draw_rect(Rect2(back_x, bar_y - 6.0, _get_prow_edge_x(bar_y - 6.0) - back_x - 4.0, 2), ACCENT.lightened(0.2))
		draw_rect(Rect2(back_x, bar_y + 4.0, _get_prow_edge_x(bar_y + 4.0) - back_x - 4.0, 2), ACCENT.darkened(0.35))
		bar_y += 40.0

	for side: float in [-1.0, 1.0]:
		_strut(Vector2(back_x, side * half * 0.55), Vector2(tip.x - (tip.x - back_x) * 0.45, 0), 10.0, BOILER)

	for corner in [Vector2(back_x, -half), Vector2(back_x, half)]:
		draw_line(corner, tip, OUTLINE, 30.0)
		draw_line(corner, tip, BOILER, 24.0)
		draw_line(corner, tip, STEEL, 4.0)

	# Buffer beam with marker lamps at its ends
	var beam := Rect2(back_x - 36.0, -half - 12.0, 42, half * 2.0 + 24.0)
	_shadow(beam)
	_smooth_plate(beam, ACCENT)
	_stripes(Rect2(back_x - 6.0, -half - 10.0, 8, half * 2.0 + 20.0), 20.0, STEEL, BOILER)

	for lamp in get_marker_lamps():
		draw_rect(Rect2(lamp + Vector2(-24, -12), Vector2(26, 24)), OUTLINE)
		draw_rect(Rect2(lamp + Vector2(-20, -8), Vector2(18, 16)), STEEL)
		draw_rect(Rect2(lamp + Vector2(-6, -5), Vector2(8, 10)), GLOW)


# One bar of the cowcatcher between y0 and y1: from the buffer beam to the V, its end cut along it.
func _draw_cowcatcher_bar(y0: float, y1: float, color: Color) -> void:
	var back_x := Mothership.PROW_BACK_X
	var points := PackedVector2Array([Vector2(back_x, y0), Vector2(_get_prow_edge_x(y0), y0)])

	if y0 < 0.0 and y1 > 0.0:
		points.append(Vector2(Mothership.PROW_TIP_X, 0.0))

	points.append(Vector2(_get_prow_edge_x(y1), y1))
	points.append(Vector2(back_x, y1))
	draw_colored_polygon(points, color)


func _get_prow_edge_x(y: float) -> float:
	return Mothership.PROW_TIP_X - absf(y) / Mothership.PROW_HALF * (Mothership.PROW_TIP_X - Mothership.PROW_BACK_X)


func _draw_headlamp() -> void:
	_smooth_plate(_r(1008, -20, 30, 40), BOILER)
	draw_rect(_r(1034, -14, 6, 28), GLOW)
	draw_circle(HEADLAMP, _k(22), Color(GLOW, 0.25))


# --- Locomotive points other nodes light up (MothershipLights, TrainGlow)


# The red (port, -y) and green (starboard, +y) lights on the pod noses.
static func get_running_lights() -> PackedVector2Array:
	var x := Mothership.POD_X1 - 14.0
	return PackedVector2Array([Vector2(x, -Mothership.POD_Y), Vector2(x, Mothership.POD_Y)])


# The two lamps at the ends of the buffer beam.
static func get_marker_lamps() -> PackedVector2Array:
	var y := Mothership.PROW_HALF - 6.0
	return PackedVector2Array([Vector2(Mothership.PROW_BACK_X - 6.0, -y), Vector2(Mothership.PROW_BACK_X - 6.0, y)])


# --- Drawing helpers


# Design space (the locomotive's body) to the train's space, snapped to texels.
func _k(value: float) -> float:
	return snappedf(value * BODY_SCALE, TEXEL)


func _v(x: float, y: float) -> Vector2:
	return Vector2(_k(x), _k(y))


func _r(x: float, y: float, width: float, height: float) -> Rect2:
	var from := _v(x, y)
	var to := _v(x + width, y + height)
	return Rect2(from, (to - from).max(Vector2(TEXEL, TEXEL)))


# A cylinder lying along x, seen from above: bands from light (top) to dark (bottom).
func _cylinder_x(x: float, center_y: float, width: float, half: float, color: Color, bands: int = 7) -> void:
	draw_rect(Rect2(x, center_y - half, width, half * 2.0), OUTLINE)
	var inner := half - TEXEL
	var band := inner * 2.0 / bands

	for k in bands:
		var t := float(k) / (bands - 1)
		var tone := color.lightened(0.28 * (0.35 - t) / 0.35 + 0.02) if t < 0.35 else color.darkened(0.45 * (t - 0.35) / 0.65)
		var y0 := center_y - inner + snappedf(k * band, TEXEL)
		var y1 := center_y - inner + snappedf((k + 1) * band, TEXEL)
		draw_rect(Rect2(x + TEXEL, y0, width - TEXEL * 2.0, y1 - y0), tone)


# A dome seen from above, lit from the top left.
func _dome(center: Vector2, radius: float, color: Color) -> void:
	draw_circle(center + Vector2(6, 8), radius, SHADOW)
	draw_circle(center, radius + TEXEL, OUTLINE)
	draw_circle(center, radius, color.darkened(0.3))
	draw_circle(center - Vector2(radius, radius) * 0.12, radius * 0.78, color)
	draw_circle(center - Vector2(radius, radius) * 0.3, radius * 0.32, color.lightened(0.35))


func _ellipse(center: Vector2, radii: Vector2, color: Color) -> void:
	var points := PackedVector2Array()

	for k in 24:
		points.append(center + Vector2.from_angle(TAU * k / 24.0) * radii)

	draw_colored_polygon(points, color)


# Outline, fill, a light top edge, a dark bottom edge, rivets, and some dirt (like ShipHull).
func _plate(rect: Rect2, color: Color, grime_density: float = 1.0) -> void:
	draw_rect(rect, OUTLINE)
	var inner := rect.grow(-TEXEL)

	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return

	draw_rect(inner, color)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x, TEXEL)), color.lightened(0.2))
	draw_rect(Rect2(inner.position.x, inner.end.y - TEXEL, inner.size.x, TEXEL), color.darkened(0.3))

	var rivet := color.darkened(0.35)
	var x := inner.position.x + TEXEL

	while x < inner.end.x - TEXEL:
		draw_rect(Rect2(x, inner.position.y + TEXEL, TEXEL, TEXEL), rivet)
		draw_rect(Rect2(x, inner.end.y - TEXEL * 2.0, TEXEL, TEXEL), rivet)
		x += TEXEL * 4.0

	_grime(inner, int(inner.get_area() / 300.0 * grime_density))


# A plate with sparser rivets and no grime: the locomotive's cleaner finish.
func _smooth_plate(rect: Rect2, color: Color) -> void:
	draw_rect(rect, OUTLINE)
	var inner := rect.grow(-TEXEL)
	draw_rect(inner, color)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x, TEXEL)), color.lightened(0.2))
	draw_rect(Rect2(inner.position.x, inner.end.y - TEXEL, inner.size.x, TEXEL), color.darkened(0.3))
	_rivet_row(inner.position + Vector2(TEXEL, TEXEL), inner.end.x - TEXEL, color)
	_rivet_row(Vector2(inner.position.x + TEXEL, inner.end.y - TEXEL * 2.0), inner.end.x - TEXEL, color)


func _rivet_row(from: Vector2, to_x: float, color: Color) -> void:
	var x := from.x

	while x < to_x:
		draw_rect(Rect2(x, from.y, TEXEL, TEXEL), color.darkened(0.35))
		x += TEXEL * 6.0


# A plate that isn't a rectangle: fill, a lighter rim, rivets along the edges, outline.
func _polygon_plate(points: PackedVector2Array, color: Color) -> void:
	draw_colored_polygon(points, color)
	var rim := Geometry2D.offset_polygon(points, -TEXEL * 2.0)

	if not rim.is_empty():
		var rim_line: PackedVector2Array = rim[0]
		rim_line.append(rim_line[0])
		draw_polyline(rim_line, color.lightened(0.15), TEXEL)

	var outline := points.duplicate()
	outline.append(points[0])
	draw_polyline(outline, OUTLINE, TEXEL * 2.0)


func _stripes(rect: Rect2, block: float, color_a: Color, color_b: Color) -> void:
	var is_vertical := rect.size.y > rect.size.x
	var length := rect.size.y if is_vertical else rect.size.x
	var t := 0.0
	var i := 0

	while t < length:
		var size := minf(block, length - t)
		var piece := Rect2(rect.position.x, rect.position.y + t, rect.size.x, size) if is_vertical else Rect2(rect.position.x + t, rect.position.y, size, rect.size.y)
		draw_rect(piece, color_a if i % 2 == 0 else color_b)
		t += block
		i += 1


func _grime(rect: Rect2, count: int) -> void:
	var columns := int(rect.size.x / TEXEL)
	var rows := int(rect.size.y / TEXEL)

	if columns <= 0 or rows <= 0:
		return

	for i in count:
		var cell := Vector2(_rng.randi_range(0, columns - 1), _rng.randi_range(0, rows - 1))
		draw_rect(Rect2(rect.position + cell * TEXEL, Vector2(TEXEL, TEXEL)), GRIME[_rng.randi_range(0, GRIME.size() - 1)])


func _shadow(rect: Rect2) -> void:
	draw_rect(Rect2(rect.position + Vector2(12, 14), rect.size), SHADOW)


func _shadow_polygon(points: PackedVector2Array) -> void:
	var moved := PackedVector2Array()

	for point in points:
		moved.append(point + Vector2(12, 14))

	draw_colored_polygon(moved, SHADOW)


func _strut(from: Vector2, to: Vector2, width: float, color: Color) -> void:
	draw_line(from, to, OUTLINE, width + 4.0)
	draw_line(from, to, color, width)


# Bell like the Bucket's main engine: mount, exit, ribs, dark mouth.
func _draw_bell(mount: Vector2, exit: Vector2, mount_half: float, exit_half: float) -> void:
	var points := PackedVector2Array([
		mount + Vector2(0, -mount_half), exit + Vector2(0, -exit_half),
		exit + Vector2(0, exit_half), mount + Vector2(0, mount_half),
	])
	draw_colored_polygon(points, ENGINE)

	var length := mount.x - exit.x
	var step := maxf(TEXEL * 3.0, absf(length) / 12.0)
	var x := mount.x - signf(length) * TEXEL * 2.0

	while absf(x - exit.x) > TEXEL and signf(x - exit.x) == signf(length):
		var t := (mount.x - x) / length
		var half := lerpf(mount_half, exit_half, t) - TEXEL
		draw_rect(Rect2(x, mount.y - half, TEXEL, half * 2.0), ENGINE.lightened(0.15))
		x -= signf(length) * step

	draw_rect(Rect2(exit.x, exit.y - exit_half + TEXEL, TEXEL * 2.0, exit_half * 2.0 - TEXEL * 2.0), ENGINE_INSIDE)
	points.append(points[0])
	draw_polyline(points, OUTLINE, TEXEL)


func _stencil(at: Vector2, text: String, size: int, color: Color) -> void:
	draw_string(ThemeDB.fallback_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
