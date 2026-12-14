extends CanvasLayer
## 게임을 여는 동안 보이는 "불러오는 중" 화면 (화면 전체를 살짝 어둡게 + 가운데 빙글빙글 도는 표시와 글자)
## 씬이 바뀌어도 남도록 루트 바로 아래에 붙는다. 경기 화면이 준비되면(시작 신호를 받으면) PartyGame 이 닫는다
##   LoadingOverlay.open(tree, "게임 불러오는 중…")   /   LoadingOverlay.close(tree)
##   LoadingOverlay.show_game(tree, "rock_dodge") — 화면 전체를 덮는 '다음 게임 안내'로 바꿈:
##     위에 썸네일·이름, 가운데 큰 글씨로 조작법 한 장(game_tips.gd, 무작위 한 장부터). ◀ ▶·좌우 키·밀기로 넘김.
##     불러오기·데우기(PartyGame.warm_up)가 끝나 시작 신호가 올 때까지 이 안내를 읽으며 기다린다
## 씬을 바꾸기 전에 열고 두 프레임 기다려야 실제로 화면에 그려진 뒤 (멈춰 있는) 씬 불러오기가 시작된다

const UI := preload("res://scripts/ui/ui_kit.gd")
const NODE_NAME := "LoadingOverlay"

const GameTips := preload("res://scripts/ui/game_tips.gd")
const GameRegistry := preload("res://scripts/core/game_registry.gd")

var _label: Label
var _spin: Control
var _t := 0.0
var _dim: ColorRect
var _small: Control                 ## 가운데 작은 "불러오는 중" 상자
var _intro: Control                 ## 다음 게임 안내 (show_game)
var _intro_id := ""
var _intro_label: Label
var _intro_spin: Control
var _slides: Array = []             ## 지금 게임의 조작법 장들
var _slide_i := 0
var _slide_card: Control            ## 한 장이 그려지는 칸 (넘길 때 살짝 밀려 들어옴)
var _slide_title: Label
var _slide_text: Label
var _slide_key: PanelContainer
var _slide_key_label: Label
var _slide_count: Label
var _dots: HBoxContainer
var _swipe_from := Vector2.INF


static func open(tree: SceneTree, text: String) -> void:
    var o: CanvasLayer = tree.root.get_node_or_null(NODE_NAME)
    if o == null:
        o = load("res://scripts/ui/loading_overlay.gd").new()
        o.name = NODE_NAME
        tree.root.add_child(o)
    o.call("set_text", text)


static func close(tree: SceneTree) -> void:
    var o: Node = tree.root.get_node_or_null(NODE_NAME)
    if o:
        o.queue_free()


## 다음 게임 안내로 (이미 그 게임이면 그대로)
static func show_game(tree: SceneTree, game_id: String) -> void:
    if game_id == "":
        return
    var o: CanvasLayer = tree.root.get_node_or_null(NODE_NAME)
    if o == null:
        open(tree, "게임 불러오는 중…")
        o = tree.root.get_node_or_null(NODE_NAME)
    o.call("set_game", game_id)


static func is_open(tree: SceneTree) -> bool:
    return tree.root.get_node_or_null(NODE_NAME) != null


## 열고 화면에 그려질 때까지 기다림 (씬 바꾸기 전에 await)
static func open_and_wait(tree: SceneTree, text: String) -> void:
    open(tree, text)
    await tree.process_frame
    await tree.process_frame


func _init() -> void:
    layer = 120
    process_mode = Node.PROCESS_MODE_ALWAYS
    var dim := ColorRect.new()
    dim.color = Color(0.06, 0.08, 0.14, 0.55)
    dim.set_anchors_preset(Control.PRESET_FULL_RECT)
    dim.mouse_filter = Control.MOUSE_FILTER_STOP
    add_child(dim)
    _dim = dim
    var center := CenterContainer.new()
    _small = center
    center.set_anchors_preset(Control.PRESET_FULL_RECT)
    center.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(center)
    var panel := PanelContainer.new()
    panel.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 22, 26, UI.INK, 3, 6))
    center.add_child(panel)
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 18)
    panel.add_child(row)
    _spin = Control.new()
    _spin.custom_minimum_size = Vector2(46, 46)
    _spin.draw.connect(_draw_spin)
    row.add_child(_spin)
    _label = Label.new()
    _label.add_theme_font_override("font", UI.DISPLAY_FONT)
    _label.add_theme_font_size_override("font_size", 30)
    _label.add_theme_color_override("font_color", UI.INK)
    _label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    row.add_child(_label)


func set_text(text: String) -> void:
    _label.text = text
    if _intro_label:
        _intro_label.text = text


