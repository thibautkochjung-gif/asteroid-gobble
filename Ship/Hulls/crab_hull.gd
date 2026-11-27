@tool
class_name CrabHull
extends HullArt

# Draws "The Crab": army surplus, rebuilt as a mining rig on twin pontoons.
# - Two pods, one per flank, each carrying a side room. Rust plates, a hazard band across each nose.
# - The spine down the middle: the mouth at the front, the rooms behind it, the rear jets on its corners.
#   The mouth's size comes from the hangar's intake rectangle, so resizing the intake reshapes it. Read
#   from the intake's own shape: Hangar isn't a @tool script, so its methods can't run in the editor.
# - Open girders tying each pod to the spine, with lightening holes. Space shows through the gaps.
# - A mount under each hardpoint that sits ahead of the nose, and an eye (cockpit window) on each pod.
# - One bell per main engine, off the back of its pod. The wingtip pods on the outer flanks hold the
#   turning jets that fire fore and aft.
# Visuals only, like every HullArt: the collision shapes are set by hand in the scene.

@export var intake: Area2D # The hangar's hold. Its rectangle shape is the mouth
@export var hardpoints: Node2D # Each hardpoint ahead of the nose gets a mount
@export var main_engines: Array[Node2D] = [] # Each one gets a bell from the back of the pod on its side

@export_group("Pods")
@export var pod_rect: Rect2 = Rect2(-34, 38, 74, 60) # The right pod. The left one is its mirror
@export var pod_outer_chamfer: float = 6.0
@export var pod_inner_chamfer: float = 6.0
@export var pod_color: Color = Color(0.46, 0.24, 0.15)
@export var nose_band_x: float = 34.0 # Hazard band across each pod's nose

@export_group("Spine")
@export var spine_rect: Rect2 = Rect2(-76, -24, 116, 48)
@export var spine_rear_chamfer: float = 6.0 # The front stays square around the mouth
@export var spine_color: Color = Color(0.32, 0.35, 0.2)

@export_group("Girders")
@export var girder_spans: PackedVector2Array = PackedVector2Array([Vector2(-26, -14), Vector2(22, 32)]) # From x, to x. Each one crosses the gap on both sides
@export var girder_color: Color = Color(0.21, 0.2, 0.22)

@export_group("Wingtips")
@export var wingtip_from_x: float = -16.0
@export var wingtip_to_x: float = 8.0
@export var wingtip_depth: float = 10.0 # How far each pod sticks out of the flank
@export var wingtip_color: Color = Color(0.38, 0.42, 0.24)

@export_group("Nose")
@export var eye_offset_y: float = 54.0 # From the centreline to each eye's centre
@export var eye_size: float = 6.0
@export var mount_half_height: float = 6.0

@export_group("Engines")
@export var engine_mount_half_width: float = 6.0
@export var engine_exit_half_width: float = 10.0


func _draw() -> void:
	_rng.seed = grime_seed

	_draw_bells()
	_draw_girders()
	_draw_wingtips()
	_draw_shaped_plate(spine_rect, Vector4(spine_rear_chamfer, 0.0, 0.0, spine_rear_chamfer), spine_color)

	for side: float in [-1.0, 1.0]:
		_draw_shaped_plate(_get_pod_rect(side), _get_pod_corners(side), pod_color)
		_draw_nose_band(side)

	_draw_mouth()
	_draw_mounts()
	_draw_eyes()
	_draw_nozzles()


func has_nozzle(thruster: Node2D) -> bool:
	return not main_engines.has(thruster)


# --- Plates


