class_name LlmClient
extends Node
## Talks to a language model for the AI GM (step 11). Only the host's device uses this.
## Providers:
##   "ollama"    - http://127.0.0.1:11434 (this PC) or a PC on the network, /api/chat
##   "openai"    - any OpenAI-compatible API: base URL (…/v1) + API key + model
##   "anthropic" - https://api.anthropic.com, API key + model
##   "builtin"   - the built-in model (ai/builtin_model.gd: llama.cpp's server on this PC,
##                 OpenAI-compatible); started on the first call
##   "script"    - tests: answers come from `scripted` (a queue of strings)
## chat() returns {"ok", "text", "error"}; list_models() returns model names (or []).
## Streaming: pass on_text (called with the whole text so far as it arrives) to chat().
## time_limit (seconds, 0 = TIMEOUT) gives up early: Hybrid narration uses the script's text then.

const TIMEOUT := 180.0

var provider := "ollama"
var url := "http://127.0.0.1:11434"
var model := ""
var api_key := ""
var scripted: Array = []             # "script" provider: canned replies, used in order
static var queued: Array = []        # "script" provider: replies for clients made later (a test fills it before a screen opens)
var calls: Array = []                # "script" provider: the messages each call got (tests read them)
var busy := false


func configure(cfg: Dictionary, key := "") -> void:
	provider = str(cfg.get("provider", "ollama"))
	url = str(cfg.get("url", default_url(provider))).strip_edges().trim_suffix("/")
	model = str(cfg.get("model", ""))
	api_key = key


static func default_url(p: String) -> String:
	match p:
		"builtin":
			return BuiltinModel.url()
		"openai":
			return "https://api.openai.com/v1"
		"anthropic":
			return "https://api.anthropic.com"
	return "http://127.0.0.1:11434"


## messages: [{"role": "system"|"user"|"assistant", "content": text}].
func chat(messages: Array, want_json := true, max_tokens := 900, on_text := Callable(), time_limit := 0.0) -> Dictionary:
	if provider == "script":
		calls.append(messages.duplicate(true))
		await get_tree().process_frame
		if scripted.is_empty() and not queued.is_empty():
			scripted.append(queued.pop_front())
		if scripted.is_empty():
			return {"ok": false, "text": "", "error": "no scripted reply left"}
		var reply := str(scripted.pop_front())
		if on_text.is_valid():
			# tests see the text arrive in pieces, like a real stream
			for n in range(8, reply.length(), 8):
				on_text.call(reply.left(n))
				await get_tree().process_frame
			on_text.call(reply)
		return {"ok": true, "text": reply, "error": ""}
	if provider == "builtin":
		var why: String = await BuiltinModel.inst().ensure_running(model)
		if why != "":
			return {"ok": false, "text": "", "error": why}
		url = BuiltinModel.url()
	if model == "":
		return {"ok": false, "text": "", "error": "No model picked (AI GM settings)."}
	var headers := PackedStringArray(["Content-Type: application/json", "User-Agent: lyrian-tablet"])
	var endpoint := ""
	var body := {}
	var stream := on_text.is_valid()
	match provider:
		"ollama":
			endpoint = url + "/api/chat"
			body = {"model": model, "messages": messages, "stream": stream, "options": {"num_predict": max_tokens, "temperature": 0.8}}
			if want_json:
				body.format = "json"
		"openai", "builtin":
			endpoint = url + "/chat/completions"
			if api_key != "":
				headers.append("Authorization: Bearer " + api_key)
			body = {"model": model, "messages": messages, "max_tokens": max_tokens, "temperature": 0.8}
			if stream:
				body.stream = true
			if want_json:
				body.response_format = {"type": "json_object"}
			if provider == "builtin":
				body.chat_template_kwargs = {"enable_thinking": false}   # Qwen3: answer straight away
		"anthropic":
			endpoint = url + "/v1/messages"
			headers.append("x-api-key: " + api_key)
			headers.append("anthropic-version: 2023-06-01")
			var sys := ""
			var rest: Array = []
			for m in messages:
				if str(m.role) == "system":
					sys += str(m.content) + "\n"
				else:
					rest.append({"role": str(m.role), "content": str(m.content)})
			body = {"model": model, "max_tokens": max_tokens, "system": sys, "messages": rest}
			if stream:
				body.stream = true
		_:
			return {"ok": false, "text": "", "error": "Unknown provider %s." % provider}
	if stream:
		var sr: Dictionary = await _stream(endpoint, headers, JSON.stringify(body), on_text, time_limit if time_limit > 0.0 else TIMEOUT)
		sr.text = strip_think(str(sr.text))
		return sr
	var res := await _request(endpoint, headers, HTTPClient.METHOD_POST, JSON.stringify(body), time_limit)
	if not res.ok:
		return res
	var d = JSON.parse_string(str(res.text))
	if typeof(d) != TYPE_DICTIONARY:
		return {"ok": false, "text": "", "error": "The model's server sent something odd."}
	var text := ""
	match provider:
		"ollama":
			text = str(d.get("message", {}).get("content", ""))
		"openai", "builtin":
			var ch: Array = d.get("choices", [])
			text = str(ch[0].get("message", {}).get("content", "")) if not ch.is_empty() else ""
		"anthropic":
			for part in d.get("content", []):
				if str(part.get("type", "")) == "text":
					text += str(part.get("text", ""))
	text = strip_think(text)
	return {"ok": text != "", "text": text, "error": "" if text != "" else "Empty answer from the model."}


