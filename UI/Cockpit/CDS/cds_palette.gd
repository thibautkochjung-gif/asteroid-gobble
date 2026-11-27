class_name CdsPalette
extends RefCounted

# The CDS cockpit's colours: red gunsight symbology, nothing else. Cautions light up bright,
# alarms fill and blink. Change them here, not in the layers.

const RED := Color("ff3326") # Lines, live readouts
const HOT := Color("ffc2b8") # Big numbers at the peak of an alert
const DIM := Color("961812") # Captions, minor ticks, older log lines, dark keys
const OFF := Color("4a0c08") # Unlit segments and empty ticks
const INK := Color("1e0000") # Text on a filled red box
const SHADE := Color(0.06, 0.0, 0.0, 0.55) # Behind the bottom strip and the boxes
const GLOW := Color(1.0, 0.2, 0.15, 0.22) # Halo drawn under the lines and the big readouts
const EDGE := Color(0.063, 0.0, 0.0, 0.8) # The vignette at the very edge of the screen
