extends RefCounted
## 깜깜 저택 혼자 연습용 봇 머리 (권한 쪽에서만 돎)
## - 길찾기: 저택 충돌 모양으로 구운 길찾기 그물(NavigationServer3D) 위의 경로를 따라감. 앞에 닫힌 문이 있으면 엶
## - 저녁: 간식을 못 먹었으면 가까운 안 뒤진 가구부터 뒤짐 → 먹었으면 돌아다님
##   좀비 봇: 보이는 사람(좀비 편 아닌)을 쫓아가 솜뭉치를 던짐 (시간이 모자라면 간식 먼저)
##   사람 봇: 나를 맞힌 상대가 보이면 되받아 던짐, 회복 사탕이 있으면 근처 기절한 사람에게 먹이거나 스스로 먹음
##   좀비 봇: 좀비 사탕을 가지면 기절한 사람에게 먹임 (0.5초), 회복 사탕은 기절한 동료에게
## - 기절: 가까운 사람 쪽으로 엉금엉금

const SIGHT := 13.0
const THINK_SEC := 0.35

var game                       ## manor_game.gd
var f: Fighter
var rng := RandomNumberGenerator.new()

var path := PackedVector3Array()
var path_i := 0
var goal := Vector3.ZERO
var has_goal := false
var task := ""                 ## food · wander · fight · feed · help
var goal_c := -1               ## 뒤지러 가는 가구
var searched := {}             ## 이번 저녁에 뒤진 가구
var search_t := -1.0
var feed_slot := -1
var feed_kind := ""
var feed_t := -1.0
var feed_down := false
var target: Fighter
var grudge := {}               ## slot -> 맞은 시각
var _think := 0.0
var _repath := 0.0
var _throw_t := 1.0
var _door_t := 0.0
var _stuck_t := 0.0
var _stuck_pos := Vector3.ZERO
var _unstick := 0.0
var _unstick_dir := Vector3.ZERO
var _strafe := 1.0
var _strafe_t := 0.0
var _phase := ""
var _clock := 0.0
var _voted := false
var _vote_t := -1.0
var n_search := 0                ## (테스트용) 뒤진 횟수
var n_stuck := 0
var _stuck_n := 0


func tick(delta: float) -> void:
	_clock += delta
	if f.dead:
		return
	var ph: String = game.phase
	if ph != _phase:
		_phase = ph
		_reset()
		_voted = false
		_vote_t = -1.0
		if ph == "evening":
			searched.clear()
			_throw_t = rng.randf_range(1.0, 3.0)
	f.intent_face = Vector3.ZERO
	f.aiming = false
	# 투표: 조금 생각하다가 (1.5초~) 한 표
	if ph in game.VOTE_PHASES:
		if _vote_t < 0.0 and not _voted:
			_vote_t = rng.randf_range(1.5, maxf(game.time_left() - 1.0, 1.6))
		if not _voted:
			_vote_t -= delta
			if _vote_t <= 0.0:
				_voted = true
				game.bot_vote(f, grudge, rng)
	if ph != "evening" or not game.nav_ready:
		f.intent_move = Vector3.ZERO
		return
	_door_t -= delta
	_throw_t -= delta
	# 가구 뒤지는 중 (1초 제자리)
	if search_t >= 0.0:
		f.intent_move = Vector3.ZERO
		search_t += delta
		if search_t >= game.SEARCH_SEC:
			game._do_search(f, goal_c)
			searched[goal_c] = true
			n_search += 1
			search_t = -1.0
			task = ""
			has_goal = false
		return
	# 사탕 먹이는 중 (기절한 상대 0.5초 · 멀쩡하면 3초, 제자리)
	if feed_t >= 0.0:
		f.intent_move = Vector3.ZERO
		f.feeding = true
		var tf: Fighter = game._fighter_at(feed_slot)
		if tf == null or tf.dead or f.downed or (tf != f and tf.global_position.distance_to(f.global_position) > game.FEED_REACH + 0.5):
			_end_feed()
			return
		if tf != f:
			var to := tf.global_position - f.global_position
			f.intent_face = Vector3(to.x, 0, to.z).normalized()
			if tf.downed != feed_down:
				feed_down = tf.downed
				feed_t = 0.0
				game._on_feed_msg(f, ["feed0", feed_kind, feed_slot])
		feed_t += delta
		var need: float = game.FEED_DOWNED if (tf != f and tf.downed) else game.FEED_AWAKE
		if feed_t >= need:
			game._on_feed_msg(f, ["feed", feed_kind, feed_slot])
			_end_feed()
		return
	f.feeding = false
	_think -= delta
	if _think <= 0.0:
		_think = THINK_SEC + rng.randf() * 0.15
		_decide()
	_act(delta)


