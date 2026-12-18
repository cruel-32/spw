extends PartyGame
## 워터그라운드 — 무기를 하나 골라 쏘는 3인칭 슈팅 (깜깜 저택과 같은 조작: 오른쪽 클릭 조준, 왼쪽 클릭 쏘기)
##
## 흐름: 카운트다운(무기 고르기 — 고르면 바로 움직일 수 있고, 쏘기는 시작 뒤) → 180초 동안 쓰러뜨리기
##       → 쓰러지면 3초 뒤 가장자리에서 다시 (그때 고른 무기로)
## 순위: 쓰러뜨린 수(KO) 많은 순 → 쓰러진 수 적은 순. 팀전은 팀 KO 합
## 아이템(경기장 곳곳, 주우면 15초 뒤 그 자리에 새로): 총(주워야만 나오는 총 포함) · 물병(체력) · 탄약통 · 우비(막이) · 운동화(빨라짐)
## 총은 두 자루까지 (Q 로 바꿈). 탄(탄창+여분)을 다 쓰면 다른 총으로, 모두 비면 맨손 밀치기(탭·차징 돌진, 돌피하기와 같음)
##
## 쏘기 판정 (시원시원하게 — 쏜 사람 화면 기준):
##   물총·샷건·저격총·개틀링: 쏜 사람 PC 가 물방울을 날리며 맞힌 상대를 서버에 알림 → 서버가 거리·벽·연사 속도를 검사하고 피해
##   물풍선: 서버가 날려서 터뜨림 (둘레 피해·밀어내기 — 내 발밑에 쏘면 높이 날아오름)
##   봇·혼자 연습: 권한 쪽이 직접 판정

const Toon := preload("res://scripts/world/toon.gd")
const Sync := preload("res://scripts/core/fighter_sync.gd")
const Teams := preload("res://scripts/core/teams.gd")
const ARENA := preload("res://games/water_battle/arena.gd")
const WPN := preload("res://games/water_battle/weapons.gd")
const BOT_BRAIN := preload("res://games/water_battle/bot_brain.gd")
const HUD_SCRIPT := preload("res://games/water_battle/hud.gd")
const MODULE := preload("res://games/water_battle/module.gd")

const TIME_LIMIT := 180.0
const MAX_HP := 100.0
const RESPAWN_SEC := 3.0
const INVULN_SEC := 1.5
const REGEN_DELAY := 4.0
const REGEN_RATE := 22.0               ## 초당 체력 회복 (안 맞은 지 4초 뒤부터)
const MOVE_SPEED := 6.6
const JUMP_VELOCITY := 9.5
const HIT_R := 0.5                     ## 물방울이 몸(세로 막대)에 이만큼 가까이 지나가면 맞음
const SNAPSHOT_HZ := 20.0
const SEND_HZ := 30.0
const HISTORY_SEC := 1.0
const COUNTDOWN := 10.0
const ITEM_R := 1.4                    ## 이만큼 가까이 가면 주움
const ITEM_RESPAWN_MIN := 8.0          ## 주운 뒤 새 아이템이 (아무 빈 자리에) 나오기까지 8~18초
const ITEM_RESPAWN_MAX := 18.0
const ITEM_FILL := 0.7                 ## 처음에 자리의 이만큼 채움
const HP_ITEM := 45.0
const ARMOR_ITEM := 50.0
const SPEED_MULT := 1.35
const SPEED_SEC := 8.0
const SLOW_MULT := 0.55
const PUSH_DMG_TAP := 14
const PUSH_DMG_MAX := 40               ## 풀차징 밀치기 피해
const ITEM_NAMES := {"hp": "물병", "ammo": "탄약통", "armor": "우비", "speed": "운동화"}
const ITEM_COLORS := {"hp": Color(0.35, 0.75, 1.0), "ammo": Color(1.0, 0.8, 0.3), "armor": Color(1.0, 0.9, 0.25), "speed": Color(1.0, 0.45, 0.4)}

@export var bot_count := 5
var touch_aim_button := true
var touch_push_label := "쏘기"
var touch_jump_label := "점프"

var arena: Node3D
var teams := 0
var play_start_t := -1.0
var elapsed := 0.0
var weapon := {}                       ## slot -> 지금 무기
var next_weapon := {}                  ## slot -> 다시 나올 때 무기 (고르기)
var kos := {}                          ## slot -> 쓰러뜨린 수
var deaths := {}                       ## slot -> 쓰러진 수
var ko_until := {}                     ## slot -> 다시 나오는 시각 (쓰러져 있는 동안만)
var invuln_until := {}                 ## slot -> 무적 끝
var feed: Array = []                   ## [[글, 색, 시각]]
var winner_text := ""
var nav_ready := false

# 이 PC (사람)
var my_hp := MAX_HP
var ammo := 0                          ## 든 총의 탄창 (inv[cur].mag 와 같음, 화면용)
var reload_t := 0.0                    ## 남은 재장전 시간 (>0 = 재장전 중)
var spin := 0.0                        ## 개틀링 돌리기 0~1
var hitmark_t := 0.0                   ## 맞혔을 때 조준점 표시
var hitmark_ko := false
var hurt_t := 0.0
var hp_before_hit := MAX_HP
var hurt_dir := Vector3.ZERO
var picker_open := false               ## 무기 고르기 창
var inv: Array = []                    ## 이 PC: 가진 총 [{k, mag, res}] (최대 2)
var cur := 0                           ## 이 PC: 든 총 번호 (inv 안)
var my_armor := 0.0
var my_boost_until := 0.0
var my_slow_until := 0.0
var items := {}                        ## id -> {k, p, spot, node}
var inv_kinds := {}                    ## (권한 쪽) slot -> 가진 총 이름들
var armor := {}                        ## slot -> 우비 남은 양 (모두에게 알림: 겉모습)
var boost_until := {}                  ## slot -> 운동화 끝 (net_now)
var slow_until := {}                   ## slot -> 거품 끝
var picked := {}                       ## slot -> 카운트다운에 무기를 고름 (움직여도 됨)
var _bot_inv := {}                     ## (권한 쪽 봇) slot -> [{k, mag, res}], 고른 칸은 weapon[slot]
var _bot_reload := {}                  ## (권한 쪽 봇) slot -> 재장전 끝
var _spot_t: Array = []                ## (권한 쪽) 아이템 자리마다 -1 = 아이템 있음, 0 = 비어 있음
var _regen: Array = []                 ## (권한 쪽) 새 아이템이 나올 시각들 (자리는 그때 무작위로)
var _item_seq := 0
var _items_root: Node3D

var _hp := {}                          ## (권한 쪽) slot -> 체력
var _last_hit := {}                    ## (권한 쪽) slot -> 마지막으로 맞은 시각
var _shots := {}                       ## (서버) 쏜 것 id -> {owner, wk, t, origin, left}
var _fire_next := {}                   ## (권한 쪽 봇·서버 검사) slot -> 다음에 쏠 수 있는 시각
var _projs: Array = []
var _proj_seq := 0
var _rng := RandomNumberGenerator.new()
var _ended := false
var _slot_of_peer := {}
var _loaded := {}
var _wait_time := 0.0
var _snap_timer := 0.0
var _send_timer := 0.0
var _hp_send := {}
var _fire_was := false
var _face_t := 0.0
var _nav_iter0 := -1
var _mats := {}


func _ready() -> void:
	Sfx.bgm("match")
	_rng.randomize()
	countdown_time = COUNTDOWN               # 카운트다운 동안 무기 고르기 (고르면 바로 움직임)
	if not is_online_match() and OS.get_environment("SPW_BOTS") != "":
		bot_count = int(OS.get_environment("SPW_BOTS"))
	var base_y: float = terrain.get_height(0, 0) if terrain else 0.0
	var entries := _entries()
	arena = ARENA.new()
	arena.position = Vector3(0, base_y, 0)
	add_child(arena)
	arena.build(is_server(), MODULE.blocks_for(entries.size()))
	_items_root = Node3D.new()
	add_child(_items_root)
	_spawn_fighters(entries)
	if not is_client():
		_build_nav()
		_items_init()
	if is_server():
		return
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
	picker_open = true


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
	var spots := mixed_spots(entries.map(func(e): return int(e.get("team", -1))))
	for i in entries.size():
		var e: Dictionary = entries[i]
		var f := Fighter.new()
		f.game = self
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
		f.aim_enabled = true
		f.gun_pose = true
		f.jump_velocity = JUMP_VELOCITY
		f.ground_accel = 50.0
		f.air_accel = 16.0
		var sp: Vector3 = arena.spawns[int(spots[i]) * arena.spawns.size() / maxi(entries.size(), 1) % arena.spawns.size()]
		f.position = arena.position + sp + Vector3(0, 0.3, 0)
		f.rotation.y = atan2(sp.x, sp.z)
		# 사람(이 PC·다른 PC)은 기본 소총으로 시작해 고름, 봇은 무작위 (클라이언트는 서버가 알려 준 것으로 고침: wsw)
		var wk: String = WPN.LIST[_rng.randi_range(0, WPN.LIST.size() - 1)] if (e.peer == 0 and not f.is_human) else "rifle"
		weapon[i] = wk
		next_weapon[i] = wk
		inv_kinds[i] = [wk]
		if e.peer == 0 and not (net_role == NetRole.OFFLINE and i == 0):
			picked[i] = true                     # 봇은 고를 것 없이 바로 움직임
			_bot_inv[i] = [_full_gun(wk)]
		kos[i] = 0
		deaths[i] = 0
		_hp[i] = MAX_HP
		f.move_speed = MOVE_SPEED * float(WPN.get_w(wk).move)
		f.push_reach = 2.3
		if not f.is_human and not f.remote:
			var brain := BOT_BRAIN.new()
			brain.game = self
			brain.f = f
			brain.rng.seed = _rng.randi()
			f.add_child(brain)
		add_child(f)
		fighters.append(f)
		if f.is_human:
			human = f
			_setup_camera(f)
			_give_local(wk)


func _setup_camera(f: Fighter) -> void:
	if f.pitch_pivot == null:
		return
	f.cam_min_len = 2.0
	f.cam_max_len = 8.0
	f.spring_arm.spring_length = 3.4
	f.cam_default_len = 3.4


static func _full_gun(wk: String) -> Dictionary:
	var w := WPN.get_w(wk)
	return {"k": wk, "mag": int(w.mag), "res": int(w.res)}


## 이 PC: 총 한 자루만 가득 채워 듦 (처음·다시 나올 때)
func _give_local(wk: String) -> void:
	inv = [_full_gun(wk)]
	_select_local(0, false)


