extends Control
## 클라이언트 메뉴 앱: 타이틀(닉네임/접속) → 로비 → 방 화면 전환, 알림(토스트), 게임 씬 진입.
## 전용 서버(--server)로 실행되면 UI를 만들지 않는다.

const UI := preload("res://scripts/ui/ui_kit.gd")
const TITLE := preload("res://scripts/ui/title_screen.gd")
const LOBBY_PATH := "res://scripts/ui/lobby_screen.gd"
const ROOM_PATH := "res://scripts/ui/room_screen.gd"
const MANOR_LOBBY_PATH := "res://scripts/ui/manor_lobby.gd"      ## 깜깜 저택 대기룸 (꺼져 있으면 안 불러옴 — 빌드에서 빠짐)
const GAME_SCENE := "res://scenes/match.tscn"
const LoadingOverlay := preload("res://scripts/ui/loading_overlay.gd")
const GameRegistry := preload("res://scripts/core/game_registry.gd")
const SETTINGS_PATH := "user://settings.cfg"
const RETRO_BG := preload("res://shaders/retro_bg.gdshader")

var current_name := ""
var _current: Control
var _toast: Label
var _toast_tween: Tween
var local_server_pid := -1
var _sky: Control
var _backdrop: Node

## 두 손가락 화면 확대 (모바일 앱·모바일 웹의 메뉴 화면: 첫 화면·로비·방). 화면 전체를 돋보기처럼 키우고,
## 두 손가락을 움직이면 따라 이동. 1배 근처로 줄이면 원래대로. 게임 화면으로 넘어가면 풀린다.
## (브라우저 확대는 게임 화면이 터치를 받느라 막혀 있어서, 앱이 직접 처리한다)
const ZOOM_MAX := 3.0
var _zoom := 1.0
var _pan := Vector2.ZERO
var _touches := {}                 ## 손가락 번호 -> 위치
var _pinch := false
var _pinch_d0 := 1.0
var _pinch_z0 := 1.0
var _pinch_world := Vector2.ZERO   ## 두 손가락 가운데 아래에 있던 화면 내용의 (확대 전) 위치


func _gradient_rect(colors: Array) -> TextureRect:
    var grad := Gradient.new()
    grad.remove_point(1)
    grad.set_color(0, colors[0])
    for i in range(1, colors.size()):
        grad.add_point(float(i) / (colors.size() - 1), colors[i])
    var gt := GradientTexture2D.new()
    gt.gradient = grad
    gt.fill_from = Vector2(0.5, 0.0)
    gt.fill_to = Vector2(0.5, 1.0)
    var r := TextureRect.new()
    r.texture = gt
    r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    r.stretch_mode = TextureRect.STRETCH_SCALE
    r.mouse_filter = Control.MOUSE_FILTER_IGNORE
    r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    return r


## 메뉴 뒤에 살아 움직이는 3D 아레나 (첫 화면이 먼저 뜬 다음 만든다)
func _spawn_backdrop() -> void:
    await get_tree().process_frame
    await get_tree().process_frame
    if not is_inside_tree() or _backdrop:
        return
    var world: Node = load(GAME_SCENE).instantiate()
    world.set("menu_mode", true)
    add_child(world)
    move_child(world, 0)
    _backdrop = world
    _sky.visible = false


