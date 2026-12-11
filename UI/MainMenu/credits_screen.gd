class_name CreditsScreen
extends HubFrame

# The main menu's credits: who made the game, the music, the fonts, then Godot Engine's license
# and the licenses of the third-party code inside the engine, which the engine's MIT license asks
# every game to carry. Those come from the engine itself (Engine.get_license_text(),
# get_copyright_info(), get_license_info()), so they match the engine the game was built with.
# One scroll for everything.

const LIST_WIDTH: float = 560.0
const LIST_HEIGHT: float = 440.0
const MUSIC: Array[String] = [
	"Goose ninja",
	"lowenergygirl",
	"Kosmo Cat",
	"RUSTED MUSIC STUDIO Music & Assets",
	"Gregorio Allegri · Trinity College",
]
const FONTS: Array[String] = ["Inter", "IBM Plex Mono", "DM Mono", "Tektur", "Jura", "Instrument Serif", "Italiana"]


func _init() -> void:
	super("CREDITS", "Asteroid Gobble", true)

	var scroll := HubStyle.scroll(LIST_HEIGHT)
	content.add_child(scroll)

	var list := VBoxContainer.new()
	list.custom_minimum_size.x = LIST_WIDTH
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 6)
	scroll.add_child(list)

	_heading(list, "Design, programming and art")
	list.add_child(HubStyle.strong("Thibaut Koch", HubStyle.HEADING_SIZE))

	_heading(list, "Music")

	for artist in MUSIC:
		list.add_child(HubStyle.label(artist))

	_heading(list, "Fonts")
	_text(list, ", ".join(FONTS) + ", under the SIL Open Font License.", HubStyle.BODY_SIZE, HubStyle.TEXT)

	_heading(list, "Made with Godot Engine")
	list.add_child(HubStyle.label("godotengine.org/license"))
	_text(list, Engine.get_license_text(), HubStyle.SMALL_SIZE, HubStyle.MUTED)

	_heading(list, "Third-party components in Godot")

	for component: Dictionary in Engine.get_copyright_info():
		list.add_child(HubStyle.label(component.name, HubStyle.SMALL_SIZE, HubStyle.TEXT))

		for part: Dictionary in component.parts:
			var notice := "\n".join(PackedStringArray(part.copyright))
			_text(list, "%s\nLicense: %s" % [notice, part.license], HubStyle.SMALL_SIZE, HubStyle.MUTED)

	_heading(list, "Licenses")
	var licenses := Engine.get_license_info()

	for license_name: String in licenses:
		list.add_child(HubStyle.label(license_name, HubStyle.SMALL_SIZE, HubStyle.TEXT))
		_text(list, licenses[license_name], HubStyle.SMALL_SIZE, HubStyle.MUTED)


func _heading(list: VBoxContainer, text: String) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = 10.0
	list.add_child(gap)
	list.add_child(HubStyle.caption(text, HubStyle.LINE))


func _text(list: VBoxContainer, text: String, font_size: int, color: Color) -> void:
	var label := HubStyle.label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(label)
