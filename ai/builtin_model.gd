class_name BuiltinModel
extends Node
## The built-in AI GM model: llama.cpp's own server (llama-server.exe) run on this PC with a
## Qwen3 model, both downloaded once on the player's request, then fully offline. It speaks
## the OpenAI chat API on 127.0.0.1, so LlmClient treats it like any OpenAI-compatible API.
## Files: user://builtin_ai/engine (llama.cpp) and user://builtin_ai/models (.gguf).
## Windows only for now (the PC build); other platforms pick another model.

const ENGINE := {"url": "https://github.com/ggml-org/llama.cpp/releases/download/b12932/llama-b12932-bin-win-vulkan-x64.zip",
	"size": 38100072, "sha256": "42624f309ccab6974438c1b5b32711b009693bd571024bc60c8741311d46d766"}
const MODELS := {
	"qwen3-1.7b": {"label": "Quick (Qwen3 1.7B, 1.1 GB): fast on older PCs",
		"file": "Qwen3-1.7B-Q4_K_M.gguf", "size": 1107409472,
		"url": "https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf",
		"sha256": "b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897"},
	"qwen3-4b": {"label": "Better story (Qwen3 4B, 2.5 GB): needs a stronger PC",
		"file": "Qwen3-4B-Instruct-2507-Q4_K_M.gguf", "size": 2497281120,
		"url": "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
		"sha256": "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597"},
}
const DIR := "user://builtin_ai"
const PORT_BASE := 39271
const START_WAIT := 240.0            # seconds for a cold start (loading the model from disk)

static var _inst: BuiltinModel
static var port := PORT_BASE
## tests: use this server .exe / .gguf instead of the downloaded ones
static var test_exe := ""
static var test_model := ""

var pid := -1
var running_model := ""
var starting := false
var downloading := false
var status := ""


## The one instance (kept under the scene root so it outlives screen changes).
static func inst() -> BuiltinModel:
	if _inst == null or not is_instance_valid(_inst):
		_inst = BuiltinModel.new()
		_inst.name = "BuiltinModel"
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_inst)
	return _inst


static func supported() -> bool:
	return OS.get_name() == "Windows"


static func url() -> String:
	return "http://127.0.0.1:%d/v1" % port


static func engine_dir() -> String:
	return ProjectSettings.globalize_path(DIR + "/engine")


static func model_path(id: String) -> String:
	if test_model != "":
		return test_model
	return ProjectSettings.globalize_path(DIR + "/models/" + str(MODELS.get(id, {}).get("file", "")))


## llama-server.exe in the engine folder ("" until it is downloaded).
static func exe_path() -> String:
	if test_exe != "":
		return test_exe
	return _find_file(engine_dir(), "llama-server.exe")


static func _find_file(dir: String, nm: String) -> String:
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	if FileAccess.file_exists(dir.path_join(nm)):
		return dir.path_join(nm)
	for sub in DirAccess.get_directories_at(dir):
		var f := _find_file(dir.path_join(sub), nm)
		if f != "":
			return f
	return ""


static func has_model(id: String) -> bool:
	if not MODELS.has(id):
		return false
	if test_model != "":
		return FileAccess.file_exists(test_model)
	var f := FileAccess.open(model_path(id), FileAccess.READ)
	return f != null and f.get_length() == int(MODELS[id].size)


## Ready to run (engine + model on disk).
static func ready_to_run(id: String) -> bool:
	return exe_path() != "" and has_model(id)


static func installed() -> Array:
	return MODELS.keys().filter(func(id): return ready_to_run(id))


## Bytes still to download for this model ("engine" included when it is missing).
static func download_size(id: String) -> int:
	var n := 0
	if exe_path() == "":
		n += int(ENGINE.size)
	if not has_model(id):
		n += int(MODELS.get(id, {}).get("size", 0))
	return n


static func gb(bytes: int) -> String:
	return "%.1f GB" % (bytes / 1073741824.0) if bytes >= 107374182 else "%d MB" % maxi(1, bytes / 1048576)


# ---------------------------------------------------------------- download

## Downloads what's missing (engine, then the model), checking each file. progress gets
## (done bytes, total bytes, what). Returns "" or what went wrong.
func download(id: String, progress: Callable) -> String:
	if not supported():
		return "The built-in model runs on Windows PCs for now."
	if downloading:
		return "A download is already running."
	await _in_tree()
	downloading = true
	var why := await _download_all(id, progress)
	downloading = false
	return why


func _download_all(id: String, progress: Callable) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + "/models"))
	DirAccess.make_dir_recursive_absolute(engine_dir())
	var total := download_size(id)
	var done := 0
	if exe_path() == "":
		var zip := ProjectSettings.globalize_path(DIR + "/engine.zip")
		var why := await _fetch(str(ENGINE.url), zip, int(ENGINE.size), str(ENGINE.sha256), func(n): progress.call(done + n, total, "AI engine (llama.cpp)"))
		if why != "":
			return why
		done += int(ENGINE.size)
		why = _unzip(zip, engine_dir())
		DirAccess.remove_absolute(zip)
		if why != "":
			return why
		if exe_path() == "":
			return "The engine download didn't contain llama-server.exe."
	if not has_model(id):
		var m: Dictionary = MODELS[id]
		var why := await _fetch(str(m.url), model_path(id), int(m.size), str(m.sha256), func(n): progress.call(done + n, total, str(m.file)))
		if why != "":
			return why
	return ""


