extends PartyGame
## [게임 모듈] 꽈당 레이스 — 장애물 달리기
## - 하늘에 떠 있는 코스: 출발 → 구간 SECTIONS 개 → 결승 오르막. 구간은 18가지(course.gd) 중에서 판마다 무작위로 골라 이어 붙임
##   (방이 정한 시드 online_match.seed 로 모든 기기가 같은 코스를 만든다)
## - 구간 사이마다 체크포인트(깃발). 떨어지면 잠깐 뒤 마지막으로 지난 깃발에서 다시 시작 (탈락 없음)
## - 먼저 결승선을 넘을수록 높은 순위: 점수는 무궁화와 같음 (12명이면 1등 12점, 2등 11점 …). 팀전은 팀원 점수 합
## - 시간 안에 못 들어온 사람은 얼마나 멀리 갔는지로 순위. 1등이 들어오면 남은 시간이 HURRY_FIRST 초로, 절반이 들어오면 HURRY 초로 줄어듦
## - 밀치기·차징 돌진은 돌피하기 그대로 (남을 밀어 떨어뜨릴 수 있음)
##
## 온라인 (무궁화와 같은 구조)
## - 장애물은 서버 시계로 자세가 정해져 주고받지 않음. 가짜 문을 뚫는 것만 ["door", 구간, 문] 으로 알림
## - 클라이언트: 내 캐릭터만 직접 움직임 (장애물에 맞는 것·떨어져 다시 시작하는 것도 내 화면에서). 서버는 받은 위치로 도착 판정

const Shapes := preload("res://scripts/world/shapes.gd")
const Water := preload("res://scripts/world/water.gd")
const BOT_BRAIN := preload("res://games/obstacle_race/bot_brain.gd")
const HUD_SCRIPT := preload("res://games/obstacle_race/hud.gd")
const Course := preload("res://games/obstacle_race/course.gd")
const Toon := preload("res://scripts/world/toon.gd")
const Sync := preload("res://scripts/core/fighter_sync.gd")
const Teams := preload("res://scripts/core/teams.gd")

const SECTIONS := 8               ## 한 판에 쓰는 구간 수
const LIFT := 80.0                ## 코스 높이 (땅 위) — 경기장 밖 산(약 64m)보다 높게. 코스는 z +250 → 약 -250
const START_LEN := 14.0
const START_W := 22.0
const PAD_LEN := 6.0
const PAD_W := 16.0
const RAMP_LEN := 12.0
const RAMP_RISE := 3.0
const GOAL_LEN := 16.0
const FALL_DEPTH := 9.0           ## 체크포인트보다 이만큼 아래로 떨어지면 다시 시작
const RESPAWN_DELAY := 0.6
const WATER_DEPTH := 13.0         ## 물 높이 (코스 아래)

const TIME_LIMIT := 300.0
const HURRY_FIRST := 45.0          ## 1등이 들어오면 남은 시간
const HURRY := 20.0                ## 절반이 들어오면 남은 시간
const SNAPSHOT_HZ := 20.0
const SEND_HZ := 30.0
const HISTORY_SEC := 1.0
const PUSH_REWIND_MAX := 0.6

@export var bot_count := 7

var teams := 0
var course_y := 0.0
var start_z := 0.0                ## 출발선
var finish_z := 0.0               ## 결승선
var finish_y := 0.0
var sections: Array = []          ## Course.Section
var kinds: Array = []
var checkpoints: Array = []       ## [{z: 깃발 z (지나면 이 깃발), y: 바닥 높이, spawn: Vector3}]
var play_start_t := -1.0
var end_t := INF
var elapsed := 0.0
var finished := {}                ## slot -> [순서, 걸린 시간]
var left := {}                    ## slot -> true (나감)
var cp := {}                      ## slot -> 지난 체크포인트 번호
var best := {}                    ## slot -> 가장 멀리 간 정도 (0~1)
var feed: Array = []
var winner_text := ""
var human_result := ""

var _seed := 0
var record_cs := 0
var record_key := ""
const RECORD_PATH := "user://race_records.cfg"


static func clock_text(cs: int) -> String:
	return "%d:%02d.%02d" % [cs / 6000, (cs / 100) % 60, cs % 100]


