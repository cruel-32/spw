extends Node
## 보상형 광고 (자동 로드 "Ads") — 정식 출시 단계에서만, 광고 제거 계정이 아닐 때만.
## 토큰이 0개일 때 방 만들기·입장·시작을 하려 하면 안내 창(token_gate.gd)에서만 띄운다. 그 밖에는 광고 없음.
## 광고를 끝까지 보면 AdMob 이 관리 서버(/api/ads/ssv)에 서명된 확인을 보내고, 서버가 그 계정에 토큰을 준다.
## (게임이 "봤다"고 알리는 방식이 아니라서 조작할 수 없음. custom_data = 계정 번호)
##
## 광고 SDK: Google AdMob — Godot 플러그인 "AdMob" (Poing Studios, addons/admob, Android 만 켬). PC·웹은 광고 없음
##   PC·웹 내보내기에서는 addons/admob 을 빼므로 이 파일은 플러그인 클래스 이름을 쓰지 않고 load() 로만 부른다.
##   앱 ID 는 project.godot [admob] general/android/app_id. 첫 광고 전에 유럽 등 동의가 필요한 곳이면 UMP 동의 창.

signal reward_done(ok: bool, message: String)

## AdMob 콘솔 > Small Party World(Android) > 광고 단위 "token_reward" (보상형, 서버 측 확인 URL 설정됨)
const REWARDED_UNIT := {
    "android": "ca-app-pub-2386475362105141/9162311083",
    "ios": "",
}
## 디버그 빌드는 구글 테스트 광고 (실제 광고를 개발 중에 누르면 계정이 정지될 수 있음)
const TEST_UNIT := {
    "android": "ca-app-pub-3940256099942544/5224354917",
    "ios": "ca-app-pub-3940256099942544/1712485313",
}
const API := "res://addons/admob/gdscript/src/"
const LOAD_TIMEOUT := 30.0
const CONSENT_TIMEOUT := 10.0
const INIT_TIMEOUT := 20.0
## 불러오기 실패 코드 (Google Mobile Ads LoadAdError.code) → 안내 문구
const LOAD_ERRORS := {
    0: "광고 서버에 문제가 있어요",
    1: "광고 요청이 잘못됐어요",
    2: "인터넷 연결을 확인해 주세요",
    3: "지금 보여 줄 수 있는 광고가 없어요",
}
const CONSENT_REQUIRED := 2         ## ConsentInformation.ConsentStatus.REQUIRED

var _native := false                ## 이 기기에 AdMob 네이티브 플러그인이 있나 (안드로이드 앱)
var _sdk_ready := false
var _busy := false


func _ready() -> void:
    _native = OS.get_name() == "Android" and Engine.has_singleton("PoingGodotAdMob")


func _os_key() -> String:
    return "ios" if OS.get_name() == "iOS" else "android"


func _unit() -> String:
    return String((TEST_UNIT if OS.is_debug_build() else REWARDED_UNIT).get(_os_key(), ""))


## 지금 이 기기에서 보상형 광고를 보여 줄 수 있나
func available() -> bool:
    return _native and _unit() != "" and OS.has_feature("mobile")


func _cls(path: String) -> Script:
    return load(API + path + ".gd")


## flags[i] 가 true 가 될 때까지 (최대 sec 초) 기다림
func _wait(flags: Array, i: int, sec: float) -> void:
    var t0 := Time.get_ticks_msec()
    while not flags[i] and Time.get_ticks_msec() - t0 < sec * 1000.0:
        await get_tree().process_frame


