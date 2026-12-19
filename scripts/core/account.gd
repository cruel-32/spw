extends Node
## 계정 (자동 로드 "Account") — 온라인 대전은 구글·Apple 로그인이 필요하다. 혼자 연습은 로그인 없이.
##   Account.is_logged_in()            로그인했나 (이 기기에 토큰이 있나)
##   Account.start_login("google")     로그인 → changed / login_failed. Android 기본 경로는 브라우저 맞춤 탭,
##                                     PC·웹은 브라우저로 로그인 화면을 열고 끝날 때까지 기다린다
##   Account.refresh()                 계정·토큰 다시 읽기 → changed
##   Account.logout() / delete_account()
## Android는 브라우저 인증 중에만 일회용 요청 ID도 저장한다. 이메일·이름은 받지 않는다.
## 정책(토큰, 광고 보상, 베타 여부)은 관리 서버가 정하고 info.plays 로 알려 준다.

signal changed                      ## 로그인·로그아웃·토큰 정보가 바뀜
signal providers_loaded(list: Array)
signal login_failed(message: String)
signal login_waiting(provider: String)

const FILE := "user://account.cfg"
const POLL_SEC := 1.5
const POLL_MAX_SEC := 600.0

var token := ""
var info: Dictionary = {}           ## {id, provider, provider_name, ad_free, plays:{phase, unlimited, tokens, left, ads_enabled, ...}}
var providers: Array = []           ## [{id, name}] 켜진 로그인
var _login_id := ""
var _poll_started := 0.0
var _use_browser := false
var _opening_browser := false
var _retry_sheet := false
var _native_busy := false          ## Android 앱 안 로그인 창이 떠 있는 중


## 앱 사용 기록 (scripts/core/activity.gd). 자동 로드로 두지 않고 여기 붙인다:
##   자동 로드 목록이 바뀌면 PC 앱이 업데이트 팩 대신 전체 zip("새 버전 받기")을 받아야 해서 (Boot.settings_sig)
var activity: Node = null
## 결제 "광고 없이 하기" (scripts/core/purchase.gd). 같은 이유로 자식으로 붙인다
var purchase: Node = null


func _ready() -> void:
    activity = preload("res://scripts/core/activity.gd").new()
    activity.name = "Activity"
    add_child(activity)
    purchase = preload("res://scripts/core/purchase.gd").new()
    purchase.name = "Purchase"
    add_child(purchase)
    if _is_server():
        return
    var cfg := ConfigFile.new()
    if cfg.load(FILE) == OK:
        token = String(cfg.get_value("account", "token", ""))
    load_providers()
    if token != "":
        refresh()
    elif OS.get_name() == "Android":
        _resume_pending(cfg)


func _save_pending(id: String) -> void:
    if OS.get_name() != "Android":
        return
    var cfg := ConfigFile.new()
    cfg.load(FILE)
    if id.is_empty():
        if cfg.has_section("pending"):
            cfg.erase_section("pending")
    else:
        cfg.set_value("pending", "id", id)
        cfg.set_value("pending", "started", Time.get_unix_time_from_system())
    cfg.save(FILE)


func _resume_pending(cfg: ConfigFile) -> void:
    var id := String(cfg.get_value("pending", "id", ""))
    if id.is_empty():
        return
    var age := Time.get_unix_time_from_system() - float(cfg.get_value("pending", "started", 0))
    if age < 0 or age >= POLL_MAX_SEC:
        _save_pending("")
        return
    _login_id = id
    _poll_started = Time.get_ticks_msec() / 1000.0 - age
    _kick = true
    _poll(id)


func _is_server() -> bool:
    return "--server" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless" and OS.get_environment("SPW_ACCOUNT_TEST") == ""


func site() -> String:
    return Updater.site


func is_logged_in() -> bool:
    return token != ""


var _kick := false


func is_waiting() -> bool:
    return _login_id != ""


