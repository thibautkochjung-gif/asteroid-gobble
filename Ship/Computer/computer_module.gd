class_name ComputerModule
extends Resource

# A ship computer model: what the flight computer (ShipComputer) can do, and how it flies.
# Every ship carries one. basic_computer.tres is the starter; better computers are other
# .tres files of this type with more abilities switched on or sharper tuning.
# Each model is listed in Type and TYPE_PATHS, so the mechanic can sell it and loadouts can save it.

enum Type { BASIC, TRIM, TRAJECTORY }

const TYPE_PATHS := {
	Type.BASIC: "res://Ship/Computer/basic_computer.tres",
	Type.TRIM: "res://Ship/Computer/trim_computer.tres",
	Type.TRAJECTORY: "res://Ship/Computer/trajectory_computer.tres",
}

@export var model: Type = Type.BASIC # Must match this file's entry in TYPE_PATHS
@export var display_name: String = "Basic computer"

@export_group("Abilities")
@export var can_kill_momentum: bool = true # X: speed and spin to zero
@export var can_read_rocks: bool = true # Mouse over a rock: its speed relative to the ship
@export var can_match_velocity: bool = true # F on a hovered rock: the ship takes the rock's speed (not its spin) and points at it
@export var can_settle: bool = true # Speed or spin almost zero: brought to zero automatically
@export var can_auto_trim: bool = false # Movement keys fire balanced burns: forward never spins or strafes, turning never changes the speed
@export var can_predict_trajectory: bool = false # Draws the coasting path, warns of a damaging hit and slows time just before it (TrajectoryComputer)

@export_group("Tuning")
@export var response_time: float = 0.35 # s. Asks to close the gap in about this time. Shorter = harder burns near the goal
@export var settle_speed: float = 8.0 # px/s. Slower drift gets stopped automatically
@export var settle_spin: float = 0.1 # rad/s (about 6°/s). Same, for spin
@export var done_speed: float = 0.3 # px/s. Below this, the speed counts as reached
@export var done_spin: float = 0.004 # rad/s (about 0.2°/s)
@export var face_time: float = 0.6 # s. Match: the nose turns toward the target as if to line up in about this time. Keep above response_time, or it overshoots
@export var face_max_spin: float = 1.5 # rad/s (about 86°/s). Match: the fastest turn toward the target
@export var hover_radius: float = 14.0 # Screen px around the mouse in which a rock counts as hovered
@export_range(0.0, 1.0) var trim_fallback_ratio: float = 0.3 # Auto-trim: if a clean burn gives less than this share of the push the thrusters could give, it settles for the closest burn instead

@export_group("Trajectory")
@export var trajectory_horizon: float = 4.0 # s of coasting shown and checked ahead
@export_range(0.0, 1.0) var warn_hull_share: float = 0.02 # A predicted hit taking at least this share of the hull turns the path red
@export_range(0.05, 1.0) var slow_motion_scale: float = 0.3 # Game speed during slow motion
@export var slow_motion_trigger: float = 1.5 # Game s. Slow motion starts when a damaging hit is closer than this
@export var slow_motion_max_time: float = 4.0 # Real s. Slow motion never lasts longer
@export var slow_motion_cooldown: float = 2.0 # Real s after slow motion before it can start again


static func load_type(type: int) -> ComputerModule:
	return load(TYPE_PATHS[type])
