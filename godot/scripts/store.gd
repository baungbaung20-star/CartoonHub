extends Node
## Autoload "Store": settings, manifest download, file cache.

signal manifest_loaded(items: Array)
signal manifest_failed(message: String)

const SETTINGS_PATH := "user://settings.cfg"
const CACHE_DIR := "user://cache"
const MANIFEST_CACHE := "user://cache/manifest.json"

var manifest_url: String = "https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/content/manifest.json"
var fb_page_url: String = "https://www.facebook.com/"
var items: Array = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	load_settings()
	_load_cached_manifest()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	manifest_url = str(cfg.get_value("app", "manifest_url", manifest_url))
	fb_page_url = str(cfg.get_value("app", "fb_page_url", fb_page_url))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("app", "manifest_url", manifest_url)
	cfg.set_value("app", "fb_page_url", fb_page_url)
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
