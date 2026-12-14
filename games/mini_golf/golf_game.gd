extends PartyGame
## [게임 모듈] 또르르 골프 — 미니골프
## - 홀 HOLES 개(holes.gd 의 16가지 중 판마다 무작위, 방 시드로 모든 기기 같음). 모두 동시에 각자 공을 침 (공끼리는 안 부딪힘)
## - 방향(= 카메라가 보는 쪽, 자유롭게 돌림)과 띄우는 각도(0~60°, W/S·▲▼)를 정하고, 누르고 있으면 힘이 차고 떼면 침
##   방향 화살표만 보여 줌 (얼마나 갈지는 직접 가늠)
## - 홀마다 제한 시간 HOLE_TIME, 최대 타수 파+MAX_OVER. 모두 넣거나 시간이 끝나면 다음 홀
##   시간 안에 못 넣으면 그때 타수+2 (최대 파+MAX_OVER)
## - 물·낭떠러지에 빠지면 1타 더하고 친 자리로
## - 순위: 총 타수가 적은 순. 팀전은 팀원 타수 합
##
## 온라인: 공 물리는 서버가 계산(기기마다 계산이 조금씩 달라 "내 화면에선 들어갔는데…"가 생기지 않게)
##   클라이언트 → ["shot", 홀, 방향, 힘, 각도]  /  서버 → ["bs", 시각, 공 위치들] 초당 20번 + 사건(shot·in·ob·hole…)
##   움직이는 장애물은 서버 시계로 자세가 정해져 주고받지 않음

const Water := preload("res://scripts/world/water.gd")
const Holes := preload("res://games/mini_golf/holes.gd")
const HUD_SCRIPT := preload("res://games/mini_golf/hud.gd")
const Toon := preload("res://scripts/world/toon.gd")
const Teams := preload("res://scripts/core/teams.gd")
const Settings := preload("res://scripts/core/settings.gd")

const HOLES := 6
const LIFT := 80.0
const HOLE_GAP := 55.0
const HOLE_TIME := 90.0
const BREAK_TIME := 5.0             ## 홀 사이 점수표
const MAX_OVER := 4
const BALL_R := 0.25
const MIN_SPEED := 1.2
const MAX_SPEED := 21.0
const MAX_LOFT := 60.0
const LOFT_RATE := 40.0             ## 각도 바꾸는 빠르기 (도/초)
const GRAV := 9.8 * 1.3             ## 공 중력 (gravity_scale 1.3)
const CHARGE_TIME := 1.6            ## 힘이 끝까지 차는 시간
const CUP_R := 0.42
const CUP_MAX_SPEED := 5.5
const REST_SPEED := 0.2
const REST_TIME := 0.35
const MAX_ROLL_TIME := 25.0
const SNAPSHOT_HZ := 20.0
const DAMP := {"grass": 0.5, "sand": 3.0, "ice": 0.08}
const AIR_DAMP := 0.05

@export var bot_count := 5

var teams := 0
var course_y := 0.0
var holes: Array = []               ## Holes.Hole
var hole_i := -1
var hole_start_t := -1.0
var hole_end_t := INF
var break_until := -1.0             ## 홀 사이 점수표를 보여 주는 동안 (이 시각에 다음 홀)
var play_start_t := -1.0
var card := {}                      ## slot -> [홀마다 타수]
var strokes := {}                   ## slot -> 이번 홀 타수
var done := {}                      ## slot -> true (이번 홀 끝)
var left := {}
var winner_text := ""
var human_result := ""
var feed: Array = []
var me := -1                        ## 내 slot (-1: 없음)
var aim_yaw := 0.0                  ## 내 조준 방향 (= 카메라가 보는 방향)
var cam_pitch := 0.45               ## 카메라가 내려다보는 각도 (라디안)
var view_yaw_off := 0.0             ## 치려고 누르고 있는 동안 둘러본 만큼 (카메라만 돎, 칠 방향은 그대로). 떼면 0 으로 돌아옴
var loft := 0.0                     ## 띄우는 각도 (도)
var charging := false
var charge := 0.0
var overview := false
var big_text := ""
var big_t := -10.0
var big_col := Color.WHITE

var balls := {}                     ## slot -> Ball (서버·오프라인: RigidBody / 클라이언트: 보이기만)
var _seed := 0
var _ended := false
var _slot_of_peer := {}
var _loaded := {}
var _wait_time := 0.0
var _snap_timer := 0.0
var _bot := {}                      ## slot -> {think, skill_deg, skill_pow, aim_i}
var _cam: Camera3D
var _arrow: Node3D
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _confetti_mat: StandardMaterial3D


class Ball extends RefCounted:
	var slot := 0
	var body: RigidBody3D            ## 서버·오프라인
	var mesh: Node3D                 ## 보이는 공 (클라이언트·오프라인)
	var pos := Vector3.ZERO          ## 보이는 위치 (클라이언트: 받은 것 보간)
	var moving := false
	var holed := false
	var rest_t := 0.0
	var roll_t := 0.0
	var last := Vector3.ZERO         ## 친 자리 (빠지면 여기로)
	var snaps: Array = []            ## 클라이언트: [시각, 위치]


func _ready() -> void:
	Sfx.bgm("golf")
	_seed = int(online_match.get("seed", 0)) if is_online_match() else randi()
	if is_server():
		countdown_time = 3.0
	course_y = terrain.get_height(0, 0) + LIFT
	_build_holes()
	_spawn_players(_entries())
	_start_hole_local(0)
	if is_server():
		return
	_build_scenery()
	if not Fighter.touch_device():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED      # 다른 게임처럼 처음부터 마우스로 시점 (웹은 첫 클릭 때 가둬짐)
	_cam = Camera3D.new()
	_cam.fov = 62.0
	_cam.far = 700.0
	add_child(_cam)
	_cam.current = true
	_build_arrow()
	if is_client():
		Net.game_message.connect(on_server_message)
		Net.disconnected.connect(_on_net_disconnected)
		send_loaded_when_settled()
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud: Control = HUD_SCRIPT.new()
	hud.game = self
	layer.add_child(hud)
	var watch: Node = LOADING_WATCH.new()
	watch.game = self
	add_child(watch)
	add_chat_ui(layer)
	if Fighter.touch_device():
		layer.add_child(ROTATE_HINT.new())


