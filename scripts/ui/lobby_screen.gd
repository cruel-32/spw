extends Control
## 2단계: 로비 — 방 목록(실시간, 게임 썸네일 카드), 방 만들기, 입장

const UI := preload("res://scripts/ui/ui_kit.gd")
const GameRegistry := preload("res://scripts/core/game_registry.gd")

var app: Node
var _cards := {}
var _quick: Button
var _grid: GridContainer
var _empty: Control
var _count_label: Label
var _dialog: Control
var _d_name: LineEdit
var _d_max: SpinBox
var _d_bots: CheckBox
var _d_game_index := 0
var _d_game_cards: Array[Button] = []    ## 게임 고르기 띠의 칸 5개 (가운데 = 고른 게임)
var _d_strip: HBoxContainer
var _d_dots: HBoxContainer
var _d_drag := 0.0
var _d_dragging := false
var _d_tween: Tween
const CARD_W := 150.0
const CARD_GAP := 12.0
const CAROUSEL_W := 410.0
var _d_game_desc: Label
## 방 종류 탭: "party" 파티 게임 / "manor" 깜깜 저택 (마지막으로 본 탭을 기억)
static var kind := "party"
var _panel: PanelContainer
var _tab_party: Button
var _tab_manor: Button
var _code_btn: Button
var _pick: Control                   ## 방 만들기 1단계: 어떤 방인지 고르기
var _exp_note: Label                 ## 깜깜 저택 탭: 실험 중(미완성) 안내
var _buy_btn: Button                  ## 광고 없이 하기 (결제)
var _buying := false
var _practice_btn: Button             ## 깜깜 저택 탭: 봇과 혼자 연습
var _mdialog: Control                ## 깜깜 저택 방 만들기
var _m_name: LineEdit
var _m_max: SpinBox
var _m_private: CheckBox
var _cdialog: Control                ## 초대 코드 입력
var _c_code: LineEdit
var _all_rooms: Array = []


