extends Node
## 결제 "광고 없이 하기" — Account 의 자식 "Purchase" (자동 로드를 늘리지 않으려고. account.gd 참고)
##   한 번 사면 그 계정은 토큰 무제한·광고 없음 (관리 서버 accounts.ad_free = 1). 모바일·PC·웹 모두 적용.
##   Android 앱: Google Play 결제 (Play 정책상 앱 안 디지털 상품은 Play 결제만) → 구매 토큰을 서버가 확인
##   PC·웹:      서버가 만든 토스페이먼츠 결제 페이지를 브라우저로 열고, 결제가 끝날 때까지 계정을 다시 읽음
##   var r: Dictionary = await Account.purchase.buy()    # {ok, message}
##   await Account.purchase.restore()                     # Android: 이미 산 구매를 서버에 다시 알림 (재설치·새 기기)

const PRODUCT_ID := "remove_ads"
const BILLING_PATH := "res://addons/GodotGooglePlayBilling/BillingClient.gd"
const WEB_WAIT_SEC := 600.0         ## 웹 결제: 결제 페이지를 연 뒤 이만큼 기다림
const OK_CODE := 0                  ## BillingClient.BillingResponseCode.OK
const USER_CANCELED := 1
const ITEM_ALREADY_OWNED := 7
const PURCHASED := 1                ## BillingClient.PurchaseState.PURCHASED
const PENDING := 2

var cancel_requested := false       ## 웹 결제를 기다리다 창을 닫으면 true
var _billing: Node                  ## BillingClient (Android 에서만 만듦 — PC·웹엔 플러그인이 없음)
var _events := {}                   ## 신호 이름 → 마지막으로 받은 값 (기다리는 쪽이 꺼내 씀)
var _buying := false


## Play 결제를 쓸 수 있는 Android 앱인가
func native() -> bool:
    return OS.get_name() == "Android" and Engine.has_singleton("GodotGooglePlayBilling")


## 이 기기에서 살 수 있나 (Android = Play 결제, 그 밖 = 서버에 웹 결제가 켜져 있을 때)
func available() -> bool:
    if native():
        return true
    var r: Dictionary = await get_parent()._request(HTTPClient.METHOD_GET, "/api/purchase/info", null, 4.0)
    return r.code == 200 and bool(r.data.get("web", false))


func buy() -> Dictionary:
    if not get_parent().is_logged_in():
        return {"ok": false, "message": "로그인한 뒤에 살 수 있어요"}
    cancel_requested = false
    _buying = true
    var r: Dictionary
    if native():
        r = await _buy_play()
    else:
        r = await _buy_web()
    _buying = false
    return r


# ---------------------------------------------------------------- Android: Google Play
func _wait(sig: String, timeout: float) -> Variant:
    var t0 := Time.get_ticks_msec()
    while not _events.has(sig):
        if (Time.get_ticks_msec() - t0) / 1000.0 > timeout:
            return null
        await get_tree().process_frame
    var v = _events[sig]
    _events.erase(sig)
    return v


func _connect_billing() -> bool:
    if _billing == null:
        _billing = load(BILLING_PATH).new()
        _billing.name = "Billing"
        add_child(_billing)
        _billing.connected.connect(func(): _events["connected"] = true)
        _billing.connect_error.connect(func(code, msg): _events["connected"] = false)
        _billing.query_product_details_response.connect(func(r): _events["details"] = r)
        _billing.query_purchases_response.connect(func(r): _events["owned"] = r)
        _billing.on_purchase_updated.connect(_on_purchase_updated)
    if _billing.is_ready():
        return true
    _events.erase("connected")
    _billing.start_connection()
    return (await _wait("connected", 10.0)) == true


func _on_purchase_updated(r: Dictionary) -> void:
    _events["updated"] = r
    if not _buying:         # 결제 중이 아닐 때 온 소식 (나중에 끝난 '대기 중' 결제 등) → 바로 서버에 알림
        _send_purchases(r.get("purchases", []))