# 무작위 8구간 완주 개인 기록. 연습과 온라인은 따로 저장하고 강제 코스는 제외한다.
static func record_time(path: String, key: String, cs: int = 0) -> int:
	if key.is_empty():
		return 0
	var cfg := ConfigFile.new()
	var err := cfg.load(path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return 0
	var old := int(cfg.get_value("random8", key, 0))
	if cs > 0 and (old <= 0 or cs < old):
		cfg.set_value("random8", key, cs)
		if cfg.save(path) == OK:
			return cs
	return old

var _fall_t := {}                 ## slot -> 떨어지기 시작한 시각 (로컬)
var _door_sent := {}
var _ended := false
var _slot_of_peer := {}
var _loaded := {}
var _wait_time := 0.0
var _snap_timer := 0.0
var _send_timer := 0.0
var _hurried := false
var goal_t := -10.0               ## 내가 도착한 시각 (화면 "골인!")
var _splashed := {}               ## slot -> true (이번에 떨어지며 물보라를 냈나)
var _confetti_mat: StandardMaterial3D


func _ready() -> void:
	Sfx.bgm("")
	_seed = int(online_match.get("seed", 0)) if is_online_match() else randi()
	if is_server():
		countdown_time = 3.0
	if not is_server() and (is_online_match() or OS.get_environment("RACE_KINDS").is_empty()):
		record_key = "online" if is_online_match() else "practice"
		record_cs = record_time(RECORD_PATH, record_key)
	course_y = terrain.get_height(0, 0) + LIFT
	_build_course()
	_spawn_fighters(_entries())
	if is_server():
		return
	_build_scenery()
	if is_client():
		Net.game_message.connect(on_server_message)
		Net.disconnected.connect(_on_net_disconnected)
		send_loaded_when_settled()
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud: Control = HUD_SCRIPT.new()
	hud.game = self
	layer.add_child(hud)
	add_common_ui(layer)


# ================================================================ 코스
func _build_course() -> void:
	kinds = Course.route(_seed)
	assert(kinds.size() == SECTIONS)
	var force := OS.get_environment("RACE_KINDS")          # 개발용 (혼자 연습): 구간 지정 "discs,doors"
	if force != "" and not is_online_match():
		kinds = Array(force.split(","))
	var z := 250.0
	var y := course_y
	# 출발대
	_plat(Vector3(0, y, z - START_LEN * 0.5), Vector3(START_W, 1.0, START_LEN), Course.C_FLOOR)
	start_z = z - START_LEN + 1.0
	checkpoints.append({"z": INF, "y": y, "spawn": Vector3(0, y, z - START_LEN + 3.0), "w": START_W - 4.0})
	z -= START_LEN
	for i in kinds.size():
		var s: Course.Section = Course.make(String(kinds[i]))
		add_child(s)
		s.setup(self, i, String(kinds[i]), z, y, _seed * 31 + i * 7919)
		s.build()
		s.merge_static()
		sections.append(s)
		z -= s.length
		y += s.rise
		# 체크포인트 발판 + 깃발
		_plat(Vector3(0, y, z - PAD_LEN * 0.5), Vector3(PAD_W, 1.0, PAD_LEN), Course.C_FLOOR2)
		checkpoints.append({"z": z - 0.3, "y": y, "spawn": Vector3(0, y, z - PAD_LEN * 0.5), "w": PAD_W - 3.0})
		if not is_server():
			_arch(Vector3(0, y, z - PAD_LEN * 0.5), "체크포인트 %d" % (i + 1), Color(0.35, 0.85, 0.5), PAD_W)
		z -= PAD_LEN
	# 결승 오르막 + 결승대
	var ang := atan2(RAMP_RISE, RAMP_LEN)
	var hyp := sqrt(RAMP_LEN * RAMP_LEN + RAMP_RISE * RAMP_RISE)
	var ramp := _plat(Vector3(0, y + RAMP_RISE * 0.5, z - RAMP_LEN * 0.5), Vector3(PAD_W, 1.0, hyp), Course.C_EDGE, 0.5 / cos(ang))
	ramp.rotation.x = ang
	z -= RAMP_LEN
	y += RAMP_RISE
	finish_z = z - 1.0
	finish_y = y
	_plat(Vector3(0, y, z - GOAL_LEN * 0.5), Vector3(PAD_W + 4.0, 1.0, GOAL_LEN), Color(0.98, 0.9, 0.5))
	if not is_server():
		_arch(Vector3(0, y, finish_z), "결승", Color(0.95, 0.3, 0.35), PAD_W + 4.0)
		_arch(Vector3(0, course_y, start_z), "출발", Color(0.35, 0.6, 0.95), START_W)
		var line := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(PAD_W + 4.0, 0.05, 0.8)
		line.mesh = bm
		line.material_override = Toon.make(Color(0.98, 0.97, 0.92), {"rim_strength": 0.0})
		add_child(line)
		line.position = Vector3(0, y + 0.03, finish_z)
	# 결승대 뒤 벽 (밖으로 안 떨어지게)
	var back := StaticBody3D.new()
	back.collision_layer = 1
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(PAD_W + 6.0, 6.0, 1.0)
	cs.shape = sh
	back.add_child(cs)
	add_child(back)
	back.position = Vector3(0, y + 3.0, z - GOAL_LEN - 0.5)


## 고정 발판 (윗면 높이 = pos.y). drop = 윗면에서 중심까지
func _plat(pos: Vector3, size: Vector3, c: Color, drop: float = 0.5) -> Node3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	add_child(b)
	b.position = pos - Vector3(0, drop, 0)
	if not is_server():
		var mi := MeshInstance3D.new()
		mi.mesh = Shapes.rounded_box(size, 0.14)
		mi.material_override = Toon.make(c, {"rim_strength": 0.25})
		b.add_child(mi)
	return b


## 아치 (출발·체크포인트·결승): 기둥 둘 + 글자 띠
func _arch(pos: Vector3, text: String, c: Color, w: float) -> void:
	var mat := Toon.make(c, {"rim_strength": 0.3})
	for s in 2:
		var p := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.3
		cm.bottom_radius = 0.35
		cm.height = 5.0
		p.mesh = cm
		p.material_override = mat
		add_child(p)
		p.position = pos + Vector3((w * 0.5 - 0.3) * (1 if s == 0 else -1), 2.5, 0)
	var top := MeshInstance3D.new()
	top.mesh = Shapes.rounded_box(Vector3(w, 1.1, 0.4), 0.12)
	top.material_override = mat
	add_child(top)
	top.position = pos + Vector3(0, 5.2, 0)
	for side in 2:
		var l := Label3D.new()
		l.text = text
		l.font_size = 110
		l.outline_size = 18
		l.pixel_size = 0.01
		l.modulate = Color(1, 1, 1)
		add_child(l)
		l.position = pos + Vector3(0, 5.2, 0.25 if side == 0 else -0.25)
		l.rotation.y = 0.0 if side == 0 else PI


## 바다와 떠 있는 섬 몇 개 (보이기만). 높은 하늘이라 안개는 옅게
func _build_scenery() -> void:
	for we in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		var env: Environment = (we as WorldEnvironment).environment
		if env:
			env.fog_density = 0.0011
			env.fog_aerial_perspective = 0.25
	var water := Water.make_plane(900, Color(0.08, 0.36, 0.72))
	add_child(water)
	water.position = Vector3(0, course_y - WATER_DEPTH, (start_z + finish_z) * 0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed + 5
	for i in 26:
		var isl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = rng.randf_range(4, 10)
		cm.bottom_radius = cm.top_radius * 0.4
		cm.height = rng.randf_range(4, 9)
		isl.mesh = cm
		isl.material_override = Toon.make(Color(0.45, 0.78, 0.42) if i % 3 else Color(0.95, 0.85, 0.6), {"rim_strength": 0.2})
		add_child(isl)
		var side := -1.0 if i % 2 == 0 else 1.0
		isl.position = Vector3(side * rng.randf_range(28, 70), course_y - WATER_DEPTH + rng.randf_range(-1, 4), lerpf(start_z + 20, finish_z - 20, rng.randf()))


# ================================================================ 연출
## 결승선 통과: 그 자리에서 색종이가 터지고 팡파르. 1등이면 아치 위로 폭죽 세 방. 내가 들어오면 화면에 "골인!"
func _finish_fx(f: Fighter, order: int) -> void:
	var p := Vector3(f.global_position.x, finish_y + 0.5, finish_z)
	_burst(p, 90, 9.0, 1.6)
	if f == human:
		goal_t = net_now()
		const Impact := preload("res://scripts/world/impact.gd")
		if order == 1:
			Impact.play(self, p + Vector3.UP * 0.55, Impact.GOLD, 2.15, Fighter.fx_level)
		Sfx.play("race_finish")
		f.voice("win")
	else:
		Sfx.play_at("race_finish", p, self, -4.0)
	if order == 1:
		for i in 3:
			get_tree().create_timer(0.25 + i * 0.45).timeout.connect(func():
				if not is_inside_tree():
					return
				var fp := Vector3((i - 1) * 5.0, finish_y + 8.0 + i, finish_z - 2.0)
				_burst(fp, 130, 12.0, 1.6, true)
				Sfx.play_at("race_firework", fp, self, 0.0))


## 색종이·폭죽 입자 한 번 터뜨리기. sphere = 사방으로 (폭죽), 아니면 위로 솟음 (색종이)
## 미리 데우기 (PartyGame.warm_up): 꽃가루·물 튀김
func _warm_fx(holder: Node3D) -> void:
	_burst(holder.global_position, 12, 2.0, 0.6)
	_burst(holder.global_position, 12, 2.0, 0.6, true)
	_splash(holder.global_position)


func _burst(p: Vector3, amount: int, speed: float, life: float, sphere: bool = false) -> void:
	if _confetti_mat == null:
		_confetti_mat = StandardMaterial3D.new()
		_confetti_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_confetti_mat.vertex_color_use_as_albedo = true
		_confetti_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ps := CPUParticles3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.22, 0.14) if not sphere else Vector2(0.45, 0.45)
	qm.material = _confetti_mat
	ps.mesh = qm
	ps.amount = amount
	ps.one_shot = true
	ps.explosiveness = 0.95
	ps.lifetime = life
	ps.direction = Vector3.UP
	ps.spread = 180.0 if sphere else 35.0
	ps.initial_velocity_min = speed * 0.5
	ps.initial_velocity_max = speed
	ps.gravity = Vector3(0, -4.0 if sphere else -9.0, 0)
	ps.damping_min = 1.0
	ps.damping_max = 2.5
	ps.angular_velocity_min = -360.0
	ps.angular_velocity_max = 360.0
	ps.particle_flag_rotate_y = true
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1, 0.3, 0.35), Color(1, 0.85, 0.2), Color(0.35, 0.9, 0.5), Color(0.35, 0.65, 1.0), Color(0.85, 0.45, 1.0)])
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	grad.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	ps.color_initial_ramp = grad
	add_child(ps)
	ps.global_position = p
	ps.emitting = true
	get_tree().create_timer(life + 0.5).timeout.connect(ps.queue_free)


