class_name Updater
extends Node
## Update checker (relay /latest and /download, published by tools/publish.py).
## Windows: downloads the zip next to the exe, swaps the exe (a running exe can be renamed on
## Windows) and restarts. Android + Quest: downloads the APK and opens Android's installer on it.

signal progress(text: String)

static func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


static func platform() -> String:
	if OS.has_feature("quest"):
		return "quest"
	if OS.has_feature("sheetmaker") or bool(_session().get("sheet_maker")):
		return "sheetmaker"      # Lyrian Sheet Maker: its own builds on the relay
	return "android" if OS.get_name() == "Android" else "windows"


## Windows builds (the game and the Sheet Maker) swap their exe; Android / Quest use an APK.
static func desktop() -> bool:
	return platform() in ["windows", "sheetmaker"]


## The exe's name (without .exe) inside the update zip and next to the running app.
static func app_name() -> String:
	return "Lyrian Sheet Maker" if platform() == "sheetmaker" else "Lyrian Tablet"


## The name before the rename (0.27.0 and older were "Angel's Table"): the update zip on the
## relay still holds the exe under this name, so older apps can update themselves.
static func legacy_name() -> String:
	return "Angels Sheet Maker" if platform() == "sheetmaker" else "Angels Table"


## "0.10.1" > "0.9.3"
static func newer(a: String, b: String) -> bool:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false


## Remove what the last update left behind.
static func cleanup() -> void:
	if not OS.has_feature("template"):
		return
	if not desktop():
		var apk := OS.get_user_data_dir().path_join("update.apk")
		if FileAccess.file_exists(apk):
			DirAccess.remove_absolute(apk)
		return
	var dir := OS.get_executable_path().get_base_dir()
	for f in [app_name() + ".old.exe", "update.zip", app_name() + ".new.exe", legacy_name() + ".old.exe", legacy_name() + ".new.exe"]:
		if FileAccess.file_exists(dir.path_join(f)):
			DirAccess.remove_absolute(dir.path_join(f))


## {version, notes, size, file} if the relay has something newer than this build, else {}.
var latest := {}      # what the relay offers for this platform (set by check(), even when not newer)


func check() -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 10
	add_child(http)
	if http.request(_session().relay() + "/latest?platform=" + platform()) != OK:
		http.queue_free()
		return {}
	var res: Array = await http.request_completed
	http.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		return {}
	var d = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	if typeof(d) == TYPE_DICTIONARY and d.has("version"):
		latest = d
	if typeof(d) != TYPE_DICTIONARY or not d.has("version") or not newer(str(d.version), current_version()):
		return {}
	return d


## Download and install. Returns an error text, or "" when the install started (Windows restarts
## the app; Android and Quest open Android's installer on the downloaded APK - you press Install,
## and the first time Android asks you to allow installs from Lyrian Tablet).
func install(info: Dictionary) -> String:
	var url: String = _session().relay() + "/download?platform=" + platform()
	if not OS.has_feature("template"):
		return "Updates install only in the exported app."
	var android := not desktop()
	var dir := OS.get_user_data_dir() if android else OS.get_executable_path().get_base_dir()
	var file_path := dir.path_join("update.apk" if android else "update.zip")
	var err := await _download(url, file_path, int(info.get("size", 0)))
	if err != "":
		return err
	if android:
		progress.emit("Installing… press Install in the window that opens (allow Lyrian Tablet to install apps if Android asks).")
		if OS.shell_open(file_path) != OK:
			return "Couldn't open the installer. Get the new version from rexthelost.github.io/lyrian-tablet-builds."
		return ""
	progress.emit("Installing…")
	var zr := ZIPReader.new()
	if zr.open(file_path) != OK:
		return "The download is damaged."
	var data := PackedByteArray()
	for n in [app_name(), legacy_name()]:
		if zr.file_exists(n + ".exe"):
			data = zr.read_file(n + ".exe")
			break
	zr.close()
	if data.is_empty():
		return "The download has no app in it."
	var exe := OS.get_executable_path()
	var new_exe := dir.path_join(app_name() + ".new.exe")
	var f := FileAccess.open(new_exe, FileAccess.WRITE)
	if f == null:
		return "Can't write next to the app (is the folder read-only?)."
	f.store_buffer(data)
	f.close()
	var old := dir.path_join(app_name() + ".old.exe")
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)
	if DirAccess.rename_absolute(exe, old) != OK:
		return "Couldn't replace the app."
	DirAccess.rename_absolute(new_exe, exe)
	OS.create_process(exe, [])
	get_tree().quit()
	return ""


func _download(url: String, file_path: String, size: int) -> String:
	if FileAccess.file_exists(file_path):
		DirAccess.remove_absolute(file_path)
	var http := HTTPRequest.new()
	http.download_file = file_path
	http.download_chunk_size = 1 << 20
	http.timeout = 600
	add_child(http)
	if http.request(url, PackedStringArray(["User-Agent: lyrian-tablet"])) != OK:
		http.queue_free()
		return "Couldn't start the download."
	var st := {"done": false, "res": []}
	http.request_completed.connect(func(a, b, _c, _d): st.res = [a, b]; st.done = true)
	while not st.done:
		await get_tree().create_timer(0.25).timeout
		if size > 0:
			progress.emit("Downloading %d / %d MB…" % [http.get_downloaded_bytes() >> 20, size >> 20])
	http.queue_free()
	var result: Array = st.res
	if int(result[0]) != HTTPRequest.RESULT_SUCCESS or int(result[1]) != 200:
		return "The download failed (%s)." % str(result[1])
	return ""


## The Session autoload, looked up at run time (scripts compiled before autoloads can't name it).
static func _session() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Session")
