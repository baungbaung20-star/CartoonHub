extends Node
## Admin panel ရဲ့ ဒေတာ (config/data/*.json + config/generation.json) ကို GitHub နဲ့ ချိတ်တယ်။
## ဖတ်တာ raw.githubusercontent (VPN မလိုနိုင်)၊ သိမ်းတာ GitHub API (VPN လိုနိုင်) - ဇယားနည်းတူ dirty flag နဲ့ နောက်မှ ပြန်ပို့။

signal changed(kind: String)
signal state(ok: bool, message: String)

const KINDS := ["keys", "rules", "examples", "drafts"]
const TYPES := ["all", "joke", "english", "animation"]
const SOURCES := ["keys", "examples", "drafts", "free"]
const DIRTY_PATH := "user://data_dirty.json"

var docs: Dictionary = {}      # kind -> {"version":1,"items":[...], ...}
var settings: Dictionary = {"sources": ["keys", "examples", "drafts", "free"], "rule_groups": ["default"], "examples_n": 4, "max_chars": 90}
var used_drafts: Array = []    # content/used_drafts.json (generator ကရေးတာ၊ app က ဖတ်ရုံ)
var dirty: Dictionary = {}     # "keys" | ... | "generation" -> true
var _busy: Dictionary = {}
var _again: Dictionary = {}


func _ready() -> void:
	_load_local()


# ------------------------------------------------------------------ local cache

func _local_path(name: String) -> String:
	return "user://data_%s.json" % name


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


func _write_json(path: String, v: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(v, "  ", false))
		f.close()


func _load_local() -> void:
	for k in KINDS:
		var d: Variant = _read_json(_local_path(k))
		docs[k] = d if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).has("items") else {"version": 1, "items": []}
	var g: Variant = _read_json(_local_path("generation"))
	if typeof(g) == TYPE_DICTIONARY:
		settings = _clean_settings(g)
	var u: Variant = _read_json(_local_path("used"))
	if typeof(u) == TYPE_ARRAY:
		used_drafts = u
	var dd: Variant = _read_json(DIRTY_PATH)
	dirty = dd if typeof(dd) == TYPE_DICTIONARY else {}


func _save_dirty() -> void:
	_write_json(DIRTY_PATH, dirty)


func _clean_settings(g: Dictionary) -> Dictionary:
	var src: Array = []
	for s in (g.get("sources", SOURCES) as Array):
		if str(s) in SOURCES and not (str(s) in src):
			src.append(str(s))
	if src.is_empty():
		src = ["free"]
	var groups: Array = g.get("rule_groups", ["default"]) as Array
	if groups.is_empty():
		groups = ["default"]
	return {"sources": src, "rule_groups": groups, "examples_n": int(g.get("examples_n", 4)), "max_chars": clampi(int(g.get("max_chars", 90)), 20, 300)}


# ------------------------------------------------------------------ remote (read)

func _raw_base() -> String:
	var u: String = Store.manifest_url
	var i := u.rfind("/content/")
	return u.substr(0, i) if i > 0 else ""


func _fetch(url: String) -> Variant:
	var req := HTTPRequest.new()
	req.timeout = 15.0
	add_child(req)
	var sep := "&" if url.contains("?") else "?"
	if req.request(url + sep + "t=" + str(Time.get_ticks_msec())) != OK:
		req.queue_free()
		return null
	var res: Array = await req.request_completed
	req.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200:
		return null
	return JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())


## App ဖွင့်တဲ့အခါ / Refresh: dirty မဖြစ်တဲ့ဟာတွေကို GitHub ကနေ ယူ။
func refresh_all() -> void:
	var base := _raw_base()
	if base == "":
		return
	for k in KINDS:
		if dirty.get(k, false):
			continue
		var d: Variant = await _fetch("%s/config/data/%s.json" % [base, k])
		if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).has("items"):
			docs[k] = d
			_write_json(_local_path(k), d)
			changed.emit(k)
	if not dirty.get("generation", false):
		var g: Variant = await _fetch(base + "/config/generation.json")
		if typeof(g) == TYPE_DICTIONARY:
			settings = _clean_settings(g)
			_write_json(_local_path("generation"), settings)
			changed.emit("generation")
	var u: Variant = await _fetch(base + "/content/used_drafts.json")
	if typeof(u) == TYPE_DICTIONARY:
		used_drafts = (u as Dictionary).get("used", [])
		_write_json(_local_path("used"), used_drafts)
		changed.emit("drafts")
	# ပို့မရသေးတာတွေရှိရင် ပြန်ပို့ကြည့်
	for k in dirty.keys().duplicate():
		if dirty[k]:
			_push(str(k))


# ------------------------------------------------------------------ edit API

func items(kind: String) -> Array:
	return (docs[kind] as Dictionary)["items"] as Array


