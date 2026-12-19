extends Control
## 1단계: 닉네임 입력 + 서버 선택(이름만 노출) + 접속

const UI := preload("res://scripts/ui/ui_kit.gd")
const GameRegistry := preload("res://scripts/core/game_registry.gd")
const UpdatePanel := preload("res://scripts/ui/update_panel.gd")
const NewsUI := preload("res://scripts/ui/news_ui.gd")

var app: Node
var _nick: LineEdit
var _server: OptionButton
var _servers: Array = []
var _status: Label
var _buttons: Array[Button] = []
var _connect_btn: Button
var _busy := false
var _pending_nick := ""
var _retry_left := 0
var _retry_url := ""
var _retry_name := ""
var _login_try := 0
var _kids: Array[TextureRect] = []
var _t := 0.0
var _card_row: HBoxContainer


func _ready() -> void:
    # 오른쪽 위: 메뉴 버튼
    var top := UI.hbox(10)
    top.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
    top.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    add_child(top)
    # 개발용: 에디터/디버그 빌드에서만 표시 (릴리스·웹 빌드에선 숨김)
    if Net.is_dev_build():
        var local_btn := UI.pill_button("이 PC 서버로 테스트", UI.BLUE)
        local_btn.pressed.connect(_on_local_pressed)
        top.add_child(local_btn)
        _buttons.append(local_btn)
    var offline_btn := UI.pill_button("혼자 연습")
    offline_btn.pressed.connect(_on_offline_pressed.bind(offline_btn))
    top.add_child(offline_btn)
    _buttons.append(offline_btn)
    var news := NewsUI.new()
    news.app = app
    top.add_child(news.news_button)
    top.add_child(UI.options_button())
    var help_btn := UI.pill_button("조작법", UI.YELLOW, UI.INK)
    help_btn.pressed.connect(_show_help)
    top.add_child(help_btn)
    var info_btn := UI.pill_button("정보")
    info_btn.pressed.connect(func():
        if not _info:
            _build_info()
        _info.visible = true)
    top.add_child(info_btn)
    # PC 앱: 게임 끄기 (웹·모바일은 브라우저/OS 가 닫으므로 없음)
    if not OS.has_feature("web") and not OS.has_feature("mobile"):
        var quit_btn := UI.pill_button("게임 종료", UI.RED)
        quit_btn.pressed.connect(func(): get_tree().quit())
        top.add_child(quit_btn)

    # 가운데 내용: 위 메뉴 줄 아래 ~ 아래 체크 띠 위 사이. 창이 낮아 안 들어가면 통째로 줄여서 맞춤 (_fit_center)
    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    center.offset_top = TOP_SPACE
    center.offset_bottom = -BOTTOM_SPACE
    center.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(center)
    _center = center
    var col := UI.vbox(16)
    _col = col
    col.alignment = BoxContainer.ALIGNMENT_CENTER
    center.add_child(col)

    # 로고 양옆으로 아이들 (통통 튀는 초상화)
    var hero := UI.hbox(30)
    hero.alignment = BoxContainer.ALIGNMENT_CENTER
    col.add_child(hero)
    var left := UI.hbox(-18)
    hero.add_child(left)
    hero.add_child(UI.logo(80))
    var right := UI.hbox(-18)
    hero.add_child(right)
    var kids := [0, 1, 4, 2, 3, 6]
    for i in kids.size():
        var t := TextureRect.new()
        t.texture = UI.portrait(kids[i])
        t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        t.custom_minimum_size = Vector2(108, 138)
        t.flip_h = i >= 3
        (left if i < 3 else right).add_child(t)
        _kids.append(t)

    var tag_row := UI.hbox(0)
    tag_row.alignment = BoxContainer.ALIGNMENT_CENTER
    col.add_child(tag_row)
    var tag := UI.badge("피하고, 치고, 멈추고, 터뜨리고! 친구들과 한 판씩 파티 게임", UI.INK, UI.CREAM)
    (tag.get_child(0) as Label).add_theme_font_size_override("font_size", 19)
    tag_row.add_child(tag)

    # 접속 카드: 서버 · 닉네임 · 출발!
    var card_row := UI.hbox(0)
    card_row.alignment = BoxContainer.ALIGNMENT_CENTER
    col.add_child(card_row)
    _card_row = card_row
    var card := PanelContainer.new()
    card.custom_minimum_size.x = 560
    card_row.add_child(card)
    var card_v := UI.vbox(12)
    card.add_child(card_v)
    # 로그인 전: 큰 로그인 버튼들만 (온라인 대전은 로그인해야 함). 로그인 뒤: 계정 · 서버 · 닉네임 · 출발!
    _login_box = UI.vbox(12)
    card_v.add_child(_login_box)
    var cv := UI.vbox(12)
    card_v.add_child(cv)
    _play_box = cv

    var server_row := UI.hbox(10)
    server_row.add_child(UI.badge("서버", UI.BLUE))
    # 서버 선택: 이름만 보여주고 주소는 숨긴다
    _server = OptionButton.new()
    _server.custom_minimum_size = Vector2(200, 46)
    _server.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _servers = Net.available_servers()
    var saved := String(app.load_setting("server_name", ""))
    for i in _servers.size():
        _server.add_item(String(_servers[i].name), i)
        if _servers[i].name == saved:
            _server.select(i)
    server_row.add_child(_server)

    # 계정: 온라인 대전은 구글·Apple 로그인 필요 (혼자 연습은 로그인 없이)
    _account_row = UI.hbox(10)
    cv.add_child(_account_row)
    cv.add_child(server_row)
    Account.changed.connect(_refresh_account)
    Account.changed.connect(_update_connect_btn)
    Account.login_waiting.connect(func(_p): _update_connect_btn())
    Account.login_failed.connect(func(_m): _update_connect_btn())
    Account.providers_loaded.connect(func(_l): _refresh_account())
    Account.login_waiting.connect(func(_p): _refresh_account())
    Account.login_failed.connect(func(m):
        _set_status(m, UI.DANGER)
        _refresh_account())
    _refresh_account()
    if Account.is_logged_in():
        Account.refresh()

    var entry := UI.hbox(12)
    cv.add_child(entry)
    _nick = UI.line_edit("닉네임 (2~12자)", String(app.load_setting("nickname", "")), Net.NICK_MAX)
    _nick.custom_minimum_size = Vector2(0, 62)
    _nick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _nick.add_theme_font_size_override("font_size", 22)
    _nick.text_submitted.connect(func(_t): _on_connect_pressed())
    entry.add_child(_nick)
    var connect_btn := UI.cta_button("출발!")
    connect_btn.custom_minimum_size = Vector2(150, 66)
    connect_btn.add_theme_font_size_override("font_size", 30)
    connect_btn.pressed.connect(_on_connect_pressed)
    entry.add_child(connect_btn)
    _buttons.append(connect_btn)
    _connect_btn = connect_btn
    _update_connect_btn()
    if UI.WebText.needed():
        # 사파리·아이폰 웹: 글자 입력은 브라우저 입력 창으로 받는다 (Godot 웹 입력이 WebKit 에서 안 먹는 경우가 있음)
        var tip := UI.label("닉네임 칸을 누르면 입력 창이 열려요.", 14, UI.MUTED)
        tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        cv.add_child(tip)

    _status = UI.label("", 16, UI.MUTED)
    _status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _status.custom_minimum_size = Vector2(0, 24)
    _status.visible = false
    card_v.add_child(_status)

    if OS.has_feature("web"):
        _build_web_promo()
    _build_update_ui()
    add_child(news)                       # 공지 띠·소식 창 (맨 위에 그려지게 마지막에)

    Net.connected.connect(_on_connected)
    Net.connection_failed.connect(_on_failed)
    Net.login_result.connect(_on_login_result)
    if Net.reconnect_nick != "":
        _nick.text = Net.reconnect_nick
        Net.reconnect_nick = ""
        _start_connect.call_deferred(Net._last_url, Net.server_name, 4)
    if not Fighter.touch_device() and Account.is_logged_in():
        _nick.grab_focus.call_deferred()


