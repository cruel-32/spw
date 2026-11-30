extends Control
## 경기 중 채팅 (모든 게임 공통) — PartyGame.add_chat_ui 가 붙임
##   - 오른쪽 위 메뉴의 "채팅" 버튼(GameChat.button) 또는 PC 의 Enter(뒷북의 달인은 Enter 가 '딱'이라 T)로 입력칸을 연다
##   - 보내면 방 채팅(Net.send_chat)으로 가고, 모두의 채팅 창에 뜨며, 말한 캐릭터 머리 위에 말풍선이 뜬다
##   - 혼자 연습(서버 없음)에서는 내 화면에만 (내 캐릭터 말풍선)
##   - 입력하는 동안은 Settings.popup_open 으로 캐릭터 조작을 막는다
const UI := preload("res://scripts/ui/ui_kit.gd")
const Settings := preload("res://scripts/core/settings.gd")
const WordFilter := preload("res://scripts/core/word_filter.gd")

const LOG_KEEP := 30
const LOG_SHOW := 6                 ## 닫혀 있을 때 보이는 최근 줄 수
const LOG_FADE := 9.0               ## 닫혀 있을 때 새 글이 보이는 시간 (초)
const BUBBLE_BASE := 3.5            ## 말풍선 시간 = BUBBLE_BASE + 글자 수 × BUBBLE_PER
const BUBBLE_PER := 0.07
const BUBBLE_MAX := 9.0

var game: Node
var hotkey := KEY_ENTER             ## PC 단축키 (뒷북의 달인은 KEY_T)
var is_open := false

var _panel: PanelContainer
var _log: RichTextLabel
var _input: LineEdit
var _lines: Array = []              ## [[nick, text, system, time]]
var _last_msg_t := -100.0
var _bubbles := {}                  ## Fighter → {"box": PanelContainer, "until": float}
var _blocking := false              ## 내가 Settings.popup_open 을 켰나


## 메뉴 막대에 넣는 "채팅" 버튼 (누르면 이 게임의 채팅 열기/닫기)
static func button(g: Node) -> Button:
    var b := UI.pill_button("채팅", UI.TEAL)
    b.focus_mode = Control.FOCUS_NONE
    b.pressed.connect(func():
        var c = g.get("chat_ui")
        if c and is_instance_valid(c):
            c.toggle())
    return b


func _ready() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _panel = PanelContainer.new()
    _panel.add_theme_stylebox_override("panel", UI.box(Color(0.11, 0.17, 0.27, 0.55), 14, 10))
    _panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _panel.add_to_group("touch_block")
    add_child(_panel)
    var v := UI.vbox(6)
    v.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _panel.add_child(v)
    _log = RichTextLabel.new()
    _log.bbcode_enabled = true
    _log.fit_content = true
    _log.scroll_active = false
    _log.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _log.add_theme_font_size_override("normal_font_size", 16)
    _log.add_theme_font_size_override("bold_font_size", 16)
    _log.add_theme_color_override("default_color", Color(1, 1, 1))
    _log.add_theme_constant_override("outline_size", 4)
    _log.add_theme_color_override("font_outline_color", Color(0.06, 0.1, 0.18))
    v.add_child(_log)
    _input = UI.line_edit("메시지 입력 후 Enter (Esc 닫기)", "", Net.CHAT_MAX)
    _input.custom_minimum_size.y = 42
    _input.add_theme_font_size_override("font_size", 17)
    _input.visible = false
    _input.text_submitted.connect(_on_submit)
    _input.gui_input.connect(func(ev: InputEvent):
        var k := ev as InputEventKey
        if k and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
            close()
            _input.accept_event())
    _input.focus_exited.connect(func():
        # 다른 곳을 눌러 입력칸에서 벗어나면 닫음 (웹 사파리 입력 창이 떠 있는 동안은 예외)
        if is_open and not _web_editing():
            close.call_deferred())
    v.add_child(_input)
    if Net.chat_received.is_connected(_on_chat) == false:
        Net.chat_received.connect(_on_chat)
    _refresh_log()