func _reset() -> void:
	task = ""
	has_goal = false
	path = PackedVector3Array()
	search_t = -1.0
	feed_t = -1.0
	f.feeding = false
	target = null
	f.intent_move = Vector3.ZERO


## 맞았음 (권한 쪽이 알려 줌): 누가 던졌는지 기억 (사람 봇은 되받아침)
func on_hit(att: Fighter) -> void:
	if att and att != f:
		grudge[att.slot] = _clock


func _role() -> String:
	return String(game.roles.get(f.slot, "human"))


func _fed() -> bool:
	return game._fed.has(f.slot)


# ---------------------------------------------------------------- 판단
func _decide() -> void:
	if f.downed:
		# 기절: 가장 가까운 사람 쪽으로 기어감
		var near := _nearest(func(o): return not o.downed, 20.0, false)
		task = "help"
		if near and near.global_position.distance_to(f.global_position) < 2.5:
			has_goal = false              # 가까이 왔으면 기다림 (일으켜 주기를)
		elif near:
			_go(near.global_position)
		else:
			has_goal = false
		return
	# 봇은 손전등·물감총을 안 씀 → 가방 자리를 비움 (바닥에 두면 다른 사람이 주움)
	var b: Array = game._bag_of(f.slot)
	for i in game.BAG:
		if String((b[i] as Dictionary).get("k", "")) in ["light", "paint"]:
			game._do_select(f, i)
			game._do_drop(f)
	var zombie := _role() == "zombie"
	var left: float = game.time_left()
	var hungry := not _fed()
	# 싸울 상대
	var foe: Fighter = null
	if zombie:
		if not (hungry and left < 75.0):
			foe = _nearest(func(o): return not o.downed and String(game.roles.get(o.slot, "")) != "zombie", SIGHT, true)
	else:
		foe = _nearest(func(o): return not o.downed and _clock - float(grudge.get(o.slot, -100.0)) < 20.0, SIGHT, true)
	if foe:
		task = "fight"
		target = foe
		return
	target = null
	# 사탕: 좀비 사탕 → 기절한 사람 / 회복 사탕 → (사람 봇) 기절한 누구나·(좀비 봇) 기절한 동료 / 하트 2 이하면 스스로
	var has_zc: bool = game._zc_holder == f.slot
	var n_candy: int = game._bag_count(f.slot, "candy")
	if zombie and has_zc:
		var v := _nearest(func(o): return o.downed and String(game.roles.get(o.slot, "")) == "human", 12.0, true)
		if v:
			_start_go_feed("zombie", v)
			return
	if n_candy > 0:
		if int(game._hearts.get(f.slot, 5)) <= 2:
			feed_kind = "heal"
			feed_slot = f.slot
			feed_down = false
			feed_t = 0.0
			game._on_feed_msg(f, ["feed0", "heal", f.slot])
			return
		var dn: Fighter
		if zombie:
			dn = _nearest(func(o): return o.downed and String(game.roles.get(o.slot, "")) == "zombie", 10.0, true)
		elif not hungry:
			dn = _nearest(func(o): return o.downed, 10.0, true)
		if dn:
			_start_go_feed("heal", dn)
			return
	if hungry:
		if task == "food" and goal_c >= 0 and not searched.has(goal_c):
			return
		goal_c = _pick_container()
		if goal_c >= 0:
			task = "food"
			_go(game.mansion.container_world_pos(goal_c))
			return
	if task != "wander" or not has_goal or f.global_position.distance_to(goal) < 1.5:
		task = "wander"
		var rs: Array = game.mansion.open_rooms()
		var corridor := rng.randf() < 0.3
		var p: Vector3
		if corridor or rs.is_empty():
			p = game.mansion.global_position + Vector3(rng.randf_range(-15, 15), float(rng.randi_range(0, game.mansion.floors - 1)) * 4.0, (1.0 if rng.randf() < 0.5 else -1.0) * 9.7)
		else:
			var r: Dictionary = rs[rng.randi_range(0, rs.size() - 1)]
			p = game.mansion.global_position + (r.center as Vector3) + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
		_go(p)


