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

const TYPE_NAMES := {
	"joke": "တစ်မျက်နှာဟာသ",
	"english": "English စာသင်",
	"animation": "Animation အတို",
	"random": "Random (ရောနှော)",
}
const DAY_NAMES := ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
const TZ_OFFSET := 23400  # Myanmar time = UTC+6:30

var _filter: String = "all"
var _pages: Array[Control] = []
var _nav: Array[Button] = []
var _feed_box: VBoxContainer
var _chips: Array[Button] = []
var _status: Label
var _toast_label: Label
var _next_label: Label
var _sched_box: VBoxContainer
var _sync_label: Label
var _in_token: LineEdit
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
	Store.schedule_changed.connect(_on_schedule_changed)
	Store.sync_state.connect(_on_sync_state)
	_rebuild_feed()
	Store.refresh()
	_push_schedule_to_plugin()
	Store.sync_schedule_on_start()
	Data.refresh_all()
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
	notify_plugin.setGithubToken(Store.gh_token)
	notify_plugin.setSchedule(Store.schedule_json())
	if notify_plugin.isEnabled():
		notify_plugin.setEnabled(true)


# ------------------------------------------------------------------ touch scrolling
# Button/Panel တွေပေါ်ကနေ ဆွဲရင် Godot ရဲ့ ပင်ကိုယ် ScrollContainer drag က မစတတ်လို့
# (ခလုတ်က event ကိုယူလိုက်တယ်) ဘယ်နေရာကဆွဲဆွဲ အပေါ်အောက် scroll ဖြစ်အောင် ကိုယ်ပိုင် handler သုံးတယ်။

var _drag_target: ScrollContainer = null
var _drag_vel: float = 0.0
var _touching: bool = false


func _vscroll(sc: ScrollContainer) -> void:
	sc.add_to_group("vscroll")
	sc.scroll_deadzone = 1000000  # ပင်ကိုယ် drag-scroll ကို ပိတ် (ကိုယ်ပိုင်ပဲ သုံး၊ mouse wheel ကတော့ ရ)


func _scroll_at(pos: Vector2) -> ScrollContainer:
	var list := get_tree().get_nodes_in_group("vscroll")
	for i in range(list.size() - 1, -1, -1):
		var sc := list[i] as ScrollContainer
		if sc.is_visible_in_tree() and sc.get_global_rect().has_point(pos):
			return sc
	return null


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		_touching = t.pressed
		if t.pressed:
			_drag_target = _scroll_at(t.position)
			_drag_vel = 0.0
	elif event is InputEventScreenDrag and _drag_target != null and is_instance_valid(_drag_target):
		var d := event as InputEventScreenDrag
		_drag_target.scroll_vertical -= int(d.relative.y)
		_drag_vel = d.velocity.y


func _process(delta: float) -> void:
	if _touching or _drag_target == null or not is_instance_valid(_drag_target):
		return
	if absf(_drag_vel) < 30.0:
		_drag_vel = 0.0
		return
	_drag_target.scroll_vertical -= int(_drag_vel * delta)
	_drag_vel *= pow(0.04, delta)  # ~၁ စက္ကန့်လောက်မှာ ရပ်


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
	return str(TYPE_NAMES.get(slot, slot))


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
	_pages = [_build_feed_page(), _build_schedule_page(), _build_data_page(), _build_settings_page()]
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
	var names := ["Feed", "Schedule", "Data", "Settings"]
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
	_vscroll(scroll)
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
	frame.custom_minimum_size = Vector2(0, 400)
	# ပုံက စတုရန်း - ကျယ်သလောက် အမြင့်ကိုလိုက်ပြင် (ဖြတ်မပြတော့ဘဲ ပုံအပြည့်ပြ၊ အောက်က စာမပြတ်အောင်)
	frame.resized.connect(func() -> void: frame.custom_minimum_size.y = frame.size.x)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.add_theme_stylebox_override("panel", _flat(C_SURFACE2, 24))
	var tex := TextureRect.new()
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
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
	_vscroll(scroll)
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

	_sched_box = VBoxContainer.new()
	_sched_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sched_box.add_theme_constant_override("separation", 14)
	v.add_child(_sched_box)

	var add := _button("+ အချိန်ဇယား အသစ်ထည့်", true)
	add.pressed.connect(_open_editor.bind(-1))
	v.add_child(add)

	_sync_label = _label("", 22, C_MUTED)
	v.add_child(_sync_label)

	var how := _panel(C_SURFACE, 28, 22)
	var hv2 := VBoxContainer.new()
	hv2.add_theme_constant_override("separation", 12)
	hv2.add_child(_label("Notification", 30, C_TEXT))
	if notify_plugin == null:
		hv2.add_child(_label("ဒီ build မှာ notification plugin မပါပါ (GitHub Actions နဲ့ build လုပ်ထားတဲ့ APK မှာသာ ပါပါတယ်)။", 24, C_MUTED))
	else:
		hv2.add_child(_label("ဇယားထဲက အချိန်တိုင်း ပုံနဲ့အတူ အလိုအလျောက် သတိပေးပါမယ်။ App ပိတ်ထားလည်း ရပါတယ်။", 24, C_MUTED))
		_notify_btn = _button("", true)
		_notify_btn.pressed.connect(_toggle_notify)
		hv2.add_child(_notify_btn)
		var status := _button("Status / test")
		status.pressed.connect(_open_status)
		hv2.add_child(status)
		_refresh_notify_btn()
	how.add_child(hv2)
	v.add_child(how)

	_rebuild_schedule()
	return scroll