## 화면 전체를 덮는 다음 게임 안내 (불투명 — 뒤에서 경기 화면을 데우는(warm_up) 모습이 보이지 않게)
##   위: 작은 썸네일 + "다음 게임" 이름 · 가운데: 조작법 한 장 (제목 + 한두 줄 + 이 기기의 키) ◀ ▶ · 점 · 아래: 불러오는 상태
func set_game(game_id: String) -> void:
    if game_id == _intro_id:
        return
    var m = GameRegistry.find(game_id)
    if m == null:
        return
    _intro_id = game_id
    if _intro:
        _intro.queue_free()
    _small.visible = false
    _dim.color = Color(0.97, 0.91, 0.80)
    _slides = GameTips.slides(game_id)
    if _slides.is_empty():
        _slides = [["다음 게임", String(m.description), "", ""]]
    _slide_i = randi() % _slides.size()

    var root := MarginContainer.new()
    root.set_anchors_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "right", "top", "bottom"]:
        root.add_theme_constant_override("margin_" + side, 28)
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(root)
    _intro = root
    var col := UI.vbox(16)
    root.add_child(col)

    # 위: 작은 썸네일 + 이름 (가운데 정렬)
    var top := UI.hbox(18)
    top.alignment = BoxContainer.ALIGNMENT_CENTER
    col.add_child(top)
    var tex: Texture2D = m.thumbnail()
    if tex:
        var pic := TextureRect.new()
        pic.texture = tex
        pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
        pic.custom_minimum_size = Vector2(160, 90)
        var frame := PanelContainer.new()
        frame.add_theme_stylebox_override("panel", UI.box(UI.INK, 14, 3))
        frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
        frame.add_child(pic)
        top.add_child(frame)
    var head := UI.vbox(0)
    head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    top.add_child(head)
    head.add_child(UI.label("다음 게임", 18, UI.MUTED))
    var title := Label.new()
    title.text = String(m.display_name).replace(" (실험 중)", "")
    title.add_theme_font_override("font", UI.DISPLAY_FONT)
    title.add_theme_font_size_override("font_size", 40)
    title.add_theme_color_override("font_color", UI.INK)
    head.add_child(title)

    # 가운데: ◀ [한 장] ▶
    var mid := UI.hbox(16)
    mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
    col.add_child(mid)
    var prev := _arrow_button("◀")
    prev.pressed.connect(_turn.bind(-1))
    mid.add_child(prev)
    var card := PanelContainer.new()
    card.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 28, 28, UI.INK, 3, 6))
    card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    card.mouse_filter = Control.MOUSE_FILTER_STOP
    card.gui_input.connect(_on_card_input)
    mid.add_child(card)
    var center := CenterContainer.new()
    card.add_child(center)
    var box := UI.vbox(18)
    box.alignment = BoxContainer.ALIGNMENT_CENTER
    center.add_child(box)
    _slide_card = box
    _slide_count = UI.label("", 18, UI.MUTED)
    _slide_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    box.add_child(_slide_count)
    _slide_title = Label.new()
    _slide_title.add_theme_font_override("font", UI.DISPLAY_FONT)
    _slide_title.add_theme_font_size_override("font_size", 60)
    _slide_title.add_theme_color_override("font_color", UI.INK)
    _slide_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    box.add_child(_slide_title)
    _slide_text = Label.new()
    _slide_text.add_theme_font_override("font", UI.DISPLAY_FONT)
    _slide_text.add_theme_font_size_override("font_size", 34)
    _slide_text.add_theme_color_override("font_color", UI.TEXT)
    _slide_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _slide_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _slide_text.custom_minimum_size.x = 640
    box.add_child(_slide_text)
    var key_row := CenterContainer.new()
    box.add_child(key_row)
    _slide_key = PanelContainer.new()
    _slide_key.add_theme_stylebox_override("panel", UI.box(UI.BLUE, 16, 14))
    key_row.add_child(_slide_key)
    _slide_key_label = Label.new()
    _slide_key_label.add_theme_font_override("font", UI.DISPLAY_FONT)
    _slide_key_label.add_theme_font_size_override("font_size", 28)
    _slide_key_label.add_theme_color_override("font_color", Color.WHITE)
    _slide_key.add_child(_slide_key_label)
    var next := _arrow_button("▶")
    next.pressed.connect(_turn.bind(1))
    mid.add_child(next)

    # 점: 몇 번째 장인지
    var dots_row := CenterContainer.new()
    col.add_child(dots_row)
    _dots = UI.hbox(10)
    dots_row.add_child(_dots)
    for i in _slides.size():
        var d := Panel.new()
        d.custom_minimum_size = Vector2(14, 14)
        _dots.add_child(d)
    prev.visible = _slides.size() > 1
    next.visible = _slides.size() > 1
    dots_row.visible = _slides.size() > 1

    # 아래: 불러오는 상태
    var bottom := UI.hbox(14)
    bottom.alignment = BoxContainer.ALIGNMENT_CENTER
    col.add_child(bottom)
    _intro_spin = Control.new()
    _intro_spin.custom_minimum_size = Vector2(36, 36)
    _intro_spin.draw.connect(_draw_spin_on.bind(_intro_spin))
    bottom.add_child(_intro_spin)
    _intro_label = Label.new()
    _intro_label.text = _label.text
    _intro_label.add_theme_font_override("font", UI.DISPLAY_FONT)
    _intro_label.add_theme_font_size_override("font_size", 24)
    _intro_label.add_theme_color_override("font_color", UI.MUTED)
    bottom.add_child(_intro_label)
    _show_slide(0)


