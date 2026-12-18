extends RefCounted
## 옵션 (모든 게임 공통): 시점 감도·상하 반전·화면 흔들림·소리 크기·키 설정.
##   user://settings.cfg 의 [options] 에 저장 → 다음에 켜도 그대로. 옵션 창은 scripts/ui/options_popup.gd
##   자동 로드가 아니라 정적 함수 모음 (자동 로드를 늘리면 PC 업데이트 팩으로 못 바꿔 전체 설치가 필요하므로).
##   쓰는 곳에서 const Settings := preload("res://scripts/core/settings.gd"). 처음 쓸 때 저절로 읽고 반영
##   키 설정은 동작마다 주 키 하나를 바꿀 수 있다 (방향키·좌클릭·북의 Space/Enter 같은 보조 키는 고정, 주 키와 겹치면 빠짐)

const FILE := "user://settings.cfg"
const MOUSE_BASE := 0.0025         ## 마우스 1픽셀당 회전 (감도 1.0 일 때)
const TOUCH_BASE := 0.0045         ## 터치 1픽셀당 회전 (감도 1.0 일 때)
const SENS_MIN := 0.2
const SENS_MAX := 3.0

const DEFAULTS := {
	"mouse_sens": 1.0,
	"touch_sens": 1.0,
	"invert_y": false,
	"shake": true,
	"volume": 0.8,
	"quality": 0,                  # 그래픽 품질: 0 자동, 1 낮음, 2 보통, 3 높음
	"drum_sync_ms": 0.0,          # 양수면 노트와 판정을 늦춘다
	"drum_diff": 1,                # 뒷북의 달인 난이도: 0 쉬움, 1 보통, 2 어려움, 3 변주
}
const QUALITY_NAMES := ["자동", "낮음", "보통", "높음"]

## [동작, 이름, 기본 키, 무리] — 무리가 같은 동작끼리만 키가 겹치지 않게 맞바꿈 (게임 조작 / 뒷북의 달인)
const ACTIONS := [
	[&"move_forward", "앞으로", KEY_W, 0],
	[&"move_back", "뒤로", KEY_S, 0],
	[&"move_left", "왼쪽", KEY_A, 0],
	[&"move_right", "오른쪽", KEY_D, 0],
	[&"jump", "점프", KEY_SPACE, 0],
	[&"push", "밀치기 · 던지기", KEY_E, 0],
	[&"view_cycle", "시점 바꾸기", KEY_V, 0],
	[&"restart", "다시 하기 (혼자 연습)", KEY_R, 0],
	[&"drum_don", "뒷북: 둥", KEY_F, 1],
	[&"drum_ka", "뒷북: 딱", KEY_J, 1],
]
## 고정 보조 키 (바꿀 수 없음)
const EXTRA_KEYS := {
	&"move_forward": [KEY_UP],
	&"move_back": [KEY_DOWN],
	&"move_left": [KEY_LEFT],
	&"move_right": [KEY_RIGHT],
	&"drum_don": [KEY_SPACE],
	&"drum_ka": [KEY_ENTER, KEY_KP_ENTER],
}
const EXTRA_TEXT := {
	&"move_forward": "↑", &"move_back": "↓", &"move_left": "←", &"move_right": "→",
	&"push": "좌클릭", &"drum_don": "Space", &"drum_ka": "Enter",
}

static var values := {}
static var keys := {}              ## 동작 -> 주 키 (physical keycode)
static var popup_open := false     ## 옵션 창이 떠 있으면 캐릭터 조작을 받지 않음
static var _ready_done := false


## 처음 한 번: 파일 읽고 반영 (앱 시작·경기 장면 입력 설정 때 부름. 값 읽는 함수도 부름)
static func ensure() -> void:
	if _ready_done:
		return
	_ready_done = true
	load_all()
	apply()


static func load_all() -> void:
	_ready_done = true             # 직접 읽었으면 ensure() 가 다시 읽어 덮어쓰지 않게
	values = DEFAULTS.duplicate()
	keys = default_keys()
	var cfg := ConfigFile.new()
	if cfg.load(FILE) != OK:
		return
	for k in DEFAULTS:
		var v = cfg.get_value("options", k, DEFAULTS[k])
		if typeof(v) == typeof(DEFAULTS[k]) or (typeof(DEFAULTS[k]) == TYPE_FLOAT and typeof(v) == TYPE_INT):
			values[k] = v
	var saved = cfg.get_value("options", "keys", {})
	if saved is Dictionary:
		for a in saved:
			if keys.has(StringName(a)) and int(saved[a]) > 0:
				keys[StringName(a)] = int(saved[a])