## 물에 떨어짐: 물보라 + 첨벙
func _splash(p: Vector3) -> void:
	if is_server():
		return
	var wp := Vector3(p.x, course_y - WATER_DEPTH + 0.2, p.z)
	var ps := CPUParticles3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.95, 1.0)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = m
	ps.mesh = sm
	ps.amount = 40
	ps.one_shot = true
	ps.explosiveness = 0.9
	ps.lifetime = 1.0
	ps.direction = Vector3.UP
	ps.spread = 30.0
	ps.initial_velocity_min = 4.0
	ps.initial_velocity_max = 8.0
	ps.gravity = Vector3(0, -14.0, 0)
	add_child(ps)
	ps.global_position = wp
	ps.emitting = true
	get_tree().create_timer(1.5).timeout.connect(ps.queue_free)
	if human and wp.distance_to(human.global_position) < 40.0:
		Sfx.play_at("race_splash", wp, self, 0.0)


func section_at(z: float) -> Course.Section:
	for s: Course.Section in sections:
		if z <= s.z0 + 0.5 and z >= s.z_end() - 0.5:
			return s
	return null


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


func _spawn_fighters(entries: Array) -> void:
	var my_id := int(online_match.get("my_id", 0))
	var total := entries.size()
	var spots := mixed_spots(entries.map(func(e): return int(e.get("team", -1))))
	for i in total:
		var e: Dictionary = entries[i]
		var f := Fighter.new()
		f.game = self
		f.race_dive_enabled = true
		f.slot = i
		f.peer_id = e.peer
		f.display_name = e.name
		f.team = int(e.get("team", -1))
		match net_role:
			NetRole.OFFLINE:
				f.is_human = (i == 0)
			NetRole.CLIENT:
				f.is_human = (e.peer == my_id)
				f.remote = not f.is_human
			NetRole.SERVER:
				f.remote = e.peer != 0
				if e.peer != 0:
					_slot_of_peer[e.peer] = i
		if f.team >= 0:
			f.body_color = Teams.color(f.team)
		else:
			f.body_color = Color(0.95, 0.95, 0.92) if f.is_human else Fighter.SLOT_COLORS[i % Fighter.SLOT_COLORS.size()]
		f.look = i
		# 출발대에 두 줄 (6명씩)
		var sp := int(spots[i])
		var per := 6
		var row := sp / per
		var col := sp % per
		var x := -START_W * 0.5 + 2.0 + (col + 0.5) * ((START_W - 4.0) / per)
		var z := start_z + 3.0 + row * 2.6
		f.position = Vector3(x, course_y + 0.2, z)
		f.rotation.y = 0.0
		cp[i] = 0
		best[i] = 0.0
		if not f.is_human and not f.remote:
			var brain := BOT_BRAIN.new()
			brain.game = self
			f.add_child(brain)
			f.set_meta(&"brain", brain)
		add_child(f)
		fighters.append(f)
		if f.is_human:
			human = f