func _arrow_button(text: String) -> Button:
    var b := UI.pill_button(text, UI.INK, UI.CREAM)
    b.custom_minimum_size = Vector2(76, 76)
    b.add_theme_font_size_override("font_size", 30)
    b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    b.focus_mode = Control.FOCUS_NONE
    return b


## 한 장 보이기 (dir: 넘긴 방향 — 그쪽에서 살짝 밀려 들어옴)
func _show_slide(dir: int) -> void:
    var s: Array = _slides[_slide_i]
    _slide_title.text = String(s[0])
    _slide_text.text = String(s[1])
    var key := String(s[3]) if Fighter.touch_device() else String(s[2])
    _slide_key_label.text = key
    _slide_key.visible = key != ""
    _slide_count.text = "%d / %d" % [_slide_i + 1, _slides.size()]
    for i in _dots.get_child_count():
        var on := i == _slide_i
        (_dots.get_child(i) as Panel).add_theme_stylebox_override("panel", UI.box(UI.INK if on else Color(UI.INK, 0.2), 7, 0))
    if dir != 0:
        _slide_card.modulate.a = 0.0
        _slide_card.position.x = 60.0 * dir
        var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        tw.tween_property(_slide_card, "modulate:a", 1.0, 0.2)
        tw.tween_property(_slide_card, "position:x", 0.0, 0.25)


func _turn(dir: int) -> void:
    if _slides.size() < 2:
        return
    _slide_i = posmod(_slide_i + dir, _slides.size())
    _show_slide(dir)


## 카드 위에서 좌우로 밀어 넘기기 (터치·마우스 둘 다)
func _on_card_input(event: InputEvent) -> void:
    var t := event as InputEventScreenTouch
    var mb := event as InputEventMouseButton
    var pressed := false
    var released := false
    var pos := Vector2.ZERO
    if t:
        pressed = t.pressed
        released = not t.pressed
        pos = t.position
    elif mb and mb.button_index == MOUSE_BUTTON_LEFT and mb.device != InputEvent.DEVICE_ID_EMULATION:
        pressed = mb.pressed
        released = not mb.pressed
        pos = mb.position
    else:
        return
    if pressed:
        _swipe_from = pos
    elif released and _swipe_from != Vector2.INF:
        var dx := pos.x - _swipe_from.x
        _swipe_from = Vector2.INF
        if absf(dx) > 60.0:
            _turn(-1 if dx > 0.0 else 1)


func _input(event: InputEvent) -> void:
    if _intro == null or not (event is InputEventKey) or not event.pressed or event.echo:
        return
    var k := (event as InputEventKey).keycode
    if k == KEY_LEFT:
        _turn(-1)
        get_viewport().set_input_as_handled()
    elif k == KEY_RIGHT:
        _turn(1)
        get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
    _t += delta
    _spin.queue_redraw()
    if _intro_spin:
        _intro_spin.queue_redraw()
    # 아직 메뉴인데 오래 기다리면 (시작이 거절됨 등) 스스로 닫음
    var cur := get_tree().current_scene
    if _t > 10.0 and cur and cur.scene_file_path != "res://scenes/match.tscn":
        queue_free()


func _draw_spin() -> void:
    _draw_spin_on(_spin)


func _draw_spin_on(sp: Control) -> void:
    var c := sp.size * 0.5
    var r := minf(c.x, c.y) - 4.0
    sp.draw_arc(c, r, 0.0, TAU, 40, Color(UI.INK, 0.15), 7.0, true)
    var a := _t * 6.0
    sp.draw_arc(c, r, a, a + PI * 0.65, 24, UI.YELLOW, 7.0, true)
    # 점 세 개가 차례로 커짐
    for i in 3:
        var k := 0.5 + 0.5 * sin(_t * 7.0 - i * 0.9)
        sp.draw_circle(c + Vector2((i - 1) * 9.0, 0), 1.5 + k * 2.2, UI.INK)