# ---- 웹 체험판 안내: PC는 Windows 다운로드, 모바일은 앱 설치로 유도
# 주소는 웹 서버의 /links.json (deploy/web-landing/links.json)
var _promo: PanelContainer
var _promo_text: Label
var _promo_btn: Button
var _promo_url := ""


func _build_web_promo() -> void:
    _promo = PanelContainer.new()
    _promo.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 18)
    _promo.custom_minimum_size.x = 300
    _promo.visible = false
    var sb := UI.box(UI.CREAM, 18, 16, UI.INK, UI.OUTLINE, 6)
    _promo.add_theme_stylebox_override("panel", sb)
    add_child(_promo)
    var v := UI.vbox(8)
    _promo.add_child(v)
    var head := UI.hbox(12)
    v.add_child(head)
    head.add_child(UI.badge("웹 체험판", UI.RED))
    _promo_text = UI.label("", 15, UI.MUTED)
    _promo_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _promo_text.custom_minimum_size.x = 268
    v.add_child(_promo_text)
    _promo_btn = UI.cta_button("")
    _promo_btn.custom_minimum_size.y = 50
    _promo_btn.add_theme_font_size_override("font_size", 21)
    _promo_btn.pressed.connect(func():
        if _promo_url != "":
            # 같은 탭에서 이동 (새 창은 팝업 차단될 수 있음). zip 은 다운로드만 되고 페이지는 그대로
            JavaScriptBridge.eval("window.location.href = %s;" % JSON.stringify(_promo_url)))
    v.add_child(_promo_btn)

    var origin := str(JavaScriptBridge.eval("window.location.origin", true))
    var http := HTTPRequest.new()
    add_child(http)
    http.request_completed.connect(func(result, code, _h, body):
        var links: Dictionary = {}
        if result == HTTPRequest.RESULT_SUCCESS and code == 200:
            var d = JSON.parse_string(body.get_string_from_utf8())
            if d is Dictionary:
                links = d
        _show_web_promo(links)
        http.queue_free())
    if http.request(origin + "/links.json") != OK:
        _show_web_promo({})


