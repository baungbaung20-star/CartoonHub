extends Node
## Autoload "Store": settings, manifest download, file cache.

signal manifest_loaded(items: Array)
signal manifest_failed(message: String)
signal schedule_changed()
signal sync_state(ok: bool, message: String)

const SETTINGS_PATH := "user://settings.cfg"
const CACHE_DIR := "user://cache"
const MANIFEST_CACHE := "user://cache/manifest.json"
const SCHEDULE_PATH := "user://schedule.json"
const TYPES := ["joke", "english", "animation", "random"]

var manifest_url: String = "https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/content/manifest.json"
var fb_page_url: String = "https://www.facebook.com/"
var gh_token: String = ""
var schedule_dirty: bool = false   # phone က ပြင်ထားပြီး GitHub ကို မရောက်သေးရင် true
var items: Array = []
var schedule: Dictionary = {"entries": []}
var _pushing: bool = false
var _push_again: bool = false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	load_settings()
	_load_cached_manifest()
	load_schedule()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	manifest_url = str(cfg.get_value("app", "manifest_url", manifest_url))
	fb_page_url = str(cfg.get_value("app", "fb_page_url", fb_page_url))
	gh_token = str(cfg.get_value("app", "gh_token", ""))
	schedule_dirty = bool(cfg.get_value("app", "schedule_dirty", false))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("app", "manifest_url", manifest_url)
	cfg.set_value("app", "fb_page_url", fb_page_url)
	cfg.set_value("app", "gh_token", gh_token)
	cfg.set_value("app", "schedule_dirty", schedule_dirty)
	cfg.save(SETTINGS_PATH)


func base_url() -> String:
	var i := manifest_url.rfind("/")
	return manifest_url.substr(0, i) if i > 0 else manifest_url


func _load_cached_manifest() -> void:
	if not FileAccess.file_exists(MANIFEST_CACHE):
		return
	var text := FileAccess.get_file_as_string(MANIFEST_CACHE)
	var data: Variant = JSON.parse_string(text)
	if typeof(data) == TYPE_DICTIONARY:
		items = (data as Dictionary).get("items", [])


func refresh() -> void:
	var req := HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(_on_manifest_done.bind(req))
	var url := manifest_url + "?t=" + str(int(Time.get_unix_time_from_system()))
	var err := req.request(url)
	if err != OK:
		req.queue_free()
		manifest_failed.emit("Request error %d" % err)


func _on_manifest_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, req: HTTPRequest) -> void:
	req.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		manifest_failed.emit("Cannot load (HTTP %d). Check manifest URL / internet." % code)
		return
	var text := body.get_string_from_utf8()
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		manifest_failed.emit("Manifest is not valid JSON.")
		return
	items = (data as Dictionary).get("items", [])
	var f := FileAccess.open(MANIFEST_CACHE, FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.close()
	manifest_loaded.emit(items)


## Downloads base_url/rel into the cache (once) and returns the local path, or "" on failure.
func fetch_file(rel: String) -> String:
	if rel == "":
		return ""
	var local := CACHE_DIR.path_join(rel.replace("/", "_"))
	if FileAccess.file_exists(local):
		return local
	var req := HTTPRequest.new()
	req.download_file = local
	add_child(req)
	var err := req.request(base_url() + "/" + rel)
	if err != OK:
		req.queue_free()
		return ""
	var res: Array = await req.request_completed
	req.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200:
		if FileAccess.file_exists(local):
			DirAccess.remove_absolute(local)
		return ""
	return local


func file_url(rel: String) -> String:
	return base_url() + "/" + rel


# ------------------------------------------------------------------ schedule (local + GitHub)

func default_schedule() -> Dictionary:
	var all_days := [1, 2, 3, 4, 5, 6, 7]
	return {"timezone": "Asia/Yangon", "entries": [
		{"id": "s1", "time": "08:00", "type": "joke", "days": all_days.duplicate(), "enabled": true, "text_size": "auto", "text_pos": "bottom"},
		{"id": "s2", "time": "10:00", "type": "english", "days": all_days.duplicate(), "enabled": true, "text_size": "auto", "text_pos": "bottom"},
		{"id": "s3", "time": "12:00", "type": "animation", "days": all_days.duplicate(), "enabled": true, "text_size": "auto", "text_pos": "bottom"},
	]}


func load_schedule() -> void:
	schedule = default_schedule()
	if FileAccess.file_exists(SCHEDULE_PATH):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCHEDULE_PATH))
		if typeof(data) == TYPE_DICTIONARY and (data as Dictionary).has("entries"):
			schedule = data
	_normalize_schedule()


## JSON ကနေ ဖတ်ရင် ကိန်းတွေက float (1.0) ဖြစ်တတ်လို့ ရက်တွေကို int ပြန်ပြောင်းတယ်
func _normalize_schedule() -> void:
	for raw in schedule.get("entries", []):
		var e: Dictionary = raw
		var days: Array = []
		for d in e.get("days", []):
			days.append(int(d))
		e["days"] = days


func schedule_json() -> String:
	return JSON.stringify(schedule, "  ")


func entries() -> Array:
	return schedule.get("entries", [])


func new_entry_id() -> String:
	return "s%d" % int(Time.get_unix_time_from_system())


