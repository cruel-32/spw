extends PartyGame
## 헬창 3대 측정하기 — 스쿼트 → 벤치프레스 → 데드리프트 차례로 1RM 도전
##
## 종목마다 기회 2번(ATTEMPTS): 무게 정하기(기본 무게 + 0~150kg, 5kg 씩 — 올릴수록 어려움) → 3초 준비 → 미니게임(lift_logic.gd) → 결과
##   종목 기록 = 두 번 중 성공한 가장 무거운 무게 (1차 성공 뒤 2차에서 더 무겁게 도전해도, 실패하면 1차 기록이 남음)
## 미니게임 판정은 각자 기기에서 (누르는 타이밍이 중요해서). 서버는 무게·결과를 모으고 순서를 진행한다
## 순위 = 성공한 무게의 합(3대 합계), 같으면 더 빨리·정확히 든 사람(quality)
##
## 메시지 (서버 → 모두)
##   ["ph", 종목, 단계, 단계 끝(서버 시계), 시작 시각 go_t, 씨앗, 시도(0·1)]   단계 = setup · count · lift · result
##   ["kg", slot, 종목, 더한 무게, 준비]                           무게 정하기
##   ["r", slot, 종목, 성공, kg, quality, 이유, 시도]               한 사람 결과 (바로 보조 캐릭터가 반응)
##   ["v", slot, 들어 올린 정도, 기울기, 기분] · ["vb", {slot: [p, tilt, mood]}]   다른 사람·봇의 동작 (0.1초마다)
##   ["end", 순위표, 우승 문구]
## 메시지 (클라이언트 → 서버): ["loaded"], ["kg", 종목, 더한 무게, 준비], ["res", 종목, 성공, quality, 이유, 시도], ["v", p, tilt, mood]

const Logic := preload("res://games/gym_lift/lift_logic.gd")
const HUD_SCRIPT := preload("res://games/gym_lift/gym_hud.gd")
const Toon := preload("res://scripts/world/toon.gd")
const Teams := preload("res://scripts/core/teams.gd")
const Settings := preload("res://scripts/core/settings.gd")

const LIFTS := [
	{"name": "스쿼트", "short": "S", "base": 130},
	{"name": "벤치프레스", "short": "B", "base": 70},
	{"name": "데드리프트", "short": "D", "base": 150},
]
const MAX_ADD := 150
const STEP := 5
const SETUP_SEC := 15.0
const SETUP_SEC_2 := 10.0                   ## 2차 시도 무게 정하기
const ATTEMPTS := 2                         ## 종목마다 기회
const COUNT_SEC := 3.0
const RESULT_SEC := 4.5
const START_DELAY := 1.0
const STATION_W := 4.4
const VIS_HZ := 10.0

@export var bot_count := 3

var t0 := -1.0                              ## 첫 단계 시작 (로딩 표시를 닫는 신호)
var teams := 0                              ## 2 이상이면 팀전: 팀원 3대 합계를 더해 순위
var lift := 0
var phase := ""
var phase_end := 0.0
var go_t := 0.0
var lift_seed := 0
var adds := {}                              ## slot -> [스쿼트, 벤치, 데드] 더한 무게
var ready_ := {}                            ## slot -> true (이번 종목 무게 확정)
var results := {}                           ## slot -> [{ok, kg, q, why} | {}] ×3  종목 기록 (두 번 중 가장 좋은 것)
var tries := {}                             ## slot -> [[1차, 2차] ×3]  시도마다 결과
var cur := {}                               ## slot -> 이번 시도 결과 ({} = 아직)
var attempt := 0                            ## 지금 시도 (0 = 1차, 1 = 2차)
var vis := {}                               ## slot -> [p, tilt, mood] (나 말고)
var my_slot := -1
var logic                                   ## 이 PC 의 지금 미니게임
var my_add := 0
var winner_text := ""
var final_rank: Array = []

var _logic_lift := -1
var _logic_seed := -1
var _sent_res := false
var _loaded := {}
var _slot_of_peer := {}
var _wait_time := 0.0
var _vis_t := 0.0
var _bot := {}                              ## slot -> {skill, ok, t_done, peak, sent}
var _rng := RandomNumberGenerator.new()
var _ended := false
var _camera: Camera3D
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _stations := {}                         ## slot -> {root, bar, plates, rack, bench, spotter, bubble, mood_t}
var _last_events := 0
var _fail_drop := {}                        ## slot -> 실패 연출 시작 시각


func _ready() -> void:
	Sfx.bgm("match")
	_rng.randomize()
	_spawn()
	if is_server():
		return
	_build_scene()
	if is_client():
		Net.game_message.connect(on_server_message)
		Net.disconnected.connect(_on_net_disconnected)
		send_loaded_when_settled()
	var watch: Node = LOADING_WATCH.new()
	watch.game = self
	add_child(watch)
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud: Control = HUD_SCRIPT.new()
	hud.game = self
	layer.add_child(hud)
	add_chat_ui(layer, KEY_T)
	if TOUCH_SCRIPT.should_enable():
		layer.add_child(ROTATE_HINT.new())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ================================================================ 참가자