func _show_web_promo(links: Dictionary) -> void:
    var windows := String(links.get("windows", "/download/SmallPartyWorld-windows.zip"))
    if Fighter.touch_device():
        var ios := OS.has_feature("web_ios")
        var url := String(links.get("ios" if ios else "android", ""))
        if url == "":
            _promo_text.text = "모바일 앱을 준비하고 있어요. 앱이 나오면 더 부드럽게 즐길 수 있어요!"
            _promo_btn.visible = false
        else:
            _promo_text.text = "앱으로 설치하면 더 부드럽고 조작도 편해요."
            _promo_btn.text = "앱 설치하기"
            _promo_url = url
    elif OS.has_feature("web_windows"):
        _promo_text.text = "PC 버전이 훨씬 부드럽고 그래픽도 좋아요. 압축을 풀고 SmallPartyWorld.exe 실행!"
        _promo_btn.text = "PC 버전 다운로드"
        _promo_url = windows
    else:
        _promo_text.text = "PC 버전은 현재 Windows 전용이에요. 이 기기에서는 웹 체험판으로 즐겨 주세요."
        _promo_btn.visible = false
    _promo.visible = true


# ---- 조작법 창: 위에 게임 탭, 아래에 고른 게임 하나의 조작만 (긴 내용은 스크롤). 오른쪽 위 ✕ 또는 확인으로 닫기
var _help: Control
var _help_tabs: HFlowContainer
var _help_body: VBoxContainer
var _help_tab := 0

const HELP_PAGES: Array = preload("res://scripts/ui/game_help.gd").PAGES   # 게임별 조작·규칙 (불러오는 화면과 같이 씀)


func _build_help() -> void:
    _help = ColorRect.new()
    (_help as ColorRect).color = Color(UI.INK, 0.55)
    _help.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _help.visible = false
    add_child(_help)
    var v := UI.centered_panel(_help, 560)
    var top := UI.hbox(8)
    var title := UI.heading("조작법", 30)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    top.add_child(title)
    var x := UI.pill_button("×", UI.RED)
    x.focus_mode = Control.FOCUS_NONE
    x.pressed.connect(func(): _help.visible = false)
    top.add_child(x)
    v.add_child(top)
    _help_tabs = HFlowContainer.new()
    _help_tabs.add_theme_constant_override("h_separation", 8)
    _help_tabs.add_theme_constant_override("v_separation", 8)
    v.add_child(_help_tabs)
    # 내용: 화면 높이에 맞춰 넘치면 스크롤
    var scroll := ScrollContainer.new()
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.custom_minimum_size = Vector2(520, 260)
    scroll.name = "HelpScroll"
    v.add_child(scroll)
    _help_body = UI.vbox(12)
    _help_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    scroll.add_child(_help_body)
    var close := UI.cta_button("확인")
    close.pressed.connect(func(): _help.visible = false)
    v.add_child(close)
    _show_help_tab(0)