## 이 PC: i 번째 총을 듦 (-1 = 맨손). 서버에 알림
func _select_local(i: int, notify: bool = true) -> void:
	if human == null:
		return
	reload_t = 0.0
	spin = 0.0
	var wk := WPN.FIST
	if i >= 0 and i < inv.size():
		cur = i
		wk = String(inv[i].k)
		ammo = int(inv[i].mag)
	else:
		ammo = 0
	weapon[human.slot] = wk
	var w := WPN.get_w(wk)
	human.aim_fov = float(w.fov) if wk != WPN.FIST else 60.0
	if notify and is_client():
		send_to_server(["sw", wk])


## 이 PC: 탄이 남은 총 번호 (든 것 먼저, 없으면 -1)
func _gun_with_ammo() -> int:
	if cur < inv.size() and int(inv[cur].mag) + int(inv[cur].res) > 0:
		return cur
	for i in inv.size():
		if int(inv[i].mag) + int(inv[i].res) > 0:
			return i
	return -1


## 1·2: i 번째 총 들기
func select_gun(i: int) -> void:
	if human == null or is_ko(human) or i >= inv.size() or i == cur and my_weapon() != WPN.FIST:
		return
	if int(inv[i].mag) + int(inv[i].res) <= 0:
		Sfx.play("water_empty", -4.0)
		return
	if cur < inv.size() and my_weapon() != WPN.FIST:
		inv[cur].mag = ammo
	_select_local(i)
	Sfx.play("pickup", -10.0, 1.5)


## Q: 다른 총으로 바꾸기
func switch_gun() -> void:
	if human == null or is_ko(human) or inv.size() < 2:
		return
	var nx := (cur + 1) % inv.size()
	if int(inv[nx].mag) + int(inv[nx].res) <= 0:
		return
	if cur < inv.size():
		inv[cur].mag = ammo
	_select_local(nx)
	Sfx.play("pickup", -10.0, 1.5)


func my_weapon() -> String:
	return String(weapon.get(human.slot, "rifle")) if human else "rifle"


## 무기 고르기 (카운트다운 중이면 바로 들고 움직이기 시작, 아니면 다음에 다시 나올 때)
func choose_weapon(wk: String) -> void:
	if human == null or not WPN.W.has(wk) or not WPN.LIST.has(wk):
		return
	next_weapon[human.slot] = wk
	var now_too := state == State.COUNTDOWN
	if now_too:
		inv_kinds[human.slot] = [wk]
		_give_local(wk)
		picked[human.slot] = true
		picker_open = false
		_picker_hold = false
		if not Fighter.touch_device():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if is_client():
		send_to_server(["wpn", wk])
	Sfx.play("pickup", -8.0, 1.2)


## 카운트다운에 움직여도 되나 (무기를 고른 사람·봇). 쏘기는 시작 뒤
func countdown_move(f: Fighter) -> bool:
	if state != State.COUNTDOWN or not picked.has(f.slot):
		return false
	return not is_online_match() or play_start_t > 0.0


func is_ko(f: Fighter) -> bool:
	return ko_until.has(f.slot)


# ================================================================ 길찾기 그물 (봇)
func _build_nav() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.cell_size = 0.25
	nm.cell_height = 0.125
	NavigationServer3D.map_set_cell_height(get_world_3d().navigation_map, 0.125)
	NavigationServer3D.map_set_cell_size(get_world_3d().navigation_map, 0.25)
	nm.agent_radius = 0.5
	nm.agent_height = 1.625
	nm.agent_max_climb = 0.375
	nm.agent_max_slope = 40.0
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, arena._body)
	# 땅 (경기장 바닥): 큰 판 하나 더함
	var h: float = arena.half
	src.add_faces(PackedVector3Array([
		Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h),
		Vector3(-h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h)]), Transform3D())
	# 넓은 도시라 굽는 데 시간이 걸림 → 따로 굽고 끝나면 붙임 (그동안 봇은 기다림 — 서버의 다른 방이 멈추지 않게)
	NavigationServer3D.bake_from_source_geometry_data_async(nm, src, _nav_baked.bind(weakref(self), nm))


# 경기보다 오래 걸릴 수 있는 작업이므로 장면 인스턴스에 콜백을 묶지 않는다.
static func _nav_baked(target: WeakRef, nm: NavigationMesh) -> void:
	var game = target.get_ref()
	if game != null and game.is_inside_tree() and not game.is_queued_for_deletion():
		game._install_nav(nm)


func _install_nav(nm: NavigationMesh) -> void:
	var reg := NavigationRegion3D.new()
	reg.navigation_mesh = nm
	add_child(reg)
	reg.global_transform = arena.global_transform
	_nav_iter0 = NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map)


# ================================================================ 쏘기 (이 PC)
## 총을 들고 있으면 왼쪽 클릭은 쏘기 (밀치기를 막음), 맨손이면 Fighter 의 밀치기(탭·차징 돌진)가 그대로
func try_interact(f: Fighter) -> bool:
	return String(weapon.get(f.slot, "rifle")) != WPN.FIST


func _local_fire(delta: float) -> void:
	if human == null or human.dead or is_ko(human) or picker_open or not (is_playing() or state == State.COUNTDOWN):
		spin = maxf(spin - delta * 3.0, 0.0)
		_fire_was = false
		return
	var wk := my_weapon()
	if wk == WPN.FIST:
		# 맨손: 탄이 남은 총이 생기면(탄약통·총 줍기) 바로 듦
		var gi := _gun_with_ammo()
		if gi >= 0:
			_select_local(gi)
		return
	var w := WPN.get_w(wk)
	var held := human.intent_charge
	var g: Dictionary = inv[cur] if cur < inv.size() else {}
	# 재장전 (여분 탄에서 채움)
	if reload_t > 0.0:
		reload_t -= delta
		if reload_t <= 0.0:
			var need := int(w.mag) - ammo
			var take := mini(need, int(g.get("res", 0)))
			ammo += take
			g.res = int(g.res) - take
			g.mag = ammo
			Sfx.play("ready_ping", -10.0, 1.3)
	elif ammo <= 0:
		if int(g.get("res", 0)) > 0:
			start_reload()
		else:
			# 이 총은 빔 → 다른 총, 없으면 맨손
			g.mag = 0
			var gi := _gun_with_ammo()
			_select_local(gi)
			Sfx.play("water_empty", 0.0, 1.0)
			if gi < 0:
				_feed("탄이 다 떨어졌어요! 맨손 밀치기 — 총·탄약통을 주우세요", Color(1.0, 0.8, 0.4))
			return
	# 개틀링 돌리기
	if float(w.spin) > 0.0:
		spin = clampf(spin + (delta / float(w.spin) if held else -delta * 2.0), 0.0, 1.0)
	var can := held and (bool(w.auto) or not _fire_was) and reload_t <= 0.0 and ammo > 0 and is_playing()
	if float(w.spin) > 0.0 and spin < 1.0:
		can = false
	if held and not _fire_was and not is_playing():
		Sfx.play("water_empty", -6.0, 1.2)            # 카운트다운: 아직 못 쏨
	_fire_was = held
	if held:
		_face_t = 0.35
	if _face_t > 0.0:
		_face_t -= delta
		var cf := -human._camera_basis().z
		human.intent_face = Vector3(cf.x, 0, cf.z).normalized()
	if not can:
		return
	var now := net_now()
	if now < float(_fire_next.get(human.slot, 0.0)):
		return
	_fire_next[human.slot] = maxf(float(_fire_next.get(human.slot, 0.0)) + 1.0 / float(w.rate), now - 0.05)
	ammo -= 1
	g.mag = ammo
	# 조준점(화면 가운데)이 닿는 곳
	var ray := human.aim_ray()
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * float(w.range), 1 | 2)
	q.exclude = [human.get_rid()]
	var hit := space.intersect_ray(q)
	var target: Vector3 = hit.position if hit else from + dir * float(w.range)
	var origin := hand_pos(human)
	var spread := float(w.aim) if human.aiming else float(w.hip)
	if not human.is_on_floor():
		spread += 1.5
	var dirs := PackedVector3Array()
	var base := (target - origin).normalized()
	for i in int(w.pellets):
		dirs.append(_spread_dir(base, spread))
	_proj_seq += 1
	var id := human.slot * 1000000 + _proj_seq
	human.push_anim = 0.12
	human.shake = maxf(human.shake, 0.05 if wk != "sniper" and wk != "balloon" else 0.25)
	_shot_sound(wk, true)
	if is_client():
		_spawn_shot(id, human.slot, wk, origin, dirs, wk != "balloon", false)
		send_to_server(["fire", id, wk, origin, dirs])
	else:
		_spawn_shot(id, human.slot, wk, origin, dirs, true, true)


## 쏘는 소리: 무기마다 높낮이·크기 (mine = 내가 쏨, 아니면 멀수록 작게)
func _shot_sound(wk: String, mine: bool, pos: Vector3 = Vector3.ZERO) -> void:
	var w := WPN.get_w(wk)
	var db := -8.0 if bool(w.auto) else -3.0
	var pitch := 1.0
	match wk:
		"sniper":
			pitch = 0.7
			db = 0.0
		"balloon":
			pitch = 0.55
		"shotgun":
			pitch = 0.8
			db = -1.0
		"gatling":
			pitch = 1.25
			db = -11.0
	if mine:
		Sfx.play("water_shot", db, pitch * randf_range(0.95, 1.05))
	elif human:
		var d := pos.distance_to(human.global_position)
		if d < 45.0:
			Sfx.play("water_shot", db - 6.0 - d * 0.35, pitch * randf_range(0.95, 1.05))


func start_reload() -> void:
	if reload_t > 0.0 or human == null or cur >= inv.size():
		return
	var wk := my_weapon()
	if wk == WPN.FIST:
		return
	var w := WPN.get_w(wk)
	if ammo >= int(w.mag) or int(inv[cur].res) <= 0:
		return
	reload_t = float(w.reload)
	Sfx.play("pickup", -8.0, 0.8)


func _spread_dir(base: Vector3, deg: float) -> Vector3:
	if deg <= 0.0:
		return base
	var r := deg_to_rad(deg) * sqrt(_rng.randf())
	var a := _rng.randf() * TAU
	var side := base.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(base).normalized()
	return (base + (side * cos(a) + up * sin(a)) * tan(r)).normalized()


func hand_pos(f: Fighter) -> Vector3:
	return f.global_position + Vector3(0, 1.35, 0) + f.global_transform.basis.x * 0.3 - f.global_transform.basis.z * 0.3