## Phone ထဲမှာ သိမ်းပြီး GitHub (token ရှိရင်) ကိုပါ ပို့တယ်။
func save_schedule() -> void:
	var f := FileAccess.open(SCHEDULE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(schedule_json())
		f.close()
	schedule_dirty = true
	save_settings()
	schedule_changed.emit()
	if gh_token != "":
		push_schedule()
	else:
		sync_state.emit(false, "Phone ထဲမှာပဲ သိမ်းထားတယ် (Settings မှာ GitHub token ထည့်မှ cloud က လိုက်မယ်)")


## manifest_url ကနေ repo/branch ကို ထုတ်တယ်: raw.githubusercontent.com/OWNER/REPO/BRANCH/...
func repo_info() -> Dictionary:
	var re := RegEx.new()
	re.compile("raw\\.githubusercontent\\.com/([^/]+)/([^/]+)/([^/]+)/")
	var m := re.search(manifest_url)
	if m == null:
		return {}
	return {"owner": m.get_string(1), "repo": m.get_string(2), "branch": m.get_string(3)}


func _api_url(info: Dictionary) -> String:
	return "https://api.github.com/repos/%s/%s/contents/config/schedule.json" % [info["owner"], info["repo"]]


func _api_headers() -> PackedStringArray:
	return PackedStringArray([
		"Authorization: Bearer " + gh_token,
		"Accept: application/vnd.github+json",
		"X-GitHub-Api-Version: 2022-11-28",
		"Content-Type: application/json",
	])


func _gh_request(url: String, method: int, body: String) -> Array:
	var req := HTTPRequest.new()
	req.timeout = 15.0  # VPN မပါရင် GitHub မရောက်တာ ကြာကြာမစောင့်ဘဲ အမြန် error ပြ
	add_child(req)
	var err := req.request(url, _api_headers(), method, body)
	if err != OK:
		req.queue_free()
		return [-1, 0, PackedByteArray()]
	var res: Array = await req.request_completed
	req.queue_free()
	return [res[0], res[1], res[3]]


func push_schedule() -> void:
	if _pushing:
		_push_again = true
		return
	var info := repo_info()
	if info.is_empty():
		sync_state.emit(false, "Manifest URL မှ repo ကို မသိနိုင်ပါ")
		return
	_pushing = true
	sync_state.emit(true, "GitHub ကို ပို့နေတယ်...")
	var last_msg := ""
	var ok := false
	var status := 0
	for attempt in range(2):
		# နောက်ဆုံး sha ကို အမြဲ အသစ်ယူ (cache မဖြစ်အောင် query ထပ်ထည့်)
		var sha := ""
		var got: Array = await _gh_request(_api_url(info) + "?ref=%s&_=%d" % [info["branch"], Time.get_ticks_msec()], HTTPClient.METHOD_GET, "")
		if got[0] == HTTPRequest.RESULT_SUCCESS and got[1] == 200:
			var d: Variant = JSON.parse_string((got[2] as PackedByteArray).get_string_from_utf8())
			if typeof(d) == TYPE_DICTIONARY:
				sha = str((d as Dictionary).get("sha", ""))
		elif got[1] == 401 or got[1] == 403:
			_pushing = false
			sync_state.emit(false, "Token မမှန်ဘူး/ခွင့်ပြုချက်မလုံလောက်ဘူး (HTTP %d) - Contents: Read and write လို" % got[1])
			return
		var payload := {
			"message": "schedule: update from app",
			"content": Marshalls.utf8_to_base64(schedule_json()),
			"branch": info["branch"],
		}
		if sha != "":
			payload["sha"] = sha
		var put: Array = await _gh_request(_api_url(info), HTTPClient.METHOD_PUT, JSON.stringify(payload))
		status = put[1]
		if put[0] == HTTPRequest.RESULT_SUCCESS and (put[1] == 200 or put[1] == 201):
			ok = true
			break
		var pd: Variant = JSON.parse_string((put[2] as PackedByteArray).get_string_from_utf8())
		var gm := ""
		if typeof(pd) == TYPE_DICTIONARY:
			gm = str((pd as Dictionary).get("message", ""))
		last_msg = "GET=%s sha=%s | %s" % [str(got[1]), "yes" if sha != "" else "no", gm.left(90)]
		if put[1] != 409 and put[1] != 422:
			break
	_pushing = false
	if ok:
		schedule_dirty = false
		save_settings()
		sync_state.emit(true, "GitHub ကို သိမ်းပြီးပြီ")
	else:
		if status == 0:
			sync_state.emit(false, "GitHub ကို မရောက်ဘူး (အင်တာနက်/VPN စစ်ပါ - မြန်မာမှာ GitHub API ကို VPN လိုနိုင်)")
		else:
			sync_state.emit(false, "GitHub သိမ်းလို့မရဘူး (HTTP %d) %s" % [status, last_msg])
	if _push_again:
		_push_again = false
		push_schedule()


## App ဖွင့်တိုင်း: ပို့မရသေးတာရှိရင် ပို့၊ မရှိရင် GitHub က ဇယားကို ယူတယ် (token ရှိမှ)။
func sync_schedule_on_start() -> void:
	if gh_token == "":
		return
	if schedule_dirty:
		push_schedule()
		return
	var info := repo_info()
	if info.is_empty():
		return
	var got: Array = await _gh_request(_api_url(info) + "?ref=" + str(info["branch"]), HTTPClient.METHOD_GET, "")
	if got[0] != HTTPRequest.RESULT_SUCCESS or got[1] != 200:
		return
	var d: Variant = JSON.parse_string((got[2] as PackedByteArray).get_string_from_utf8())
	if typeof(d) != TYPE_DICTIONARY:
		return
	var b64 := str((d as Dictionary).get("content", "")).replace("\n", "")
	var remote: Variant = JSON.parse_string(Marshalls.base64_to_utf8(b64))
	if typeof(remote) == TYPE_DICTIONARY and (remote as Dictionary).has("entries"):
		if JSON.stringify(remote) != JSON.stringify(schedule):
			schedule = remote
			_normalize_schedule()
			var f := FileAccess.open(SCHEDULE_PATH, FileAccess.WRITE)
			if f:
				f.store_string(schedule_json())
				f.close()
			schedule_changed.emit()