# ================================================================ 코스
func _build_holes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var pool: Array = Holes.KINDS.duplicate()
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var kinds: Array = pool.slice(0, HOLES)
	var force := OS.get_environment("GOLF_HOLES")          # 개발용 (혼자): "windmill,jump"
	if force != "" and not is_online_match():
		kinds = Array(force.split(","))
	for i in kinds.size():
		var h := Holes.make(String(kinds[i]))
		h.idx = i
		h.game = self
		add_child(h)
		h.position = Vector3((i - (kinds.size() - 1) * 0.5) * HOLE_GAP, course_y, 18.0)
		h.build()
		holes.append(h)


func hole() -> Holes.Hole:
	return holes[clampi(hole_i, 0, holes.size() - 1)]


func par_total(upto: int) -> int:
	var p := 0
	for i in mini(upto, holes.size()):
		p += int(holes[i].par)
	return p


## 바다와 떠 있는 섬 (꽈당 레이스와 같은 하늘)
func _build_scenery() -> void:
	for we in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		var env: Environment = (we as WorldEnvironment).environment
		if env:
			env.fog_density = 0.0011
			env.fog_aerial_perspective = 0.25
	var water := Water.make_plane(900, Color(0.12, 0.45, 0.8))
	add_child(water)
	water.position = Vector3(0, course_y - 12.0, 0)


func _build_arrow() -> void:
	_arrow = Node3D.new()
	add_child(_arrow)
	var m := Toon.make(Color(1.0, 0.85, 0.15), {"rim_strength": 0.3})
	var shaft := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.16, 0.05, 1.9)
	shaft.mesh = bm
	shaft.material_override = m
	shaft.position = Vector3(0, 0, -1.25)
	_arrow.add_child(shaft)
	var head := MeshInstance3D.new()
	var pr := PrismMesh.new()
	pr.size = Vector3(0.7, 0.6, 0.06)
	head.mesh = pr
	head.material_override = m
	head.rotation.x = -PI * 0.5
	head.position = Vector3(0, 0, -2.45)
	_arrow.add_child(head)
	_arrow.visible = false


# ================================================================ 참가자
func _entries() -> Array:
	var entries: Array = []
	teams = int(online_match.get("teams", 0)) if is_online_match() else 0
	if is_online_match() and teams >= 2:
		var size := int(online_match.get("team_size", 0))
		var bot_n := 0
		for t in teams:
			var n := 0
			for m in online_match.members:
				if int(m.get("team", 0)) == t:
					entries.append({"peer": int(m.id), "name": String(m.nick), "team": t})
					n += 1
			while n < size:
				bot_n += 1
				entries.append({"peer": 0, "name": "Bot %d" % bot_n, "team": t})
				n += 1
	elif is_online_match():
		for m in online_match.members:
			entries.append({"peer": int(m.id), "name": String(m.nick)})
		var total_slots: int = int(online_match.max) if online_match.bot_fill else online_match.members.size()
		for b in range(maxi(total_slots - entries.size(), 0)):
			entries.append({"peer": 0, "name": "Bot %d" % (b + 1)})
	else:
		entries.append({"peer": 0, "name": "나"})
		for b in bot_count:
			entries.append({"peer": 0, "name": "Bot %d" % (b + 1)})
	return entries


func _spawn_players(entries: Array) -> void:
	var my_id := int(online_match.get("my_id", 0))
	for i in entries.size():
		var e: Dictionary = entries[i]
		var f := Fighter.new()
		f.game = self
		f.slot = i
		f.peer_id = e.peer
		f.display_name = e.name
		f.team = int(e.get("team", -1))
		f.is_human = false
		f.remote = true                  # 골프에선 캐릭터는 공 옆에 서 있는 인형 (움직임은 이 스크립트가 정함)
		f.net_on_floor = true
		var mine := (net_role == NetRole.OFFLINE and i == 0) or (net_role == NetRole.CLIENT and int(e.peer) == my_id)
		if mine:
			me = i
		if net_role == NetRole.SERVER and int(e.peer) != 0:
			_slot_of_peer[int(e.peer)] = i
		if f.team >= 0:
			f.body_color = Teams.color(f.team)
		else:
			f.body_color = Color(0.95, 0.95, 0.92) if mine else Fighter.SLOT_COLORS[i % Fighter.SLOT_COLORS.size()]
		f.look = i
		f.golf_mode = true
		add_child(f)
		f.collision_layer = 0
		f.collision_mask = 0
		fighters.append(f)
		if mine:
			human = f
			if f.name_tag:
				f.name_tag.visible = false
		if not is_server():
			_add_club(f)
		card[i] = []
		var b := Ball.new()
		b.slot = i
		_make_ball(b, f, mine)
		balls[i] = b
		var auto := mine and OS.get_environment("GOLF_AUTOPLAY") != "" and not is_online_match()   # 개발용: 나도 봇처럼
		if (int(e.peer) == 0 and not is_client() and not mine) or auto:
			_bot[i] = {"think": randf_range(1.0, 2.5), "deg": randf_range(1.5, 6.5), "pow": randf_range(0.05, 0.16), "aim_i": 0}


func _add_club(f: Fighter) -> void:
	if f.right_fore == null:
		return
	var m := Toon.make(Color(0.75, 0.76, 0.8), {"rim_strength": 0.3})
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 0.75
	shaft.mesh = cm
	shaft.material_override = m
	f.right_fore.add_child(shaft)
	shaft.position = Vector3(0.0, -0.5, 0.0)          # 손(-0.16)에서 아래팔 방향으로 곧게
	var head := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.24, 0.08, 0.09)
	head.mesh = bm
	head.material_override = Toon.make(Color(0.2, 0.2, 0.25), {"rim_strength": 0.2})
	f.right_fore.add_child(head)
	head.position = Vector3(-0.07, -0.88, 0.0)


func _make_ball(b: Ball, f: Fighter, mine: bool) -> void:
	if not is_client():
		var rb := RigidBody3D.new()
		rb.collision_layer = 8
		rb.collision_mask = 1
		rb.mass = 1.0
		rb.continuous_cd = true
		rb.can_sleep = false
		rb.gravity_scale = 1.3
		rb.angular_damp = 0.3
		var pm := PhysicsMaterial.new()
		pm.friction = 0.6
		pm.bounce = 0.35
		rb.physics_material_override = pm
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = BALL_R
		cs.shape = sh
		rb.add_child(cs)
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		rb.freeze = true
		add_child(rb)
		b.body = rb
	if is_server():
		return
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = BALL_R
	sm.height = BALL_R * 2.0
	mi.mesh = sm
	if mine:
		mi.material_override = Toon.make(Color(1, 1, 1), {"rim_strength": 0.5})
		# 내 공 표시 (위에 떠 있는 작은 화살표)
		var mk := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(0.35, 0.35, 0.05)
		mk.mesh = pr
		mk.material_override = Toon.make(Color(1.0, 0.85, 0.15), {"rim_strength": 0.3})
		mk.rotation.z = PI
		mk.position = Vector3(0, 0.75, 0)
		mi.add_child(mk)
	else:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(f.body_color, 0.6)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = m
	add_child(mi)
	b.mesh = mi