func is_finished(f: Fighter) -> bool:
	return finished.has(f.slot)


func runners() -> Array[Fighter]:
	var out: Array[Fighter] = []
	for f in fighters:
		if not finished.has(f.slot) and not left.has(f.slot):
			out.append(f)
	return out


## 출발선에서 얼마나 왔나 (0~1)
func progress(f: Fighter) -> float:
	if finished.has(f.slot):
		return 1.0
	return float(best.get(f.slot, 0.0))


func _track(f: Fighter, pos: Vector3) -> void:
	var k := int(cp.get(f.slot, 0))
	var floor_y: float = float(checkpoints[k].y)
	if pos.y < floor_y - 3.0:
		return
	var p := clampf((start_z - pos.z) / (start_z - finish_z), 0.0, 0.999)
	if p > float(best.get(f.slot, 0.0)):
		best[f.slot] = p
	for j in range(k + 1, checkpoints.size()):
		var c: Dictionary = checkpoints[j]
		if pos.z <= float(c.z) and pos.y > float(c.y) - 1.5 and pos.y < float(c.y) + 5.0:
			cp[f.slot] = j
			if f == human and not is_server():
				Sfx.play("race_check")
				popup_text(f.global_position + Vector3(0, 2.6, 0), "체크포인트!", Color(0.5, 1.0, 0.6))


func respawn_point(f: Fighter) -> Vector3:
	var c: Dictionary = checkpoints[int(cp.get(f.slot, 0))]
	var w: float = float(c.w)
	var x := -w * 0.5 + fposmod(f.slot * 0.37 + randf() * 0.3, 1.0) * w
	return (c.spawn as Vector3) + Vector3(x, 0.4, randf_range(-1.0, 1.0))