func _spawn() -> void:
	var entries: Array = []
	teams = int(online_match.get("teams", 0)) if is_online_match() else 0
	if is_online_match() and teams >= 2:
		var size := int(online_match.get("team_size", 0))
		var bot_n := 0
		for tm in teams:
			var cnt := 0
			for m in online_match.members:
				if int(m.get("team", 0)) == tm:
					entries.append({"peer": int(m.id), "name": String(m.nick), "team": tm})
					cnt += 1
			while cnt < size:
				bot_n += 1
				entries.append({"peer": 0, "name": "Bot %d" % bot_n, "team": tm})
				cnt += 1
	elif is_online_match():
		for m in online_match.members:
			entries.append({"peer": int(m.id), "name": String(m.nick)})
		var total: int = int(online_match.max) if online_match.bot_fill else online_match.members.size()
		for b in range(maxi(total - entries.size(), 0)):
			entries.append({"peer": 0, "name": "Bot %d" % (b + 1)})
	else:
		entries.append({"peer": 0, "name": "나", "me": true})
		for b in bot_count:
			entries.append({"peer": 0, "name": "Bot %d" % (b + 1)})
	var my_id := int(online_match.get("my_id", 0))
	var h: float = terrain.get_height(0, 0) if terrain else 0.0
	var n := entries.size()
	for i in n:
		var e: Dictionary = entries[i]
		var f := Fighter.new()
		f.game = self
		f.slot = i
		f.peer_id = int(e.peer)
		f.display_name = String(e.name)
		f.remote = true                         # 물리로 움직이지 않는 인형
		f.net_on_floor = true
		f.look = i
		f.team = int(e.get("team", -1))
		f.body_color = Teams.color(f.team) if f.team >= 0 else Fighter.SLOT_COLORS[i % Fighter.SLOT_COLORS.size()]
		var mine: bool = bool(e.get("me", false)) if not is_online_match() else (net_role == NetRole.CLIENT and int(e.peer) == my_id)
		if mine:
			my_slot = i
		if is_server() and int(e.peer) != 0:
			_slot_of_peer[int(e.peer)] = i
		f.position = Vector3(station_x(i, n), h + 0.12, 0.0)
		f.rotation.y = PI                       # 화면(+Z) 쪽을 봄
		fighters.append(f)
		adds[i] = [0, 0, 0]
		results[i] = [{}, {}, {}]
		tries[i] = [[{}, {}], [{}, {}], [{}, {}]]
		cur[i] = {}
		if int(e.peer) == 0 and not mine:
			_bot[i] = {"skill": _rng.randf_range(0.3, 0.9)}
	for f in fighters:
		add_child(f)
		f.global_position = f.position
		if f.slot == my_slot and f.name_tag:
			f.name_tag.text = "★ " + f.display_name
	if my_slot >= 0:
		human = fighters[my_slot]


func station_x(i: int, n: int) -> float:
	return (float(i) - float(n - 1) * 0.5) * STATION_W


func weight_of(slot: int, l: int) -> int:
	return int(LIFTS[l].base) + int(adds[slot][l])


func total_of(slot: int) -> int:
	var s := 0
	for l in 3:
		var r: Dictionary = results[slot][l]
		if bool(r.get("ok", false)):
			s += int(r.kg)
	return s


func quality_of(slot: int) -> float:
	var q := 0.0
	for l in 3:
		q += float((results[slot][l] as Dictionary).get("q", 0.0))
	return q


func individual_detail(f: Fighter) -> String:
	var parts := PackedStringArray()
	for l in 3:
		var r: Dictionary = results[f.slot][l]
		parts.append("%s %s" % [LIFTS[l].short, (str(r.kg) if bool(r.get("ok", false)) else "✗") if not r.is_empty() else "-"])
	return "%s = %dkg" % [" · ".join(parts), total_of(f.slot)]


