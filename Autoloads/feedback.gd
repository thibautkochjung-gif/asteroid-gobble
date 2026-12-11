extends Node

# Player feedback, as in Subnautica. The "feedback" action (F2), or the "Send feedback" buttons of
# the pause menu and the main menu, open a form (FeedbackForm). The report goes to a Discord channel
# through a webhook, with what led up to it:
# - a screenshot of the game as it was: taken when F2 was pressed, or when the pause menu opened
#   (remember_screen()), so the menus aren't in it
# - the recent events (log_event()): scene changes, runs, loads, station screens and purchases,
#   everything the cockpit terminal printed, encounters, errors and warnings
# - the console's last lines (prints, warnings, errors), caught by a Logger
# - the game as it stands: the save as it is in memory, the run, the ship, the settings
# - the game's version and the player's system (OS, CPU, GPU)
# The player can leave out the screenshot and the game data. The version and the system always go.
# Nothing names the player: the save's name is left out. Reports from the same install share a
# random tester id (user://feedback/tester_id.txt), so several reports from one person can be grouped.
# No webhook yet (WEBHOOK_URL empty): reports are written to user://feedback/reports/ instead.
# A report that can't be sent (no network, Discord down) waits in user://feedback/outbox/ and goes
# at the next launch.
# The webhook's address ships with the game: anyone who digs it out can post to the channel.
# If that happens, delete the webhook in Discord and make a new one.
# Autoload: Feedback. Its form (layer 110) shows over the pause menu (100).

signal form_closed

const WEBHOOK_URL: String = "" # TODO: the Discord webhook. Empty: reports are kept on this computer
const FOLDER: String = "user://feedback"
const REPORTS_FOLDER: String = "user://feedback/reports"
const OUTBOX_FOLDER: String = "user://feedback/outbox"
const TESTER_ID_PATH: String = "user://feedback/tester_id.txt"
const MAX_EVENTS: int = 400
const MAX_SHOT_WIDTH: int = 1600 # px. Wider screenshots are scaled down
const SHOT_QUALITY: float = 0.85 # JPEG
const SEND_TIMEOUT: float = 30.0 # s
const MAX_UPLOAD_BYTES: int = 9_500_000 # Discord takes 10 MB per message without boosts
const MAX_MESSAGE_LENGTH: int = 4000 # Characters. Discord's embed text stops at 4096
const BOT_NAME: String = "Asteroid Gobble feedback"
const MOODS: Array[String] = ["Loving it", "Good", "Meh", "Frustrated"]
const MOOD_COLORS: Array[int] = [0x9ed67a, 0xc8f0a8, 0xf2c75c, 0xf08a5c] # The embed's stripe, by mood
const CATEGORIES: Array[String] = ["Bug", "Idea", "Balance", "Other"]

var _events: Array[Dictionary] = [] # Oldest first. { "t", "scene", "kind", "details" }
var _console := ConsoleCatcher.new()
var _remembered_shot: Image
var _form: FeedbackForm
var _pending: Dictionary = {} # What was captured when the form opened: "shot", "context", "events", "console", "save"
var _tester_id: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	OS.add_logger(_console)
	_tester_id = _load_tester_id()
	get_tree().scene_changed.connect(_on_scene_changed)
	log_event("launch", "%s, %s" % [_get_version_text(), OS.get_name()])

	if not WEBHOOK_URL.is_empty():
		_send_outbox.call_deferred()


func _exit_tree() -> void:
	OS.remove_logger(_console)


func _unhandled_input(event: InputEvent) -> void:
	if _form == null and event.is_action_pressed(&"feedback"):
		open_form()
		get_viewport().set_input_as_handled()


# --- Event log


# A line in the trail of events sent with a report. `kind`: a short tag ("run_start", "sold").
# `details`: anything that helps, in plain words.
# The same event twice in a row counts up instead of taking another line.
func log_event(kind: String, details: String = "") -> void:
	if not _events.is_empty() and _events.back().kind == kind and _events.back().details == details:
		_events.back().count = _events.back().get("count", 1) + 1
		_events.back().t = _now()
		return

	_events.append({ "t": _now(), "scene": _get_scene_name(), "kind": kind, "details": details })

	if _events.size() > MAX_EVENTS:
		_events.pop_front()


