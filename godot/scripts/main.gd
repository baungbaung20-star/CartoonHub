extends Control
## Cartoon Hub - whole UI is built in code (modern dark cards, bottom navigation).

const C_BG := Color("0f1020")
const C_SURFACE := Color("1a1b30")
const C_SURFACE2 := Color("25274a")
const C_ACCENT := Color("7c5cff")
const C_ACCENT_SOFT := Color("b4a2ff")
const C_TEXT := Color("f2f3fa")
const C_MUTED := Color("9a9cb8")
const C_OK := Color("4ade80")

const SLOTS := [
	{"hour": 8, "slot": "joke", "name": "တစ်မျက်နှာဟာသ"},
	{"hour": 10, "slot": "english", "name": "English စာသင်"},
	{"hour": 12, "slot": "animation", "name": "Animation အတို"},
]

var _filter: String = "all"
var _pages: Array[Control] = []
var _nav: Array[Button] = []
var _feed_box: VBoxContainer
var _chips: Array[Button] = []
var _status: Label
var _toast_label: Label
var _next_label: Label
var _slot_rows: Array[Label] = []
var _in_manifest: LineEdit
var notify_plugin = null  # Android plugin "CartoonNotify" (ရှိမှသာ)
var _notify_btn: Button
var _in_fb: LineEdit


func _ready() -> void:
	theme = _make_theme()
	_setup_notify()
	_build_ui()
	Store.manifest_loaded.connect(_on_loaded)
	Store.manifest_failed.connect(_on_failed)
	_rebuild_feed()
	Store.refresh()
	var t := Timer.new()
	t.wait_time = 1.0
	t.autostart = true
	t.timeout.connect(_tick)
	add_child(t)
	_tick()


# Android မှာ plugin ပါရင်ပဲ ချိတ်တယ်။ App ဖွင့်တိုင်း manifest URL ပေးပြီး alarm ကို ပြန်ချိန်တယ် (Taw Daw Daily နည်းအတိုင်း)
func _setup_notify() -> void:
	if OS.get_name() != "Android" or not Engine.has_singleton("CartoonNotify"):
		return
	notify_plugin = Engine.get_singleton("CartoonNotify")
	notify_plugin.setManifestUrl(Store.manifest_url)
	if notify_plugin.isEnabled():
		notify_plugin.setEnabled(true)


# ------------------------------------------------------------------ theme & helpers

func _make_theme() -> Theme:
	var t := Theme.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Noto Sans Myanmar", "Padauk", "Myanmar Text", "Noto Sans", "sans-serif"])
	t.default_font = f
	t.default_font_size = 28
	return t


func _flat(color: Color, radius: int, pad: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


func _panel(color: Color, radius: int, pad: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _flat(color, radius, pad))
	return p


func _label(text: String, size: int = 28, color: Color = C_TEXT, wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _button(text: String, primary: bool = false, height: int = 76) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	var base := C_ACCENT if primary else C_SURFACE2
	b.add_theme_stylebox_override("normal", _flat(base, 22, 12))
	b.add_theme_stylebox_override("hover", _flat(base.lightened(0.08), 22, 12))
	b.add_theme_stylebox_override("pressed", _flat(base.darkened(0.15), 22, 12))
	b.add_theme_stylebox_override("disabled", _flat(C_SURFACE, 22, 12))
	b.add_theme_color_override("font_color", C_TEXT)
	b.add_theme_color_override("font_disabled_color", C_MUTED)
	b.add_theme_font_size_override("font_size", 26)
	return b


func _slot_name(slot: String) -> String:
	for s in SLOTS:
		if s["slot"] == slot:
			return s["name"]
	return slot


func _toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.4)
	tw.tween_property(_toast_label, "modulate:a", 0.0, 0.5)


# ------------------------------------------------------------------ layout

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 56)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	margin.add_child(root)

	root.add_child(_build_header())

	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(stack)
	_pages = [_build_feed_page(), _build_schedule_page(), _build_settings_page()]
	for p in _pages:
		p.set_anchors_preset(Control.PRESET_FULL_RECT)
		stack.add_child(p)

	root.add_child(_build_nav())

	_toast_label = _label("", 26, C_TEXT, false)
	_toast_label.add_theme_stylebox_override("normal", _flat(C_SURFACE2, 24, 16))
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_label.position.y = -220
	_toast_label.modulate.a = 0.0
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_label)

	_show_page(0)


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)

	var avatar_frame := PanelContainer.new()
	avatar_frame.custom_minimum_size = Vector2(96, 96)
	avatar_frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	avatar_frame.add_theme_stylebox_override("panel", _flat(C_SURFACE2, 48))
	var av := TextureRect.new()
	av.texture = load("res://assets/characters.jpg")
	av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar_frame.add_child(av)
	row.add_child(avatar_frame)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(_label("Cartoon Hub", 38, C_TEXT, false))
	_status = _label("Loading...", 22, C_MUTED, false)
	col.add_child(_status)
	row.add_child(col)

	var refresh := _button("Refresh", false, 72)
	refresh.size_flags_horizontal = Control.SIZE_SHRINK_END
	refresh.custom_minimum_size = Vector2(170, 72)
	refresh.pressed.connect(_on_refresh)
	row.add_child(refresh)
	return row


