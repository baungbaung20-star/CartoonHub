extends VBoxContainer
## Data tab (Admin panel): Key / စည်းမျဉ်း / နမူနာ / ဟာသအကြမ်း ကို ထည့်/ပြင်/ဖျက်/ရှာ/page ခွဲ။

const PAGE_SIZE := 12
const KIND_NAMES := {"keys": "Key", "rules": "စည်းမျဉ်း", "examples": "နမူနာ", "drafts": "ဟာသအကြမ်း"}
const KIND_HINT := {
	"keys": "AI က ဒီထဲက တစ်ခုကို ယူပြီး အဲဒီအကြောင်း ရေးမယ်",
	"rules": "ဟာသတိုင်းမှာ AI က အမြဲလိုက်နာရမယ့် စည်းမျဉ်း",
	"examples": "သင်ကြိုက်တဲ့ ဟာသ - AI က ပုံစံ၊ လေသံကို အတုယူပြီး အသစ်ရေးမယ်",
	"drafts": "သင့်ဟာသအကြမ်း - AI က ပြင်ပြီး ပြီးအောင်လုပ်မယ် (တစ်ခုကို တစ်ခါသုံး)",
}
const TYPE_NAMES := {"all": "အားလုံး", "joke": "ဟာသ", "english": "English", "animation": "Animation"}

var app: Control          # main.gd (theme helper တွေ သုံးဖို့)
var _kind := "keys"
var _type_filter := "all"
var _query := ""
var _page := 0
var _kind_btns: Array[Button] = []
var _type_btns: Array[Button] = []
var _hint: Label
var _search: LineEdit
var _body: VBoxContainer
var _pager: HFlowContainer
var _count: Label
var _sync: Label


func setup(main_app: Control) -> void:
	app = main_app
	add_theme_constant_override("separation", 12)

	var kinds := HFlowContainer.new()
	kinds.add_theme_constant_override("h_separation", 8)
	kinds.add_theme_constant_override("v_separation", 8)
	for k in Data.KINDS:
		var b: Button = app._button(KIND_NAMES[k], false, 64)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.add_theme_font_size_override("font_size", 24)
		b.pressed.connect(_set_kind.bind(k))
		_kind_btns.append(b)
		kinds.add_child(b)
	add_child(kinds)

	_hint = app._label("", 20, app.C_MUTED)
	add_child(_hint)

	var types := HFlowContainer.new()
	types.add_theme_constant_override("h_separation", 8)
	types.add_theme_constant_override("v_separation", 8)
	for t in Data.TYPES:
		var b2: Button = app._button(TYPE_NAMES[t], false, 56)
		b2.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b2.add_theme_font_size_override("font_size", 22)
		b2.pressed.connect(_set_type.bind(t))
		_type_btns.append(b2)
		types.add_child(b2)
	add_child(types)

	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	_search = app._line("")
	_search.placeholder_text = "ရှာမယ်..."
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(t: String) -> void:
		_query = t.strip_edges().to_lower()
		_page = 0
		_rebuild())
	srow.add_child(_search)
	var add: Button = app._button("+ ထည့်", true, 76)
	add.size_flags_horizontal = Control.SIZE_SHRINK_END
	add.custom_minimum_size = Vector2(150, 76)
	add.pressed.connect(func() -> void: _open_editor(""))
	srow.add_child(add)
	var bulk: Button = app._button("Paste", false, 76)
	bulk.size_flags_horizontal = Control.SIZE_SHRINK_END
	bulk.custom_minimum_size = Vector2(150, 76)
	bulk.pressed.connect(_open_bulk)
	srow.add_child(bulk)
	add_child(srow)

	_sync = app._label("", 20, app.C_MUTED)
	add_child(_sync)
	Data.state.connect(func(ok: bool, msg: String) -> void:
		_sync.text = msg
		_sync.add_theme_color_override("font_color", app.C_OK if ok else Color("fbbf24")))
	Data.changed.connect(func(_k: String) -> void: _rebuild())

	# Table: header + (scroll) body
	var table: PanelContainer = app._panel(app.C_SURFACE, 24, 12)
	table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tcol := VBoxContainer.new()
	tcol.add_theme_constant_override("separation", 8)
	table.add_child(tcol)
	var head := HBoxContainer.new()
	var h1: Label = app._label("စာသား", 20, app.C_MUTED, false)
	h1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(h1)
	_count = app._label("", 20, app.C_MUTED, false) as Label
	head.add_child(_count)
	tcol.add_child(head)
	var scroll := ScrollContainer.new()
	app._vscroll(scroll)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_body)
	tcol.add_child(scroll)
	add_child(table)

	_pager = HFlowContainer.new()
	_pager.alignment = FlowContainer.ALIGNMENT_CENTER
	_pager.add_theme_constant_override("h_separation", 8)
	add_child(_pager)

	_set_kind("keys")