func _ready() -> void:
    if Net.is_server:
        return
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    preload("res://scripts/core/settings.gd").ensure()     # 옵션(키·소리 크기) 저장해 둔 값 반영
    set_anchors_preset(Control.PRESET_FULL_RECT)
    theme = UI.make_theme()

    # 배경: 레트로 장난감 무늬 (크림 바탕 + 햇살 + 아래 체크 띠). 3D 월드는 메뉴 뒤에 띄우지 않는다(가볍게)
    _sky = ColorRect.new()
    var mat := ShaderMaterial.new()
    mat.shader = RETRO_BG
    _sky.material = mat
    _sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(_sky)

    _toast = UI.heading("", 20, UI.CREAM)
    _toast.add_theme_stylebox_override("normal", UI.box(UI.INK, 26, 22, UI.INK, 0, 5))
    _toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _toast.modulate.a = 0.0
    _toast.z_index = 10

    Net.disconnected.connect(_on_disconnected)
    Net.error_message.connect(_on_error)
    Net.game_started.connect(_on_game_started)
    Net.left_room.connect(_on_left_room)
    Net.room_updated.connect(_on_room_updated)

    Sfx.bgm("menu")
    if Net.is_logged_in():
        show_screen("room" if Net.in_room() else "lobby")
    else:
        show_screen("title")
    add_child(_toast)
    if Fighter.touch_device():
        add_child(load("res://scripts/ui/rotate_hint.gd").new())


func show_screen(screen: String) -> void:
    var began := Time.get_ticks_msec()
    if _current:
        _current.queue_free()
    var s: Control
    match screen:
        "title":
            s = TITLE.new()
        "lobby":
            s = load(LOBBY_PATH).new()
        "room":
            var manor := GameRegistry.MANOR_ENABLED and String(Net.room.get("kind", "")) == "manor"
            s = load(MANOR_LOBBY_PATH if manor else ROOM_PATH).new()
    s.set("app", self)
    s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(s)
    if _toast and _toast.get_parent() == self:
        move_child(_toast, -1)
    _current = s
    current_name = screen
    if screen == "title" and OS.has_feature("web"):
        JavaScriptBridge.eval("performance.mark('spw-title-ready'); console.info('[load] navigation_to_title_ms=', Math.round(performance.now()))")
    if screen == "lobby" and Net.connect_started_ms > 0:
        print("[load] connect_to_lobby_ms=", Time.get_ticks_msec() - Net.connect_started_ms)
        Net.connect_started_ms = 0
    print("[load] screen=", screen, " build_ms=", Time.get_ticks_msec() - began, " engine_elapsed_ms=", Time.get_ticks_msec())


func toast(text: String, color: Color = UI.INK) -> void:
    Sfx.play("error" if color == UI.DANGER else "notify")
    _toast.text = text
    _toast.add_theme_stylebox_override("normal", UI.box(Color(color, 1.0), 26, 22, UI.INK, 0, 5))
    _toast.size = _toast.get_minimum_size()
    _toast.position = Vector2((get_viewport_rect().size.x - _toast.size.x) * 0.5, get_viewport_rect().size.y - 90)
    if _toast_tween:
        _toast_tween.kill()
    _toast.modulate.a = 1.0
    _toast_tween = create_tween()
    _toast_tween.tween_interval(2.4)
    _toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)


# ---- 설정 저장 (닉네임, 서버 주소)
func load_setting(key: String, default_value: Variant) -> Variant:
    var cfg := ConfigFile.new()
    if cfg.load(SETTINGS_PATH) != OK:
        return default_value
    return cfg.get_value("client", key, default_value)


func save_setting(key: String, value: Variant) -> void:
    var cfg := ConfigFile.new()
    cfg.load(SETTINGS_PATH)
    cfg.set_value("client", key, value)
    cfg.save(SETTINGS_PATH)


## 테스트용: 이 PC에서 헤드리스 서버 프로세스를 띄운다
func start_local_server(port: int) -> bool:
    if local_server_pid > 0 and OS.is_process_running(local_server_pid):
        return true
    var args := PackedStringArray(["--headless"])
    if OS.has_feature("editor"):
        args.append_array(["--path", ProjectSettings.globalize_path("res://")])
    args.append_array(["--", "--server", "--port", str(port)])
    local_server_pid = OS.create_process(OS.get_executable_path(), args)
    get_tree().root.set_meta("local_server_pid", local_server_pid)
    return local_server_pid > 0