func _days_text(days: Array) -> String:
	if days.size() == 7:
		return "နေ့တိုင်း"
	if days.is_empty():
		return "(ရက်မရွေးထား)"
	var out: PackedStringArray = []
	for d in days:
		out.append(DAY_NAMES[int(d) - 1])
	return " ".join(out)


func _rebuild_schedule() -> void:
	if _sched_box == null:
		return
	for c in _sched_box.get_children():
		c.queue_free()
	var es := Store.entries()
	if es.is_empty():
		_sched_box.add_child(_label("အချိန်ဇယား မရှိသေးပါ။ အောက်က ခလုတ်နဲ့ ထည့်ပါ။", 26, C_MUTED))
	for i in es.size():
		_sched_box.add_child(_build_entry_card(i, es[i]))


func _build_entry_card(idx: int, e: Dictionary) -> Control:
	var card := _panel(C_SURFACE, 28, 22)
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 16)
	var on: bool = bool(e.get("enabled", true))
	var time_l := _label(str(e.get("time", "--:--")), 42, C_ACCENT_SOFT if on else C_MUTED, false)
	r.add_child(time_l)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_label(_slot_name(str(e.get("type", ""))), 28, C_TEXT if on else C_MUTED))
	col.add_child(_label(_days_text(e.get("days", [])), 22, C_MUTED))
	var st := _label(_entry_status(e), 22, C_OK if _entry_done_today(e) else C_MUTED)
	col.add_child(st)
	r.add_child(col)
	var sw := CheckButton.new()
	sw.button_pressed = on
	sw.focus_mode = Control.FOCUS_NONE
	sw.toggled.connect(_toggle_entry.bind(idx))
	r.add_child(sw)
	var edit := _button("ပြင်မယ်", false, 64)
	edit.pressed.connect(_open_editor.bind(idx))
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 12)
	wrap.add_child(r)
	wrap.add_child(edit)
	card.add_child(wrap)
	return card


func _entry_done_today(e: Dictionary) -> bool:
	var today := _mmt_date_string(Time.get_unix_time_from_system())
	for raw in Store.items:
		var it: Dictionary = raw
		if str(it.get("schedule_id", "")) == str(e.get("id", "")) and str(it.get("scheduled_date", "")) == today:
			return true
	return false


func _entry_status(e: Dictionary) -> String:
	return "ဒီနေ့ content ရောက်ပြီ" if _entry_done_today(e) else "ဒီနေ့ စောင့်ဆိုင်းနေသည်"


func _toggle_entry(pressed: bool, idx: int) -> void:
	var es := Store.entries()
	if idx < 0 or idx >= es.size():
		return
	es[idx]["enabled"] = pressed
	_commit_schedule()


func _commit_schedule() -> void:
	Store.save_schedule()
	_push_schedule_to_plugin()
	_rebuild_schedule()


func _push_schedule_to_plugin() -> void:
	if notify_plugin != null:
		notify_plugin.setSchedule(Store.schedule_json())