func _set_kind(k: String) -> void:
	_kind = k
	_page = 0
	_hint.text = KIND_HINT[k]
	for i in _kind_btns.size():
		_paint(_kind_btns[i], Data.KINDS[i] == k, 24)
	_set_type(_type_filter)


func _set_type(t: String) -> void:
	_type_filter = t
	_page = 0
	for i in _type_btns.size():
		_paint(_type_btns[i], Data.TYPES[i] == t, 22)
	_rebuild()


func _paint(b: Button, on: bool, radius_pad: int) -> void:
	var base: Color = app.C_ACCENT if on else app.C_SURFACE2
	b.add_theme_stylebox_override("normal", app._flat(base, 22, 10))
	b.add_theme_stylebox_override("hover", app._flat(base, 22, 10))


func _filtered() -> Array:
	var out: Array = []
	for it in Data.items(_kind):
		var d: Dictionary = it
		if _type_filter != "all" and str(d.get("type", "all")) != _type_filter and str(d.get("type", "all")) != "all":
			continue
		if _query != "" and not str(d.get("text", "")).to_lower().contains(_query):
			continue
		out.append(d)
	out.reverse()  # အသစ်ဆုံး အပေါ်
	return out


func _rebuild() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		c.queue_free()
	var rows := _filtered()
	var pages: int = maxi(1, int(ceil(float(rows.size()) / PAGE_SIZE)))
	_page = clampi(_page, 0, pages - 1)
	_count.text = "%d ခု" % rows.size()
	if rows.is_empty():
		_body.add_child(app._label("ဘာမှမရှိသေးပါ။ \"+ ထည့်\" ကို နှိပ်ပါ။", 24, app.C_MUTED))
	var start := _page * PAGE_SIZE
	for i in range(start, mini(start + PAGE_SIZE, rows.size())):
		_body.add_child(_row(rows[i]))
	_build_pager(pages)


func _row(d: Dictionary) -> Control:
	var on: bool = bool(d.get("enabled", true))
	var text := str(d.get("text", "")).replace("\n", " ")
	if text.length() > 80:
		text = text.left(80) + "…"
	var tag := TYPE_NAMES.get(str(d.get("type", "all")), "အားလုံး") as String
	if _kind == "rules":
		tag += " · " + str(d.get("group", "default"))
	if _kind == "drafts" and str(d.get("id", "")) in Data.used_drafts:
		tag += " · သုံးပြီး"
	var b: Button = app._button("%s  %s\n%s" % ["●" if on else "○", tag, text], false, 118)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_stylebox_override("normal", app._flat(app.C_SURFACE2 if on else app.C_SURFACE, 18, 14))
	b.add_theme_color_override("font_color", app.C_TEXT if on else app.C_MUTED)
	b.pressed.connect(_open_editor.bind(str(d.get("id", ""))))
	return b


func _build_pager(pages: int) -> void:
	for c in _pager.get_children():
		c.queue_free()
	if pages <= 1:
		return
	var mk := func(label: String, target: int, current: bool) -> void:
		var b: Button = app._button(label, false, 60)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.custom_minimum_size = Vector2(76, 60)
		_paint(b, current, 20)
		b.pressed.connect(func() -> void:
			_page = target
			_rebuild())
		_pager.add_child(b)
	if _page > 0:
		mk.call("‹", _page - 1, false)
	var lo := maxi(0, _page - 2)
	var hi := mini(pages - 1, lo + 4)
	lo = maxi(0, hi - 4)
	if lo > 0:
		mk.call("1", 0, false)
		if lo > 1:
			mk.call("…", maxi(0, lo - 1), false)
	for p in range(lo, hi + 1):
		mk.call(str(p + 1), p, p == _page)
	if hi < pages - 1:
		if hi < pages - 2:
			mk.call("…", mini(pages - 1, hi + 1), false)
		mk.call(str(pages), pages - 1, false)
	if _page < pages - 1:
		mk.call("›", _page + 1, false)


# ------------------------------------------------------------------ dialogs

func _overlay() -> Array:
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.65)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	app.add_child(overlay)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + s, 24)
	margin.add_theme_constant_override("margin_top", 90)
	margin.add_theme_constant_override("margin_bottom", 90)
	overlay.add_child(margin)
	var card: PanelContainer = app._panel(app.C_SURFACE, 32, 22)
	margin.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	card.add_child(col)
	return [overlay, col]