# ================================================================ 물방울
## mine = 이 PC 가 맞힘을 판정 (쏜 사람 PC), sim = 권한 쪽 판정 (봇·물풍선·혼자 연습)
func _spawn_shot(id: int, owner_slot: int, wk: String, origin: Vector3, dirs: PackedVector3Array, mine: bool, sim: bool) -> void:
	var w := WPN.get_w(wk)
	for i in dirs.size():
		var p := {"id": id, "owner": owner_slot, "wk": wk, "pos": origin, "vel": dirs[i] * float(w.speed),
			"t": 0.0, "life": float(w.range) / float(w.speed), "mine": mine, "sim": sim, "node": null, "start": origin}
		if not is_server():
			p.node = _proj_node(wk)
			add_child(p.node)
			# 물줄기는 판정상 눈높이에서 나가지만, 보기엔 물총 끝에서 나와 금방 제 줄로 합쳐짐
			var mz := _muzzle(owner_slot)
			p["voff"] = (mz - origin) if mz.distance_to(origin) < 1.5 else Vector3.ZERO
			(p.node as Node3D).global_position = origin + (p["voff"] as Vector3)
		_projs.append(p)


func _proj_node(wk: String) -> Node3D:
	var w := WPN.get_w(wk)
	var mi := MeshInstance3D.new()
	var key := wk
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = w.color
		m.emission_enabled = true
		m.emission = (w.color as Color) * 0.8
		if wk != "balloon":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = 0.85
		_mats[key] = m
	if wk == "balloon":
		var s := SphereMesh.new()
		s.radius = 0.22
		s.height = 0.5
		s.radial_segments = 10
		s.rings = 6
		mi.mesh = s
	else:
		var c := CapsuleMesh.new()
		c.radius = 0.09 if wk == "sniper" else 0.075
		c.height = 1.8 if wk == "sniper" else 0.8
		c.radial_segments = 6
		c.rings = 1
		mi.mesh = c
	mi.material_override = _mats[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _step_projs(delta: float) -> void:
	if _projs.is_empty():
		return
	var space := get_world_3d().direct_space_state
	var keep: Array = []
	for p in _projs:
		var w := WPN.get_w(String(p.wk))
		var prev: Vector3 = p.pos
		var v: Vector3 = p.vel
		v.y -= float(w.grav) * delta
		var nxt := prev + v * delta
		p.vel = v
		p.t = float(p.t) + delta
		var done := float(p.t) > float(p.life)
		var balloon := String(p.wk) == "balloon"
		# 몸에 맞음
		if not done and (p.mine or p.sim):
			var vf := _proj_victim(int(p.owner), prev, nxt)
			if vf:
				done = true
				nxt = vf.global_position + Vector3(0, 1.0, 0)
				if balloon:
					if p.sim:
						_balloon_boom(p, nxt)
				else:
					_on_proj_hit(p, vf)
		# 벽·땅
		if not done:
			var q := PhysicsRayQueryParameters3D.create(prev, nxt, 1)
			var hit := space.intersect_ray(q)
			if hit:
				nxt = hit.position
				done = true
				if balloon and p.sim:
					_balloon_boom(p, nxt)
				elif not is_server():
					_splash_fx(nxt, w.color, 0.6)
			elif balloon and p.sim and done:
				_balloon_boom(p, nxt)
		p.pos = nxt
		if p.node:
			var n := p.node as Node3D
			var vo: Vector3 = p.get("voff", Vector3.ZERO)
			n.global_position = nxt + vo * clampf(1.0 - float(p.t) / 0.12, 0.0, 1.0)
			if v.length() > 0.1 and not balloon:
				n.look_at(nxt + v, Vector3.UP if absf(v.normalized().y) < 0.99 else Vector3.RIGHT)
				n.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		if done:
			if p.node:
				(p.node as Node).queue_free()
		else:
			keep.append(p)
	_projs = keep


func _proj_victim(owner_slot: int, a: Vector3, b: Vector3) -> Fighter:
	var owner := _fighter_at(owner_slot)
	var best: Fighter = null
	var best_t := INF
	for f in fighters:
		if f.dead or f.slot == owner_slot or is_ko(f):
			continue
		if owner and teams >= 2 and f.team == owner.team:
			continue
		var base := f.global_position
		for hgt: float in [0.4, 0.95, 1.5]:
			var c := base + Vector3(0, hgt, 0)
			var ab := b - a
			var t := clampf((c - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if (a + ab * t).distance_to(c) < HIT_R and t < best_t:
				best_t = t
				best = f
	return best


## 물방울이 몸에 맞음: 쏜 사람 PC 면 서버에 알리고(맞힘 표시), 권한 쪽이면 바로 피해
func _on_proj_hit(p: Dictionary, vf: Fighter) -> void:
	var dist := (p.start as Vector3).distance_to(vf.global_position)
	if not is_server():
		_splash_fx(vf.global_position + Vector3(0, 1.1, 0), WPN.get_w(String(p.wk)).color, 0.8)
	if p.sim:
		_damage(vf, _fighter_at(int(p.owner)), WPN.damage_at(String(p.wk), dist), String(p.wk), p.vel)
	elif p.mine and is_client():
		send_to_server(["hit", int(p.id), vf.slot, dist])
		_show_hitmark(false)


## 권한 쪽: 물풍선 터짐 — 반경 안(벽 너머 빼고) 피해·밀어냄. 쏜 사람은 피해 없이 밀려남 (물풍선 점프)
func _balloon_boom(p: Dictionary, pos: Vector3) -> void:
	var w := WPN.get_w("balloon")
	var r := float(w.splash)
	var att := _fighter_at(int(p.owner))
	_emit(["boom", pos])
	var space := get_world_3d().direct_space_state
	for f in fighters:
		if f.dead or is_ko(f):
			continue
		var c := f.global_position + Vector3(0, 0.9, 0)
		var d := c.distance_to(pos)
		if d > r + 0.4:
			continue
		var q := PhysicsRayQueryParameters3D.create(pos, c, 1)
		if space.intersect_ray(q):
			continue
		var k := clampf(1.0 - d / (r + 0.4), 0.0, 1.0)
		var push := (c - pos).normalized() * (8.0 + 10.0 * k) + Vector3(0, 6.0 + 9.0 * k, 0)
		if f == att:
			_knock(f, push * 1.1)
			continue
		if att and teams >= 2 and f.team == att.team:
			continue
		_knock(f, push)
		_damage(f, att, int(round(float(w.dmg) * (0.35 + 0.65 * k))), "balloon", push)


func _knock(f: Fighter, v: Vector3) -> void:
	if f.remote:
		var pid := f.peer_id
		if pid != 0 and is_server():
			send_to_peer(pid, ["knock", v])
	else:
		f.velocity += v


## 미리 데우기 (PartyGame.warm_up): 물줄기(총마다)·물 튀김·우비를 카메라 앞에 한 번 그려 둠
func _warm_fx(holder: Node3D) -> void:
	var x := -2.0
	for wk in WPN.LIST:
		var n := _proj_node(wk)
		holder.add_child(n)
		n.position = Vector3(x, 0, 0)
		x += 1.0
	_splash_fx(holder.global_position, Color(0.4, 0.8, 1.0), 1.0)
	var coat := _coat_model()
	holder.add_child(coat)
	coat.position = Vector3(0, -1.0, 0)


func _splash_fx(pos: Vector3, col: Color, size: float) -> void:
	if is_server():
		return
	var parts := CPUParticles3D.new()
	parts.one_shot = true
	parts.emitting = true
	parts.amount = int(8 * size) + 4
	parts.lifetime = 0.45
	parts.explosiveness = 1.0
	parts.direction = Vector3.UP
	parts.spread = 180.0
	parts.initial_velocity_min = 1.5 * size
	parts.initial_velocity_max = 4.0 * size
	parts.gravity = Vector3(0, -12, 0)
	parts.scale_amount_min = 0.6
	parts.scale_amount_max = 1.2
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	sm.radial_segments = 6
	sm.rings = 3
	parts.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col * 0.4
	parts.material_override = m
	parts.position = pos
	add_child(parts)
	get_tree().create_timer(0.9).timeout.connect(parts.queue_free)


func _show_hitmark(ko: bool) -> void:
	hitmark_t = 0.22 if not ko else 0.45
	hitmark_ko = ko
	Sfx.play("water_hitmark", -2.0 if ko else -6.0, 0.8 if ko else randf_range(1.0, 1.12))


## 누군가 맞음 (모두의 화면): 맞은 쪽은 움찔·물보라·철퍽 소리, 내가 맞으면 화면 흔들림, 내가 맞혔으면 숫자·맞힘 표시
func _on_hit_event(vslot: int, dmg: int, dir: Vector3, aslot: int, ko: bool, wk: String) -> void:
	if is_server():
		return
	var v := _fighter_at(vslot)
	if v == null:
		return
	var amt := clampf(float(dmg) / 28.0, 0.35, 1.5)
	v.water_hit(amt)
	var col: Color = WPN.get_w(wk).color if wk != WPN.FIST else Color(1.0, 0.9, 0.5)
	var at := v.global_position + Vector3(0, 1.1, 0) - Vector3(dir.x, 0, dir.z) * 0.25
	_splash_fx(at, col, 0.9 + amt * 0.8)
	if human == null:
		return
	if v == human:
		human.shake = maxf(human.shake, 0.18 + 0.25 * amt)
		Sfx.play("water_hurt", -1.0 + amt * 2.0, randf_range(0.92, 1.06))
		if amt > 0.6 or randf() < 0.3:
			human.voice("hit", 0.0)
	else:
		var d := v.global_position.distance_to(human.global_position)
		if d < 35.0:
			Sfx.play("water_hit", -4.0 - d * 0.4 + amt * 3.0, randf_range(0.9, 1.1))
			if amt > 0.8 and randf() < 0.5:
				v.voice("hit", 0.0)
	if aslot == human.slot and v != human:
		_show_hitmark(ko)
		var big := dmg >= 30 or ko
		popup_text(v.global_position + Vector3(randf_range(-0.3, 0.3), 2.0, 0), ("%d" % dmg) + ("!" if big else ""),
			Color(1.0, 0.45, 0.35) if ko else (Color(1.0, 0.85, 0.3) if big else Color(1, 1, 1)))


# ================================================================ 피해 · 쓰러짐 · 다시 나옴 (권한 쪽)
## 우비가 먼저 막고, 남은 만큼 체력. 거품 = 느려짐, 호스·샷건·저격 = 살짝 밀림. 모두에게 "맞음"(움찔·물보라·숫자)
func _damage(v: Fighter, att: Fighter, dmg: int, wk: String, push: Vector3) -> void:
	if v.dead or is_ko(v) or dmg <= 0 or not is_playing():
		return
	var now := net_now()
	if now < float(invuln_until.get(v.slot, 0.0)):
		return
	var left := float(dmg)
	var ar := float(armor.get(v.slot, 0.0))
	if ar > 0.0:
		var absorb := minf(ar, left * 0.7)          # 우비는 피해의 70% 를 대신 받음
		ar -= absorb
		left -= absorb
		armor[v.slot] = ar
		if ar <= 0.0:
			armor.erase(v.slot)
		_emit_to(v, ["arm", ar])
		if ar <= 0.0:
			_emit(["armoff", v.slot])
	var h := float(_hp.get(v.slot, MAX_HP)) - left
	_hp[v.slot] = maxf(h, 0.0)
	_last_hit[v.slot] = now
	var dir := push.normalized() if push.length() > 0.01 else Vector3.ZERO
	_emit_to(v, ["hp", _hp[v.slot], att.slot if att else -1, dir])
	_emit(["hit", v.slot, dmg, dir, att.slot if att else -1, h <= 0.0, wk], false)
	var w := WPN.get_w(wk) if wk != WPN.FIST else {}
	if wk != WPN.FIST and float(w.slow) > 0.0:
		slow_until[v.slot] = now + float(w.slow)
		_emit_to(v, ["slow", float(w.slow)])
	if wk != WPN.FIST and float(w.knock) > 0.0 and h > 0.0:
		var kd := Vector3(dir.x, 0, dir.z).normalized()
		_knock(v, kd * float(w.knock) * 2.2 + Vector3(0, 0.6 * float(w.knock), 0))
	if v.has_node("BotBrain") and att:
		v.get_node("BotBrain").on_hit(att)
	if h <= 0.0:
		_ko(v, att, wk)


func _ko(v: Fighter, att: Fighter, wk: String) -> void:
	var now := net_now()
	deaths[v.slot] = int(deaths.get(v.slot, 0)) + 1
	if att and att != v:
		kos[att.slot] = int(kos.get(att.slot, 0)) + 1
	ko_until[v.slot] = now + RESPAWN_SEC
	armor.erase(v.slot)
	boost_until.erase(v.slot)
	slow_until.erase(v.slot)
	_emit(["ko", v.slot, att.slot if att else -1, wk, int(kos.get(att.slot, 0)) if att else 0, int(deaths[v.slot]), v.global_position])


func _respawn(f: Fighter) -> void:
	ko_until.erase(f.slot)
	var wk := String(next_weapon.get(f.slot, weapon.get(f.slot, "rifle")))
	weapon[f.slot] = wk
	inv_kinds[f.slot] = [wk]
	if _bot_inv.has(f.slot):
		_bot_inv[f.slot] = [_full_gun(wk)]
		_bot_reload.erase(f.slot)
	_hp[f.slot] = MAX_HP
	invuln_until[f.slot] = net_now() + INVULN_SEC
	var p := _pick_spawn(f)
	_emit(["resp", f.slot, p, wk])


## 다시 나올 자리: 적과 가장 먼 가장자리 자리 (조금 무작위)
func _pick_spawn(f: Fighter) -> Vector3:
	var best := Vector3.ZERO
	var best_s := -INF
	for sp in arena.spawns:
		var wp: Vector3 = arena.position + sp
		var dmin := 99.0
		for o in fighters:
			if o == f or o.dead or is_ko(o) or (teams >= 2 and o.team == f.team):
				continue
			dmin = minf(dmin, o.global_position.distance_to(wp))
		var sc := dmin + _rng.randf() * 6.0
		if sc > best_s:
			best_s = sc
			best = wp
	return best + Vector3(0, 0.3, 0)


func _authority_tick(delta: float, now: float) -> void:
	# 다시 나오기
	for slot in ko_until.keys():
		if now >= float(ko_until[slot]):
			_respawn(fighters[int(slot)])
	# 체력 회복 (4초 안 맞으면)
	for f in fighters:
		if f.dead or is_ko(f):
			continue
		var h := float(_hp.get(f.slot, MAX_HP))
		if h < MAX_HP and now - float(_last_hit.get(f.slot, -99.0)) >= REGEN_DELAY:
			_hp[f.slot] = minf(h + REGEN_RATE * delta, MAX_HP)
			var last := float(_hp_send.get(f.slot, -1.0))
			if now - last > 0.25 or _hp[f.slot] >= MAX_HP:
				_hp_send[f.slot] = now
				_emit_to(f, ["hp", _hp[f.slot], -2, Vector3.ZERO])
	# 오래된 쏜 기록 지우기
	if is_server():
		for id in _shots.keys():
			if now - float(_shots[id].t) > 3.0:
				_shots.erase(id)


## 권한 쪽: 모두에게 (서버면 보내고, 자기도 적용)
func _emit(msg: Array, reliable: bool = true) -> void:
	if is_server():
		broadcast(msg, reliable)
		_apply_authority(msg)
	else:
		on_server_message(msg)


func _emit_to(f: Fighter, msg: Array) -> void:
	if f == null:
		return
	if is_server():
		if f.remote and f.peer_id != 0:
			send_to_peer(f.peer_id, msg)
	elif f == human:
		on_server_message(msg)


## 서버가 자기 상태에도 적용 (쓰러짐·다시 나옴)
func _apply_authority(msg: Array) -> void:
	match String(msg[0]):
		"ko":
			var v := _fighter_at(int(msg[1]))
			if v:
				_set_ko_pose(v, true)
		"resp":
			var f := _fighter_at(int(msg[1]))
			if f:
				_set_ko_pose(f, false)
				if not f.remote:
					_teleport(f, msg[2])


func _set_ko_pose(f: Fighter, on: bool) -> void:
	f.downed = on
	f.aiming = false
	if on:
		f.velocity = Vector3(0, f.velocity.y, 0)


func _teleport(f: Fighter, p: Vector3) -> void:
	f.global_position = p
	f.velocity = Vector3.ZERO
	f.net_history.clear()
	var c := -Vector3(p.x, 0, p.z)
	if c.length() > 0.1:
		f.rotation.y = atan2(-c.x, -c.z)
		if f.pitch_pivot and not f.pitch_pivot.top_level:
			f.pitch_pivot.rotation.y = 0.0


## 봇이 쏨 (권한 쪽): target 쪽으로, spread 도 만큼 빗나감. 탄창·여분 탄을 쓰고, 다 쓰면 다른 총·맨손
func bot_fire(f: Fighter, target: Vector3, extra_spread: float) -> bool:
	if f.dead or is_ko(f) or not is_playing():
		return false
	var wk := String(weapon.get(f.slot, "rifle"))
	if wk == WPN.FIST:
		return false
	var w := WPN.get_w(wk)
	var now := net_now()
	if now < float(_fire_next.get(f.slot, 0.0)) or now < float(_bot_reload.get(f.slot, 0.0)):
		return false
	var g := _bot_gun(f.slot)
	if g.is_empty():
		_bot_pick_gun(f)
		return false
	if int(g.mag) <= 0:
		if int(g.res) > 0:
			var take := mini(int(w.mag), int(g.res))
			g.mag = take
			g.res = int(g.res) - take
			_bot_reload[f.slot] = now + float(w.reload)
		else:
			_bot_pick_gun(f)
		return false
	g.mag = int(g.mag) - 1
	_fire_next[f.slot] = now + 1.0 / float(w.rate)
	var origin := hand_pos(f)
	var base := (target - origin).normalized()
	var dirs := PackedVector3Array()
	for i in int(w.pellets):
		dirs.append(_spread_dir(base, float(w.aim) + float(w.hip) * 0.3 + extra_spread))
	_proj_seq += 1
	var id := 900000000 + _proj_seq
	f.push_anim = 0.12
	_spawn_shot(id, f.slot, wk, origin, dirs, false, true)
	if is_server():
		broadcast(["proj", id, f.slot, wk, origin, dirs])
	elif human:
		_shot_sound(wk, false, f.global_position)
	return true


## 권한 쪽 봇: 든 총 (없으면 빈 것)
func _bot_gun(slot: int) -> Dictionary:
	var wk := String(weapon.get(slot, ""))
	for g in _bot_inv.get(slot, []):
		if String(g.k) == wk:
			return g
	return {}


## 권한 쪽 봇: 탄이 남은 총으로 바꿈, 없으면 맨손
func _bot_pick_gun(f: Fighter) -> void:
	var nk := WPN.FIST
	for g in _bot_inv.get(f.slot, []):
		if int(g.mag) + int(g.res) > 0:
			nk = String(g.k)
			break
	if nk != String(weapon.get(f.slot, "")):
		_set_weapon(f.slot, nk)


## 권한 쪽: 누군가의 든 무기가 바뀜 → 모두에게 (총 모양·자세)
func _set_weapon(slot: int, wk: String) -> void:
	weapon[slot] = wk
	if is_server():
		broadcast(["wsw", slot, wk])


## 봇이 탄이 모자란가 (아이템 찾아가기)
func bot_needs_ammo(f: Fighter) -> bool:
	var tot := 0
	for g in _bot_inv.get(f.slot, []):
		tot += int(g.mag) + int(g.res)
	return tot < 12 or String(weapon.get(f.slot, "")) == WPN.FIST


# ================================================================ 아이템 (권한 쪽이 놓고 줍기 판정, 모두에게 알림)
## 종류: "g:총이름" · "hp" 물병 · "ammo" 탄약통 · "armor" 우비 · "speed" 운동화
## 처음: 자리의 70% 에 무작위 아이템. 주운 아이템은 사라지고, 8~18초 뒤 아무 빈 자리(사람과 먼 곳)에 무작위로 새로
func _items_init() -> void:
	_spot_t.clear()
	_regen.clear()
	for i in arena.item_spots.size():
		_spot_t.append(0.0)
	for i in arena.item_spots.size():
		if _rng.randf() < ITEM_FILL:
			_item_spawn(i, false)


func _item_kind() -> String:
	var r := _rng.randf()
	if r < 0.42:
		return "g:" + String(WPN.LIST[_rng.randi_range(0, WPN.LIST.size() - 1)])
	if r < 0.62:
		return "hp"
	if r < 0.82:
		return "ammo"
	if r < 0.91:
		return "armor"
	return "speed"


func _item_spawn(spot: int, notify: bool) -> void:
	_item_seq += 1
	var id := _item_seq
	var p: Vector3 = arena.position + (arena.item_spots[spot] as Vector3) + Vector3(0, 0.05, 0)
	var k := _item_kind()
	items[id] = {"k": k, "p": p, "spot": spot, "node": null}
	_spot_t[spot] = -1.0
	if not is_server():
		_item_show(id)
	if notify and is_server():
		broadcast(["it_add", id, k, p])


## 빈 아이템 자리 하나 (무작위, 10m 안에 사람이 없는 곳 우선)
func _free_spot() -> int:
	var free: Array = []
	for i in _spot_t.size():
		if float(_spot_t[i]) >= 0.0:
			free.append(i)
	if free.is_empty():
		return -1
	for tries in 12:
		var i: int = free[_rng.randi_range(0, free.size() - 1)]
		var p: Vector3 = arena.position + (arena.item_spots[i] as Vector3)
		var ok := true
		for f in fighters:
			if not f.dead and f.global_position.distance_to(p) < 10.0:
				ok = false
				break
		if ok:
			return i
	return free[_rng.randi_range(0, free.size() - 1)]


func _items_list() -> Array:
	var out := []
	for id in items:
		out.append([id, String(items[id].k), items[id].p])
	return out


## 권한 쪽 매 프레임: 가까이 온 사람이 주움, 빈 자리는 시간이 되면 새로
func _items_tick(now: float) -> void:
	for k in range(_regen.size() - 1, -1, -1):
		if now >= float(_regen[k]):
			var spot := _free_spot()
			if spot >= 0:
				_item_spawn(spot, true)
				_regen.remove_at(k)
			else:
				_regen[k] = now + 2.0
	if items.is_empty():
		return
	for f in fighters:
		if f.dead or is_ko(f):
			continue
		var fp := f.global_position
		for id in items.keys():
			var it: Dictionary = items[id]
			var p: Vector3 = it.p
			if absf(fp.y - p.y) > 1.8 or Vector2(fp.x - p.x, fp.z - p.z).length() > ITEM_R:
				continue
			if _take_item(f, id):
				break


## 권한 쪽: f 가 아이템을 주움. 쓸모없으면(체력 가득에 물병 등) 안 주움
func _take_item(f: Fighter, id: int) -> bool:
	var it: Dictionary = items[id]
	var k := String(it.k)
	var now := net_now()
	var extra := ""
	match k:
		"hp":
			var h := float(_hp.get(f.slot, MAX_HP))
			if h >= MAX_HP - 1.0:
				return false
			_hp[f.slot] = minf(h + HP_ITEM, MAX_HP)
			_emit_to(f, ["hp", _hp[f.slot], -2, Vector3.ZERO])
		"armor":
			if float(armor.get(f.slot, 0.0)) >= ARMOR_ITEM - 1.0:
				return false
			armor[f.slot] = ARMOR_ITEM
			_emit_to(f, ["arm", ARMOR_ITEM])
		"speed":
			boost_until[f.slot] = now + SPEED_SEC
		"ammo":
			if _bot_inv.has(f.slot):
				for g in _bot_inv[f.slot]:
					var w := WPN.get_w(String(g.k))
					g.res = int(w.res)
					g.mag = int(w.mag)
				_bot_pick_gun(f)
		_:
			if not k.begins_with("g:"):
				return false
			var gk := k.substr(2)
			var kinds: Array = inv_kinds.get(f.slot, [])
			if not kinds.has(gk):
				if kinds.size() >= WPN.MAX_GUNS:
					# 가득: 든 총(맨손이면 첫 총)을 버리고 바꿈
					var drop := String(weapon.get(f.slot, ""))
					if not kinds.has(drop):
						drop = String(kinds[0])
					extra = drop
					kinds.erase(drop)
				kinds.append(gk)
			inv_kinds[f.slot] = kinds
			if _bot_inv.has(f.slot):
				var bi: Array = _bot_inv[f.slot]
				var found := false
				for g in bi:
					if String(g.k) == gk:
						var w := WPN.get_w(gk)
						g.mag = int(w.mag)
						g.res = int(w.res)
						found = true
				if not found:
					bi = bi.filter(func(g): return String(g.k) != extra)
					bi.append(_full_gun(gk))
					_bot_inv[f.slot] = bi
			weapon[f.slot] = gk
	items.erase(id)
	_spot_t[int(it.spot)] = 0.0
	_regen.append(now + _rng.randf_range(ITEM_RESPAWN_MIN, ITEM_RESPAWN_MAX))
	_emit(["it_take", id, f.slot, k, extra])
	return true


## 보이기: 바닥의 빛나는 고리 + 떠서 도는 모양 + 이름표
func _item_show(id: int) -> void:
	var it: Dictionary = items[id]
	var k := String(it.k)
	var root := Node3D.new()
	_items_root.add_child(root)
	root.global_position = it.p
	var col: Color = WPN.get_w(k.substr(2)).color if k.begins_with("g:") else ITEM_COLORS.get(k, Color.WHITE)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55
	tm.outer_radius = 0.7
	tm.rings = 24
	tm.ring_segments = 6
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = col
	ring.material_override = rm
	ring.scale = Vector3(1, 0.3, 1)
	ring.position.y = 0.05
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	var spin_n := Node3D.new()
	spin_n.name = "Spin"
	spin_n.position.y = 0.8
	root.add_child(spin_n)
	if k.begins_with("g:"):
		var g := _gun_model(k.substr(2))
		g.scale = Vector3.ONE * 1.6
		g.rotation.y = PI * 0.5
		spin_n.add_child(g)
	else:
		match k:
			"hp":
				_gcyl(spin_n, 0.16, 0.45, Vector3.ZERO, _gmat(Color(0.45, 0.8, 1.0)), false)
				_gcyl(spin_n, 0.08, 0.1, Vector3(0, 0.28, 0), _gmat(Color(0.2, 0.5, 0.95)), false)
				_gbox(spin_n, Vector3(0.24, 0.07, 0.34), Vector3(0, 0, 0), _gmat(Color(1, 1, 1)))
				_gbox(spin_n, Vector3(0.07, 0.24, 0.34), Vector3(0, 0, 0), _gmat(Color(1, 1, 1)))
			"ammo":
				_gbox(spin_n, Vector3(0.55, 0.36, 0.38), Vector3.ZERO, _gmat(Color(0.55, 0.6, 0.35)))
				_gbox(spin_n, Vector3(0.57, 0.08, 0.4), Vector3(0, 0.1, 0), _gmat(Color(1.0, 0.8, 0.3)))
				_gsph(spin_n, 0.09, Vector3(0, 0.28, 0), _gmat(Color(0.4, 0.75, 1.0)))
			"armor":
				var body := _gcyl(spin_n, 0.22, 0.5, Vector3.ZERO, _gmat(Color(1.0, 0.88, 0.2)), false)
				body.scale = Vector3(1, 1, 0.7)
				_gsph(spin_n, 0.18, Vector3(0, 0.3, 0), _gmat(Color(1.0, 0.82, 0.15)))
			"speed":
				for sx: float in [-0.13, 0.13]:
					_gbox(spin_n, Vector3(0.16, 0.14, 0.36), Vector3(sx, 0, 0), _gmat(Color(1.0, 0.4, 0.35)))
					_gbox(spin_n, Vector3(0.17, 0.05, 0.38), Vector3(sx, -0.08, 0), _gmat(Color(1, 1, 1)))
	var lab := Label3D.new()
	lab.text = String(WPN.get_w(k.substr(2)).name) if k.begins_with("g:") else String(ITEM_NAMES.get(k, k))
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.font_size = 40
	lab.pixel_size = 0.006
	lab.outline_size = 10
	lab.modulate = col.lightened(0.3)
	lab.position.y = 1.55
	lab.no_depth_test = false
	lab.visibility_range_end = 22.0
	root.add_child(lab)
	it.node = root


func _item_remove_node(id: int) -> void:
	if items.has(id) and items[id].node and is_instance_valid(items[id].node):
		(items[id].node as Node).queue_free()


## 이 PC: 내가 주운 것 적용 (총·탄약통 — 탄은 이 PC 가 셈)
func _local_take(k: String, extra: String) -> void:
	match k:
		"ammo":
			for g in inv:
				var w := WPN.get_w(String(g.k))
				g.res = int(w.res)
				g.mag = int(w.mag)
			if cur < inv.size():
				ammo = int(inv[cur].mag)
			reload_t = 0.0
			if my_weapon() == WPN.FIST and not inv.is_empty():
				_select_local(0)
			_feed("탄약을 가득 채웠어요", Color(1.0, 0.85, 0.4))
		"speed":
			my_boost_until = net_now() + SPEED_SEC
		"hp", "armor":
			pass
		_:
			var gk := k.substr(2)
			if cur < inv.size():
				inv[cur].mag = ammo
			var idx := -1
			for i in inv.size():
				if String(inv[i].k) == gk:
					idx = i
			if idx >= 0:
				inv[idx] = _full_gun(gk)
			else:
				if extra != "":
					inv = inv.filter(func(g): return String(g.k) != extra)
				inv.append(_full_gun(gk))
				idx = inv.size() - 1
			_select_local(idx, false)        # 서버도 이미 이 총으로 바꿔 둠
			_feed("%s 주움!" % String(WPN.get_w(gk).name), Color(0.6, 0.9, 1.0))


# ================================================================ 순위 · 끝
func _check_end() -> void:
	if _ended or play_start_t < 0.0:
		return
	if net_now() - play_start_t < TIME_LIMIT:
		return
	_ended = true
	state = State.ENDED
	state_time = 0.0
	var places := _placements()
	winner_text = _winner_text()
	if is_server():
		broadcast(["end", winner_text, elapsed])
		print("[server] 경기 종료 #%d %s" % [room_id(), winner_text])
		report_result(places)


func _winner_text() -> String:
	if teams >= 2:
		var ts := _team_scores()
		var best := -1
		var best_s := -1
		var tie := false
		for t in ts:
			if int(ts[t]) > best_s:
				best_s = int(ts[t])
				best = int(t)
				tie = false
			elif int(ts[t]) == best_s:
				tie = true
		return "무승부! (%d KO)" % best_s if tie else "%s 승리! 이겼닭! (%d KO)" % [Teams.team_name(best), best_s]
	var order := _solo_order()
	if order.is_empty():
		return "끝"
	var top: Fighter = order[0]
	return "%s 1등! 이겼닭! 오늘 저녁은 물닭이다! (%d KO)" % [top.display_name, int(kos.get(top.slot, 0))]


func _team_scores() -> Dictionary:
	var ts := {}
	for f in fighters:
		ts[f.team] = int(ts.get(f.team, 0)) + int(kos.get(f.slot, 0))
	return ts


func _score(f: Fighter) -> float:
	return float(kos.get(f.slot, 0)) * 1000.0 - float(deaths.get(f.slot, 0))


func _solo_order() -> Array:
	var order := fighters.duplicate()
	order.sort_custom(func(a: Fighter, b: Fighter): return _score(a) > _score(b))
	return order


func _placements() -> Array:
	return _team_placements() if teams >= 2 else _solo_placements()


func _solo_placements() -> Array:
	var order := _solo_order()
	var out := []
	var rank := 0
	var prev := INF
	for i in order.size():
		var f: Fighter = order[i]
		var s := _score(f)
		if i == 0 or absf(s - prev) > 0.01:
			rank = i + 1
		prev = s
		out.append({"rank": rank, "members": [participant(f)], "team": ""})
	return out


func _team_placements() -> Array:
	var ts := _team_scores()
	var members := {}
	for f in fighters:
		if not members.has(f.team):
			members[f.team] = []
		members[f.team].append(participant(f))
	var order: Array = ts.keys()
	order.sort_custom(func(a, b): return int(ts[a]) > int(ts[b]))
	var out := []
	var rank := 0
	var prev := -1
	for i in order.size():
		var tm: int = order[i]
		if i == 0 or int(ts[tm]) != prev:
			rank = i + 1
		prev = int(ts[tm])
		out.append({"rank": rank, "members": members[tm], "team": Teams.team_name(tm)})
	return out


func individual_detail(f: Fighter) -> String:
	return "%d KO · %d번 쓰러짐" % [int(kos.get(f.slot, 0)), int(deaths.get(f.slot, 0))]


## 맨손 밀치기 (탄이 다 떨어졌을 때): 돌피하기와 같은 탭·차징 돌진. 맞으면 밀려나고 경직 + 피해(차징할수록 큼)
## 이 PC(클라이언트)가 맞히면 서버에 알리고, 서버가 거리·기록을 검사해 적용
func deliver_push(a: Fighter, t: Fighter, impulse: Vector3, stun: float) -> bool:
	if t.dead or is_ko(t) or not is_playing() or (teams >= 2 and t.team == a.team):
		return false
	if net_now() < float(invuln_until.get(t.slot, 0.0)):
		return false
	if is_client():
		send_to_server(["push", t.slot, impulse, stun, a.global_position, t.global_position, _render_time(t)])
		_show_hitmark(false)
		return true
	return _apply_push(t, impulse, stun, a)


func _apply_push(t: Fighter, impulse: Vector3, stun: float, a: Fighter) -> bool:
	if t.dead or is_ko(t):
		return false
	var k := clampf((stun - Fighter.TAP_STUN) / (Fighter.STUN_MAX - Fighter.TAP_STUN), 0.0, 1.0)
	var dmg := int(round(lerpf(float(PUSH_DMG_TAP), float(PUSH_DMG_MAX), k)))
	if not t.remote:
		t.receive_push(impulse, stun, a)
	else:
		send_to_peer(t.peer_id, ["knock", impulse, stun, a.slot if a else -1])
	_damage(t, a, dmg, WPN.FIST, impulse)
	return true


## 서버: 사람이 맨손 밀치기를 맞혔다고 알림 — 맨손인지, 가까웠는지, 그때 상대가 거기 있었는지 검사
func _server_receive_push(a: Fighter, target_slot: int, impulse: Vector3, stun: float, apos: Vector3, tpos: Vector3, tt: float) -> void:
	if a.dead or is_ko(a) or not is_playing() or target_slot < 0 or target_slot >= fighters.size():
		return
	if String(weapon.get(a.slot, "")) != WPN.FIST:
		return
	var t := fighters[target_slot]
	if t == a:
		return
	if apos.distance_to(a.global_position) > 3.0:
		return
	if tpos.distance_to(_pos_at(t, tt)) > 2.0 and tpos.distance_to(t.global_position) > 2.0:
		return
	if apos.distance_to(tpos) > a.push_reach + 1.2:
		return
	var h := Vector3(impulse.x, 0.0, impulse.z).limit_length(Fighter.PUSH_FORCE + 1.0)
	_apply_push(t, Vector3(h.x, clampf(impulse.y, 0.0, 6.0), h.z), clampf(stun, 0.0, Fighter.STUN_MAX), a)


# ================================================================ 매 프레임
func _physics_process(delta: float) -> void:
	if not nav_ready and _nav_iter0 >= 0 and NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) > _nav_iter0:
		nav_ready = true
	match net_role:
		NetRole.SERVER:
			_server_tick(delta)
			_step_projs(delta)
			_update_speeds()
			_gadgets_tick(delta)
			if is_playing() or (state == State.COUNTDOWN and play_start_t > 0.0):
				_items_tick(net_now())
			return
		NetRole.CLIENT:
			_client_tick(delta)
		_:
			state_time += delta
			var now := net_now()
			match state:
				State.COUNTDOWN:
					if state_time >= countdown_time:
						state = State.PLAYING
						state_time = 0.0
						play_start_t = now
						picker_open = false
				State.PLAYING:
					elapsed = now - play_start_t
					_authority_tick(delta, now)
					_check_end()
	_step_projs(delta)
	_lock_ko()
	_update_speeds()
	_gadgets_tick(delta)
	if not is_client() and (is_playing() or (state == State.COUNTDOWN and (not is_online_match() or play_start_t > 0.0))):
		_items_tick(net_now())


## 이 PC 가 움직이는 캐릭터의 속도: 든 무기 무게 × 운동화 × 거품
func _update_speeds() -> void:
	var now := net_now()
	for f in fighters:
		if f.remote or (is_client() and f != human):
			continue
		var wk := String(weapon.get(f.slot, "rifle"))
		var m := float(WPN.get_w(wk).move) if wk != WPN.FIST else 1.05
		if now < float(boost_until.get(f.slot, 0.0)):
			m *= SPEED_MULT
		if now < float(slow_until.get(f.slot, 0.0)):
			m *= SLOW_MULT
		f.move_speed = MOVE_SPEED * m
		f.gun_pose = wk != WPN.FIST


# ================================================================ 장치 (발사대·트램펄린·가속 트랙·맨홀·물기둥)
## 이 PC 가 움직이는 캐릭터에만 적용 (사람 = 그 사람 PC, 봇 = 서버). 발사대·물기둥 박자는 서버 시계라 모두 같음
var _tele_cd := {}
var _geyser_cd := {}
var _on_track := {}


func _gadgets_tick(delta: float) -> void:
	if arena == null:
		return
	var now := net_now()
	var base: Vector3 = arena.position
	for g in arena.gadgets:
		var gp: Vector3 = base + (g.p as Vector3)
		match String(g.t):
			"cannon":
				var cyc := int(floor((now + float(g.phase)) / float(g.period)))
				if int(g.last) == cyc:
					continue
				var first := int(g.last) < 0
				g.last = cyc
				if first:
					continue
				var fired := false
				for f in fighters:
					if not _on_pad(f, gp, 1.6, 0.7):
						continue
					fired = true
					if _local_ctl(f):
						var d: Vector3 = g.dir
						f.launch(d * 11.5 + Vector3(0, 17.0, 0))
						if f == human:
							human.shake = maxf(human.shake, 0.5)
							human.voice("surprise", 0.0)
				if fired and not is_server() and human and gp.distance_to(human.global_position) < 45.0:
					Sfx.play("race_cannon", -2.0 - gp.distance_to(human.global_position) * 0.2)
					_splash_fx(gp + Vector3(0, 2.0, 0) - (g.dir as Vector3) * 1.0, Color(0.85, 0.85, 0.85), 2.0)
			"tramp":
				var hh := float(g.half)
				for f in fighters:
					var fp := f.global_position
					if absf(fp.x - gp.x) > hh or absf(fp.z - gp.z) > hh or fp.y - gp.y < -0.15 or fp.y - gp.y > 0.4:
						continue
					if f.velocity.y > 1.0:
						continue
					g.squash = 1.0
					if _local_ctl(f):
						f.launch(Vector3(0, 14.5, 0))
						if f == human:
							Sfx.play("race_boing", 0.0, randf_range(0.95, 1.1))
					elif not is_server() and human and gp.distance_to(human.global_position) < 25.0:
						Sfx.play("race_boing", -10.0, 1.0)
			"track":
				var d: Vector3 = g.dir
				var side := Vector3(-d.z, 0, d.x)
				for f in fighters:
					if not _local_ctl(f):
						continue
					var rel := f.global_position - gp
					var on := absf(rel.y) < 0.6 and absf(rel.dot(d)) < float(g.len) * 0.5 and absf(rel.dot(side)) < float(g.w) * 0.5 and f.is_on_floor()
					if on:
						f.knock = f.knock.lerp(d * 15.0, clampf(delta * 8.0, 0.0, 1.0))
						if not _on_track.get(f.slot, false) and f == human:
							Sfx.play("race_whoosh", -2.0)
					_on_track[f.slot] = on
			"hole":
				for f in fighters:
					if not _local_ctl(f) or now < float(_tele_cd.get(f.slot, 0.0)) or is_ko(f):
						continue
					if not _on_pad(f, gp, 0.85, 0.6):
						continue
					var pr: Dictionary = arena.gadgets[int(g.pair)]
					var out: Vector3 = base + (pr.p as Vector3)
					var to_c := Vector3(-out.x, 0, -out.z).normalized()
					_tele_cd[f.slot] = now + 2.5
					_teleport(f, out + to_c * 1.9 + Vector3(0, 0.3, 0))
					f.launch(Vector3(to_c.x * 4.0, 8.0, to_c.z * 4.0))
					if f.has_node("BotBrain"):
						f.get_node("BotBrain").has_goal = false
					if f == human:
						Sfx.play("race_splash", 0.0)
						_feed("맨홀 순간이동!", Color(0.75, 0.6, 1.0))
					if not is_server():
						_splash_fx(gp + Vector3(0, 0.5, 0), Color(0.6, 0.4, 1.0), 1.2)
						_splash_fx(out + Vector3(0, 0.5, 0), Color(0.6, 0.4, 1.0), 1.2)
			"geyser":
				var cyc2 := fposmod(now + float(g.phase), float(g.period))
				if cyc2 > 1.2:
					continue
				for f in fighters:
					if not _local_ctl(f) or now < float(_geyser_cd.get(f.slot, 0.0)):
						continue
					var rel2 := f.global_position - gp
					if Vector2(rel2.x, rel2.z).length() > 1.25 or rel2.y < -0.3 or rel2.y > 3.0:
						continue
					_geyser_cd[f.slot] = now + 1.6
					f.launch(Vector3(0, 19.0, 0))
					if f == human:
						Sfx.play("race_splash", 0.0, 0.8)
						human.shake = maxf(human.shake, 0.4)


## 맨홀에서 막 나온 자리 근처인가 (순간이동은 이동 속도 검사에서 뺌)
func _near_hole(pos: Vector3) -> bool:
	for g in arena.gadgets:
		if String(g.t) == "hole" and pos.distance_to(arena.position + (g.p as Vector3)) < 4.5:
			return true
	return false


func _on_pad(f: Fighter, gp: Vector3, r: float, dy: float) -> bool:
	var rel := f.global_position - gp
	return Vector2(rel.x, rel.z).length() < r and absf(rel.y) < dy and not f.dead and not is_ko(f)


## 이 PC 가 움직이는 캐릭터인가 (서버 = 봇, 클라이언트 = 나, 혼자 = 모두)
func _local_ctl(f: Fighter) -> bool:
	if f.remote or f.dead or is_ko(f):
		return false
	return not is_client() or f == human


## 쓰러져 있는 동안 못 움직임
func _lock_ko() -> void:
	for f in fighters:
		if is_ko(f) and not f.remote:
			f.intent_move = Vector3.ZERO
			f.intent_jump = false
			f.lock_timer = maxf(f.lock_timer, 0.1)


## R 은 재장전 (기본 '다시 하기' 단축키와 겹침) — 결과 화면 Enter 만 기본대로
func _unhandled_input(event: InputEvent) -> void:
	if state == State.ENDED:
		super(event)


func _process(delta: float) -> void:
	if is_server():
		return
	_local_fire(delta)
	_spin_items(delta)
	if arena:
		arena.animate(net_now(), delta, fighters)
	_refresh_guns()
	hitmark_t = maxf(hitmark_t - delta, 0.0)
	hurt_t = maxf(hurt_t - delta, 0.0)
	if human:
		touch_push_label = "밀치기" if my_weapon() == WPN.FIST else "쏘기"
	# 쓰러진 동안 무기 고르기 창
	if human and is_ko(human) and not picker_open and state == State.PLAYING:
		picker_open = true
	if human and not is_ko(human) and state == State.PLAYING and picker_open and not _picker_hold:
		picker_open = false


var _picker_hold := false


## 아이템이 둥둥 떠서 돎
func _spin_items(delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for id in items:
		var n = items[id].node
		if n == null or not is_instance_valid(n):
			continue
		var sp: Node3D = (n as Node3D).get_node_or_null("Spin")
		if sp:
			sp.rotation.y += delta * 1.8
			sp.position.y = 0.8 + sin(t * 2.5 + float(id)) * 0.12
var _guns := {}                         ## slot -> [무기 이름, 손에 든 물총 모형]


# ================================================================ 손에 든 물총 (겉모습)
func _refresh_guns() -> void:
	for f in fighters:
		if not is_instance_valid(f) or f.torso == null:
			continue
		var wk := String(weapon.get(f.slot, "rifle"))
		f.gun_pose = wk != WPN.FIST
		var gc: Array = _guns.get(f.slot, [])
		if gc.is_empty() or String(gc[0]) != wk or not is_instance_valid(gc[1]):
			if not gc.is_empty() and is_instance_valid(gc[1]):
				(gc[1] as Node3D).queue_free()
			var g := _gun_model(wk)
			f.torso.add_child(g)
			g.position = Vector3(0.1, 0.4, -0.36)
			_guns[f.slot] = [wk, g, gc[2] if gc.size() > 2 else null]
			gc = _guns[f.slot]
		(gc[1] as Node3D).visible = not f.downed
		# 우비 (노란 겉옷): 막이가 남아 있는 동안
		var coat_on := armor.has(f.slot) and not f.downed
		var coat = gc[2]
		if coat_on and (coat == null or not is_instance_valid(coat)):
			coat = _coat_model()
			f.torso.add_child(coat)
			gc[2] = coat
		if coat != null and is_instance_valid(coat):
			(coat as Node3D).visible = coat_on
		# 운동화: 발밑에 빨간 바람
		if net_now() < float(boost_until.get(f.slot, 0.0)) and f.velocity.length() > 2.0 and Engine.get_physics_frames() % 6 == f.slot % 6:
			_splash_fx(f.global_position + Vector3(0, 0.15, 0), Color(1.0, 0.5, 0.4), 0.4)


func _coat_model() -> Node3D:
	var root := Node3D.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.86, 0.2)
	m.roughness = 0.3
	var body := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = 0.33
	c.height = 0.95
	c.radial_segments = 12
	c.rings = 4
	body.mesh = c
	body.material_override = m
	body.position = Vector3(0, 0.22, 0)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(body)
	var hood := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.34
	hs.height = 0.5
	hs.is_hemisphere = true
	hood.mesh = hs
	hood.material_override = m
	hood.position = Vector3(0, 0.95, 0.03)
	hood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(hood)
	return root


func _muzzle(slot: int) -> Vector3:
	var cur: Array = _guns.get(slot, [])
	var f := _fighter_at(slot)
	if cur.is_empty() or not is_instance_valid(cur[1]) or not (cur[1] as Node3D).is_inside_tree():
		return hand_pos(f) if f else Vector3.ZERO
	var reach := 0.75 if String(cur[0]) == "sniper" else 0.5
	return (cur[1] as Node3D).global_transform * Vector3(0, 0, -reach)


func _gun_model(wk: String) -> Node3D:
	var root := Node3D.new()
	var w := WPN.get_w(wk)
	var col: Color = w.color
	var body := _gmat(col.darkened(0.15))
	var dark := _gmat(Color(0.22, 0.25, 0.32))
	var tank := _gmat(Color(1.0, 0.85, 0.25))
	var water := _gmat(col.lightened(0.35))
	match wk:
		"rifle":
			_gbox(root, Vector3(0.11, 0.13, 0.5), Vector3(0, 0, -0.05), body)
			_gcyl(root, 0.03, 0.22, Vector3(0, 0, -0.38), dark, true)
			_gcyl(root, 0.07, 0.22, Vector3(0, 0.12, -0.02), water, true)
			_gbox(root, Vector3(0.07, 0.15, 0.08), Vector3(0, -0.12, 0.08), dark)
		"shotgun":
			_gbox(root, Vector3(0.15, 0.14, 0.42), Vector3(0, 0, 0), body)
			_gcyl(root, 0.045, 0.3, Vector3(-0.04, 0.01, -0.33), dark, true)
			_gcyl(root, 0.045, 0.3, Vector3(0.04, 0.01, -0.33), dark, true)
			_gbox(root, Vector3(0.12, 0.08, 0.16), Vector3(0, -0.06, -0.2), tank)
			_gbox(root, Vector3(0.07, 0.15, 0.08), Vector3(0, -0.12, 0.12), dark)
		"sniper":
			_gbox(root, Vector3(0.1, 0.12, 0.55), Vector3(0, 0, 0.02), body)
			_gcyl(root, 0.03, 0.55, Vector3(0, 0.01, -0.52), dark, true)
			_gcyl(root, 0.04, 0.24, Vector3(0, 0.12, -0.02), _gmat(Color(0.15, 0.15, 0.2)), true)
			_gcyl(root, 0.05, 0.03, Vector3(0, 0.12, -0.15), water, true)
			_gbox(root, Vector3(0.07, 0.15, 0.08), Vector3(0, -0.12, 0.1), dark)
		"balloon":
			_gcyl(root, 0.11, 0.7, Vector3(0, 0.02, -0.08), body, true)
			_gcyl(root, 0.125, 0.06, Vector3(0, 0.02, -0.43), dark, true)
			var b := _gsph(root, 0.12, Vector3(0, 0.02, -0.44), _gmat(Color(1.0, 0.5, 0.65)))
			b.scale = Vector3(1, 1, 0.8)
			_gbox(root, Vector3(0.07, 0.15, 0.08), Vector3(0, -0.12, 0.05), dark)
		"gatling":
			_gbox(root, Vector3(0.2, 0.18, 0.36), Vector3(0, 0, 0.02), body)
			for i in 6:
				var a := TAU * float(i) / 6.0
				_gcyl(root, 0.025, 0.42, Vector3(cos(a) * 0.065, sin(a) * 0.065, -0.36), dark, true)
			_gcyl(root, 0.1, 0.3, Vector3(0, 0.17, 0.02), tank, false)
			_gbox(root, Vector3(0.07, 0.15, 0.08), Vector3(0, -0.14, 0.1), dark)
	return root


func _gmat(c: Color) -> StandardMaterial3D:
	var key := "g" + c.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.5
		_mats[key] = m
	return _mats[key]


func _gpart(root: Node3D, mesh: Mesh, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi


func _gbox(root: Node3D, size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _gpart(root, b, pos, m)


func _gcyl(root: Node3D, r: float, h: float, pos: Vector3, m: Material, along_z: bool) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 10
	c.rings = 1
	var mi := _gpart(root, c, pos, m)
	if along_z:
		mi.rotation.x = PI * 0.5
	return mi


func _gsph(root: Node3D, r: float, pos: Vector3, m: Material) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 10
	s.rings = 6
	return _gpart(root, s, pos, m)


# ================================================================ 서버
func _server_tick(delta: float) -> void:
	var now := net_now()
	match state:
		State.COUNTDOWN:
			if play_start_t < 0.0:
				_wait_time += delta
				if _all_loaded() or _wait_time > LOAD_WAIT_MAX:
					play_start_t = now + countdown_time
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
				f.net_pending.clear()
			_authority_tick(delta, now)
			_check_end()
		State.ENDED:
			state_time += delta
	_lock_ko()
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


## 그 시각쯤의 위치 (기록에서)
func _pos_at(f: Fighter, t: float) -> Vector3:
	var best: Vector3 = f.global_position
	var bd := INF
	for e in f.net_history:
		var d := absf(float(e[0]) - t)
		if d < bd:
			bd = d
			best = e[1]
	return best


func on_client_message(pid: int, msg: Array) -> void:
	if msg.is_empty():
		return
	var f: Fighter = fighters[_slot_of_peer[pid]] if _slot_of_peer.has(pid) else null
	match String(msg[0]):
		"loaded":
			_loaded[pid] = true
			if f:
				send_to_peer(pid, ["scores", kos, deaths])
				send_to_peer(pid, ["it_all", _items_list()])
				for o in fighters:
					if o != f:
						send_to_peer(pid, ["wsw", o.slot, String(weapon.get(o.slot, ""))])
		"st":
			if f and msg.size() >= 3 and _loaded.has(pid) and play_start_t > 0.0:
				_server_receive_state(f, float(msg[1]), msg[2])
		"wpn":
			if f and msg.size() >= 2 and WPN.LIST.has(String(msg[1])):
				next_weapon[f.slot] = String(msg[1])
				if state == State.COUNTDOWN:
					inv_kinds[f.slot] = [String(msg[1])]
					picked[f.slot] = true
					_set_weapon(f.slot, String(msg[1]))
		"fire":
			if f and is_playing() and not is_ko(f) and msg.size() >= 5 and msg[3] is Vector3 and msg[4] is PackedVector3Array:
				_server_receive_fire(f, pid, int(msg[1]), String(msg[2]), msg[3], msg[4])
		"hit":
			if f and msg.size() >= 4:
				_server_receive_hit(f, int(msg[1]), int(msg[2]), float(msg[3]))
		"push":
			if f and msg.size() >= 8 and msg[2] is Vector3:
				_server_receive_push(f, int(msg[1]), msg[2], float(msg[3]), msg[4], msg[5], float(msg[6]))
		"sw":
			# 든 무기 바꿈: 가진 총이거나 맨손만
			if f and msg.size() >= 2:
				var nk := String(msg[1])
				if nk == WPN.FIST or (inv_kinds.get(f.slot, []) as Array).has(nk):
					_set_weapon(f.slot, nk)
		"pop":
			if msg.size() >= 4:
				broadcast(["pop", String(msg[1]), msg[2], msg[3]], true, pid)


## 서버: 쏨 — 무기·연사 속도·손 위치 검사 후 다른 사람에게 보여 주고, 맞힘 알림을 받을 수 있게 기록
func _server_receive_fire(f: Fighter, pid: int, id: int, wk: String, origin: Vector3, dirs: PackedVector3Array) -> void:
	if not WPN.W.has(wk) or wk != String(weapon.get(f.slot, "")) or id / 1000000 != f.slot:
		return
	var w := WPN.get_w(wk)
	var now := net_now()
	if now < float(_fire_next.get(f.slot, 0.0)) - 0.12:
		return
	_fire_next[f.slot] = maxf(float(_fire_next.get(f.slot, 0.0)), now - 0.1) + 1.0 / float(w.rate)
	if origin.distance_to(f.global_position + Vector3(0, 1.3, 0)) > 3.0:
		return
	var ds := PackedVector3Array()
	for i in mini(dirs.size(), int(w.pellets)):
		ds.append(dirs[i].normalized())
	_shots[id] = {"owner": f.slot, "wk": wk, "t": now, "origin": origin, "left": ds.size()}
	# 물풍선은 서버가 날려서 터뜨림, 나머지는 보기만 (맞힘은 쏜 사람 PC 가 알림)
	_spawn_shot(id, f.slot, wk, origin, ds, false, wk == "balloon")
	broadcast(["proj", id, f.slot, wk, origin, ds], true, pid)


## 서버: 맞힘 알림 검사 — 그 쏜 것이 있고, 물방울이 남았고, 거리 안이고, 벽에 안 막혔으면 피해
func _server_receive_hit(f: Fighter, id: int, victim: int, dist: float) -> void:
	if not _shots.has(id) or not is_playing():
		return
	var s: Dictionary = _shots[id]
	if int(s.owner) != f.slot or int(s.left) <= 0 or String(s.wk) == "balloon":
		return
	var v := _fighter_at(victim)
	if v == null or v == f or v.dead or is_ko(v) or (teams >= 2 and v.team == f.team):
		return
	var w := WPN.get_w(String(s.wk))
	var origin: Vector3 = s.origin
	var vp := v.global_position
	var vp_then := _pos_at(v, float(s.t))
	var d := minf(origin.distance_to(vp), origin.distance_to(vp_then))
	if d > float(w.range) + 3.0:
		return
	# 벽: 지금 위치나 쏜 때 위치 중 하나라도 보였으면 인정 (지연 보정)
	var space := get_world_3d().direct_space_state
	var seen := false
	for pp in [vp, vp_then]:
		var q := PhysicsRayQueryParameters3D.create(origin, (pp as Vector3) + Vector3(0, 1.0, 0), 1)
		if not space.intersect_ray(q):
			seen = true
			break
	if not seen:
		return
	s.left = int(s.left) - 1
	_damage(v, f, WPN.damage_at(String(s.wk), clampf(dist, 0.0, d + 2.0)), String(s.wk), (vp - origin).normalized())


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
		if pos.distance_to(last[1]) > 45.0 * dt + 1.5 and not is_ko(f) and not _near_hole(pos):
			f.net_rejects += 1
			if f.net_rejects < 20:
				return
	f.net_rejects = 0
	f.global_position = pos
	f.rotation.y = e[2]
	f.velocity = e[3]
	Sync.apply_flags(f, int(e[4]), float(e[5]))
	_record_history(f, t, pos)


func on_player_left(pid: int) -> void:
	if not _slot_of_peer.has(pid):
		return
	var f := fighters[_slot_of_peer[pid]]
	_slot_of_peer.erase(pid)
	f.peer_id = 0
	f.remote = false
	f.display_name = "Bot (%s)" % f.display_name
	f.net_history.clear()
	var brain := BOT_BRAIN.new()
	brain.game = self
	brain.f = f
	f.add_child(brain)
	broadcast(["takeover", f.slot, f.display_name])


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
					picker_open = false
			else:
				state_time = 0.0
		State.PLAYING:
			elapsed = maxf(now - play_start_t, 0.0)
			state_time += delta
		State.ENDED:
			state_time += delta
	for f in fighters:
		if f.remote and not f.dead:
			Sync.apply_interpolated(f, _render_time(f))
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
		"proj":
			var sf := _fighter_at(int(msg[2]))
			if sf and sf.remote:
				sf.push_anim = 0.12
			if sf:
				_shot_sound(String(msg[3]), false, sf.global_position)
			_spawn_shot(int(msg[1]), int(msg[2]), String(msg[3]), msg[4], msg[5], false, false)
		"boom":
			_splash_fx(msg[1], WPN.get_w("balloon").color, 2.2)
			if human and (msg[1] as Vector3).distance_to(human.global_position) < 40.0:
				Sfx.play("water_ko", -4.0 - (msg[1] as Vector3).distance_to(human.global_position) * 0.25, 0.85)
		"hp":
			var old := my_hp
			my_hp = float(msg[1])
			if my_hp < old - 0.5:
				hp_before_hit = maxf(old, hp_before_hit) if hurt_t > 0.0 else old
				hurt_t = 0.5
				hurt_dir = msg[3] if msg.size() > 3 and msg[3] is Vector3 else Vector3.ZERO
		"hit":
			_on_hit_event(int(msg[1]), int(msg[2]), msg[3], int(msg[4]), bool(msg[5]), String(msg[6]) if msg.size() > 6 else "")
		"knock":
			if human and not human.dead and not is_ko(human):
				if msg.size() >= 3:
					human.receive_push(msg[1], float(msg[2]), _fighter_at(int(msg[3])) if msg.size() > 3 else null)
				else:
					human.velocity += msg[1]
		"arm":
			my_armor = float(msg[1])
		"armoff":
			armor.erase(int(msg[1]))
		"slow":
			my_slow_until = net_now() + float(msg[1])
			if human:
				slow_until[human.slot] = my_slow_until
		"wsw":
			var wf := _fighter_at(int(msg[1]))
			if wf and wf != human:
				weapon[wf.slot] = String(msg[2])
		"it_all":
			for id in items.keys():
				_item_remove_node(id)
			items.clear()
			for e in msg[1]:
				items[int(e[0])] = {"k": String(e[1]), "p": e[2], "spot": -1, "node": null}
				_item_show(int(e[0]))
		"it_add":
			var nid := int(msg[1])
			if not items.has(nid):
				items[nid] = {"k": String(msg[2]), "p": msg[3], "spot": -1, "node": null}
				_item_show(nid)
				if human and (msg[3] as Vector3).distance_to(human.global_position) < 25.0:
					Sfx.play("item_spawn", -6.0)
		"it_take":
			var tid := int(msg[1])
			var tf := _fighter_at(int(msg[2]))
			var tk := String(msg[3])
			var tp: Vector3 = items[tid].p if items.has(tid) else (tf.global_position if tf else Vector3.ZERO)
			_item_remove_node(tid)
			items.erase(tid)
			if tf:
				match tk:
					"armor":
						armor[tf.slot] = ARMOR_ITEM
					"speed":
						boost_until[tf.slot] = now + SPEED_SEC
					_:
						if tk.begins_with("g:") and tf != human:
							weapon[tf.slot] = tk.substr(2)
				if tf == human:
					_local_take(tk, String(msg[4]))
					Sfx.play("pickup", -2.0, 1.0)
					if randf() < 0.5:
						human.voice("pickup", 0.0)
				elif human and tp.distance_to(human.global_position) < 20.0:
					Sfx.play("pickup", -14.0, 1.1)
				_splash_fx(tp + Vector3(0, 0.8, 0), Color(1.0, 0.95, 0.6), 0.8)
		"ko":
			var v := _fighter_at(int(msg[1]))
			var a := _fighter_at(int(msg[2]))
			if v:
				deaths[v.slot] = int(msg[5])
				ko_until[v.slot] = now + RESPAWN_SEC
				_set_ko_pose(v, true)
				_splash_fx(v.global_position + Vector3(0, 1.0, 0), Color(0.4, 0.75, 1.0), 3.0)
				armor.erase(v.slot)
				if human and v.global_position.distance_to(human.global_position) < 40.0:
					v.voice("surprise", 0.0)
					Sfx.play("water_ko", -2.0 - v.global_position.distance_to(human.global_position) * 0.2, 1.0)
				if v == human:
					human.shake = maxf(human.shake, 0.7)
			if a:
				kos[a.slot] = int(msg[4])
			var wname := WPN.display_name(String(msg[3]))
			var line := ("%s → %s  (%s)" % [a.display_name, v.display_name, wname]) if a and v else ("%s 흠뻑!" % (v.display_name if v else "?"))
			var col := Color(1.0, 0.85, 0.4) if (a == human or v == human) else Color(0.92, 0.95, 1.0)
			_feed(line, col)
			if v == human:
				my_hp = 0.0
				reload_t = 0.0
				human.aiming = false
				human.touch_aim = false
		"resp":
			var f := _fighter_at(int(msg[1]))
			if f:
				ko_until.erase(f.slot)
				weapon[f.slot] = String(msg[3])
				_set_ko_pose(f, false)
				invuln_until[f.slot] = now + INVULN_SEC
				armor.erase(f.slot)
				boost_until.erase(f.slot)
				slow_until.erase(f.slot)
				if f == human:
					_teleport(f, msg[2])
					my_hp = MAX_HP
					hurt_t = 0.0
					my_armor = 0.0
					my_boost_until = 0.0
					my_slow_until = 0.0
					_give_local(String(msg[3]))
					picker_open = false
				elif not f.remote:
					_teleport(f, msg[2])
		"scores":
			for k in msg[1]:
				kos[int(k)] = int(msg[1][k])
			for k in msg[2]:
				deaths[int(k)] = int(msg[2][k])
		"pop":
			popup_text(msg[2], String(msg[1]), msg[3])
		"end":
			state = State.ENDED
			state_time = 0.0
			winner_text = String(msg[1])
			elapsed = float(msg[2])
			_ended = true
		"takeover":
			var tf := _fighter_at(int(msg[1]))
			if tf:
				tf.display_name = String(msg[2])
				if tf.name_tag:
					tf.name_tag.text = tf.display_name


func _feed(text: String, color: Color) -> void:
	feed.append([text, color, Time.get_ticks_msec() / 1000.0])
	while feed.size() > 6:
		feed.pop_front()


func _fighter_at(slot: int) -> Fighter:
	return fighters[slot] if slot >= 0 and slot < fighters.size() else null


func _on_net_disconnected() -> void:
	_feed("서버와 연결이 끊어졌습니다", Color(1.0, 0.5, 0.45))
	leave_after_disconnect(2.0)


func _exit_tree() -> void:
	if Net.game_message.is_connected(on_server_message):
		Net.game_message.disconnect(on_server_message)
	if Net.disconnected.is_connected(_on_net_disconnected):
		Net.disconnected.disconnect(_on_net_disconnected)
