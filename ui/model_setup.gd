class_name ModelSetup
extends RefCounted
## The AI GM model picker shared by the Quick Play setup screen and the campaign's AI GM tab.
## Presets (cf.preset), each with a short how-to:
##   builtin  - the built-in model (ai/builtin_model.gd), downloaded once, then offline
##   ollama   - Ollama on this PC (or the host's PC by address)
##   fast     - free fast API: Groq or OpenRouter, the player's own key (cf.host)
##   best     - Claude or OpenAI key, best story (cf.host)
##   custom   - any other OpenAI-compatible address (LM Studio, ...)
##   scripted - no AI: the scripted GM (Quick Play runs only)
## Also cf.split ("hybrid" | "model") and cf.enemy_ai ("game" | "model"). API keys live in the
## device's key store under cf.key_name (AiDirector.key_for), never in the campaign.

const PRESETS := ["builtin", "ollama", "fast", "best", "custom", "scripted"]
const LABELS := {
	"builtin": "Built-in model (download once, then offline)",
	"ollama": "Ollama on this PC",
	"fast": "Free fast API: Groq or OpenRouter (your own key)",
	"best": "Claude or OpenAI key (best story)",
	"custom": "Other OpenAI-compatible address (LM Studio...)",
	"scripted": "No AI: scripted GM (built in, nothing to set up)",
}
const HOSTS := {
	"groq": {"label": "Groq", "provider": "openai", "url": "https://api.groq.com/openai/v1",
		"how": "Free key at console.groq.com/keys (sign in, Create API key). Very fast. Then Find models and pick one (an 8B model is quickest, a 70B one tells a better story).",
		"hint": "e.g. llama-3.1-8b-instant"},
	"openrouter": {"label": "OpenRouter", "provider": "openai", "url": "https://openrouter.ai/api/v1",
		"how": "Free key at openrouter.ai/keys. Models whose name ends in :free cost nothing (with a daily limit). Find models lists them all.",
		"hint": "a model ending in :free"},
	"anthropic": {"label": "Claude", "provider": "anthropic", "url": "https://api.anthropic.com",
		"how": "Key from console.anthropic.com (paid per use, a run costs cents). Haiku is fastest, Sonnet tells the best story.",
		"hint": "e.g. claude-haiku-5-5"},
	"openai": {"label": "OpenAI", "provider": "openai", "url": "https://api.openai.com/v1",
		"how": "Key from platform.openai.com/api-keys (paid per use). Find models lists what your key can use.",
		"hint": "pick one with Find models"},
}
const HOWTO := {
	"builtin": "Runs on this PC with no account and no internet after the download. Quick suits older PCs; Better story needs a stronger one.",
	"ollama": "Install Ollama (ollama.com), then in its window pull a model, e.g. gemma3:4b or qwen3:4b. Find models lists what you have. Hosting from a phone or Quest? Put your PC's network address here.",
	"custom": "Any server that speaks the OpenAI chat API, e.g. LM Studio (http://127.0.0.1:1234/v1). Key only if it needs one.",
	"scripted": "The scripted GM runs a Quick Play run from the game's own plan: scenes, hooks, obstacles, checks, the planned fights and the ending. No typing needed, nothing to install. Less surprising than a real model.",
}


## Which preset an older setting (provider + address only) is.
static func preset_of(cf: Dictionary) -> String:
	if cf.has("preset") and str(cf.preset) in PRESETS:
		return str(cf.preset)
	var p := str(cf.get("provider", "ollama"))
	var u := str(cf.get("url", ""))
	match p:
		"builtin":
			return "builtin"
		"scripted":
			return "scripted"
		"anthropic":
			return "best"
		"openai":
			if "groq.com" in u or "openrouter.ai" in u:
				return "fast"
			if "api.openai.com" in u:
				return "best"
			return "custom"
	return "ollama"


static func host_of(cf: Dictionary, preset: String) -> String:
	var h := str(cf.get("host", ""))
	if preset == "fast":
		if h in ["groq", "openrouter"]:
			return h
		return "openrouter" if "openrouter.ai" in str(cf.get("url", "")) else "groq"
	if preset == "best":
		if h in ["anthropic", "openai"]:
			return h
		return "openai" if str(cf.get("provider", "")) == "openai" else "anthropic"
	return ""


## Sets provider / address / key name for a preset (the model is cleared unless it still fits).
static func apply_preset(cf: Dictionary, preset: String, host := "") -> void:
	cf.preset = preset
	cf.erase("host")
	match preset:
		"builtin":
			cf.provider = "builtin"
			cf.url = ""
			if not BuiltinModel.MODELS.has(str(cf.get("model", ""))):
				cf.model = "qwen3-1.7b"
			cf.key_name = ""
		"ollama":
			cf.provider = "ollama"
			cf.url = LlmClient.default_url("ollama")
			cf.model = ""
			cf.key_name = ""
		"fast", "best":
			var h := host if host != "" else ("groq" if preset == "fast" else "anthropic")
			cf.host = h
			cf.provider = str(HOSTS[h].provider)
			cf.url = str(HOSTS[h].url)
			cf.model = ""
			cf.key_name = h
		"custom":
			cf.provider = "openai"
			cf.url = "http://127.0.0.1:1234/v1"
			cf.model = ""
			cf.key_name = "custom"
		"scripted":
			cf.provider = "scripted"
			cf.url = ""
			cf.model = ""
			cf.key_name = ""


