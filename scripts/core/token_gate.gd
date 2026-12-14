extends RefCounted
## 토큰 확인 — 방 만들기·방 입장·게임 시작 직전에 부른다: `if not await TokenGate.ensure(): return`
##   토큰은 계정별 잔고 (모바일·PC·웹 공통). 게임을 시작하면 방 안 사람마다 1개씩 관리 서버가 차감한다.
##   0개면 안내 창: 모바일 앱은 "광고 보고 토큰 1개 받기"(AdMob 보상형 광고, 이때만 광고가 나온다)와
##   "광고 없이 하기"(한 번 결제 → 구매함, scripts/core/purchase.gd),
##   PC·웹은 받는 방법 안내 (PC·웹은 토큰을 쓰기만 한다).
##   로그인 안 함·베타·구매함 계정·서버 응답 없음 → 그냥 진행 (최종 판단은 게임 시작 때 서버가 한다)

const UI_PATH := "res://scripts/ui/ui_kit.gd"      ## 안내 창을 띄울 때만 불러온다 (전용 서버는 UI 를 안 읽게)

const REFRESH_TIMEOUT := 4.0
const REWARD_WAIT := 12.0           ## 광고를 다 본 뒤 서버가 AdMob 확인(SSV)을 받을 때까지 기다리는 최대 시간


## 진행해도 되나. 토큰이 없으면 안내 창을 띄우고, 광고로 토큰을 받으면 true
static func ensure() -> bool:
    if not Account.is_logged_in():
        return true
    await Account.refresh(REFRESH_TIMEOUT)
    if Account.plays_left() != 0:
        return true
    if Account.purchase.native() and await Account.purchase.restore():     # 앱을 다시 깔았어도 산 구매는 살림
        return true
    var tree := Engine.get_main_loop() as SceneTree
    if tree == null or not (tree.current_scene is Control):
        return false
    return await _ask(tree.current_scene as Control)