func _show_help_tab(i: int) -> void:
    _help_tab = i
    for c in _help_tabs.get_children():
        c.queue_free()
    for k in HELP_PAGES.size():
        var on: bool = k == i
        var b := UI.pill_button(String(HELP_PAGES[k][0]), UI.YELLOW if on else UI.BLUE, UI.INK if on else UI.CREAM)
        b.focus_mode = Control.FOCUS_NONE
        b.pressed.connect(_show_help_tab.bind(k))
        _help_tabs.add_child(b)
    for c in _help_body.get_children():
        c.queue_free()
    for r in HELP_PAGES[i][1]:
        var h := UI.hbox(14)
        var k := UI.badge(r[0], UI.BLUE)
        k.custom_minimum_size.x = 84
        k.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
        h.add_child(k)
        var d := UI.label(r[1], 17)
        d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        h.add_child(d)
        _help_body.add_child(h)
    _fit_help()


## 창이 화면보다 커지지 않게 내용 칸 높이를 맞춤 (작은 화면·가로 모드 휴대폰)
func _fit_help() -> void:
    if _help == null:
        return
    var scroll: ScrollContainer = _help.find_child("HelpScroll", true, false)
    if scroll == null:
        return
    var vh := get_viewport_rect().size.y
    scroll.custom_minimum_size.y = clampf(vh - 330.0, 140.0, 380.0)


# ---- 계정 줄
var _account_row: HBoxContainer
var _login_box: VBoxContainer           ## 로그인 전에만 보이는 큰 로그인 버튼들
var _play_box: VBoxContainer            ## 로그인 뒤에만: 계정 · 서버 · 닉네임 · 출발!
const PROVIDER_COLORS := {"google": Color(0.26, 0.52, 0.96), "apple": Color(0.1, 0.1, 0.12)}


## 로그인 전: 카드에 큰 로그인 버튼(구글·Apple)만. 로그인 뒤: 계정 줄 · 서버 · 닉네임 · 출발!
func _refresh_account() -> void:
    if _account_row == null:
        return
    var logged := Account.is_logged_in()
    _login_box.visible = not logged
    _play_box.visible = logged
    for c in _login_box.get_children():
        c.queue_free()
    for c in _account_row.get_children():
        c.queue_free()
    if not logged:
        _build_login_box()
        return
    _account_row.add_child(UI.badge("계정", UI.BLUE))
    var name := String(Account.info.get("provider_name", ""))
    var t := UI.label(("%s 계정으로 로그인됨" % name if name != "" else "로그인됨") + ("  ·  " + Account.plays_text() if Account.plays_text() != "" else ""), 16)
    t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    t.clip_text = true
    t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    _account_row.add_child(t)
    var out := UI.pill_button("로그아웃", UI.MUTED)
    out.pressed.connect(func(): Account.logout())
    _account_row.add_child(out)
    if not Fighter.touch_device() and is_instance_valid(_nick) and _nick.text.strip_edges() == "":
        _nick.grab_focus.call_deferred()