## One file: downloaded to <dest>.part, size + SHA-256 checked, then renamed.
func _fetch(src: String, dest: String, size: int, sha: String, progress: Callable) -> String:
	var part := dest + ".part"
	DirAccess.remove_absolute(part)
	var http := HTTPRequest.new()
	http.download_file = part
	http.use_threads = true
	http.download_chunk_size = 1 << 20
	add_child(http)
	var result := []
	http.request_completed.connect(func(r, code, _h, _b): result.append_array([r, code]))
	if http.request(src, PackedStringArray(["User-Agent: lyrian-tablet"])) != OK:
		http.queue_free()
		return "Couldn't start the download."
	while result.is_empty():
		progress.call(http.get_downloaded_bytes())
		await get_tree().create_timer(0.25).timeout
	http.queue_free()
	if int(result[0]) != HTTPRequest.RESULT_SUCCESS or int(result[1]) != 200:
		DirAccess.remove_absolute(part)
		return "The download failed (%s). Check the internet connection and try again." % ("HTTP %d" % int(result[1]) if int(result[0]) == HTTPRequest.RESULT_SUCCESS else "error %d" % int(result[0]))
	status = "Checking the file..."
	var got := await sha256_of(part)
	var f := FileAccess.open(part, FileAccess.READ)
	var len := f.get_length() if f else 0
	if f:
		f.close()
	if len != size or got != sha:
		DirAccess.remove_absolute(part)
		return "The downloaded file was damaged (size or checksum). Try again."
	DirAccess.remove_absolute(dest)
	if DirAccess.rename_absolute(part, dest) != OK:
		return "Couldn't save the download (is the file open elsewhere?)."
	status = ""
	return ""


## SHA-256 of a file, read in pieces so the screen keeps drawing.
func sha256_of(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var n := 0
	while f.get_position() < f.get_length():
		ctx.update(f.get_buffer(8 << 20))
		n += 1
		if n % 4 == 0:
			await get_tree().process_frame
	f.close()          # now: a coroutine's file stays open until it's freed, and the rename needs it shut
	return ctx.finish().hex_encode()


static func _unzip(zip_path: String, dest: String) -> String:
	var z := ZIPReader.new()
	if z.open(zip_path) != OK:
		return "Couldn't open the engine download."
	for f in z.get_files():
		if f.ends_with("/"):
			continue
		var out := dest.path_join(f)
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var w := FileAccess.open(out, FileAccess.WRITE)
		if w == null:
			z.close()
			return "Couldn't write %s." % out
		w.store_buffer(z.read_file(f))
	z.close()
	return ""


## Deletes a downloaded model (the engine stays: it's small).
static func remove(id: String) -> void:
	if MODELS.has(id):
		DirAccess.remove_absolute(model_path(id))


# ---------------------------------------------------------------- running

## Starts the server with this model if it isn't already running it. "" when it answers.
func ensure_running(id: String) -> String:
	if not supported():
		return "The built-in model runs on Windows PCs for now. Pick another model."
	if not ready_to_run(id):
		return "The built-in model isn't downloaded yet (AI GM settings: Download)."
	await _in_tree()
	while starting:
		await get_tree().process_frame
	if pid > 0 and running_model == id and OS.is_process_running(pid):
		return ""
	starting = true
	var why := await _start(id)
	starting = false
	return why


func _start(id: String) -> String:
	stop()
	# a server left over from a crash may still hold our port: use it if it has this model,
	# else move to the next port
	port = PORT_BASE
	for i in 10:
		var models: Array = await _served_models()
		if models.is_empty():
			break
		if id in models:
			running_model = id
			return ""
		port += 1
	for gpu in [true, false]:
		status = "Starting the built-in model%s..." % ("" if gpu else " (on the CPU)")
		var args := ["-m", model_path(id), "--host", "127.0.0.1", "--port", str(port), "--alias", id,
			"-c", "8192", "-np", "1", "--jinja", "--reasoning-budget", "0",
			"-ngl", "999" if gpu else "0", "--log-file", ProjectSettings.globalize_path(DIR + "/server.log")]
		pid = OS.create_process(exe_path(), args)
		if pid <= 0:
			status = ""
			return "Couldn't start the built-in model."
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < int(START_WAIT * 1000.0):
			await get_tree().create_timer(0.5).timeout
			if not OS.is_process_running(pid):
				break
			if await _healthy():
				running_model = id
				status = ""
				return ""
		stop()
	status = ""
	return "The built-in model didn't start (see %s/server.log)." % ProjectSettings.globalize_path(DIR)


## Waits until the instance is in the scene tree (inst() adds it on the next frame).
func _in_tree() -> void:
	while not is_inside_tree():
		await (Engine.get_main_loop() as SceneTree).process_frame


func stop() -> void:
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
	pid = -1
	running_model = ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop()


func _local_get(path: String) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 2.0
	add_child(http)
	if http.request("http://127.0.0.1:%d%s" % [port, path]) != OK:
		http.queue_free()
		return {"code": 0, "text": ""}
	var r: Array = await http.request_completed
	http.queue_free()
	return {"code": int(r[1]) if int(r[0]) == HTTPRequest.RESULT_SUCCESS else 0, "text": (r[3] as PackedByteArray).get_string_from_utf8()}


func _healthy() -> bool:
	var r: Dictionary = await _local_get("/health")
	return int(r.code) == 200


## The model names a server on our port answers with ([] when nothing is there).
func _served_models() -> Array:
	var r: Dictionary = await _local_get("/v1/models")
	if int(r.code) != 200:
		return []
	var d = JSON.parse_string(str(r.text))
	if typeof(d) != TYPE_DICTIONARY:
		return ["?"]
	var out: Array = []
	for m in d.get("data", []):
		out.append(str(m.get("id", "")))
	return out if not out.is_empty() else ["?"]