# ================================================================ 이 기기가 움직이는 캐릭터
func _local_tick(f: Fighter, t: float, dt: float) -> void:
	if f.remote or left.has(f.slot):
		return
	f.race_speed = 1.0
	var pos := f.global_position
	if f.velocity.y > 14.0:                # 움직이는 장애물에 끼어 하늘로 튕겨 나가는 일 막기 (점프대도 10 안쪽)
		f.velocity.y = 14.0
	if not finished.has(f.slot):
		var s := section_at(pos.z)
		if s and is_playing():
			s.affect(f, t, dt)
		_track(f, pos)
	# 남의 머리 위에 올라서면 옆으로 미끄러져 내려옴 (사람끼리 몸은 부딪히지만 쌓여서 막히지 않게)
	for i in f.get_slide_collision_count():
		var c := f.get_slide_collision(i)
		var o := c.get_collider() as Fighter
		if o and c.get_normal().y > 0.5:
			var away := f.global_position - o.global_position
			away.y = 0.0
			if away.length() < 0.05:
				away = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
			f.knock += away.normalized() * 6.0
			break
	# 떨어짐 → 잠깐 뒤 체크포인트에서 다시
	var k := int(cp.get(f.slot, 0))
	if pos.y < course_y - WATER_DEPTH + 0.3 and not _splashed.has(f.slot):
		_splashed[f.slot] = true
		_splash(pos)
	if pos.y < float(checkpoints[k].y) - FALL_DEPTH:
		if not _fall_t.has(f.slot):
			_fall_t[f.slot] = t
			if f == human:
				Sfx.play("lose")
		elif t - float(_fall_t[f.slot]) >= RESPAWN_DELAY:
			_fall_t.erase(f.slot)
			_splashed.erase(f.slot)
			f.global_position = respawn_point(f)
			f.velocity = Vector3.ZERO
			f.knock = Vector3.ZERO
			f.control_vel = Vector3.ZERO
			f.stun_timer = 0.0
			f.invuln_timer = 1.2
			f.rotation.y = 0.0
			if f.charging:
				f.charging = false


## 구간이 부르는 문 뚫기 (내 캐릭터·봇이 진짜 문에 닿음)
func on_door(sec: int, id: int) -> void:
	var key := sec * 100 + id
	if is_client():
		if _door_sent.has(key):
			return
		_door_sent[key] = true
		_break_door(sec, id)
		send_to_server(["door", sec, id])
		return
	_break_door(sec, id)
	if is_server():
		broadcast(["door", sec, id])


func _break_door(sec: int, id: int) -> void:
	if sec < 0 or sec >= sections.size():
		return
	var s = sections[sec]
	if s.has_method(&"break_door"):
		s.break_door(id)


# ================================================================ 판정 (서버·오프라인)
func _judge_sample(f: Fighter, t: float, pos: Vector3) -> void:
	if finished.has(f.slot) or left.has(f.slot) or _ended or play_start_t < 0.0 or t < play_start_t:
		return
	if f.remote:
		_track(f, pos)
	if pos.z <= finish_z and pos.y > finish_y - 1.5:
		_finish(f, t)


func _finish(f: Fighter, t: float) -> void:
	var order := finished.size() + 1
	finished[f.slot] = [order, maxf(t - play_start_t, 0.0)]
	best[f.slot] = 1.0
	if is_server():
		broadcast(["fin", f.slot, order, finished[f.slot][1]])
	_on_finished(f)
	_maybe_hurry()


func _maybe_hurry() -> void:
	if _hurried or play_start_t < 0.0 or finished.is_empty() or runners().is_empty():
		return
	var n := 0
	for f in fighters:
		if not left.has(f.slot):
			n += 1
	var left_s := HURRY_FIRST
	if finished.size() * 2 >= n:
		_hurried = true
		left_s = HURRY
	if net_now() + left_s < end_t - 0.5:
		var t := net_now() + left_s
		_set_end(t)
		if is_server():
			broadcast(["endt", t])


func _set_end(t: float) -> void:
	if t < end_t:
		end_t = t
		var head := "1등이 들어왔어요!" if finished.size() <= 1 else "절반이 들어왔어요!"
		_feed("%s %d초 남음" % [head, int(ceil(maxf(t - net_now(), 0.0)))], Color(1.0, 0.85, 0.4))


func _on_finished(f: Fighter) -> void:
	var order := int(finished[f.slot][0])
	_feed("%s 도착! (%d등, +%d점)" % [f.display_name, order, arrival_points(f)], Color(0.55, 1.0, 0.6) if f != human else Color(1.0, 0.9, 0.35))
	if f == human:
		var cs := roundi(float(finished[f.slot][1]) * 100.0)
		human_result = "%d등 · %s" % [order, clock_text(cs)]
		var previous := record_cs
		record_cs = record_time(RECORD_PATH, record_key, cs)
		if cs > 0 and cs == record_cs and previous != record_cs:
			human_result += " · 첫 기록!" if previous == 0 else " · 신기록! −%.2f초" % ((previous - cs) * 0.01)
		elif record_cs > 0:
			human_result += " · 최고 %s" % clock_text(record_cs)
	if not is_server():
		popup_text(f.global_position + Vector3(0, 2.6, 0), "%d등!" % order, Color(1.0, 0.9, 0.35))
		_finish_fx(f, order)


func _feed(text: String, color: Color) -> void:
	feed.append({"text": text, "color": color, "time": Time.get_ticks_msec() / 1000.0})
	if feed.size() > 5:
		feed.pop_front()


func time_left() -> float:
	if play_start_t < 0.0:
		return TIME_LIMIT
	return maxf(minf(end_t, play_start_t + TIME_LIMIT) - net_now(), 0.0)


func _check_end() -> void:
	if _ended or play_start_t < 0.0:
		return
	if time_left() > 0.0 and not runners().is_empty():
		return
	_ended = true
	state = State.ENDED
	state_time = 0.0
	var places := _placements()
	winner_text = _winner_text(places)
	if human and not finished.has(human.slot) and human_result == "":
		human_result = "시간 안에 못 들어왔어요 (%d%%까지)" % int(progress(human) * 100.0)
	if is_server():
		broadcast(["end", winner_text, elapsed])
		print("[server] 경기 종료 #%d %s" % [room_id(), winner_text])
		report_result(places)


