extends RefCounted
## 헬창 3대 측정하기 미니게임 셋의 규칙 (이 PC 에서 직접 판정 — 누르는 타이밍이 중요해서 네트워크를 거치지 않음)
##   kind 0 스쿼트 · 1 벤치프레스 · 2 데드리프트, d = 난이도 0(기본 무게) ~ 1(+150kg)
##   press(side) 로 왼쪽(0)·오른쪽(1) 버튼, step(dt) 로 시간. 끝나면 done = true, ok = 성공 여부, why = 실패 이유
##   보기: progress() 0~1 (바를 들어 올린 정도), tilt() -1~1 (+ = 오른쪽이 높음), mood() -1(위험)~1(잘함)

const DUR := [18.0, 22.0, 8.0]            ## 제한 시간 (초)

var kind := 0
var d := 0.0
var t := 0.0
var started := false                      ## 시작 신호 뒤 (데드리프트는 그 전에 누르면 부정 출발)
var done := false
var ok := false
var why := ""
var quality := 0.0                         ## 같은 무게끼리 순위를 가를 때 (빨리·정확히 할수록 큼)
var rng := RandomNumberGenerator.new()

## 최근 사건 (화면 반짝임·소리): [[side, kind 문자열, 시각, 번호]]
var events: Array = []
var ev_seq := 0

# ---- 스쿼트: 양쪽 표식 (go = 눌러! / no = 누르지 마!) — 진행은 양쪽 합산 하나
##   go 를 누르거나 no 를 참고 넘기면 한 칸 올라감. go 를 놓치면 한 칸 내려감. no 를 누르면 한 칸 내려가고 그쪽으로 바가 기욺
var sq_need := 10                          ## 올라가야 할 칸 수 (양쪽 합)
var sq_total := 0.0
var sq_prog := [0.0, 0.0]                  ## 보기용 (둘 다 sq_total)
var sq_imp := [0.0, 0.0]                   ## 잘못 눌러서 내려간 양 (서서히 회복)
var sq_card: Array = [{}, {}]              ## side -> {type: "go"|"no", t0, life} (빈 것 = 표식 없음)
var _sq_next := 0.8

# ---- 벤치프레스: 양쪽 원형 게이지 (왼쪽·오른쪽 번갈아), 진행은 양쪽 합산 하나
var bp_total := 0.0
var bp_prog := [0.0, 0.0]                  ## 보기용 (둘 다 bp_total)
var bp_imp := [0.0, 0.0]                   ## 놓친 쪽이 잠깐 내려감 (기울기 보기용, 서서히 회복 — 실패 조건 아님)
var bp_ang := [0.0, 180.0]                 ## 바늘 각도 (도, 0 = 위, 시계 방향)
var bp_zone := [0.0, 0.0]                  ## 칠해진 영역 가운데 각도
var bp_active := 0                         ## 지금 누를 쪽
var bp_hold := 0.0                         ## 판정 뒤 잠깐 멈춤
var bp_last := ["", ""]                    ## 마지막 판정 (perfect/good/ok/miss)
var bp_speed := 240.0
var bp_ok_w := 36.0                        ## 영역 반폭 (도) — 가운데로 갈수록 good(55%)·perfect(20%)

# ---- 데드리프트: 양손 연타
var dl_gauge := 0.0
var dl_taps: Array = [[], []]              ## 최근 누른 시각 (균형 확인)
var dl_false := false
var dl_tilt := 0.0
var dl_fill := 0.03
var dl_decay := 0.06


func setup(k: int, difficulty: float, seed_v: int) -> void:
	kind = k
	d = clampf(difficulty, 0.0, 1.0)
	rng.seed = seed_v
	sq_need = 8 + int(round(d * 8.0))
	bp_speed = lerpf(210.0, 520.0, d)
	bp_ok_w = lerpf(40.0, 10.0, d)
	bp_ang = [rng.randf() * 360.0, rng.randf() * 360.0]
	bp_zone = [_new_zone(bp_ang[0]), _new_zone(bp_ang[1])]
	# 필요한 연타 속도(번갈아, 초당): 기본 무게 약 7번 · +75 약 11번 · +150 약 18번
	dl_fill = lerpf(0.032, 0.0175, d)
	dl_decay = lerpf(0.09, 0.18, d)


func duration() -> float:
	return DUR[kind]


func time_left() -> float:
	return maxf(duration() - t, 0.0)