## Drops a reasoning model's <think>...</think> part (and an unfinished one while streaming).
static func strip_think(t: String) -> String:
	while true:
		var a := t.find("<think>")
		if a < 0:
			break
		var b := t.find("</think>", a)
		if b < 0:
			t = t.left(a)
			break
		t = t.left(a) + t.substr(b + 8)
	return t.strip_edges()


## The models the provider has (Ollama: installed models; APIs: their model list).
func list_models() -> Array:
	if provider == "script":
		return ["script"]
	if provider == "builtin":
		return BuiltinModel.installed()
	var headers := PackedStringArray(["User-Agent: lyrian-tablet"])
	var endpoint := url + "/api/tags"
	if provider == "openai":
		endpoint = url + "/models"
		headers.append("Authorization: Bearer " + api_key)
	elif provider == "anthropic":
		endpoint = url + "/v1/models"
		headers.append("x-api-key: " + api_key)
		headers.append("anthropic-version: 2023-06-01")
	var res := await _http_get(endpoint, headers)
	if not res.ok:
		return []
	var d = JSON.parse_string(str(res.text))
	if typeof(d) != TYPE_DICTIONARY:
		return []
	var out: Array = []
	for m in d.get("models", d.get("data", [])):
		var nm := str(m.get("name", m.get("id", "")))
		if nm != "":
			out.append(nm)
	out.sort()
	return out


func _http_get(endpoint: String, headers: PackedStringArray) -> Dictionary:
	return await _request(endpoint, headers, HTTPClient.METHOD_GET, "")