func _build_nav() -> Control:
	var bar := _panel(C_SURFACE, 32, 10)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	bar.add_child(row)
	var names := ["Feed", "Schedule", "Settings"]
	for i in names.size():
		var b := _button(names[i], false, 72)
		b.pressed.connect(_show_page.bind(i))
		row.add_child(b)
		_nav.append(b)
	return bar


func _show_page(idx: int) -> void:
	for i in _pages.size():
		_pages[i].visible = (i == idx)
	for i in _nav.size():
		var primary := (i == idx)
		var base := C_ACCENT if primary else Color(0, 0, 0, 0)
		_nav[i].add_theme_stylebox_override("normal", _flat(base, 22, 12))
		_nav[i].add_theme_stylebox_override("hover", _flat(base, 22, 12))
		_nav[i].add_theme_stylebox_override("pressed", _flat(C_ACCENT.darkened(0.15), 22, 12))
		_nav[i].add_theme_color_override("font_color", C_TEXT if primary else C_MUTED)


# ------------------------------------------------------------------ feed page

func _build_feed_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 16)

	var scroll_chips := ScrollContainer.new()
	scroll_chips.custom_minimum_size = Vector2(0, 76)
	scroll_chips.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 12)
	scroll_chips.add_child(chip_row)
	var defs := [["all", "All"], ["joke", "ဟာသ"], ["english", "English"], ["animation", "Animation"]]
	for d in defs:
		var c := _button(d[1], false, 64)
		c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		c.custom_minimum_size = Vector2(150, 64)
		c.set_meta("key", d[0])
		c.pressed.connect(_set_filter.bind(d[0]))
		chip_row.add_child(c)
		_chips.append(c)
	page.add_child(scroll_chips)
	_style_chips()

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_feed_box = VBoxContainer.new()
	_feed_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feed_box.add_theme_constant_override("separation", 24)
	scroll.add_child(_feed_box)
	page.add_child(scroll)
	return page


func _style_chips() -> void:
	for c in _chips:
		var active: bool = (c.get_meta("key") == _filter)
		var base := C_ACCENT if active else C_SURFACE
		c.add_theme_stylebox_override("normal", _flat(base, 32, 12))
		c.add_theme_stylebox_override("hover", _flat(base, 32, 12))
		c.add_theme_stylebox_override("pressed", _flat(base.darkened(0.1), 32, 12))


func _set_filter(key: String) -> void:
	_filter = key
	_style_chips()
	_rebuild_feed()


func _rebuild_feed() -> void:
	for c in _feed_box.get_children():
		c.queue_free()
	var shown := 0
	for raw in Store.items:
		var it: Dictionary = raw
		if _filter != "all" and str(it.get("slot", "")) != _filter:
			continue
		_feed_box.add_child(_build_card(it))
		shown += 1
	if shown == 0:
		_feed_box.add_child(_label("ပေါ်စရာ content မရှိသေးပါ။ Refresh နှိပ်ပါ သို့မဟုတ် Settings မှာ Manifest URL စစ်ပါ။", 26, C_MUTED))


func _build_card(it: Dictionary) -> Control:
	var card := _panel(C_SURFACE, 32, 22)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	card.add_child(v)

	var slot := str(it.get("slot", ""))
	var top := HBoxContainer.new()
	top.add_child(_label(_slot_name(slot), 24, C_ACCENT_SOFT))
	var created := str(it.get("created", "")).substr(0, 10)
	var date_l := _label(created, 22, C_MUTED, false)
	top.add_child(date_l)
	v.add_child(top)

	# image / video frame with rounded corners
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(0, 600)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.add_theme_stylebox_override("panel", _flat(C_SURFACE2, 24))
	var tex := TextureRect.new()
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(tex)
	v.add_child(frame)
	_load_image_into(tex, str(it.get("image", "")))

	v.add_child(_label(str(it.get("title", "")), 34, C_TEXT))

	if slot == "english":
		var box := _panel(C_SURFACE2, 20, 18)
		var bv := VBoxContainer.new()
		bv.add_child(_label(str(it.get("english", "")), 36, C_OK))
		bv.add_child(_label(str(it.get("meaning", "")), 28, C_TEXT))
		box.add_child(bv)
		v.add_child(box)

	var cap := str(it.get("caption", ""))
	if cap != "":
		v.add_child(_label(cap, 26, C_MUTED))

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 12)
	if str(it.get("type", "")) == "video":
		var play := _button("Play", true)
		play.pressed.connect(_play_video.bind(it, frame, play))
		row1.add_child(play)
	var copy := _button("Copy caption", true)
	copy.pressed.connect(_copy_caption.bind(it))
	row1.add_child(copy)
	v.add_child(row1)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	var open_media := _button("Open file")
	open_media.pressed.connect(_open_media.bind(it))
	row2.add_child(open_media)
	var fb := _button("Open Facebook")
	fb.pressed.connect(_open_fb)
	row2.add_child(fb)
	v.add_child(row2)
	return card


