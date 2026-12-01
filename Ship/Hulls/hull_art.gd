@tool
class_name HullArt
extends Node2D

# Shared pixel language for the hulls drawn in code. Each hull has its own script on top of this one
# (ShipHull for the Bucket, CrabHull for the Crab): this one only holds what they all draw the same way.
# - Plates: outline, fill, light top edge, dark bottom edge, rivets, grime.
# - A nozzle housing behind each thruster (has_nozzle() says which ones get one).
# - The colours, so every hull reads as the same universe.
# Everything is drawn on 2 px texels, like the rooms. @tool: it's drawn in the editor too.
#
# Visuals only. The collision shapes are the ship's CollisionShape2D children, set by hand:
# when the layout changes, update them too (Debug > Visible Collision Shapes helps to compare).

const TEXEL: float = 2.0

@export var rooms: ShipRooms
@export var hangar: Hangar
@export var intake: Area2D # The hangar's hold. Its rectangle shape is the mouth. Hulls that draw their mouth from it (_get_hold_rect)
@export var thrusters: Node2D
@export var grime_seed: int = 7 # Same seed, same dirt

@export_group("Mothership")
@export var berth_crosswise: bool = false # Sits across its mothership slot, nose out, instead of along it. For hulls wider than long
@export_enum("S", "M", "L") var berth_class: String = "S" # The mothership slot size it rides in (Mothership.SLOT_SIZE)

@export_group("Colors")
@export var outline_color: Color = Color(0.06, 0.055, 0.07)
@export var dark_color: Color = Color(0.21, 0.2, 0.22)
@export var cabin_color: Color = Color(0.33, 0.35, 0.24)
@export var glass_color: Color = Color(0.38, 0.69, 0.77)
@export var glass_dark_color: Color = Color(0.2, 0.39, 0.47)
@export var primer_color: Color = Color(0.67, 0.36, 0.18)
@export var stripe_color: Color = Color(0.83, 0.64, 0.16)
@export var stripe_dark_color: Color = Color(0.12, 0.11, 0.11)
@export var pipe_color: Color = Color(0.54, 0.5, 0.45)
@export var pipe_dark_color: Color = Color(0.36, 0.34, 0.31)
@export var fin_color: Color = Color(0.59, 0.38, 0.27)
@export var engine_color: Color = Color(0.26, 0.27, 0.31)
@export var engine_inside_color: Color = Color(0.09, 0.09, 0.13)
@export var nozzle_color: Color = Color(0.59, 0.59, 0.63)
@export var grime_colors: Array[Color] = [Color(0.19, 0.18, 0.18), Color(0.38, 0.24, 0.16), Color(0.25, 0.24, 0.23)]

var _rng := RandomNumberGenerator.new()


# For the mothership: true if this ship's hull sits across its slot. A ship without a HullArt
# "Hull" node sits along it.
static func is_berthed_crosswise(ship: Node) -> bool:
	var hull := ship.get_node_or_null(^"Hull") as HullArt
	return hull != null and hull.berth_crosswise


# For the mothership: the slot size this ship rides in. A ship without a HullArt "Hull" node is small.
static func get_berth_class(ship: Node) -> String:
	var hull := ship.get_node_or_null(^"Hull") as HullArt
	return hull.berth_class if hull != null else "S"


func _ready() -> void:
	set_process(Engine.is_editor_hint())


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw() # Follows slot, thruster and hangar edits live. Never runs in game


# Overridden by each hull. False for the thrusters that get a bigger housing of their own (main engines).
func has_nozzle(_thruster: Node2D) -> bool:
	return true


func _get_slots() -> Array[RoomSlot]:
	var slots: Array[RoomSlot] = []

	if rooms == null:
		return slots

	for child in rooms.get_children():
		if child is RoomSlot:
			slots.append(child)

	return slots


# --- Plates


# Outline, fill, a light top edge, a dark bottom edge, rivets, and some dirt.
# Same answer as Hangar.get_hold_rect(), in the editor too (Hangar isn't a @tool script).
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


