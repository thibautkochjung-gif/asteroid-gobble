extends Node

# Run this scene (F6): checks the smelter's water tank (SmelterRoom: water, fills_reservoir) and where
# ice goes (ShipRooms.store_loose_cell). Prints each check, then a count of failures.

const SMELTER_SCENE := "res://Ship/Modules/smelter_room.tscn"

var _failures: int = 0


func _ready() -> void:
	await get_tree().create_timer(20.0).timeout # Lets the log capture attach first (it can take a while)
	var rooms := ShipRooms.new()
	add_child(rooms)
	var smelter: SmelterRoom = load(SMELTER_SCENE).instantiate()
	smelter.ship_rooms = rooms
	smelter.size = Vector2(34, 48)
	rooms.rooms.assign([smelter])
	add_child(smelter)

	print("smelter_water_check: built")
	_expect(not smelter.accepts_material(CellMaterials.Id.WATER_ICE), "ice is never smelted")
	_expect(smelter.water == 0.0, "the tank starts empty")
	print("smelter_water_check: storing iron")
	_expect(not rooms.store_loose_cell(CellMaterials.Id.IRON, CellMaterials.Id.IRON), "dry tank: nothing melts")
	_expect(rooms.store_loose_cell(CellMaterials.Id.WATER_ICE, CellMaterials.Id.IRON), "a loose ice cell goes in the tank")
	_expect(is_equal_approx(smelter.water, 1.0), "one ice cell of water")

	var poured := 0

	for i in 20:
		if rooms.store_loose_cell(CellMaterials.Id.IRON, CellMaterials.Id.IRON):
			poured += 1

	_expect(poured == 10, "one ice cell melts ten cells (got %d)" % poured)

	var capacity := smelter.get_reservoir_capacity()
	print("smelter_water_check: tank holds %d ice cells, pool %d cells" % [capacity, smelter.get_capacity_cells()])

	while smelter.wants_water():
		smelter.store_water_cell()

	_expect(is_equal_approx(smelter.water, capacity), "fills up to its capacity")
	_expect(not rooms.store_loose_cell(CellMaterials.Id.WATER_ICE, CellMaterials.Id.IRON), "full tank, no other use: the ice has nowhere to go")
	_expect(not rooms.has_other_water_use(), "no ice still or ore bin aboard")

	smelter.water = 0.0
	smelter.fills_reservoir = false
	_expect(not rooms.smelters_want_water(), "filling off: the tank wants nothing")
	_expect(not rooms.store_loose_cell(CellMaterials.Id.WATER_ICE, CellMaterials.Id.IRON), "filling off: no ice taken")

	smelter.fills_reservoir = true
	smelter.apply_settings({ "skipped": [CellMaterials.Id.WATER_ICE, CellMaterials.Id.IRON], "fill_water": false })
	_expect(not smelter.fills_reservoir, "the filling switch is saved")
	_expect(smelter.skipped_materials == [CellMaterials.Id.IRON], "old saves lose their ice line")

	print("smelter_water_check: done, %d failure(s)" % _failures)

	# Shown big, the tank 60 % full, so its look can be checked on screen.
	smelter.position = Vector2(500, 450)
	smelter.scale = Vector2(8, 8)
	smelter.fills_reservoir = true
	smelter.water = smelter.get_reservoir_capacity() * 0.6
	smelter.queue_redraw()


func _expect(condition: bool, what: String) -> void:
	if not condition:
		_failures += 1

	print("smelter_water_check: %s %s" % ["ok  " if condition else "FAIL", what])
