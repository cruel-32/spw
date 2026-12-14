extends RefCounted
## 결제 전 확인 창 "광고 없이 하기" — 무엇을 사는지와 환불 조건을 결제 전에 보여 준다 (전자상거래법: 청약철회 제한 사실 표시)
##   if await BuyConfirm.ask(host): var r = await Account.purchase.buy()

const UI_PATH := "res://scripts/ui/ui_kit.gd"
const REFUND_URL := "/refund/"


static func ask(host: Control) -> bool:
    if not Account.purchase.native():
        await _app_guide(host)          # PC·웹: 결제는 휴대폰 앱에서
        return false
    var UI = load(UI_PATH)
    var dim := ColorRect.new()
    dim.color = Color(0.05, 0.04, 0.1, 0.7)
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    dim.z_index = 110
    host.add_child(dim)
    var v: VBoxContainer = UI.centered_panel(dim, 460)
    var head: Label = UI.heading("광고 없이 하기", 28)
    head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    v.add_child(head)
    var price: Label = UI.heading("", 30, UI.TEAL)
    price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    price.visible = false
    v.add_child(price)
    var body: Label = UI.label("· 이 계정은 앞으로 광고가 나오지 않아요\n· 토큰 없이 무제한으로 플레이해요\n· 한 번만 사면 모바일·PC·웹 모두 적용돼요", 18)
    v.add_child(body)
    var refund: Label = UI.label("결제 후 온라인 대전을 한 판이라도 시작하면 환불되지 않아요.\n7일 안에 한 판도 안 했다면 전액 환불해 드려요.", 15, UI.DANGER)
    refund.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    refund.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    v.add_child(refund)
    var policy: Button = UI.plain_button("환불 정책 보기")
    policy.add_theme_font_size_override("font_size", 15)
    policy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    policy.pressed.connect(func(): OS.shell_open(Account.site() + REFUND_URL))
    v.add_child(policy)
    var h: HBoxContainer = UI.hbox(10)
    v.add_child(h)
    var no: Button = UI.plain_button("취소")
    no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    h.add_child(no)
    var yes: Button = UI.cta_button("결제하기")
    yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    h.add_child(yes)
    var answer := [0]          # 0 = 아직, 1 = 결제, 2 = 취소
    no.pressed.connect(func(): answer[0] = 2)
    yes.pressed.connect(func(): answer[0] = 1)
    # 웹 결제 가격 (Android 는 Play 결제창이 가격을 보여 줌)
    if not Account.purchase.native():
        var show_price := func() -> void:
            var r: Dictionary = await Account._request(HTTPClient.METHOD_GET, "/api/purchase/info", null, 4.0)
            if r.code == 200 and is_instance_valid(price):
                price.text = "%s원" % _won(int(r.data.get("price_krw", 0)))
                price.visible = true
        show_price.call()
    while answer[0] == 0 and is_instance_valid(dim):
        await host.get_tree().process_frame
    if is_instance_valid(dim):
        dim.queue_free()
    return answer[0] == 1


## PC·모바일 웹: "휴대폰 앱에서 한 번 결제하면 여기서도 무제한" + 앱 받기 (시작 페이지의 설치 버튼)
static func _app_guide(host: Control) -> void:
    var UI = load(UI_PATH)
    var dim := ColorRect.new()
    dim.color = Color(0.05, 0.04, 0.1, 0.7)
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    dim.z_index = 110
    host.add_child(dim)
    var v: VBoxContainer = UI.centered_panel(dim, 440)
    var face := TextureRect.new()
    face.texture = UI.portrait(1)
    face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    face.custom_minimum_size = Vector2(110, 110)
    face.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    v.add_child(face)
    var head: Label = UI.heading("광고 없이 하기는 앱에서!", 26)
    head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    v.add_child(head)
    var body: Label = UI.label("휴대폰 앱에서 한 번만 결제하면\n같은 계정으로 로그인한 PC·웹에서도\n광고 없이 무제한으로 즐길 수 있어요", 18)
    body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    v.add_child(body)
    var h: HBoxContainer = UI.hbox(10)
    v.add_child(h)
    var close: Button = UI.plain_button("닫기")
    close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    h.add_child(close)
    var get_app: Button = UI.cta_button("앱 받기")
    get_app.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    h.add_child(get_app)
    var done := [false]
    close.pressed.connect(func(): done[0] = true)
    get_app.pressed.connect(func(): OS.shell_open(Account.site() + "/about/#download"))
    while not done[0] and is_instance_valid(dim):
        await host.get_tree().process_frame
    if is_instance_valid(dim):
        dim.queue_free()


static func _won(n: int) -> String:
    var s := str(n)
    var out := ""
    while s.length() > 3:
        out = "," + s.substr(s.length() - 3) + out
        s = s.substr(0, s.length() - 3)
    return s + out
