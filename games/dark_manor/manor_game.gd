extends PartyGame
## 깜깜 저택 (기획: 프로젝트 문서 깜깜저택_기획.md) — 저택 · 역할 · 낮/저녁 흐름 · 행동 버튼(문·가구) · 조준 던지기 · 하트·기절 · 회복 사탕·좀비 사탕·잠복 · 간식 · 혼자 연습 봇 · 배고픔 탈락 · 관전
##
## 흐름 (서버가 정함, 모든 시각은 서버 시계)
##   역할 공개 → [1일] 저녁 270초 → 저녁 끝 판정 → [2일] 낮(회의 90초 → 투표 20초) → 저녁 … 최대 5일
##   낮 = 회의실에서 회의·투표 (원래 모습·이름). 저녁 = 어두운 저택에서 파밍·간식·전투 (이름 숨김)
##   저녁이 시작되면 살아 있는 사람 수만큼 간식이 가구 안에 숨음 (방 하나에 하나). 가구를 뒤져 찾으면 바로 먹음 (하루 1개)
##   저녁이 끝날 때 간식을 못 먹은 사람은 탈락 → 관전만 (채팅 못 함). 아침(낮)에 탈락자 이름만 알림
## 행동 버튼: 밀치기 키(왼쪽 클릭·E·터치)를 누르면 — 가구 뒤지기, 문 열고 닫기 (밀치기 없음). 사탕은 F·R·Z
## 공격: 오른쪽 클릭을 누른 채 조준(터치: 조준 버튼) → 왼쪽 클릭으로 솜뭉치 던지기
## 온라인: 서버가 규칙·문·역할·채팅 대상을 정하고, 내 캐릭터는 내 PC 가 움직여 위치를 보냄 (무궁화와 같은 방식)
##   역할은 본인에게만 보냄. 채팅은 서버가 '말한 사람이 보이는 사람'에게만 보냄 (밤엔 이름 없이)
## 개발용: 서버 환경 변수 SPW_MANOR_DOLLS=N → 가만히 서성이는 '테스트 인형' N개를 넣음 (게임 규칙상 봇 없음)
##         SPW_MANOR_FAST=1 → 페이즈를 아주 짧게 (흐름 확인용)

const HUD_SCRIPT := preload("res://games/dark_manor/manor_hud.gd")
const MANSION := preload("res://games/dark_manor/mansion.gd")
const Sync := preload("res://scripts/core/fighter_sync.gd")
const Settings := preload("res://scripts/core/settings.gd")
const BOT := preload("res://games/dark_manor/manor_bot.gd")
const GEAR := preload("res://games/dark_manor/manor_gear.gd")

const MAX_DAYS := 5
const PHASE_SEC := {"role": 6.0, "evening": 270.0, "day": 90.0, "vote": 20.0, "revote": 15.0, "verdict": 5.0}
const PHASE_FAST := {"role": 4.0, "evening": 30.0, "day": 8.0, "vote": 6.0, "revote": 5.0, "verdict": 3.0}
const PHASE_NAMES := {"role": "역할 공개", "evening": "저녁", "day": "낮 · 회의", "vote": "낮 · 투표", "revote": "낮 · 재투표", "verdict": "낮 · 결과", "end": "끝"}
const VOTE_PHASES := ["vote", "revote"]
const SEARCH_SEC := 1.0              ## 가구 뒤지는 시간 (그동안 못 움직임)
const REACH := 1.6                   ## 가구 앞·문까지 손이 닿는 거리
const HUNGER_WARN := 30.0
const ZOMBIES := {6: 1, 7: 1, 8: 2, 9: 2, 10: 2, 11: 2, 12: 3}
const MOVE_SPEED := 5.0
const DOOR_REACH := 1.9
const LOCKED_PHASES := ["role", "day", "vote", "revote", "verdict"]       ## 회의실 자리에 앉아 못 움직임
const CHAT_RANGE_DAY := 15.0
const CHAT_RANGE_NIGHT := 7.0
const MANSION_Y := 40.0

# 던지기 (조준 모드에서 왼쪽 클릭): 베개 솜뭉치. 맞으면 하트 1
const HEARTS := 5
const THROW_CD := 0.8
const PROJ_SPEED := 19.0
const PROJ_GRAV := 7.0
const PROJ_LIFE := 1.6
# 사탕 (원안 '치료제'·'감염자의 피'): 겉모습·소리·시간·회복량이 똑같음. 쓰는 사람만 구별
const FEED_DOWNED := 0.5             ## 기절한 사람에게 먹이기
const FEED_AWAKE := 3.0              ## 멀쩡한 사람(나 포함)에게 먹이기
const FEED_REACH := 1.6              ## 먹이는 거리 (캐릭터끼리 0.8m 보다 가까이 못 붙어서 원안 1m 보다 조금 넓게)
const CANDY_HEAL := 2
const BAG := 2                       ## 가방 칸 (아이템 하나씩)
# 아이템 (원안 8장, 근접 무기 없음): 저녁 시작마다 목표 수(살아 있는 수 × 비율)에서 모자란 만큼만 가구에 숨김
const ITEM_RATES := {"candy": 0.65, "balloon": 0.65, "paint": 0.65, "light": 0.3, "helmet": 0.3}   ## 헬멧만 내림, 나머지 올림
const ITEM_NAMES := {"candy": "회복 사탕", "balloon": "물풍선", "paint": "물감총", "light": "손전등", "helmet": "헬멧"}
const BALLOON_AMMO := 3
const PAINT_AMMO := 2
const WEAPONS := {                   ## 조준해서 던지는(쏘는) 것: 속도·중력·날아가는 시간·하트 피해·쿨타임
	"sock": {"speed": 19.0, "grav": 7.0, "life": 1.6, "dmg": 1, "cd": 0.8},
	"balloon": {"speed": 15.0, "grav": 11.0, "life": 1.6, "dmg": 2, "cd": 1.0},
	"paint": {"speed": 26.0, "grav": 1.5, "life": 0.42, "dmg": 0, "cd": 0.8},     # 약 10m, 피해 없음
}
const PICK_REACH := 1.8
const DOWNED_SPEED := 1.2
const AIM_ASSIST_DEG := 7.0          ## 터치: 조준점 가까이(이 각도 안) 보이는 상대 쪽으로 살짝 보정
const BOT_COUNT := 7                 ## 혼자 연습: 나 + 봇 7 = 8명 (좀비 2)
const ZOMBIE_EYE := 15.0             ## 좀비 눈: 저녁에 벽·닫힌 문 없이 보이는 상대의 이름·편 (이 거리까지)

const SNAPSHOT_HZ := 20.0
const SEND_HZ := 30.0
const HISTORY_SEC := 1.0

var mansion: Node3D
var phase := ""                      ## role · evening · day · vote · end
var day := 0
var phase_t0 := 0.0                  ## 서버 시각
var phase_t1 := 0.0
var my_role := ""                    ## 이 PC 사람의 편: human / zombie (서버는 모두 알고 있음 — roles)
var my_allies: Array = []            ## 좀비: 동료 이름
var roles := {}                      ## (서버·오프라인) slot -> "human" / "zombie"
var result_text := ""
var night_k := 0.0                   ## 0 = 낮 조명, 1 = 저녁 (부드럽게)
var food_total := 0
var food_eaten := 0
var fed := false                     ## 이 PC 사람이 오늘 간식을 먹었나
var out_names: Array = []            ## 지난 저녁에 탈락한 사람 (낮에 알림)
var searching := -1                  ## 이 PC: 뒤지는 중인 가구 번호
var search_t := 0.0
var spectating: Fighter
var _fed := {}                       ## (권한 쪽) slot -> true
var _food := {}                      ## (권한 쪽) 가구 번호 -> true (간식 있음)
var _food_n := 0

var _slot_of_peer := {}
var _loaded := {}
var _wait_time := 0.0
var _started := false
var _snap_timer := 0.0
var _send_timer := 0.0
var _fast := false
var _rng := RandomNumberGenerator.new()
var _env: Environment
var _sun: DirectionalLight3D
var _env_day := {}
var _my_light: OmniLight3D
var _push_e_removed: Array = []
var hud: Control
var hearts := HEARTS                 ## 이 PC 사람의 하트
var candies := 0                     ## 이 PC: 가방 속 회복 사탕 수
var bag: Array = [{}, {}]            ## 이 PC: 가방 2칸 {k: 종류, n: 남은 발, c: 물감 색}
var sel := 0                         ## 이 PC: 고른 칸
var floor_items := {}                ## 바닥 아이템 id -> {item, pos, node}
var _gear := {}                      ## slot -> 겉모습 (들고 있는 아이템·헬멧·손전등·물감)
var _bag := {}                       ## (권한 쪽) slot -> [칸0, 칸1]
var _sel := {}                       ## (권한 쪽) slot -> 고른 칸
var _item_in := {}                   ## (권한 쪽) 가구 id -> 숨은 아이템 (안 찾으면 다음 저녁에도 그대로)
var _floor := {}                     ## (권한 쪽) id -> {item, pos}
var _floor_seq := 0
var _marks := {}                     ## (권한 쪽) slot -> {색: 이 날 낮이 끝나면 지워짐}
# 점수·기록 (원안 10.2, 끝나면 모두 공개)
var _score := {}                     ## slot -> 점수
var _score_log := {}                 ## slot -> [[이유, 점수]]
var _first_role := {}                ## slot -> 처음 편
var _infected_day := {}              ## slot -> 좀비 사탕을 먹은 날
var _turned_day := {}                ## slot -> 좀비가 된 날
var _out_why := {}                   ## slot -> 탈락 원인
var _vote_log: Array = []            ## [{day, round, picks: [[누가, 누구]], exec}]
var _paint_log: Array = []           ## [[날, 쏜 사람, 맞은 사람, 색 번호]]
var _food_log: Array = []            ## [[날, 이름]]
var _hit_by := {}                    ## slot -> {때린 slot: true} (일어나면 초기화)
var _down_by := {}                   ## slot -> 기절시킨 기록 (마지막 기절)
var _hh_down := {}                   ## 오늘 사람이 사람을 기절시킴: 맞은 slot -> 때린 slot
var _rescued := {}                   ## "구한 slot:구해진 slot" -> 날 (같은 상대 하루 1번)
var result_data := {}                ## (클라이언트) 끝난 뒤 공개되는 기록
var zcandy := false                  ## 이 PC: 좀비 사탕을 가짐 (좀비만)
var feeding := {}                    ## 이 PC: 먹이는 중 {kind: "heal"/"zombie", slot, t, need, downed, h0}
var _zc_holder := -1                 ## (권한 쪽) 오늘 좀비 사탕을 가진 좀비 slot
var _feed_start := {}                ## (권한 쪽) slot -> {kind, slot, t} 먹이기 시작 기록
var touch_aim_button := true         ## TouchControls: 조준 버튼 보이기
var touch_push_label := "행동"
var _hearts := {}                    ## (권한 쪽) slot -> 하트
var _last_throw := {}                ## (권한 쪽) slot -> 마지막으로 던진 시각
var _projs: Array = []               ## 날아가는 솜뭉치 {id, owner, pos, vel, t, sim, node}
var _proj_seq := 0
var _proj_mesh: Mesh
var _proj_mat: Material
var _bots := {}                      ## (혼자 연습) slot -> 봇 머리
var nav_ready := false
var vote_cands: Array = []           ## 투표 후보 slot (투표 = 살아 있는 모두, 재투표 = 동점자)
var my_vote := -2                    ## 이 PC: 고른 후보 slot, -1 = 기권, -2 = 아직
var vote_result := {}                ## 마지막 결과 {counts: [[이름, 표]], abstain, exec, revote, cands}
var _votes := {}                     ## (권한 쪽) slot -> 고른 slot (-1 기권)
var _eye_t := 0.0
var _nav_iter0 := -1


