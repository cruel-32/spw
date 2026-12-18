extends CanvasLayer
## 옵션 창 (모든 화면 공통: 타이틀·로비·대기룸·게임 중). UI.options_button() 이 띄운다
##   탭: 조작(시점 감도·상하 반전) / 키 설정(PC) / 소리·화면
##   바꾸면 바로 미리 반영되고, "저장" = 파일에 저장(다음에 켜도 유지), "취소"·✕ = 열기 전으로 되돌림,
##   "처음 설정으로" = 기본값으로 (저장을 눌러야 저장됨)

const UI := preload("res://scripts/ui/ui_kit.gd")
const FighterScript := preload("res://scripts/character/fighter.gd")
const Settings := preload("res://scripts/core/settings.gd")

var _root: Control
var _tabs: HFlowContainer
var _body: VBoxContainer
var _tab := 0
var _touch := false
var _old_values := {}
var _old_keys := {}
var _old_sound := true
var _waiting: Button               ## 키 입력을 기다리는 버튼
var _waiting_action: StringName


static func open(from: Node) -> void:
	if from == null or not from.is_inside_tree():
		return
	var tree := from.get_tree()
	for n in tree.get_nodes_in_group(&"options_popup"):
		return                     # 이미 떠 있음
	var p: CanvasLayer = (load("res://scripts/ui/options_popup.gd") as GDScript).new()
	tree.root.add_child(p)


func _ready() -> void:
	add_to_group(&"options_popup")
	Settings.ensure()
	layer = 120
	_touch = FighterScript.touch_device()
	_old_values = Settings.values.duplicate()
	_old_keys = Settings.keys.duplicate()
	_old_sound = Sfx.enabled
	Settings.popup_open = true
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(UI.INK, 0.55)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = UI.make_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var v := UI.centered_panel(_root, 600)
	var top := UI.hbox(8)
	var title := UI.heading("옵션", 30)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var x := UI.pill_button("×", UI.RED)
	x.focus_mode = Control.FOCUS_NONE
	x.pressed.connect(_cancel)
	top.add_child(x)
	v.add_child(top)
	_tabs = HFlowContainer.new()
	_tabs.add_theme_constant_override("h_separation", 8)
	_tabs.add_theme_constant_override("v_separation", 8)
	v.add_child(_tabs)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.name = "OptScroll"
	v.add_child(scroll)
	_body = UI.vbox(16)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)
	var bottom := UI.hbox(10)
	var reset := UI.pill_button("처음 설정으로", UI.MUTED)
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(_reset)
	bottom.add_child(reset)
	bottom.add_child(UI.spacer())
	var cancel := UI.pill_button("취소", UI.BLUE)
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.pressed.connect(_cancel)
	bottom.add_child(cancel)
	var save := UI.pill_button("저장", UI.TEAL)
	save.focus_mode = Control.FOCUS_NONE
	save.pressed.connect(_save)
	bottom.add_child(save)
	v.add_child(bottom)
	get_viewport().size_changed.connect(_fit)
	_show_tab(0)


func _tab_names() -> Array:
	return ["조작", "소리 · 화면"] if _touch else ["조작", "키 설정", "소리 · 화면"]


func _show_tab(i: int) -> void:
	_stop_waiting()
	_tab = i
	for c in _tabs.get_children():
		c.queue_free()
	var names := _tab_names()
	for k in names.size():
		var on: bool = k == i
		var b := UI.pill_button(String(names[k]), UI.YELLOW if on else UI.BLUE, UI.INK if on else UI.CREAM)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_show_tab.bind(k))
		_tabs.add_child(b)
	for c in _body.get_children():
		c.queue_free()
	match String(names[i]):
		"조작":
			if _touch:
				_slider_row("시점 감도 (손가락으로 돌릴 때)", "touch_sens")
			else:
				_slider_row("마우스 감도", "mouse_sens")
				_slider_row("터치 감도 (터치 화면)", "touch_sens")
			_check_row("위아래 시점 반전", "invert_y", "마우스·손가락을 올리면 시점이 아래로")
		"키 설정":
			var tip := UI.label("칸을 누르고 바꿀 키를 누르세요 (Esc = 취소). 다른 동작과 겹치면 서로 맞바꿔요. 방향키·좌클릭·Space/Enter(뒷북) 같은 보조 키는 그대로예요.", 15, UI.MUTED)
			tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_body.add_child(tip)
			var grid := GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 14)
			grid.add_theme_constant_override("v_separation", 10)
			_body.add_child(grid)
			for e in Settings.ACTIONS:
				var l := UI.label(String(e[1]), 18)
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				grid.add_child(l)
				var kb := UI.pill_button(Settings.key_text(e[0]), Color.WHITE)
				kb.custom_minimum_size.x = 230
				kb.focus_mode = Control.FOCUS_NONE
				kb.set_meta(&"action", e[0])
				kb.pressed.connect(_wait_key.bind(kb, e[0]))
				grid.add_child(kb)
		"소리 · 화면":
			var srow := UI.hbox(12)
			var sl := UI.label("소리", 18)
			sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			srow.add_child(sl)
			var sb := UI.pill_button("", UI.TEAL)
			sb.focus_mode = Control.FOCUS_NONE
			sb.custom_minimum_size.x = 70
			var refresh := func():
				sb.text = "켬" if Sfx.enabled else "끔"
				sb.self_modulate = Color.WHITE if Sfx.enabled else Color(0.62, 0.62, 0.62)
			refresh.call()
			sb.pressed.connect(func():
				Sfx.set_enabled(not Sfx.enabled)
				refresh.call())
			srow.add_child(sb)
			_body.add_child(srow)
			_slider_row("소리 크기", "volume", 0.0, 1.0, true)
			_slider_row("뒷북 박자 보정 · 빠르면 − / 늦으면 +", "drum_sync_ms", -250, 250)
			_check_row("화면 흔들림", "shake", "폭발·부딪힘 때 화면이 흔들려요")
			_choice_row("그래픽 품질", "quality", Settings.QUALITY_NAMES,
					"다음 판부터 적용 · 자동 = PC 높음, 웹·모바일 보통 · 낮음은 외곽선·먼지를 끄고 화면을 조금 흐리게 그려요")
	_fit()