func _winner_text(places: Array) -> String:
	if finished.is_empty():
		return "아무도 못 들어왔어요"
	var first: Dictionary = places[0]
	if teams >= 2:
		return "%s 승리! (%d점)" % [String(first.team), int(first.get("score", 0))]
	return "%s 1등!" % String(first.members[0].name)


func _placements() -> Array:
	if teams >= 2:
		return _team_placements()
	return _solo_placements()


## 개인 순위 (개인전 순위 = 팀전에서도 '누가 잘했나' 보여 주는 데 씀)
func _solo_placements() -> Array:
	var order := fighters.duplicate()
	order.sort_custom(func(a: Fighter, b: Fighter): return _score(a) > _score(b))
	var out := []
	var rank := 0
	var prev := INF
	for i in order.size():
		var f: Fighter = order[i]
		var s := _score(f)
		if i == 0 or absf(s - prev) > 0.0005:
			rank = i + 1
		prev = s
		out.append({"rank": rank, "members": [participant(f)], "team": ""})
	return out


func _score(f: Fighter) -> float:
	if finished.has(f.slot):
		return 100.0 - float(finished[f.slot][0])
	return progress(f)


## 도착 점수: 12명이면 1등 12점, 2등 11점 … 못 들어오면 0
func arrival_points(f: Fighter) -> int:
	if not finished.has(f.slot):
		return 0
	return maxi(fighters.size() + 1 - int(finished[f.slot][0]), 0)


func team_points() -> Dictionary:
	var pts := {}
	for f in fighters:
		pts[f.team] = int(pts.get(f.team, 0)) + arrival_points(f)
	return pts


func _team_placements() -> Array:
	var key := {}
	var members := {}
	for f in fighters:
		if not key.has(f.team):
			key[f.team] = [0, 0.0, 0.0]
			members[f.team] = []
		members[f.team].append(participant(f))
		var k: Array = key[f.team]
		k[0] += arrival_points(f)
		if finished.has(f.slot):
			k[1] = maxf(float(k[1]), 100.0 - float(finished[f.slot][0]))
		k[2] = maxf(float(k[2]), progress(f))
	var order: Array = key.keys()
	order.sort_custom(func(a, b): return _team_key(key[a]) > _team_key(key[b]))
	var out := []
	var rank := 0
	var prev := INF
	for i in order.size():
		var tm: int = order[i]
		var s := _team_key(key[tm])
		if i == 0 or absf(s - prev) > 0.0005:
			rank = i + 1
		prev = s
		out.append({"rank": rank, "members": members[tm], "team": Teams.team_name(tm), "score": int(key[tm][0])})
	return out


static func _team_key(k: Array) -> float:
	return float(k[0]) * 1000.0 + float(k[1]) + float(k[2])


# ================================================================ 진행
## 화면 주사율이 물리(60)보다 높으면 장애물이 뚝뚝 끊겨 보임 → 그리는 프레임마다도 위치를 다시 정함 (서버는 안 그림)
func _process(_delta: float) -> void:
	if net_role == NetRole.SERVER or sections.is_empty():
		return
	var now := net_now()
	for s: Course.Section in sections:
		s.update(now)


## 점프대로 날아가는 동안은 조작으로 방향을 못 틀게 (화살표 쪽으로 정확히 날아감)
func adjust_move(f: Fighter, mv: Vector3) -> Vector3:
	var s := section_at(f.global_position.z)
	if s and s.has_method(&"lock_move") and s.call(&"lock_move", f):
		return Vector3.ZERO
	return mv


func _physics_process(delta: float) -> void:
	var now := net_now()
	for s: Course.Section in sections:
		s.update(now)
	match net_role:
		NetRole.SERVER:
			_server_tick(delta)
			return
		NetRole.CLIENT:
			_client_tick(delta)
			if human:
				_local_tick(human, now, delta)
			_keep_finished()
			return
	state_time += delta
	match state:
		State.COUNTDOWN:
			if state_time >= countdown_time:
				state = State.PLAYING
				state_time = 0.0
				play_start_t = now
				end_t = now + TIME_LIMIT
		State.PLAYING:
			elapsed = now - play_start_t
			for f in fighters:
				_local_tick(f, now, delta)
				_judge_sample(f, now, f.global_position)
			_check_end()
	_keep_finished()


## 도착한 사람은 결승대 위에 머문다 (다시 코스로 돌아가 방해하지 않게)
func _keep_finished() -> void:
	for f in fighters:
		if f.remote or not finished.has(f.slot):
			continue
		if f.global_position.z > finish_z - 0.6:
			f.global_position.z = finish_z - 0.6
			f.knock = Vector3.ZERO


# ================================================================ 밀치기 (무궁화와 같음)
func deliver_push(attacker: Fighter, target: Fighter, impulse: Vector3, stun: float) -> bool:
	if finished.has(target.slot) or finished.has(attacker.slot):
		return false
	if is_client():
		if target.dead or target.is_invulnerable():
			return false
		send_to_server(["push", target.slot, impulse, stun, attacker.global_position, target.global_position, _render_time(target)])
		return true
	return _apply_push(target, impulse, stun, attacker)


