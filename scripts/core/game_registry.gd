extends RefCounted
## 게임 모듈 목록. 새 게임은 MODULES 에 한 줄 추가 (맨 위가 기본 게임)

const MODULES := [
    preload("res://games/rock_dodge/module.gd"),
    preload("res://games/drum_echo/module.gd"),
    preload("res://games/mugunghwa/module.gd"),
    preload("res://games/bomber/module.gd"),
    preload("res://games/obstacle_race/module.gd"),
    preload("res://games/mini_golf/module.gd"),
    preload("res://games/water_battle/module.gd"),
    preload("res://games/gym_lift/module.gd"),
]

## 깜깜 저택: 개발 잠시 중단 (0.41.0) — 꺼 두면 로비 탭·방 만들기·타이틀 연습·서버 방 만들기에서 모두 빠지고,
## 내보내기(빌드)에서도 games/dark_manor/·scripts/ui/manor_lobby.gd 를 뺀다 (export_presets.cfg exclude_filter)
## 다시 켜려면 true 로 바꾸고 HIDDEN 에 preload("res://games/dark_manor/module.gd") 를 되돌리고 exclude_filter 에서 빼기
const MANOR_ENABLED := false

## 목록에 안 나오는 게임 (전용 방에서만)
const HIDDEN := []

static var _cache: Array = []
static var _hidden_cache: Array = []


static func all() -> Array:
    if _cache.is_empty():
        for script in MODULES:
            _cache.append(script.new())
    return _cache


static func find(id: String):
    for m in all():
        if m.id == id:
            return m
    if _hidden_cache.is_empty():
        for script in HIDDEN:
            _hidden_cache.append(script.new())
    for m in _hidden_cache:
        if m.id == id:
            return m
    return null


## 없는 ID면 기본 게임
static func get_or_default(id: String):
    var m = find(id)
    return m if m != null else all()[0]


static func default_id() -> String:
    return all()[0].id


static func display_name(id: String) -> String:
    if id == "random":
        return "랜덤"
    var m = find(id)
    return m.display_name if m != null else id