func _draw_plate(rect: Rect2, color: Color) -> void:
	draw_rect(rect, outline_color)

	var inner := rect.grow(-TEXEL)
	draw_rect(inner, color)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x, TEXEL)), color.lightened(0.2))
	draw_rect(Rect2(inner.position.x, inner.end.y - TEXEL, inner.size.x, TEXEL), color.darkened(0.3))

	var x := inner.position.x + TEXEL

	while x < inner.end.x - TEXEL:
		draw_rect(Rect2(x, inner.position.y + TEXEL, TEXEL, TEXEL), color.darkened(0.35))
		draw_rect(Rect2(x, inner.end.y - TEXEL * 2.0, TEXEL, TEXEL), color.darkened(0.35))
		x += TEXEL * 4.0

	_draw_grime(inner, int(inner.get_area() / 120.0))


# Eight corners, clockwise from the back of the left flank. For slabs and canopies.
func _get_chamfered(rect: Rect2, chamfer: float) -> PackedVector2Array:
	var left := rect.position.x
	var right := rect.end.x
	var top := rect.position.y
	var bottom := rect.end.y

	return PackedVector2Array([
		Vector2(left, top + chamfer),
		Vector2(left + chamfer, top),
		Vector2(right - chamfer, top),
		Vector2(right, top + chamfer),
		Vector2(right, bottom - chamfer),
		Vector2(right - chamfer, bottom),
		Vector2(left + chamfer, bottom),
		Vector2(left, bottom - chamfer),
	])


func _draw_grime(rect: Rect2, count: int) -> void:
	if grime_colors.is_empty():
		return

	var columns := int(rect.size.x / TEXEL)
	var rows := int(rect.size.y / TEXEL)

	if columns <= 0 or rows <= 0:
		return

	for i in count:
		var cell := Vector2(_rng.randi_range(0, columns - 1), _rng.randi_range(0, rows - 1))
		var color := grime_colors[_rng.randi_range(0, grime_colors.size() - 1)]
		draw_rect(Rect2(rect.position + cell * TEXEL, Vector2(TEXEL, TEXEL)), color)


# --- Thrusters


# Engine bell from mount_x (where it meets the hull) back to the thruster at exit, with ribs and a
# dark mouth. The bell points toward -x, like every main engine.
func _draw_bell(mount_x: float, exit: Vector2, mount_half_width: float, exit_half_width: float) -> void:
	var exit_x := exit.x
	var y := exit.y
	var points := PackedVector2Array([
		Vector2(mount_x, y - mount_half_width),
		Vector2(exit_x, y - exit_half_width),
		Vector2(exit_x, y + exit_half_width),
		Vector2(mount_x, y + mount_half_width),
	])
	draw_colored_polygon(points, engine_color)

	var length := mount_x - exit_x
	var x := mount_x - TEXEL * 2.0

	while x > exit_x + TEXEL:
		var t := (mount_x - x) / length
		var half := lerpf(mount_half_width, exit_half_width, t) - TEXEL
		draw_rect(Rect2(x, y - half, TEXEL, half * 2.0), engine_color.lightened(0.15))
		x -= TEXEL * 3.0

	draw_rect(Rect2(exit_x, y - exit_half_width + TEXEL, TEXEL * 2.0, exit_half_width * 2.0 - TEXEL * 2.0), engine_inside_color)

	points.append(points[0])
	draw_polyline(points, outline_color, TEXEL)