func _exit_tree() -> void:
    if _blocking:
        Settings.popup_open = false
        _blocking = false


func _web_editing() -> bool:
    return UI.WebText.needed()


func toggle() -> void:
    if is_open:
        close()
    else:
        open()


func open() -> void:
    if is_open:
        return
    is_open = true
    _input.visible = true
    _input.text = ""
    _panel.mouse_filter = Control.MOUSE_FILTER_STOP
    if not Settings.popup_open:
        Settings.popup_open = true          # 입력하는 동안 캐릭터 조작 막기
        _blocking = true
    if UI.WebText.needed():
        UI.WebText.open(_input)             # 사파리·아이폰 웹: 브라우저 입력 창으로
    else:
        _input.grab_focus.call_deferred()
    _refresh_log()


func close() -> void:
    if not is_open:
        return
    is_open = false
    _input.visible = false
    _input.release_focus()
    _panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if _blocking:
        Settings.popup_open = false
        _blocking = false
    _refresh_log()


func _unhandled_input(event: InputEvent) -> void:
    var k := event as InputEventKey
    if k == null or not k.pressed or k.echo or is_open:
        return
    if k.keycode == hotkey or (hotkey == KEY_ENTER and k.keycode == KEY_KP_ENTER):
        if Settings.popup_open:
            return
        open()
        get_viewport().set_input_as_handled()


func _on_submit(text: String) -> void:
    text = text.strip_edges()
    if text != "":
        if game and game.has_method(&"is_online_match") and game.is_online_match() and Net.is_online():
            Net.send_chat(text)
        else:
            # 혼자 연습: 내 화면에만
            var me := _my_fighter()
            _on_chat(me.display_name if me else "나", WordFilter.mask(text), false)
    close()


func _my_fighter() -> Node:
    if game == null:
        return null
    var h = game.get("human")
    if h and is_instance_valid(h):
        return h
    var fs = game.get("fighters")
    if fs == null:
        return null
    for k in ["me", "my_slot"]:
        var i = game.get(k)
        if i != null and int(i) >= 0 and int(i) < fs.size():
            return fs[int(i)]
    return null


func _on_chat(nick: String, text: String, system: bool) -> void:
    _lines.append([nick, text, system, _now()])
    if _lines.size() > LOG_KEEP:
        _lines.pop_front()
    _last_msg_t = _now()
    _refresh_log()
    if system:
        return
    var f := _fighter_by_name(nick)
    if f:
        _show_bubble(f, text)


## 게임이 직접 정한 채팅 한 줄 (깜깜 저택: 서버가 보이는 사람에게만 보냄, 밤엔 이름 대신 "누군가")
##   f: 말풍선을 띄울 캐릭터 (이름으로 찾지 않음)
func receive(nick: String, text: String, f: Node) -> void:
    _lines.append([nick, text, false, _now()])
    if _lines.size() > LOG_KEEP:
        _lines.pop_front()
    _last_msg_t = _now()
    _refresh_log()
    if f:
        _show_bubble(f, text)


func _fighter_by_name(nick: String) -> Node:
    if game == null:
        return null
    var fs = game.get("fighters")
    if fs == null:
        return null
    for f in fs:
        if is_instance_valid(f) and String(f.display_name) == nick:
            return f
    # 혼자 연습에서 내 이름은 "나"
    var me := _my_fighter()
    if me and (nick == Net.nickname or nick == "나"):
        return me
    return null


func _now() -> float:
    return Time.get_ticks_msec() / 1000.0