func start_offline_practice(game_id: String = "") -> void:
    Net.match_config = {}
    var gid: String = game_id if game_id != "" else GameRegistry.default_id()
    load("res://scripts/world/world.gd").offline_game_id = gid
    LoadingOverlay.show_game(get_tree(), gid)
    await LoadingOverlay.open_and_wait(get_tree(), "게임 불러오는 중…")
    get_tree().change_scene_to_file(GAME_SCENE)


func _input(event: InputEvent) -> void:
    if event is InputEventScreenTouch:
        var t := event as InputEventScreenTouch
        if t.pressed:
            _touches[t.index] = t.position
        else:
            _touches.erase(t.index)
        if _touches.size() == 2:
            _begin_pinch()
        elif _pinch and _touches.size() < 2:
            _pinch = false
            if _zoom < 1.1:
                _set_zoom(1.0, Vector2.ZERO)
    elif event is InputEventScreenDrag:
        var d := event as InputEventScreenDrag
        if not _touches.has(d.index):
            return
        _touches[d.index] = d.position
        if _pinch and _touches.size() == 2:
            var p: Array = _touches.values()
            var dist := maxf((p[0] as Vector2).distance_to(p[1]), 1.0)
            var mid: Vector2 = ((p[0] as Vector2) + (p[1] as Vector2)) * 0.5
            var z := clampf(_pinch_z0 * dist / _pinch_d0, 1.0, ZOOM_MAX)
            _set_zoom(z, mid - _pinch_world * z)
            get_viewport().set_input_as_handled()      # 확대하는 동안 버튼·스크롤이 같이 움직이지 않게


func _begin_pinch() -> void:
    var p: Array = _touches.values()
    _pinch = true
    _pinch_d0 = maxf((p[0] as Vector2).distance_to(p[1]), 1.0)
    _pinch_z0 = _zoom
    var mid: Vector2 = ((p[0] as Vector2) + (p[1] as Vector2)) * 0.5
    _pinch_world = (mid - _pan) / _zoom


## 확대 배율·이동 적용 (화면 밖 빈 곳이 보이지 않게 이동 범위를 막는다)
func _set_zoom(z: float, pan: Vector2) -> void:
    var size := get_viewport_rect().size
    _zoom = z
    _pan = Vector2(clampf(pan.x, size.x * (1.0 - z), 0.0), clampf(pan.y, size.y * (1.0 - z), 0.0))
    get_viewport().canvas_transform = Transform2D(0.0, Vector2(z, z), 0.0, _pan)


func _exit_tree() -> void:
    if _zoom != 1.0 and is_inside_tree():
        get_viewport().canvas_transform = Transform2D.IDENTITY     # 게임 화면은 확대 없이


func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_CLOSE_REQUEST:
        var pid := int(get_tree().root.get_meta("local_server_pid", -1))
        if pid > 0:
            OS.kill(pid)


func _on_disconnected() -> void:
    LoadingOverlay.close(get_tree())
    show_screen("title")
    toast("서버와 연결이 끊어졌습니다", UI.DANGER)


func _on_error(text: String) -> void:
    LoadingOverlay.close(get_tree())          # 게임 시작이 거절되면 기다림 표시를 닫음
    toast(text, UI.DANGER)


func _on_left_room(reason: String) -> void:
    show_screen("lobby")
    if reason != "":
        toast(reason, UI.DANGER)


func _on_room_updated(_room: Dictionary) -> void:
    if current_name != "room":
        show_screen("room")


func _on_game_started(_room: Dictionary) -> void:
    _touches.clear()
    _pinch = false
    _set_zoom(1.0, Vector2.ZERO)
    LoadingOverlay.show_game(get_tree(), String(Net.match_config.get("game_id", "")))
    await LoadingOverlay.open_and_wait(get_tree(), "게임 불러오는 중…")
    get_tree().change_scene_to_file(GAME_SCENE)
