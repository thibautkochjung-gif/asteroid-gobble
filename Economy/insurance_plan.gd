class_name InsurancePlan
extends Resource

# Cover for one run. The premium is a share of the insured value, paid when undocking. If the ship
# is lost, the payout is a share of the same value. Cargo is never covered.
# Repairs: when the ship comes back, the insurer's mechanics repair it for free if it's still at
# repairs_from or better. Below that, the player pays to get it back to repairs_from and the
# insurer does the rest (GameState.get_repair_cost()).

@export var display_name: String = "None"
@export_multiline var description: String = ""
@export_range(0.0, 1.0) var premium_ratio: float = 0.0
@export_range(0.0, 1.0) var payout_ratio: float = 0.0
@export var covers_modules: bool = false # false: the hull only
@export var covers_repairs: bool = false
@export_range(0.0, 1.0) var repairs_from: float = 1.0 # Hull ratio from which repairs are free