# ================================================================ 홀 진행
## 서버·오프라인·클라이언트 모두: 공을 티에 놓고 상태 초기화
func _start_hole_local(i: int) -> void:
	hole_i = i
	var h := hole()
	strokes.clear()
	done.clear()
	for slot in balls:
		var b: Ball = balls[slot]
		strokes[slot] = 0
		b.holed = false
		b.moving = false
		b.rest_t = 0.0
		b.roll_t = 0.0
		b.snaps.clear()
		var p := h.world(_tee_spot(h, int(slot)))
		b.pos = p
		b.last = p
		if b.body:
			b.body.freeze = true
			b.body.global_position = p
			b.body.linear_velocity = Vector3.ZERO
		if b.mesh:
			b.mesh.visible = true
			b.mesh.global_position = p
			b.mesh.scale = Vector3.ONE
		if left.has(slot):
			done[slot] = true
			strokes[slot] = h.par + MAX_OVER
	var first: Vector3 = h.world((h.aims[0][0] if not h.aims.is_empty() else h.cup))
	var mine: Vector3 = h.world(h.tee)
	aim_yaw = _yaw_to(mine, first)
	overview = false
	loft = 0.0
	cam_pitch = 0.45
	charging = false
	charge = 0.0
	_cam_pos = Vector3.ZERO
	for slot in _bot:
		_bot[slot].aim_i = 0
		_bot[slot].think = randf_range(1.5, 3.0)


func _tee_spot(h: Holes.Hole, slot: int) -> Vector3:
	# 티 위에 두 줄 (공끼리는 안 부딪히지만 캐릭터가 겹쳐 보이지 않게)
	var col := slot % 6
	var row := slot / 6
	return h.tee + Vector3((col - 2.5) * 0.75, BALL_R + 0.02, row * 0.75)


static func _yaw_to(a: Vector3, b: Vector3) -> float:
	var d := b - a
	return atan2(-d.x, -d.z)


