class_name DropQuote
extends RefCounted

# What a drop point costs, and how the player gets there: the mothership carries them along its
# route to the nearest point (the hop), then a transfer takes them to the drop point.
#   drop fee = line fare (flat, then quadratic in depth) × transfer multiplier (1 + transfer_per_km × km off the line)
# The nearest leg is always the cheaper one: the fare only depends on the drop point's depth.
# A drop at a beacon (create_for_beacon) is the line fare alone: the mothership goes where the
# beacon is, wherever its route runs this time. Its field has its own seed, off today's map.

var point := Vector2.ZERO # km in the belt
var depth: float = 0.0 # km
var hop: BeltRoute.Hop # Null for a beacon drop
var beacon: BeaconRecord # Null for a drop on the map
var fare: float = 0.0 # Credits, before the transfer
var multiplier: float = 1.0
var fee: int = 0 # Credits, all in


static func create(route: BeltRoute, km: Vector2) -> DropQuote:
	var quote := DropQuote.new()
	quote.point = km
	quote.depth = maxf(km.x, 0.0)
	quote.hop = route.get_hop(km)
	quote.fare = get_fare(quote.depth)
	quote.multiplier = get_multiplier(quote.hop.distance)
	quote.fee = roundi(quote.fare * quote.multiplier)
	return quote


static func create_for_beacon(record: BeaconRecord) -> DropQuote:
	var quote := DropQuote.new()
	quote.beacon = record
	quote.point = record.get_km()
	quote.depth = record.get_depth()
	quote.fare = get_fare(quote.depth)
	quote.fee = roundi(quote.fare)
	return quote


# The line fare at this depth: drop_fare_top over the shallow part of the belt
# (drop_fare_flat_share of the reference depth), then quadratic up to drop_fare_reference at the
# reference depth. Past it, the same slope plus a gentler square, up to drop_fare_bottom at the far edge.
static func get_fare(at_depth: float) -> float:
	var economy := GameState.ECONOMY
	var belt := economy.belt
	var reference_km := belt.reference_depth_km
	var flat_depth := reference_km * economy.drop_fare_flat_share
	var depth_km := clampf(at_depth, 0.0, belt.depth_km)

	if depth_km <= flat_depth or flat_depth >= reference_km:
		return economy.drop_fare_top

	var rise := economy.drop_fare_reference - economy.drop_fare_top
	var ramp := reference_km - flat_depth

	if depth_km <= reference_km:
		var past := (depth_km - flat_depth) / ramp
		return economy.drop_fare_top + rise * past * past

	# Slope at the reference depth, so the curve doesn't kink there.
	var slope := 2.0 * rise / ramp
	var beyond := depth_km - reference_km
	var span := belt.depth_km - reference_km
	var curve := maxf((economy.drop_fare_bottom - economy.drop_fare_reference - slope * span) / (span * span), 0.0)
	return economy.drop_fare_reference + slope * beyond + curve * beyond * beyond


static func get_multiplier(distance: float) -> float:
	return 1.0 + GameState.ECONOMY.transfer_per_km * distance


func get_leg_text() -> String:
	if hop == null:
		return "beacon drop"

	return "outbound, heading deeper" if hop.leg == BeltRoute.Leg.OUTBOUND else "return leg, heading home"
