class_name KestrelPalette
extends RefCounted

# The Kestrel cockpit's colours: the Vector look of the Kestrel ship menu (VectorSkin), cyan lines
# on black, plus the rufous of the Sparrowhawk's wings for the canopy's ghost reflection.
# Change them here, not in the layers.

const CYAN := Color("46e6ff") # Lines, live readouts
const TEXT := Color("c8f6ff") # Big numbers, names
const DIM := Color("6fb3c0") # Captions, older log lines
const LINE := Color("1c5560") # Unlit tracks and segments, unlit warnings
const GLASS := Color(0.008, 0.055, 0.063) # Behind the key chips
const WARN := Color("ffb347") # Caution, heavy-hit speeds
const BAD := Color("ff5c7a") # Alarm, broken, lethal speeds
const ORE := Color("ffd27a") # Rocks with an ore signal on the radar
const RUFOUS := Color("c8643a") # The ghost reflection
const GLOW := Color(0.275, 0.902, 1.0, 0.16) # Outline drawn under the main readouts