## 가까운 안 뒤진 가구 (같은 층 먼저, 열린 방만)
func _pick_container() -> int:
	var best := -1
	var best_d := INF
	var me := f.global_position
	for c in game.mansion.containers:
		var id := int(c.id)
		if searched.has(id) or int(c.room) < 0:
			continue
		var cp: Vector3 = game.mansion.container_world_pos(id)
		var d := Vector2(cp.x - me.x, cp.z - me.z).length() + absf(cp.y - me.y) * 6.0 + rng.randf() * 4.0
		if d < best_d:
			best_d = d
			best = id
	return best


func _nearest(pred: Callable, max_d: float, need_sight: bool) -> Fighter:
	var best: Fighter = null
	var bd := max_d
	for o in game.fighters:
		if o == f or o.dead or not pred.call(o):
			continue
		var d: float = o.global_position.distance_to(f.global_position)
		if d < bd and (not need_sight or game.can_see(f, o, max_d)):
			bd = d
			best = o
	return best


# ---------------------------------------------------------------- 행동
func _act(delta: float) -> void:
	var me := f.global_position
	match task:
		"fight":
			if target == null or target.dead or target.downed or not game.can_see(f, target, SIGHT + 3.0):
				task = ""
				target = null
				f.intent_move = Vector3.ZERO
				return
			var tp := target.global_position
			var to := tp - me
			to.y = 0.0
			var d := to.length()
			f.intent_face = to.normalized()
			f.aiming = true
			_strafe_t -= delta
			if _strafe_t <= 0.0:
				_strafe_t = rng.randf_range(0.6, 1.6)
				_strafe = -1.0 if rng.randf() < 0.5 else 1.0
			var side := Vector3.UP.cross(to.normalized()) * _strafe * 0.6
			if d > 8.0:
				_go(tp)
				_follow(delta)
				f.intent_move = (f.intent_move + side * 0.3).limit_length(1.0)
			elif d < 3.5:
				f.intent_move = (-to.normalized() * 0.8 + side).limit_length(1.0)
			else:
				f.intent_move = side
			if _throw_t <= 0.0:
				_throw_t = game.THROW_CD + rng.randf_range(0.3, 1.1)
				# 움직이는 상대는 조금 앞을 노림
				var lead: Vector3 = target.velocity * clampf(d / game.PROJ_SPEED, 0.0, 0.6) * rng.randf_range(0.3, 1.0)
				game.bot_throw(f, tp + Vector3(0, 1.0, 0) + Vector3(lead.x, 0, lead.z), deg_to_rad(4.0 + d * 0.5))
			_avoid_stuck(delta)
			return
		"feed":
			var tf: Fighter = game._fighter_at(feed_slot)
			if tf == null or tf.dead or not tf.downed:
				task = ""
				return
			if me.distance_to(tf.global_position) < game.FEED_REACH - 0.25:
				feed_t = 0.0
				feed_down = tf.downed
				f.intent_move = Vector3.ZERO
				game._on_feed_msg(f, ["feed0", feed_kind, feed_slot])
				return
			_go(tf.global_position)
		"food":
			if goal_c >= 0:
				var cp: Vector3 = game.mansion.container_world_pos(goal_c)
				if Vector2(cp.x - me.x, cp.z - me.z).length() < game.REACH - 0.3 and absf(cp.y - me.y) < 1.2:
					search_t = 0.0
					f.intent_move = Vector3.ZERO
					game.mansion.open_container(goal_c)
					return
	if not has_goal:
		f.intent_move = Vector3.ZERO
		return
	_follow(delta)
	_avoid_stuck(delta)