# ================================================================ 무대 (화면용)
func _build_scene() -> void:
	var h: float = terrain.get_height(0, 0) if terrain else 0.0
	var n := fighters.size()
	var floor_w := n * STATION_W + 3.0
	# 체육관 바닥 (고무 매트) + 뒤 벽 + 거울
	_box(Vector3(0, h + 0.05, -0.5), Vector3(floor_w, 0.1, 9.0), Color(0.22, 0.24, 0.28))
	_box(Vector3(0, h + 2.2, -4.6), Vector3(floor_w, 4.4, 0.3), Color(0.92, 0.9, 0.86))
	_box(Vector3(0, h + 2.4, -4.42), Vector3(floor_w - 1.0, 2.2, 0.05), Color(0.75, 0.88, 0.95))
	_box(Vector3(0, h + 4.0, -4.4), Vector3(floor_w, 0.5, 0.12), Color(0.85, 0.25, 0.22))
	var sign_l := Label3D.new()
	sign_l.text = "헬창 3대 측정하기"
	sign_l.font_size = 140
	sign_l.outline_size = 24
	sign_l.pixel_size = 0.004
	sign_l.modulate = Color(1, 0.95, 0.85)
	sign_l.position = Vector3(0, h + 4.0, -4.3)
	add_child(sign_l)
	for f in fighters:
		var st := {}
		var root := Node3D.new()
		add_child(root)
		root.global_position = Vector3(f.position.x, h + 0.1, 0.0)
		st.root = root
		# 나무 플랫폼
		_box_in(root, Vector3(0, 0.03, 0), Vector3(3.2, 0.06, 3.2), Color(0.72, 0.5, 0.3))
		# 스쿼트 랙 (기둥 둘)
		var rack := Node3D.new()
		root.add_child(rack)
		for sx: float in [-1.15, 1.15]:
			_box_in(rack, Vector3(sx, 0.9, -0.35), Vector3(0.12, 1.8, 0.12), Color(0.15, 0.15, 0.18))
			_box_in(rack, Vector3(sx, 0.05, -0.35), Vector3(0.5, 0.1, 0.6), Color(0.15, 0.15, 0.18))
		st.rack = rack
		# 벤치 (벤치프레스 때만)
		var bench := Node3D.new()
		root.add_child(bench)
		_box_in(bench, Vector3(0, 0.42, -0.35), Vector3(0.55, 0.12, 1.5), Color(0.2, 0.22, 0.45))
		_box_in(bench, Vector3(0, 0.2, -0.35), Vector3(0.2, 0.4, 1.2), Color(0.15, 0.15, 0.18))
		for sx: float in [-1.15, 1.15]:
			_box_in(bench, Vector3(sx, 0.55, -1.05), Vector3(0.1, 1.1, 0.1), Color(0.15, 0.15, 0.18))
		bench.visible = false
		st.bench = bench
		# 바벨
		st.bar = _make_bar(root, weight_of(f.slot, 0))
		# 보조 (멘탈 담당)
		var sp := Fighter.new()
		sp.game = null
		sp.slot = 100 + f.slot
		sp.remote = true
		sp.net_on_floor = true
		sp.display_name = ""
		sp.look = (f.slot + 5) % 12
		sp.body_color = Color(0.95, 0.95, 0.95)
		add_child(sp)
		sp.global_position = root.global_position + Vector3(1.45, 0.02, -0.9)
		sp.rotation.y = PI - 0.35
		if sp.name_tag:
			sp.name_tag.visible = false
		st.spotter = sp
		var bub := Label3D.new()
		bub.font_size = 64
		bub.outline_size = 14
		bub.pixel_size = 0.0045
		bub.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bub.modulate = Color(1, 1, 1)
		bub.position = Vector3(0, 2.05, 0)
		sp.add_child(bub)
		st.bubble = bub
		st.mood_t = 0.0
		st.mood = 0
		_stations[f.slot] = st
	_camera = Camera3D.new()
	_camera.fov = 52.0
	add_child(_camera)
	var me := my_slot if my_slot >= 0 else 0
	_cam_pos = fighters[me].position + Vector3(0, 2.6, 7.5)
	_cam_look = fighters[me].position + Vector3(0, 1.0, 0)
	_camera.global_position = _cam_pos
	_camera.look_at(_cam_look, Vector3.UP)
	_camera.current = true


func _mat(c: Color) -> Material:
	return Toon.make(c, {"rim_strength": 0.15, "shade_softness": 0.12})


func _box(pos: Vector3, size: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c)
	add_child(mi)
	mi.global_position = pos
	return mi


func _box_in(parent: Node3D, pos: Vector3, size: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c)
	mi.position = pos
	parent.add_child(mi)
	return mi


## 바벨: 봉 + 양쪽 원판 (무거울수록 원판이 많고 큼)
func _make_bar(parent: Node3D, kg: int) -> Node3D:
	var bar := Node3D.new()
	parent.add_child(bar)
	var rod := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 2.3
	cm.radial_segments = 8
	rod.mesh = cm
	rod.material_override = _mat(Color(0.75, 0.76, 0.8))
	rod.rotation.z = PI * 0.5
	bar.add_child(rod)
	var plates := Node3D.new()
	plates.name = "Plates"
	bar.add_child(plates)
	_set_plates(bar, kg)
	return bar


func _set_plates(bar: Node3D, kg: int) -> void:
	var plates: Node3D = bar.get_node("Plates")
	if int(bar.get_meta("kg", -1)) == kg:
		return
	bar.set_meta("kg", kg)
	for c in plates.get_children():
		c.queue_free()
	var n := clampi(1 + (kg - 60) / 40, 1, 6)
	var cols := [Color(0.85, 0.2, 0.2), Color(0.2, 0.4, 0.85), Color(0.95, 0.8, 0.2), Color(0.25, 0.65, 0.3), Color(0.9, 0.9, 0.9), Color(0.2, 0.2, 0.22)]
	for s: float in [-1.0, 1.0]:
		for i in n:
			var p := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			var r := 0.25 - i * 0.012
			pm.top_radius = r
			pm.bottom_radius = r
			pm.height = 0.06
			pm.radial_segments = 20
			p.mesh = pm
			p.material_override = _mat(cols[i % cols.size()])
			p.rotation.z = PI * 0.5
			p.position = Vector3(s * (0.82 + i * 0.065), 0, 0)
			plates.add_child(p)