static func yaw_dir(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


func hole_time_left() -> float:
	if hole_start_t < 0.0:
		return HOLE_TIME
	return maxf(hole_end_t - net_now(), 0.0)


func in_break() -> bool:
	return break_until > 0.0


func can_shoot(slot: int) -> bool:
	if not is_playing() or in_break() or hole_start_t < 0.0 or net_now() < hole_start_t or done.has(slot):
		return false
	var b: Ball = balls.get(slot)
	return b != null and not b.moving and not b.holed


# ================================================================ 치기
func _speed_of(power: float) -> float:
	return lerpf(MIN_SPEED, MAX_SPEED, clampf(power, 0.0, 1.0))


static func shot_velocity(yaw: float, loft_deg: float, speed: float) -> Vector3:
	var a := deg_to_rad(clampf(loft_deg, 0.0, MAX_LOFT))
	return yaw_dir(yaw) * cos(a) * speed + Vector3.UP * sin(a) * speed


## 서버·오프라인: 실제로 치기
func _shoot(slot: int, yaw: float, power: float, loft_deg: float = 0.0) -> void:
	if not can_shoot(slot):
		return
	var b: Ball = balls[slot]
	strokes[slot] = int(strokes[slot]) + 1
	b.last = b.body.global_position
	b.body.freeze = false
	b.body.linear_velocity = shot_velocity(yaw, loft_deg, _speed_of(power))
	b.body.angular_velocity = Vector3.ZERO
	b.moving = true
	b.rest_t = 0.0
	b.roll_t = 0.0
	if is_server():
		broadcast(["shot", slot, yaw, power, strokes[slot], loft_deg])
	_on_shot(slot, yaw, power)


## 연출 (모든 기기): 휘두르기 + 딱 소리
func _on_shot(slot: int, yaw: float, power: float) -> void:
	if is_server():
		return
	var f: Fighter = fighters[slot]
	f.rotation.y = yaw - PI * 0.5
	# 백스윙(다른 사람은 여기서 들어 올림) → 빠르게 휘둘러 마무리 → 천천히 제자리
	var tw := f.create_tween()
	if slot != me:
		tw.tween_property(f, "golf_swing", -0.4 - power * 0.6, 0.35).set_trans(Tween.TRANS_SINE)
	tw.tween_property(f, "golf_swing", 0.9, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(0.35)
	tw.tween_property(f, "golf_swing", 0.0, 0.6).set_trans(Tween.TRANS_SINE)
	var p: Vector3 = (balls[slot] as Ball).pos
	if slot == me:
		Sfx.play("golf_putt", -2.0 + power * 3.0, 0.9 + power * 0.25)
	else:
		Sfx.play_at("golf_putt", p, self, -6.0)


# ================================================================ 공 물리 (서버·오프라인)
func _step_balls(dt: float) -> void:
	var h := hole()
	var space := get_world_3d().direct_space_state
	for slot in balls:
		var b: Ball = balls[slot]
		if b.body == null or not b.moving:
			continue
		var rb := b.body
		b.roll_t += dt
		var p := rb.global_position
		# 발밑 바닥 종류
		var q := PhysicsRayQueryParameters3D.create(p, p + Vector3(0, -BALL_R - 0.15, 0), 1)
		var hit := space.intersect_ray(q)
		var grounded := not hit.is_empty()
		var surf := "grass"
		if grounded and hit.collider and (hit.collider as Object).has_meta(&"surf"):
			surf = String((hit.collider as Object).get_meta(&"surf"))
		rb.linear_damp = float(DAMP.get(surf, 0.5)) if grounded else AIR_DAMP
		# 도는 원판 위면 원판이 실어 나르는 속도를 빼고 멈췄는지 봄
		var plat := Vector3.ZERO
		if grounded and hit.collider and (hit.collider as Object).has_meta(&"spin_w"):
			var pc: Node3D = hit.collider
			var r := p - pc.global_position
			plat = Vector3(0, float(pc.get_meta(&"spin_w")), 0).cross(Vector3(r.x, 0, r.z))
		var l := h.local(p)
		# 가속판
		var bd := h.boost_at(l)
		if bd != Vector3.ZERO and grounded:
			var v := rb.linear_velocity
			var along := v.dot(bd)
			if along < 15.0:
				rb.linear_velocity = v + bd * (15.0 - along)
			if not is_server() and b.rest_t == 0.0:
				Sfx.play_at("race_boing", p, self, -6.0)
		# 홀컵: 가까우면 살짝 끌려가고, 느리게 지나가면 쏙
		var to_cup := h.cup - l
		var flat := Vector2(to_cup.x, to_cup.z).length()
		var spd := (rb.linear_velocity - plat).length()
		if grounded and absf(to_cup.y) < 0.5:
			if flat < 0.9 and spd < CUP_MAX_SPEED:
				var pull := Vector3(to_cup.x, 0, to_cup.z).normalized() * (0.9 - flat) * 3.5 * dt
				rb.linear_velocity += h.global_transform.basis * pull
			if flat < CUP_R - 0.05 and spd < CUP_MAX_SPEED:
				_holed(int(slot))
				continue
		# 빠짐
		if l.y < h.floor_limit() or b.roll_t > MAX_ROLL_TIME * 2.0:
			_out_of_bounds(int(slot))
			continue
		# 멈춤
		if grounded and spd < REST_SPEED:
			b.rest_t += dt
			if b.rest_t >= REST_TIME:
				_rest(int(slot))
		else:
			b.rest_t = 0.0
			if b.roll_t > MAX_ROLL_TIME and grounded:
				_rest(int(slot))


func _rest(slot: int) -> void:
	var b: Ball = balls[slot]
	b.moving = false
	b.body.freeze = true
	b.body.linear_velocity = Vector3.ZERO
	_check_cap(slot)


## 최대 타수에 닿으면 이번 홀 끝
func _check_cap(slot: int) -> void:
	if done.has(slot):
		return
	if int(strokes[slot]) >= hole().par + MAX_OVER:
		_finish_slot(slot, hole().par + MAX_OVER, "cap")


func _holed(slot: int) -> void:
	var b: Ball = balls[slot]
	b.moving = false
	b.holed = true
	b.body.freeze = true
	b.body.global_position = hole().world(hole().cup) + Vector3(0, -0.6, 0)
	_finish_slot(slot, int(strokes[slot]), "in")


func _out_of_bounds(slot: int) -> void:
	var b: Ball = balls[slot]
	b.moving = false
	b.body.freeze = true
	b.body.linear_velocity = Vector3.ZERO
	b.body.global_position = b.last
	strokes[slot] = int(strokes[slot]) + 1
	if is_server():
		broadcast(["ob", slot, strokes[slot]])
	_on_ob(slot)
	_check_cap(slot)


func _on_ob(slot: int) -> void:
	if is_server():
		return
	if slot == me:
		_big("빠졌어요! +1", Color(0.6, 0.85, 1.0))
		Sfx.play("race_splash")
	var f: Fighter = fighters[slot]
	_feed("%s 공이 빠졌어요 (+1)" % f.display_name, Color(0.7, 0.85, 1.0))


## 이번 홀 끝 (서버·오프라인이 정하고 알림)
func _finish_slot(slot: int, score: int, why: String) -> void:
	if done.has(slot):
		return
	done[slot] = true
	strokes[slot] = score
	if is_server():
		broadcast(["in", slot, score, why])
	_on_finish_slot(slot, score, why)


func _on_finish_slot(slot: int, score: int, why: String) -> void:
	if is_server():
		return
	var f: Fighter = fighters[slot]
	var b: Ball = balls[slot]
	var label := score_name(score, hole().par)
	if why == "in":
		var cup_w := hole().world(hole().cup)
		_burst(cup_w + Vector3(0, 0.4, 0), 50 if score > 1 else 140, 6.0 if score > 1 else 10.0)
		if b.mesh:
			var tw := b.mesh.create_tween()
			tw.tween_property(b.mesh, "global_position", cup_w + Vector3(0, 0.05, 0), 0.12)
			tw.tween_property(b.mesh, "scale", Vector3.ONE * 0.01, 0.2)
		if slot == me:
			_big(label + "!", Color(1.0, 0.85, 0.2) if score <= hole().par else Color(0.8, 0.95, 1.0))
			Sfx.play("golf_cup")
			if score == 1:
				Sfx.play("race_finish")
			f.voice("win")
		else:
			Sfx.play_at("golf_cup", cup_w, self, -4.0)
		_feed("%s %s (%d타)" % [f.display_name, label, score], Color(1.0, 0.9, 0.4) if slot == me else Color(0.6, 1.0, 0.65))
	else:
		if slot == me:
			_big("%d타로 마무리" % score, Color(0.85, 0.85, 0.9))
		_feed("%s %d타 (%s)" % [f.display_name, score, "최대 타수" if why == "cap" else "시간 끝"], Color(0.85, 0.85, 0.9))


static func score_name(score: int, par: int) -> String:
	if score == 1:
		return "홀인원"
	match score - par:
		-3:
			return "알바트로스"
		-2:
			return "이글"
		-1:
			return "버디"
		0:
			return "파"
		1:
			return "보기"
		2:
			return "더블 보기"
	return "%d타" % score


## 홀 끝 판정 (서버·오프라인)
func _check_hole_end() -> void:
	if in_break() or hole_start_t < 0.0:
		return
	var all := true
	for slot in balls:
		if not done.has(slot):
			all = false
	var now := net_now()
	if not all and now < hole_end_t:
		return
	# 시간 끝: 못 넣은 사람은 지금 타수 +2 (최대 파+MAX_OVER)
	for slot in balls:
		if not done.has(slot):
			var b: Ball = balls[slot]
			if b.body:
				b.moving = false
				b.body.freeze = true
			_finish_slot(int(slot), mini(int(strokes[slot]) + 2, hole().par + MAX_OVER), "time")
	var col: Array = []
	for slot in fighters.size():
		col.append(int(strokes.get(slot, hole().par + MAX_OVER)))
	_record_hole(hole_i, col)
	break_until = now + BREAK_TIME
	if is_server():
		broadcast(["hres", hole_i, col, break_until])


func _record_hole(i: int, col: Array) -> void:
	for slot in col.size():
		var c: Array = card[slot]
		while c.size() <= i:
			c.append(0)
		c[i] = int(col[slot])


func total(slot: int) -> int:
	var s := 0
	for v in card.get(slot, []):
		s += int(v)
	return s


## 지금까지 친 홀 기준 파 대비 (+3, -1 …)
func vs_par(slot: int) -> int:
	return total(slot) - par_total((card.get(slot, []) as Array).size())


func _next_hole_or_end() -> void:
	break_until = -1.0
	if hole_i + 1 >= holes.size():
		_end_match()
		return
	var now := net_now()
	_start_hole_local(hole_i + 1)
	hole_start_t = now + 0.5
	hole_end_t = hole_start_t + HOLE_TIME
	if is_server():
		broadcast(["hole", hole_i, hole_start_t, hole_end_t])


func _end_match() -> void:
	if _ended:
		return
	_ended = true
	state = State.ENDED
	state_time = 0.0
	var places := _placements()
	winner_text = _winner_text(places)
	_human_result()
	if is_server():
		broadcast(["end", winner_text])
		print("[server] 경기 종료 #%d %s" % [room_id(), winner_text])
		report_result(places)


func _human_result() -> void:
	if me < 0:
		return
	var d := vs_par(me)
	human_result = "내 기록 %d타 (%s)" % [total(me), ("파" if d == 0 else ("%+d" % d))]


# ================================================================ 순위
func _placements() -> Array:
	if teams >= 2:
		return _team_placements()
	return _solo_placements()


## 개인 순위 (개인전 순위 = 팀전에서도 '누가 잘했나' 보여 주는 데 씀)
func _solo_placements() -> Array:
	var order := fighters.duplicate()
	order.sort_custom(func(a: Fighter, b: Fighter): return total(a.slot) < total(b.slot))
	var out := []
	var rank := 0
	var prev := -1
	for i in order.size():
		var f: Fighter = order[i]
		var s := total(f.slot)
		if i == 0 or s != prev:
			rank = i + 1
		prev = s
		out.append({"rank": rank, "members": [participant(f)], "team": ""})
	return out


func team_totals() -> Dictionary:
	var out := {}
	for f in fighters:
		out[f.team] = int(out.get(f.team, 0)) + total(f.slot)
	return out


func _team_placements() -> Array:
	var tot := team_totals()
	var members := {}
	for f in fighters:
		if not members.has(f.team):
			members[f.team] = []
		members[f.team].append(participant(f))
	var order: Array = tot.keys()
	order.sort_custom(func(a, b): return int(tot[a]) < int(tot[b]))
	var out := []
	var rank := 0
	var prev := -1
	for i in order.size():
		var tm: int = order[i]
		if i == 0 or int(tot[tm]) != prev:
			rank = i + 1
		prev = int(tot[tm])
		out.append({"rank": rank, "members": members[tm], "team": Teams.team_name(tm), "score": int(tot[tm])})
	return out


func _winner_text(places: Array) -> String:
	if places.is_empty():
		return ""
	var first: Dictionary = places[0]
	if teams >= 2:
		return "%s 승리! (%d타)" % [String(first.team), int(first.get("score", 0))]
	var f: Fighter = null
	for x in fighters:
		if participant(x).key == first.members[0].key:
			f = x
	return "%s 1등! (%d타)" % [String(first.members[0].name), total(f.slot) if f else 0]


## 지금 순위 (총 타수 → 같으면 이번 홀까지 덜 친 순)
func standings() -> Array:
	var order := fighters.duplicate()
	order.sort_custom(func(a: Fighter, b: Fighter): return total(a.slot) < total(b.slot))
	return order


# ================================================================ 봇 (서버·오프라인)
func _bots_think(dt: float) -> void:
	for slot in _bot:
		if not can_shoot(int(slot)):
			continue
		var bt: Dictionary = _bot[slot]
		bt.think = float(bt.think) - dt
		if float(bt.think) > 0.0:
			continue
		bt.think = randf_range(0.8, 1.8)
		var h := hole()
		var b: Ball = balls[slot]
		var p := h.local(b.body.global_position)
		# 지나간 노림점은 건너뜀 (노림점이 컵보다 멀면 다음 것으로)
		var ai := int(bt.aim_i)
		while ai < h.aims.size() - 1 and Vector2(p.x - h.aims[ai][0].x, p.z - h.aims[ai][0].z).length() < 2.5:
			ai += 1
		bt.aim_i = ai
		var tgt: Vector3 = h.aims[ai][0]
		var spd := float(h.aims[ai][1])
		var lf := float(h.aims[ai][2]) if (h.aims[ai] as Array).size() > 2 else 0.0
		var d := Vector2(tgt.x - p.x, tgt.z - p.z).length()
		if lf > 0.0 and d < 4.0 and absf(tgt.y - p.y) < 0.5:
			lf = 0.0                          # 가까우면 굴려서
		if spd <= 0.0 or d < 12.0:          # 정해 둔 힘(점프대 등)은 멀리서 칠 때만
			var extra := 0.6 if ai == h.aims.size() - 1 and lf <= 0.0 else 0.0
			spd = solve_speed(d + extra, tgt.y - p.y, lf)
		spd *= 1.0 + randf_range(-1.0, 1.0) * float(bt.pow)
		var yaw := _yaw_to(h.world(p), h.world(tgt)) + deg_to_rad(randf_range(-1.0, 1.0) * float(bt.deg))
		var power := clampf((spd - MIN_SPEED) / (MAX_SPEED - MIN_SPEED), 0.0, 1.0)
		# 미끄러지는 벽·풍차: 지나갈 틈이 날 때까지 기다림 (조금씩 다시 봄)
		if not h.path_clear(p, tgt, net_now(), _speed_of(power)) and float(bt.get("waited", 0.0)) < 8.0:
			bt.waited = float(bt.get("waited", 0.0)) + 0.1
			bt.think = 0.1
			continue
		bt.waited = 0.0
		_shoot(int(slot), yaw, power, lf)


## 봇: 띄우는 각도 lf 로 가로 거리 d(높이 차 dh) 를 가려면 처음 속도가 얼마인가
## 굴릴 땐 굴러가는 거리, 띄울 땐 떨어지는 곳까지의 거리 (노림점을 떨어질 곳으로 찍어 둠)
static func predict_dist(v: float, dh: float, lf: float) -> float:
	var a := deg_to_rad(lf)
	var vh := v * cos(a)
	var vv := v * sin(a)
	if lf <= 0.5:
		return vh * ROLL_K
	var disc := vv * vv - 2.0 * GRAV * dh
	if disc < 0.0:
		return 0.0
	var tt := (vv + sqrt(disc)) / GRAV
	return vh * tt                        # 띄울 땐 노림점 = 떨어질 곳 (그 뒤 조금 굴러감)


static func solve_speed(d: float, dh: float, lf: float) -> float:
	var lo := MIN_SPEED
	var hi := MAX_SPEED
	for i in 24:
		var mid := (lo + hi) * 0.5
		if predict_dist(mid, dh, lf) < d:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5


const ROLL_K := 1.28                ## 잔디에서 굴러간 거리 / 처음 속도 (헤드리스 테스트로 맞춤)


# ================================================================ 내 입력
func _unhandled_input(event: InputEvent) -> void:
	super._unhandled_input(event)
	if me < 0 or state == State.ENDED:
		return
	# 시점: 다른 게임과 같이 마우스를 화면에 가둔 채 움직이면 돎 (커서 숨김). 왼쪽 클릭 = 다시 가두기, Esc = 풀기
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var mm := event as InputEventMouseMotion
	if mm and captured and not Fighter.touch_device():
		_orbit(mm.relative * Settings.mouse_sensitivity())
	var mb := event as InputEventMouseButton
	if mb and mb.device != InputEvent.DEVICE_ID_EMULATION:      # 터치로 흉내 낸 마우스 누름은 무시 (치기는 화면 버튼으로)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and not captured and not Fighter.touch_device() and not Settings.popup_open:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED      # 커서가 보일 때 첫 클릭 = 다시 가두기 (치기 아님)
				get_viewport().set_input_as_handled()
			elif captured and not Fighter.touch_device():
				# 왼쪽 클릭 = Space 와 같이 누르고 있다 떼면 치기
				if mb.pressed:
					begin_charge()
				else:
					release_charge()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom = clampf(_zoom - 0.6, 3.5, 14.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom = clampf(_zoom + 0.6, 3.5, 14.0)
	_pinch_input(event)
	var st := event as InputEventScreenDrag
	if st and not Settings.popup_open and _pinch.size() < 2:
		_orbit(st.relative * Settings.touch_sensitivity() * 1.4)
	var k := event as InputEventKey
	if k and not k.echo:
		if k.keycode == KEY_SPACE:
			if k.pressed:
				begin_charge()
			else:
				release_charge()
		elif k.pressed and (k.keycode == KEY_V or k.keycode == KEY_TAB):
			overview = not overview
		elif k.pressed and (k.keycode == KEY_Q or k.keycode == KEY_ESCAPE):
			charging = false
			charge = 0.0
			if k.keycode == KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


var _zoom := 6.5
var _pinch := {}                    # 버튼이 아닌 곳에 닿은 손가락 index -> 위치
var _pinch_d0 := 0.0                # 두 손가락을 댄 순간 거리(px) (0 = 아직 시작 안 함)
var _pinch_zoom0 := 6.5


## 터치: 버튼이 아닌 곳에 두 손가락 → 벌리면 다가가고(확대) 오므리면 멀어짐 (휠과 같은 범위). 그동안 시점 회전 멈춤
func _pinch_input(event: InputEvent) -> void:
	var t := event as InputEventScreenTouch
	if t:
		if t.pressed:
			for c in get_tree().get_nodes_in_group("touch_block"):
				if c is Control and (c as Control).is_visible_in_tree() and (c as Control).get_global_rect().grow(8).has_point(t.position):
					return
			_pinch[t.index] = t.position
		else:
			_pinch.erase(t.index)
		_pinch_d0 = 0.0
		return
	var d := event as InputEventScreenDrag
	if d == null or not _pinch.has(d.index):
		return
	_pinch[d.index] = d.position
	if _pinch.size() < 2:
		return
	var ps: Array = _pinch.values()
	var dist := maxf((ps[0] as Vector2).distance_to(ps[1]), 1.0)
	if _pinch_d0 <= 0.0:
		_pinch_d0 = maxf(dist, 20.0)
		_pinch_zoom0 = _zoom
		return
	_zoom = clampf(_pinch_zoom0 * _pinch_d0 / dist, 3.5, 14.0)


## 카메라 돌리기 (가로 = 방향, 세로 = 내려다보는 각도). 칠 방향은 카메라가 보는 쪽
func _orbit(rel: Vector2) -> void:
	if charging:
		view_yaw_off -= rel.x           # 치려고 누르고 있는 동안: 둘러보기만 (방향·각도는 누를 때 그대로)
	else:
		aim_yaw -= rel.x
	var inv := -1.0 if Settings.get_b("invert_y") else 1.0
	cam_pitch = clampf(cam_pitch + rel.y * inv, 0.05, 1.35)


## 띄우는 각도 바꾸기 (dir_dt: +1 이면 1초에 LOFT_RATE 도)
func nudge_loft(dir_dt: float) -> void:
	if dir_dt != 0.0 and not charging:
		loft = clampf(loft + dir_dt * LOFT_RATE, 0.0, MAX_LOFT)


func begin_charge() -> void:
	if me >= 0 and can_shoot(me) and not Settings.popup_open:
		charging = true
		charge = 0.0


func release_charge() -> void:
	if not charging:
		return
	charging = false
	if charge < 0.03 or not can_shoot(me):
		charge = 0.0
		return
	var p := charge
	charge = 0.0
	if is_client():
		send_to_server(["shot", hole_i, aim_yaw, p, loft])
		_on_shot(me, aim_yaw, p)            # 휘두르는 건 바로 (공은 서버가 굴림)
		(balls[me] as Ball).moving = true   # 서버 답이 올 때까지 다시 못 치게
	else:
		_shoot(me, aim_yaw, p, loft)


# ================================================================ 진행
func _physics_process(delta: float) -> void:
	var now := net_now()
	for h in holes:
		h.update(now)
	match net_role:
		NetRole.SERVER:
			_server_tick(delta)
			return
		NetRole.CLIENT:
			_client_tick(delta)
			return
	state_time += delta
	match state:
		State.COUNTDOWN:
			if state_time >= countdown_time:
				state = State.PLAYING
				state_time = 0.0
				play_start_t = now
				hole_start_t = now
				hole_end_t = now + HOLE_TIME
		State.PLAYING:
			_step_balls(delta)
			_bots_think(delta)
			if in_break():
				if now >= break_until:
					_next_hole_or_end()
			else:
				_check_hole_end()
	for slot in balls:
		var b: Ball = balls[slot]
		if b.body:
			b.pos = b.body.global_position


func _process(delta: float) -> void:
	if is_server() or holes.is_empty():
		return
	var now := net_now()
	for h in holes:
		h.update(now)
	if me >= 0 and not Fighter.touch_device() and not Settings.popup_open:
		var turn := 0.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			turn += 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			turn -= 1.0
		if charging:
			view_yaw_off += turn * delta * 1.4      # 누르고 있는 동안엔 둘러보기만
		else:
			aim_yaw += turn * delta * 1.4
		var up := 0.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			up += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			up -= 1.0
		nudge_loft(up * delta)
	if charging:
		charge = minf(charge + delta / CHARGE_TIME, 1.0)
		if me >= 0:
			fighters[me].golf_swing = -charge * 0.9
	if is_client():
		_interp_balls(now)
	for slot in balls:
		var b: Ball = balls[slot]
		if b.mesh and not b.holed:
			b.mesh.global_position = b.pos
	_place_fighters()
	_update_camera(delta)
	_update_arrow()


## 캐릭터는 공 왼쪽 뒤에 서서 칠 방향을 봄 (공이 굴러가는 동안은 그 자리에서 지켜봄)
## 내가 칠 차례면 내 공 가까이 있는 남의 캐릭터는 숨김 (티에 모여 있어 공·화살표를 가리지 않게)
func _place_fighters() -> void:
	var h := hole()
	var my_ball: Ball = balls.get(me)
	var aiming := my_ball != null and can_shoot(me) and not overview
	for slot in balls:
		var b: Ball = balls[slot]
		var f: Fighter = fighters[slot]
		f.velocity = Vector3.ZERO
		f.visible = not (aiming and slot != me and f.global_position.distance_to(my_ball.pos) < 3.2)
		if b.moving or b.holed:
			continue
		var yaw := aim_yaw if slot == me else _yaw_to(b.pos, h.world(h.cup))
		var d := yaw_dir(yaw)
		# 칠 쪽을 왼쪽에 두고 공을 마주 보며 옆으로 섬 (오른손잡이 골퍼)
		f.rotation.y = yaw - PI * 0.5
		f.global_position = b.pos - yaw_dir(yaw - PI * 0.5) * 0.78 + Vector3(0, -BALL_R, 0)


func _update_arrow() -> void:
	if _arrow == null:
		return
	var show := me >= 0 and can_shoot(me) and not overview
	_arrow.visible = show
	if show:
		var b: Ball = balls[me]
		_arrow.global_position = b.pos + Vector3(0, -BALL_R + 0.04, 0)
		_arrow.rotation = Vector3(deg_to_rad(loft), aim_yaw, 0)
		var s := 1.0 + charge * 0.35
		_arrow.scale = Vector3(1, 1, s)


## 카메라: 공(또는 홀 가운데)을 중심으로 자유롭게 도는 궤도 카메라. 가로 각도 = 칠 방향, 세로 각도 = cam_pitch, 휠 = 거리
func _update_camera(delta: float) -> void:
	if _cam == null:
		return
	var h := hole()
	var target: Vector3
	var dist := _zoom
	var my_ball: Ball = balls.get(me)
	if overview or my_ball == null or my_ball.holed or done.has(me) or in_break() or state == State.ENDED:
		target = h.world((h.tee + h.cup) * 0.5)
		dist = maxf(h.tee.distance_to(h.cup), 14.0) * 1.15 * (_zoom / 6.5)
	elif my_ball.moving:
		target = my_ball.pos + Vector3(0, 0.5, 0)
		dist = _zoom + 1.5
	else:
		target = my_ball.pos + Vector3(0, 0.6, 0)
	if _cam_pos == Vector3.ZERO:
		_cam_look = target
	_cam_look = _cam_look.lerp(target, clampf(delta * 6.0, 0.0, 1.0))
	_cam_dist = lerpf(_cam_dist if _cam_dist > 0.0 else dist, dist, clampf(delta * 4.0, 0.0, 1.0))
	var pitch := clampf(cam_pitch, 0.05, 1.35)
	if not charging and view_yaw_off != 0.0:
		view_yaw_off = lerpf(view_yaw_off, 0.0, clampf(delta * 6.0, 0.0, 1.0))     # 떼면 칠 방향 뒤로 돌아옴
		if absf(view_yaw_off) < 0.002:
			view_yaw_off = 0.0
	var back := -yaw_dir(aim_yaw + view_yaw_off)
	_cam_pos = _cam_look + back * cos(pitch) * _cam_dist + Vector3.UP * sin(pitch) * _cam_dist
	_cam.global_position = _cam_pos
	_cam.look_at(_cam_look, Vector3.UP)


var _cam_dist := 0.0


# ================================================================ 연출
func _big(text: String, col: Color) -> void:
	big_text = text
	big_col = col
	big_t = Time.get_ticks_msec() / 1000.0


func _feed(text: String, color: Color) -> void:
	feed.append({"text": text, "color": color, "time": Time.get_ticks_msec() / 1000.0})
	if feed.size() > 5:
		feed.pop_front()


## 미리 데우기 (PartyGame.warm_up): 홀인 꽃가루
func _warm_fx(holder: Node3D) -> void:
	_burst(holder.global_position, 12, 2.0)


func _burst(p: Vector3, amount: int, speed: float) -> void:
	if _confetti_mat == null:
		_confetti_mat = StandardMaterial3D.new()
		_confetti_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_confetti_mat.vertex_color_use_as_albedo = true
		_confetti_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ps := CPUParticles3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.16, 0.1)
	qm.material = _confetti_mat
	ps.mesh = qm
	ps.amount = amount
	ps.one_shot = true
	ps.explosiveness = 0.95
	ps.lifetime = 1.4
	ps.direction = Vector3.UP
	ps.spread = 35.0
	ps.initial_velocity_min = speed * 0.5
	ps.initial_velocity_max = speed
	ps.gravity = Vector3(0, -9.0, 0)
	ps.damping_min = 1.0
	ps.damping_max = 2.5
	ps.angular_velocity_min = -360.0
	ps.angular_velocity_max = 360.0
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1, 0.3, 0.35), Color(1, 0.85, 0.2), Color(0.35, 0.9, 0.5), Color(0.35, 0.65, 1.0), Color(0.85, 0.45, 1.0)])
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	grad.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	ps.color_initial_ramp = grad
	add_child(ps)
	ps.global_position = p
	ps.emitting = true
	get_tree().create_timer(2.0).timeout.connect(ps.queue_free)