func _start_go_feed(kind: String, t: Fighter) -> void:
	task = "feed"
	feed_kind = kind
	feed_slot = t.slot
	_go(t.global_position)


func _end_feed() -> void:
	feed_t = -1.0
	f.feeding = false
	task = ""


## goal 로 가는 경로를 (가끔) 새로 구함
func _go(p: Vector3) -> void:
	if has_goal and p.distance_to(goal) < 0.8 and _repath > 0.0 and path.size() > 0:
		return
	goal = p
	has_goal = true
	var map: RID = game.get_world_3d().navigation_map
	path = NavigationServer3D.map_get_path(map, f.global_position, p, true)
	path_i = 1 if path.size() > 1 else 0
	_repath = 1.5


func _follow(delta: float) -> void:
	_repath -= delta
	if path.is_empty():
		f.intent_move = Vector3.ZERO
		return
	var me := f.global_position
	while path_i < path.size():
		var wp := path[path_i]
		if Vector2(wp.x - me.x, wp.z - me.z).length() < 0.45 and absf(wp.y - me.y) < 1.6:
			path_i += 1
		else:
			break
	if path_i >= path.size():
		f.intent_move = Vector3.ZERO
		if task == "wander":
			has_goal = false
		elif task == "food" and goal_c >= 0:
			searched[goal_c] = true       # 길 끝까지 왔는데 손이 안 닿음 → 이 가구는 건너뜀
			task = ""
		return
	var to := path[path_i] - me
	to.y = 0.0
	var dir := to.normalized() if to.length() > 0.01 else Vector3.ZERO
	if _unstick > 0.0:
		_unstick -= delta
		dir = (_unstick_dir + dir * 0.3).normalized()
	f.intent_move = dir
	# 앞에 닫힌 문이 있으면 엶
	if _door_t <= 0.0:
		var di: int = game.mansion.nearest_door(me, 1.7)
		if di >= 0 and not bool(game.mansion.doors[di].open):
			var dp: Vector3 = game.mansion.door_world_pos(di)
			var td := Vector3(dp.x - me.x, 0, dp.z - me.z)
			if td.length() < 0.4 or td.normalized().dot(dir) > 0.2:
				game._try_door(f, di)
				_door_t = 1.2


## 0.9초 동안 거의 못 움직이면 옆으로 비키고 경로를 다시 구함
func _avoid_stuck(delta: float) -> void:
	if f.intent_move.length() < 0.2:
		_stuck_t = 0.0
		_stuck_pos = f.global_position
		return
	_stuck_t += delta
	if _stuck_t >= 0.9:
		if f.global_position.distance_to(_stuck_pos) < 0.3:
			n_stuck += 1
			_stuck_n += 1
			if _stuck_n >= 4 and task == "food" and goal_c >= 0:
				searched[goal_c] = true   # 계속 막힘 → 다른 가구로
				task = ""
				_stuck_n = 0
			var a := rng.randf() * TAU
			_unstick_dir = Vector3(cos(a), 0, sin(a))
			_unstick = 0.5
			if has_goal:
				_repath = 0.0
				var g := goal
				has_goal = false
				_go(g)
			if rng.randf() < 0.3:
				f.intent_jump = true
		else:
			_stuck_n = 0
		_stuck_t = 0.0
		_stuck_pos = f.global_position