# A housing behind every thruster that has_nozzle(). A thruster's +x is where its exhaust goes,
# so the housing sits on its -x side; the flame starts at the thruster's own position.
# Thruster models (ThrusterModel) change the look: their own RCS housing, and a kit over each main
# engine's bell (drawn by the hull itself). The Brakeman's buckets are a node of their own (ReverserBuckets).
func _draw_nozzles() -> void:
	if thrusters == null:
		return

	for child in thrusters.get_children():
		var thruster := child as Node2D

		if thruster == null:
			continue

		var look := _get_thruster_look(thruster)
		draw_set_transform(thruster.position, thruster.rotation)

		if not has_nozzle(thruster):
			_draw_engine_kit(look)
			continue

		match look:
			ThrusterModel.Type.ECON:
				_draw_rcs_box(Vector2(8.0, 8.0), Color(0.29, 0.35, 0.42), Color(0.56, 0.78, 0.91))
			ThrusterModel.Type.HAMMER:
				_draw_rcs_box(Vector2(8.0, 10.0), pipe_dark_color, stripe_color)
				draw_rect(Rect2(-TEXEL * 2.0, -TEXEL * 2.5, TEXEL, TEXEL * 5.0), stripe_dark_color)
			ThrusterModel.Type.BREACHER:
				_draw_rcs_box(Vector2(12.0, 12.0), Color(0.3, 0.32, 0.21), Color(0.17, 0.18, 0.13))
				draw_rect(Rect2(-TEXEL * 3.0, -TEXEL, TEXEL, TEXEL * 2.0), Color(0.85, 0.84, 0.78))
			ThrusterModel.Type.ARIA:
				_draw_rcs_box(Vector2(8.0, 8.0), Color(0.23, 0.17, 0.31), Color(0.85, 0.77, 0.6))
			ThrusterModel.Type.PLATED:
				_draw_rcs_box(Vector2(14.0, 14.0), Color(0.33, 0.33, 0.35), Color(0.47, 0.46, 0.49))

				for rivet: Vector2 in [Vector2(-11.0, -5.0), Vector2(-5.0, -5.0), Vector2(-11.0, 3.0), Vector2(-5.0, 3.0)]:
					draw_rect(Rect2(rivet, Vector2(TEXEL, TEXEL)), outline_color)
			ThrusterModel.Type.KETTLE:
				for i in 4:
					draw_rect(Rect2(-TEXEL * (6.0 + i * 2.0), -TEXEL * 5.0, TEXEL, TEXEL * 10.0), Color(0.69, 0.42, 0.2))

				draw_rect(Rect2(-TEXEL * 13.0, -TEXEL * 6.0, TEXEL * 8.0, TEXEL), Color(0.48, 0.27, 0.13))
				_draw_rcs_box(Vector2(8.0, 8.0), pipe_dark_color, nozzle_color)
			_: # Stock
				draw_rect(Rect2(-TEXEL * 4.0, -TEXEL * 2.0, TEXEL * 4.0, TEXEL * 4.0), outline_color)
				draw_rect(Rect2(-TEXEL * 3.0, -TEXEL, TEXEL * 2.0, TEXEL * 2.0), pipe_dark_color)
				draw_rect(Rect2(-TEXEL, -TEXEL * 2.0, TEXEL, TEXEL * 4.0), nozzle_color)

	draw_set_transform(Vector2.ZERO)


# The thruster's model (ThrusterModel.Type), or STOCK: in the editor thrusters don't run their
# script, so they have no model.
func _get_thruster_look(thruster: Node2D) -> int:
	var model := thruster.get(&"model") as ThrusterModel
	return model.model if model != null else ThrusterModel.Type.STOCK


# An RCS housing of `size` px behind the nozzle (outline included), capped on the exhaust side.
func _draw_rcs_box(size: Vector2, base_color: Color, cap_color: Color) -> void:
	var rect := Rect2(-size.x, -size.y * 0.5, size.x, size.y)
	draw_rect(rect, outline_color)
	draw_rect(rect.grow(-TEXEL), base_color)
	draw_rect(Rect2(-TEXEL, rect.position.y, TEXEL, size.y), cap_color)


# Half the main engine bell's mouth. Every hull drawn in code has engine_exit_half_width.
func _get_exit_half_width() -> float:
	var half_width: Variant = get(&"engine_exit_half_width")
	return float(half_width) if half_width != null else 12.0