func _ready() -> void:
    var margin := MarginContainer.new()
    margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "right"]:
        margin.add_theme_constant_override("margin_" + side, 36)
    margin.add_theme_constant_override("margin_top", 20)
    margin.add_theme_constant_override("margin_bottom", 36)
    add_child(margin)
    var root := UI.vbox(16)
    margin.add_child(root)

    # 상단 바: 로고 · 내 정보 · 나가기
    var top := UI.hbox(12)
    root.add_child(top)
    var logo := UI.logo(40)
    top.add_child(logo)
    top.add_child(UI.spacer())
    var me_text := ("%s  ·  %s" % [Net.server_name, Net.nickname]) if Net.server_name != "" else Net.nickname
    var me := UI.badge("●  " + me_text, UI.BLUE)
    top.add_child(me)
    _buy_btn = UI.pill_button("광고 없이 하기", UI.TEAL, UI.CREAM)        # 결제 (살 수 있고 아직 안 산 계정만)
    _buy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    _buy_btn.visible = false
    _buy_btn.pressed.connect(_on_buy_pressed)
    top.add_child(_buy_btn)
    _check_buy.call_deferred()
    top.add_child(preload("res://scripts/ui/tips_popup.gd").button(self, func(): return ""))   # 조작법 (게임은 창에서 고름)
    var snd := UI.options_button()
    snd.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    top.add_child(snd)
    var logout := UI.pill_button("나가기")
    logout.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    logout.pressed.connect(_on_logout)
    top.add_child(logout)

    # 방 종류 탭
    var tabs := UI.hbox(8)
    root.add_child(tabs)
    _tab_party = UI.pill_button("파티 게임", UI.INK)
    _tab_party.custom_minimum_size = Vector2(170, 46)
    _tab_party.pressed.connect(func(): _set_kind("party"))
    tabs.add_child(_tab_party)
    _tab_manor = UI.pill_button("깜깜 저택 (실험 중)", Color(0.24, 0.16, 0.36))
    _tab_manor.custom_minimum_size = Vector2(170, 46)
    _tab_manor.pressed.connect(func(): _set_kind("manor"))
    tabs.add_child(_tab_manor)
    _tab_manor.visible = GameRegistry.MANOR_ENABLED
    _tab_party.visible = GameRegistry.MANOR_ENABLED       # 탭이 하나뿐이면 탭 줄을 안 보임
    if not GameRegistry.MANOR_ENABLED:
        kind = "party"

    # 본문 패널
    var panel := PanelContainer.new()
    panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
    root.add_child(panel)
    _panel = panel
    var v := UI.vbox(18)
    panel.add_child(v)

    var bar := UI.hbox(10)
    v.add_child(bar)
    _exp_note = UI.label("실험 중인 게임이에요 — 아직 미완성이라 규칙·밸런스가 바뀌고 버그가 있을 수 있어요", 17, Color(1.0, 0.78, 0.45))
    _exp_note.visible = false
    v.add_child(_exp_note)
    _count_label = UI.heading("방 목록", 30)
    bar.add_child(_count_label)
    bar.add_child(UI.spacer())
    _code_btn = UI.plain_button("초대 코드로 들어가기")
    _code_btn.pressed.connect(func():
        if not _cdialog:
            _build_code_dialog()
        _c_code.text = ""
        _cdialog.visible = true
        _c_code.grab_focus())
    bar.add_child(_code_btn)
    _practice_btn = UI.plain_button("혼자 연습")
    _practice_btn.pressed.connect(_on_practice_pressed)
    bar.add_child(_practice_btn)
    _quick = UI.yellow_button("바로 한 판")
    _quick.pressed.connect(func(): Net.quick_play())
    bar.add_child(_quick)
    var refresh := UI.plain_button("새로고침")
    refresh.custom_minimum_size.x = 120
    refresh.pressed.connect(func(): Net.request_rooms())
    bar.add_child(refresh)
    var create := UI.cta_button("+  방 만들기")
    create.custom_minimum_size = Vector2(200, 54)
    create.add_theme_font_size_override("font_size", 23)
    create.pressed.connect(func():
        if GameRegistry.MANOR_ENABLED:
            if not _pick:
                _build_pick()
            _pick.visible = true
        else:
            _open_dialog())
    bar.add_child(create)

    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    v.add_child(scroll)
    var pad := MarginContainer.new()          # 카드 그림자가 잘리지 않게 여백
    pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    pad.add_theme_constant_override("margin_top", 6)
    pad.add_theme_constant_override("margin_bottom", 10)
    pad.add_theme_constant_override("margin_right", 10)
    scroll.add_child(pad)
    _grid = GridContainer.new()
    _grid.columns = 2
    _grid.add_theme_constant_override("h_separation", 20)
    _grid.add_theme_constant_override("v_separation", 20)
    _grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    pad.add_child(_grid)

    # 방이 없을 때: 캐릭터들 + 안내
    _empty = UI.vbox(10)
    _empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
    _empty.alignment = BoxContainer.ALIGNMENT_CENTER
    v.add_child(_empty)
    var faces := UI.hbox(-28)
    faces.alignment = BoxContainer.ALIGNMENT_CENTER
    for i in 5:
        var t := TextureRect.new()
        t.texture = UI.portrait(i)
        t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        t.custom_minimum_size = Vector2(110, 110)
        faces.add_child(t)
    _empty.add_child(faces)
    var el := UI.heading("열린 방이 없어요. 첫 방을 만들어 보세요!", 24, UI.MUTED)
    el.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _empty.add_child(el)

    _set_kind(kind)
    Net.room_list_updated.connect(_on_rooms)
    _on_rooms(Net.rooms)
    Net.request_rooms()
    resized.connect(_update_columns)
    _update_columns()


func _exit_tree() -> void:
    Net.room_list_updated.disconnect(_on_rooms)


func _update_columns() -> void:
    if _grid:
        _grid.columns = 2 if size.x >= 1100 else 1


