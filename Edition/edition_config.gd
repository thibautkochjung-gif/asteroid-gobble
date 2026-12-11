class_name EditionConfig
extends Resource

# What a cut-down edition of the game holds (the demo: demo_edition.tres). The full game has no
# config: everything is in. Read through Edition, never directly.
# Lists are allow-lists: a hull or module type left out isn't sold. Modules built into a hull
# (Meridian's trim computer, the Harrier's discombobulator) come with the hull whatever the lists say.

@export var hulls: Array[StringName] = []

@export_group("Modules")
@export var rooms: Array[Room.Type] = []
@export var hardpoints: Array[HardpointWeapon.Type] = []
@export var soft_points: Array[SoftPoint.Type] = []
@export var computers: Array[ComputerModule.Type] = []
@export var grinders: Array[GrinderModel.Type] = []
@export var thrusters: Array[ThrusterModel.Type] = [] # Main engines and RCS sets alike

@export_group("Belt")
@export var max_depth_km: float = 100.0 # The drop map refuses anything deeper. Prospectors' tips stay above it too

@export_group("Systems")
@export var wrecks: bool = false # Wrecks in the fields, wreck tips, salvage on the exchange
@export var gas: bool = false # Gas pockets, gas hearts in giants, gas on the exchange
@export var factories: bool = false # The fabrication deck, factory goods on the exchange
@export var encounters: bool = true # NPCs met in the belt (EncounterDirector)

@export_group("Look")
@export var watermark: String = "DEMO" # Shown in a corner of the screen. Empty = none
