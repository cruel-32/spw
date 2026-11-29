extends Node
## 봇 (꽈당 레이스): 결승 쪽(-z)으로 달리며 구간이 주는 힌트(course.gd bot_hint)를 따른다
##   {x: 갈 옆 위치, wait: 멈춰 기다림, jump: 점프}. 앞에 바닥이 없으면 점프, 1.2초 넘게 제자리면 막힌 것(stuck) → 점프·길 바꿈
##   가끔 바로 앞 상대를 툭 밀고, 곧은 길에선 가끔 차징 돌진
## Fighter 의 intent_* 만 채운다 (서버·혼자 연습에서만 돈다)

var f: Fighter
var game: Node

var speed := 0.9
var aggression := 0.3
var lane := 0.0                ## 힌트가 없을 때 달리는 옆 위치
var memo := {}                 ## 구간이 쓰는 기억 (예: 고른 문)
var stuck := false
var _last_z := INF
var _stuck_t := 0.0
var _push_hold := 0
var _push_cool := 0.0
var _jump_cool := 0.0
var _dash_hold := 0.0
var _commit := 0.0             ## 힌트로 점프한 뒤 이 시간 동안은 멈추지 않고 앞으로 (짧게 떨어지지 않게)


func _ready() -> void:
	f = get_parent() as Fighter
	speed = randf_range(0.8, 1.0)
	aggression = randf_range(0.0, 0.6)
	lane = randf_range(-2.0, 2.0)


func _physics_process(delta: float) -> void:
	f.intent_jump = false
	if _push_hold > 0:
		_push_hold -= 1
		f.intent_charge = _push_hold > 0
		f.intent_move = Vector3.ZERO
		return
	if _dash_hold > 0.0:
		_dash_hold -= delta
		f.intent_charge = _dash_hold > 0.0
		f.intent_face = Vector3(0, 0, -1)
		f.intent_move = Vector3(0, 0, -1)
		return
	f.intent_charge = false
	if not game.is_playing() or game.is_finished(f):
		f.intent_move = Vector3.ZERO
		return
	_push_cool = maxf(_push_cool - delta, 0.0)
	_jump_cool = maxf(_jump_cool - delta, 0.0)
	var now: float = game.net_now()
	var pos := f.global_position
	# 막힘 검사
	if pos.z < _last_z - 0.6:
		_last_z = pos.z
		_stuck_t = 0.0
	else:
		_stuck_t += delta
		if _stuck_t > 1.2:
			stuck = true
			_stuck_t = 0.0
			_last_z = pos.z
			if f.is_on_floor():
				f.intent_jump = true
	var s = game.section_at(pos.z)
	var hint: Dictionary = s.bot_hint(f, now) if s else {}
	var tx: float = float(hint.get("x", lane)) + (lane * 0.25 if not hint.has("x") else 0.0)
	var wait := bool(hint.get("wait", false))
	if wait:
		_stuck_t = 0.0             # 일부러 기다리는 건 막힌 게 아님
		stuck = false
	_commit = maxf(_commit - delta, 0.0)
	if _commit > 0.0:
		wait = false
	var to_x := clampf((tx - pos.x) * 0.6, -1.0, 1.0)
	var fwd := 0.0 if wait else -1.0
	if bool(hint.get("align", false)) and absf(tx - pos.x) > 0.9:
		fwd *= 0.2                 # 옆으로 먼저 맞추고 나아감 (발판 고르기 등)
	f.intent_face = Vector3.ZERO
	f.intent_move = Vector3(to_x, 0, fwd).limit_length(1.0) * speed
	if hint.has("tz") and s:                # 목표 지점(안쪽 x·z)으로 곧장 (풍차·징검다리)
		var to := Vector3(tx - pos.x, 0, s.global_position.z + float(hint["tz"]) - pos.z)
		f.intent_move = (to.normalized() if to.length() > 0.3 else Vector3.ZERO) * (0.0 if wait else speed)
	if wait and absf(tx - pos.x) < 0.3:
		f.intent_move = Vector3.ZERO
	var jump := bool(hint.get("jump", false))
	if not jump and not wait and f.is_on_floor() and _jump_cool <= 0.0 and s and not (s.kind in ["movers", "windmill", "hop", "pads"]) and s.gap_ahead(f):
		jump = true
	if jump and _jump_cool <= 0.0:
		f.intent_jump = true
		_jump_cool = 0.5
		if bool(hint.get("jump", false)):
			_commit = 0.8
			if not hint.has("tz"):
				f.intent_move = Vector3(to_x * 0.5, 0, -1.0).limit_length(1.0)
	if stuck and s == null:
		stuck = false
		lane = randf_range(-2.0, 2.0)
	# 바로 앞 상대 밀기
	if aggression > 0.2 and _push_cool <= 0.0 and f.cooldown_timer <= 0.0 and randf() < aggression * delta * 3.0:
		var target := _near_rival()
		if target:
			var to := target.global_position - pos
			to.y = 0.0
			f.intent_face = to
			f.intent_charge = true
			_push_hold = 3
			_push_cool = 3.0
			return
	# 장애물 없는 곳(출발대·체크포인트 발판)에서 가끔 돌진
	if s == null and not wait and f.cooldown_timer <= 0.0 and randf() < delta * 0.25:
		_dash_hold = randf_range(0.35, 0.6)


func _near_rival() -> Fighter:
	for o: Fighter in game.fighters:
		if o == f or game.is_finished(o):
			continue
		if f.team >= 0 and o.team == f.team:
			continue
		var to := o.global_position - f.global_position
		to.y = 0.0
		if to.length() < 1.8 and f.facing().dot(to.normalized()) > 0.2:
			return o
	return null
