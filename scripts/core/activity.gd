extends Node
## 앱 사용 기록 (Account.activity — 자동 로드가 아님: 자동 로드 목록이 바뀌면 PC 앱이 팩 업데이트를 못 받음) — 앱 켬·끔, 혼자 하기 시작·끝·도중에 나감을 관리 서버(/api/activity)로 보낸다.
##   온라인 대전 기록은 게임 서버가 따로 보낸다 (net.gd _track). 관리 페이지 '접속 기록' 탭에서 사람별로 함께 보임.
##   - 기록은 먼저 이 기기에 쌓아 두고(user://activity_queue.json) 모아서 보낸다
##   - 인터넷이 안 되거나 서버가 꺼져 있으면 조용히 두었다가 나중에 다시 보냄 — 사용자에게는 아무것도 알리지 않는다
##   - 기기 ID(Net.device_id) 필수, 로그인했으면 토큰으로 계정이 붙음. 29일 지난 것·500개 넘는 것은 버림
##   - 서버(--server)·헤드리스·에디터 실행(개발·테스트)에서는 꺼짐. 에디터에서 켜려면 환경 변수 SPW_TRACK=1
## 사용: Account.activity.track("solo_start", "gym_lift", {"gname": "헬창 3대 측정하기"})

const FILE := "user://activity_queue.json"
const MAX_QUEUE := 500
const KEEP_SEC := 29 * 86400
const SEND_EVERY := 60.0           ## 쌓인 게 있으면 이 간격으로 보냄
const BATCH := 100

var enabled := false
var _queue: Array = []
var _sending := 0
var _http: HTTPRequest
var _open_t := 0.0                 ## 이번에 앱을 켠(돌아온) 시각 — 끌 때 사용 시간


func _ready() -> void:
    enabled = _should_enable()
    if not enabled:
        return
    _load()
    _http = HTTPRequest.new()
    _http.timeout = 10.0
    add_child(_http)
    _http.request_completed.connect(_on_sent)
    var tm := Timer.new()
    tm.wait_time = SEND_EVERY
    tm.autostart = true
    add_child(tm)
    tm.timeout.connect(flush)
    _app_open(false)
    # 계정 토큰을 읽을 시간을 조금 주고 보냄 (로그인했으면 계정이 붙도록)
    get_tree().create_timer(3.0).timeout.connect(flush)


func _should_enable() -> bool:
    if "--server" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
        return OS.get_environment("SPW_TRACK") == "1"
    if OS.has_feature("editor"):
        return OS.get_environment("SPW_TRACK") == "1"
    return true


static func platform() -> String:
    if OS.has_feature("web"):
        return "web"
    if OS.has_feature("android"):
        return "android"
    if OS.has_feature("ios"):
        return "ios"
    return OS.get_name().to_lower()


## 기록 하나 남기기 (game = 게임 id, detail = 숫자·짧은 글만)
func track(kind: String, game: String = "", detail: Dictionary = {}) -> void:
    if not enabled:
        return
    _queue.append({"t": Time.get_unix_time_from_system(), "kind": kind, "nick": _nick(), "game": game, "detail": detail})
    while _queue.size() > MAX_QUEUE:
        _queue.pop_front()
    _save()


func _nick() -> String:
    if Net.nickname != "":
        return Net.nickname
    var cfg := ConfigFile.new()
    if cfg.load("user://settings.cfg") == OK:
        return String(cfg.get_value("client", "nickname", ""))
    return ""


func _app_open(resume: bool) -> void:
    _open_t = Time.get_unix_time_from_system()
    var d := {"ver": Boot.version(), "platform": platform()}
    if resume:
        d["resume"] = true
    track("app_open", "", d)


func _app_close(why: String) -> void:
    if _open_t <= 0.0:
        return
    var d := {"secs": int(Time.get_unix_time_from_system() - _open_t)}
    if why != "":
        d["why"] = why
    _open_t = 0.0
    track("app_close", "", d)
    flush()


func _notification(what: int) -> void:
    if not enabled:
        return
    match what:
        NOTIFICATION_WM_CLOSE_REQUEST:
            _app_close("")           # 바로 꺼지면 못 보낼 수 있음 → 파일에 남아 다음에 켤 때 보냄
        NOTIFICATION_APPLICATION_PAUSED:
            _app_close("background")
        NOTIFICATION_APPLICATION_RESUMED:
            if _open_t <= 0.0:
                _app_open(true)
                flush()


# ---------------------------------------------------------------- 보내기 (실패해도 조용히)
func flush() -> void:
    if not enabled or _http == null or _queue.is_empty() or _sending > 0:
        return
    if _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
        return
    _drop_old()
    if _queue.is_empty():
        return
    _sending = mini(_queue.size(), BATCH)
    var headers := PackedStringArray(["Content-Type: application/json"])
    if Account.token != "":
        headers.append("Authorization: Bearer " + Account.token)
    var body := JSON.stringify({"device": Net.device_id(), "events": _queue.slice(0, _sending)})
    if _http.request(Updater.site + "/api/activity", headers, HTTPClient.METHOD_POST, body) != OK:
        _sending = 0


func _on_sent(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
    var n := _sending
    _sending = 0
    # 200 = 받음, 400 = 받을 수 없는 기록(다시 보내도 같음) → 둘 다 지움. 그 밖(오프라인·429·서버 오류)은 두었다가 다시
    if result == HTTPRequest.RESULT_SUCCESS and (code == 200 or code == 400):
        _queue = _queue.slice(n)
        _save()
        if _queue.size() > 0:
            flush.call_deferred()


func _drop_old() -> void:
    var cut := Time.get_unix_time_from_system() - KEEP_SEC
    var before := _queue.size()
    _queue = _queue.filter(func(e): return e is Dictionary and float(e.get("t", 0.0)) >= cut)
    if _queue.size() != before:
        _save()


func _load() -> void:
    var f := FileAccess.open(FILE, FileAccess.READ)
    if f == null:
        return
    var v = JSON.parse_string(f.get_as_text())
    if v is Array:
        _queue = v.filter(func(e): return e is Dictionary)
    _drop_old()


func _save() -> void:
    var f := FileAccess.open(FILE, FileAccess.WRITE)
    if f:
        f.store_string(JSON.stringify(_queue))


## 테스트용: 쌓인 기록
func queued() -> Array:
    return _queue