## 안내 창 → 광고를 다 봐서 토큰이 생기면 true, 닫으면 false
static func _ask(host: Control) -> bool:
    var UI = load(UI_PATH)
    var p: Dictionary = Account.info.get("plays", {})
    var can_ad: bool = Ads.available() and bool(p.get("ads_enabled", false))
    var dim := ColorRect.new()
    dim.color = Color(0.05, 0.04, 0.1, 0.7)
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    dim.z_index = 100
    host.add_child(dim)
    var v: VBoxContainer = UI.centered_panel(dim, 440)
    v.alignment = BoxContainer.ALIGNMENT_CENTER
    # 캐릭터가 두 손 모아 부탁하는 느낌: 아이 얼굴 + 귀여운 한마디 + 작은 안내 한 줄
    var face := TextureRect.new()
    face.texture = UI.portrait(4)
    face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    face.custom_minimum_size = Vector2(130, 130)
    face.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    v.add_child(face)
    var head: Label = UI.heading("토큰이 다 떨어졌어요", 26)
    head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    v.add_child(head)
    var body: Label = UI.heading("", 22, UI.INK)
    body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    v.add_child(body)
    var note: Label = UI.label("토큰은 하루에 %d개씩 충전돼요" % int(p.get("daily_free", 1)), 15, UI.MUTED)
    note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    v.add_child(note)
    var status: Label = UI.label("", 15, UI.MUTED)
    status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    status.visible = false
    v.add_child(status)
    var h: HBoxContainer = UI.hbox(10)
    v.add_child(h)
    var close: Button = UI.plain_button("닫기")
    close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    h.add_child(close)
    var watch: Button = null
    if can_ad:
        body.text = "광고 한 편만 봐 주세요…\n제발요!"
        watch = UI.cta_button("광고 보기")
        watch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        h.add_child(watch)
    elif OS.has_feature("mobile"):
        body.text = "오늘 볼 수 있는 광고를 다 봤어요\n내일 또 만나요!" if not bool(p.get("ads_enabled", false)) else "광고를 준비하고 있어요\n잠시 뒤 다시 눌러 주세요!"
        close.text = "확인"
    else:
        body.text = "휴대폰 앱에서 광고 한 편만\n봐 주세요… 제발요!"
        close.text = "확인"

    var result := [false]
    var done := [false]
    var muted: Color = UI.MUTED
    var danger: Color = UI.DANGER
    ## 진행 안내는 회색, 오류는 눈에 띄게 빨간색·조금 크게
    var say := func(text: String, is_error: bool) -> void:
        status.visible = true
        status.text = text
        status.add_theme_color_override("font_color", danger if is_error else muted)
        status.add_theme_font_size_override("font_size", 17 if is_error else 15)
    # 광고 없이 하기 (한 번 결제하면 이 계정은 앞으로 광고·토큰 걱정 없음)
    var buy: Button = UI.secondary_button("광고 없이 하기")
    buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    buy.visible = false
    v.add_child(buy)
    var buy_note: Label = UI.label("한 번만 결제하면 앞으로 광고 없이 무제한 · 한 판이라도 하면 환불 불가" if Account.purchase.native() else "휴대폰 앱에서 한 번 결제하면 여기서도 무제한", 14, UI.MUTED)
    buy_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    buy_note.visible = false
    v.add_child(buy_note)
    var show_buy := func() -> void:      # 이 기기에서 살 수 있을 때만 (웹 결제가 꺼진 PC·웹은 숨김)
        var can: bool = await Account.purchase.available()
        if is_instance_valid(buy) and not bool(Account.info.get("ad_free", false)):
            buy.visible = can
            buy_note.visible = can
    show_buy.call()
    close.pressed.connect(func():
        Account.purchase.cancel_requested = true
        done[0] = true)
    buy.pressed.connect(func():
        if not await load("res://scripts/ui/buy_confirm.gd").ask(host):     # 무엇을 사는지·환불 조건 먼저
            return
        buy.disabled = true
        if watch:
            watch.disabled = true
        say.call("결제 창을 여는 중이에요…" if Account.purchase.native() else "결제 페이지를 열었어요. 결제를 마치면 바로 적용돼요", false)
        var r: Dictionary = await Account.purchase.buy()
        if not is_instance_valid(dim):
            return
        if bool(r.get("ok", false)):
            say.call(String(r.get("message", "")), false)
            result[0] = true
            await host.get_tree().create_timer(1.2).timeout
            done[0] = true
            return
        if String(r.get("message", "")) != "":
            say.call(String(r.message), true)
        buy.disabled = false
        if watch:
            watch.disabled = false)
    if watch:
        watch.pressed.connect(func():
            watch.disabled = true
            close.disabled = true
            say.call("광고를 불러오는 중이에요…", false)
            Ads.show_rewarded()
            var r: Array = await Ads.reward_done
            if not r[0]:
                say.call(String(r[1]) if String(r[1]) != "" else "광고를 끝까지 봐야 토큰을 받아요", true)
                watch.disabled = false
                close.disabled = false
                return
            say.call("토큰을 받는 중이에요…", false)
            var t0 := Time.get_ticks_msec()
            while Time.get_ticks_msec() - t0 < REWARD_WAIT * 1000.0:
                await host.get_tree().create_timer(1.5).timeout
                if not is_instance_valid(host):
                    break
                await Account.refresh(REFRESH_TIMEOUT)
                if Account.plays_left() != 0:
                    result[0] = true
                    break
            if not result[0]:
                say.call("토큰이 아직 도착하지 않았어요. 잠시 뒤 다시 해 주세요", true)
                close.disabled = false
                return
            done[0] = true)
    while not done[0] and is_instance_valid(dim):
        await host.get_tree().process_frame
    if is_instance_valid(dim):
        dim.queue_free()
    return result[0]
