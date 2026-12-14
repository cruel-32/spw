extends VBoxContainer
## 조작법 슬라이드 한 묶음: ◀ [가운데 큰 카드 한 장] ▶ + 아래 점
##   불러오는 화면(loading_overlay.gd)과 로비·대기실의 '조작법' 창(tips_popup.gd)이 같이 씀
##   var v := TipsView.new(); parent.add_child(v); v.set_game("rock_dodge", true)   # true = 무작위 한 장부터
## 넘기기: ◀ ▶ 버튼 · 키보드 ← → · 카드를 좌우로 밀기

const UI := preload("res://scripts/ui/ui_kit.gd")
const GameTips := preload("res://scripts/ui/game_tips.gd")
const GameRegistry := preload("res://scripts/core/game_registry.gd")

var show_image := false             ## true = 카드 위에 게임 그림 (로비·대기실 창)
var arrow_size := 76.0

var _slides: Array = []
var _i := 0
var _box: VBoxContainer
var _title: Label
var _text: Label
var _key: PanelContainer
var _key_label: Label
var _count: Label
var _dots: HBoxContainer
var _dots_row: Control
var _prev: Button
var _next: Button
var _swipe_from := Vector2.INF
var _image: TextureRect
var _icon: Control                  ## 그림 위 조작 표시 (tips_icon.gd)
var _game_id := ""
var _thumb: Texture2D = null
var _anim := 0                      ## 넘김 애니메이션 번호 (빨리 여러 번 넘길 때 앞의 것을 버림)


func _init() -> void:
	add_theme_constant_override("separation", 14)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mid := UI.hbox(16)
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(mid)
	_prev = _arrow_button("◀")
	_prev.pressed.connect(turn.bind(-1))
	mid.add_child(_prev)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 28, 28, UI.INK, 3, 6))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_card_input)
	mid.add_child(card)
	var center := CenterContainer.new()
	card.add_child(center)
	_box = UI.vbox(10)
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(_box)
	_image = TextureRect.new()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_image.custom_minimum_size = Vector2(320, 180)
	_image.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_image.visible = false
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UI.box(UI.INK, 14, 3))
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.add_child(_image)
	_icon = load("res://scripts/ui/tips_icon.gd").new()
	_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.add_child(_icon)
	_box.add_child(frame)
	_count = UI.label("", 18, UI.MUTED)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(_count)
	_title = _big_label(60, UI.INK)
	_box.add_child(_title)
	_text = _big_label(34, UI.TEXT)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size.x = 560
	_box.add_child(_text)
	var key_row := CenterContainer.new()
	_box.add_child(key_row)
	_key = PanelContainer.new()
	_key.add_theme_stylebox_override("panel", UI.box(UI.BLUE, 16, 14))
	key_row.add_child(_key)
	_key_label = _big_label(28, Color.WHITE)
	_key.add_child(_key_label)
	_next = _arrow_button("▶")
	_next.pressed.connect(turn.bind(1))
	mid.add_child(_next)
	var dr := CenterContainer.new()
	_dots_row = dr
	add_child(dr)
	_dots = UI.hbox(10)
	dr.add_child(_dots)


## 글씨·화살표 크기 바꾸기 (작은 창에서)
func set_sizes(title: int, text: int, key: int, arrow: float = 76.0, text_width: float = 560.0, image_h: float = 180.0) -> void:
	_image.custom_minimum_size = Vector2(image_h * 16.0 / 9.0, image_h)
	_title.add_theme_font_size_override("font_size", title)
	_text.add_theme_font_size_override("font_size", text)
	_key_label.add_theme_font_size_override("font_size", key)
	_text.custom_minimum_size.x = text_width
	for b in [_prev, _next]:
		b.custom_minimum_size = Vector2(arrow, arrow)
		b.add_theme_font_size_override("font_size", int(arrow * 0.4))