# Same recipe as _draw_plate, on an outline with a chamfer of its own at each corner.
# corners: back-left, front-left, front-right, back-right (left = -y).
func _draw_shaped_plate(rect: Rect2, corners: Vector4, color: Color) -> void:
	draw_colored_polygon(_get_outline(rect, corners), outline_color)

	var inner := rect.grow(-TEXEL)
	var inner_corners := Vector4(
		maxf(corners.x - TEXEL * 0.5, 0.0),
		maxf(corners.y - TEXEL * 0.5, 0.0),
		maxf(corners.z - TEXEL * 0.5, 0.0),
		maxf(corners.w - TEXEL * 0.5, 0.0))
	draw_colored_polygon(_get_outline(inner, inner_corners), color)

	var top_x := inner.position.x + corners.x
	var top_width := inner.size.x - corners.x - corners.y
	var bottom_x := inner.position.x + corners.w
	var bottom_width := inner.size.x - corners.w - corners.z
	draw_rect(Rect2(top_x, inner.position.y, top_width, TEXEL), color.lightened(0.2))
	draw_rect(Rect2(bottom_x, inner.end.y - TEXEL, bottom_width, TEXEL), color.darkened(0.3))

	var x := top_x

	while x < top_x + top_width - TEXEL:
		draw_rect(Rect2(x, inner.position.y + TEXEL, TEXEL, TEXEL), color.darkened(0.35))
		x += TEXEL * 4.0

	x = bottom_x

	while x < bottom_x + bottom_width - TEXEL:
		draw_rect(Rect2(x, inner.end.y - TEXEL * 2.0, TEXEL, TEXEL), color.darkened(0.35))
		x += TEXEL * 4.0

	var dirty := inner.grow(-maxf(corners.x, corners.z) * 0.5 - TEXEL)
	_draw_grime(dirty, int(dirty.get_area() / 120.0))


# Eight corners at most, clockwise from the back of the left flank. A corner with no chamfer is one
# point: the polygon must not repeat a vertex, or it fails to triangulate and draws nothing.
func _get_outline(rect: Rect2, corners: Vector4) -> PackedVector2Array:
	var back := rect.position.x
	var front := rect.end.x
	var left := rect.position.y
	var right := rect.end.y
	var candidates := [
		Vector2(back, left + corners.x),
		Vector2(back + corners.x, left),
		Vector2(front - corners.y, left),
		Vector2(front, left + corners.y),
		Vector2(front, right - corners.z),
		Vector2(front - corners.z, right),
		Vector2(back + corners.w, right),
		Vector2(back, right - corners.w),
	]
	var points := PackedVector2Array()

	for point: Vector2 in candidates:
		if points.is_empty() or not points[points.size() - 1].is_equal_approx(point):
			points.append(point)

	if points.size() > 1 and points[0].is_equal_approx(points[points.size() - 1]):
		points.remove_at(points.size() - 1)

	return points


# --- Pods


# side: -1 for the left pod, 1 for the right one.
func _get_pod_rect(side: float) -> Rect2:
	if side > 0.0:
		return pod_rect

	return Rect2(pod_rect.position.x, -pod_rect.end.y, pod_rect.size.x, pod_rect.size.y)


# The outer corners and the inner ones (facing the spine) get their own chamfer.
func _get_pod_corners(side: float) -> Vector4:
	if side > 0.0:
		return Vector4(pod_inner_chamfer, pod_inner_chamfer, pod_outer_chamfer, pod_outer_chamfer)

	return Vector4(pod_outer_chamfer, pod_outer_chamfer, pod_inner_chamfer, pod_inner_chamfer)


# A column of yellow and black across the pod's nose, clear of the chamfers.
func _draw_nose_band(side: float) -> void:
	var pod := _get_pod_rect(side)
	var margin := maxf(pod_outer_chamfer, pod_inner_chamfer) + TEXEL * 2.0
	var y := pod.position.y + margin

	while y < pod.end.y - margin:
		var stripe := stripe_color if int(y / (TEXEL * 2.0)) % 2 == 0 else stripe_dark_color
		draw_rect(Rect2(nose_band_x, y, TEXEL, TEXEL * 2.0), stripe)
		y += TEXEL * 2.0


func _draw_eyes() -> void:
	for side: float in [-1.0, 1.0]:
		var center := Vector2(pod_rect.end.x - eye_size * 0.5 - TEXEL * 2.0, eye_offset_y * side)
		var eye := Rect2(center - Vector2.ONE * eye_size * 0.5, Vector2.ONE * eye_size)
		draw_rect(eye.grow(TEXEL), outline_color)
		draw_rect(eye, glass_dark_color)
		draw_rect(Rect2(eye.position.x + TEXEL, eye.position.y, TEXEL, eye.size.y - TEXEL), glass_color)


