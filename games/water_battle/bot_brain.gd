extends Node
## 물총 대작전 봇 (권한 쪽에서만): 길찾기 그물을 따라 엄폐물·건물·옥상을 돌아다니다가
## 보이는 적이 무기 사거리 안이면 옆걸음하며 쏨. 체력이 낮으면 엄폐물로 물러남. 저격총이면 옥상·창가를 좋아함

var game                     ## water_game.gd
var f: Fighter
var rng := RandomNumberGenerator.new()

var path := PackedVector3Array()
var path_i := 0
var goal := Vector3.ZERO
var has_goal := false
var target: Fighter
var _think := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _stuck_t := 0.0
var _stuck_pos := Vector3.ZERO
var _jump_t := 0.0
var _grudge := {}
var _clock := 0.0
var _retreat := false


func _ready() -> void:
	name = "BotBrain"


func on_hit(att: Fighter) -> void:
	if att and att != f:
		_grudge[att.slot] = _clock


func _physics_process(delta: float) -> void:
	_clock += delta
	if f == null or f.dead or not game.is_playing() or game.is_ko(f):
		if f:
			f.intent_move = Vector3.ZERO
			f.intent_face = Vector3.ZERO
			f.aiming = false
			has_goal = false
		return
	if not game.nav_ready:
		return
	f.intent_jump = false
	var wk := String(game.weapon.get(f.slot, "rifle"))
	var w: Dictionary = game.WPN.get_w(wk)
	var eff := minf(float(w.range) * 0.8, 32.0) if wk != "sniper" else 60.0
	_think -= delta
	if _think <= 0.0:
		_think = 0.3 + rng.randf() * 0.2
		target = _pick_target(eff + 6.0)
		var hp := float(game._hp.get(f.slot, 100.0))
		_retreat = hp < 35.0 and target != null and rng.randf() < 0.7
		if target == null and (not has_goal or f.global_position.distance_to(goal) < 1.5):
			_choose_roam(wk)
	if target:
		_fight(delta, wk, w, eff)
	else:
		f.aiming = false
		f.intent_face = Vector3.ZERO
		_follow()
	_unstick(delta)


func _pick_target(max_d: float) -> Fighter:
	var best: Fighter = null
	var bs := INF
	var space := f.get_world_3d().direct_space_state
	var eye := f.global_position + Vector3(0, 1.5, 0)
	for o in game.fighters:
		if o == f or o.dead or game.is_ko(o) or (game.teams >= 2 and o.team == f.team):
			continue
		var d: float = o.global_position.distance_to(f.global_position)
		if d > max_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, o.global_position + Vector3(0, 1.2, 0), 1)
		if space.intersect_ray(q):
			continue
		var s := d - (8.0 if _clock - float(_grudge.get(o.slot, -99.0)) < 6.0 else 0.0)
		if s < bs:
			bs = s
			best = o
	return best


func _choose_roam(wk: String) -> void:
	var a = game.arena
	var p: Vector3
	var r := rng.randf()
	if wk == "sniper" and r < 0.7 and not a.lookouts.is_empty():
		p = a.lookouts[rng.randi_range(0, a.lookouts.size() - 1)]
	elif r < 0.55 and not a.covers.is_empty():
		p = a.covers[rng.randi_range(0, a.covers.size() - 1)]
	elif r < 0.75 and not a.lookouts.is_empty():
		p = a.lookouts[rng.randi_range(0, a.lookouts.size() - 1)]
	else:
		# 아무 적 근처로
		var others: Array = game.fighters.filter(func(o): return o != f and not o.dead and not (game.teams >= 2 and o.team == f.team))
		if others.is_empty():
			p = Vector3(rng.randf_range(-25, 25), 0, rng.randf_range(-25, 25))
		else:
			var o: Fighter = others[rng.randi_range(0, others.size() - 1)]
			p = o.global_position - a.position
	_go(a.position + p)


func _fight(delta: float, wk: String, w: Dictionary, eff: float) -> void:
	var tp := target.global_position
	var to := tp - f.global_position
	var flat := Vector3(to.x, 0, to.z)
	var d := flat.length()
	f.intent_face = flat.normalized()
	f.aiming = true
	_strafe_t -= delta
	if _strafe_t <= 0.0:
		_strafe_t = rng.randf_range(0.5, 1.4)
		_strafe = -1.0 if rng.randf() < 0.5 else 1.0
		if rng.randf() < 0.2 and f.is_on_floor():
			f.intent_jump = true
	var side := Vector3.UP.cross(flat.normalized()) * _strafe
	var want := eff * (0.45 if wk == "shotgun" else 0.6)
	if _retreat:
		_follow()
		f.intent_move = (f.intent_move * 0.7 + side * 0.4).limit_length(1.0)
	elif d > want + 4.0:
		_go(tp)
		_follow()
		f.intent_move = (f.intent_move + side * 0.3).limit_length(1.0)
	elif d < want - 4.0:
		f.intent_move = (-flat.normalized() * 0.7 + side * 0.6).limit_length(1.0)
	else:
		f.intent_move = side * (0.5 if wk == "sniper" else 0.9)
	# 쏘기: 움직이는 상대는 앞을 조금 노림, 거리·무기에 따라 조금 빗나감
	var travel := d / float(w.speed)
	var lead: Vector3 = target.velocity * travel * rng.randf_range(0.4, 1.0)
	var aimp := tp + Vector3(0, 1.0, 0) + Vector3(lead.x, 0, lead.z)
	if wk == "balloon":
		aimp = tp + Vector3(0, 0.2, 0) + Vector3(lead.x, 0, lead.z)
		aimp.y += 0.5 * float(w.grav) * travel * travel
	var miss := 1.2 + d * 0.06 + (2.0 if not f.is_on_floor() else 0.0)
	game.bot_fire(f, aimp, miss)


func _go(p: Vector3) -> void:
	if has_goal and p.distance_to(goal) < 1.0 and path.size() > 0:
		return
	goal = p
	has_goal = true
	var map: RID = f.get_world_3d().navigation_map
	path = NavigationServer3D.map_get_path(map, f.global_position, p, true)
	path_i = 1 if path.size() > 1 else 0


func _follow() -> void:
	if path.is_empty():
		f.intent_move = Vector3.ZERO
		return
	var me := f.global_position
	while path_i < path.size():
		var wp := path[path_i]
		if Vector2(wp.x - me.x, wp.z - me.z).length() < 0.5 and absf(wp.y - me.y) < 1.8:
			path_i += 1
		else:
			break
	if path_i >= path.size():
		f.intent_move = Vector3.ZERO
		has_goal = false
		return
	var to := path[path_i] - me
	to.y = 0.0
	f.intent_move = to.normalized() if to.length() > 0.01 else Vector3.ZERO


## 1초 동안 거의 못 움직이면 점프하고 길을 다시 찾음
func _unstick(delta: float) -> void:
	if f.intent_move.length() < 0.2:
		_stuck_t = 0.0
		_stuck_pos = f.global_position
		return
	_stuck_t += delta
	if _stuck_t > 1.0:
		if f.global_position.distance_to(_stuck_pos) < 0.4:
			f.intent_jump = true
			if has_goal:
				var g := goal
				has_goal = false
				_go(g)
		_stuck_t = 0.0
		_stuck_pos = f.global_position