func _request(endpoint: String, headers: PackedStringArray, method: int, body: String, time_limit := 0.0) -> Dictionary:
	busy = true
	var http := HTTPRequest.new()
	http.timeout = time_limit if time_limit > 0.0 else TIMEOUT
	add_child(http)
	var err := http.request(endpoint, headers, method, body)
	if err != OK:
		http.queue_free()
		busy = false
		return {"ok": false, "text": "", "error": "Couldn't reach %s." % endpoint}
	var r: Array = await http.request_completed
	http.queue_free()
	busy = false
	var text := (r[3] as PackedByteArray).get_string_from_utf8()
	if int(r[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "text": "", "error": "No answer from %s (is it running and reachable?)." % url}
	if int(r[1]) < 200 or int(r[1]) >= 300:
		return {"ok": false, "text": "", "error": "The model's server said %d: %s" % [int(r[1]), text.left(200)]}
	return {"ok": true, "text": text, "error": ""}


# ---------------------------------------------------------------- streaming

## POSTs and reads the answer as it comes: Ollama sends one JSON object per line, the OpenAI
## and Anthropic APIs send server-sent events ("data: {...}"). on_text gets the text so far.
func _stream(endpoint: String, headers: PackedStringArray, body: String, on_text: Callable, limit: float) -> Dictionary:
	busy = true
	var res := await _stream_inner(endpoint, headers, body, on_text, limit)
	busy = false
	return res


func _stream_inner(endpoint: String, headers: PackedStringArray, body: String, on_text: Callable, limit: float) -> Dictionary:
	var u := split_url(endpoint)
	if u.is_empty():
		return {"ok": false, "text": "", "error": "That address doesn't look right: %s" % endpoint}
	var hc := HTTPClient.new()
	var deadline := Time.get_ticks_msec() + int(limit * 1000.0)
	var err := hc.connect_to_host(str(u.host), int(u.port), TLSOptions.client() if bool(u.tls) else null)
	if err != OK:
		return {"ok": false, "text": "", "error": "Couldn't reach %s." % endpoint}
	while hc.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
		hc.poll()
		if Time.get_ticks_msec() > deadline:
			return {"ok": false, "text": "", "error": "Timed out reaching %s." % url}
		await get_tree().process_frame
	if hc.get_status() != HTTPClient.STATUS_CONNECTED:
		return {"ok": false, "text": "", "error": "No answer from %s (is it running and reachable?)." % url}
	err = hc.request(HTTPClient.METHOD_POST, str(u.path), headers, body)
	if err != OK:
		return {"ok": false, "text": "", "error": "Couldn't send to %s." % endpoint}
	while hc.get_status() == HTTPClient.STATUS_REQUESTING:
		hc.poll()
		if Time.get_ticks_msec() > deadline:
			return {"ok": false, "text": "", "error": "The model took too long."}
		await get_tree().process_frame
	if not hc.has_response():
		return {"ok": false, "text": "", "error": "No answer from %s." % url}
	var code := hc.get_response_code()
	var raw := PackedByteArray()
	var pending := PackedByteArray()      # bytes of an unfinished line (a letter can be split between chunks)
	var text := ""
	while hc.get_status() == HTTPClient.STATUS_BODY:
		hc.poll()
		var chunk := hc.read_response_body_chunk()
		if chunk.is_empty():
			if Time.get_ticks_msec() > deadline:
				hc.close()
				return {"ok": false, "text": text, "error": "The model took too long."}
			await get_tree().process_frame
			continue
		if code < 200 or code >= 300:
			raw.append_array(chunk)
			continue
		pending.append_array(chunk)
		var grew := false
		var nl := pending.find(10)
		while nl >= 0:
			var piece := stream_piece(provider, pending.slice(0, nl).get_string_from_utf8())
			pending = pending.slice(nl + 1)
			if piece != "":
				text += piece
				grew = true
			nl = pending.find(10)
		if grew:
			on_text.call(strip_think(text))
	if code < 200 or code >= 300:
		return {"ok": false, "text": "", "error": "The model's server said %d: %s" % [code, raw.get_string_from_utf8().left(200)]}
	var last := stream_piece(provider, pending.get_string_from_utf8())
	if last != "":
		text += last
		on_text.call(strip_think(text))
	return {"ok": text != "", "text": text, "error": "" if text != "" else "Empty answer from the model."}


## The new text in one streamed line ("" for anything else: keep-alives, events, the end).
static func stream_piece(prov: String, line: String) -> String:
	line = line.strip_edges()
	if line == "":
		return ""
	if prov == "ollama":
		var o = JSON.parse_string(line)
		return str(o.get("message", {}).get("content", "")) if typeof(o) == TYPE_DICTIONARY else ""
	if not line.begins_with("data:"):
		return ""
	var js := line.trim_prefix("data:").strip_edges()
	if js == "[DONE]":
		return ""
	var d = JSON.parse_string(js)
	if typeof(d) != TYPE_DICTIONARY:
		return ""
	if prov == "anthropic":
		if str(d.get("type", "")) == "content_block_delta":
			return str(d.get("delta", {}).get("text", ""))
		return ""
	var ch: Array = d.get("choices", [])
	if ch.is_empty() or typeof(ch[0]) != TYPE_DICTIONARY:
		return ""
	var c = ch[0].get("delta", {}).get("content", "")
	return str(c) if c != null else ""


## "https://host:port/path" -> {host, port, path, tls} ({} if it isn't a web address).
static func split_url(u: String) -> Dictionary:
	var tls := u.begins_with("https://")
	if not tls and not u.begins_with("http://"):
		return {}
	var rest := u.trim_prefix("https://").trim_prefix("http://")
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.left(slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	var host := hostport
	var port := 443 if tls else 80
	var colon := hostport.rfind(":")
	if colon > 0 and not hostport.ends_with("]"):
		host = hostport.left(colon)
		port = int(hostport.substr(colon + 1))
	return {"host": host, "port": port, "path": path, "tls": tls}
