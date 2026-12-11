class_name Room
extends Node2D

# Base class for every swappable room.
# ShipRooms installs a room in a slot and hands it a reference to itself (ship_rooms) and the
# slot's size, so a room can reach the hangar or the other rooms without hard-coded
# paths, and one room scene fits any slot. Each room type works out its capacity from its size.
# Rooms draw themselves in code, on a grid of 2 px texels to match the pixel art:
# first the shell (walls, floor), then what's inside (_draw_contents, overridden by each type).
# Condition (ShipLoadout.conditions): a worn room salvaged from a wreck does less. Capacities and
# work speeds that come from the room's size (get_area_texels) shrink with get_performance(), and
# the ore bin, the ammo store and the smelters scale their own numbers the same way. Under
# PartHealth.BROKEN_RATIO the room does nothing. Rooms aren't damaged during a run.

signal contents_changed
@warning_ignore("unused_signal") # Emitted by the room types, not by this base class
signal message(text: String) # For the cockpit terminal (ShipRooms relays it)

enum Type { SMELTER, INGOT_HOLD, FUEL_TANK, AMMO, ORE_BIN, FLASH_SMELTER, RECLAIM_SMELTER, GYRO, FAB_SHOP, ICE_STILL, SOUNDING, REPAIR, SPECIMEN, CACHE_CHUTE, MULE_BAY, GAS_BLADDER } # New types go at the end: scenes store them as numbers

const TYPE_NAMES := {
	Type.SMELTER: "Smelter",
	Type.INGOT_HOLD: "Ingot hold",
	Type.FUEL_TANK: "Fuel tank",
	Type.AMMO: "Ammo store",
	Type.ORE_BIN: "Ore bin",
	Type.FLASH_SMELTER: "Flash smelter",
	Type.RECLAIM_SMELTER: "Reclaim smelter",
	Type.GYRO: "Gyro room",
	Type.FAB_SHOP: "Fab shop",
	Type.ICE_STILL: "Ice still",
	Type.SOUNDING: "Sounding room",
	Type.REPAIR: "Weld shop",
	Type.SPECIMEN: "Specimen room",
	Type.CACHE_CHUTE: "Cache chute",
	Type.MULE_BAY: "Mule bay",
	Type.GAS_BLADDER: "Gas bladder",
}
# Rooms with a hatch to the outside: only for a slot with an opening (RoomSlot.opening)
const NEEDS_OPENING: Array[Type] = [Type.CACHE_CHUTE, Type.MULE_BAY]

const TEXEL: float = 2.0 # One art pixel, in px. Everything is drawn on this grid
const FLOOR_LINE_SPACING: int = 4 # In texels

@export var room_type: Type = Type.INGOT_HOLD

@export_group("Shell")
@export var wall_color: Color = Color(0.42, 0.4, 0.38)
@export var floor_color: Color = Color(0.11, 0.11, 0.13)
@export var floor_line_color: Color = Color(0.16, 0.16, 0.18)

var ship_rooms: ShipRooms # Set by ShipRooms before add_child()
var size: Vector2 = Vector2(34, 48) # Set by ShipRooms before add_child(). In px, centred on the origin
var opening_direction := Vector2.ZERO # Set by ShipRooms: toward the outside of the hull (RoomSlot.get_opening_direction). ZERO: none
var settings_key: String = "" # Set by ShipRooms: where the ship menu saves this room's settings (ShipLoadout.module_settings)
var is_on: bool = true # Rooms with a switch (has_switch) can be turned off in the ship menu. Saved in the settings
var condition: float = 1.0 # Set by ShipRooms before add_child(), from ShipLoadout.conditions
var is_vitrine: bool = false # Set by ShipRooms from RoomSlot.vitrine: a glass case on the outside of the hull. Rooms that care draw it (SpecimenRoom)


func _ready() -> void:
	contents_changed.connect(queue_redraw)


func _draw() -> void:
	_draw_shell()
	_draw_contents()


static func needs_opening(type: int) -> bool:
	return NEEDS_OPENING.has(type)


func get_room_rect() -> Rect2:
	return Rect2(-size * 0.5, size)


# Inside the walls, which are one texel thick.
func get_inner_rect() -> Rect2:
	return get_room_rect().grow(-TEXEL)


# Capacities scale with this. A worn room counts as smaller (get_performance).
func get_area_texels() -> float:
	return size.x * size.y / (TEXEL * TEXEL) * get_performance()


# The room's condition, as an output share: nothing under PartHealth.BROKEN_RATIO.
func get_performance() -> float:
	return 0.0 if condition < PartHealth.BROKEN_RATIO else condition


# 0..1. Each room type overrides it.
func get_fill_ratio() -> float:
	return 0.0


# Where the contents' weight sits, in this room's space. ShipMass uses it for the centre of mass.
func get_contents_center() -> Vector2:
	return Vector2.ZERO


func get_status_text() -> String:
	return ""


# Called right before the room is swapped out: whatever it held is lost.
func clear_contents() -> void:
	pass


# A line for the cockpit terminal, under the cargo lines. Empty: none.
func get_terminal_line() -> String:
	return ""


# --- Settings (ship menu, Modules tab)
# Rooms that work on their own (the fab shop, the ice still, the weld shop) have an on/off switch,
# so the player can choose which one gets the rock. Subclasses add their own settings on top.


func has_switch() -> bool:
	return false


func get_settings() -> Dictionary:
	if has_switch():
		return { "on": is_on }

	return {}


func apply_settings(settings: Dictionary) -> void:
	is_on = settings.get("on", true)


# --- Taking chunks from the hold
# Rooms that take raw chunks (the smelter, the ore bin) override these four.
# The hangar and the grinder only go through them, never through a specific room type.


func takes_chunks() -> bool:
	return false


# Could this room ever take the chunk, if it were empty? A chunk that no room fits is too big:
# the grinder cuts it down.
func fits_chunk(_chunk: Asteroid) -> bool:
	return false


# Can it take the chunk right now?
func can_accept_chunk(_chunk: Asteroid) -> bool:
	return false


# Takes the chunk off the hold. Returns false if it couldn't after all (it's still in the hold).
# Call can_accept_chunk() first.
func receive_chunk(_chunk: Asteroid) -> bool:
	return false


# Walls, then the floor with a line every few texels.
func _draw_shell() -> void:
	var inner := get_inner_rect()
	draw_rect(get_room_rect(), wall_color)
	draw_rect(inner, floor_color)

	var x := inner.position.x + FLOOR_LINE_SPACING * TEXEL - TEXEL

	while x < inner.end.x - TEXEL:
		draw_rect(Rect2(x, inner.position.y, TEXEL, inner.size.y), floor_line_color)
		x += FLOOR_LINE_SPACING * TEXEL


# Each room type draws what it holds here.
func _draw_contents() -> void:
	pass


# Rounds a length to whole texels, so fills keep the pixel-art look.
func snap_texel(value: float) -> float:
	return snappedf(value, TEXEL)