func _text_edit(text: String, height: int) -> TextEdit:
	var te := TextEdit.new()
	te.text = text
	te.custom_minimum_size = Vector2(0, height)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.add_theme_stylebox_override("normal", app._flat(app.C_BG, 18, 14))
	te.add_theme_stylebox_override("focus", app._flat(app.C_SURFACE2, 18, 14))
	te.add_theme_color_override("font_color", app.C_TEXT)
	te.add_theme_font_size_override("font_size", 24)
	return te


func _open_editor(id: String) -> void:
	var is_new := id == ""
	var it: Dictionary = {}
	if is_new:
		it = {"id": Data.new_id(_kind), "text": "", "type": _type_filter if _type_filter != "all" else "all",
			"enabled": true, "created": Time.get_datetime_string_from_system(true) + "Z"}
		if _kind == "rules":
			it["group"] = "default"
	else:
		for x in Data.items(_kind):
			if str((x as Dictionary).get("id", "")) == id:
				it = (x as Dictionary).duplicate(true)
	if it.is_empty():
		return
	var state := {"type": str(it.get("type", "all")), "enabled": bool(it.get("enabled", true))}

	var ov: Array = _overlay()
	var overlay: Control = ov[0]
	var col: VBoxContainer = ov[1]
	col.add_child(app._label("%s - %s" % [KIND_NAMES[_kind], "အသစ်" if is_new else "ပြင်မယ်"], 30, app.C_TEXT))
	var te := _text_edit(str(it.get("text", "")), 300)
	te.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(te)
	col.add_child(app._label("Type", 22, app.C_MUTED))
	col.add_child(app._choice_row(Data.TYPES, func(k: String) -> String: return TYPE_NAMES[k], state, "type"))
	var grp: LineEdit = null
	if _kind == "rules":
		col.add_child(app._label("Group (ဥပမာ default, long)", 22, app.C_MUTED))
		grp = app._line(str(it.get("group", "default")))
		col.add_child(grp)
	var en := CheckButton.new()
	en.text = "ဖွင့်ထားမယ်"
	en.button_pressed = state["enabled"]
	en.add_theme_font_size_override("font_size", 24)
	en.toggled.connect(func(p: bool) -> void: state["enabled"] = p)
	col.add_child(en)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	var save: Button = app._button("Save", true)
	save.pressed.connect(func() -> void:
		var t := te.text.strip_edges()
		if t == "":
			app._toast("စာသား ထည့်ပါ")
			return
		it["text"] = t
		it["type"] = state["type"]
		it["enabled"] = state["enabled"]
		if grp != null:
			it["group"] = grp.text.strip_edges() if grp.text.strip_edges() != "" else "default"
		if is_new:
			Data.add_item(_kind, it)
		else:
			Data.update_item(_kind, id, it)
		overlay.queue_free())
	btns.add_child(save)
	if not is_new:
		var del: Button = app._button("ဖျက်မယ်")
		del.pressed.connect(func() -> void:
			Data.delete_item(_kind, id)
			overlay.queue_free())
		btns.add_child(del)
	var cancel: Button = app._button("မလုပ်တော့ဘူး")
	cancel.pressed.connect(overlay.queue_free)
	btns.add_child(cancel)
	col.add_child(btns)


## တစ်ကြောင်းတစ်ခု paste လုပ်ပြီး အများကြီး တပြိုင်နက်ထည့်။
func _open_bulk() -> void:
	var state := {"type": _type_filter if _type_filter != "all" else "all"}
	var ov: Array = _overlay()
	var overlay: Control = ov[0]
	var col: VBoxContainer = ov[1]
	col.add_child(app._label("%s - တစ်ကြောင်းကို တစ်ခု paste လုပ်ပါ" % KIND_NAMES[_kind], 28, app.C_TEXT))
	var te := _text_edit("", 380)
	te.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(te)
	col.add_child(app._label("Type (အားလုံးကို တူတူသတ်မှတ်)", 22, app.C_MUTED))
	col.add_child(app._choice_row(Data.TYPES, func(k: String) -> String: return TYPE_NAMES[k], state, "type"))
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	var save: Button = app._button("ထည့်မယ်", true)
	save.pressed.connect(func() -> void:
		var n := 0
		for line in te.text.split("\n"):
			var t := line.strip_edges()
			if t == "":
				continue
			var it := {"id": Data.new_id(_kind), "text": t, "type": state["type"], "enabled": true,
				"created": Time.get_datetime_string_from_system(true) + "Z"}
			if _kind == "rules":
				it["group"] = "default"
			Data.items(_kind).append(it)
			n += 1
		if n > 0:
			Data._commit(_kind)
		app._toast("%d ခု ထည့်ပြီး" % n)
		overlay.queue_free())
	btns.add_child(save)
	var cancel: Button = app._button("မလုပ်တော့ဘူး")
	cancel.pressed.connect(overlay.queue_free)
	btns.add_child(cancel)
	col.add_child(btns)
