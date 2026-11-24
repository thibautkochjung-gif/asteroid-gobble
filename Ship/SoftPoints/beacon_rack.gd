class_name BeaconRack
extends ItemRack

# Drops beacons: bookmarks that stop where you leave them and show on the map.
# In a real run, the BeaconKeeper asks for a name (and which beacon to switch off past the limit)
# and keeps the spot for later runs. Beacons are bought at undock, like fuel: the rack doesn't
# refill on its own between runs (RunLink takes out the missing ones).

const CAPACITY: int = 3


func _init() -> void:
	footprint = Rect2(0, -10, 8, 20)
	capacity = CAPACITY
	item_mass = 0.5
	launch_speed = 20.0
	item_color = Color(0.4, 1.0, 0.5)


# Puts a beacon that was just launched back in the rack, without a word: the player called off
# the drop.
func take_back(beacon: Beacon) -> void:
	launched.erase(beacon)
	count = mini(count + 1, capacity)
	beacon.queue_free()
	queue_redraw()


func _make_item() -> SpaceProp:
	return Beacon.new()


func _is_my_item(prop: SpaceProp) -> bool:
	return prop is Beacon


func _on_item_launched(item: SpaceProp) -> void:
	var keeper := BeaconKeeper.find(get_tree())

	if keeper == null:
		say("Beacon B%d dropped (test run: lost when the run ends)" % (item as Beacon).number)
		return

	keeper.on_beacon_dropped(item as Beacon, self)


func _on_item_recovered(item: SpaceProp) -> void:
	var keeper := BeaconKeeper.find(get_tree())

	if keeper != null:
		keeper.on_beacon_recovered(item as Beacon)
