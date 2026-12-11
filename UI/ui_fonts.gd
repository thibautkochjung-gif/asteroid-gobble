class_name UiFonts
extends RefCounted

# How the game's fonts are rasterized. Small text drawn at a scale (the station's 1280x720 stage
# shrunk to a small screen, a maximized window) came out thin and unevenly spaced.
# Every font in UI/Fonts gets greyscale antialiasing and hinting; proportional fonts get half-pixel
# glyph positions (even spacing), mono fonts whole pixels and full hinting (digits keep their
# shape: no "2" drawn half a pixel off from the "5" next to it).
# LCD subpixel antialiasing was tried and dropped: it only works for text drawn 1:1 on an opaque
# background, and the menus draw text scaled over translucent panels, where it broke glyphs up.
# Settings calls tune() at startup and keeps the fonts, so the changed resources stay the ones
# every preload() and load() gets.
# Station text in Bahnschrift is a SystemFont built by HubStyle: it calls tune_font() on it.
# Thin mono fonts used for figures go through sturdy() as well.

const MONO_PATHS: Array[String] = [
	"res://UI/Fonts/ibm_plex_mono_regular.ttf",
	"res://UI/Fonts/ibm_plex_mono_bold.ttf",
	"res://UI/Fonts/dm_mono_regular.ttf",
]
const STURDY_EMBOLDEN: float = 0.45 # See sturdy()

const FONT_PATHS: Array[String] = [
	"res://UI/Fonts/ibm_plex_mono_regular.ttf",
	"res://UI/Fonts/ibm_plex_mono_bold.ttf",
	"res://UI/Fonts/dm_mono_regular.ttf",
	"res://UI/Fonts/inter_regular.otf",
	"res://UI/Fonts/inter_semibold.otf",
	"res://UI/Fonts/inter_bold.otf",
	"res://UI/Fonts/instrument_serif_regular.ttf",
	"res://UI/Fonts/instrument_serif_italic.ttf",
	"res://UI/Fonts/italiana_regular.ttf",
	"res://UI/Fonts/jura_light.ttf",
	"res://UI/Fonts/jura_medium.ttf",
	"res://UI/Fonts/tektur_medium.ttf",
]


# Returns the fonts, for the caller to hold on to.
static func tune() -> Array[Font]:
	var fonts: Array[Font] = []

	for path in FONT_PATHS:
		var font := load(path) as Font

		if font == null:
			continue

		tune_font(font)
		fonts.append(font)

	return fonts


static func tune_font(font: Font) -> void:
	var file := font as FontFile

	if file != null:
		var is_mono := MONO_PATHS.has(file.resource_path)
		file.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		file.hinting = TextServer.HINTING_NORMAL if is_mono else TextServer.HINTING_LIGHT
		file.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED if is_mono else TextServer.SUBPIXEL_POSITIONING_ONE_HALF
		return

	var system := font as SystemFont

	if system != null:
		system.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		system.hinting = TextServer.HINTING_LIGHT
		system.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_ONE_HALF


# A regular-weight font with its strokes thickened a little. Plex Mono's regular stems are thin:
# with the stage scaled down on a small screen, a 14 px figure's stems fall under a screen pixel
# and digits break up ("2,500" reading as "Z,5OO").
static func sturdy(font: Font) -> Font:
	var variation := FontVariation.new()
	variation.base_font = font
	variation.variation_embolden = STURDY_EMBOLDEN
	return variation
