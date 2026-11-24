class_name MeridianPalette
extends RefCounted

# The Meridian cockpit's colours: the hull's two-tone paint (pale bow, slate stern, navy
# pinstripe) and sky blue for whatever is live. Same values as the ship menu's Meridian skin
# (MeridianSkin), so the cockpit and the J menu read as one product. Change them here, not in the widgets.

const BAND := Color("b9cad8") # Pale bow: the lip around every panel
const NAVY := Color("1c3756") # Pinstripe under the lip
const BODY := Color("2a3743") # Slate stern: the panels
const DEEP := Color("1d2731") # Recesses, switch tracks
const RAISED := Color("3a4957") # Unlit keys
const GLASS := Color("0b141c") # Screens
const TRACK := Color("16202a") # Empty part of a bar
const SKY := Color("8fb5d2") # Live: ready keys, bars, the radar
const SKY_LIT := Color("bfe0f5") # Pressed, newest message
const INK := Color("14273a") # Text on pale or sky fills
const INK_SOFT := Color("2b4157")
const TEXT := Color("e6eef4")
const DIM := Color("a2b5c5") # Captions
const DIMMER := Color("6d8293") # Unlit text
const OFF := Color("23303c") # Unlit chip
const GREEN := Color("7fd3a8") # Working (smelter running, module engaged)
const WARN := Color("e0ad62") # Caution
const BAD := Color("e8806a") # Alarm, broken
const SHADOW := Color(0.0, 0.0, 0.0, 0.6)