# ================================================================ 진행 (서버·혼자 연습)
func _physics_process(delta: float) -> void:
	if is_client():
		return
	var now := net_now()
	if t0 < 0.0:
		if is_server():
			_wait_time += delta
			var all_loaded := true
			for m in online_match.get("members", []):
				if not _loaded.has(int(m.id)) and Net._peer_alive(int(m.id)):
					all_loaded = false
			if not (all_loaded or _wait_time > LOAD_WAIT_MAX):
				return
		t0 = now + START_DELAY
		state = State.PLAYING
		_begin_setup(0, t0, 0)
		return
	match phase:
		"setup":
			if now >= phase_end or _all_ready():
				_begin_count()
		"count":
			if now >= go_t:
				phase = "lift"
				phase_end = go_t + Logic.DUR[lift] + 1.0
				_emit(["ph", lift, phase, phase_end, go_t, lift_seed, attempt])
		"lift":
			_bots_tick(now)
			if now >= phase_end or _all_results():
				_finalize_lift()
		"result":
			_bots_tick(now)
			if now >= phase_end:
				if attempt + 1 < ATTEMPTS:
					_begin_setup(lift, now, attempt + 1)
				elif lift < 2:
					_begin_setup(lift + 1, now, 0)
				else:
					_end()
	if phase == "count" or phase == "lift" or phase == "result":
		_vis_t -= delta
		if _vis_t <= 0.0:
			_vis_t = 1.0 / VIS_HZ
			_send_bot_vis(now)


func _begin_setup(l: int, at: float, att: int) -> void:
	lift = l
	attempt = att
	ready_.clear()
	phase = "setup"
	phase_end = at + (SETUP_SEC if att == 0 else SETUP_SEC_2)
	lift_seed = _rng.randi() % 1000000
	_emit(["ph", lift, phase, phase_end, 0.0, lift_seed, attempt])
	for slot in _bot:
		var b: Dictionary = _bot[slot]
		var a := 0
		if att == 0:
			var dd := clampf(float(b.skill) * 0.75 + _rng.randf_range(-0.2, 0.15), 0.0, 1.0)
			a = int(round(dd * MAX_ADD / STEP)) * STEP
		else:
			# 2차: 1차에 성공했으면 조금 더 무겁게, 실패했으면 같거나 조금 가볍게
			var prev: Dictionary = tries[slot][l][0]
			if bool(prev.get("ok", false)):
				a = mini(int(adds[slot][l]) + _rng.randi_range(1, 4) * STEP, MAX_ADD)
			else:
				a = maxi(int(adds[slot][l]) - _rng.randi_range(0, 3) * STEP, 0)
		adds[slot][l] = a
		ready_[slot] = true
		_emit(["kg", slot, l, a, true])
	# 혼자 연습 이전 종목 결과가 없으면 비움
	for f in fighters:
		if not _is_live_human(f) and not _bot.has(f.slot):
			ready_[f.slot] = true


func _begin_count() -> void:
	phase = "count"
	go_t = net_now() + COUNT_SEC
	phase_end = go_t
	_emit(["ph", lift, phase, phase_end, go_t, lift_seed, attempt])
	# 봇 결과 미리 정함: 무거울수록 실패하기 쉬움
	for slot in _bot:
		var b: Dictionary = _bot[slot]
		var dd := float(adds[slot][lift]) / MAX_ADD
		var p := clampf(1.05 - 1.15 * dd + (float(b.skill) - 0.5) * 0.6, 0.03, 0.97)
		var dur: float = Logic.DUR[lift]
		b.ok = _rng.randf() < p
		b.t_done = dur * (_rng.randf_range(0.35, 0.85) if b.ok else _rng.randf_range(0.5, 1.0))
		b.peak = 1.0 if b.ok else _rng.randf_range(0.25, 0.85)
		b.sent = false
		b.dd = dd


func _all_ready() -> bool:
	for f in fighters:
		if _is_live_human(f) and not ready_.has(f.slot):
			return false
	return true


func _all_results() -> bool:
	for f in fighters:
		if (_is_live_human(f) or _bot.has(f.slot)) and (cur[f.slot] as Dictionary).is_empty():
			return false
	return true


func _is_live_human(f: Fighter) -> bool:
	if net_role == NetRole.OFFLINE:
		return f.slot == my_slot
	return f.peer_id != 0 and Net._peer_alive(f.peer_id)


## 봇: 정해 둔 시각에 성공·실패
func _bots_tick(now: float) -> void:
	var t := now - go_t
	for slot in _bot:
		var b: Dictionary = _bot[slot]
		if not b.has("ok") or bool(b.get("sent", true)):
			continue
		if t >= float(b.t_done):
			b.sent = true
			_set_result(slot, lift, bool(b.ok), clampf(1.0 - float(b.t_done) / Logic.DUR[lift], 0.0, 1.0), "" if b.ok else ["바가 기울어 무너졌어요", "시간 초과", "힘이 부족했어요"][_rng.randi_range(0, 2)])