func _ev(side: int, what: String) -> void:
	ev_seq += 1
	events.append([side, what, t, ev_seq])
	while events.size() > 12:
		events.pop_front()


func _finish(success: bool, reason: String = "") -> void:
	if done:
		return
	done = true
	ok = success
	why = reason
	if success:
		quality = clampf(1.0 - t / duration(), 0.0, 1.0)


# ================================================================ 입력
func press(side: int) -> void:
	if done:
		return
	side = clampi(side, 0, 1)
	if not started:
		if kind == 2 and not dl_false:
			dl_false = true
			dl_gauge = -0.3
			_ev(side, "false")
		return
	match kind:
		0:
			_sq_press(side)
		1:
			_bp_press(side)
		2:
			_dl_press(side)


func step(dt: float) -> void:
	if done or not started:
		return
	t += dt
	match kind:
		0:
			_sq_step(dt)
		1:
			_bp_step(dt)
		2:
			_dl_step(dt)
	if not done and t >= duration():
		_finish(false, "시간 초과")


# ================================================================ 스쿼트
func _sq_step(dt: float) -> void:
	for s in 2:
		sq_imp[s] = maxf(float(sq_imp[s]) - dt * 0.22, 0.0)
		var c: Dictionary = sq_card[s]
		if not c.is_empty() and t - float(c.t0) > float(c.life):
			if String(c.type) == "go":
				sq_total = maxf(sq_total - 1.0 / sq_need, 0.0)     # '올려!' 를 놓침 → 한 칸 내려감 (가만히 있으면 못 들게)
				sq_prog = [sq_total, sq_total]
				_ev(s, "late")
			else:
				_sq_up()                       # '참아!' 를 참고 넘김 → 올라감
				_ev(s, "pass")
			sq_card[s] = {}
	_sq_next -= dt
	if _sq_next <= 0.0:
		_sq_next = lerpf(0.85, 0.45, d) * rng.randf_range(0.8, 1.25)
		# 양쪽이 고르게: 표식이 덜 나온 쪽에 먼저
		var sides: Array = [0 if _sq_count[0] < _sq_count[1] else (1 if _sq_count[1] < _sq_count[0] else rng.randi_range(0, 1))]
		if rng.randf() < 0.3 + 0.2 * d:
			sides = [0, 1]
		for s in sides:
			if not (sq_card[s] as Dictionary).is_empty():
				continue
			var no := rng.randf() < lerpf(0.25, 0.5, d)
			sq_card[s] = {"type": "no" if no else "go", "t0": t, "life": lerpf(1.1, 0.34, d) * rng.randf_range(0.9, 1.1)}
			_sq_count[s] += 1
	if absf(sq_tilt_raw()) >= 1.0:
		_finish(false, "바가 기울어 무너졌어요")
	elif sq_total >= 1.0 - 0.0001:
		_finish(true)


var _sq_count := [0, 0]                    ## 쪽마다 나온 표식 수 (고르게)


func _sq_up() -> void:
	sq_total = minf(sq_total + 1.0 / sq_need, 1.0)
	sq_prog = [sq_total, sq_total]


func _sq_press(s: int) -> void:
	var c: Dictionary = sq_card[s]
	if not c.is_empty() and String(c.type) == "go":
		_sq_up()
		sq_card[s] = {}
		_ev(s, "good")
	elif not c.is_empty():
		sq_total = maxf(sq_total - 1.0 / sq_need, 0.0)
		sq_prog = [sq_total, sq_total]
		sq_imp[s] = float(sq_imp[s]) + 0.38
		sq_card[s] = {}
		_ev(s, "bad")
	else:
		sq_imp[s] = float(sq_imp[s]) + 0.14
		_ev(s, "empty")


## 잘못 누른 쪽이 내려가 바가 기욺 (+ = 오른쪽이 높음). ±1 이면 무너짐
func sq_tilt_raw() -> float:
	return float(sq_imp[0]) - float(sq_imp[1])


# ================================================================ 벤치프레스
func _new_zone(avoid: float) -> float:
	# 바늘에서 너무 가깝지 않은 곳 (바로 눌러 맞히지 않게)
	var z := avoid + rng.randf_range(100.0, 260.0)
	return fposmod(z, 360.0)