## 큰 로그인 버튼: 구글(흰 바탕·색 G) · Apple(검정). 서버가 아직 지원하지 않는 방법은 '준비 중'으로 잠금
func _build_login_box() -> void:
    var title := Label.new()
    title.text = "로그인하고 친구들과 한 판!"
    title.add_theme_font_override("font", UI.DISPLAY_FONT)
    title.add_theme_font_size_override("font_size", 30)
    title.add_theme_color_override("font_color", UI.INK)
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _login_box.add_child(title)
    if Account.native_pending():
        var pending := UI.label("Google 계정 확인 중…", 19)
        pending.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _login_box.add_child(pending)
        var switch := UI.pill_button("브라우저로 전환", UI.BLUE)
        switch.pressed.connect(Account.switch_to_browser)
        _login_box.add_child(switch)
        return
    if Account.is_waiting():
        var w := UI.label("브라우저에서 로그인을 마치고 돌아와 주세요…", 19)
        w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        _login_box.add_child(w)
        var cancel := UI.pill_button("취소", UI.MUTED)
        cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        cancel.pressed.connect(func():
            Account.cancel_login()
            _refresh_account())
        _login_box.add_child(cancel)
        return
    var have := {}
    for pv in Account.providers:
        have[String(pv.id)] = true
    var loading := Account.providers.is_empty()
    _login_box.add_child(_login_button("google", "Google로 계속하기", Color(1.0, 0.99, 0.96), UI.INK, have.has("google"), loading))
    if have.has("apple"):
        _login_box.add_child(_login_button("apple", "Apple로 계속하기", Color(0.08, 0.08, 0.1), Color.WHITE, true, loading))
    var hint := "온라인 대전은 로그인이 필요해요 · 혼자 연습은 로그인 없이 할 수 있어요"
    if OS.get_name() == "Android":
        var actions := UI.hbox(8)
        actions.alignment = BoxContainer.ALIGNMENT_CENTER
        _login_box.add_child(actions)
        var browser := UI.pill_button("브라우저에서 인증하기", UI.BLUE)
        browser.disabled = not have.has("google") and not have.has("apple")
        browser.pressed.connect(func():
            _set_status("", UI.MUTED)
            if have.has("google") and have.has("apple"):
                _choose_external_provider()
            else:
                Account.start_login("google" if have.has("google") else "apple", Account.LoginRoute.EXTERNAL))
        actions.add_child(browser)
        if not Account.login_diagnostic.is_empty():
            var diag := UI.pill_button("로그인 진단", UI.INK)
            diag.pressed.connect(_show_login_diagnostic)
            actions.add_child(diag)
        return
    var note := UI.label("로그인 서버에 연결하는 중…" if loading else hint, 15, UI.MUTED)
    note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _login_box.add_child(note)


func _choose_external_provider() -> void:
    var dialog := ConfirmationDialog.new()
    dialog.title = "브라우저에서 인증하기"
    dialog.ok_button_text = "Google"
    dialog.cancel_button_text = "취소"
    dialog.add_button("Apple", true, "apple")
    dialog.confirmed.connect(func(): Account.start_login("google", Account.LoginRoute.EXTERNAL))
    dialog.custom_action.connect(func(_action):
        dialog.hide()
        Account.start_login("apple", Account.LoginRoute.EXTERNAL))
    dialog.visibility_changed.connect(func():
        if not dialog.visible:
            dialog.queue_free())
    add_child(dialog)
    dialog.popup_centered_clamped(Vector2i(410, 120))


func _show_login_diagnostic() -> void:
    var dialog := AcceptDialog.new()
    dialog.title = "최근 로그인 오류"
    var panel := StyleBoxFlat.new()
    panel.bg_color = Color("#24344c")
    panel.set_content_margin_all(16)
    dialog.add_theme_stylebox_override("panel", panel)
    dialog.get_label().add_theme_color_override("font_color", Color.WHITE)
    var report := Account.login_diagnostic
    dialog.dialog_text = report.replace("\nSHA-1 ", "\nSHA-1\n").replace(":", ":\u200b")
    dialog.dialog_autowrap = true
    dialog.ok_button_text = "닫기"
    var copy := dialog.add_button("진단 복사", true, "copy")
    dialog.custom_action.connect(func(_action):
        DisplayServer.clipboard_set(report)
        copy.text = "복사했어요")
    dialog.visibility_changed.connect(func():
        if not dialog.visible:
            dialog.queue_free())
    add_child(dialog)
    dialog.popup_centered_clamped(Vector2i(530, 220))