## 봇 동작 (모양만): 성공이면 t_done 까지 1 로, 실패면 peak 까지 올라갔다 떨어뜨림
func _bot_vis(slot: int, now: float) -> Array:
	var b: Dictionary = _bot[slot]
	if not b.has("ok") or phase == "setup":
		return [0.0, 0.0, 0.0]
	var t := now - go_t
	if t < 0.0:
		return [0.0, 0.0, 0.0]
	var td := float(b.t_done)
	var p := 0.0
	var tilt := sin(t * 1.7 + slot) * 0.3 * float(b.get("dd", 0.3))
	var mood := 0.3
	if bool(b.ok):
		p = clampf(t / td, 0.0, 1.0)
		p = p * p * (3.0 - 2.0 * p)
		p += sin(t * 9.0 + slot) * 0.03 * (1.0 - p)
		mood = 0.6 if t < td else 1.0
		if t >= td:
			tilt = 0.0
	else:
		var k := clampf(t / (td * 0.75), 0.0, 1.0)
		p = float(b.peak) * k
		tilt *= 1.0 + 2.0 * k
		mood = 0.2 - k * 0.9
		if t >= td:
			p = 0.0
			tilt = 1.0 if slot % 2 == 0 else -1.0
			mood = -1.0
	return [clampf(p, 0.0, 1.0), clampf(tilt, -1.0, 1.0), mood]


func _send_bot_vis(now: float) -> void:
	var out := {}
	for slot in _bot:
		out[slot] = _bot_vis(slot, now)
	if is_server():
		broadcast(["vb", out], false)
	else:
		for slot in out:
			vis[slot] = out[slot]


## 이번 시도 결과 (한 번만). 저장은 on_server_message("r") 에서 — 서버·화면 같은 길
func _set_result(slot: int, l: int, ok: bool, q: float, why: String) -> void:
	if l != lift or not (cur[slot] as Dictionary).is_empty():
		return
	_emit(["r", slot, l, ok, weight_of(slot, l), q, why, attempt])


## 종목 기록: 성공한 시도 중 가장 무거운 것(같으면 quality), 성공이 없으면 마지막 실패
func _best(slot: int, l: int) -> Dictionary:
	var best: Dictionary = {}
	var last_fail: Dictionary = {}
	for t: Dictionary in tries[slot][l]:
		if t.is_empty():
			continue
		if bool(t.ok):
			if best.is_empty() or int(t.kg) > int(best.kg) or (int(t.kg) == int(best.kg) and float(t.q) > float(best.q)):
				best = t
		else:
			last_fail = t
	return best if not best.is_empty() else last_fail


func _finalize_lift() -> void:
	for f in fighters:
		if (cur[f.slot] as Dictionary).is_empty():
			_set_result(f.slot, lift, false, 0.0, "기록 없음")
	phase = "result"
	phase_end = net_now() + RESULT_SEC
	_emit(["ph", lift, phase, phase_end, go_t, lift_seed, attempt])


func _order() -> Array:
	var order: Array = fighters.duplicate()
	order.sort_custom(func(a: Fighter, b: Fighter):
		if total_of(a.slot) != total_of(b.slot):
			return total_of(a.slot) > total_of(b.slot)
		return quality_of(a.slot) > quality_of(b.slot))
	return order


func team_total(tm: int) -> int:
	var sum := 0
	for f in fighters:
		if f.team == tm:
			sum += total_of(f.slot)
	return sum


func _end() -> void:
	_ended = true
	phase = "done"
	state = State.ENDED
	var order := _order()
	var placements := []
	var rank := []
	var players := []
	var r := 0
	var prev := -1
	for i in order.size():
		var f: Fighter = order[i]
		var tot := total_of(f.slot)
		if i == 0 or tot != prev:
			r = i + 1
		prev = tot
		rank.append({"slot": f.slot, "rank": r, "total": tot})
		players.append({"rank": r, "name": f.display_name, "key": participant(f).key,
			"team": Teams.team_name(f.team) if f.team >= 0 else "", "detail": individual_detail(f), "slot": f.slot})
		if teams < 2:
			placements.append({"rank": r, "members": [participant(f)], "team": ""})
	var win := ""
	if teams >= 2:
		var tl: Array = []
		for tm in teams:
			tl.append(tm)
		tl.sort_custom(func(a, b): return team_total(a) > team_total(b))
		var tr := 0
		var tprev := -1
		for i in tl.size():
			var tm: int = tl[i]
			if i == 0 or team_total(tm) != tprev:
				tr = i + 1
			tprev = team_total(tm)
			placements.append({"rank": tr, "members": fighters.filter(func(f): return f.team == tm).map(func(f): return participant(f)), "team": Teams.team_name(tm)})
		win = ("%s 승리! 팀 3대 합계 %dkg" % [Teams.team_name(tl[0]), team_total(tl[0])]) if tl.size() < 2 or team_total(tl[0]) != team_total(tl[1]) else "무승부!"
	else:
		var top: Fighter = order[0] if not order.is_empty() else null
		win = ("%s 우승! 3대 %dkg — 진짜 헬창 인정!" % [top.display_name, total_of(top.slot)]) if top and total_of(top.slot) > 0 else "모두 실패… 다시 헬스장으로!"
	_emit(["end", rank, win])
	report_result(placements, players if teams >= 2 else [])


func _emit(msg: Array) -> void:
	if is_server():
		broadcast(msg)
	on_server_message(msg)