func _ready() -> void:
	Sfx.bgm("")
	_rng.randomize()
	_fast = OS.get_environment("SPW_MANOR_FAST") != ""
	var entries := _entries()
	mansion = MANSION.new()
	mansion.position = Vector3(0, MANSION_Y, 0)
	add_child(mansion)
	mansion.build(entries.size(), is_server())
	_spawn_fighters(entries)
	if not _bots.is_empty():
		_build_nav()
	if is_server():
		return
	_setup_input()
	_find_lighting()
	if human:
		human.cam_default_len = 3.0
		if human.spring_arm:
			human.spring_arm.spring_length = 3.0
			human.cam_room_clamp = true
		_my_light = OmniLight3D.new()
		_my_light.position = Vector3(0, 1.8, 0)
		_my_light.omni_range = 6.5
		_my_light.light_color = Color(1.0, 0.85, 0.6)
		_my_light.light_energy = 0.0
		_my_light.shadow_enabled = false
		human.add_child(_my_light)
	if is_client():
		Net.game_message.connect(on_server_message)
		Net.disconnected.connect(_on_net_disconnected)
		send_loaded_when_settled()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HUD_SCRIPT.new()
	hud.game = self
	layer.add_child(hud)
	add_common_ui(layer)


func _exit_tree() -> void:
	if Net.game_message.is_connected(on_server_message):
		Net.game_message.disconnect(on_server_message)
	if Net.disconnected.is_connected(_on_net_disconnected):
		Net.disconnected.disconnect(_on_net_disconnected)
	# 밀치기 키에서 뺐던 E 를 되돌림 (다른 게임에서는 E = 밀치기)
	for ev in _push_e_removed:
		if InputMap.has_action(&"push"):
			InputMap.action_add_event(&"push", ev)
	_push_e_removed.clear()


## 조작: 밀치기 키(왼쪽 클릭·E) = 행동 (try_interact), 오른쪽 클릭 = 조준
func _setup_input() -> void:
	pass


# ================================================================ 참가자
func _entries() -> Array:
	var entries: Array = []
	if is_online_match():
		for m in online_match.members:
			entries.append({"peer": int(m.id), "name": String(m.nick)})
		var dolls := int(OS.get_environment("SPW_MANOR_DOLLS")) if is_server() else int(online_match.get("dolls", 0))
		for b in dolls:
			entries.append({"peer": 0, "name": "인형 %d" % (b + 1)})
	else:
		# 혼자 연습: 봇과 함께 (봇도 간식을 찾고, 좀비 봇은 사람을 노림)
		entries.append({"peer": 0, "name": "나"})
		var n := int(OS.get_environment("SPW_MANOR_BOTS")) if OS.get_environment("SPW_MANOR_BOTS") != "" else BOT_COUNT
		for b in n:
			entries.append({"peer": 0, "name": "봇 %d" % (b + 1), "bot": true})
	return entries


func _spawn_fighters(entries: Array) -> void:
	var my_id := int(online_match.get("my_id", 0))
	var spots: Array = mansion.spawn_points
	for i in entries.size():
		var e: Dictionary = entries[i]
		var f := Fighter.new()
		f.game = self
		f.slot = i
		f.peer_id = e.peer
		f.display_name = e.name
		f.move_speed = MOVE_SPEED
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
		f.body_color = Fighter.SLOT_COLORS[i % Fighter.SLOT_COLORS.size()]
		f.look = i
		var sp: Vector3 = spots[i % spots.size()]
		var ring := float(i / spots.size())
		var a := float(i) * 2.4
		f.position = mansion.position + sp + Vector3(cos(a), 0, sin(a)) * (0.8 + ring * 1.2) + Vector3(0, 0.2, 0)
		f.rotation.y = a
		f.aim_enabled = true
		if bool(e.get("bot", false)):
			f.set_meta(&"bot", true)
		elif not f.is_human and not f.remote:
			f.set_meta(&"doll", true)
		add_child(f)
		fighters.append(f)
		if not is_server():
			var gr := GEAR.new()
			gr.show_beam = not f.is_human
			f.visual.add_child(gr)
			_gear[i] = gr
		if f.is_human:
			human = f
		_hearts[i] = HEARTS
		if bool(e.get("bot", false)):
			var b = BOT.new()
			b.game = self
			b.f = f
			b.rng.seed = _rng.randi()
			_bots[i] = b


## 혼자 연습: 봇 길찾기 그물을 저택 충돌 모양(벽·바닥·경사로·가구)으로 구움. 문은 빼고 구움 (지나갈 수 있는 길)
func _build_nav() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.cell_size = 0.2
	nm.cell_height = 0.05
	nm.agent_radius = 0.4
	nm.agent_height = 1.6
	nm.agent_max_climb = 0.4
	nm.agent_max_slope = 40.0
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, mansion._body)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	var reg := NavigationRegion3D.new()
	reg.navigation_mesh = nm
	add_child(reg)
	reg.global_transform = mansion.global_transform
	_nav_iter0 = NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map)


func is_doll(f: Fighter) -> bool:
	return f.has_meta(&"doll")


# ================================================================ 권한 쪽 (서버·혼자 연습) — 흐름
func _authority() -> bool:
	return net_role != NetRole.CLIENT


func _dur(p: String) -> float:
	if p == "evening" and OS.get_environment("SPW_MANOR_EVE") != "":
		return float(OS.get_environment("SPW_MANOR_EVE"))          # 개발용: 저녁 길이
	return float((PHASE_FAST if _fast else PHASE_SEC).get(p, 10.0))


func _begin(now: float) -> void:
	_started = true
	state = State.PLAYING
	state_time = 0.0
	_assign_roles()
	_set_phase("role", 0, now)