func _load_image_into(tex: TextureRect, rel: String) -> void:
	var path: String = await Store.fetch_file(rel)
	if path == "" or not is_instance_valid(tex):
		return
	var img := Image.load_from_file(path)
	if img != null:
		tex.texture = ImageTexture.create_from_image(img)


func _full_text(it: Dictionary) -> String:
	var parts: PackedStringArray = []
	parts.append(str(it.get("title", "")))
	if str(it.get("slot", "")) == "english":
		parts.append("%s\n%s" % [it.get("english", ""), it.get("meaning", "")])
	var cap := str(it.get("caption", ""))
	if cap != "":
		parts.append(cap)
	var tags := str(it.get("hashtags", ""))
	if tags != "":
		parts.append(tags)
	return "\n\n".join(parts)


func _copy_caption(it: Dictionary) -> void:
	DisplayServer.clipboard_set(_full_text(it))
	_toast("Caption copied")


func _open_media(it: Dictionary) -> void:
	var rel := str(it.get("video_mp4", "")) if str(it.get("type", "")) == "video" else str(it.get("image", ""))
	if rel == "":
		return
	OS.shell_open(Store.file_url(rel))
	_toast("Browser မှာ ဖွင့်ပြီး ဖိုင်ကို သိမ်း/မျှဝေပါ")


func _open_fb() -> void:
	OS.shell_open(Store.fb_page_url)


func _play_video(it: Dictionary, frame: PanelContainer, btn: Button) -> void:
	btn.disabled = true
	btn.text = "Loading..."
	var path: String = await Store.fetch_file(str(it.get("video_ogv", "")))
	if path == "":
		btn.disabled = false
		btn.text = "Play"
		_toast("Video download မအောင်မြင်ပါ")
		return
	var vs := VideoStreamTheora.new()
	vs.file = path
	var player := VideoStreamPlayer.new()
	player.stream = vs
	player.expand = true
	player.loop = true
	frame.add_child(player)
	player.play()
	btn.text = "Playing"


# ------------------------------------------------------------------ schedule page

func _build_schedule_page() -> Control:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 18)
	scroll.add_child(v)

	var hero := _panel(C_ACCENT, 32, 26)
	var hv := VBoxContainer.new()
	hv.add_child(_label("နောက်တစ်ခါ", 24, Color(1, 1, 1, 0.8), false))
	_next_label = _label("--", 40, Color.WHITE)
	hv.add_child(_next_label)
	hero.add_child(hv)
	v.add_child(hero)

	_slot_rows.clear()
	for s in SLOTS:
		var card := _panel(C_SURFACE, 28, 22)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 18)
		var time_l := _label("%02d:00" % int(s["hour"]), 40, C_ACCENT_SOFT, false)
		r.add_child(time_l)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(_label(str(s["name"]), 30, C_TEXT))
		var st := _label("", 22, C_MUTED)
		col.add_child(st)
		_slot_rows.append(st)
		r.add_child(col)
		card.add_child(r)
		v.add_child(card)

	var how := _panel(C_SURFACE, 28, 22)
	var hv2 := VBoxContainer.new()
	hv2.add_theme_constant_override("separation", 12)
	hv2.add_child(_label("Notification", 30, C_TEXT))
	if notify_plugin == null:
		hv2.add_child(_label("ဒီ build မှာ notification plugin မပါပါ (GitHub Actions နဲ့ build လုပ်ထားတဲ့ APK မှာသာ ပါပါတယ်)။", 24, C_MUTED))
	else:
		hv2.add_child(_label("၈ နာရီ၊ ၁၀ နာရီ၊ ၁၂ နာရီ မှာ ပုံနဲ့အတူ အလိုအလျောက် သတိပေးပါမယ်။ App ပိတ်ထားလည်း ရပါတယ်။", 24, C_MUTED))
		_notify_btn = _button("", true)
		_notify_btn.pressed.connect(_toggle_notify)
		hv2.add_child(_notify_btn)
		var status := _button("Status / test")
		status.pressed.connect(_open_status)
		hv2.add_child(status)
		_refresh_notify_btn()
	how.add_child(hv2)
	v.add_child(how)
	return scroll