func _on_scene_changed() -> void:
	log_event("scene", _get_scene_name())


# Events and errors together, by time.
func _get_trail() -> Array[Dictionary]:
	var trail: Array[Dictionary] = _events.duplicate(true)
	trail.append_array(_console.get_errors())
	trail.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	return trail


# --- Screenshots


# The pause menu calls this as it opens: the frame on screen is still the game's.
func remember_screen() -> void:
	_remembered_shot = _grab_screen()


func forget_screen() -> void:
	_remembered_shot = null


func _grab_screen() -> Image:
	var texture := get_viewport().get_texture()

	if texture == null:
		return null

	var image := texture.get_image()

	if image == null or image.is_empty():
		return null

	if image.get_width() > MAX_SHOT_WIDTH:
		var height := roundi(image.get_height() * float(MAX_SHOT_WIDTH) / image.get_width())
		image.resize(MAX_SHOT_WIDTH, height, Image.INTERPOLATE_BILINEAR)

	return image


# --- The form


# Everything is captured now, as the game is when the player asks: the form can stay open a while.
func open_form() -> void:
	if _form != null:
		return

	log_event("feedback_opened")
	var shot := _remembered_shot if _remembered_shot != null else _grab_screen()
	_pending = {
		"shot": shot,
		"context": _make_context(),
		"events": _get_trail(),
		"console": _console.get_lines(),
		"save": _get_save_snapshot(),
	}

	_form = FeedbackForm.new(shot, WEBHOOK_URL.is_empty())
	_form.submitted.connect(_on_submitted)
	_form.closed.connect(_on_form_closed)
	add_child(_form)


func is_form_open() -> bool:
	return _form != null


func _on_form_closed() -> void:
	_form = null
	_pending = {}
	form_closed.emit()


func _on_submitted(mood: int, category: int, message: String, with_shot: bool, with_data: bool) -> void:
	var report := _make_report(mood, category, message, with_data)
	var files := _make_files(report, with_shot, with_data)

	if WEBHOOK_URL.is_empty():
		var folder := _write_locally(report.report.id, files)
		_form.show_result(true, "Saved on this computer: no server is set up yet.", folder)
		return

	var boundary := "----AsteroidGobble%d" % randi()
	var body := _make_body(boundary, _make_payload(report, files.has("screenshot.jpg")), files)

	if body.size() > MAX_UPLOAD_BYTES and files.has("save.json"):
		files.erase("save.json") # The biggest part, and the easiest to do without
		body = _make_body(boundary, _make_payload(report, files.has("screenshot.jpg")), files)

	var is_sent: bool = await _post(boundary, body)

	if is_sent:
		log_event("feedback_sent", report.report.id)
	else:
		_queue(boundary, body)

	if _form != null:
		var text := "Sent. Thank you!" if is_sent else "Couldn't reach the server. It will be sent the next time you start the game."
		_form.show_result(is_sent, text, "")


# --- The report


func _make_report(mood: int, category: int, message: String, with_data: bool) -> Dictionary:
	var context: Dictionary = _pending.context
	var report := {
		"report": {
			"id": _make_report_id(),
			"tester": _tester_id,
			"mood": MOODS[mood] if mood >= 0 else "",
			"category": CATEGORIES[category] if category >= 0 else "",
			"message": message,
			"sent_at": Time.get_datetime_string_from_system(true) + "Z",
		},
		"game": context.game,
		"system": context.system,
	}

	if with_data:
		report.place = context.place
		report.run = context.run
		report.settings = context.settings
		report.events = _pending.events

	return report


# File name -> bytes.
func _make_files(report: Dictionary, with_shot: bool, with_data: bool) -> Dictionary:
	var files := {}
	files["report.json"] = JSON.stringify(report, "\t").to_utf8_buffer()
	var shot: Image = _pending.shot

	if with_shot and shot != null:
		files["screenshot.jpg"] = shot.save_jpg_to_buffer(SHOT_QUALITY)

	if with_data:
		files["console.txt"] = "\n".join(_pending.console).to_utf8_buffer()

		if not _pending.save.is_empty():
			files["save.json"] = JSON.stringify(_pending.save, "\t").to_utf8_buffer()

	return files


