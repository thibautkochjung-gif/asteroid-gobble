@tool
class_name RoomSlot
extends Marker2D

# Where a room goes, and how big it is. ShipRooms hands the size to the room it installs here,
# and the room works out its capacity from it: a bigger slot means a bigger hold, tank or chamber.
# In px, centred on this marker. Keep both numbers even: the art is drawn on 2 px texels.
# The hull (ShipHull) is drawn around the slots, so resizing a slot reshapes the hull too.
# In the editor, the slot draws its outline so the layout can be seen without running the game.
# opening: the side of the slot that is on the outside of the hull, if any. Rooms that send things
# out through their own hatch (the cache chute, the mule bay) only fit a slot with an opening, and
# draw their hatch on that side. Set by hand: the hull art around the slots varies too much to
# work it out.

enum Opening { NONE, LEFT, RIGHT, REAR, FRONT } # LEFT = -y, RIGHT = +y, REAR = -x, FRONT = +x in the ship's space

@export var size: Vector2 = Vector2(34, 48):
	set(value):
		size = value
		queue_redraw()

@export var opening: Opening = Opening.NONE:
	set(value):
		opening = value
		queue_redraw()
@export var fixed: bool = false # Built into the hull: the room the hull comes with stays, the mechanic can't swap or sell it
@export var vitrine: bool = false # Under glass on the outside of the hull (the Curator's leaves): the room draws as a glass case (Room.is_vitrine)
@export var editor_outline_color: Color = Color(0.4, 0.9, 1.0, 0.7)


func _draw() -> void:
	if not Engine.is_editor_hint():
		return

	draw_rect(Rect2(-size * 0.5, size), editor_outline_color, false, 1.0)

	if opening != Opening.NONE:
		var direction := get_opening_direction()
		var tip := direction * (size * 0.5).dot(direction.abs())
		draw_line(tip - direction.orthogonal() * 6.0, tip + direction.orthogonal() * 6.0, editor_outline_color, 3.0)


# Unit vector toward the outside, in the slot's (and the ship's) space. ZERO without an opening.
func get_opening_direction() -> Vector2:
	match opening:
		Opening.LEFT:
			return Vector2.UP
		Opening.RIGHT:
			return Vector2.DOWN
		Opening.REAR:
			return Vector2.LEFT
		Opening.FRONT:
			return Vector2.RIGHT

	return Vector2.ZERO
