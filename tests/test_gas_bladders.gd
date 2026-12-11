@tool
extends McpTestSuite

# One gas per gas bladder (GasBladderRoom, ShipRooms.store_gas): a second kind spoils a bladder into
# mixed gas, only when no other bladder can take it.


func suite_name() -> String:
	return "gas_bladders"


func _make_rooms(capacities: Array) -> ShipRooms:
	var ship_rooms := ShipRooms.new()
	track(ship_rooms)
	var list: Array[Room] = []

	for capacity in capacities:
		var bladder := GasBladderRoom.new()
		track(bladder)
		bladder.capacity = capacity
		list.append(bladder)

	ship_rooms.rooms.assign(list)
	return ship_rooms


func test_each_gas_gets_its_own_bladder() -> void:
	var ship_rooms := _make_rooms([100.0, 100.0])
	ship_rooms.store_gas(CellMaterials.Id.METHANE, 30.0)
	ship_rooms.store_gas(CellMaterials.Id.HELIUM_3, 20.0)
	ship_rooms.store_gas(CellMaterials.Id.METHANE, 10.0)
	var first := ship_rooms.rooms[0] as GasBladderRoom
	var second := ship_rooms.rooms[1] as GasBladderRoom
	assert_true(first.holds_only(CellMaterials.Id.METHANE), "methane stays together")
	assert_eq(first.get_units(), 40.0)
	assert_true(second.holds_only(CellMaterials.Id.HELIUM_3), "helium-3 in the empty bladder")


func test_third_gas_spoils_the_cheapest_load() -> void:
	var ship_rooms := _make_rooms([100.0, 100.0])
	ship_rooms.store_gas(CellMaterials.Id.METHANE, 30.0)
	ship_rooms.store_gas(CellMaterials.Id.HELIUM_3, 20.0)
	var stored := ship_rooms.store_gas(CellMaterials.Id.VITRIOL, 5.0)
	var first := ship_rooms.rooms[0] as GasBladderRoom
	var second := ship_rooms.rooms[1] as GasBladderRoom
	assert_eq(stored, 5.0, "the gas still finds room")
	assert_true(first.is_mixed(), "the methane bladder (cheapest load) is spoiled")
	assert_eq(first.get_units(), 35.0)
	assert_true(second.holds_only(CellMaterials.Id.HELIUM_3), "helium-3 untouched")


func test_mixed_bladder_takes_more_before_spoiling_another() -> void:
	var ship_rooms := _make_rooms([100.0, 100.0])
	ship_rooms.store_gas(CellMaterials.Id.METHANE, 30.0)
	ship_rooms.store_gas(CellMaterials.Id.HELIUM_3, 20.0)
	ship_rooms.store_gas(CellMaterials.Id.VITRIOL, 5.0)
	ship_rooms.store_gas(CellMaterials.Id.VITRIOL, 5.0)
	assert_true((ship_rooms.rooms[1] as GasBladderRoom).holds_only(CellMaterials.Id.HELIUM_3))
	assert_eq((ship_rooms.rooms[0] as GasBladderRoom).get_units(), 40.0)


func test_full_bladders_take_nothing() -> void:
	var ship_rooms := _make_rooms([10.0])
	ship_rooms.store_gas(CellMaterials.Id.METHANE, 10.0)
	assert_eq(ship_rooms.store_gas(CellMaterials.Id.HELIUM_3, 5.0), 0.0)
	assert_true((ship_rooms.rooms[0] as GasBladderRoom).holds_only(CellMaterials.Id.METHANE), "a full bladder isn't spoiled")


func test_no_column_aboard_yet() -> void:
	assert_false(_make_rooms([10.0]).separates_gases())