# ================================================================ 서버
func _server_tick(delta: float) -> void:
	var now := net_now()
	match state:
		State.COUNTDOWN:
			if play_start_t < 0.0:
				_wait_time += delta
				if _all_loaded() or _wait_time > LOAD_WAIT_MAX:
					play_start_t = now + countdown_time
					hole_start_t = play_start_t
					hole_end_t = hole_start_t + HOLE_TIME
					broadcast(["start", play_start_t, hole_end_t])
			elif now >= play_start_t:
				state = State.PLAYING
				state_time = 0.0
		State.PLAYING:
			state_time += delta
			_step_balls(delta)
			_bots_think(delta)
			if in_break():
				if now >= break_until:
					_next_hole_or_end()
			else:
				_check_hole_end()
		State.ENDED:
			state_time += delta
	if play_start_t < 0.0:
		return
	_snap_timer -= delta
	if _snap_timer <= 0.0:
		_snap_timer += 1.0 / SNAPSHOT_HZ
		var data := PackedFloat32Array()
		for slot in balls:
			var b: Ball = balls[slot]
			var p := b.body.global_position
			data.append_array([float(slot), p.x, p.y, p.z, (1.0 if b.moving else 0.0) + (2.0 if b.holed else 0.0)])
		broadcast(["bs", now, data], false)