func _on_rooms(list: Array) -> void:
    _all_rooms = list
    var shown := list.filter(func(r): return String(r.get("kind", "party")) == kind)
    _empty.visible = shown.is_empty()
    _count_label.text = ("깜깜 저택  %d" if kind == "manor" else "방 목록  %d") % shown.size()
    var present := {}
    for i in shown.size():
        var r: Dictionary = shown[i]
        var id := int(r.id)
        present[id] = true
        var card: Control = _cards.get(id)
        if card and card.get_meta("snapshot") == r:
            continue
        if card and kind == "party":
            var old: Dictionary = card.get_meta("snapshot")
            var common := r.duplicate()
            for field in ["count", "max", "state"]:
                common[field] = old[field]
            if common == old:
                _update_party_status(card, r)
                card.set_meta("snapshot", r.duplicate(true))
                continue
        var focused := false
        if card:
            var owner := get_viewport().gui_get_focus_owner()
            focused = owner != null and card.is_ancestor_of(owner)
            _grid.remove_child(card)
            card.queue_free()
        card = _make_manor_card(r) if kind == "manor" else _make_card(r)
        card.set_meta("snapshot", r.duplicate(true))
        _cards[id] = card
        _grid.add_child(card)
        _grid.move_child(card, i)
        if focused:
            var buttons := card.find_children("*", "Button", true, false)
            if not buttons.is_empty() and not buttons[0].disabled:
                buttons[0].grab_focus()
    for id in _cards.keys():
        if not present.has(id):
            var old: Control = _cards[id]
            _grid.remove_child(old)
            old.queue_free()
            _cards.erase(id)
    for i in shown.size():
        var card: Control = _cards[int(shown[i].id)]
        if card.get_index() != i:
            _grid.move_child(card, i)


## 혼자 연습 (서버 없이 이 기기에서만 · 토큰 안 씀): 파티 탭은 게임을 골라서, 저택 탭은 봇과 바로
func _on_practice_pressed() -> void:
    if app == null or not app.has_method(&"start_offline_practice"):
        return
    if kind == "manor":
        app.start_offline_practice("dark_manor")
        return
    var mods: Array = GameRegistry.all()
    var menu := PopupMenu.new()
    menu.add_theme_font_size_override("font_size", 20)
    for i in mods.size():
        menu.add_item(mods[i].display_name, i)
    menu.id_pressed.connect(func(i): app.start_offline_practice(mods[i].id))
    menu.popup_hide.connect(menu.queue_free)
    add_child(menu)
    menu.popup(Rect2i(Vector2i(_practice_btn.global_position + Vector2(0, _practice_btn.size.y)), Vector2i(int(_practice_btn.size.x), 0)))


## '광고 없이 하기' 버튼: 로그인했고, 아직 안 샀고, 이 기기에서 살 수 있을 때만
func _check_buy() -> void:
    if not Account.is_logged_in() or bool(Account.info.get("ad_free", false)):
        return
    var can: bool = await Account.purchase.available()
    if is_instance_valid(_buy_btn) and not bool(Account.info.get("ad_free", false)):
        _buy_btn.visible = can


## 결제 (Android = Play 결제창, PC·웹 = 브라우저 결제 페이지). 기다리는 동안 다시 누르면 취소
func _on_buy_pressed() -> void:
    if _buying:
        Account.purchase.cancel_requested = true
        return
    if not await preload("res://scripts/ui/buy_confirm.gd").ask(self):     # 무엇을 사는지·환불 조건 먼저
        return
    _buying = true
    _buy_btn.text = "결제 기다리는 중 · 취소" if not Account.purchase.native() else "결제 중…"
    _buy_btn.disabled = Account.purchase.native()
    var r: Dictionary = await Account.purchase.buy()
    _buying = false
    if not is_instance_valid(_buy_btn):
        return
    _buy_btn.text = "광고 없이 하기"
    _buy_btn.disabled = false
    if bool(r.get("ok", false)):
        _buy_btn.visible = false
    if app and String(r.get("message", "")) != "":
        app.toast(String(r.message), UI.TEAL if bool(r.get("ok", false)) else UI.DANGER)


## 탭 바꾸기: 저택 탭은 패널이 어두운 밤 색
func _set_kind(k: String) -> void:
    kind = k
    var manor := k == "manor"
    if manor:
        var sb := (_panel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() if _panel.get_theme_stylebox("panel") is StyleBoxFlat else UI.box(UI.CREAM, 24, 24)
        sb.bg_color = Color(0.13, 0.11, 0.22)
        _panel.add_theme_stylebox_override("panel", sb)
    else:
        _panel.remove_theme_stylebox_override("panel")
    _count_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55) if manor else UI.TEXT)
    _quick.visible = not manor
    _code_btn.visible = manor
    _practice_btn.text = "혼자 연습 (봇)" if manor else "혼자 연습"
    _exp_note.visible = manor
    _tab_party.modulate = Color(1, 1, 1, 1.0 if not manor else 0.55)
    _tab_manor.modulate = Color(1, 1, 1, 1.0 if manor else 0.55)
    for c in _empty.get_children():
        if c is Label:
            (c as Label).text = "열린 저택이 없어요. 6명이 모이면 시작할 수 있어요!" if manor else "열린 방이 없어요. 첫 방을 만들어 보세요!"
    _on_rooms(_all_rooms)