func _make_context() -> Dictionary:
	var window := DisplayServer.window_get_size()
	var screen := DisplayServer.screen_get_size()

	return {
		"game": {
			"version": _get_version_text(),
			"edition": Edition.get_edition_name(),
			"debug_build": OS.is_debug_build(),
			"save_version": GameState.SAVE_VERSION,
		},
		"system": {
			"os": "%s %s" % [OS.get_name(), OS.get_version()],
			"locale": OS.get_locale(),
			"cpu": "%s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()],
			"gpu": RenderingServer.get_video_adapter_name(),
			"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
			"graphics_api": RenderingServer.get_video_adapter_api_version(),
			"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")),
			"window": "%dx%d" % [window.x, window.y],
			"screen": "%dx%d" % [screen.x, screen.y],
			"fps": Engine.get_frames_per_second(),
			"memory_mb": roundi(OS.get_static_memory_usage() / 1048576.0),
		},
		"place": {
			"scene": _get_scene_name(),
			"where": _get_place_text(),
			"in_run": GameState.is_run_active,
			"save_play_time_min": roundf(GameState.play_time / 60.0),
			"session_time_min": roundf(_now() / 60.0),
			"berth": GameState.berth + 1,
		},
		"run": _get_run_info(),
		"settings": _get_settings(),
	}


# The ship in the field: where it is, how it's doing. Empty away from the field.
func _get_run_info() -> Dictionary:
	var scene := get_tree().current_scene
	var run_link := scene.get_node_or_null(^"RunLink") as RunLink if scene != null else null

	if run_link == null:
		return {}

	var info := {
		"test_run": not GameState.is_run_active,
		"run_number": GameState.run_count,
		"place": GameState.get_run_place_text(),
		"run_seed": GameState.run_seed,
		"field_seed": GameState.run_field_seed,
		"ore_aboard_units": roundf(run_link.get_ore_units()),
		"ending": run_link.is_ending(),
	}

	if run_link.ship_damage != null:
		info.hull = snappedf(run_link.ship_damage.get_hull_ratio(), 0.01)

	if run_link.ship_rooms != null and run_link.ship_rooms.get_fuel_capacity() > 0.0:
		info.fuel = snappedf(run_link.ship_rooms.get_fuel() / run_link.ship_rooms.get_fuel_capacity(), 0.01)

	var ship := scene.get_node_or_null(^"Player") as Node2D

	if ship != null:
		info.ship_position = "%.0f, %.0f" % [ship.global_position.x, ship.global_position.y]
		info.ship_rotation_deg = roundf(ship.global_rotation_degrees)
		var velocity: Variant = ship.get(&"linear_velocity")

		if velocity is Vector2:
			info.ship_velocity = "%.0f, %.0f" % [velocity.x, velocity.y]
			info.ship_speed = roundf(velocity.length())

	return info


func _get_settings() -> Dictionary:
	var result := {}

	for key in Settings.DEFAULTS:
		result[key] = Settings.get(key)

	return result


# The save as it stands in memory, without its name (the player may have used theirs).
# Empty on the title screen, with no game loaded.
func _get_save_snapshot() -> Dictionary:
	if GameState.berth < 0:
		return {}

	var data := GameState.get_save_data()
	data.erase("name")
	return data


func _get_place_text() -> String:
	var scene := get_tree().current_scene

	if scene == null:
		return ""

	match scene.scene_file_path:
		GameState.TITLE_SCENE:
			return "Main menu"
		GameState.HUB_SCENE:
			return "Station"
		GameState.FIELD_SCENE:
			return GameState.get_run_place_text()

	return _get_scene_name()


# --- Discord