func _assign_roles() -> void:
	var n := fighters.size()
	var z := int(ZOMBIES.get(clampi(n, 6, 12), 1)) if n >= 6 else 1
	var order: Array = range(n)
	for i in range(n - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	for i in n:
		roles[i] = "human"
	for k in z:
		roles[int(order[k])] = "zombie"
	for i in n:
		_first_role[i] = roles[i]
	var zombie_names := []
	for i in n:
		if roles[i] == "zombie":
			zombie_names.append(fighters[i].display_name)
	# 역할은 본인에게만
	for f in fighters:
		var allies: Array = zombie_names.filter(func(nm): return nm != f.display_name) if roles[f.slot] == "zombie" else []
		_emit_to(f, ["role", roles[f.slot], allies])
	if is_server():
		print("[manor] #%d 역할: 좀비 %s" % [room_id(), ", ".join(PackedStringArray(zombie_names))])


func _set_phase(p: String, d: int, now: float) -> void:
	var t1 := now + _dur(p)
	_emit(["ph", p, d, now, t1])
	if is_server():
		Net.set_room_day(room_id(), d)
	match p:
		"day":
			_reset_hearts()
			_seat_everyone()
		"evening":
			_start_evening()


func _next_phase(now: float) -> void:
	match phase:
		"role":
			_set_phase("evening", 1, now)
		"evening":
			_resolve_evening()
			if phase == "end":
				return
			if day >= MAX_DAYS:
				_finish("human", "%d일을 버텼어요!" % MAX_DAYS)
				return
			_set_phase("day", day + 1, now)
		"day":
			var all: Array = []
			for f in alive_fighters():
				all.append(f.slot)
			_begin_vote(all, "vote", now)
		"vote", "revote":
			_resolve_vote(now)
		"verdict":
			_set_phase("evening", day, now)


# ================================================================ 투표 (원안 6장)
## 권한 쪽: 투표 시작. 후보를 먼저 알리고 페이즈를 바꿈
func _begin_vote(cands: Array, p: String, now: float) -> void:
	_votes.clear()
	_emit(["vcands", cands])
	_set_phase(p, day, now)


## 권한 쪽: 표를 셈 — 기권(안 한 사람 포함)이 살아 있는 사람의 과반이면 처형 없음, 아니면 최다 득표 한 명 처형.
## 최다가 동점이면 그 사람들로 재투표 (재투표도 동점·기권 과반이면 처형 없음). 처형된 사람의 편은 공개 안 함
func _resolve_vote(now: float) -> void:
	var alive := alive_fighters()
	var n := alive.size()
	var counts := {}
	for c in vote_cands:
		counts[int(c)] = 0
	var abst := 0
	for f in alive:
		var v := int(_votes.get(f.slot, -1))
		var tf := _fighter_at(v)
		if v != f.slot and counts.has(v) and tf != null and not tf.dead:
			counts[v] = int(counts[v]) + 1
		else:
			abst += 1
	var rows: Array = []
	for c in counts:
		var cf := _fighter_at(int(c))
		if cf and int(counts[c]) > 0:
			rows.append([cf.display_name, int(counts[c])])
	rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	var res := {"counts": rows, "abstain": abst, "exec": "", "revote": false, "cands": []}
	var exec_slot := -1
	if abst * 2 <= n:
		var best := 0
		for c in counts:
			best = maxi(best, int(counts[c]))
		var tops: Array = []
		for c in counts:
			if best > 0 and int(counts[c]) == best:
				tops.append(int(c))
		if tops.size() == 1:
			exec_slot = int(tops[0])
		elif tops.size() > 1 and phase == "vote":
			res.revote = true
			for t in tops:
				res.cands.append(_fighter_at(int(t)).display_name)
			_emit(["vres", res])
			_begin_vote(tops, "revote", now)
			return
	if exec_slot >= 0:
		res.exec = _fighter_at(exec_slot).display_name
	_emit(["vres", res])
	var picks: Array = []
	for f in alive:
		var v := int(_votes.get(f.slot, -1))
		var vt := _fighter_at(v)
		picks.append([f.display_name, vt.display_name if counts.has(v) and v != f.slot and vt != null else "기권"])
	_vote_log.append({"day": day, "round": "재투표" if phase == "revote" else "투표", "picks": picks,
		"exec": _fighter_at(exec_slot).display_name if exec_slot >= 0 else ""})
	if exec_slot >= 0:
		var ex := _fighter_at(exec_slot)
		_out_why[exec_slot] = "처형 (%d일째)" % day
		var bad := _side(exec_slot) == "zombie"
		for f in alive:
			if int(_votes.get(f.slot, -1)) == exec_slot and f.slot != exec_slot:
				_add_score(f, ("좀비 처형에 투표 (%s)" if bad else "사람 처형에 투표 (%s)") % ex.display_name, 60 if bad else -40)
		_drop_all(_fighter_at(exec_slot))         # 처형된 사람의 아이템은 회의실 바닥(그 자리)에 — 다음 저녁부터 주움
		_emit(["exec", exec_slot])
		_check_victory()
		if phase == "end":
			return
	_set_phase("verdict", day, now)


## 투표 (사람 PC·터치 버튼): slot = 후보, -1 = 기권. 끝나기 전엔 바꿀 수 있음
func cast_vote(slot: int) -> void:
	if human == null or human.dead or not (phase in VOTE_PHASES) or slot == human.slot:
		return
	if slot >= 0 and not vote_cands.has(slot):
		return
	my_vote = slot
	if is_client():
		send_to_server(["vote", slot])
	else:
		_take_vote(human, slot)


func _take_vote(f: Fighter, slot: int) -> void:
	if f.dead or not (phase in VOTE_PHASES) or slot == f.slot:
		return
	if slot >= 0 and not vote_cands.has(slot):
		return
	_votes[f.slot] = slot


## 봇 표 (혼자 연습): 좀비 봇은 동료 말고 — 나를 맞힌 사람·표가 몰린 사람, 사람 봇은 나를 맞힌 사람·표가 몰린 사람, 아니면 기권 반반
func bot_vote(f: Fighter, grudge: Dictionary, rng: RandomNumberGenerator) -> void:
	var zombie: bool = roles.get(f.slot, "") == "zombie"
	var tally := {}
	for v in _votes.values():
		tally[int(v)] = int(tally.get(int(v), 0)) + 1
	var best := -1
	var best_s := 0.0
	for c in vote_cands:
		var cs := int(c)
		if cs == f.slot:
			continue
		if zombie and roles.get(cs, "") == "zombie":
			continue
		var sc := (3.0 if grudge.has(cs) else 0.0) + float(tally.get(cs, 0)) * 0.6 + rng.randf() * 2.0
		if sc > best_s:
			best_s = sc
			best = cs
	if best < 0 or (best_s < 2.2 and rng.randf() < (0.3 if zombie else 0.55)):
		best = -1
	_take_vote(f, best)


## 저녁 시작 (권한 쪽): 간식을 가구에 숨김 — 살아 있는 사람 수만큼, 방 하나에 하나
func _start_evening() -> void:
	_activate_latents()
	_check_victory()
	if phase == "end":
		return
	_fed.clear()
	_food.clear()
	var alive := alive_fighters()
	var by_room := {}
	for c in mansion.containers:
		var ri := int(c.room)
		if ri < 0:
			continue
		if not by_room.has(ri):
			by_room[ri] = []
		by_room[ri].append(int(c.id))
	var room_ids: Array = by_room.keys()
	for i in range(room_ids.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t = room_ids[i]
		room_ids[i] = room_ids[j]
		room_ids[j] = t
	var n := mini(alive.size(), room_ids.size())
	for k in n:
		var list: Array = by_room[room_ids[k]]
		_food[int(list[_rng.randi_range(0, list.size() - 1)])] = true
	# 테스트 인형은 굶지 않음 (개발용)
	for f in alive:
		if is_doll(f):
			_fed[f.slot] = true
	_food_n = n
	_emit(["food", _fed.size(), _food_n, false])
	_expire_marks()
	_stock_items()
	if is_server():
		print("[manor] #%d %d일째 저녁: 간식 %d개" % [room_id(), day, _food.size()])


## 저녁 끝 (권한 쪽): 간식 못 먹은 사람 탈락 → 승패
func _resolve_evening() -> void:
	var outs := []
	for f in alive_fighters():
		# 간식을 못 먹었거나, 좀비가 기절한 채로 저녁이 끝나면 탈락
		var starve := not _fed.has(f.slot) and OS.get_environment("SPW_MANOR_NOHUNGER") == ""     # 개발용: 굶어도 안 탈락
		if starve or (f.downed and roles.get(f.slot, "") == "zombie"):
			outs.append(f.slot)
			_out_why[f.slot] = ("배고픔 (%d일째 저녁)" % day) if starve else ("기절한 채 저녁이 끝남 (%d일째)" % day)
			# 좀비를 기절시켜 탈락에 기여: 마지막으로 기절시킨 공격 기록끼리 100점을 나눔
			if f.downed and roles.get(f.slot, "") == "zombie":
				var cs: Array = (_down_by.get(f.slot, {}) as Dictionary).keys()
				for a in cs:
					_add_score(_fighter_at(int(a)), "좀비 기절시켜 탈락 (%s)" % f.display_name, int(100 / cs.size()))
			# 사람이 기절시킨 사람이 배고파 탈락하면 -50 더
			if starve and _hh_down.has(f.slot):
				_add_score(_fighter_at(int(_hh_down[f.slot])), "기절시킨 사람이 굶어 탈락 (%s)" % f.display_name, -50)
	_hh_down.clear()
	# 안 쓴 좀비 사탕은 저녁이 끝나면 사라짐
	var zh := _fighter_at(_zc_holder)
	_zc_holder = -1
	_send_inv(zh)
	_feed_start.clear()
	for slot in outs:
		_drop_all(fighters[int(slot)])
	_emit(["outs", outs])
	_check_victory()


func _eliminate(f: Fighter) -> void:
	f.downed = false
	f.aiming = false
	f.dead = true
	f.visible = false
	f.collision_layer = 0
	f.velocity = Vector3.ZERO


## 승패: 좀비가 다 없으면 사람 승, 좀비 수 ≥ 나머지면 좀비 승, 모두 탈락하면 무승부
func _check_victory() -> void:
	var z := 0
	var h := 0
	var latent := 0
	for f in alive_fighters():
		if roles.get(f.slot, "") == "zombie":
			z += 1
		else:
			h += 1                                  # 잠복 좀비는 아직 사람으로 셈
			if roles.get(f.slot, "") == "latent":
				latent += 1
	if z + h == 0:
		_finish("draw", "모두 탈락했어요 — 무승부")
	elif z == 0 and latent == 0:
		_finish("human", "꼬마 좀비가 모두 사라졌어요!")
	elif z >= h:
		_finish("zombie", "좀비가 저택을 차지했어요!")


func _finish(side: String, why: String) -> void:
	var zs := PackedStringArray()
	for f in fighters:
		if roles.get(f.slot, "") == "zombie":
			zs.append(f.display_name)
		elif roles.get(f.slot, "") == "latent":
			zs.append(f.display_name + "(잠복)")
	var head: String = {"human": "사람 승리!", "zombie": "꼬마 좀비 승리!", "draw": "무승부"}.get(side, "")
	_emit(["result", _build_result(side, head, why)])
	_emit(["end", "%s\n%s\n\n꼬마 좀비: %s" % [head, why, ", ".join(zs)]])


## 끝났을 때 속한 편: 좀비·잠복 좀비 = 좀비 편 (승리 보너스·같은 편 판정)
func _side(slot: int) -> String:
	return "zombie" if String(roles.get(slot, "")) in ["zombie", "latent"] else "human"


func _add_score(f: Fighter, why: String, pts: int) -> void:
	if f == null or pts == 0:
		return
	_score[f.slot] = int(_score.get(f.slot, 0)) + pts
	if not _score_log.has(f.slot):
		_score_log[f.slot] = []
	_score_log[f.slot].append([why, pts])


## 권한 쪽: 끝 — 승리 보너스·생존 점수를 더하고 모든 정체·기록을 모아 공개
func _build_result(side: String, head: String, why: String) -> Dictionary:
	for f in fighters:
		if side != "draw" and _side(f.slot) == side:
			_add_score(f, "이긴 편", 300)
		if not f.dead and not _out_why.has(f.slot):
			_add_score(f, "끝까지 살아남음", 100)
	var lk := looks()
	var rows: Array = []
	for f in fighters:
		var r := String(roles.get(f.slot, "human"))
		var turned := ""
		if _turned_day.has(f.slot):
			turned = "%d일째 저녁 (%d일째에 사탕)" % [int(_turned_day[f.slot]), int(_infected_day.get(f.slot, 0))]
		elif r == "latent":
			turned = "잠복 (%d일째에 사탕)" % int(_infected_day.get(f.slot, 0))
		rows.append({"slot": f.slot, "name": f.display_name, "key": participant(f).key,
			"first": String(_first_role.get(f.slot, r)), "last": r, "turned": turned,
			"out": String(_out_why.get(f.slot, "생존")), "score": int(_score.get(f.slot, 0)),
			"log": _score_log.get(f.slot, []), "look": lk.get(participant(f).key, []), "bot": _bots.has(f.slot)})
	rows.sort_custom(func(a, b): return int(a.score) > int(b.score) if int(a.score) != int(b.score) else String(a.name) < String(b.name))
	var rank := 0
	var prev := -999999
	for i in rows.size():
		if int(rows[i].score) != prev:
			rank = i + 1
			prev = int(rows[i].score)
		rows[i]["rank"] = rank
	return {"side": side, "head": head, "why": why, "days": day, "rows": rows,
		"votes": _vote_log, "paint": _paint_log, "food": _food_log}


## 아침: 살아 있는 사람을 회의 의자로 (내 캐릭터는 각자 PC 가 옮김)
func _seat_everyone() -> void:
	var k := -1
	for f in fighters:
		k += 1                                  # 의자 = 처음 자리 번호 (탈락자 자리는 비어 있음)
		if f.dead:
			continue
		var pos: Vector3 = mansion.seat_pos(k) + Vector3(0, 0.25, 0)
		var yaw: float = mansion.seat_yaw(k)
		if f.remote:
			send_to_peer(f.peer_id, ["tp", pos, yaw])
		else:
			_teleport(f, pos, yaw)


func _teleport(f: Fighter, pos: Vector3, yaw: float) -> void:
	f.global_position = pos
	f.velocity = Vector3.ZERO
	f.knock = Vector3.ZERO
	f.rotation.y = yaw
	if f.pitch_pivot:
		f.pitch_pivot.rotation.y = 0.0


## 권한 쪽 메시지 보내기: 서버면 모두에게, 혼자 연습이면 이 PC 에서 바로 처리
func _emit(msg: Array) -> void:
	if is_server():
		broadcast(msg)
		_apply_authority(msg)
	else:
		on_server_message(msg)


## 한 사람에게만 (역할 등 비밀)
func _emit_to(f: Fighter, msg: Array) -> void:
	if is_server():
		if f.remote:
			send_to_peer(f.peer_id, msg)
	elif f == human:
		on_server_message(msg)


## 서버도 페이즈 상태는 들고 있어야 함 (서버는 on_server_message 를 안 거침)
func _apply_authority(msg: Array) -> void:
	match String(msg[0]):
		"ph":
			phase = String(msg[1])
			day = int(msg[2])
			phase_t0 = float(msg[3])
			phase_t1 = float(msg[4])
		"door":
			mansion.set_door(int(msg[1]), bool(msg[2]))
		"food":
			food_eaten = int(msg[1])
			food_total = int(msg[2])
		"outs":
			for slot in msg[1]:
				_eliminate(fighters[int(slot)])
		"exec":
			_eliminate(fighters[int(msg[1])])
		"vcands":
			vote_cands = msg[1]
		"down":
			_apply_down(_fighter_at(int(msg[1])), bool(msg[2]))
		"result":
			result_data = msg[1] if msg[1] is Dictionary else {}
		"end":
			phase = "end"
			state = State.ENDED
			state_time = 0.0
			result_text = String(msg[1])


## 문 열기·닫기 요청 (권한 쪽에서 판정)
func _try_door(f: Fighter, i: int) -> void:
	if i < 0 or i >= mansion.doors.size() or f.dead or phase != "evening":
		return
	var dp: Vector3 = mansion.door_world_pos(i)
	if f.global_position.distance_to(dp + Vector3(0, 0.5, 0)) > DOOR_REACH + 1.2:
		return
	var open: bool = not bool(mansion.doors[i].open)
	if not open:
		# 닫히는 자리에 사람이 있으면 닫지 않음
		for o in fighters:
			if not o.dead and Vector2(o.global_position.x - dp.x, o.global_position.z - dp.z).length() < 0.85 \
					and absf(o.global_position.y - dp.y) < 2.0:
				return
	_emit(["door", i, open])


# ================================================================ 매 프레임
func _physics_process(delta: float) -> void:
	var now := net_now()
	match net_role:
		NetRole.SERVER:
			_server_tick(delta, now)
		NetRole.CLIENT:
			_client_tick(delta, now)
		NetRole.OFFLINE:
			state_time += delta
			if not _started and state_time >= 0.6:
				_begin(now)
			_phase_tick(now)
	_lock_movement()
	_doll_tick(delta)
	_step_projs(delta)
	if not nav_ready and _nav_iter0 >= 0 and NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) > _nav_iter0:
		nav_ready = true
	if _authority() and not _bots.is_empty() and _started:
		for b in _bots.values():
			b.tick(delta)


func _phase_tick(now: float) -> void:
	if not _authority() or not _started or phase == "end" or phase == "":
		return
	if now >= phase_t1:
		_next_phase(now)


## 역할 공개·아침·투표 동안은 제자리 (자리에 앉아 있음)
func _lock_movement() -> void:
	if phase in LOCKED_PHASES:
		for f in fighters:
			if not f.remote:
				f.lock_timer = maxf(f.lock_timer, 0.15)
				f.intent_jump = false
	# 가구 뒤지는 동안·일으키는 동안 제자리
	if searching >= 0 and human:
		human.lock_timer = maxf(human.lock_timer, 0.1)
	# 기절: 점프 못 함
	for f in fighters:
		if f.downed and not f.remote:
			f.intent_jump = false


## 테스트 인형: 천천히 서성임 (게임에는 안 나옴)
func _doll_tick(delta: float) -> void:
	if not _authority():
		return
	for f in fighters:
		if not is_doll(f) or f.dead:
			continue
		var t := float(f.get_meta(&"wander_t", 0.0)) - delta
		if t <= 0.0:
			t = _rng.randf_range(1.5, 4.0)
			var a := _rng.randf() * TAU
			f.set_meta(&"wander_dir", Vector3(cos(a), 0, sin(a)) * (_rng.randf_range(0.3, 0.7) if _rng.randf() < 0.7 else 0.0))
		f.set_meta(&"wander_t", t)
		f.intent_move = f.get_meta(&"wander_dir", Vector3.ZERO) if is_playing() else Vector3.ZERO


func _process(delta: float) -> void:
	if is_server():
		return
	mansion.animate_doors(delta)
	mansion.animate_containers(delta)
	# 조명: 저녁이면 어둡게 (2초에 걸쳐)
	var want := 1.0 if phase == "evening" else 0.0
	night_k = move_toward(night_k, want, delta / 2.0)
	_apply_lighting(night_k)
	# 저녁: 모두 유령 잠옷, 이름표 숨김 (누군지 모르게). 좀비 눈 — 좀비에겐 보이는 상대의 이름·편
	var eve := phase == "evening"
	_eye_t -= delta
	var refresh := _eye_t <= 0.0
	if refresh:
		_eye_t = 0.3
	var zeye := eve and human != null and my_role == "zombie" and not human.dead
	for f in fighters:
		f.set_ghost(eve and not f.dead)
		if f.name_tag == null or f == human:
			continue
		if not zeye:
			f.name_tag.visible = not eve and not f.dead
			if f.name_tag.text != f.display_name:
				f.name_tag.text = f.display_name
				f.name_tag.modulate = Color.WHITE
		elif refresh:
			var seen := not f.dead and can_see(human, f, ZOMBIE_EYE)
			f.name_tag.visible = seen
			if seen:
				var ally := my_allies.has(f.display_name)
				f.name_tag.text = "%s · %s" % [f.display_name, "동료" if ally else "사람"]
				f.name_tag.modulate = Color(0.55, 1.0, 0.45) if ally else Color(1.0, 0.85, 0.8)
	# 가구 뒤지기 (1초) — 다 뒤지면 서버에 알림
	if searching >= 0:
		search_t += delta
		var cp: Vector3 = mansion.container_world_pos(searching)
		if human == null or human.dead or human.is_stunned() or phase != "evening" \
				or Vector2(human.global_position.x - cp.x, human.global_position.z - cp.z).length() > REACH + 0.6:
			searching = -1
		elif search_t >= SEARCH_SEC:
			var c := searching
			searching = -1
			if is_client():
				send_to_server(["search", c])
			else:
				_do_search(human, c)
	_update_feeding(delta)
	if human:
		human.aim_enabled = phase == "evening" and not human.dead
		if not human.aim_enabled:
			human.touch_aim = false
		touch_push_label = "던지기" if human.aiming else "행동"
		human.feeding = not feeding.is_empty()
		if phase != "evening" or human.dead or human.downed:
			human.light_on = false
	for slot in _gear:
		var gf := _fighter_at(int(slot))
		if gf:
			_gear[slot].set_light(gf.light_on and phase == "evening" and not gf.dead and not gf.downed)
	_update_spectate()


## 한 버튼 (Fighter 가 밀치기 키 = 왼쪽 클릭·E 를 누른 순간 부름). 밀치기는 없음 — 늘 true
##   조준 중(오른쪽 클릭을 누른 채 · 터치는 조준 버튼) → 솜뭉치 던지기
##   아니면 가구 → 뒤지기, 문 → 열고 닫기
func try_interact(f: Fighter) -> bool:
	if f != human:
		return true
	if f.dead or phase in ["role", "end", ""] or phase in LOCKED_PHASES:
		return true
	if f.aiming:
		_throw_local()
		return true
	var target := _interact_target()
	if target.is_empty():
		return true
	match String(target.kind):
		"pick":
			_send_or_do(["pick", int(target.i)])
		"container":
			searching = int(target.i)
			search_t = 0.0
			Sfx.play("pickup", -12.0, 0.8)
			mansion.open_container(searching)
		"door":
			if is_client():
				send_to_server(["door", int(target.i)])
			else:
				_try_door(human, int(target.i))
	return true


## 지금 버튼을 누르면 할 일: {kind: "container"/"door", i, name} (없으면 {})
func _interact_target() -> Dictionary:
	if human == null:
		return {}
	var p := human.global_position
	if phase == "evening" and not human.downed:
		var best_id := -1
		var bd := PICK_REACH
		for id in floor_items:
			var d := Vector2(p.x - (floor_items[id].pos as Vector3).x, p.z - (floor_items[id].pos as Vector3).z).length()
			if d < bd and absf(p.y - (floor_items[id].pos as Vector3).y) < 1.5:
				bd = d
				best_id = int(id)
		if best_id >= 0:
			return {"kind": "pick", "i": best_id, "name": "%s 줍기" % item_label(floor_items[best_id].item)}
	var ci: int = mansion.nearest_container(p, REACH) if phase == "evening" and not human.downed else -1
	var di: int = mansion.nearest_door(p, DOOR_REACH)
	var cd := INF
	var dd := INF
	if ci >= 0:
		cd = Vector2(p.x - mansion.container_world_pos(ci).x, p.z - mansion.container_world_pos(ci).z).length()
	if di >= 0:
		dd = Vector2(p.x - mansion.door_world_pos(di).x, p.z - mansion.door_world_pos(di).z).length()
	if ci >= 0 and cd <= dd:
		return {"kind": "container", "i": ci, "name": String(mansion.containers[ci].name)}
	if di >= 0:
		return {"kind": "door", "i": di, "name": "문 닫기" if bool(mansion.doors[di].open) else "문 열기"}
	return {}


## HUD: 지금 버튼으로 할 수 있는 것 (없으면 "")
func interact_hint() -> String:
	if human == null or human.dead or phase in ["role", "end", ""] or phase in LOCKED_PHASES:
		return ""
	if human.aiming:
		return ""
	if searching >= 0:
		return "뒤지는 중…"
	if not feeding.is_empty():
		return "사탕 먹이는 중…" if int(feeding.slot) != human.slot else "사탕 먹는 중…"
	var ft := _feed_target(false)
	if ft and ft.downed and candies > 0:
		return "F  회복 사탕 먹이기 (기절한 사람)"
	var t := _interact_target()
	if t.is_empty():
		return ""
	return ("%s 뒤지기" % t.name) if t.kind == "container" else String(t.name)


## HUD 진행 막대: 0~1 (없으면 -1)
func progress_ratio() -> float:
	if searching >= 0:
		return clampf(search_t / SEARCH_SEC, 0.0, 1.0)
	if not feeding.is_empty():
		return clampf(float(feeding.t) / float(feeding.need), 0.0, 1.0)
	return -1.0


# ================================================================ 던지기 · 하트 · 기절
## 이 PC: 조준점(화면 가운데) 쪽으로 솜뭉치를 던짐
## 이 PC: 조준점(화면 가운데) 쪽으로 던짐 — 고른 칸이 물풍선·물감총이면 그것, 아니면 솜뭉치(무한)
func _throw_local() -> void:
	if human.downed or phase != "evening" or human.cooldown_timer > 0.0:
		return
	var wk := _weapon_of(bag, sel)
	var w: Dictionary = WEAPONS[wk]
	var ray := human.aim_ray()
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 40.0, 1 | 2)
	q.exclude = [human.get_rid()]
	var hit := space.intersect_ray(q)
	var target: Vector3 = hit.position if hit else from + dir * 40.0
	if human.touch_mode:
		target = _aim_assist(from, dir, target)
	var origin := _hand_pos(human)
	var vel := _launch_vel(origin, target, wk)
	var col := int((bag[sel] as Dictionary).get("c", 0)) if wk == "paint" else 0
	_proj_seq += 1
	var id := human.slot * 100000 + _proj_seq
	human.cooldown_total = float(w.cd)
	human.cooldown_timer = float(w.cd)
	human.push_anim = 0.3
	human.voice("push")
	Sfx.play("dash", -10.0, 1.5 if wk != "paint" else 2.0)
	if is_client():
		_spawn_proj(id, human.slot, origin, vel, false, wk, col)
		send_to_server(["throw", id, origin, vel, wk])
	else:
		_authority_throw_checked(human, id, origin, vel, wk, 0)


