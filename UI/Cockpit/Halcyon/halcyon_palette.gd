class_name HalcyonPalette
extends RefCounted

# The Halcyon cockpit's colours: rose gold on black onyx. The metal itself lives in the art
# (UI/Cockpit/Halcyon/Art); these are for what the game draws on top. Change them here.

const METAL := Color("ecbaa0") # Rose gold lettering and live marks
const METAL_HIGH := Color("ffeee2") # Highlights, lit lamps
const METAL_DARK := Color("7a4434") # Engraving, shadows under metal lettering
const SHADOW := Color(0.0, 0.0, 0.0, 0.75)
const ONYX := Color("040206") # Empty tracks
const TEXT := Color("f5ecd6") # Live text
const DIM := Color("b09cbc") # Captions, things switched off
const LAMP_OFF := Color("3c284c")
const ROSE := Color("ec9678") # Caution: gauge fills, the heavy-hit zone
const ROSE_GLOW := Color(0.93, 0.59, 0.47, 0.35)
const CRIMSON := Color("d02a48") # Alarm, the lethal zone
const LOG_OLD := Color("9c8a63") # Older log lines
const GLASS := Color(0.016, 0.008, 0.024, 0.85) # Behind contracts