# The message: an embed with the player's text, the screenshot under it, the files attached.
func _make_payload(report: Dictionary, has_shot: bool) -> Dictionary:
	var info: Dictionary = report.report
	var title_parts: Array[String] = []

	for part: String in [info.category, info.mood]:
		if not part.is_empty():
			title_parts.append(part)

	var message: String = info.message
	var system: Dictionary = report.system
	var place: Dictionary = report.get("place", {})
	var mood_index := MOODS.find(info.mood)

	var embed := {
		"title": " · ".join(title_parts) if not title_parts.is_empty() else "Feedback",
		"description": message.left(MAX_MESSAGE_LENGTH) if not message.is_empty() else "(no message)",
		"color": MOOD_COLORS[mood_index] if mood_index >= 0 else 0x9ea597,
		"fields": [
			{ "name": "Version", "value": "%s · %s" % [report.game.version, report.game.edition], "inline": true },
			{ "name": "Where", "value": _or_dash(place.get("where", "")), "inline": true },
			{ "name": "Tester", "value": info.tester, "inline": true },
			{ "name": "System", "value": "%s · %s" % [system.os, system.gpu], "inline": false },
		],
		"footer": { "text": info.id },
		"timestamp": info.sent_at,
	}

	if has_shot:
		embed.image = { "url": "attachment://screenshot.jpg" }

	return { "username": BOT_NAME, "embeds": [embed] }


func _make_body(boundary: String, payload: Dictionary, files: Dictionary) -> PackedByteArray:
	var body := PackedByteArray()
	_add_part(body, boundary, "payload_json", "", "application/json", JSON.stringify(payload).to_utf8_buffer())
	var index := 0

	for file_name: String in files:
		var type := "image/jpeg" if file_name.ends_with(".jpg") else "application/json" if file_name.ends_with(".json") else "text/plain"
		_add_part(body, boundary, "files[%d]" % index, file_name, type, files[file_name])
		index += 1

	body.append_array(("--%s--\r\n" % boundary).to_utf8_buffer())
	return body


func _add_part(body: PackedByteArray, boundary: String, field: String, file_name: String, type: String, data: PackedByteArray) -> void:
	var head := "--%s\r\nContent-Disposition: form-data; name=\"%s\"" % [boundary, field]

	if not file_name.is_empty():
		head += "; filename=\"%s\"" % file_name

	head += "\r\nContent-Type: %s\r\n\r\n" % type
	body.append_array(head.to_utf8_buffer())
	body.append_array(data)
	body.append_array("\r\n".to_utf8_buffer())


# True once Discord took it.
func _post(boundary: String, body: PackedByteArray) -> bool:
	var request := HTTPRequest.new()
	request.timeout = SEND_TIMEOUT
	request.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(request)
	var headers := PackedStringArray(["Content-Type: multipart/form-data; boundary=" + boundary])
	var error := request.request_raw(WEBHOOK_URL, headers, HTTPClient.METHOD_POST, body)

	if error != OK:
		request.queue_free()
		return false

	var result: Array = await request.request_completed
	request.queue_free()
	var code: int = result[1]
	return result[0] == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300


# --- Outbox and local copies