# ================================================================ 메시지
func on_client_message(pid: int, msg: Array) -> void:
	if msg.is_empty() or not _slot_of_peer.has(pid):
		return
	var slot: int = _slot_of_peer[pid]
	match String(msg[0]):
		"loaded":
			_loaded[pid] = true
		"kg":
			if msg.size() >= 4 and int(msg[1]) == lift and phase == "setup":
				var a := clampi(int(msg[2]) / STEP * STEP, 0, MAX_ADD)
				adds[slot][lift] = a
				if bool(msg[3]):
					ready_[slot] = true
				else:
					ready_.erase(slot)
				_emit(["kg", slot, lift, a, bool(msg[3])])
		"res":
			if msg.size() >= 6 and int(msg[1]) == lift and int(msg[5]) == attempt and (phase == "lift" or phase == "count"):
				_set_result(slot, lift, bool(msg[2]), clampf(float(msg[3]), 0.0, 1.0), String(msg[4]).left(40))
		"v":
			if msg.size() >= 4:
				broadcast(["v", slot, float(msg[1]), float(msg[2]), float(msg[3])], false, pid)


func on_server_message(msg: Array) -> void:
	if msg.is_empty():
		return
	match String(msg[0]):
		"ph":
			lift = int(msg[1])
			phase = String(msg[2])
			phase_end = float(msg[3])
			go_t = float(msg[4])
			lift_seed = int(msg[5])
			attempt = int(msg[6]) if msg.size() > 6 else 0
			if t0 < 0.0:
				t0 = maxf(net_now(), 0.01)
			state = State.PLAYING
			if phase == "setup":
				ready_.clear()
				_fail_drop.clear()
				for slot in cur.keys():
					cur[slot] = {}
				for slot in vis.keys():
					vis[slot] = [0.0, 0.0, 0.0]
				if my_slot >= 0:
					my_add = int(adds[my_slot][lift])
				if not is_server():
					Sfx.play("whistle", -6.0)
			elif (phase == "count" or phase == "lift") and _logic_seed != lift_seed:
				_start_my_logic()
		"kg":
			var slot := int(msg[1])
			if slot >= 0 and slot < fighters.size():
				adds[slot][int(msg[2])] = int(msg[3])
				if bool(msg[4]):
					ready_[slot] = true
				else:
					ready_.erase(slot)
		"r":
			var rs := int(msg[1])
			var rl := int(msg[2])
			var ra := clampi(int(msg[7]) if msg.size() > 7 else 0, 0, ATTEMPTS - 1)
			if rs >= 0 and rs < fighters.size() and rl >= 0 and rl < 3:
				var res := {"ok": bool(msg[3]), "kg": int(msg[4]), "q": float(msg[5]), "why": String(msg[6])}
				tries[rs][rl][ra] = res
				results[rs][rl] = _best(rs, rl)
				if rl == lift and ra == attempt:
					cur[rs] = res
				if not bool(msg[3]):
					_fail_drop[rs] = Time.get_ticks_msec() / 1000.0
				if not is_server():
					_on_result_fx(rs, bool(msg[3]))
		"v":
			var vs := int(msg[1])
			if vs != my_slot:
				vis[vs] = [float(msg[2]), float(msg[3]), float(msg[4])]
		"vb":
			for k in msg[1]:
				if int(k) != my_slot:
					vis[int(k)] = msg[1][k]
		"end":
			_ended = true
			phase = "done"
			state = State.ENDED
			final_rank = msg[1]
			winner_text = String(msg[2])
			if not is_server():
				Sfx.play("win" if (not final_rank.is_empty() and int(final_rank[0].slot) == my_slot) else "award_fanfare", -2.0)


func _on_result_fx(slot: int, ok: bool) -> void:
	var f := _fighter_at(slot)
	if f == null:
		return
	var near := slot == my_slot
	if ok:
		if near:
			Sfx.play("award_cheer", -2.0)
			Sfx.play("count_go", -4.0)
		if near:
			f.voice("win", 0.0)
		if not near:
			popup_text(f.global_position + Vector3(0, 2.4, 0), "성공! %dkg" % int((cur[slot] as Dictionary).get("kg", 0)), Color(1.0, 0.85, 0.3))
	else:
		if near:
			Sfx.play("lose", -2.0)
			Sfx.play("rock_land", 0.0, 0.8)
		if not near:
			popup_text(f.global_position + Vector3(0, 2.4, 0), "실패…", Color(0.7, 0.8, 1.0))


func _fighter_at(slot: int) -> Fighter:
	return fighters[slot] if slot >= 0 and slot < fighters.size() else null


# ================================================================ 이 PC: 무게 정하기 · 미니게임
func change_add(delta_kg: int) -> void:
	if phase != "setup" or my_slot < 0 or ready_.has(my_slot):
		return
	my_add = clampi(my_add + delta_kg, 0, MAX_ADD)
	adds[my_slot][lift] = my_add
	Sfx.play("click", -4.0, 1.0 + my_add / 200.0)
	_send_kg(false)


func set_ready(on: bool) -> void:
	if phase != "setup" or my_slot < 0:
		return
	if on:
		ready_[my_slot] = true
	else:
		ready_.erase(my_slot)
	Sfx.play("ready_on" if on else "ready_off", -2.0)
	_send_kg(on)