func new_id(kind: String) -> String:
	return "%s%d%03d" % [kind.left(1), int(Time.get_unix_time_from_system()), randi() % 1000]


func add_item(kind: String, it: Dictionary) -> void:
	items(kind).append(it)
	_commit(kind)


func update_item(kind: String, id: String, it: Dictionary) -> void:
	var arr := items(kind)
	for i in arr.size():
		if str((arr[i] as Dictionary).get("id", "")) == id:
			arr[i] = it
			break
	_commit(kind)


func delete_item(kind: String, id: String) -> void:
	var arr := items(kind)
	for i in arr.size():
		if str((arr[i] as Dictionary).get("id", "")) == id:
			arr.remove_at(i)
			break
	_commit(kind)


func set_sources(src: Array) -> void:
	settings["sources"] = src
	_write_json(_local_path("generation"), settings)
	dirty["generation"] = true
	_save_dirty()
	changed.emit("generation")
	_push("generation")


func set_max_chars(n: int) -> void:
	settings["max_chars"] = clampi(n, 20, 300)
	_write_json(_local_path("generation"), settings)
	dirty["generation"] = true
	_save_dirty()
	changed.emit("generation")
	_push("generation")


func _commit(kind: String) -> void:
	_write_json(_local_path(kind), docs[kind])
	dirty[kind] = true
	_save_dirty()
	changed.emit(kind)
	_push(kind)


# ------------------------------------------------------------------ push (GitHub API)

func _rel_path(name: String) -> String:
	return "config/generation.json" if name == "generation" else "config/data/%s.json" % name


func _text_for(name: String) -> String:
	if name == "generation":
		return JSON.stringify(settings, "  ", false) + "\n"
	return JSON.stringify(docs[name], "  ", false) + "\n"


func _push(name: String) -> void:
	if Store.gh_token == "":
		state.emit(false, "GitHub token မထည့်ရသေးလို့ ဖုန်းထဲမှာပဲ သိမ်းထားတယ် (Settings မှာ token ထည့်ပါ)")
		return
	if _busy.get(name, false):
		_again[name] = true
		return
	var info: Dictionary = Store.repo_info()
	if info.is_empty():
		state.emit(false, "Manifest URL မှ repo ကို မသိနိုင်ပါ")
		return
	_busy[name] = true
	state.emit(true, "GitHub ကို ပို့နေတယ်...")
	var url := "https://api.github.com/repos/%s/%s/contents/%s" % [info["owner"], info["repo"], _rel_path(name)]
	var ok := false
	var status := 0
	var last := ""
	for attempt in range(2):
		var sha := ""
		var got: Array = await Store._gh_request(url + "?ref=%s&_=%d" % [info["branch"], Time.get_ticks_msec()], HTTPClient.METHOD_GET, "")
		if got[0] == HTTPRequest.RESULT_SUCCESS and got[1] == 200:
			var d: Variant = JSON.parse_string((got[2] as PackedByteArray).get_string_from_utf8())
			if typeof(d) == TYPE_DICTIONARY:
				sha = str((d as Dictionary).get("sha", ""))
		elif got[1] == 401 or got[1] == 403:
			_busy[name] = false
			state.emit(false, "Token မမှန်ဘူး/ခွင့်ပြုချက်မလုံလောက်ဘူး (HTTP %d) - Contents: Read and write လို" % got[1])
			return
		var payload := {
			"message": "data: update %s from app" % name,
			"content": Marshalls.utf8_to_base64(_text_for(name)),
			"branch": info["branch"],
		}
		if sha != "":
			payload["sha"] = sha
		var put: Array = await Store._gh_request(url, HTTPClient.METHOD_PUT, JSON.stringify(payload))
		status = put[1]
		if put[0] == HTTPRequest.RESULT_SUCCESS and (put[1] == 200 or put[1] == 201):
			ok = true
			break
		var pd: Variant = JSON.parse_string((put[2] as PackedByteArray).get_string_from_utf8())
		if typeof(pd) == TYPE_DICTIONARY:
			last = str((pd as Dictionary).get("message", "")).left(90)
		if put[1] != 409 and put[1] != 422:
			break
	_busy[name] = false
	if ok:
		dirty.erase(name)
		_save_dirty()
		state.emit(true, "GitHub ကို သိမ်းပြီးပြီ")
	elif status == 0:
		state.emit(false, "GitHub ကို မရောက်ဘူး (VPN စစ်ပါ) - ဖုန်းထဲမှာ သိမ်းထားတယ်၊ နောက်မှ ပြန်ပို့မယ်")
	else:
		state.emit(false, "GitHub သိမ်းလို့မရဘူး (HTTP %d) %s" % [status, last])
	if _again.get(name, false):
		_again[name] = false
		_push(name)