func _apply_push(target: Fighter, impulse: Vector3, stun: float, attacker: Fighter) -> bool:
	if not target.remote:
		return target.receive_push(impulse, stun, attacker)
	if target.dead or target.is_invulnerable():
		return false
	send_to_peer(target.peer_id, ["knock", impulse, stun, attacker.slot if attacker else -1])
	return true


# ================================================================ 서버
func _server_tick(delta: float) -> void:
	var now := net_now()
	match state:
		State.COUNTDOWN:
			if play_start_t < 0.0:
				_wait_time += delta
				if _all_loaded() or _wait_time > LOAD_WAIT_MAX:
					play_start_t = now + countdown_time
					end_t = play_start_t + TIME_LIMIT
					broadcast(["start", play_start_t])
			elif now >= play_start_t:
				state = State.PLAYING
				state_time = 0.0
				for f in fighters:
					f.net_pending.clear()
		State.PLAYING:
			elapsed = now - play_start_t
			state_time += delta
			for f in fighters:
				if f.remote:
					for e in f.net_pending:
						_judge_sample(f, float(e[0]), e[1])
					f.net_pending.clear()
				else:
					_local_tick(f, now, delta)
					_judge_sample(f, now, f.global_position)
			_check_end()
		State.ENDED:
			state_time += delta
	_keep_finished()
	for f in fighters:
		if not f.remote:
			_record_history(f, now, f.global_position)
	if play_start_t < 0.0:
		return
	_snap_timer -= delta
	if _snap_timer <= 0.0:
		_snap_timer += 1.0 / SNAPSHOT_HZ
		var data := PackedFloat32Array()
		for f in fighters:
			var t: float = f.net_history[-1][0] if f.remote and not f.net_history.is_empty() else now
			Sync.append(data, f, t - now)
		broadcast(["snap", now, data], false)


func _all_loaded() -> bool:
	for m in online_match.members:
		var pid := int(m.id)
		if not _loaded.has(pid) and Net._peer_alive(pid):
			return false
	return true


func _record_history(f: Fighter, t: float, pos: Vector3) -> void:
	f.net_history.append([t, pos])
	while f.net_history.size() > 2 and float(f.net_history[0][0]) < t - HISTORY_SEC:
		f.net_history.pop_front()


func on_client_message(pid: int, msg: Array) -> void:
	if msg.is_empty():
		return
	var f: Fighter = fighters[_slot_of_peer[pid]] if _slot_of_peer.has(pid) else null
	match String(msg[0]):
		"loaded":
			_loaded[pid] = true
		"st":
			if f and msg.size() >= 3 and _loaded.has(pid) and play_start_t > 0.0 and float(msg[1]) >= play_start_t:
				_server_receive_state(f, float(msg[1]), msg[2])
		"push":
			if f and msg.size() >= 7 and _loaded.has(pid) and is_playing():
				_server_receive_push(f, int(msg[1]), msg[2], float(msg[3]), msg[4], msg[5], float(msg[6]))
		"door":
			if f and msg.size() >= 3 and is_playing():
				var sec := int(msg[1])
				var id := int(msg[2])
				if sec >= 0 and sec < sections.size() and sections[sec].has_method(&"is_real") and sections[sec].is_real(id) \
						and absf(f.global_position.z - (sections[sec].z0 + float(sections[sec].wall_z[sections[sec].wall_of(id)]))) < 4.0:
					_break_door(sec, id)
					broadcast(["door", sec, id])
		"pop":
			if msg.size() >= 4:
				broadcast(["pop", String(msg[1]), msg[2], msg[3]], true, pid)


## 받은 위치. 떨어져서 체크포인트로 순간 이동한 것은 그대로 받아들임
func _server_receive_state(f: Fighter, t: float, data: PackedFloat32Array) -> void:
	if data.size() < Sync.STRIDE:
		return
	var now := net_now()
	t = clampf(t, now - HISTORY_SEC, now + 0.05)
	var e := Sync.entry_at(data, 0, t)
	var pos: Vector3 = e[1]
	if not f.net_history.is_empty():
		var last: Array = f.net_history[-1]
		var dt := maxf(t - float(last[0]), 0.016)
		if pos.distance_to(last[1]) > 40.0 * dt + 1.0 and not _near_spawn(pos):
			f.net_rejects += 1
			if f.net_rejects < 20:
				return
	f.net_rejects = 0
	f.global_position = pos
	f.rotation.y = e[2]
	f.velocity = e[3]
	Sync.apply_flags(f, int(e[4]), float(e[5]))
	_record_history(f, t, pos)
	f.net_pending.append([t, pos, e[2], e[3], e[4]])


func _near_spawn(pos: Vector3) -> bool:
	for c: Dictionary in checkpoints:
		var sp: Vector3 = c.spawn
		if absf(pos.z - sp.z) < 4.0 and absf(pos.y - sp.y) < 2.5 and absf(pos.x) < float(c.w) * 0.5 + 1.5:
			return true
	return false