func _on_schedule_changed() -> void:
	_rebuild_schedule()
	_push_schedule_to_plugin()


func _on_sync_state(ok: bool, message: String) -> void:
	if _sync_label:
		_sync_label.text = message
		_sync_label.add_theme_color_override("font_color", C_OK if ok else Color("fbbf24"))


# ---- time helpers (Myanmar time, independent of the phone's time zone)

func _mmt_date_string(unix: float) -> String:
	var d := Time.get_datetime_dict_from_unix_time(int(unix) + TZ_OFFSET)
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]


func _iso_weekday(unix_mmt_shifted: int) -> int:
	var d := Time.get_datetime_dict_from_unix_time(unix_mmt_shifted)
	var w := int(d["weekday"])  # 0 = Sunday
	return 7 if w == 0 else w


func _next_run() -> Dictionary:
	var now := int(Time.get_unix_time_from_system())
	var day0 := int(floor(float(now + TZ_OFFSET) / 86400.0)) * 86400 - TZ_OFFSET  # MMT midnight (unix)
	var best := -1
	var best_e: Dictionary = {}
	for off in 8:
		for raw in Store.entries():
			var e: Dictionary = raw
			if not bool(e.get("enabled", true)):
				continue
			var hm := str(e.get("time", "")).split(":")
			if hm.size() < 2:
				continue
			var t := day0 + off * 86400 + int(hm[0]) * 3600 + int(hm[1]) * 60
			if t <= now:
				continue
			if not (e.get("days", []) as Array).has(_iso_weekday(t + TZ_OFFSET)):
				continue
			if best < 0 or t < best:
				best = t
				best_e = e
	return {"t": best, "e": best_e}


func _tick() -> void:
	if _next_label == null:
		return
	var nr := _next_run()
	if int(nr["t"]) < 0:
		_next_label.text = "ဇယားမရှိ / အားလုံးပိတ်ထား"
		return
	var delta := int(nr["t"]) - int(Time.get_unix_time_from_system())
	var e: Dictionary = nr["e"]
	_next_label.text = "%s\n%02d:%02d:%02d" % [_slot_name(str(e.get("type", ""))), delta / 3600, (delta % 3600) / 60, delta % 60]


# ---- editor dialog