## 고른 칸으로 던질 것: 물풍선·물감총(남은 발이 있으면), 아니면 솜뭉치
static func _weapon_of(b: Array, i: int) -> String:
	if i < 0 or i >= b.size():
		return "sock"
	var it: Dictionary = b[i]
	var k := String(it.get("k", ""))
	if (k == "balloon" or k == "paint") and int(it.get("n", 0)) > 0:
		return k
	return "sock"


## 터치 조준 보정: 시선과 AIM_ASSIST_DEG 안쪽에 있는 보이는 상대가 있으면 그 가슴 쪽으로
func _aim_assist(from: Vector3, dir: Vector3, target: Vector3) -> Vector3:
	var best_a := deg_to_rad(AIM_ASSIST_DEG)
	var best := target
	for o in fighters:
		if o == human or o.dead:
			continue
		var c := o.global_position + Vector3(0, 1.0, 0)
		var to := c - from
		if to.length() > 25.0:
			continue
		var a := dir.angle_to(to)
		if a < best_a and can_see(human, o, 25.0):
			best_a = a
			best = c
	return best


func _hand_pos(f: Fighter) -> Vector3:
	return f.global_position + Vector3(0, 1.55, 0) + f.global_transform.basis.x * 0.3


## origin 에서 target 으로 날아가는 첫 속도 (중력만큼 살짝 위로)
func _launch_vel(origin: Vector3, target: Vector3, wk: String = "sock") -> Vector3:
	var w: Dictionary = WEAPONS[wk]
	var sp := float(w.speed)
	var d := target - origin
	var t := clampf(d.length() / sp, 0.02, float(w.life))
	var v := d / t
	v.y += 0.5 * float(w.grav) * t
	return v.limit_length(sp * 1.3)


## 권한 쪽: 던지기 확정 (서버·혼자 연습). except_pid = 이미 그린 사람(던진 사람)
func _authority_throw(f: Fighter, id: int, origin: Vector3, vel: Vector3, except_pid: int, wk: String = "sock", col: int = 0) -> void:
	_last_throw[f.slot] = net_now()
	_spawn_proj(id, f.slot, origin, vel, true, wk, col)
	if is_server():
		broadcast(["proj", id, f.slot, origin, vel, wk, col], true, except_pid)


## 권한 쪽: 가방의 물풍선·물감총을 한 발 씀 (고른 칸) → 던지기. 없으면 솜뭉치로
func _authority_throw_checked(f: Fighter, id: int, origin: Vector3, vel: Vector3, wk: String, except_pid: int) -> void:
	var col := 0
	if wk != "sock":
		var b := _bag_of(f.slot)
		var i := int(_sel.get(f.slot, 0))
		var it: Dictionary = b[i]
		if String(it.get("k", "")) != wk or int(it.get("n", 0)) <= 0:
			wk = "sock"
		else:
			col = int(it.get("c", 0))
			it.n = int(it.n) - 1
			if int(it.n) <= 0:
				b[i] = {}                       # 다 쓴 물풍선·물감총은 사라짐 (다음 저녁에 채움)
			_send_bag(f)
	_authority_throw(f, id, origin, vel, except_pid, wk, col)


## 봇: target 을 노려 던짐 (spread = 빗나가는 정도, 라디안). 물풍선이 있으면 그걸 먼저
func bot_throw(f: Fighter, target: Vector3, spread: float) -> void:
	if f.dead or f.downed or phase != "evening" or f.cooldown_timer > 0.0:
		return
	var wk := "sock"
	var b := _bag_of(f.slot)
	for i in BAG:
		if String((b[i] as Dictionary).get("k", "")) == "balloon":
			_sel[f.slot] = i
			wk = "balloon"
			break
	var origin := _hand_pos(f)
	var d := (target - origin).rotated(Vector3.UP, _rng.randf_range(-spread, spread))
	d.y += _rng.randf_range(-spread, spread) * d.length()
	_proj_seq += 1
	f.cooldown_total = float(WEAPONS[wk].cd)
	f.cooldown_timer = float(WEAPONS[wk].cd)
	f.push_anim = 0.3
	f.voice("push")
	_authority_throw_checked(f, f.slot * 100000 + _proj_seq, origin, _launch_vel(origin, origin + d, wk), wk, 0)