func _make_manor_card(r: Dictionary) -> Control:
    var playing: bool = r.state == "playing"
    var full: bool = int(r.count) >= int(r.max)
    var card := PanelContainer.new()
    var sb := UI.box(Color(0.2, 0.16, 0.3), 18, 16, Color(1.0, 0.8, 0.45), 3, 4)
    card.add_theme_stylebox_override("panel", sb)
    card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var h := UI.hbox(18)
    card.add_child(h)
    var pic := PanelContainer.new()
    pic.custom_minimum_size = Vector2(150, 96)
    pic.add_theme_stylebox_override("panel", UI.box(Color(0.07, 0.06, 0.14), 12, 6, Color(0.5, 0.4, 0.3), 2))
    var house := UI.title("깜깜\n저택", 26, Color(1.0, 0.82, 0.4))
    pic.add_child(house)
    h.add_child(pic)
    var info := UI.vbox(8)
    info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    info.alignment = BoxContainer.ALIGNMENT_CENTER
    h.add_child(info)
    var name_l := UI.heading(String(r.name), 24, UI.CREAM)
    name_l.clip_text = true
    name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    info.add_child(name_l)
    info.add_child(UI.label("6~12명  ·  방장 %s" % r.host_nick, 15, Color(0.8, 0.78, 0.9)))
    var chips := UI.hbox(10)
    info.add_child(chips)
    var st := "진행 중 %d일째" % int(r.get("day", 1)) if playing else ("가득 참" if full else "모이는 중 %d/%d" % [r.count, r.max])
    chips.add_child(UI.badge(st, UI.DANGER if playing else (UI.MUTED if full else Color(0.55, 0.35, 0.75))))
    var right := UI.vbox(10)
    right.alignment = BoxContainer.ALIGNMENT_CENTER
    h.add_child(right)
    var join := UI.yellow_button("들어가기")
    join.custom_minimum_size = Vector2(120, 48)
    join.disabled = playing or full
    var rid := int(r.id)
    join.pressed.connect(func(): Net.join_room(rid))
    right.add_child(join)
    return card


func _make_card(r: Dictionary) -> Control:
    var module = GameRegistry.get_or_default(String(r.get("game", "")))
    var playing: bool = r.state == "playing"
    var full: bool = int(r.count) >= int(r.max)

    var card := PanelContainer.new()
    var card_sb := UI.box(Color.WHITE, 18, 16, UI.INK, UI.OUTLINE, 4)
    card_sb.content_margin_top = 14
    card_sb.content_margin_bottom = 14
    card.add_theme_stylebox_override("panel", card_sb)
    card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var h := UI.hbox(18)
    card.add_child(h)

    h.add_child(UI.image_card(module.thumbnail(), Vector2(168, 96), module.accent))

    var info := UI.vbox(8)
    info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    info.alignment = BoxContainer.ALIGNMENT_CENTER
    h.add_child(info)
    var name_l := UI.heading(String(r.name), 24)
    name_l.clip_text = true
    name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    info.add_child(name_l)
    var rounds := int(r.get("rounds", 1))
    var gname := GameRegistry.display_name(String(r.get("game", "")))
    info.add_child(UI.label("%s%s  ·  방장 %s" % [gname, ("" if rounds <= 1 else " 외 · %d라운드" % rounds), r.host_nick], 15, UI.MUTED))
    var chips := UI.hbox(10)
    info.add_child(chips)
    var status := UI.badge("", UI.GOOD)
    chips.add_child(status)
    card.set_meta("status", status)
    if int(r.get("teams", 0)) >= 2:
        chips.add_child(UI.badge("%d팀전" % int(r.teams), UI.PRIMARY))
    if r.bot_fill:
        chips.add_child(UI.badge("봇 채우기", UI.SECONDARY))

    var right := UI.vbox(10)
    right.alignment = BoxContainer.ALIGNMENT_CENTER
    h.add_child(right)
    var count := UI.heading("", 26)
    card.set_meta("count", count)
    count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    right.add_child(count)
    var join := UI.secondary_button("입장")
    join.custom_minimum_size = Vector2(110, 48)
    join.disabled = playing or full
    var rid := int(r.id)
    join.pressed.connect(func(): Net.join_room(rid))
    right.add_child(join)
    card.set_meta("join", join)
    _update_party_status(card, r)
    return card


