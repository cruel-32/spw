extends RefCounted
## 토큰 확인 — 방 만들기·방 입장·게임 시작 직전에 부른다: `if not await TokenGate.ensure(): return`
##   토큰은 계정별 잔고 (모바일·PC·웹 공통). 게임을 시작하면 방 안 사람마다 1개씩 관리 서버가 차감한다.
##   0개면 안내 창: 모바일 앱은 "광고 보고 토큰 1개 받기"(AdMob 보상형 광고, 이때만 광고가 나온다),
##   PC·웹은 받는 방법 안내 (PC·웹은 토큰을 쓰기만 한다).
##   로그인 안 함·베타·광고 제거 계정·서버 응답 없음 → 그냥 진행 (최종 판단은 게임 시작 때 서버가 한다)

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
    var v: VBoxContainer = UI.centered_panel(dim, 460)
    v.add_child(UI.heading("토큰이 부족해요", 28))
    var body: Label = UI.label("", 17)
    body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    v.add_child(body)
    var status: Label = UI.label("", 15, UI.MUTED)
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
        body.text = "게임을 시작하면 토큰 1개를 써요.\n광고를 보고 토큰 %d개를 받을까요?" % int(p.get("ad_reward", 1))
        watch = UI.cta_button("광고 보기")
        watch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        h.add_child(watch)
    else:
        body.text = _how_to_get_text(p)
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
    close.pressed.connect(func(): done[0] = true)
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


static func _how_to_get_text(p: Dictionary) -> String:
    var lines := ["게임을 시작하면 토큰 1개를 써요. 토큰은 계정에 저장돼서 모바일·PC·웹이 함께 써요.", "", "토큰 받는 방법"]
    if OS.has_feature("mobile"):
        if not bool(p.get("ads_enabled", false)):
            lines.append("· 오늘은 광고로 받을 수 있는 토큰을 모두 받았어요")
        else:
            lines.append("· 광고를 준비하고 있어요. 잠시 뒤 다시 해 주세요")
    else:
        lines.append("· 모바일 앱에서 광고를 보면 1개씩 받아요")
    lines.append("· 광고 제거를 사면 토큰 없이 플레이해요 (준비 중)")
    lines.append("· Steam에서 게임을 사면 토큰 없이 플레이해요 (준비 중)")
    lines.append("· 토큰이 0개면 다음 날 %d개를 보너스로 받아요" % int(p.get("daily_free", 1)))
    return "\n".join(lines)