## 쓸 수 있는 토큰 (-1 = 무제한, 정보 없음도 -1)
func plays_left() -> int:
    var p: Dictionary = info.get("plays", {})
    if p.is_empty() or bool(p.get("unlimited", true)):
        return -1
    return int(p.get("left", -1))


func plays_text() -> String:
    var p: Dictionary = info.get("plays", {})
    if p.is_empty():
        return ""
    if String(p.get("phase", "")) != "live":
        return "베타 기간 · 토큰 무제한"
    if bool(info.get("ad_free", false)):
        return "구매함 · 토큰 무제한"
    return "토큰 %d개" % int(p.get("tokens", p.get("left", 0)))


# ---------------------------------------------------------------- 요청
## HTTP 요청 하나 → {code, data} (실패하면 code = 0)
func _request(method: int, path: String, body: Variant = null, timeout := 10.0) -> Dictionary:
    var http := HTTPRequest.new()
    http.timeout = timeout
    add_child(http)
    var headers := PackedStringArray(["Content-Type: application/json"])
    if token != "":
        headers.append("Authorization: Bearer " + token)
    var err := http.request(site() + path, headers, method, "" if body == null else JSON.stringify(body))
    if err != OK:
        http.queue_free()
        return {"code": 0, "data": {}}
    var res: Array = await http.request_completed
    http.queue_free()
    var data = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8()) if res[0] == HTTPRequest.RESULT_SUCCESS else null
    return {"code": int(res[1]) if res[0] == HTTPRequest.RESULT_SUCCESS else 0, "data": data if data is Dictionary else {}}


func load_providers() -> void:
    var r := await _request(HTTPClient.METHOD_GET, "/api/auth/providers")
    providers = r.data.get("providers", []) if r.code == 200 else []
    providers_loaded.emit(providers)


func refresh(timeout := 10.0) -> void:
    if token == "":
        return
    var r := await _request(HTTPClient.METHOD_GET, "/api/account", null, timeout)
    if r.code == 200:
        info = r.data.get("account", {})
        changed.emit()
    elif r.code == 401:
        _set_token("")          # 만료·삭제된 로그인


# ---------------------------------------------------------------- 로그인
func native_pending() -> bool:
    return _native_busy


func switch_to_browser() -> void:
    if _native_busy:
        _use_browser = true


func _open_login_url(url: String) -> Error:
    var plugin := _native_signin()
    if plugin != null and _plugin_method(plugin, "openLoginTab") and plugin.call("openLoginTab", url):
        return OK
    return _external_login_url(url)


func _external_login_url(url: String) -> Error:
    return OS.shell_open(url)


enum LoginRoute { CUSTOM_TAB, EXTERNAL, NATIVE }


func start_login(provider: String, route := LoginRoute.CUSTOM_TAB) -> void:
    if _opening_browser or is_waiting() or is_logged_in() or _native_busy:
        return
    if route == LoginRoute.NATIVE and provider == "google" and (OS.get_name() == "Android" or _native_signin() != null):
        _use_browser = false
        _native_busy = true
        login_diagnostic = ""
        login_waiting.emit(provider)
        var res: String = await _native_login(provider)
        _native_busy = false
        if res == "done":
            return
        if not _use_browser:
            login_failed.emit(res)
            return
    _retry_sheet = false
    if route != LoginRoute.NATIVE:
        _use_browser = false
    login_diagnostic = ""
    _opening_browser = true
    var r := await _request(HTTPClient.METHOD_POST, "/api/auth/start", {"provider": provider})
    _opening_browser = false
    if r.code != 200 or not r.data.has("id") or not r.data.has("url"):
        _browser_failure("start HTTP %d" % r.code, String(r.data.get("error", "로그인 서버에 연결할 수 없어요")))
        return
    _login_id = String(r.data.id)
    _poll_started = Time.get_ticks_msec() / 1000.0
    # 브라우저를 여는 순간 앱이 백그라운드로 전환되므로 먼저 기록한다.
    _save_pending(_login_id)
    var url := String(r.data.url)
    var result := _external_login_url(url) if route == LoginRoute.EXTERNAL or _use_browser else _open_login_url(url)
    if result != OK:
        _save_pending("")
        _login_id = ""
        _browser_failure("open", "브라우저를 열 수 없어요. 기본 브라우저를 확인해 주세요.")
        return
    login_waiting.emit(provider)
    _poll(_login_id)