func _all_loaded() -> bool:
	for m in online_match.members:
		var pid := int(m.id)
		if not _loaded.has(pid) and Net._peer_alive(pid):
			return false
	return true


func on_client_message(pid: int, msg: Array) -> void:
	if msg.is_empty():
		return
	var slot := int(_slot_of_peer.get(pid, -1))
	match String(msg[0]):
		"loaded":
			_loaded[pid] = true
		"shot":
			if slot >= 0 and msg.size() >= 4 and int(msg[1]) == hole_i:
				var lf := float(msg[4]) if msg.size() >= 5 else 0.0
				_shoot(slot, float(msg[2]), clampf(float(msg[3]), 0.0, 1.0), lf)


func on_player_left(pid: int) -> void:
	if not _slot_of_peer.has(pid):
		return
	var slot := int(_slot_of_peer[pid])
	var f: Fighter = fighters[slot]
	_slot_of_peer.erase(pid)
	if teams >= 2:
		# 팀전: 봇이 이어서 침
		f.peer_id = 0
		f.display_name = "Bot (%s)" % f.display_name
		_bot[slot] = {"think": 2.0, "deg": 4.0, "pow": 0.1, "aim_i": 0}
		broadcast(["takeover", slot, f.display_name])
		return
	left[slot] = true
	if not done.has(slot):
		_finish_slot(slot, hole().par + MAX_OVER, "cap")
	broadcast(["left", slot])