func _send_kg(on: bool) -> void:
	if is_client():
		send_to_server(["kg", lift, my_add, on])
	else:
		_emit(["kg", my_slot, lift, my_add, on])


func _start_my_logic() -> void:
	if my_slot < 0:
		return
	logic = Logic.new()
	logic.setup(lift, float(adds[my_slot][lift]) / MAX_ADD, lift_seed + my_slot * 7919)
	_logic_lift = lift
	_logic_seed = lift_seed
	_sent_res = false
	_last_events = 0


func press(side: int) -> void:
	if logic == null or _logic_lift != lift or not (phase == "count" or phase == "lift"):
		return
	logic.press(side)


func _input(event: InputEvent) -> void:
	if is_server() or Settings.popup_open:
		return
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.physical_keycode:
		KEY_A, KEY_LEFT, KEY_F:
			press(0)
		KEY_D, KEY_RIGHT, KEY_J:
			press(1)
		KEY_W, KEY_UP:
			change_add(STEP)
		KEY_S, KEY_DOWN:
			change_add(-STEP)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if phase == "setup":
				set_ready(not ready_.has(my_slot))


func _process(delta: float) -> void:
	if is_server():
		return
	var now := net_now()
	if logic and _logic_lift == lift:
		if not logic.started and now >= go_t and (phase == "count" or phase == "lift"):
			logic.started = true
			Sfx.play("count_go", -2.0)
		# 서버 시계(go_t 부터 흐른 시간)에 맞춰 진행 — 화면이 버벅여도 제한 시간이 늘지 않게 (한 번에 1/60초씩)
		if logic.started:
			var target := now - go_t
			var guard := 0
			while logic.t < target - 0.0005 and not logic.done and guard < 240:
				logic.step(minf(1.0 / 60.0, target - logic.t))
				guard += 1
		_play_logic_events()
		if logic.done and not _sent_res:
			_sent_res = true
			if is_client():
				send_to_server(["res", lift, logic.ok, logic.quality, logic.why, attempt])
			else:
				_set_result(my_slot, lift, logic.ok, logic.quality, logic.why)
		if is_client() and (phase == "count" or phase == "lift" or phase == "result"):
			_vis_t -= delta
			if _vis_t <= 0.0:
				_vis_t = 1.0 / VIS_HZ
				send_to_server(["v", logic.progress(), logic.tilt(), logic.mood()], false)
	_animate_all(delta, now)
	_update_camera(delta)


func _play_logic_events() -> void:
	for e in logic.events:
		if int(e[3]) <= _last_events:
			continue
		_last_events = int(e[3])
		match String(e[1]):
			"good":
				Sfx.play("ready_ping", -4.0, 1.2)
			"bad":
				Sfx.play("error", -2.0)
			"empty":
				Sfx.play("click", -8.0, 0.7)
			"perfect":
				Sfx.play("award_medal", -4.0, 1.3)
			"ok":
				Sfx.play("ready_ping", -6.0, 0.9)
			"miss":
				Sfx.play("error", -2.0, 0.8)
			"tap":
				Sfx.play("kick", -12.0, randf_range(0.9, 1.2))
			"unbalanced":
				Sfx.play("click", -6.0, 0.6)
			"false":
				Sfx.play("whistle", 0.0, 1.3)