func _login_button(id: String, text: String, bg: Color, fg: Color, avail: bool, loading: bool) -> Button:
    var label := text
    if not avail and not loading:
        label += " (준비 중)"
    var b := UI.colored_button("", bg, bg.lightened(0.06) if bg.v < 0.5 else bg.darkened(0.04), Color(0, 0, 0, 0), fg)
    b.custom_minimum_size = Vector2(0, 66)
    for st in ["normal", "hover", "pressed", "disabled"]:
        var sb = b.get_theme_stylebox(st)
        if sb is StyleBoxFlat:
            sb.border_color = UI.INK
            sb.set_border_width_all(3)
    # 글자: 왼쪽에 로고 자리(구글 = 색 G, Apple = 흰 원) + 가운데 문구
    var row := UI.hbox(14)
    row.alignment = BoxContainer.ALIGNMENT_CENTER
    row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    row.mouse_filter = Control.MOUSE_FILTER_IGNORE
    b.add_child(row)
    var mark := Label.new()
    mark.text = "G" if id == "google" else "●"
    mark.add_theme_font_override("font", UI.DISPLAY_FONT)
    mark.add_theme_font_size_override("font_size", 34 if id == "google" else 22)
    mark.add_theme_color_override("font_color", Color(0.26, 0.52, 0.96) if id == "google" else Color.WHITE)
    mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
    row.add_child(mark)
    var tl := Label.new()
    tl.text = label
    tl.add_theme_font_override("font", UI.DISPLAY_FONT)
    tl.add_theme_font_size_override("font_size", 26)
    tl.add_theme_color_override("font_color", fg)
    tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
    row.add_child(tl)
    b.disabled = not avail
    if not avail:
        row.modulate.a = 0.55
        var dsb = b.get_theme_stylebox("disabled")
        if dsb is StyleBoxFlat:
            dsb.bg_color = Color(bg, 0.55)          # 잠겨도 그 버튼 색은 알아보게 (회색 대신 흐리게)
    b.pressed.connect(func():
        _set_status("", UI.MUTED)
        Account.start_login(id))
    return b


## 정보: 버전, 문의처, 개인정보처리방침·이용약관 (스토어 심사·법적 고지용)
const CONTACT_EMAIL := "cshee8508@gmail.com"
var _info: Control


func _build_info() -> void:
    _info = ColorRect.new()
    (_info as ColorRect).color = Color(UI.INK, 0.55)
    _info.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _info.visible = false
    add_child(_info)
    var v := UI.centered_panel(_info, 520)
    v.add_child(UI.heading("정보", 30))
    v.add_child(UI.label("Small Party World  v%s" % Boot.version(), 18))
    v.add_child(UI.label("제작 Cloudish Soft (클라우디시 소프트)", 16, UI.MUTED))
    var mail := UI.label("문의·신고·데이터 삭제 요청: %s" % CONTACT_EMAIL, 16, UI.MUTED)
    mail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    v.add_child(mail)
    _info_account = UI.label("", 15, UI.MUTED)
    _info_account.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    v.add_child(_info_account)
    _info_delete = UI.secondary_button("계정 삭제")
    _info_delete.pressed.connect(_on_delete_account)
    v.add_child(_info_delete)
    var site: String = Updater.site
    var links := [
        ["개인정보처리방침", site + "/privacy/"],
        ["이용약관", site + "/terms/"],
        ["문의·지원", site + "/support/"],
        ["이메일 보내기", "mailto:" + CONTACT_EMAIL + "?subject=%5BSmall%20Party%20World%5D%20"],
    ]
    var grid := GridContainer.new()
    grid.columns = 2
    grid.add_theme_constant_override("h_separation", 10)
    grid.add_theme_constant_override("v_separation", 10)
    for l in links:
        var b := UI.secondary_button(l[0])
        b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        var url: String = l[1]
        b.pressed.connect(func(): OS.shell_open(url))
        grid.add_child(b)
    v.add_child(grid)
    var close := UI.cta_button("닫기")
    close.pressed.connect(func(): _info.visible = false)
    v.add_child(close)
    _info.visibility_changed.connect(_update_info_account)
    Account.changed.connect(_update_info_account)


var _info_account: Label
var _info_delete: Button
var _delete_armed := false


func _update_info_account() -> void:
    _delete_armed = false
    if Account.is_logged_in():
        _info_account.text = "계정 번호 %s (%s 로그인) — 문의·결제 확인 때 알려 주세요" % [String(Account.info.get("id", "…")), String(Account.info.get("provider_name", ""))]
        _info_delete.visible = true
        _info_delete.text = "계정 삭제"
    else:
        _info_account.text = "로그인하지 않았어요"
        _info_delete.visible = false