# --- Girders


# Each span crosses both gaps, from the spine's edge to the pod's inner edge, one texel deep into each.
# Lightening holes every other texel, so it reads as a beam and not a plate.
func _draw_girders() -> void:
	for span in girder_spans:
		for side: float in [-1.0, 1.0]:
			var near_y := spine_rect.end.y - TEXEL
			var far_y := pod_rect.position.y + TEXEL
			var rect := Rect2(span.x, near_y, span.y - span.x, far_y - near_y)

			if side < 0.0:
				rect.position.y = -far_y

			_draw_plate(rect, girder_color)
			var y := rect.position.y + TEXEL * 2.0

			while y < rect.end.y - TEXEL * 2.0:
				draw_rect(Rect2(rect.position.x + TEXEL * 2.0, y, rect.size.x - TEXEL * 4.0, TEXEL), outline_color)
				y += TEXEL * 2.0


# --- Spine


# The hold, sunk into the spine's nose. Dark floor, outlined, hazard stripes along both walls.
func _draw_mouth() -> void:
	var hold := _get_hold_rect()

	if not hold.has_area():
		return

	var mouth := Rect2(hold.position.x, hold.position.y, spine_rect.end.x - hold.position.x, hold.size.y)
	draw_rect(mouth.grow(TEXEL), outline_color)
	draw_rect(mouth, engine_inside_color)

	for side: float in [-1.0, 1.0]:
		var wall_y := mouth.position.y if side < 0.0 else mouth.end.y - TEXEL
		var x := mouth.position.x

		while x < mouth.end.x:
			var stripe := stripe_color if int(x / (TEXEL * 2.0)) % 2 == 0 else stripe_dark_color
			draw_rect(Rect2(x, wall_y, TEXEL * 2.0, TEXEL), stripe)
			x += TEXEL * 2.0


# Same answer as Hangar.get_hold_rect(), in the editor too.
func _get_hold_rect() -> Rect2:
	if intake == null:
		return Rect2()

	for child in intake.get_children():
		var collision := child as CollisionShape2D

		if collision == null:
			continue

		var rectangle := collision.shape as RectangleShape2D

		if rectangle != null:
			var center := intake.position + collision.position
			return Rect2(center - rectangle.size * 0.5, rectangle.size)

	return Rect2()


# A short plate under every hardpoint that sits ahead of the nose.
func _draw_mounts() -> void:
	if hardpoints == null:
		return

	var front_x := pod_rect.end.x

	for child in hardpoints.get_children():
		var hardpoint := child as Node2D

		if hardpoint == null or hardpoint.position.x <= front_x:
			continue

		var rect := Rect2(front_x - TEXEL, hardpoint.position.y - mount_half_height, hardpoint.position.x - front_x + TEXEL * 3.0, mount_half_height * 2.0)
		_draw_plate(rect, dark_color)
		draw_rect(Rect2(rect.position.x + TEXEL, hardpoint.position.y - TEXEL * 0.5, rect.size.x - TEXEL * 2.0, TEXEL), stripe_color)


# --- Engines and flanks


# Each bell starts at the back of the pod on its side.
func _draw_bells() -> void:
	for engine in main_engines:
		if engine != null:
			_draw_bell(pod_rect.position.x, engine.position, engine_mount_half_width, engine_exit_half_width)


func _draw_wingtips() -> void:
	var width := wingtip_to_x - wingtip_from_x

	for side: float in [-1.0, 1.0]:
		var top := -pod_rect.end.y - wingtip_depth if side < 0.0 else pod_rect.end.y - TEXEL # Tucks one texel under the pod
		var pod := Rect2(wingtip_from_x, top, width, wingtip_depth + TEXEL)
		_draw_plate(pod, wingtip_color)