func _spawn_proj(id: int, owner_slot: int, origin: Vector3, vel: Vector3, sim: bool, wk: String = "sock", col: int = 0) -> void:
	if not WEAPONS.has(wk):
		wk = "sock"
	var w: Dictionary = WEAPONS[wk]
	var p := {"id": id, "owner": owner_slot, "pos": origin, "vel": vel, "t": 0.0, "sim": sim, "node": null,
		"wk": wk, "c": col, "g": float(w.grav), "life": float(w.life)}
	if not is_server():
		if _proj_mesh == null:
			var sm := SphereMesh.new()
			sm.radius = 0.16
			sm.height = 0.3
			sm.radial_segments = 10
			sm.rings = 6
			_proj_mesh = sm
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.97, 0.95, 0.9)
			m.emission_enabled = true
			m.emission = Color(0.5, 0.5, 0.55)           # 깜깜한 저녁에도 날아가는 게 보이게
			_proj_mat = m
		var mi := MeshInstance3D.new()
		mi.mesh = _proj_mesh
		mi.material_override = _proj_mat
		if wk != "sock":
			var c: Color = Color(0.35, 0.6, 1.0) if wk == "balloon" else GEAR.PAINT_COLORS[clampi(col, 0, 3)]
			var m2 := StandardMaterial3D.new()
			m2.albedo_color = c
			m2.emission_enabled = true
			m2.emission = c * 0.5
			mi.material_override = m2
			mi.scale = Vector3.ONE * (1.25 if wk == "balloon" else 0.55)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = origin
		add_child(mi)
		p.node = mi
	_projs.append(p)


## 매 물리 프레임: 솜뭉치를 날림. 벽에 닿으면 사라짐, 권한 쪽은 사람에 닿았는지 판정
func _step_projs(delta: float) -> void:
	if _projs.is_empty():
		return
	var space := get_world_3d().direct_space_state
	var keep: Array = []
	for p in _projs:
		var prev: Vector3 = p.pos
		var v: Vector3 = p.vel
		v.y -= float(p.g) * delta
		var nxt := prev + v * delta
		p.vel = v
		p.t = float(p.t) + delta
		var done := float(p.t) > float(p.life)
		# 사람 (권한 쪽만 판정)
		if p.sim and not done:
			var victim := _proj_victim(int(p.owner), prev, nxt)
			if victim:
				_on_proj_hit(p, victim, nxt)
				done = true
		if not done:
			var q := PhysicsRayQueryParameters3D.create(prev, nxt, 1)
			var hit := space.intersect_ray(q)
			if hit:
				nxt = hit.position
				done = true
				_proj_poof(nxt, false, String(p.wk), int(p.c))
		p.pos = nxt
		if p.node:
			(p.node as Node3D).position = nxt
			(p.node as Node3D).rotation += Vector3(delta * 9.0, delta * 6.0, 0)
		if done:
			if p.node:
				(p.node as Node3D).queue_free()
		else:
			keep.append(p)
	_projs = keep