static func save_all() -> void:
	var cfg := ConfigFile.new()
	cfg.load(FILE)                 # 다른 설정(소리 켬/끔, 차단 목록 …)은 그대로 두고
	for k in values:
		cfg.set_value("options", k, values[k])
	var out := {}
	for a in keys:
		out[String(a)] = int(keys[a])
	cfg.set_value("options", "keys", out)
	cfg.save(FILE)


static func default_keys() -> Dictionary:
	var d := {}
	for e in ACTIONS:
		d[e[0]] = int(e[2])
	return d


static func get_f(key: String) -> float:
	ensure()
	return float(values.get(key, DEFAULTS.get(key, 0.0)))


static func get_i(key: String) -> int:
	ensure()
	return int(values.get(key, DEFAULTS.get(key, 0)))


## 실제로 쓸 그래픽 품질 1 낮음 · 2 보통 · 3 높음 (자동이면 웹·모바일은 보통, PC는 높음)
static func quality() -> int:
	if OS.get_environment("SPW_QUALITY") != "":          # 개발용: 품질 강제
		return clampi(int(OS.get_environment("SPW_QUALITY")), 1, 3)
	var q := get_i("quality")
	if q >= 1 and q <= 3:
		return q
	if OS.has_feature("web") or OS.has_feature("mobile") or OS.get_environment("SPW_LOW_SPEC") != "":
		return 2
	return 3


static func get_b(key: String) -> bool:
	ensure()
	return bool(values.get(key, DEFAULTS.get(key, false)))


static func mouse_sensitivity() -> float:
	return MOUSE_BASE * get_f("mouse_sens")


static func touch_sensitivity() -> float:
	return TOUCH_BASE * get_f("touch_sens")


## 같은 무리의 다른 동작이 이 키를 쓰고 있으면 키를 맞바꿈
static func set_key(action: StringName, code: int) -> void:
	var grp := _group(action)
	var old := int(keys.get(action, 0))
	for a in keys:
		if a != action and int(keys[a]) == code and _group(a) == grp:
			keys[a] = old
	keys[action] = code


static func _group(action: StringName) -> int:
	for e in ACTIONS:
		if e[0] == action:
			return int(e[3])
	return -1


static func key_name(code: int) -> String:
	if code <= 0:
		return "-"
	var s := OS.get_keycode_string(code)
	return s if s != "" else "?"


## 키 칸에 보일 글자: 주 키 (+ 고정 보조 키)
static func key_text(action: StringName) -> String:
	var s := key_name(int(keys.get(action, 0)))
	if EXTRA_TEXT.has(action):
		s += "  ·  " + String(EXTRA_TEXT[action])
	return s


## 저장된 값을 실제로 반영: 키 → InputMap, 소리 크기 → 주 버스
static func apply() -> void:
	for e in ACTIONS:
		var a: StringName = e[0]
		if InputMap.has_action(a):
			InputMap.action_erase_events(a)
		else:
			InputMap.add_action(a)
		_add_key(a, int(keys.get(a, e[2])))
	var primaries := {}
	for e in ACTIONS:
		if int(e[3]) == 0:
			primaries[int(keys.get(e[0], e[2]))] = true
	for a in EXTRA_KEYS:
		for k in EXTRA_KEYS[a]:
			# 보조 키가 다른 동작의 주 키와 겹치면 빼서 두 동작이 같이 눌리지 않게 (북 키는 다른 게임이라 상관없음)
			if _group(a) == 0 and primaries.has(int(k)) and int(keys.get(a, 0)) != int(k):
				continue
			_add_key(a, int(k))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event(&"push", mb)
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		var v := clampf(get_f("volume"), 0.0, 1.0)
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(bus, v <= 0.001)


static func _add_key(a: StringName, code: int) -> void:
	if code <= 0:
		return
	var ev := InputEventKey.new()
	ev.physical_keycode = code as Key
	InputMap.action_add_event(a, ev)


static func reset_defaults() -> void:
	values = DEFAULTS.duplicate()
	keys = default_keys()