func set_game(game_id: String, random_start: bool) -> void:
	_slides = GameTips.slides(game_id)
	if _slides.is_empty():
		var m = GameRegistry.find(game_id)
		_slides = [["게임 소개", String(m.description) if m else "곧 시작해요", "", ""]]
	_i = randi() % _slides.size() if random_start else 0
	for c in _dots.get_children():
		c.queue_free()
	for i in _slides.size():
		var d := Panel.new()
		d.custom_minimum_size = Vector2(14, 14)
		_dots.add_child(d)
	var m = GameRegistry.find(game_id)
	_game_id = game_id
	_thumb = m.thumbnail() if m != null else null
	var many := _slides.size() > 1
	_prev.visible = many
	_next.visible = many
	_dots_row.visible = many
	_show(0)


func turn(dir: int) -> void:
	if _slides.size() < 2:
		return
	_i = posmod(_i + dir, _slides.size())
	_show(dir)


func _big_label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", UI.DISPLAY_FONT)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _arrow_button(text: String) -> Button:
	var b := UI.pill_button(text, UI.INK, UI.CREAM)
	b.custom_minimum_size = Vector2(76, 76)
	b.add_theme_font_size_override("font_size", 30)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	return b


## 한 장 보이기 (dir: 넘긴 방향 — 그쪽에서 살짝 밀려 들어옴)
func _show(dir: int) -> void:
	var s: Array = _slides[_i]
	_title.text = String(s[0])
	_text.text = String(s[1])
	var key := String(s[3]) if Fighter.touch_device() else String(s[2])
	_key_label.text = key
	_key.visible = key != ""
	_count.text = "%d / %d" % [_i + 1, _slides.size()]
	# 이 장의 그림 (없으면 게임 대표 그림) + 이 기기에 맞는 조작 표시
	var tex: Texture2D = null
	if show_image:
		var p := "res://games/%s/tips/%d.jpg" % [_game_id, _i + 1]
		tex = load(p) if ResourceLoader.exists(p) else _thumb
	_image.texture = tex
	_image.visible = tex != null
	_image.get_parent().visible = tex != null
	_icon.call("set_kind", String(s[4]) if s.size() > 4 and tex != _thumb else "")
	var n := 0
	for d in _dots.get_children():
		if d.is_queued_for_deletion():
			continue
		(d as Panel).add_theme_stylebox_override("panel", UI.box(UI.INK if n == _i else Color(UI.INK, 0.2), 7, 0))
		n += 1
	if dir != 0:
		_slide_in(dir)


## 넘긴 쪽에서 살짝 밀려 들어오기. 글이 바뀌면 가운데 자리도 바뀌므로 다음 프레임(배치가 끝난 뒤)의
## 자리를 기준으로 움직인다 (바로 움직이면 x=0 왼쪽 끝을 기준으로 잡아 가운데 정렬이 풀림)
func _slide_in(dir: int) -> void:
	_anim += 1
	var my := _anim
	_box.modulate.a = 0.0
	await get_tree().process_frame
	if my != _anim or not is_instance_valid(_box):
		return
	var center: Control = _box.get_parent()
	var base := (center.size.x - _box.size.x) * 0.5
	_box.position.x = base + 60.0 * dir
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_box, "modulate:a", 1.0, 0.2)
	tw.tween_property(_box, "position:x", base, 0.25)


## 카드 위에서 좌우로 밀어 넘기기 (터치·마우스 둘 다)
func _on_card_input(event: InputEvent) -> void:
	var t := event as InputEventScreenTouch
	var mb := event as InputEventMouseButton
	var pressed := false
	var pos := Vector2.ZERO
	if t:
		pressed = t.pressed
		pos = t.position
	elif mb and mb.button_index == MOUSE_BUTTON_LEFT and mb.device != InputEvent.DEVICE_ID_EMULATION:
		pressed = mb.pressed
		pos = mb.position
	else:
		return
	if pressed:
		_swipe_from = pos
	elif _swipe_from != Vector2.INF:
		var dx := pos.x - _swipe_from.x
		_swipe_from = Vector2.INF
		if absf(dx) > 60.0:
			turn(-1 if dx > 0.0 else 1)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := (event as InputEventKey).keycode
	if k == KEY_LEFT:
		turn(-1)
		get_viewport().set_input_as_handled()
	elif k == KEY_RIGHT:
		turn(1)
		get_viewport().set_input_as_handled()