# ================================================================ 화면: 인형·바벨·보조·카메라
func _animate_all(delta: float, now: float) -> void:
	var lifting := phase == "count" or phase == "lift" or phase == "result"
	for f in fighters:
		var st: Dictionary = _stations.get(f.slot, {})
		if st.is_empty():
			continue
		var p := 0.0
		var tilt := 0.0
		var mood := 0.0
		var r: Dictionary = cur[f.slot] if phase != "done" else {}
		if f.slot == my_slot and logic and _logic_lift == lift and lifting:
			p = logic.progress()
			tilt = logic.tilt()
			mood = logic.mood()
		elif vis.has(f.slot) and lifting:
			p = float(vis[f.slot][0])
			tilt = float(vis[f.slot][1])
			mood = float(vis[f.slot][2])
		if not r.is_empty():
			if bool(r.ok):
				p = 1.0
				tilt = 0.0
				mood = 1.0
			else:
				var dt := Time.get_ticks_msec() / 1000.0 - float(_fail_drop.get(f.slot, 0.0))
				p = maxf(p * (1.0 - dt * 3.0), 0.0) if dt < 0.5 else 0.0
				tilt = (1.0 if tilt >= 0.0 else -1.0) * clampf(dt * 3.0, 0.0, 1.0)
				mood = -1.0
		var kind := lift + 1
		if phase == "done":
			kind = 0
		f.lift_mode = kind
		f.lift_p = lerpf(f.lift_p, p, clampf(delta * 10.0, 0.0, 1.0))
		f.lift_tilt = lerpf(f.lift_tilt, tilt, clampf(delta * 8.0, 0.0, 1.0))
		var active := phase == "lift" and r.is_empty()
		f.lift_strain = 0.9 if active else (0.25 if phase == "count" else 0.0)
		f.cheer_pose = 1.0 if phase == "done" and not final_rank.is_empty() and int(final_rank[0].slot) == f.slot else 0.0
		(st.rack as Node3D).visible = lift == 0 and phase != "done"
		(st.bench as Node3D).visible = lift == 1 and phase != "done"
		var bar: Node3D = st.bar
		bar.visible = phase != "done"
		_set_plates(bar, weight_of(f.slot, lift))
		var q := 1.0 - f.lift_p
		var bt := f.lift_tilt * 0.22
		match lift:
			0:
				bar.position = Vector3(0, 1.38 - 0.42 * q + 0.0, -0.08)
			1:
				bar.position = Vector3(0, 0.78 + 0.5 * f.lift_p, -0.35)
			_:
				bar.position = Vector3(0, 0.27 + 0.56 * f.lift_p, 0.32)
		if not r.is_empty() and not bool(r.ok) and lift != 1:
			bar.position.y = maxf(bar.position.y, 0.27)
		bar.rotation = Vector3(0, 0, bt)
		# 보조 캐릭터: 잘하면 박수·환호, 위험하면 머리 감싸기
		var sp: Fighter = st.spotter
		var m := 0
		if mood > 0.35:
			m = 1
		elif mood < -0.25:
			m = -1
		if not r.is_empty():
			m = 2 if bool(r.ok) else -2
		if phase == "setup" or phase == "done":
			m = 0 if phase == "setup" else (2 if total_of(f.slot) > 0 else -1)
		sp.cheer_pose = 1.0 if m == 2 else (0.5 if m == 1 else 0.0)
		sp.worry_pose = 1.0 if m < 0 else 0.0
		if int(st.mood) != m or now - float(st.mood_t) > 2.5:
			st.mood = m
			st.mood_t = now
			var bub: Label3D = st.bubble
			var lines: Dictionary = {
				2: ["가볍다 가벼워!!", "이게 헬창이지!", "개쩐다!!"],
				1: ["좋아 좋아!", "할 수 있어!", "하나 더!"],
				0: ["집중!", "숨 크게!", "가보자고"] if phase != "setup" else ["얼마 칠래?", "오늘 컨디션 좋아?", "욕심내지 마~"],
				-1: ["버텨!!", "위험해!", "으아아"],
				-2: ["괜찮아…", "다음엔 된다", "아이고 허리…"],
			}
			var arr: Array = lines[m]
			bub.text = String(arr[randi() % arr.size()])
			bub.modulate = [Color(0.7, 0.8, 1.0), Color(1.0, 0.5, 0.45), Color(1, 1, 1), Color(0.6, 1.0, 0.6), Color(1.0, 0.9, 0.3)][m + 2]
		# 벤치프레스: 보조는 머리 쪽 뒤에서
		var base_pos: Vector3 = (st.root as Node3D).global_position
		var sp_goal := base_pos + (Vector3(0.0, 0.02, -2.0) if lift == 1 and phase != "done" else Vector3(1.45, 0.02, -0.9))
		sp.global_position = sp.global_position.lerp(sp_goal, clampf(delta * 4.0, 0.0, 1.0))


func _update_camera(delta: float) -> void:
	if _camera == null:
		return
	var me := my_slot if my_slot >= 0 else 0
	var c: Vector3 = (_stations[me].root as Node3D).global_position if _stations.has(me) else Vector3.ZERO
	var pos := c + Vector3(0, 2.6, 7.5)
	var look := c + Vector3(0, 1.0, 0)
	match phase:
		"count", "lift":
			match lift:
				0:
					pos = c + Vector3(1.2, 2.0, 4.6)
					look = c + Vector3(0, 1.0, 0)
				1:
					pos = c + Vector3(2.4, 2.9, 2.6)
					look = c + Vector3(0, 0.7, -0.4)
				_:
					pos = c + Vector3(1.4, 1.6, 4.4)
					look = c + Vector3(0, 0.75, 0)
		"result":
			pos = c + Vector3(0, 3.2, 9.0)
			look = c + Vector3(0, 1.0, 0)
		"done":
			pos = Vector3(0, c.y + 4.0, 6.0 + fighters.size() * 1.6)
			look = Vector3(0, c.y + 1.0, 0)
	var k := clampf(delta * 3.0, 0.0, 1.0)
	_cam_pos = _cam_pos.lerp(pos, k)
	_cam_look = _cam_look.lerp(look, k)
	_camera.global_position = _cam_pos
	_camera.look_at(_cam_look, Vector3.UP)


# ================================================================ 나가기
func on_player_left(pid: int) -> void:
	if _slot_of_peer.has(pid):
		var slot: int = _slot_of_peer[pid]
		if phase == "lift" or phase == "count":
			_set_result(slot, lift, false, 0.0, "나감")


func _on_net_disconnected() -> void:
	get_tree().create_timer(1.5).timeout.connect(func():
		if is_inside_tree():
			leave_to_menu())


func _exit_tree() -> void:
	if Net.game_message.is_connected(on_server_message):
		Net.game_message.disconnect(on_server_message)
	if Net.disconnected.is_connected(_on_net_disconnected):
		Net.disconnected.disconnect(_on_net_disconnected)