## 계정 삭제: 두 번 눌러야 지움 (토큰·로그인 정보 삭제, 되돌릴 수 없음)
func _on_delete_account() -> void:
    if not _delete_armed:
        _delete_armed = true
        _info_delete.text = "정말 삭제할까요? 한 번 더 누르면 삭제돼요"
        return
    _delete_armed = false
    _info_delete.disabled = true
    var ok := await Account.delete_account()
    _info_delete.disabled = false
    _info_account.text = "계정을 삭제했어요" if ok else "삭제하지 못했어요. 잠시 뒤 다시 시도하거나 문의해 주세요"
    _info_delete.visible = not ok


func _show_help() -> void:
    if not _help:
        _build_help()
    _help.visible = true
    _fit_help()


func _exit_tree() -> void:
    Net.connected.disconnect(_on_connected)
    Net.connection_failed.disconnect(_on_failed)
    Net.login_result.disconnect(_on_login_result)


## 고르는 메뉴 (파티 게임들 + 깜깜 저택)
func _on_offline_pressed(btn: Button) -> void:
    var mods: Array = GameRegistry.all()
    var menu := PopupMenu.new()
    menu.add_theme_font_size_override("font_size", 20)
    for i in mods.size():
        menu.add_item(mods[i].display_name, i)
    # 깜깜 저택 (파티 게임 목록엔 없는 단독 판): 봇 7명과 혼자 연습
    if GameRegistry.MANOR_ENABLED:
        menu.add_separator()
        menu.add_item("깜깜 저택 (실험 중 · 봇과 연습)", 1000)
    menu.id_pressed.connect(func(i):
        app.start_offline_practice("dark_manor" if i == 1000 else mods[i].id))
    add_child(menu)
    menu.popup(Rect2i(Vector2i(btn.global_position + Vector2(0, btn.size.y)), Vector2i(int(btn.size.x), 0)))


func _selected_server() -> Dictionary:
    var i := maxi(_server.selected, 0)
    return _servers[i]


func _check_nick() -> bool:
    var n := _nick.text.strip_edges()
    if n.length() < Net.NICK_MIN:
        _set_status("닉네임을 %d자 이상 입력하세요" % Net.NICK_MIN, UI.DANGER)
        _nick.grab_focus()
        return false
    return true


func _on_connect_pressed() -> void:
    if not _check_nick():
        return
    if not Account.is_logged_in():
        _set_status("온라인 대전은 로그인이 필요해요. 위에서 로그인해 주세요 (혼자 연습은 로그인 없이 할 수 있어요)", UI.DANGER)
        return
    if Updater.required:
        _set_status("새 버전이 나왔어요. 왼쪽 아래 업데이트 버튼을 눌러 주세요 (혼자 연습은 가능)", UI.DANGER)
        return
    var s := _selected_server()
    _start_connect(String(s.url), String(s.name), 0)


func _on_local_pressed() -> void:
    if not _check_nick():
        return
    if not app.start_local_server(Net.DEFAULT_PORT):
        _set_status("서버 프로세스를 시작하지 못했습니다", UI.DANGER)
        return
    _set_status("로컬 서버를 여는 중…", UI.MUTED)
    _set_busy(true)
    # 서버가 뜰 때까지 잠시 기다린 뒤 몇 번 재시도
    await get_tree().create_timer(1.5).timeout
    _start_connect(String(Net.LOCAL_TEST_SERVER.url), String(Net.LOCAL_TEST_SERVER.name), 4)


func _start_connect(url: String, display_name: String, retries: int) -> void:
    _pending_nick = _nick.text.strip_edges()
    _retry_left = retries
    _retry_url = url
    _retry_name = display_name
    app.save_setting("nickname", _pending_nick)
    app.save_setting("server_name", display_name)
    _set_status("%s에 접속 중…" % display_name, UI.MUTED)
    _set_busy(true)
    Net.connect_to_server(url, display_name)


func _on_connected() -> void:
    _set_status("로그인 중…", UI.MUTED)
    Net.login(_pending_nick)
    # 응답이 없으면(서버가 예전 버전이라 요청을 못 알아듣는 경우 등) 무한 대기하지 않게
    var my_try := _login_try + 1
    _login_try = my_try
    await get_tree().create_timer(Net.LOGIN_TIMEOUT).timeout
    if is_inside_tree() and _login_try == my_try and not Net.is_logged_in() and Net.is_online():
        Net.disconnect_from_server()
        _set_busy(false)
        _set_status("%s 응답 없음 — 서버와 게임 버전이 다를 수 있습니다 (서버 업데이트 필요)" % _retry_name, UI.DANGER)