## Android 앱 안 로그인 플러그인 (addons/SpwSignIn, 소스 tools/android_signin). 없으면 null
func _native_signin() -> Object:
    if OS.get_name() != "Android" or not Engine.has_singleton("SpwSignIn"):
        return null
    return Engine.get_singleton("SpwSignIn")


var login_diagnostic := ""


# Android JNISingleton registers @UsedByGodot methods separately from Object methods.
func _plugin_method(plugin: Object, method: String) -> bool:
    if plugin.has_method("has_java_method"):
        return bool(plugin.call("has_java_method", method))
    return plugin.has_method(method)


func _native_failure(stage: String, message: String) -> String:
    login_diagnostic = "%s UTC | SPW %s | %s" % [Time.get_datetime_string_from_system(true), Boot.version(), stage]
    var plugin := _native_signin()
    if plugin != null and _plugin_method(plugin, "signingSha1"):
        var sha: String = plugin.call("signingSha1")
        if sha.length() == 59 and sha.replace(":", "").length() == 40 and sha.replace(":", "").is_valid_hex_number():
            login_diagnostic += "\nSHA-1 " + sha
    print("[GoogleLogin] ", login_diagnostic)
    return message


func _native_login(provider: String) -> String:
    var plugin := _native_signin()
    if plugin == null:
        return _native_failure("plugin missing", "앱 로그인 기능을 불러오지 못했어요.")
    if not _plugin_method(plugin, "signIn"):
        return _native_failure("plugin signIn", "Google 로그인 기능을 찾지 못했어요.")
    if not plugin.has_signal("sign_in_done") or not plugin.has_signal("sign_in_failed"):
        return _native_failure("plugin signals", "로그인 결과를 받을 수 없어요.")
    var st := await _request(HTTPClient.METHOD_POST, "/api/auth/native/start", {"provider": provider})
    if _use_browser:
        return "fallback"
    if st.code != 200 or not st.data.has_all(["client_id", "id", "nonce"]) or String(st.data.client_id).is_empty():
        return _native_failure("start HTTP %d" % st.code, "로그인 요청을 시작하지 못했어요.")
    var out := {"done": false, "id_token": "", "code": "", "msg": ""}
    var on_done := func(id_token: String):
        out.id_token = id_token
        out.done = true
    var on_fail := func(code: String, msg: String):
        out.code = code
        out.msg = msg
        out.done = true
    plugin.connect("sign_in_done", on_done)
    plugin.connect("sign_in_failed", on_fail)
    # Only a new user gesture can reopen the chooser after cancellation.
    var method := "signInSheet" if _retry_sheet and _plugin_method(plugin, "signInSheet") else "signIn"
    _retry_sheet = false
    plugin.call(method, String(st.data.client_id), String(st.data.nonce))
    var waited := 0.0
    while not out.done and not _use_browser and waited < 45.0:
        await get_tree().create_timer(0.1).timeout
        waited += 0.1
    plugin.disconnect("sign_in_done", on_done)
    plugin.disconnect("sign_in_failed", on_fail)
    if _use_browser:
        return "fallback"
    if out.id_token == "":
        var code: String = out.code if out.code in ["cancel", "no_account", "provider", "interrupted", "credential", "unexpected_type", "not_ready"] else "error"
        if not out.done:
            code = "timeout"
        var parts := String(out.msg).split("/")
        if parts.size() in [2, 3] and parts[0] in ["button", "sheet", "parse"]:
            var valid := true
            for i in range(1, parts.size()):
                var number := parts[i]
                if number == "-" and parts.size() == 2:
                    continue
                if number.is_empty() or number.length() > 5 or not number.is_valid_int() or number.left(1) in ["+", "-"]:
                    valid = false
            if valid:
                _retry_sheet = parts[0] == "button" and parts[1] == "16"
                code += " " + String(out.msg)
        var message := "계정 확인이 끝나지 않았어요. Google 웹 로그인으로 계속할 수 있어요."
        if code.ends_with("/10") or code.ends_with("/28444"):
            message = "Google 앱 인증 설정을 확인해 주세요. 웹 로그인도 가능해요."
        return _native_failure("Google " + code, message)
    var r := await _request(HTTPClient.METHOD_POST, "/api/auth/native/finish", {"id": String(st.data.id), "id_token": out.id_token})
    if r.code != 200 or String(r.data.get("token", "")) == "":
        return _native_failure("finish HTTP %d" % r.code, "서버에서 Google 로그인을 확인하지 못했어요.")
    info = r.data.get("account", {}) if r.data.get("account") is Dictionary else {}
    _set_token(String(r.data.token))
    return "done"


