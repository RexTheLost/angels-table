class_name Speech
extends RefCounted
## Text to speech (user's request 2026-12-03): reads the table log / chat and the campaign log
## aloud with the system's own voices (Windows SAPI, Android TTS) through Godot's DisplayServer.
## Needs project setting audio/general/text_to_speech = true.
## Setting Session.settings.tts: "off" | "chat" (chat, whispers and the GM's story lines) | "all".

const MODES := ["off", "chat", "all"]
const MODE_NAMES := {"off": "Read aloud: Off", "chat": "Read aloud: Chat + story", "all": "Read aloud: Everything"}

static var _voice := ""


static func _session() -> Node:
	var ml := Engine.get_main_loop() as SceneTree
	return ml.root.get_node_or_null("Session") if ml != null else null


static func mode() -> String:
	var s := _session()
	var m := str(s.settings.get("tts", "off")) if s != null else "off"
	return m if MODES.has(m) else "off"


static func set_mode(m: String) -> void:
	var s := _session()
	if s == null:
		return
	s.settings.tts = m
	if s.has_method("save_settings"):
		s.save_settings()
	if m == "off":
		stop()


static func available() -> bool:
	return not DisplayServer.tts_get_voices().is_empty()


## The voice to use: the first one in the system's language, else the first one.
static func voice() -> String:
	if _voice != "":
		return _voice
	var lang := OS.get_locale_language()
	var ids := DisplayServer.tts_get_voices_for_language(lang)
	if ids.is_empty():
		var all := DisplayServer.tts_get_voices()
		if not all.is_empty():
			ids = [str(all[0].get("id", ""))]
	_voice = str(ids[0]) if not ids.is_empty() else ""
	return _voice


## The words of a log line (BBCode and markers stripped).
static func plain(bb: String) -> String:
	var re := RegEx.create_from_string("\\[[^\\]]*\\]")
	var t := re.sub(bb, " ", true)
	for sym in ["↳", "·", "✓", "✗", "—"]:
		t = t.replace(sym, " ")
	return RegEx.create_from_string("\\s+").sub(t, " ", true).strip_edges()


## A chat line, a whisper or the GM's story (not a roll or a rules message).
static func is_chat(bb: String) -> bool:
	var s := RegEx.create_from_string("\\[/?color[^\\]]*\\]").sub(bb, "", true).strip_edges()
	if s.begins_with("[AI GM] "):
		s = s.substr(8).strip_edges()
	if s.begins_with("[whisper"):
		return true
	return RegEx.create_from_string("^\\[b\\][^\\[]{1,60}(\\[/b\\]:|:\\[/b\\])").search(s) != null


static func say(text: String, interrupt := false) -> void:
	var t := plain(text)
	if t == "" or voice() == "":
		return
	DisplayServer.tts_speak(t, voice(), 100, 1.0, 1.0, 0, interrupt)


static func stop() -> void:
	if available():
		DisplayServer.tts_stop()


## A new line came into the table log: read it if the setting says so.
static func on_log_line(bb: String) -> void:
	var m := mode()
	if m == "off" or (m == "chat" and not is_chat(bb)):
		return
	say(bb)