func _on_failed(reason: String) -> void:
    if _retry_left > 0:
        _retry_left -= 1
        await get_tree().create_timer(1.0).timeout
        Net.connect_to_server(_retry_url, _retry_name)
        return
    _set_busy(false)
    _set_status("%s: %s" % [_retry_name, reason], UI.DANGER)


func _on_login_result(ok: bool, message: String) -> void:
    _login_try += 1
    if ok:
        app.show_screen("lobby")
        app.toast("%s 님, 환영합니다!" % message, UI.GOOD)
    else:
        Net.disconnect_from_server()
        _set_busy(false)
        _set_status(message, UI.DANGER)
        _nick.grab_focus()


func _set_busy(busy: bool) -> void:
    _busy = busy
    for b in _buttons:
        if is_instance_valid(b):
            b.disabled = busy
    _nick.editable = not busy
    _server.disabled = busy
    _update_connect_btn()


## 출발 버튼: 로그인 결과를 기다리는 동안(브라우저에서 로그인 → 앱이 확인하기까지)은 "확인 중" 으로 못 누르게
##   (예전: 로그인 직후 바로 누르면 아직 로그인 전 상태라 "로그인해 주세요" 가 나왔음)
func _update_connect_btn() -> void:
    if not is_instance_valid(_connect_btn):
        return
    if Account.is_waiting():
        _connect_btn.text = "확인 중…"
        _connect_btn.disabled = true
        _connect_btn.add_theme_font_size_override("font_size", 24)
    else:
        _connect_btn.text = "출발!"
        _connect_btn.disabled = _busy
        _connect_btn.add_theme_font_size_override("font_size", 30)


func _set_status(text: String, color: Color) -> void:
    _status.text = text
    _status.visible = text != ""
    _status.add_theme_color_override("font_color", UI.RED if color == UI.DANGER else UI.MUTED)


## 아이들이 차례로 통통 뛴다
const TOP_SPACE := 78.0             ## 위 메뉴 버튼 줄 자리
const BOTTOM_SPACE := 124.0         ## 아래 체크 띠 자리
var _center: CenterContainer
var _col: VBoxContainer


## 창이 낮으면 가운데 내용을 통째로 줄여 메뉴 버튼·체크 띠와 겹치지 않게
func _fit_center() -> void:
    if _center == null or _col == null:
        return
    # 위 메뉴 줄과 아래 체크 띠 사이 (조금 더 띄움). 내용 높이가 더 크면 줄인다
    var avail := size.y - TOP_SPACE - BOTTOM_SPACE
    var need := _col.get_combined_minimum_size().y
    var k := clampf((avail - 24.0) / maxf(need, 1.0), 0.6, 1.0)
    var h := need * k
    _center.pivot_offset = Vector2(size.x * 0.5, 0.0)
    _center.scale = Vector2(k, k)
    _center.offset_top = TOP_SPACE + maxf((avail - h) * 0.5, 0.0)
    _center.offset_bottom = _center.offset_top + need - size.y          # 내용 높이만큼 (줄이기 전)


func _process(delta: float) -> void:
    _t += delta
    _fit_center()
    for i in _kids.size():
        var ph := _t * 3.2 - i * 0.55
        var hop := maxf(sin(ph), 0.0)
        _kids[i].pivot_offset = _kids[i].size * Vector2(0.5, 1.0)
        _kids[i].position.y = -hop * 16.0
        _kids[i].rotation = sin(ph * 0.5) * 0.04


# ---- 버전 표시 + 새 버전 안내 (Updater)
func _build_update_ui() -> void:
    # 새 버전 카드: 접속 카드 바로 아래 (새 버전이 있을 때만 보임)
    var panel := UpdatePanel.new()
    panel.custom_minimum_size.x = 560
    var row := UI.hbox(0)
    row.alignment = BoxContainer.ALIGNMENT_CENTER
    row.add_child(panel)
    _card_row.get_parent().add_child(row)
    _card_row.get_parent().move_child(row, _card_row.get_index() + 1)
    # 오른쪽 아래 작은 버전 표시
    var ver := UI.label("v" + Boot.version(), 14, UI.MUTED)
    ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 14)
    ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
    ver.position.y -= 122                 # 아래 체크 띠 위
    ver.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(ver)