## 산 것 중 이 상품을 서버에 알리고 계정을 다시 읽음 → 하나라도 확인되면 true
func _send_purchases(list: Array) -> bool:
    var ok := false
    for p in list:
        if not (p is Dictionary) or int(p.get("purchase_state", 0)) != PURCHASED:
            continue
        if not PRODUCT_ID in Array(p.get("product_ids", [])):
            continue
        var r: Dictionary = await get_parent()._request(HTTPClient.METHOD_POST, "/api/purchase/google",
                {"product_id": PRODUCT_ID, "purchase_token": String(p.get("purchase_token", ""))}, 15.0)
        ok = ok or r.code == 200
    if ok:
        await get_parent().refresh()
    return ok


func _buy_play() -> Dictionary:
    if not await _connect_billing():
        return {"ok": false, "message": "Google Play 결제에 연결하지 못했어요"}
    _billing.query_product_details(PackedStringArray([PRODUCT_ID]), 0)
    var d = await _wait("details", 10.0)
    if not (d is Dictionary) or int(d.get("response_code", -1)) != OK_CODE or (d.get("product_details", []) as Array).is_empty():
        return {"ok": false, "message": "상품을 준비하고 있어요. 잠시 뒤 다시 해 주세요"}
    _events.erase("updated")
    var launch: Dictionary = _billing.purchase(PRODUCT_ID)
    var code := int(launch.get("response_code", -1))
    if code == ITEM_ALREADY_OWNED:
        return await _restore_result()
    if code != OK_CODE:
        return {"ok": false, "message": "결제창을 열지 못했어요 (오류 %d)" % code}
    var u = await _wait("updated", 900.0)
    if not (u is Dictionary):
        return {"ok": false, "message": "결제 결과를 받지 못했어요"}
    code = int(u.get("response_code", -1))
    if code == USER_CANCELED:
        return {"ok": false, "message": "결제를 취소했어요"}
    if code == ITEM_ALREADY_OWNED:
        return await _restore_result()
    if code != OK_CODE:
        return {"ok": false, "message": "결제하지 못했어요 (오류 %d)" % code}
    var list: Array = u.get("purchases", [])
    for p in list:
        if p is Dictionary and int(p.get("purchase_state", 0)) == PENDING:
            return {"ok": false, "message": "결제가 끝나면 바로 적용돼요"}
    if await _send_purchases(list):
        return {"ok": true, "message": "고마워요! 이제 광고 없이 즐겨요"}
    return {"ok": false, "message": "결제는 됐지만 확인하지 못했어요. 잠시 뒤 앱을 다시 켜 주세요"}


## 이미 산 구매를 서버에 다시 알림 (Android). 확인되면 true
func restore() -> bool:
    if not native() or not get_parent().is_logged_in():
        return false
    if not await _connect_billing():
        return false
    _billing.query_purchases(0)
    var r = await _wait("owned", 10.0)
    if not (r is Dictionary) or int(r.get("response_code", -1)) != OK_CODE:
        return false
    return await _send_purchases(r.get("purchases", []))


func _restore_result() -> Dictionary:
    if await restore():
        return {"ok": true, "message": "이미 산 구매를 찾았어요. 광고 없이 즐겨요"}
    return {"ok": false, "message": "이미 산 구매를 확인하지 못했어요. 문의해 주세요"}


# ---------------------------------------------------------------- PC·웹: 토스페이먼츠 결제 페이지
func _buy_web() -> Dictionary:
    var acc: Node = get_parent()
    var r: Dictionary = await acc._request(HTTPClient.METHOD_POST, "/api/purchase/web/start", {}, 10.0)
    if r.code == 409:
        await acc.refresh()
        return {"ok": true, "message": "이미 구매한 계정이에요"}
    if r.code != 200:
        return {"ok": false, "message": String(r.data.get("error", "결제 서버에 연결할 수 없어요"))}
    OS.shell_open(String(r.data.url))
    var t0 := Time.get_ticks_msec()
    while (Time.get_ticks_msec() - t0) / 1000.0 < WEB_WAIT_SEC:
        await get_tree().create_timer(3.0).timeout
        if cancel_requested:
            return {"ok": false, "message": ""}
        await acc.refresh(5.0)
        if bool(acc.info.get("ad_free", false)):
            return {"ok": true, "message": "고마워요! 이제 광고 없이 즐겨요"}
    return {"ok": false, "message": "결제를 마치지 않았어요"}