func _open_editor(idx: int) -> void:
	var is_new := idx < 0
	var e: Dictionary
	if is_new:
		e = {"id": Store.new_entry_id(), "time": "08:00", "type": "joke", "days": [1, 2, 3, 4, 5, 6, 7],
			"enabled": true, "text_size": "auto", "text_pos": "bottom"}
	else:
		e = (Store.entries()[idx] as Dictionary).duplicate(true)
	var hm := str(e["time"]).split(":")
	var state := {"h": int(hm[0]), "m": int(hm[1]), "type": str(e["type"]), "days": (e["days"] as Array).duplicate(),
		"size": str(e.get("text_size", "auto")), "pos": str(e.get("text_pos", "bottom"))}

	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.65)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 70)
	margin.add_theme_constant_override("margin_bottom", 70)
	overlay.add_child(margin)
	var card := _panel(C_SURFACE, 32, 22)
	margin.add_child(card)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	card.add_child(outer)
	outer.add_child(_label("အချိန်ဇယား အသစ်" if is_new else "အချိန်ဇယား ပြင်မယ်", 32, C_TEXT))

	var sc := ScrollContainer.new()
	_vscroll(sc)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 14)
	sc.add_child(v)

	# time steppers
	v.add_child(_label("အချိန် (မြန်မာစံတော်ချိန်)", 24, C_MUTED))
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 10)
	var h_lbl := _label("", 46, C_ACCENT_SOFT, false)
	var m_lbl := _label("", 46, C_ACCENT_SOFT, false)
	var upd := func() -> void:
		h_lbl.text = "%02d" % state["h"]
		m_lbl.text = "%02d" % state["m"]
	trow.add_child(_stepper_btn("-", func() -> void:
		state["h"] = (int(state["h"]) + 23) % 24
		upd.call()))
	trow.add_child(h_lbl)
	trow.add_child(_stepper_btn("+", func() -> void:
		state["h"] = (int(state["h"]) + 1) % 24
		upd.call()))
	trow.add_child(_label(":", 46, C_TEXT, false))
	trow.add_child(_stepper_btn("-", func() -> void:
		state["m"] = (int(state["m"]) + 55) % 60
		upd.call()))
	trow.add_child(m_lbl)
	trow.add_child(_stepper_btn("+", func() -> void:
		state["m"] = (int(state["m"]) + 5) % 60
		upd.call()))
	v.add_child(trow)
	upd.call()

	# type
	v.add_child(_label("Content အမျိုးအစား", 24, C_MUTED))
	v.add_child(_choice_row(Store.TYPES, func(k: String) -> String: return _slot_name(k), state, "type"))

	# days
	v.add_child(_label("ရက်များ", 24, C_MUTED))
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 6)
	for i in 7:
		var b := _button(DAY_NAMES[i], false, 64)
		b.add_theme_font_size_override("font_size", 20)
		var day := i + 1
		var paint := func() -> void:
			var on: bool = (state["days"] as Array).has(day)
			var base := C_ACCENT if on else C_SURFACE2
			b.add_theme_stylebox_override("normal", _flat(base, 18, 6))
			b.add_theme_stylebox_override("hover", _flat(base, 18, 6))
		b.pressed.connect(func() -> void:
			var arr: Array = state["days"]
			if arr.has(day):
				arr.erase(day)
			else:
				arr.append(day)
				arr.sort()
			paint.call())
		paint.call()
		drow.add_child(b)
	v.add_child(drow)

	# text options
	v.add_child(_label("ပုံပေါ်က စာလုံးအရွယ်", 24, C_MUTED))
	v.add_child(_choice_row(["small", "auto", "large"], func(k: String) -> String: return {"small": "သေး", "auto": "Auto", "large": "ကြီး"}[k], state, "size"))
	v.add_child(_label("စာနေရာ", 24, C_MUTED))
	v.add_child(_choice_row(["top", "center", "bottom"], func(k: String) -> String: return {"top": "အပေါ်", "center": "အလယ်", "bottom": "အောက်"}[k], state, "pos"))

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	var save := _button("Save", true)
	save.pressed.connect(func() -> void:
		e["time"] = "%02d:%02d" % [state["h"], state["m"]]
		e["type"] = state["type"]
		e["days"] = state["days"]
		e["text_size"] = state["size"]
		e["text_pos"] = state["pos"]
		if (e["days"] as Array).is_empty():
			_toast("ရက် အနည်းဆုံး တစ်ရက် ရွေးပါ")
			return
		if is_new:
			Store.entries().append(e)
		else:
			Store.entries()[idx] = e
		overlay.queue_free()
		_commit_schedule())
	btns.add_child(save)
	if not is_new:
		var del := _button("ဖျက်မယ်")
		del.pressed.connect(func() -> void:
			Store.entries().remove_at(idx)
			overlay.queue_free()
			_commit_schedule())
		btns.add_child(del)
	var cancel := _button("မလုပ်တော့ဘူး")
	cancel.pressed.connect(overlay.queue_free)
	btns.add_child(cancel)
	outer.add_child(btns)


func _stepper_btn(text: String, cb: Callable) -> Button:
	var b := _button(text, false, 72)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.custom_minimum_size = Vector2(84, 72)
	b.pressed.connect(cb)
	return b


## Single-choice chip row bound to state[key].
func _choice_row(keys: Array, namer: Callable, state: Dictionary, key: String) -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	var chips: Array = []
	var paint := func() -> void:
		for c in chips:
			var on: bool = (str(c.get_meta("k")) == str(state[key]))
			var base := C_ACCENT if on else C_SURFACE2
			c.add_theme_stylebox_override("normal", _flat(base, 24, 10))
			c.add_theme_stylebox_override("hover", _flat(base, 24, 10))
	for k in keys:
		var b := _button(str(namer.call(k)), false, 64)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.add_theme_font_size_override("font_size", 24)
		b.set_meta("k", k)
		b.pressed.connect(func() -> void:
			state[key] = k
			paint.call())
		chips.append(b)
		flow.add_child(b)
	paint.call()
	return flow


# ------------------------------------------------------------------ settings page