func _slider_row(text: String, key: String, lo: float = Settings.SENS_MIN, hi: float = Settings.SENS_MAX, percent: bool = false) -> void:
	var box := UI.vbox(4)
	var head := UI.hbox(8)
	var l := UI.label(text, 18)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	var val := UI.label("", 18, UI.BLUE)
	head.add_child(val)
	box.add_child(head)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 5.0 if key == "drum_sync_ms" else (0.01 if percent else 0.05)
	s.value = Settings.get_f(key)
	s.custom_minimum_size = Vector2(0, 34)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.focus_mode = Control.FOCUS_NONE
	var show := func(x: float):
		if key == "drum_sync_ms":
			val.text = "%+d ms" % roundi(x)
		else:
			val.text = ("%d%%" % roundi(x * 100.0)) if percent else ("%.2f배" % x)
	show.call(s.value)
	s.value_changed.connect(func(x: float):
		Settings.values[key] = x
		show.call(x)
		if key == "volume":
			Settings.apply())
	box.add_child(s)
	_body.add_child(box)


## 켬/끔 줄: 이름(+ 설명) 오른쪽에 켬/끔 버튼
func _check_row(text: String, key: String, hint: String = "") -> void:
	var row := UI.hbox(12)
	var lv := UI.vbox(2)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_child(UI.label(text, 18))
	if hint != "":
		lv.add_child(UI.label(hint, 14, UI.MUTED))
	row.add_child(lv)
	var b := UI.pill_button("", UI.TEAL)
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.custom_minimum_size.x = 70
	var paint := func():
		var on := Settings.get_b(key)
		b.text = "켬" if on else "끔"
		b.self_modulate = Color.WHITE if on else Color(0.62, 0.62, 0.62)
	paint.call()
	b.pressed.connect(func():
		Settings.values[key] = not Settings.get_b(key)
		paint.call())
	row.add_child(b)
	_body.add_child(row)


## 여러 개 중 하나 고르는 줄 (값 = 고른 번호)
func _choice_row(text: String, key: String, names: Array, hint: String = "") -> void:
	var box := UI.vbox(6)
	box.add_child(UI.label(text, 18))
	if hint != "":
		var h := UI.label(hint, 14, UI.MUTED)
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(h)
	var row := UI.hbox(8)
	var buttons: Array[Button] = []
	var paint := func():
		for i in buttons.size():
			var on := Settings.get_i(key) == i
			buttons[i].self_modulate = Color.WHITE if on else Color(0.62, 0.62, 0.62)
	for i in names.size():
		var b := UI.pill_button(String(names[i]), UI.TEAL)
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size.x = 80
		b.pressed.connect(func():
			Settings.values[key] = i
			paint.call())
		buttons.append(b)
		row.add_child(b)
	paint.call()
	box.add_child(row)
	_body.add_child(box)


# ---- 키 설정
func _wait_key(b: Button, action: StringName) -> void:
	_stop_waiting()
	_waiting = b
	_waiting_action = action
	b.text = "키를 누르세요…"


func _stop_waiting() -> void:
	if _waiting and is_instance_valid(_waiting):
		_waiting.text = Settings.key_text(_waiting_action)
	_waiting = null


func _input(event: InputEvent) -> void:
	if _waiting == null:
		return
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	get_viewport().set_input_as_handled()
	var code := int(k.physical_keycode) if int(k.physical_keycode) != 0 else int(k.keycode)
	if code == KEY_ESCAPE:
		_stop_waiting()
		return
	Settings.set_key(_waiting_action, code)
	_waiting = null
	_show_tab(_tab)                # 맞바뀐 다른 칸도 새로 보이게


# ---- 아래 버튼
func _reset() -> void:
	Settings.reset_defaults()
	Settings.apply()
	if not Sfx.enabled:
		Sfx.set_enabled(true)
	_show_tab(_tab)


func _save() -> void:
	Settings.apply()
	Settings.save_all()
	_close()


func _cancel() -> void:
	Settings.values = _old_values
	Settings.keys = _old_keys
	Settings.apply()
	if Sfx.enabled != _old_sound:
		Sfx.set_enabled(_old_sound)
	_close()


func _close() -> void:
	Settings.popup_open = false
	queue_free()


## 작은 화면(가로 휴대폰)에서도 창이 화면 안에 들어오게 내용 칸 높이를 맞춤
func _fit() -> void:
	var scroll: ScrollContainer = _root.find_child("OptScroll", true, false)
	if scroll == null:
		return
	var vh := get_viewport().get_visible_rect().size.y
	scroll.custom_minimum_size = Vector2(540, clampf(vh - 300.0, 150.0, 340.0))