# What a main engine model adds over the hull's own bell, which ends at the thruster (x = 0) and
# goes back toward -x. Stock and the Brakeman: nothing here.
func _draw_engine_kit(look: int) -> void:
	var half := _get_exit_half_width()

	match look:
		ThrusterModel.Type.ECON: # Meridian: sky-blue cooling collar and rim
			var collar := Color(0.56, 0.78, 0.91)
			draw_rect(Rect2(-TEXEL * 8.0, -half + TEXEL * 2.0, TEXEL * 2.0, (half - TEXEL * 2.0) * 2.0), collar)
			draw_rect(Rect2(0.0, -half, TEXEL, half * 2.0), collar)
		ThrusterModel.Type.HAMMER: # Garrow: hazard band and yellow rim tabs
			var y := -half + TEXEL

			while y < half - TEXEL:
				var is_yellow := int(floorf((y + half) / (TEXEL * 2.0))) % 2 == 0
				draw_rect(Rect2(-TEXEL * 7.0, y, TEXEL * 2.0, TEXEL * 2.0), stripe_color if is_yellow else stripe_dark_color)
				y += TEXEL * 2.0

			draw_rect(Rect2(-TEXEL * 2.0, -half - TEXEL, TEXEL * 2.0, TEXEL), stripe_color)
			draw_rect(Rect2(-TEXEL * 2.0, half, TEXEL * 2.0, TEXEL), stripe_color)
		ThrusterModel.Type.BREACHER: # CDS: olive extension skirt, scorched lip, stencil mark
			var olive := Color(0.3, 0.32, 0.21)
			var skirt := PackedVector2Array([Vector2(0.0, -half), Vector2(TEXEL * 3.0, -half - TEXEL * 2.0), Vector2(TEXEL * 3.0, half + TEXEL * 2.0), Vector2(0.0, half)])
			draw_colored_polygon(skirt, olive)
			draw_rect(Rect2(TEXEL * 2.0, -half - TEXEL * 2.0, TEXEL, (half + TEXEL * 2.0) * 2.0), Color(0.23, 0.15, 0.09))
			skirt.append(skirt[0])
			draw_polyline(skirt, outline_color, TEXEL)
			draw_rect(Rect2(-TEXEL * 8.0, -TEXEL * 2.0, TEXEL, TEXEL * 3.0), Color(0.85, 0.84, 0.78))
			draw_rect(Rect2(-TEXEL * 6.0, -TEXEL * 2.0, TEXEL * 2.0, TEXEL), Color(0.85, 0.84, 0.78))
		ThrusterModel.Type.ARIA: # Halcyon: champagne rim, violet band, gold pinstripe
			var champagne := Color(0.85, 0.77, 0.6)
			draw_rect(Rect2(-TEXEL * 6.0, -half + TEXEL * 2.0, TEXEL * 4.0, (half - TEXEL * 2.0) * 2.0), Color(0.23, 0.17, 0.31))
			draw_rect(Rect2(-TEXEL * 7.0, -half + TEXEL * 2.0, TEXEL * 0.5, (half - TEXEL * 2.0) * 2.0), champagne)
			draw_rect(Rect2(0.0, -half, TEXEL, half * 2.0), champagne)
		ThrusterModel.Type.ION: # Halcyon: a gridded plate over the mouth, its emitters lit blue
			var plate := Rect2(-TEXEL, -half - TEXEL, TEXEL * 3.0, (half + TEXEL) * 2.0)
			draw_rect(plate.grow(TEXEL), outline_color)
			draw_rect(plate, Color(0.18, 0.16, 0.22))
			draw_rect(Rect2(plate.position.x, plate.position.y, plate.size.x, TEXEL), Color(0.85, 0.77, 0.6))
			draw_rect(Rect2(plate.position.x, plate.end.y - TEXEL, plate.size.x, TEXEL), Color(0.85, 0.77, 0.6))
			var y := -half + TEXEL * 2.0

			while y < half - TEXEL:
				draw_rect(Rect2(0.0, y, TEXEL, TEXEL), Color(0.43, 0.75, 1.0))
				y += TEXEL * 3.0
		ThrusterModel.Type.VECTOR: # Kestrel: cyan gimbal pins on a ring around the bell
			var pin := Color(0.37, 0.83, 0.9)
			draw_rect(Rect2(-TEXEL * 6.0, -half - TEXEL * 2.0, TEXEL, (half + TEXEL * 2.0) * 2.0), outline_color)
			draw_rect(Rect2(-TEXEL * 7.0, -half - TEXEL * 3.0, TEXEL * 3.0, TEXEL * 2.0), pin)
			draw_rect(Rect2(-TEXEL * 7.0, half + TEXEL, TEXEL * 3.0, TEXEL * 2.0), pin)