func cancel_login() -> void:
    _save_pending("")
    _login_id = ""
    changed.emit()


## 로그인 결과를 지금 바로 확인 (브라우저에서 돌아왔을 때 등 — 다음 확인 시각까지 기다리지 않게)
func poll_now() -> void:
    _kick = true


func _notification(what: int) -> void:
    if what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
        if is_waiting():
            poll_now()


func _browser_failure(stage: String, message: String) -> void:
    login_diagnostic = "%s UTC | SPW %s | Browser %s" % [Time.get_datetime_string_from_system(true), Boot.version(), stage]
    print("[GoogleLogin] ", login_diagnostic)
    login_failed.emit(message)


func _poll(id: String) -> void:
    var last_poll := "not started"
    while _login_id == id:
        # POLL_SEC 마다 확인. 앱으로 돌아오면(poll_now) 바로
        var waited := 0.0
        while waited < POLL_SEC and not _kick and _login_id == id:
            await get_tree().create_timer(0.1).timeout
            waited += 0.1
        _kick = false
        if _login_id != id:
            return
        if Time.get_ticks_msec() / 1000.0 - _poll_started > POLL_MAX_SEC:
            _login_id = ""
            _save_pending("")
            _browser_failure("timeout " + last_poll, "로그인 시간이 지났어요. 다시 시도해 주세요")
            return
        var r := await _request(HTTPClient.METHOD_GET, "/api/auth/poll?id=" + id.uri_encode())
        last_poll = "poll HTTP %d" % r.code
        if _login_id != id or r.code != 200:
            continue
        match String(r.data.get("status", "")):
            "done":
                _login_id = ""
                if String(r.data.get("token", "")).is_empty():
                    _save_pending("")
                    _browser_failure("missing token", "로그인 정보를 받지 못했어요. 다시 시도해 주세요.")
                    return
                info = r.data.get("account", {}) if r.data.get("account") is Dictionary else {}
                _set_token(String(r.data.get("token", "")))
                return
            "error":
                _login_id = ""
                _save_pending("")
                _browser_failure("callback", String(r.data.get("error", "로그인하지 못했어요")))
                return
            "expired":
                _login_id = ""
                _save_pending("")
                _browser_failure("expired", "로그인 시간이 지났어요. 다시 시도해 주세요")
                return


func logout() -> void:
    if token != "":
        _request(HTTPClient.METHOD_POST, "/api/auth/logout", {})
    _set_token("")


## 계정 삭제 (토큰·로그인 정보 삭제). 성공하면 true
func delete_account() -> bool:
    var r := await _request(HTTPClient.METHOD_DELETE, "/api/account")
    if r.code == 200 or r.code == 401:
        _set_token("")
        return true
    return false


func _set_token(t: String) -> void:
    login_diagnostic = ""
    token = t
    if t == "":
        info = {}
    var cfg := ConfigFile.new()
    cfg.load(FILE)
    if cfg.has_section("pending"):
        cfg.erase_section("pending")
    cfg.set_value("account", "token", t)
    cfg.save(FILE)
    changed.emit()