func _server_receive_push(a: Fighter, target_slot: int, impulse: Vector3, stun: float,
		apos: Vector3, tpos: Vector3, tt: float) -> void:
	if target_slot < 0 or target_slot >= fighters.size() or not is_playing():
		return
	var t := fighters[target_slot]
	if t == a or finished.has(t.slot) or finished.has(a.slot):
		return
	var now := net_now()
	if apos.distance_to(a.global_position) > 3.0:
		return
	if tt < now - PUSH_REWIND_MAX or not _near_history(t, tt, tpos, 1.5):
		return
	if apos.distance_to(tpos) > a.push_reach + 1.2:
		return
	var h := Vector3(impulse.x, 0.0, impulse.z).limit_length(Fighter.PUSH_FORCE * a.glove_force_mult() + 1.0)
	_apply_push(t, Vector3(h.x, clampf(impulse.y, 0.0, 6.0), h.z), clampf(stun, 0.0, Fighter.STUN_MAX), a)


func _near_history(f: Fighter, t: float, pos: Vector3, tol: float) -> bool:
	if f.net_history.is_empty():
		return f.global_position.distance_to(pos) <= tol * 2.0
	for h in f.net_history:
		if absf(float(h[0]) - t) <= 0.2 and (h[1] as Vector3).distance_to(pos) <= tol:
			return true
	return false


func on_player_left(pid: int) -> void:
	if not _slot_of_peer.has(pid):
		return
	var f := fighters[_slot_of_peer[pid]]
	if teams >= 2:
		_slot_of_peer.erase(pid)
		f.peer_id = 0
		f.remote = false
		f.display_name = "Bot (%s)" % f.display_name
		f.net_history.clear()
		var brain := BOT_BRAIN.new()
		brain.game = self
		f.add_child(brain)
		f.set_meta(&"brain", brain)
		broadcast(["takeover", f.slot, f.display_name])
		return
	if not finished.has(f.slot) and state != State.ENDED:
		left[f.slot] = true
		broadcast(["left", f.slot])
		_feed("%s 나감" % f.display_name, Color(0.9, 0.9, 0.9))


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
		State.PLAYING:
			elapsed = maxf(now - play_start_t, 0.0)
			state_time += delta
		State.ENDED:
			state_time += delta
	for f in fighters:
		if f.remote:
			Sync.apply_interpolated(f, _render_time(f))
			_track(f, f.global_position)        # 진행 막대용
			var fy := f.global_position.y
			if fy < course_y - WATER_DEPTH + 0.3 and not _splashed.has(f.slot):
				_splashed[f.slot] = true
				_splash(f.global_position)
			elif fy > course_y - 2.0:
				_splashed.erase(f.slot)
	_send_timer -= delta
	if _send_timer <= 0.0 and human:
		_send_timer += 1.0 / SEND_HZ
		_send_timer = maxf(_send_timer, 0.0)
		var data := PackedFloat32Array()
		Sync.append(data, human, 0.0)
		send_to_server(["st", now, data], false)


func _render_time(f: Fighter) -> float:
	return net_now() - clampf(f.net_lag + 0.05, 0.08, 0.4)


func on_server_message(msg: Array) -> void:
	if msg.is_empty():
		return
	var now := net_now()
	match String(msg[0]):
		"start":
			play_start_t = float(msg[1])
			end_t = play_start_t + TIME_LIMIT
		"endt":
			_hurried = true
			_set_end(float(msg[1]))
		"snap":
			var base_t := float(msg[1])
			var data: PackedFloat32Array = msg[2]
			for i in Sync.count(data):
				var slot := Sync.slot_at(data, i)
				if slot < 0 or slot >= fighters.size():
					continue
				var f := fighters[slot]
				if not f.remote:
					continue
				var e := Sync.entry_at(data, i, base_t)
				f.net_lag = lerpf(f.net_lag, now - float(e[0]), 0.1)
				Sync.push_entry(f, e)
		"fin":
			var f := _fighter_at(int(msg[1]))
			if f and not finished.has(f.slot):
				finished[f.slot] = [int(msg[2]), float(msg[3])]
				best[f.slot] = 1.0
				_on_finished(f)
		"door":
			_break_door(int(msg[1]), int(msg[2]))
		"left":
			left[int(msg[1])] = true
		"knock":
			if human:
				human.receive_push(msg[1], float(msg[2]), _fighter_at(int(msg[3])))
		"pop":
			popup_text(msg[2], String(msg[1]), msg[3])
		"end":
			state = State.ENDED
			state_time = 0.0
			winner_text = String(msg[1])
			elapsed = float(msg[2])
			_ended = true
			if human and not finished.has(human.slot) and human_result == "":
				human_result = "시간 안에 못 들어왔어요 (%d%%까지)" % int(progress(human) * 100.0)
		"takeover":
			var tf := _fighter_at(int(msg[1]))
			if tf:
				tf.display_name = String(msg[2])
				if tf.name_tag:
					tf.name_tag.text = tf.display_name


func _fighter_at(slot: int) -> Fighter:
	return fighters[slot] if slot >= 0 and slot < fighters.size() else null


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
	if finished.has(f.slot):
		return "%d번째 도착 (%.1f초)" % [int(finished[f.slot][0]), float(finished[f.slot][1])]
	return "%d%% 지점" % int(round(progress(f) * 100.0))