func _update_party_status(card: Control, r: Dictionary) -> void:
    var playing: bool = r.state == "playing"
    var full: bool = r.count >= r.max
    var status: PanelContainer = card.get_meta("status")
    (status.get_child(0) as Label).text = "게임 중" if playing else ("가득 참" if full else "대기 중")
    (status.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = UI.DANGER if playing else (UI.MUTED if full else UI.GOOD)
    (card.get_meta("count") as Label).text = "%d / %d" % [r.count, r.max]
    (card.get_meta("join") as Button).disabled = playing or full


# ---------------------------------------------------------------- 방 만들기 창
func _build_dialog() -> void:
    _dialog = ColorRect.new()
    (_dialog as ColorRect).color = Color(UI.INK, 0.55)
    _dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _dialog.visible = false
    add_child(_dialog)
    var v := UI.centered_panel(_dialog, 520)

    v.add_child(UI.heading("방 만들기", 30))

    # 게임 고르기: 좌우로 넘기는 띠 (끝없이 돎). 가운데 카드가 고른 게임. ◀ ▶·옆 카드 누르기·끌기로 넘김
    var carousel_row := UI.hbox(6)
    carousel_row.alignment = BoxContainer.ALIGNMENT_CENTER
    v.add_child(carousel_row)
    var prev := UI.pill_button("◀", UI.INK)
    prev.custom_minimum_size = Vector2(40, 56)
    prev.focus_mode = Control.FOCUS_NONE
    prev.pressed.connect(func(): _roll(-1))
    carousel_row.add_child(prev)
    var view := Control.new()
    view.custom_minimum_size = Vector2(CAROUSEL_W, 140)
    view.clip_contents = true
    view.mouse_filter = Control.MOUSE_FILTER_PASS
    view.gui_input.connect(_on_carousel_input)
    carousel_row.add_child(view)
    _d_strip = HBoxContainer.new()
    _d_strip.add_theme_constant_override("separation", int(CARD_GAP))
    _d_strip.mouse_filter = Control.MOUSE_FILTER_PASS
    view.add_child(_d_strip)
    for k in 5:                         # 칸: -2 -1 [0] +1 +2
        var b := Button.new()
        b.custom_minimum_size = Vector2(CARD_W, 140)
        b.focus_mode = Control.FOCUS_NONE
        b.mouse_filter = Control.MOUSE_FILTER_PASS
        var center := k == 2
        var bg := Color(1.0, 0.9, 0.62) if center else Color.WHITE
        var border := UI.TEAL if center else UI.INK
        for st in ["normal", "hover", "pressed", "hover_pressed"]:
            b.add_theme_stylebox_override(st, UI.box(bg if st != "hover" or center else Color(1.0, 0.97, 0.9), 14, 6, border, 4 if center else 2, 4))
        b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
        var bv := UI.vbox(4)
        bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
        bv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
        b.add_child(bv)
        var img := UI.image_card(null, Vector2(138, 78), UI.SOFT, 10)
        img.mouse_filter = Control.MOUSE_FILTER_IGNORE
        var tr := TextureRect.new()
        tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
        tr.custom_minimum_size = Vector2(138, 78)
        tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
        img.add_child(tr)
        bv.add_child(img)
        var nl := UI.heading("", 15)
        nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        nl.custom_minimum_size = Vector2(136, 40)       # 두 줄 이름도 칸 높이가 같게
        bv.add_child(nl)
        b.set_meta(&"img", img)
        b.set_meta(&"tex", tr)
        b.set_meta(&"name", nl)
        b.pressed.connect(_on_card_pressed.bind(k))
        _d_strip.add_child(b)
        _d_game_cards.append(b)
    var next := UI.pill_button("▶", UI.INK)
    next.custom_minimum_size = Vector2(40, 56)
    next.focus_mode = Control.FOCUS_NONE
    next.pressed.connect(func(): _roll(1))
    carousel_row.add_child(next)
    _d_dots = UI.hbox(8)
    _d_dots.alignment = BoxContainer.ALIGNMENT_CENTER
    v.add_child(_d_dots)
    # 게임 설명: 높이 고정 + 넘치면 스크롤 (게임을 넘길 때 설명 길이에 따라 창 높이가 바뀌지 않게)
    var desc_scroll := ScrollContainer.new()
    desc_scroll.custom_minimum_size = Vector2(0, 72)
    desc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    v.add_child(desc_scroll)
    _d_game_desc = UI.label("", 15, UI.MUTED)
    _d_game_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _d_game_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    desc_scroll.add_child(_d_game_desc)

    v.add_child(UI.heading("방 이름", 18, UI.MUTED))
    _d_name = UI.line_edit("방 이름", "", Net.ROOM_NAME_MAX)
    _d_name.text_submitted.connect(func(_t): _on_create())
    v.add_child(_d_name)

    var row := UI.hbox(26)
    v.add_child(row)
    var mv := UI.vbox(6)
    row.add_child(mv)
    mv.add_child(UI.heading("최대 인원", 18, UI.MUTED))
    _d_max = SpinBox.new()
    _d_max.min_value = 2
    _d_max.max_value = Net.MAX_PLAYERS_LIMIT
    _d_max.value = 8
    _d_max.suffix = "명"
    _d_max.custom_minimum_size = Vector2(150, 52)
    mv.add_child(_d_max)
    _d_bots = CheckBox.new()
    _d_bots.text = "빈 자리를 봇으로 채우기"
    _d_bots.add_theme_font_size_override("font_size", 18)
    _d_bots.size_flags_vertical = Control.SIZE_SHRINK_END
    row.add_child(_d_bots)

    var h := UI.hbox(10)
    v.add_child(h)
    var cancel := UI.plain_button("취소")
    cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    cancel.pressed.connect(func(): _dialog.visible = false)
    h.add_child(cancel)
    var ok := UI.cta_button("만들기")
    ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    ok.pressed.connect(_on_create)
    h.add_child(ok)


func _dialog_module():
    return GameRegistry.all()[clampi(_d_game_index, 0, GameRegistry.all().size() - 1)]


func _select_game(i: int) -> void:
    var n := GameRegistry.all().size()
    _d_game_index = posmod(i, n)
    _fill_cards()
    var m = _dialog_module()
    _d_game_desc.text = m.description
    _d_max.max_value = mini(Net.MAX_PLAYERS_LIMIT, m.max_players)
    _d_bots.disabled = not m.supports_bots
    if not m.supports_bots:
        _d_bots.button_pressed = false


## 옆 칸을 누르면 그 게임으로 넘김 (끌다가 놓은 것은 무시)
func _on_card_pressed(k: int) -> void:
    if absf(_d_drag) < 8.0 and k != 2:
        _roll(k - 2)


## 띠의 칸 5개를 지금 고른 게임 기준으로 채운다 (앞뒤로 끝없이 이어짐 — 게임 수로 나눈 나머지)
func _fill_cards() -> void:
    var mods: Array = GameRegistry.all()
    var n := mods.size()
    for k in _d_game_cards.size():
        var m = mods[posmod(_d_game_index + k - 2, n)]
        var b := _d_game_cards[k]
        (b.get_meta(&"tex") as TextureRect).texture = m.thumbnail()
        var img: PanelContainer = b.get_meta(&"img")
        img.add_theme_stylebox_override("panel", UI.box(m.accent, 10, 0, UI.INK, UI.OUTLINE))
        (b.get_meta(&"name") as Label).text = m.display_name
        b.modulate = Color(1, 1, 1, 1.0 if k == 2 else 0.6)
    _d_strip.position.x = _strip_x()
    for c in _d_dots.get_children():
        c.queue_free()
    for i in n:
        var d := ColorRect.new()
        d.custom_minimum_size = Vector2(10, 10)
        d.color = UI.INK if i == _d_game_index else Color(UI.INK, 0.25)
        _d_dots.add_child(d)


## 가운데 칸이 띠 가운데 오는 위치
func _strip_x() -> float:
    return CAROUSEL_W * 0.5 - CARD_W * 0.5 - 2.0 * (CARD_W + CARD_GAP)


## dir 칸만큼 밀어서 넘김 (+ = 오른쪽 게임). 미끄러진 뒤 칸 내용을 바꾸고 제자리로 → 끝없이 도는 것처럼 보임
func _roll(dir: int) -> void:
    if dir == 0:
        return
    if _d_tween and _d_tween.is_running():
        _d_tween.kill()
        _select_game(_d_game_index)
    _d_tween = create_tween()
    _d_tween.tween_property(_d_strip, "position:x", _strip_x() - dir * (CARD_W + CARD_GAP), 0.18) \
            .set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    _d_tween.tween_callback(func(): _select_game(_d_game_index + dir))


## 띠를 손가락·마우스로 끌어서 넘기기
func _on_carousel_input(event: InputEvent) -> void:
    var press := event as InputEventMouseButton
    var touch := event as InputEventScreenTouch
    if (press and press.button_index == MOUSE_BUTTON_LEFT and press.pressed) or (touch and touch.pressed):
        _d_dragging = true
        _d_drag = 0.0
    elif (press and press.button_index == MOUSE_BUTTON_LEFT and not press.pressed) or (touch and not touch.pressed):
        if _d_dragging and absf(_d_drag) > 40.0:
            _roll(-1 if _d_drag > 0.0 else 1)
        elif _d_dragging:
            _d_strip.position.x = _strip_x()
        _d_dragging = false
        get_tree().create_timer(0.05).timeout.connect(func(): _d_drag = 0.0)
    var motion := event as InputEventMouseMotion
    var sdrag := event as InputEventScreenDrag
    if _d_dragging and (motion or sdrag):
        var dx: float = motion.relative.x if motion else sdrag.relative.x
        _d_drag += dx
        _d_strip.position.x = _strip_x() + clampf(_d_drag, -CARD_W, CARD_W)


func _open_dialog() -> void:
    if not _dialog:
        _build_dialog()
    _select_game(_d_game_index)
    _d_name.text = "%s의 방" % Net.nickname
    _dialog.visible = true
    if not Fighter.touch_device():
        _d_name.grab_focus()
        _d_name.select_all()


func _on_create() -> void:
    _dialog.visible = false
    Net.create_room(_d_name.text, int(_d_max.value), _d_bots.button_pressed, _dialog_module().id)


# ---------------------------------------------------------------- 방 만들기 1단계: 종류 고르기
func _build_pick() -> void:
    _pick = ColorRect.new()
    (_pick as ColorRect).color = Color(UI.INK, 0.55)
    _pick.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _pick.visible = false
    add_child(_pick)
    var v := UI.centered_panel(_pick, 760)
    v.add_child(UI.heading("어떤 방을 만들까요?", 30))
    var row := UI.hbox(20)
    v.add_child(row)
    row.add_child(_kind_card("파티 게임", "돌피하기·꽈당 레이스·골프…\n여러 라운드로 즐기는 미니게임\n2~12명 · 봇 채우기 · 팀전", UI.CREAM, UI.INK, func():
        _pick.visible = false
        _open_dialog()))
    row.add_child(_kind_card("깜깜 저택", "밤이 되면 모두 유령 잠옷!\n숨은 꼬마 좀비를 찾아내는 마피아 게임\n6~12명 · 한 판 20~30분\n※ 실험 중 · 미완성 게임", Color(0.15, 0.12, 0.26), Color(1.0, 0.85, 0.5), func():
        _pick.visible = false
        _open_manor_dialog()))
    var cancel := UI.plain_button("취소")
    cancel.pressed.connect(func(): _pick.visible = false)
    v.add_child(cancel)


func _kind_card(title: String, body: String, bg: Color, fg: Color, on_pick: Callable) -> Button:
    var b := Button.new()
    b.custom_minimum_size = Vector2(340, 220)
    b.focus_mode = Control.FOCUS_NONE
    b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for st in ["normal", "hover", "pressed", "hover_pressed"]:
        b.add_theme_stylebox_override(st, UI.box(bg.lightened(0.08) if st == "hover" else bg, 20, 18, fg, 4, 6))
    b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
    var bv := UI.vbox(12)
    bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
    bv.alignment = BoxContainer.ALIGNMENT_CENTER
    bv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
    b.add_child(bv)
    var t := UI.title(title, 36, fg)
    t.mouse_filter = Control.MOUSE_FILTER_IGNORE
    bv.add_child(t)
    var l := UI.label(body, 17, fg)
    l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    l.mouse_filter = Control.MOUSE_FILTER_IGNORE
    bv.add_child(l)
    b.pressed.connect(on_pick)
    return b


# ---------------------------------------------------------------- 깜깜 저택 방 만들기
func _build_manor_dialog() -> void:
    _mdialog = ColorRect.new()
    (_mdialog as ColorRect).color = Color(0.05, 0.04, 0.1, 0.7)
    _mdialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _mdialog.visible = false
    add_child(_mdialog)
    var v := UI.centered_panel(_mdialog, 520)
    v.add_child(UI.heading("깜깜 저택 만들기", 30))
    var d := UI.label("6명 이상 모이고 모두 의자에 앉으면, 방장이 종을 울려 시작해요. 봇은 없어요.", 16, UI.MUTED)
    d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    v.add_child(d)
    v.add_child(UI.heading("방 이름", 18, UI.MUTED))
    _m_name = UI.line_edit("방 이름", "", Net.ROOM_NAME_MAX)
    _m_name.text_submitted.connect(func(_t): _on_create_manor())
    v.add_child(_m_name)
    var row := UI.hbox(26)
    v.add_child(row)
    var mv := UI.vbox(6)
    row.add_child(mv)
    mv.add_child(UI.heading("최대 인원", 18, UI.MUTED))
    _m_max = SpinBox.new()
    _m_max.min_value = Net.MANOR_MIN
    _m_max.max_value = Net.MANOR_MAX
    _m_max.value = 10
    _m_max.suffix = "명"
    _m_max.custom_minimum_size = Vector2(150, 52)
    mv.add_child(_m_max)
    _m_private = CheckBox.new()
    _m_private.text = "비공개 (초대 코드로만)"
    _m_private.add_theme_font_size_override("font_size", 18)
    _m_private.size_flags_vertical = Control.SIZE_SHRINK_END
    row.add_child(_m_private)
    var h := UI.hbox(10)
    v.add_child(h)
    var cancel := UI.plain_button("취소")
    cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    cancel.pressed.connect(func(): _mdialog.visible = false)
    h.add_child(cancel)
    var ok := UI.cta_button("만들기")
    ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    ok.pressed.connect(_on_create_manor)
    h.add_child(ok)


func _open_manor_dialog() -> void:
    if not _mdialog:
        _build_manor_dialog()
    _m_name.text = "%s의 저택" % Net.nickname
    _mdialog.visible = true
    if not Fighter.touch_device():
        _m_name.grab_focus()
        _m_name.select_all()


func _on_create_manor() -> void:
    _mdialog.visible = false
    kind = "manor"
    Net.create_manor(_m_name.text, int(_m_max.value), _m_private.button_pressed)


func _build_code_dialog() -> void:
    _cdialog = ColorRect.new()
    (_cdialog as ColorRect).color = Color(0.05, 0.04, 0.1, 0.7)
    _cdialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _cdialog.visible = false
    add_child(_cdialog)
    var v := UI.centered_panel(_cdialog, 420)
    v.add_child(UI.heading("초대 코드", 28))
    _c_code = UI.line_edit("숫자 4자리", "", 6)
    _c_code.text_submitted.connect(func(_t): _on_code())
    v.add_child(_c_code)
    var h := UI.hbox(10)
    v.add_child(h)
    var cancel := UI.plain_button("취소")
    cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    cancel.pressed.connect(func(): _cdialog.visible = false)
    h.add_child(cancel)
    var ok := UI.cta_button("들어가기")
    ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    ok.pressed.connect(_on_code)
    h.add_child(ok)


func _on_code() -> void:
    if _c_code.text.strip_edges() == "":
        return
    _cdialog.visible = false
    Net.join_code(_c_code.text)


func _on_logout() -> void:
    Net.disconnect_from_server()
    app.show_screen("title")