## The key-store name for this setting (older settings used the provider name).
static func key_name(cf: Dictionary) -> String:
	if cf.has("key_name"):
		return str(cf.key_name)
	return str(cf.get("provider", ""))


## Fills in the new choices with their defaults (Hybrid, the game plays enemy turns).
static func defaults(cf: Dictionary) -> void:
	if not cf.has("split"):
		cf.split = "hybrid"
	if not cf.has("enemy_ai"):
		cf.enemy_ai = "game"
	if not cf.has("preset"):
		cf.preset = preset_of(cf)


static func _dim(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Hint"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func _row(box: Container) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	box.add_child(r)
	return r


## Builds the picker into box. save() stores the setting, rebuild() redraws the whole picker.
## quick: this is a Quick Play run (the split choice and the scripted GM apply).
static func build(box: Container, cf: Dictionary, save: Callable, rebuild: Callable, llm: LlmClient, quick: bool) -> void:
	defaults(cf)
	var preset := preset_of(cf)
	var po := OptionButton.new()
	po.name = "Preset"
	for p in PRESETS:
		var lbl := str(LABELS[p])
		if p == "builtin" and not BuiltinModel.supported():
			lbl += " (PC only)"
		if p == "scripted" and not quick:
			lbl = "No AI: scripted GM (Quick Play runs only)"
		po.add_item(lbl)
	po.select(PRESETS.find(preset))
	po.item_selected.connect(func(i):
		apply_preset(cf, PRESETS[i])
		save.call()
		rebuild.call())
	box.add_child(po)
	if preset == "scripted":
		var sl := _dim(str(HOWTO.scripted) if quick else "No model: the scripted GM runs a Quick Play run from its plan. It can't run an ordinary campaign: pick a model for that.")
		sl.name = "ScriptedNote"
		box.add_child(sl)
		return
	var host := host_of(cf, preset)
	if host != "":
		# which service: Groq / OpenRouter, Claude / OpenAI
		var hr := _row(box)
		for h in (["groq", "openrouter"] if preset == "fast" else ["anthropic", "openai"]):
			var b := Button.new()
			b.text = str(HOSTS[h].label)
			b.toggle_mode = true
			b.button_pressed = h == host
			var hh: String = h
			b.pressed.connect(func():
				apply_preset(cf, preset, hh)
				save.call()
				rebuild.call())
			hr.add_child(b)
		box.add_child(_dim(str(HOSTS[host].how)))
	else:
		box.add_child(_dim(str(HOWTO.get(preset, ""))))
	var res := Label.new()
	res.name = "ModelResult"
	res.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if preset == "builtin":
		_builtin_ui(box, cf, save, rebuild, res)
	else:
		_api_ui(box, cf, save, llm, preset, host, res)
	box.add_child(res)
	# how the work is split
	var sr := _row(box)
	if quick:
		var so := OptionButton.new()
		so.name = "Split"
		so.add_item("Hybrid: the game runs the rules, the model tells the story (fast)")
		so.add_item("Model in charge: the model decides what happens (slower)")
		so.select(0 if str(cf.split) == "hybrid" else 1)
		so.tooltip_text = "Hybrid: checks, fights, scene changes and awards come from the game's plan, and the model writes the narration and NPC lines. If it's slow or answers badly, the plan's own text is used."
		so.item_selected.connect(func(i): cf.split = "hybrid" if i == 0 else "model"; save.call())
		sr.add_child(so)
	var eo := OptionButton.new()
	eo.name = "EnemyAi"
	eo.add_item("Enemy turns: the game decides (instant)")
	eo.add_item("Enemy turns: the model decides (slower)")
	eo.select(0 if str(cf.enemy_ai) == "game" else 1)
	eo.tooltip_text = "The game picks the best move the rules allow at once; the model adds a line of flavour if it answers quickly."
	eo.item_selected.connect(func(i): cf.enemy_ai = "game" if i == 0 else "model"; save.call())
	sr.add_child(eo)


static func _builtin_ui(box: Container, cf: Dictionary, save: Callable, rebuild: Callable, res: Label) -> void:
	if not BuiltinModel.supported():
		box.add_child(_dim("The built-in model runs on Windows PCs for now. Host from the PC, or pick another model."))
		return
	var ids: Array = BuiltinModel.MODELS.keys()
	var so := OptionButton.new()
	so.name = "BuiltinSize"
	for id in ids:
		so.add_item(str(BuiltinModel.MODELS[id].label))
	so.select(maxi(0, ids.find(str(cf.get("model", "")))))
	so.item_selected.connect(func(i): cf.model = ids[i]; save.call(); rebuild.call())
	box.add_child(so)
	var id := str(cf.get("model", ids[0]))
	var bm := BuiltinModel.inst()
	var r := _row(box)
	if BuiltinModel.ready_to_run(id):
		var st := Label.new()
		st.name = "BuiltinState"
		st.text = "Downloaded: ready, works offline."
		r.add_child(st)
		r.add_child(UiTheme.button("Remove", "trash-can", func():
			bm.stop()
			BuiltinModel.remove(id)
			rebuild.call(), 36))
		return
	var need := BuiltinModel.download_size(id)
	var st := Label.new()
	st.name = "BuiltinState"
	st.text = "Needs a one-time download of %s (the model from Hugging Face%s), saved on this PC." % [BuiltinModel.gb(need), " + the llama.cpp engine from GitHub" if BuiltinModel.exe_path() == "" else ""]
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(st)
	var bar := ProgressBar.new()
	bar.name = "BuiltinProgress"
	bar.visible = bm.downloading
	bar.custom_minimum_size.y = 18
	var dl := UiTheme.button("Download", "cloud", func(): pass, 36)
	dl.name = "BuiltinDownload"
	dl.disabled = bm.downloading
	dl.pressed.connect(func():
		dl.disabled = true
		bar.visible = true
		var why: String = await bm.download(id, func(done, total, what):
			if is_instance_valid(bar):
				bar.value = 100.0 * done / maxf(1.0, total)
			if is_instance_valid(res):
				res.text = "Downloading %s: %s of %s" % [what, BuiltinModel.gb(done), BuiltinModel.gb(total)])
		if not is_instance_valid(res):
			return
		res.text = why if why != "" else "Downloaded. Ready to play."
		if why == "":
			save.call()
			rebuild.call()
		else:
			dl.disabled = false)
	r.add_child(dl)
	box.add_child(bar)


static func _api_ui(box: Container, cf: Dictionary, save: Callable, llm: LlmClient, preset: String, host: String, res: Label) -> void:
	if preset in ["ollama", "custom"]:
		var ur := _row(box)
		var ul := Label.new()
		ul.text = "Address "
		ur.add_child(ul)
		var ue := LineEdit.new()
		ue.name = "Address"
		ue.text = str(cf.get("url", ""))
		ue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ue.text_changed.connect(func(x): cf.url = x.strip_edges(); save.call())
		ur.add_child(ue)
	if preset != "ollama":
		var kr := _row(box)
		var kl := Label.new()
		kl.text = "API key "
		kr.add_child(kl)
		var ke := LineEdit.new()
		ke.name = "ApiKey"
		ke.secret = true
		ke.placeholder_text = "stored only on this device"
		var kn := key_name(cf)
		ke.text = AiDirector.key_for(kn)
		ke.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ke.text_changed.connect(func(x): AiDirector.set_key(kn, x))
		kr.add_child(ke)
	var mr := _row(box)
	var ml := Label.new()
	ml.text = "Model "
	mr.add_child(ml)
	var me := LineEdit.new()
	me.name = "Model"
	me.text = str(cf.get("model", ""))
	me.placeholder_text = str(HOSTS[host].hint) if host != "" else ("e.g. gemma3:4b" if preset == "ollama" else "")
	me.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	me.text_changed.connect(func(x): cf.model = x.strip_edges(); save.call())
	mr.add_child(me)
	var models_box := HFlowContainer.new()
	mr.add_child(UiTheme.button("Find models", "magnifying-glass", func():
		llm.configure(cf, AiDirector.key_for(key_name(cf)))
		for ch in models_box.get_children():
			ch.queue_free()
		res.text = "Looking..."
		var names: Array = await llm.list_models()
		res.text = "" if not names.is_empty() else "No models found (is it running? the right key?)."
		for n in names.slice(0, 40):
			var nm := str(n)
			var b := Button.new()
			b.text = nm
			b.pressed.connect(func(): cf.model = nm; me.text = nm; save.call())
			models_box.add_child(b), 36))
	mr.add_child(UiTheme.button("Test", "quill-ink", func():
		llm.configure(cf, AiDirector.key_for(key_name(cf)))
		res.text = "Asking the model..."
		var t0 := Time.get_ticks_msec()
		var r2: Dictionary = await llm.chat([{"role": "user", "content": 'Reply with the JSON {"ok": true}'}], true, 30)
		res.text = ("It answers (%.1f s). Ready to play." % ((Time.get_ticks_msec() - t0) / 1000.0)) if r2.ok else str(r2.error), 36))
	box.add_child(models_box)