func _tick() -> void:
	if _next_label == null:
		return
	var now := Time.get_datetime_dict_from_system()
	var now_s: int = int(now["hour"]) * 3600 + int(now["minute"]) * 60 + int(now["second"])
	var best_idx := -1
	var best_delta := 999999
	for i in SLOTS.size():
		var target: int = int(SLOTS[i]["hour"]) * 3600
		var delta := target - now_s
		if delta <= 0:
			delta += 86400
		if delta < best_delta:
			best_delta = delta
			best_idx = i
	var h := best_delta / 3600
	var m := (best_delta % 3600) / 60
	var s := best_delta % 60
	_next_label.text = "%s\n%02d:%02d:%02d" % [SLOTS[best_idx]["name"], h, m, s]
	var done_today := {}
	var today := "%04d-%02d-%02d" % [int(now["year"]), int(now["month"]), int(now["day"])]
	for raw in Store.items:
		var it: Dictionary = raw
		if str(it.get("created", "")).begins_with(today):
			done_today[str(it.get("slot", ""))] = true
	for i in SLOTS.size():
		_slot_rows[i].text = "ဒီနေ့ content ရောက်ပြီ" if done_today.has(SLOTS[i]["slot"]) else "စောင့်ဆိုင်းနေသည်"


# ------------------------------------------------------------------ settings page

func _build_settings_page() -> Control:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 14)
	scroll.add_child(v)

	v.add_child(_label("Manifest URL", 26, C_MUTED))
	_in_manifest = _line(Store.manifest_url)
	v.add_child(_in_manifest)
	v.add_child(_label("Facebook page URL", 26, C_MUTED))
	_in_fb = _line(Store.fb_page_url)
	v.add_child(_in_fb)

	var save := _button("Save", true)
	save.pressed.connect(_save_settings)
	v.add_child(save)
	var clear := _button("Clear image cache")
	clear.pressed.connect(_clear_cache)
	v.add_child(clear)
	return scroll


func _line(text: String) -> LineEdit:
	var l := LineEdit.new()
	l.text = text
	l.custom_minimum_size = Vector2(0, 76)
	l.add_theme_stylebox_override("normal", _flat(C_SURFACE, 20, 16))
	l.add_theme_stylebox_override("focus", _flat(C_SURFACE2, 20, 16))
	l.add_theme_color_override("font_color", C_TEXT)
	l.add_theme_font_size_override("font_size", 24)
	return l


func _save_settings() -> void:
	Store.manifest_url = _in_manifest.text.strip_edges()
	Store.fb_page_url = _in_fb.text.strip_edges()
	Store.save_settings()
	if notify_plugin != null:
		notify_plugin.setManifestUrl(Store.manifest_url)
	_toast("Saved")
	Store.refresh()


func _clear_cache() -> void:
	var d := DirAccess.open(Store.CACHE_DIR)
	if d:
		for f in d.get_files():
			if f != "manifest.json":
				d.remove(f)
	_toast("Cache cleared")
	_rebuild_feed()


# ------------------------------------------------------------------ notification

func _refresh_notify_btn() -> void:
	if _notify_btn == null or notify_plugin == null:
		return
	_notify_btn.text = "Notifications: " + ("ON" if bool(notify_plugin.isEnabled()) else "OFF")


func _toggle_notify() -> void:
	var on: bool = bool(notify_plugin.isEnabled())
	notify_plugin.setManifestUrl(Store.manifest_url)
	notify_plugin.setEnabled(not on)
	_refresh_notify_btn()
	if on:
		_toast("Notifications off")
	elif bool(notify_plugin.canExactAlarm()):
		_toast("Notifications on")
	else:
		_toast("Notifications on (အချိန် အနည်းငယ် နောက်ကျနိုင်)")


func _open_status() -> void:
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.6)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	var center := MarginContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		center.add_theme_constant_override("margin_" + side, 40 if side in ["left", "right"] else 160)
	overlay.add_child(center)
	var card := _panel(C_SURFACE, 32, 24)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	card.add_child(v)
	v.add_child(_label("Notification status", 32, C_TEXT))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var info := _label(str(notify_plugin.getStatus()), 22, C_OK)
	info.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	sc.add_child(info)
	v.add_child(sc)
	var test := _button("Send test notification", true)
	test.pressed.connect(func() -> void:
		notify_plugin.testNotify()
		_toast("Test notification sent"))
	v.add_child(test)
	var close := _button("Close")
	close.pressed.connect(overlay.queue_free)
	v.add_child(close)


# ------------------------------------------------------------------ data callbacks

func _on_refresh() -> void:
	_status.text = "Loading..."
	Store.refresh()


func _on_loaded(items: Array) -> void:
	_status.text = "%d posts" % items.size()
	_rebuild_feed()


func _on_failed(message: String) -> void:
	_status.text = "Offline (cached)" if Store.items.size() > 0 else "Error"
	_toast(message)
