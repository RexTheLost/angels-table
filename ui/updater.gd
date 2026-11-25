class_name Updater
extends Node
## Update checker (relay /latest and /download, published by tools/publish.py).
## Windows: downloads the zip next to the exe, swaps the exe (a running exe can be renamed on
## Windows) and restarts. Android: opens the download in the browser (Android installs it).
## Quest: says where to get the APK (it has to be sideloaded from a PC).

signal progress(text: String)

static func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


static func platform() -> String:
	if OS.has_feature("quest"):
		return "quest"
	return "android" if OS.get_name() == "Android" else "windows"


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
	if not OS.has_feature("template") or platform() != "windows":
		return
	var dir := OS.get_executable_path().get_base_dir()
	for f in ["Angels Table.old.exe", "update.zip", "Angels Table.new.exe"]:
		if FileAccess.file_exists(dir.path_join(f)):
			DirAccess.remove_absolute(dir.path_join(f))


## {version, notes, size, file} if the relay has something newer than this build, else {}.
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
	if typeof(d) != TYPE_DICTIONARY or not d.has("version") or not newer(str(d.version), current_version()):
		return {}
	return d


## Download and install. Returns an error text, or "" (Windows restarts before returning).
func install(info: Dictionary) -> String:
	var url: String = _session().relay() + "/download?platform=" + platform()
	if platform() == "android":
		OS.shell_open(url)
		return ""
	if platform() == "quest":
		# the headset can't install an APK by itself: it's sideloaded from a PC or phone
		return "Get AngelsTable-quest.apk from rexthelost.github.io/angels-table-builds and install it with Meta Quest Developer Hub or SideQuest."
	if not OS.has_feature("template"):
		return "Updates install only in the exported app."
	var dir := OS.get_executable_path().get_base_dir()
	var zip_path := dir.path_join("update.zip")
	var http := HTTPRequest.new()
	http.download_file = zip_path
	http.download_chunk_size = 1 << 20
	add_child(http)
	if http.request(url) != OK:
		http.queue_free()
		return "Couldn't start the download."
	var size := int(info.get("size", 0))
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
	progress.emit("Installing…")
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return "The download is damaged."
	var data := zr.read_file("Angels Table.exe")
	zr.close()
	if data.is_empty():
		return "The download has no app in it."
	var exe := OS.get_executable_path()
	var new_exe := dir.path_join("Angels Table.new.exe")
	var f := FileAccess.open(new_exe, FileAccess.WRITE)
	if f == null:
		return "Can't write next to the app (is the folder read-only?)."
	f.store_buffer(data)
	f.close()
	var old := dir.path_join("Angels Table.old.exe")
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)
	if DirAccess.rename_absolute(exe, old) != OK:
		return "Couldn't replace the app."
	DirAccess.rename_absolute(new_exe, exe)
	OS.create_process(exe, [])
	get_tree().quit()
	return ""


## The Session autoload, looked up at run time (scripts compiled before autoloads can't name it).
static func _session() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Session")