func _refresh_log() -> void:
    if _log == null:
        return
    var n := LOG_KEEP if is_open else LOG_SHOW
    var src := _lines.slice(-n)
    var parts: Array = []
    for e in src:
        var t := String(e[1]).replace("[", "[lb]")
        if bool(e[2]):
            parts.append("[color=#ffd166]%s[/color]" % t)
        else:
            parts.append("[b][color=#8fe3ff]%s[/color][/b]  %s" % [String(e[0]).replace("[", "[lb]"), t])
    _log.text = "\n".join(parts)
    _log.visible = not parts.is_empty()


func _show_bubble(f: Node, text: String) -> void:
    var e: Dictionary = _bubbles.get(f, {})
    var box: PanelContainer = e.get("box")
    if box == null or not is_instance_valid(box):
        box = PanelContainer.new()
        var sb := UI.box(Color(1.0, 0.99, 0.95), 14, 10, Color(0.114, 0.208, 0.341), 3, 3)
        box.add_theme_stylebox_override("panel", sb)
        box.mouse_filter = Control.MOUSE_FILTER_IGNORE
        var l := Label.new()
        l.add_theme_font_size_override("font_size", 17)
        l.add_theme_color_override("font_color", Color(0.114, 0.208, 0.341))
        l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        l.custom_minimum_size.x = 0
        box.add_child(l)
        add_child(box)
        move_child(box, 0)
    var lab: Label = box.get_child(0)
    lab.text = text
    # 짧은 글은 딱 맞게, 긴 글은 폭 260 에서 줄바꿈
    var w := clampf(lab.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 4.0, 30.0, 260.0)
    lab.custom_minimum_size.x = w
    box.reset_size()
    _bubbles[f] = {"box": box, "until": _now() + minf(BUBBLE_BASE + text.length() * BUBBLE_PER, BUBBLE_MAX)}


func _process(_delta: float) -> void:
    # 채팅 창 자리: 왼쪽, 화면 가운데보다 조금 아래 (위쪽은 게임마다 순위·정보 칸)
    var scr := get_viewport_rect().size
    _panel.custom_minimum_size.x = minf(420.0, scr.x * 0.42)
    _panel.reset_size()
    _panel.position = Vector2(16, scr.y * 0.62 - _panel.size.y)
    var fresh := _now() - _last_msg_t < LOG_FADE
    _panel.visible = is_open or (fresh and not _lines.is_empty())
    _panel.modulate.a = 1.0 if is_open else clampf((LOG_FADE - (_now() - _last_msg_t)) / 1.5, 0.0, 1.0)
    # 말풍선: 캐릭터 머리 위 (화면 좌표로 옮겨 그림)
    var cam := get_viewport().get_camera_3d()
    var now := _now()
    for f in _bubbles.keys():
        var e: Dictionary = _bubbles[f]
        var box: PanelContainer = e.box
        if not is_instance_valid(f) or not is_instance_valid(box) or now > float(e.until):
            if is_instance_valid(box):
                box.queue_free()
            _bubbles.erase(f)
            continue
        var head: Vector3 = (f as Node3D).global_position + Vector3(0, 2.45 * float(f.get("body_scale") if f.get("body_scale") != null else 1.0), 0)
        if cam == null or cam.is_position_behind(head) or not (f as Node3D).is_visible_in_tree() \
                or (game and game.has_method(&"bubble_visible") and not game.bubble_visible(f)):
            box.visible = false
            continue
        var p := cam.unproject_position(head)
        box.visible = true
        box.reset_size()
        var scr2 := get_viewport_rect().size
        var bp := p - Vector2(box.size.x * 0.5, box.size.y)
        # 화면 밖으로 나가지 않게 (가까이서 비추는 게임은 머리 위가 화면 위쪽 밖일 수 있음)
        bp.x = clampf(bp.x, 8.0, scr2.x - box.size.x - 8.0)
        bp.y = clampf(bp.y, 64.0, scr2.y - box.size.y - 8.0)
        box.position = bp
        box.modulate.a = clampf((float(e.until) - now) / 0.4, 0.0, 1.0)