func _proj_victim(owner_slot: int, a: Vector3, b: Vector3) -> Fighter:
	var best: Fighter = null
	var best_t := INF
	for f in fighters:
		if f.dead or f.slot == owner_slot:
			continue
		var base := f.global_position
		for h in ([0.35, 0.95, 1.5] if not f.downed else [0.3]):
			var c := base + Vector3(0, h, 0)
			var ab := b - a
			var t := clampf((c - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if (a + ab * t).distance_to(c) < 0.5 and t < best_t:
				best_t = t
				best = f
	return best


## 권한 쪽: 맞음 → 솜뭉치 하트 -1, 물풍선 -2 (헬멧이 있으면 헬멧이 대신 깨짐), 물감총은 무늬만. 기절한 사람은 그대로
func _on_proj_hit(p: Dictionary, victim: Fighter, pos: Vector3) -> void:
	var wk := String(p.get("wk", "sock"))
	_emit(["phit", int(p.id), victim.slot, pos, wk, int(p.get("c", 0))])
	var att := _fighter_at(int(p.owner))
	if wk == "paint":
		_add_mark(victim, int(p.get("c", 0)))
		_paint_log.append([day, att.display_name if att else "?", victim.display_name, int(p.get("c", 0))])
		return
	if _bots.has(victim.slot):
		_bots[victim.slot].on_hit(att)
	if victim.downed or phase != "evening":
		return
	var push := Vector3((p.vel as Vector3).x, 0.0, (p.vel as Vector3).z).normalized() * 4.0 + Vector3(0, 1.5, 0)
	if _bag_take(victim.slot, "helmet"):
		_send_bag(victim)
		_emit(["helmet_break", victim.slot])
		_apply_push(victim, push * 0.5, 0.15, att)
		return
	var h := int(_hearts.get(victim.slot, HEARTS)) - int(WEAPONS[wk].dmg)
	_hearts[victim.slot] = maxi(h, 0)
	_emit_to(victim, ["hp", maxi(h, 0), ""])
	_apply_push(victim, push, 0.25, att)
	if att:
		if not _hit_by.has(victim.slot):
			_hit_by[victim.slot] = {}
		_hit_by[victim.slot][att.slot] = true
	if h <= 0:
		_down_by[victim.slot] = (_hit_by.get(victim.slot, {}) as Dictionary).duplicate()
		# 사람이 사람을 기절시킴: -50 (같은 상대 하루 1번)
		if att and _side(att.slot) == "human" and _side(victim.slot) == "human" and not _hh_down.has(victim.slot):
			_hh_down[victim.slot] = att.slot
			_add_score(att, "사람이 사람을 기절시킴 (%s)" % victim.display_name, -50)
		_emit(["down", victim.slot, true])


## 터지는 모습 (보기만): 솜뭉치 = 흰 솜, 물풍선 = 파란 물, 물감 = 그 색
func _proj_poof(pos: Vector3, big: bool, wk: String = "sock", col: int = 0) -> void:
	if is_server():
		return
	var parts := CPUParticles3D.new()
	parts.one_shot = true
	parts.emitting = true
	parts.amount = (14 if big else 7) * (2 if wk == "balloon" else 1)
	parts.lifetime = 0.5
	parts.explosiveness = 1.0
	parts.direction = Vector3.UP
	parts.spread = 180.0
	parts.initial_velocity_min = 1.5
	parts.initial_velocity_max = 3.5 if wk != "balloon" else 5.0
	parts.gravity = Vector3(0, -4 if wk == "sock" else -9, 0)
	parts.scale_amount_min = 0.5
	parts.scale_amount_max = 1.0
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	sm.radial_segments = 6
	sm.rings = 3
	parts.mesh = sm
	if wk == "sock":
		parts.material_override = _proj_mat
	else:
		var c: Color = Color(0.4, 0.65, 1.0) if wk == "balloon" else GEAR.PAINT_COLORS[clampi(col, 0, 3)]
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c * 0.5
		parts.material_override = m
	parts.position = pos
	add_child(parts)
	get_tree().create_timer(1.0).timeout.connect(parts.queue_free)


## 기절·깨어남 적용 (모든 쪽)
func _apply_down(f: Fighter, on: bool) -> void:
	if f == null or f.dead:
		return
	f.downed = on
	if not f.remote:
		f.move_speed = DOWNED_SPEED if on else MOVE_SPEED
		f.aiming = false
		f.touch_aim = false
	if f == human:
		if on:
			hearts = 0
			searching = -1
			feeding = {}
		if hud:
			hud.toast("기절했어요! 엉금엉금 기어서 도움을 받아요" if on else "다시 일어났어요!")
	elif on and human and not is_server() and f.global_position.distance_to(human.global_position) < 12.0:
		Sfx.play("bump", -6.0, 0.7)


# ================================================================ 사탕 (회복 사탕 · 좀비 사탕)
## 이 PC 키: 1·2 = 칸 고르기, F = 고른 아이템 쓰기 (회복 사탕 → 앞 사람·없으면 나 / 손전등 켜고 끄기),
## R = 나에게 (회복 사탕·물감총), G = 버리기, Z = 좀비 사탕 (좀비 동료면 넘겨주기·받기)
## 물풍선·물감총은 고른 채 조준해서 왼쪽 클릭
func _unhandled_input(event: InputEvent) -> void:
	if human == null or Settings.popup_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_1:
				select_slot(0)
			KEY_2:
				select_slot(1)
			KEY_F:
				use_selected(false)
			KEY_R:
				use_selected(true)
			KEY_G:
				drop_selected()
			KEY_Z:
				use_candy("zombie", false)


func select_slot(i: int) -> void:
	if human == null or human.dead:
		return
	sel = i
	_send_or_do(["sel", i])


## 고른 칸 쓰기 (터치 '쓰기' 버튼도). to_self = R
func use_selected(to_self: bool) -> void:
	if human == null or human.dead or phase != "evening":
		return
	var k := String((bag[sel] as Dictionary).get("k", ""))
	match k:
		"light":
			human.light_on = not human.light_on
			Sfx.play("pickup", -12.0, 1.6)
		"paint":
			if to_self:
				_send_or_do(["paintself"])
			elif hud:
				hud.toast("물감총: 조준(오른쪽 클릭)하고 왼쪽 클릭으로 쏴요 · R = 나에게")
		"balloon":
			if hud:
				hud.toast("물풍선: 조준(오른쪽 클릭)하고 왼쪽 클릭으로 던져요")
		"helmet":
			if hud:
				hud.toast("헬멧은 가방에 있으면 저절로 한 번 막아 줘요")
		_:
			# 고른 칸이 사탕이 아니어도 가방에 사탕이 있으면 사탕
			if candies > 0:
				use_candy("heal", to_self)
			elif hud and k == "":
				hud.toast("빈 칸이에요 (1·2 로 칸 고르기)")


func drop_selected() -> void:
	if human == null or human.dead or phase != "evening" or (bag[sel] as Dictionary).is_empty():
		return
	human.light_on = false
	_send_or_do(["drop"])


## 앞(FEED_REACH 안, 앞쪽)의 사람. downed_first 면 기절한 사람 먼저
func _feed_target(any_dir: bool) -> Fighter:
	if human == null:
		return null
	var p := human.global_position
	var fw := human.facing()
	var best: Fighter = null
	var bd := FEED_REACH
	for o in fighters:
		if o == human or o.dead:
			continue
		var to := o.global_position - p
		var d := Vector2(to.x, to.z).length()
		if d > FEED_REACH or absf(to.y) > 1.2:
			continue
		if not any_dir and not o.downed and Vector2(to.x, to.z).normalized().dot(Vector2(fw.x, fw.z).normalized()) < 0.3:
			continue
		var score := d - (1.0 if o.downed else 0.0)
		if score < bd:
			bd = score
			best = o
	return best


## 사탕 쓰기 시작 (터치 버튼도 이걸 부름)
func use_candy(kind: String, to_self: bool) -> void:
	if human == null or human.dead or human.downed or phase != "evening" or not feeding.is_empty() or searching >= 0:
		return
	var t: Fighter = human if to_self else _feed_target(false)
	if kind == "zombie":
		if my_role != "zombie":
			return
		var ally: Fighter = t if t != human else null
		if ally and my_allies.has(ally.display_name):
			# 좀비끼리 좀비 사탕 넘겨주기·(기절한 동료에게서) 받기
			if zcandy or ally.downed:
				_send_or_do(["zgive", ally.slot])
			return
		if not zcandy:
			if hud:
				hud.toast("좀비 사탕이 없어요")
			return
		if t == null or t == human:
			if hud:
				hud.toast("가까이에 먹일 사람이 없어요")
			return
	else:
		if candies <= 0:
			if hud:
				hud.toast("회복 사탕이 없어요 (가구를 뒤져 찾아요)")
			return
		if t == null:
			t = human
		if t == human and hearts >= HEARTS:
			if hud:
				hud.toast("하트가 다 차 있어요")
			return
	var need := FEED_AWAKE if (t == human or not t.downed) else FEED_DOWNED
	feeding = {"kind": kind, "slot": t.slot, "t": 0.0, "need": need, "downed": t.downed, "h0": hearts}
	_send_or_do(["feed0", kind, t.slot])
	Sfx.play("pickup", -14.0, 0.7)


func _send_or_do(msg: Array) -> void:
	if is_client():
		send_to_server(msg)
	elif human:
		_on_feed_msg(human, msg)
		_on_item_msg(human, msg)


## 권한 쪽: 가방 요청 (칸 고르기·버리기·줍기·물감 나에게)
func _on_item_msg(f: Fighter, msg: Array) -> void:
	match String(msg[0]):
		"sel":
			if msg.size() >= 2:
				_do_select(f, int(msg[1]))
		"drop":
			_do_drop(f)
		"pick":
			if msg.size() >= 2:
				_do_pick(f, int(msg[1]))
		"paintself":
			_do_paint_self(f)


## 클라이언트: 바닥 아이템 그리기 (빛나는 작은 상자 + 이름)
func _floor_add(id: int, it: Dictionary, pos: Vector3) -> void:
	if floor_items.has(id):
		return
	var e := {"item": it, "pos": pos, "node": null}
	if not is_server():
		var root := Node3D.new()
		root.position = pos + Vector3(0, 0.25, 0)
		add_child(root)
		var g := GEAR.new()
		root.add_child(g)
		g.position = Vector3(-0.36, -0.95, 0.3)       # 들고 있는 모양을 바닥 위에 그대로
		g.set_held(String(it.get("k", "")), int(it.get("c", 0)))
		var lb := Label3D.new()
		lb.text = item_label(it)
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.font_size = 32
		lb.outline_size = 8
		lb.pixel_size = 0.005
		lb.position = Vector3(0, 0.45, 0)
		lb.no_depth_test = false
		root.add_child(lb)
		e.node = root
	floor_items[id] = e


## 이 PC: 먹이는 중 — 움직이거나 맞거나 상대가 멀어지면 취소, 상대가 기절·회복하면 처음부터
func _update_feeding(delta: float) -> void:
	if feeding.is_empty():
		return
	var t := _fighter_at(int(feeding.slot))
	var cancel := human == null or human.dead or human.downed or phase != "evening" or t == null or t.dead \
			or human.intent_move.length() > 0.2 or human.intent_jump or hearts < int(feeding.h0)
	if not cancel and t != human and human.global_position.distance_to(t.global_position) > FEED_REACH + 0.5:
		cancel = true
	if cancel:
		feeding = {}
		return
	if t != human and t.downed != bool(feeding.downed):
		feeding.downed = t.downed
		feeding.need = FEED_DOWNED if t.downed else FEED_AWAKE
		feeding.t = 0.0
		_send_or_do(["feed0", feeding.kind, t.slot])
	if t != human:
		var to := t.global_position - human.global_position
		human.intent_face = Vector3(to.x, 0, to.z).normalized()
	feeding.t = float(feeding.t) + delta
	if float(feeding.t) >= float(feeding.need):
		var msg := ["feed", feeding.kind, int(feeding.slot)]
		feeding = {}
		_send_or_do(msg)


## 권한 쪽: 사탕 관련 요청 (사람 PC·서버·봇 모두 여기로)
func _on_feed_msg(f: Fighter, msg: Array) -> void:
	match String(msg[0]):
		"feed0":
			if msg.size() >= 3:
				_feed_start[f.slot] = {"kind": String(msg[1]), "slot": int(msg[2]), "t": net_now()}
		"feed":
			if msg.size() >= 3:
				_do_feed(f, String(msg[1]), int(msg[2]))
		"zgive":
			if msg.size() >= 2:
				_do_zgive(f, int(msg[1]))


## 권한 쪽: 먹이기 완료. 회복 사탕·좀비 사탕 모두 하트 +2(기절이면 일어남) — 좀비 사탕은 몰래 잠복 좀비로
func _do_feed(f: Fighter, kind: String, slot: int) -> void:
	var st: Dictionary = _feed_start.get(f.slot, {})
	_feed_start.erase(f.slot)
	var t := _fighter_at(slot)
	if st.is_empty() or String(st.kind) != kind or int(st.slot) != slot or t == null:
		return
	if f.dead or f.downed or t.dead or phase != "evening":
		return
	var need := FEED_AWAKE if (t == f or not t.downed) else FEED_DOWNED
	if net_now() - float(st.t) < need * 0.75:
		return
	if t != f and f.global_position.distance_to(t.global_position) > FEED_REACH + 1.2:
		return
	if kind == "heal":
		if not _bag_take(f.slot, "candy"):
			return
	elif kind == "zombie":
		if roles.get(f.slot, "") != "zombie" or _zc_holder != f.slot or t == f:
			return
		_zc_holder = -1                              # 이미 감염된 사람에게 써도 사라짐
		if roles.get(slot, "") == "human":
			roles[slot] = "latent"                   # 본인도 모름. 다음 저녁에 좀비로
			_infected_day[slot] = day
			_add_score(f, "좀비 사탕 성공 (%s)" % t.display_name, 100)
			if is_server():
				print("[manor] #%d 좀비 사탕 성공" % room_id())
	else:
		return
	_send_inv(f)
	# 같은 편 구해 주기 (기절한 같은 편에게 사탕, 같은 상대 하루 1번)
	if t != f and t.downed and _side(f.slot) == _side(slot) and int(_rescued.get("%d:%d" % [f.slot, slot], -1)) != day:
		_rescued["%d:%d" % [f.slot, slot]] = day
		_add_score(f, "같은 편 구해 주기 (%s)" % t.display_name, 60 if _side(f.slot) == "zombie" else 40)
	if t.downed:
		_hit_by.erase(slot)
		_down_by.erase(slot)
	var h := mini(int(_hearts.get(slot, HEARTS)) + CANDY_HEAL, HEARTS)
	_hearts[slot] = h
	_emit_to(t, ["hp", h, "self" if t == f else "candy"])
	if t.downed:
		_emit(["down", slot, false])
	_emit(["crunch", t.global_position])


## 권한 쪽: 좀비끼리 좀비 사탕 넘겨주기 (가진 쪽이 주거나, 기절한 동료가 가진 걸 받음)
func _do_zgive(f: Fighter, slot: int) -> void:
	var t := _fighter_at(slot)
	if t == null or t.dead or f.dead or phase != "evening" or roles.get(f.slot, "") != "zombie" or roles.get(slot, "") != "zombie":
		return
	if f.global_position.distance_to(t.global_position) > FEED_REACH + 1.2:
		return
	var to: Fighter = null
	if _zc_holder == f.slot and not f.downed:
		to = t
	elif _zc_holder == slot and t.downed and not f.downed:
		to = f
	if to == null:
		return
	var from := _fighter_at(_zc_holder)
	_zc_holder = to.slot
	_send_inv(from)
	_send_inv(to)
	_emit_to(to, ["toast", "좀비 사탕을 받았어요"])


# ================================================================ 가방 · 아이템 (원안 8장)
func _bag_of(slot: int) -> Array:
	if not _bag.has(slot):
		_bag[slot] = [{}, {}]
	return _bag[slot]


func _bag_count(slot: int, k: String) -> int:
	var n := 0
	for it in _bag_of(slot):
		if String((it as Dictionary).get("k", "")) == k:
			n += 1
	return n


func _bag_free(slot: int) -> int:
	var b := _bag_of(slot)
	var s0 := int(_sel.get(slot, 0))
	if (b[s0] as Dictionary).is_empty():
		return s0
	for i in BAG:
		if (b[i] as Dictionary).is_empty():
			return i
	return -1


func _bag_add(slot: int, it: Dictionary) -> bool:
	var i := _bag_free(slot)
	if i < 0:
		return false
	_bag_of(slot)[i] = it.duplicate()
	return true


## k 종류 하나를 꺼냄 (고른 칸 먼저)
func _bag_take(slot: int, k: String) -> bool:
	var b := _bag_of(slot)
	var s0 := int(_sel.get(slot, 0))
	for i in [s0, 1 - s0]:
		if String((b[i] as Dictionary).get("k", "")) == k:
			b[i] = {}
			return true
	return false


static func make_item(k: String, rng: RandomNumberGenerator) -> Dictionary:
	match k:
		"balloon":
			return {"k": k, "n": BALLOON_AMMO}
		"paint":
			return {"k": k, "n": PAINT_AMMO, "c": rng.randi_range(0, 3)}
	return {"k": k}


static func item_label(it: Dictionary) -> String:
	var k := String(it.get("k", ""))
	if k == "":
		return ""
	var nm := String(ITEM_NAMES.get(k, k))
	match k:
		"balloon":
			return "%s ×%d" % [nm, int(it.get("n", 0))]
		"paint":
			return "%s %s ×%d" % [nm, String(GEAR.PAINT_NAMES[clampi(int(it.get("c", 0)), 0, 3)]), int(it.get("n", 0))]
	return nm


## 권한 쪽: 가방을 그 사람에게만 알리고, 겉모습(든 것·헬멧)은 모두에게
func _send_bag(f: Fighter) -> void:
	if f == null:
		return
	var b := _bag_of(f.slot)
	var s0 := int(_sel.get(f.slot, 0))
	_emit_to(f, ["bag", b.duplicate(true), s0, _zc_holder == f.slot])
	var held: Dictionary = b[s0]
	_emit(["held", f.slot, String(held.get("k", "")), int(held.get("c", 0)), _bag_count(f.slot, "helmet") > 0])


## 예전 이름 (좀비 사탕 넘겨주기 등)
func _send_inv(f: Fighter) -> void:
	_send_bag(f)


## 권한 쪽: 칸 고르기
func _do_select(f: Fighter, i: int) -> void:
	if i < 0 or i >= BAG or f.dead:
		return
	_sel[f.slot] = i
	_send_bag(f)


## 권한 쪽: 고른 칸을 발밑에 버림 (다른 사람이 주울 수 있음)
func _do_drop(f: Fighter) -> void:
	if f.dead or phase != "evening":
		return
	var b := _bag_of(f.slot)
	var i := int(_sel.get(f.slot, 0))
	var it: Dictionary = b[i]
	if it.is_empty():
		return
	b[i] = {}
	_place_floor(it, f.global_position + f.facing() * 0.7)
	_send_bag(f)


func _place_floor(it: Dictionary, pos: Vector3) -> void:
	_floor_seq += 1
	_floor[_floor_seq] = {"item": it.duplicate(), "pos": pos}
	_emit(["fl+", _floor_seq, it, pos])


## 권한 쪽: 바닥 아이템 줍기
func _do_pick(f: Fighter, id: int) -> void:
	if f.dead or f.downed or phase != "evening" or not _floor.has(id):
		return
	var fl: Dictionary = _floor[id]
	if f.global_position.distance_to(fl.pos) > PICK_REACH + 1.2:
		return
	if not _bag_add(f.slot, fl.item):
		_emit_to(f, ["toast", "가방이 꽉 찼어요 (G 로 하나 버리기)"])
		return
	_floor.erase(id)
	_emit(["fl-", id])
	_send_bag(f)


## 권한 쪽: 탈락하면 가방 아이템이 그 자리에 떨어짐 (간식·좀비 사탕은 아님)
func _drop_all(f: Fighter) -> void:
	var b := _bag_of(f.slot)
	var k := 0
	for i in BAG:
		var it: Dictionary = b[i]
		if not it.is_empty():
			var a := TAU * k / 3.0
			_place_floor(it, f.global_position + Vector3(cos(a), 0, sin(a)) * 0.6)
			k += 1
		b[i] = {}
	f.light_on = false
	_emit(["held", f.slot, "", 0, false])


## 권한 쪽: 물감 무늬 — 다음 날 낮이 끝날 때까지 (같은 색을 또 맞으면 기간만 늘어남)
func _add_mark(f: Fighter, col: int) -> void:
	if f.dead:
		return
	if not _marks.has(f.slot):
		_marks[f.slot] = {}
	_marks[f.slot][clampi(col, 0, 3)] = day + 1
	_emit(["marks", f.slot, (_marks[f.slot] as Dictionary).keys()])


func _expire_marks() -> void:
	for slot in _marks.keys():
		var m: Dictionary = _marks[slot]
		var changed := false
		for c in m.keys():
			if int(m[c]) <= day:
				m.erase(c)
				changed = true
		if changed:
			_emit(["marks", int(slot), m.keys()])


## 권한 쪽: 물감총을 나에게 (R)
func _do_paint_self(f: Fighter) -> void:
	if f.dead or f.downed or phase != "evening":
		return
	var b := _bag_of(f.slot)
	var i := int(_sel.get(f.slot, 0))
	var it: Dictionary = b[i]
	if String(it.get("k", "")) != "paint" or int(it.get("n", 0)) <= 0:
		return
	it.n = int(it.n) - 1
	_add_mark(f, int(it.get("c", 0)))
	_paint_log.append([day, f.display_name, f.display_name, int(it.get("c", 0))])
	if int(it.n) <= 0:
		b[i] = {}
	_send_bag(f)


## 권한 쪽 저녁 시작: 아이템을 모자란 만큼 가구에 숨기고 (가방·바닥·가구 속 모두 셈), 좀비 사탕을 좀비 한 명에게
func _stock_items() -> void:
	var alive := alive_fighters()
	var n := alive.size()
	var have := {}
	for f in alive:
		for it in _bag_of(f.slot):
			var k := String((it as Dictionary).get("k", ""))
			if k != "":
				have[k] = int(have.get(k, 0)) + 1
	for fl in _floor.values():
		var k2 := String((fl.item as Dictionary).get("k", ""))
		have[k2] = int(have.get(k2, 0)) + 1
	for it2 in _item_in.values():
		var k3 := String((it2 as Dictionary).get("k", ""))
		have[k3] = int(have.get(k3, 0)) + 1
	var pool: Array = []
	for c in mansion.containers:
		if int(c.room) >= 0 and not _item_in.has(int(c.id)) and not _food.has(int(c.id)):
			pool.append(int(c.id))
	for i in pool.size():
		var j := _rng.randi_range(i, pool.size() - 1)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var pi := 0
	for k in ITEM_RATES:
		var goal := floori(n * float(ITEM_RATES[k])) if k == "helmet" else ceili(n * float(ITEM_RATES[k]))
		var add := maxi(goal - int(have.get(k, 0)), 0)
		for a in add:
			if pi >= pool.size():
				break
			_item_in[int(pool[pi])] = make_item(k, _rng)
			pi += 1
	# 개발용: 모두에게 아이템 (SPW_MANOR_CANDY=개수, SPW_MANOR_ITEM=balloon,paint …)
	var ev_c := OS.get_environment("SPW_MANOR_CANDY")
	var ev_i := OS.get_environment("SPW_MANOR_ITEM")
	for f in alive:
		if ev_c != "":
			for x in clampi(int(ev_c), 0, BAG):
				_bag_add(f.slot, make_item("candy", _rng))
		if ev_i != "":
			for k4 in ev_i.split(","):
				_bag_add(f.slot, make_item(k4.strip_edges(), _rng))
	var zs: Array = alive.filter(func(f): return roles.get(f.slot, "") == "zombie")
	_zc_holder = int(zs[_rng.randi_range(0, zs.size() - 1)].slot) if not zs.is_empty() else -1
	for f in fighters:
		_send_bag(f)


## 권한 쪽 저녁 시작: 지난 저녁 좀비 사탕을 먹은 잠복 좀비가 좀비로 (본인에게만 알림, 동료 목록도 새로)
func _activate_latents() -> void:
	var changed := false
	for f in alive_fighters():
		if roles.get(f.slot, "") == "latent":
			roles[f.slot] = "zombie"
			_turned_day[f.slot] = day
			changed = true
	if not changed:
		return
	for f in fighters:
		if roles.get(f.slot, "") == "zombie" and not f.dead:
			_emit_to(f, ["role", "zombie", _allies_of(f), true])


## 권한 쪽: 낮이 되면 살아 있는 모두 하트가 다 차고 일어남
func _reset_hearts() -> void:
	_hit_by.clear()
	_down_by.clear()
	for f in fighters:
		if f.dead:
			continue
		_hearts[f.slot] = HEARTS
		_emit_to(f, ["hp", HEARTS, ""])
		if f.downed:
			_emit(["down", f.slot, false])


## 권한 쪽: 가구를 다 뒤짐 → 간식이 있으면 (오늘 아직이면) 먹음
func _do_search(f: Fighter, c: int) -> void:
	if f.dead or f.downed or phase != "evening" or c < 0 or c >= mansion.containers.size():
		return
	var cp: Vector3 = mansion.container_world_pos(c)
	if f.global_position.distance_to(cp) > REACH + 1.5:
		return
	var result := "empty"
	if _food.has(c):
		if _fed.has(f.slot):
			result = "full"
		else:
			_food.erase(c)
			_fed[f.slot] = true
			result = "food"
			_food_log.append([day, f.display_name])
			_add_score(f, "간식 (%d일째)" % day, 10)
	# 아이템 (가방 2칸이 차 있으면 그대로 둠)
	var got := ""
	if _item_in.has(c):
		if _bag_add(f.slot, _item_in[c]):
			got = item_label(_item_in[c])
			_item_in.erase(c)
			_send_bag(f)
		else:
			got = "full"
	_emit_to(f, ["found", c, result, got])
	_emit(["open", c])
	if result == "food":
		_emit(["food", _fed.size(), _food_n, true])


## 탈락하면 관전: 살아 있는 사람을 따라 봄 (바꾸기 버튼)
func _update_spectate() -> void:
	if human == null or not human.dead:
		return
	if spectating == null or not is_instance_valid(spectating) or spectating.dead:
		spectate_next()


func spectate_next() -> void:
	var alive := alive_fighters()
	if alive.is_empty() or human == null:
		return
	var i := alive.find(spectating)
	spectating = alive[(i + 1) % alive.size()]
	human.set_spectate(spectating)


func time_left() -> float:
	return maxf(phase_t1 - net_now(), 0.0)


# ================================================================ 조명
func _find_lighting() -> void:
	var world := get_parent()
	for c in world.get_children():
		if c is WorldEnvironment:
			_env = (c as WorldEnvironment).environment
		elif c is DirectionalLight3D:
			_sun = c
	if _env:
		_env_day = {"amb": _env.ambient_light_energy, "glow": _env.glow_enabled, "fog_c": _env.fog_light_color,
				"fog_d": _env.fog_density}
		_env.fog_enabled = true
		_env.fog_mode = Environment.FOG_MODE_DEPTH
		_env.fog_depth_begin = 200.0
		_env.fog_depth_end = 400.0
		_env.fog_sky_affect = 0.0


func _apply_lighting(k: float) -> void:
	if _sun:
		_sun.light_energy = lerpf(0.32, 0.02, k)
	if _env:
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR       # 집 안: 하늘빛 대신 따뜻한 실내 빛
		_env.ambient_light_color = Color(0.62, 0.55, 0.48).lerp(Color(0.25, 0.3, 0.5), k)
		_env.ambient_light_energy = lerpf(0.62, 0.1, k)
		_env.fog_light_color = (_env_day.get("fog_c", Color(0.7, 0.8, 0.93)) as Color).lerp(Color(0.015, 0.015, 0.04), k)
		_env.fog_light_energy = 1.0
		# 밤 시야 약 7m: 3m 부터 흐려져 9m 에서 다 가려짐
		_env.fog_depth_begin = lerpf(200.0, 3.0, k)
		_env.fog_depth_end = lerpf(400.0, 9.5, k)
		_env.fog_sky_affect = k
		_env.fog_enabled = k > 0.01           # 낮엔 안개 없음 (집 안이 뿌옇게 바래 보임)
		_env.glow_enabled = k < 0.5 and bool(_env_day.get("glow", true))
	if _my_light:
		_my_light.light_energy = 0.9 * k


# ================================================================ 서버
func _server_tick(delta: float, now: float) -> void:
	if not _started:
		_wait_time += delta
		if _all_loaded() or _wait_time > LOAD_WAIT_MAX:
			_begin(now + 1.0)
		return
	state_time += delta
	_phase_tick(now)
	for f in fighters:
		if not f.remote:
			_record_history(f, now, f.global_position)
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
			# 늦게 화면을 연 사람: 지금 페이즈·문·역할을 다시 알려줌
			if _started and f:
				send_to_peer(pid, ["ph", phase, day, phase_t0, phase_t1])
				send_to_peer(pid, ["role", "zombie" if roles.get(f.slot, "") == "zombie" else "human", _allies_of(f)])
				send_to_peer(pid, ["bag", _bag_of(f.slot).duplicate(true), int(_sel.get(f.slot, 0)), _zc_holder == f.slot])
				for id in _floor:
					send_to_peer(pid, ["fl+", id, _floor[id].item, _floor[id].pos])
				for o in fighters:
					var ob := _bag_of(o.slot)
					var oh: Dictionary = ob[int(_sel.get(o.slot, 0))]
					send_to_peer(pid, ["held", o.slot, String(oh.get("k", "")), int(oh.get("c", 0)), _bag_count(o.slot, "helmet") > 0])
					if _marks.has(o.slot):
						send_to_peer(pid, ["marks", o.slot, (_marks[o.slot] as Dictionary).keys()])
				send_to_peer(pid, ["food", _fed.size(), _food_n, true])
				for i in mansion.doors.size():
					if bool(mansion.doors[i].open):
						send_to_peer(pid, ["door", i, true])
				send_to_peer(pid, ["hp", int(_hearts.get(f.slot, HEARTS)), ""])
				for o in fighters:
					if o.downed:
						send_to_peer(pid, ["down", o.slot, true])
		"st":
			if f and not f.dead and msg.size() >= 3 and _loaded.has(pid):
				_server_receive_state(f, float(msg[1]), msg[2])
		"door":
			if f and msg.size() >= 2:
				_try_door(f, int(msg[1]))
		"search":
			if f and msg.size() >= 2:
				_do_search(f, int(msg[1]))
		"vote":
			if f and msg.size() >= 2:
				_take_vote(f, int(msg[1]))
		"throw":
			if f and msg.size() >= 4 and msg[2] is Vector3 and msg[3] is Vector3:
				_server_receive_throw(f, pid, int(msg[1]), msg[2], msg[3], String(msg[4]) if msg.size() > 4 else "sock")
		"feed0", "feed", "zgive":
			if f:
				_on_feed_msg(f, msg)
		"sel", "drop", "pick", "paintself":
			if f:
				_on_item_msg(f, msg)
		"push":
			if f and msg.size() >= 4 and is_playing():
				_server_receive_push(f, int(msg[1]), msg[2], float(msg[3]))
		"pop":
			if msg.size() >= 4:
				broadcast(["pop", String(msg[1]), msg[2], msg[3]], true, pid)


## 서버: 던지기 요청 검사 (저녁, 안 기절, 쿨타임, 손 위치, 속도), 물풍선·물감총은 가방에서 한 발
func _server_receive_throw(f: Fighter, pid: int, id: int, origin: Vector3, vel: Vector3, wk: String) -> void:
	if f.dead or f.downed or phase != "evening" or id / 100000 != f.slot:
		return
	if not WEAPONS.has(wk):
		wk = "sock"
	var now := net_now()
	if now - float(_last_throw.get(f.slot, -10.0)) < float(WEAPONS[wk].cd) * 0.75:
		return
	if origin.distance_to(f.global_position + Vector3(0, 1.4, 0)) > 2.5:
		return
	_authority_throw_checked(f, id, origin, vel.limit_length(float(WEAPONS[wk].speed) * 1.3), wk, pid)


func _allies_of(f: Fighter) -> Array:
	if roles.get(f.slot, "") != "zombie":
		return []
	var out := []
	for o in fighters:
		if o != f and roles.get(o.slot, "") == "zombie":
			out.append(o.display_name)
	return out


func _server_receive_state(f: Fighter, t: float, data: PackedFloat32Array) -> void:
	if data.size() < Sync.STRIDE:
		return
	var now := net_now()
	t = clampf(t, now - HISTORY_SEC, now + 0.05)
	var e := Sync.entry_at(data, 0, t)
	f.global_position = e[1]
	f.rotation.y = e[2]
	f.velocity = e[3]
	Sync.apply_flags(f, int(e[4]), float(e[5]))
	_record_history(f, t, e[1])


func _server_receive_push(a: Fighter, target_slot: int, impulse: Vector3, stun: float) -> void:
	if a.dead or target_slot < 0 or target_slot >= fighters.size() or phase != "evening":
		return
	var t := fighters[target_slot]
	if t == a or t.dead:
		return
	if a.global_position.distance_to(t.global_position) > a.push_reach + 1.5:
		return
	var h := Vector3(impulse.x, 0.0, impulse.z).limit_length(Fighter.PUSH_FORCE + 1.0)
	_apply_push(t, Vector3(h.x, clampf(impulse.y, 0.0, 6.0), h.z), clampf(stun, 0.0, Fighter.STUN_MAX), a)


## 밀치기 결과 (저택에선 밀치기가 없고, 솜뭉치 맞을 때 조금 밀리는 데만 씀)
func deliver_push(attacker: Fighter, target: Fighter, impulse: Vector3, stun: float) -> bool:
	if phase != "evening":
		return false
	if is_client():
		if target.dead or target.is_invulnerable():
			return false
		send_to_server(["push", target.slot, impulse, stun])
		return true
	return _apply_push(target, impulse, stun, attacker)


func _apply_push(target: Fighter, impulse: Vector3, stun: float, attacker: Fighter) -> bool:
	if not target.remote:
		return target.receive_push(impulse, stun, attacker)
	if target.dead or target.is_invulnerable():
		return false
	send_to_peer(target.peer_id, ["knock", impulse, stun, attacker.slot if attacker else -1])
	return true


## 서버: 채팅 — 말한 사람이 보이는 사람에게만 (아침 회의·투표는 모두에게). 밤엔 이름 없이
func on_chat(pid: int, text: String) -> void:
	if not _slot_of_peer.has(pid):
		return
	var f := fighters[_slot_of_peer[pid]]
	if f.dead:
		send_to_peer(pid, ["say_block", "탈락하면 채팅을 할 수 없어요"])
		return
	var everyone := phase in ["day", "vote", "revote", "verdict", "role", "end", ""]
	var night := phase == "evening"
	var nick := "누군가" if night else f.display_name
	for o in fighters:
		if o.peer_id == 0:
			continue
		if o == f or everyone or can_see(o, f, CHAT_RANGE_NIGHT if night else CHAT_RANGE_DAY):
			send_to_peer(o.peer_id, ["say", f.slot, nick, text])


## a 의 눈에 b 가 보이나 (거리 + 벽·닫힌 문·바닥에 가리지 않음)
func can_see(a: Fighter, b: Fighter, max_d: float) -> bool:
	var pa := a.global_position + Vector3(0, 1.4, 0)
	var pb := b.global_position + Vector3(0, 1.2, 0)
	if pa.distance_to(pb) > max_d:
		return false
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pa, pb, 1)
	return space.intersect_ray(q).is_empty()


## 클라이언트: 말풍선을 계속 보여줄지 — 말한 사람이 벽·닫힌 문 뒤로 가면 숨김
func bubble_visible(f: Node) -> bool:
	if human == null or f == human or not (f is Fighter):
		return true
	return phase != "evening" or can_see(human, f, 40.0)


## 서버: 경기 중 나감 — 캐릭터는 그 자리에 남음 (봇이 이어받지 않음, 규칙대로 판정)
func on_player_left(pid: int) -> void:
	if not _slot_of_peer.has(pid):
		return
	var f := fighters[_slot_of_peer[pid]]
	f.velocity = Vector3.ZERO
	broadcast(["left", f.slot])
	if not f.dead and phase != "end" and not _out_why.has(f.slot):
		_add_score(f, "살아 있는 채로 나감", -150)
		_out_why[f.slot] = "나감 (%d일째)" % day


# ================================================================ 클라이언트
func _client_tick(delta: float, now: float) -> void:
	state_time += delta
	for f in fighters:
		if f.remote and not f.dead:
			Sync.apply_interpolated(f, _render_time(f))
	_send_timer -= delta
	if _send_timer <= 0.0 and human and not human.dead and _started:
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
		"ph":
			var old := phase
			phase = String(msg[1])
			day = int(msg[2])
			phase_t0 = float(msg[3])
			phase_t1 = float(msg[4])
			if not _started:
				_started = true
				state = State.PLAYING
			if old != phase:
				searching = -1
				if hud:
					hud.on_phase(phase, day)
		"role":
			var was := my_role
			my_role = String(msg[1])
			my_allies = msg[2] if msg.size() > 2 and msg[2] is Array else []
			if msg.size() > 3 and bool(msg[3]) and was != "zombie" and hud:
				hud.became_zombie()
		"bag":
			bag = msg[1] if msg[1] is Array and (msg[1] as Array).size() == BAG else [{}, {}]
			sel = int(msg[2])
			zcandy = bool(msg[3])
			candies = 0
			for it in bag:
				if String((it as Dictionary).get("k", "")) == "candy":
					candies += 1
			if human and String((bag[sel] as Dictionary).get("k", "")) != "light":
				human.light_on = false
		"held":
			var g = _gear.get(int(msg[1]))
			if g:
				g.set_held(String(msg[2]), int(msg[3]))
				g.set_helmet(bool(msg[4]))
		"marks":
			var g2 = _gear.get(int(msg[1]))
			if g2:
				g2.set_marks(msg[2])
		"helmet_break":
			var hf := _fighter_at(int(msg[1]))
			if hf and human and hf.global_position.distance_to(human.global_position) < 15.0:
				Sfx.play("bump", -2.0, 1.6)
				popup_text(hf.global_position + Vector3(0, 2.0, 0), "헬멧이 막았어요!", Color(1.0, 0.8, 0.3))
		"fl+":
			_floor_add(int(msg[1]), msg[2], msg[3])
		"fl-":
			var fi := int(msg[1])
			if floor_items.has(fi):
				if floor_items[fi].node:
					(floor_items[fi].node as Node).queue_free()
				floor_items.erase(fi)
		"toast":
			if hud:
				hud.toast(String(msg[1]))
		"crunch":
			if human and (msg[1] as Vector3).distance_to(human.global_position) < 12.0:
				Sfx.play("pickup", -8.0, 1.25)          # 와삭 (회복·좀비 사탕 같은 소리)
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
		"tp":
			if human:
				_teleport(human, msg[1], float(msg[2]))
		"door":
			mansion.set_door(int(msg[1]), bool(msg[2]))
			if human and not is_server():
				var dp: Vector3 = mansion.door_world_pos(int(msg[1]))
				if dp.distance_to(human.global_position) < 14.0:
					Sfx.play("kick", -10.0, 0.7 if bool(msg[2]) else 0.55)
		"proj":
			var tf := _fighter_at(int(msg[2]))
			if tf and tf.remote:
				tf.push_anim = 0.3
			_spawn_proj(int(msg[1]), int(msg[2]), msg[3], msg[4], false, String(msg[5]) if msg.size() > 5 else "sock", int(msg[6]) if msg.size() > 6 else 0)
		"phit":
			var pid_ := int(msg[1])
			for p in _projs:
				if int(p.id) == pid_:
					p.t = 99.0                      # 다음 프레임에 사라짐
					if p.node:
						(p.node as Node3D).visible = false
			var vf := _fighter_at(int(msg[2]))
			_proj_poof(msg[3], true, String(msg[4]) if msg.size() > 4 else "sock", int(msg[5]) if msg.size() > 5 else 0)
			if vf and human and vf.global_position.distance_to(human.global_position) < 18.0:
				Sfx.play("swat", -8.0 if vf != human else 0.0, 1.3)
				if vf.remote:
					vf.hit_fx()
		"down":
			_apply_down(_fighter_at(int(msg[1])), bool(msg[2]))
		"hp":
			var old_h := hearts
			hearts = int(msg[1])
			if hud and String(msg[2]) == "candy":
				hud.toast("누가 사탕을 줬어요! 하트 +%d" % CANDY_HEAL)
				Sfx.play("pickup", -6.0, 1.1)
			elif hud and String(msg[2]) == "self":
				hud.toast("사탕을 먹었어요! 하트 +%d" % CANDY_HEAL)
			elif hud and hearts < old_h and hearts > 0:
				hud.flash_hit()
		"knock":
			if human and not human.dead:
				human.receive_push(msg[1], float(msg[2]), _fighter_at(int(msg[3])))
		"say":
			if chat_ui and chat_ui.has_method(&"receive"):
				chat_ui.receive(String(msg[2]), String(msg[3]), _fighter_at(int(msg[1])))
		"food":
			food_eaten = int(msg[1])
			food_total = int(msg[2])
			if not bool(msg[3]):
				fed = false                    # 새 저녁: 다시 배고픔
		"found":
			var res := String(msg[2])
			var cnd := String(msg[3]) if msg.size() > 3 else ""
			if cnd != "" and cnd != "full":
				Sfx.play("pickup", -4.0, 1.2)
				if hud:
					hud.toast(("%s 을(를) 찾았어요!" % cnd) if res != "food" else ("간식과 %s 을(를) 찾았어요!" % cnd))
				if res != "food":
					return
			elif cnd == "full" and hud and res != "food":
				hud.toast("뭔가 있지만 가방이 꽉 찼어요 (G 로 하나 버리기)")
				return
			if res == "food":
				fed = true
				Sfx.play("pickup", -2.0)
				if hud:
					hud.toast("간식을 먹었어요! 오늘은 배불러요")
			elif res == "full":
				if hud:
					hud.toast("간식이 있지만 오늘은 이미 먹었어요")
			elif hud:
				hud.toast("아무것도 없어요")
		"open":
			mansion.open_container(int(msg[1]))
			if human and mansion.container_world_pos(int(msg[1])).distance_to(human.global_position) < 10.0:
				Sfx.play("crate_break", -16.0, 1.6)
		"vcands":
			vote_cands = msg[1] if msg[1] is Array else []
			my_vote = -2
			if hud:
				hud.on_vote_cands()
		"vres":
			vote_result = msg[1] if msg[1] is Dictionary else {}
			if hud:
				hud.on_vote_result(vote_result)
		"exec":
			var ef := _fighter_at(int(msg[1]))
			if ef and not ef.dead:
				_eliminate(ef)
		"outs":
			out_names.clear()
			for slot in msg[1]:
				var of := _fighter_at(int(slot))
				if of and not of.dead:
					out_names.append(of.display_name)
					_eliminate(of)
					if of == human and hud:
						hud.toast("배가 고파 잠들었어요… 이제 관전만 할 수 있어요")
		"say_block":
			if hud:
				hud.toast(String(msg[1]))
		"pop":
			popup_text(msg[2], String(msg[1]), msg[3])
		"left":
			var lf := _fighter_at(int(msg[1]))
			if lf and hud:
				hud.toast("누군가 저택을 떠났어요")
		"result":
			result_data = msg[1] if msg[1] is Dictionary else {}
		"end":
			phase = "end"
			state = State.ENDED
			state_time = 0.0
			result_text = String(msg[1])
			if hud:
				hud.on_phase("end", day)


func _fighter_at(slot: int) -> Fighter:
	return fighters[slot] if slot >= 0 and slot < fighters.size() else null


func _on_net_disconnected() -> void:
	get_tree().create_timer(2.0).timeout.connect(func():
		if is_inside_tree():
			leave_to_menu())