func _build_settings_page() -> Control:
	var scroll := ScrollContainer.new()
	_vscroll(scroll)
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
	v.add_child(_label("GitHub token (အချိန်ဇယားကို cloud ကို ပို့ဖို့)", 26, C_MUTED))
	_in_token = _line(Store.gh_token)
	_in_token.secret = true
	v.add_child(_in_token)
	var info := Store.repo_info()
	var repo_txt := "Repo: %s/%s (%s)" % [info.get("owner", "?"), info.get("repo", "?"), info.get("branch", "?")] if not info.is_empty() else "Repo ကို Manifest URL ကနေ မသိနိုင်ပါ"
	v.add_child(_label(repo_txt + "\nToken: GitHub → Settings → Developer settings → Fine-grained tokens → ဒီ repo တစ်ခုတည်း၊ Contents: Read and write။", 20, C_MUTED))

	v.add_child(_label("AI ဘယ်ကနေ ထုတ်မလဲ (Generation sources)", 26, C_MUTED))
	v.add_child(_label("တစ်ခုတည်းရွေးရင် အဲဒါပဲသုံး၊ များများရွေးရင် ရွေးထားတာတွေထဲက random။ အားလုံးရွေးရင် Random။ စည်းမျဉ်းတွေကိုတော့ အမြဲသုံးမယ်။ Data မရှိရင် တခြားရွေးထားတာ၊ မရှိရင် AI 100%။ (သိမ်းရင် VPN လို)", 20, C_MUTED))
	var src_names := {"keys": "Key / ခေါင်းစဉ်", "examples": "နမူနာ", "drafts": "ဟာသအကြမ်း", "free": "AI 100% (free)"}
	var src_boxes: Dictionary = {}
	for sk in Data.SOURCES:
		var cb := CheckBox.new()
		cb.text = src_names[sk]
		cb.add_theme_font_size_override("font_size", 26)
		cb.custom_minimum_size = Vector2(0, 64)
		cb.button_pressed = sk in Data.settings.get("sources", Data.SOURCES)
		cb.toggled.connect(func(_p: bool) -> void:
			var sel: Array = []
			for k in Data.SOURCES:
				if (src_boxes[k] as CheckBox).button_pressed:
					sel.append(k)
			if sel.is_empty():
				(src_boxes[sk] as CheckBox).set_pressed_no_signal(true)
				_toast("အနည်းဆုံး တစ်ခုရွေးပါ")
				return
			Data.set_sources(sel))
		src_boxes[sk] = cb
		v.add_child(cb)
	Data.changed.connect(func(k: String) -> void:
		if k == "generation":
			for sk2 in Data.SOURCES:
				(src_boxes[sk2] as CheckBox).set_pressed_no_signal(sk2 in Data.settings.get("sources", Data.SOURCES)))

	v.add_child(_label("ပုံထဲက စာအများဆုံး စာလုံးရေ (GitHub နဲ့ တူတူ)", 24, C_MUTED))
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 10)
	var mlab := _label(str(Data.settings.get("max_chars", 90)), 32, C_TEXT, false)
	mlab.custom_minimum_size = Vector2(100, 0)
	mlab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bump := func(delta: int) -> void:
		Data.set_max_chars(int(Data.settings.get("max_chars", 90)) + delta)
	mrow.add_child(_stepper_btn("-10", func() -> void: bump.call(-10)))
	mrow.add_child(mlab)
	mrow.add_child(_stepper_btn("+10", func() -> void: bump.call(10)))
	v.add_child(mrow)
	Data.changed.connect(func(k2: String) -> void:
		if k2 == "generation":
			mlab.text = str(Data.settings.get("max_chars", 90)))

	var save := _button("Save", true)
	save.pressed.connect(_save_settings)
	v.add_child(save)
	var clear := _button("Clear image cache")
	clear.pressed.connect(_clear_cache)
	v.add_child(clear)
	return scroll


func _build_data_page() -> Control:
	var pg: VBoxContainer = preload("res://scripts/data_page.gd").new()
	pg.setup(self)
	return pg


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
	Store.gh_token = _in_token.text.strip_edges()
	Store.save_settings()
	if notify_plugin != null:
		notify_plugin.setManifestUrl(Store.manifest_url)
		notify_plugin.setGithubToken(Store.gh_token)
	_toast("Saved")
	Store.refresh()
	if Store.gh_token != "":
		Store.sync_schedule_on_start()
	Data.refresh_all()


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
	_vscroll(sc)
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