## 첫 광고 전에 한 번: 동의(UMP) 확인 → 필요하면 동의 창 → SDK 초기화
func _prepare() -> void:
    if _sdk_ready:
        return
    var ump = _cls("ump/api/UserMessagingPlatform")
    var params = _cls("ump/core/ConsentRequestParameters").new()
    params.tag_for_under_age_of_consent = false
    var st := [false]
    ump.consent_information.update(params, func(): st[0] = true, func(_e): st[0] = true)
    await _wait(st, 0, CONSENT_TIMEOUT)
    if ump.consent_information.get_is_consent_form_available() and int(ump.consent_information.get_consent_status()) == CONSENT_REQUIRED:
        var form := [null, false]
        ump.load_consent_form(func(f): form[0] = f; form[1] = true, func(_e): form[1] = true)
        await _wait(form, 1, CONSENT_TIMEOUT)
        if form[0] != null:
            var shown := [false]
            form[0].show(func(_e): shown[0] = true)
            await _wait(shown, 0, 600.0)
    # SDK 초기화는 백그라운드에서 끝나므로, 끝났다는 신호를 받은 뒤에 광고를 불러와야 한다
    var init := [false]
    var listener = _cls("api/listeners/OnInitializationCompleteListener").new()
    listener.on_initialization_complete = func(_status): init[0] = true
    _cls("api/MobileAds").initialize(listener)
    await _wait(init, 0, INIT_TIMEOUT)
    _sdk_ready = init[0]
    if not init[0]:
        print("[ads] SDK 초기화가 %d초 안에 끝나지 않음" % int(INIT_TIMEOUT))


## 보상형 광고 하나 불러오기 → [광고 또는 null, 끝남, 오류 문구, 오류 코드(-1 = 시간 초과)]
func _load_ad() -> Array:
    var loaded := [null, false, "", -1]
    var cb = _cls("api/listeners/RewardedAdLoadCallback").new()
    cb.on_ad_loaded = func(ad): loaded[0] = ad; loaded[1] = true
    cb.on_ad_failed_to_load = func(err):
        if err:
            loaded[2] = String(err.message)
            loaded[3] = int(err.code)
        loaded[1] = true
    _cls("api/RewardedAdLoader").new().load(_unit(), _cls("api/core/AdRequest").new(), cb)
    await _wait(loaded, 1, LOAD_TIMEOUT)
    return loaded


## 보상형 광고 보여 주기. 끝나면 reward_done(끝까지 봤나, 안내 문구). 토큰은 서버 확인 후 Account.refresh() 로 반영
func show_rewarded() -> void:
    if not available():
        reward_done.emit.call_deferred(false, "광고는 모바일 앱에서 볼 수 있어요. 받은 토큰은 같은 계정이면 PC·웹에서도 쓸 수 있어요")
        return
    if _busy:
        return
    _busy = true
    await _prepare()
    # 불러오기
    var loaded := await _load_ad()
    if loaded[0] == null and int(loaded[3]) != 3:
        await get_tree().create_timer(1.5).timeout     # 일시적인 실패면 한 번 더
        loaded = await _load_ad()
    var ad = loaded[0]
    if ad == null:
        _busy = false
        var code := int(loaded[3])
        print("[ads] 광고를 불러오지 못함: code=%d %s" % [code, loaded[2]])
        var why: String = LOAD_ERRORS.get(code, "광고를 불러오지 못했어요")
        reward_done.emit(false, "%s. 잠시 뒤 다시 해 주세요 (오류 %s)" % [why, str(code) if code >= 0 else "시간 초과"])
        return
    # 서버 확인(SSV)에 계정 번호를 실어 보냄
    var ssv = _cls("api/core/ServerSideVerificationOptions").new()
    var acc := String(Account.info.get("id", ""))
    ssv.custom_data = acc
    ssv.user_id = acc
    ad.set_server_side_verification_options(ssv)
    # 보여 주기
    var st := [false, false, ""]        # [끝까지 봄, 닫힘, 오류]
    ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func(): st[1] = true
    ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(err): st[2] = String(err.message) if err else ""; st[1] = true
    var earned = _cls("api/listeners/OnUserEarnedRewardListener").new()
    earned.on_user_earned_reward = func(_item): st[0] = true
    ad.show(earned)
    await _wait(st, 1, 900.0)
    ad.destroy()
    _busy = false
    if st[0]:
        reward_done.emit(true, "")
    elif st[2] != "":
        print("[ads] 광고를 보여 주지 못함: ", st[2])
        reward_done.emit(false, "광고를 보여 주지 못했어요. 잠시 뒤 다시 해 주세요")
    else:
        reward_done.emit(false, "광고를 끝까지 봐야 토큰을 받아요")
