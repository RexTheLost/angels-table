class_name LlmClient
extends Node
## Talks to a language model for the AI GM (step 11). Only the host's device uses this.
## Providers:
##   "ollama"    - http://127.0.0.1:11434 (this PC) or a PC on the network, /api/chat
##   "openai"    - any OpenAI-compatible API: base URL (…/v1) + API key + model
##   "anthropic" - https://api.anthropic.com, API key + model
##   "script"    - tests: answers come from `scripted` (a queue of strings)
## chat() returns {"ok", "text", "error"}; list_models() returns model names (or []).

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
		"openai":
			return "https://api.openai.com/v1"
		"anthropic":
			return "https://api.anthropic.com"
	return "http://127.0.0.1:11434"


## messages: [{"role": "system"|"user"|"assistant", "content": text}].
func chat(messages: Array, want_json := true, max_tokens := 900) -> Dictionary:
	if provider == "script":
		calls.append(messages.duplicate(true))
		await get_tree().process_frame
		if scripted.is_empty() and not queued.is_empty():
			scripted.append(queued.pop_front())
		if scripted.is_empty():
			return {"ok": false, "text": "", "error": "no scripted reply left"}
		return {"ok": true, "text": str(scripted.pop_front()), "error": ""}
	if model == "":
		return {"ok": false, "text": "", "error": "No model picked (AI GM settings)."}
	var headers := PackedStringArray(["Content-Type: application/json", "User-Agent: angels-table"])
	var endpoint := ""
	var body := {}
	match provider:
		"ollama":
			endpoint = url + "/api/chat"
			body = {"model": model, "messages": messages, "stream": false, "options": {"num_predict": max_tokens, "temperature": 0.8}}
			if want_json:
				body.format = "json"
		"openai":
			endpoint = url + "/chat/completions"
			headers.append("Authorization: Bearer " + api_key)
			body = {"model": model, "messages": messages, "max_tokens": max_tokens, "temperature": 0.8}
			if want_json:
				body.response_format = {"type": "json_object"}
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
		_:
			return {"ok": false, "text": "", "error": "Unknown provider %s." % provider}
	var res := await _http_post(endpoint, headers, JSON.stringify(body))
	if not res.ok:
		return res
	var d = JSON.parse_string(str(res.text))
	if typeof(d) != TYPE_DICTIONARY:
		return {"ok": false, "text": "", "error": "The model's server sent something odd."}
	var text := ""
	match provider:
		"ollama":
			text = str(d.get("message", {}).get("content", ""))
		"openai":
			var ch: Array = d.get("choices", [])
			text = str(ch[0].get("message", {}).get("content", "")) if not ch.is_empty() else ""
		"anthropic":
			for part in d.get("content", []):
				if str(part.get("type", "")) == "text":
					text += str(part.get("text", ""))
	return {"ok": text != "", "text": text, "error": "" if text != "" else "Empty answer from the model."}


## The models the provider has (Ollama: installed models; APIs: their model list).
func list_models() -> Array:
	if provider == "script":
		return ["script"]
	var headers := PackedStringArray(["User-Agent: angels-table"])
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


func _http_post(endpoint: String, headers: PackedStringArray, body: String) -> Dictionary:
	return await _request(endpoint, headers, HTTPClient.METHOD_POST, body)


func _http_get(endpoint: String, headers: PackedStringArray) -> Dictionary:
	return await _request(endpoint, headers, HTTPClient.METHOD_GET, "")


func _request(endpoint: String, headers: PackedStringArray, method: int, body: String) -> Dictionary:
	busy = true
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT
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