# ================================================================ 클라이언트
func _client_tick(delta: float) -> void:
	var now := net_now()
	match state:
		State.COUNTDOWN:
			if play_start_t > 0.0:
				state_time = clampf(countdown_time - (play_start_t - now), 0.0, countdown_time)
				if now >= play_start_t:
					state = State.PLAYING
					state_time = 0.0
			else:
				state_time = 0.0
		_:
			state_time += delta


func _interp_balls(now: float) -> void:
	var rt := now - 0.12
	for slot in balls:
		var b: Ball = balls[slot]
		var s: Array = b.snaps
		if s.is_empty():
			continue
		while s.size() > 2 and float(s[1][0]) <= rt:
			s.pop_front()
		if s.size() >= 2 and float(s[0][0]) <= rt:
			var a: Array = s[0]
			var c: Array = s[1]
			var u := clampf((rt - float(a[0])) / maxf(float(c[0]) - float(a[0]), 0.001), 0.0, 1.0)
			b.pos = (a[1] as Vector3).lerp(c[1], u)
		else:
			b.pos = s[0][1]


func on_server_message(msg: Array) -> void:
	if msg.is_empty():
		return
	match String(msg[0]):
		"start":
			play_start_t = float(msg[1])
			hole_start_t = play_start_t
			hole_end_t = float(msg[2])
		"bs":
			var t := float(msg[1])
			var data: PackedFloat32Array = msg[2]
			var i := 0
			while i + 4 < data.size():
				var slot := int(data[i])
				if balls.has(slot):
					var b: Ball = balls[slot]
					var p := Vector3(data[i + 1], data[i + 2], data[i + 3])
					var fl := int(data[i + 4])
					if b.snaps.is_empty() and not b.moving:
						b.pos = p
					b.snaps.append([t, p])
					if b.snaps.size() > 30:
						b.snaps.pop_front()
					var mv := fl & 1 == 1
					if not mv and b.moving and slot == me and (b.snaps.size() < 3):
						pass
					b.moving = mv
				i += 5
		"shot":
			var slot := int(msg[1])
			strokes[slot] = int(msg[4])
			if balls.has(slot):
				(balls[slot] as Ball).moving = true
			if slot != me:
				_on_shot(slot, float(msg[2]), float(msg[3]))
		"ob":
			strokes[int(msg[1])] = int(msg[2])
			_on_ob(int(msg[1]))
		"in":
			var slot := int(msg[1])
			done[slot] = true
			strokes[slot] = int(msg[2])
			if String(msg[3]) == "in" and balls.has(slot):
				(balls[slot] as Ball).holed = true
			_on_finish_slot(slot, int(msg[2]), String(msg[3]))
		"hres":
			_record_hole(int(msg[1]), msg[2])
			break_until = float(msg[3])
		"hole":
			break_until = -1.0
			_start_hole_local(int(msg[1]))
			hole_start_t = float(msg[2])
			hole_end_t = float(msg[3])
		"left":
			left[int(msg[1])] = true
		"takeover":
			var tf: Fighter = fighters[int(msg[1])] if int(msg[1]) < fighters.size() else null
			if tf:
				tf.display_name = String(msg[2])
				if tf.name_tag:
					tf.name_tag.text = tf.display_name
		"end":
			state = State.ENDED
			state_time = 0.0
			winner_text = String(msg[1])
			_ended = true
			break_until = -1.0
			_human_result()


func _on_net_disconnected() -> void:
	_feed("서버와 연결이 끊어졌습니다", Color(1.0, 0.5, 0.45))
	get_tree().create_timer(2.0).timeout.connect(func():
		if is_inside_tree():
			leave_to_menu())


func _exit_tree() -> void:
	if Net.game_message.is_connected(on_server_message):
		Net.game_message.disconnect(on_server_message)
	if Net.disconnected.is_connected(_on_net_disconnected):
		Net.disconnected.disconnect(_on_net_disconnected)


## 개인 기록 (팀전 개인 순위용)
func individual_detail(f: Fighter) -> String:
	return "%d타" % total(f.slot)