func _queue(boundary: String, body: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(OUTBOX_FOLDER)
	var file := FileAccess.open("%s/%s.report" % [OUTBOX_FOLDER, _make_report_id()], FileAccess.WRITE)

	if file == null:
		return

	file.store_var({ "boundary": boundary, "body": body })


# One by one, oldest first. Stops at the first failure: the network is likely still down.
func _send_outbox() -> void:
	if not DirAccess.dir_exists_absolute(OUTBOX_FOLDER):
		return

	var names := DirAccess.get_files_at(OUTBOX_FOLDER)
	names.sort()

	for file_name in names:
		var path := "%s/%s" % [OUTBOX_FOLDER, file_name]
		var file := FileAccess.open(path, FileAccess.READ)

		if file == null:
			continue

		var data: Variant = file.get_var()
		file.close()

		if not data is Dictionary or not data.has("boundary") or not data.has("body"):
			DirAccess.remove_absolute(path) # Unreadable: it will never go
			continue

		var is_sent: bool = await _post(data.boundary, data.body)

		if not is_sent:
			return

		DirAccess.remove_absolute(path)


# Returns the folder, as a path the system can open.
func _write_locally(report_id: String, files: Dictionary) -> String:
	var folder := "%s/%s" % [REPORTS_FOLDER, report_id]
	DirAccess.make_dir_recursive_absolute(folder)

	for file_name: String in files:
		var file := FileAccess.open("%s/%s" % [folder, file_name], FileAccess.WRITE)

		if file != null:
			file.store_buffer(files[file_name])

	log_event("feedback_saved", report_id)
	return ProjectSettings.globalize_path(folder)


# --- Helpers


func _load_tester_id() -> String:
	if FileAccess.file_exists(TESTER_ID_PATH):
		var saved := FileAccess.get_file_as_string(TESTER_ID_PATH).strip_edges()

		if not saved.is_empty():
			return saved

	var made := "%08x" % (randi() & 0x7fffffff)
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var file := FileAccess.open(TESTER_ID_PATH, FileAccess.WRITE)

	if file != null:
		file.store_string(made)

	return made


# "2026-12-08_12-16-03_4f2a": sorts by date, and two reports in the same second don't clash.
func _make_report_id() -> String:
	var stamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	return "%s_%04x" % [stamp, randi() % 0x10000]


func _get_version_text() -> String:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	var build := "debug" if OS.is_debug_build() else "release"
	return "%s (%s)" % [version, build] if not version.is_empty() else build


func _get_scene_name() -> String:
	var scene := get_tree().current_scene if is_inside_tree() else null
	return scene.scene_file_path.get_file().get_basename() if scene != null else ""


# Seconds since launch.
func _now() -> float:
	return snappedf(Time.get_ticks_msec() / 1000.0, 0.1)


func _or_dash(text: String) -> String:
	return text if not text.is_empty() else "—"


# Keeps the console's last lines, and the errors and warnings for the event trail.
# Godot calls a Logger from any thread: everything goes through the mutex. It must never print.
class ConsoleCatcher extends Logger:
	const MAX_LINES: int = 300
	const MAX_ERRORS: int = 60
	const MAX_LINE_LENGTH: int = 400

	var _lines: Array[String] = []
	var _errors: Array[Dictionary] = []
	var _mutex := Mutex.new()


	func _log_message(message: String, error: bool) -> void:
		var text := message.strip_edges(false, true).left(MAX_LINE_LENGTH)
		_mutex.lock()
		_add_line("[%.1f] %s%s" % [Time.get_ticks_msec() / 1000.0, "(stderr) " if error else "", text])
		_mutex.unlock()


	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		var kind := "warning" if error_type == ERROR_TYPE_WARNING else "error"
		var what := rationale if not rationale.is_empty() else code
		var where := "%s:%d, %s" % [file.get_file(), line, function]

		# push_error() and push_warning() report the engine's C++ file: the script that called them is more useful
		for backtrace in script_backtraces:
			if backtrace != null and backtrace.get_frame_count() > 0:
				where = "%s:%d, %s" % [backtrace.get_frame_file(0).get_file(), backtrace.get_frame_line(0), backtrace.get_frame_function(0)]
				break

		var text := ("%s (%s)" % [what, where]).left(MAX_LINE_LENGTH)
		var t := snappedf(Time.get_ticks_msec() / 1000.0, 0.1)
		_mutex.lock()
		_add_line("[%.1f] %s: %s" % [t, kind.to_upper(), text])

		# The same error every frame counts up instead of filling the trail
		if not _errors.is_empty() and _errors.back().details == text:
			_errors.back().count += 1
			_errors.back().t = t
		else:
			_errors.append({ "t": t, "scene": "", "kind": kind, "details": text, "count": 1 })

			if _errors.size() > MAX_ERRORS:
				_errors.pop_front()

		_mutex.unlock()


	func get_lines() -> Array[String]:
		_mutex.lock()
		var result := _lines.duplicate()
		_mutex.unlock()
		return result


	func get_errors() -> Array[Dictionary]:
		_mutex.lock()
		var result := _errors.duplicate(true)
		_mutex.unlock()
		return result


	func _add_line(text: String) -> void:
		_lines.append(text)

		if _lines.size() > MAX_LINES:
			_lines.pop_front()