func _bp_step(dt: float) -> void:
	if bp_hold > 0.0:
		bp_hold -= dt
		if bp_hold <= 0.0:
			bp_zone[bp_active] = _new_zone(float(bp_ang[bp_active]))
			bp_active = 1 - bp_active
			bp_last[bp_active] = ""
	# 바늘은 지금 누를 쪽만 돈다 (다른 쪽은 멈춤 — 누를 차례가 아닌 게 한눈에)
	if bp_hold <= 0.0:
		bp_ang[bp_active] = fposmod(float(bp_ang[bp_active]) + bp_speed * dt, 360.0)
	for s in 2:
		bp_imp[s] = maxf(float(bp_imp[s]) - dt * 0.5, 0.0)
	if bp_total >= 1.0 - 0.0001:
		_finish(true)


## 바늘이 영역 가운데에서 몇 도 떨어졌나
func bp_off(s: int) -> float:
	return absf(wrapf(float(bp_ang[s]) - float(bp_zone[s]), -180.0, 180.0))


func bp_judge(off: float) -> String:
	if off <= bp_ok_w * 0.2:
		return "perfect"
	if off <= bp_ok_w * 0.55:
		return "good"
	if off <= bp_ok_w:
		return "ok"
	return "miss"


func _bp_press(s: int) -> void:
	if bp_hold > 0.0 or s != bp_active:
		return
	var j := bp_judge(bp_off(s))
	bp_last[s] = j
	# 합산 (예전 쪽마다 0.3·0.2·0.11 의 절반 — 전체 양은 같음)
	match j:
		"perfect":
			bp_total += 0.15
		"good":
			bp_total += 0.1
		"ok":
			bp_total += 0.055
		_:
			bp_total -= 0.04 + 0.08 * d               # 놓치면 내려감 (무거울수록 많이)
			bp_imp[s] = float(bp_imp[s]) + 0.5
	bp_total = clampf(bp_total, 0.0, 1.0)
	bp_prog = [bp_total, bp_total]
	_ev(s, j)
	bp_hold = 0.35


func bp_tilt_raw() -> float:
	return clampf(float(bp_imp[0]) - float(bp_imp[1]), -0.6, 0.6)


# ================================================================ 데드리프트
func _dl_step(dt: float) -> void:
	if dl_gauge > 0.0:
		dl_gauge = maxf(dl_gauge - dl_decay * dt, 0.0)
	for s in 2:
		var a: Array = dl_taps[s]
		while not a.is_empty() and t - float(a[0]) > 0.6:
			a.pop_front()
	var target := clampf(float(dl_taps[1].size() - dl_taps[0].size()) / 5.0, -1.0, 1.0)
	dl_tilt = lerpf(dl_tilt, target, clampf(dt * 8.0, 0.0, 1.0))
	if dl_gauge >= 1.0:
		_finish(true)


var _dl_last := -1                         ## 마지막으로 힘이 들어간 쪽


func _dl_press(s: int) -> void:
	(dl_taps[s] as Array).append(t)
	var n0: int = dl_taps[0].size()
	var n1: int = dl_taps[1].size()
	# 반드시 왼쪽·오른쪽 번갈아: 같은 쪽을 연달아 누르면 힘이 안 들어감
	if absi(n0 - n1) > 2 or s == _dl_last:
		_ev(s, "unbalanced")
		return
	_dl_last = s
	dl_gauge = minf(dl_gauge + dl_fill, 1.0)
	_ev(s, "tap")
	if dl_gauge >= 1.0:
		_finish(true)


# ================================================================ 보기
func progress() -> float:
	match kind:
		0:
			return (float(sq_prog[0]) + float(sq_prog[1])) * 0.5
		1:
			return (float(bp_prog[0]) + float(bp_prog[1])) * 0.5
		_:
			return clampf(dl_gauge, 0.0, 1.0)


func tilt() -> float:
	match kind:
		0:
			return clampf(sq_tilt_raw(), -1.0, 1.0)
		1:
			return clampf(bp_tilt_raw() / 0.6, -1.0, 1.0)
		_:
			return dl_tilt


## 잘하고 있나 (보조 캐릭터 표정): 시간에 비해 많이 들었고 기울지 않았으면 +
func mood() -> float:
	if done:
		return 1.0 if ok else -1.0
	var pace := progress() - (t / duration()) * 0.85
	var m := pace * 1.6 - absf(tilt()) * 0.9
	if kind == 2 and dl_false and t < 1.5:
		m -= 0.6
	for e in events:
		if t - float(e[2]) < 0.6:
			match String(e[1]):
				"bad", "miss", "false", "unbalanced":
					m -= 0.5
				"perfect", "good":
					m += 0.4
	return clampf(m, -1.0, 1.0)
