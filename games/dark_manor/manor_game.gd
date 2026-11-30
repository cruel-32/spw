extends PartyGame
## 깜깜 저택 (기획: 프로젝트 문서 깜깜저택_기획.md) — 1단계: 저택 · 역할 · 낮/밤/아침/투표 흐름 · 문 · 보이는 사람에게만 채팅
##
## 흐름 (서버가 정함, 모든 시각은 서버 시계)
##   역할 공개 → [1일] 낮 90초 → 밤 180초 → [2일] 아침 회의 90초 → 투표 20초 → 낮 → 밤 … 최대 5일
##   (간식·하트·좀비 사탕·투표·승패는 다음 단계에서. 지금은 5일째 밤이 끝나면 '사람 승' 으로 끝남)
## 온라인: 서버가 규칙·문·역할·채팅 대상을 정하고, 내 캐릭터는 내 PC 가 움직여 위치를 보냄 (무궁화와 같은 방식)
##   역할은 본인에게만 보냄. 채팅은 서버가 '말한 사람이 보이는 사람'에게만 보냄 (밤엔 이름 없이)
## 개발용: 서버 환경 변수 SPW_MANOR_DOLLS=N → 가만히 서성이는 '테스트 인형' N개를 넣음 (게임 규칙상 봇 없음)
##         SPW_MANOR_FAST=1 → 페이즈를 아주 짧게 (흐름 확인용)

const HUD_SCRIPT := preload("res://games/dark_manor/manor_hud.gd")
const MANSION := preload("res://games/dark_manor/mansion.gd")
const Sync := preload("res://scripts/core/fighter_sync.gd")
const Settings := preload("res://scripts/core/settings.gd")

const MAX_DAYS := 5
const PHASE_SEC := {"role": 6.0, "day": 90.0, "night": 180.0, "morning": 90.0, "vote": 20.0}
const PHASE_FAST := {"role": 4.0, "day": 14.0, "night": 16.0, "morning": 10.0, "vote": 6.0}
const PHASE_NAMES := {"role": "역할 공개", "day": "낮", "night": "밤", "morning": "아침 회의", "vote": "투표", "end": "끝"}
const ZOMBIES := {6: 1, 7: 1, 8: 2, 9: 2, 10: 2, 11: 2, 12: 3}
const MOVE_SPEED := 5.0
const DOOR_REACH := 1.9
const CHAT_RANGE_DAY := 15.0
const CHAT_RANGE_NIGHT := 7.0
const MANSION_Y := 40.0

const SNAPSHOT_HZ := 20.0
const SEND_HZ := 30.0
const HISTORY_SEC := 1.0

var mansion: Node3D
var phase := ""                      ## role · day · night · morning · vote · end
var day := 0
var phase_t0 := 0.0                  ## 서버 시각
var phase_t1 := 0.0
var my_role := ""                    ## 이 PC 사람의 편: human / zombie (서버는 모두 알고 있음 — roles)
var my_allies: Array = []            ## 좀비: 동료 이름
var roles := {}                      ## (서버·오프라인) slot -> "human" / "zombie"
var result_text := ""
var night_k := 0.0                   ## 0 = 낮 조명, 1 = 밤 (부드럽게)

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
	if is_server():
		return
	_setup_input()
	_find_lighting()
	if human:
		human.cam_default_len = 3.0
		if human.spring_arm:
			human.spring_arm.spring_length = 3.0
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


## E = 문·줍기·간식 (이 게임에서는 밀치기 키에서 E 를 뺀다)
func _setup_input() -> void:
	if not InputMap.has_action(&"interact"):
		InputMap.add_action(&"interact")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_E
		InputMap.action_add_event(&"interact", ev)
	if InputMap.has_action(&"push"):
		for ev in InputMap.action_get_events(&"push"):
			var k := ev as InputEventKey
			if k and (k.physical_keycode == KEY_E or k.keycode == KEY_E):
				InputMap.action_erase_event(&"push", ev)
				_push_e_removed.append(ev)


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
		entries.append({"peer": 0, "name": "나"})
		var n := int(OS.get_environment("SPW_MANOR_DOLLS")) if OS.get_environment("SPW_MANOR_DOLLS") != "" else 5
		for b in n:
			entries.append({"peer": 0, "name": "인형 %d" % (b + 1)})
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
		if not f.is_human and not f.remote:
			f.set_meta(&"doll", true)
		add_child(f)
		fighters.append(f)
		if f.is_human:
			human = f


func is_doll(f: Fighter) -> bool:
	return f.has_meta(&"doll")


# ================================================================ 권한 쪽 (서버·혼자 연습) — 흐름
func _authority() -> bool:
	return net_role != NetRole.CLIENT


func _dur(p: String) -> float:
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
		"morning":
			_seat_everyone()
		"day":
			pass


func _next_phase(now: float) -> void:
	match phase:
		"role":
			_set_phase("day", 1, now)
		"day":
			_set_phase("night", day, now)
		"night":
			if day >= MAX_DAYS:
				_end("5일을 버텼어요 — 사람 승리!\n(간식·감염·투표는 다음 단계에서 붙어요)")
			else:
				_set_phase("morning", day + 1, now)
		"morning":
			_set_phase("vote", day, now)
		"vote":
			_set_phase("day", day, now)


func _end(text: String) -> void:
	_emit(["end", text])


## 아침: 살아 있는 사람을 회의 의자로 (내 캐릭터는 각자 PC 가 옮김)
func _seat_everyone() -> void:
	var k := 0
	for f in fighters:
		if f.dead:
			continue
		var pos: Vector3 = mansion.seat_pos(k) + Vector3(0, 0.25, 0)
		var yaw: float = mansion.seat_yaw(k)
		k += 1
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
		"end":
			phase = "end"
			state = State.ENDED
			state_time = 0.0
			result_text = String(msg[1])


## 문 열기·닫기 요청 (권한 쪽에서 판정)
func _try_door(f: Fighter, i: int) -> void:
	if i < 0 or i >= mansion.doors.size() or f.dead or phase in ["role", "morning", "vote", "end", ""]:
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


func _phase_tick(now: float) -> void:
	if not _authority() or not _started or phase == "end" or phase == "":
		return
	if now >= phase_t1:
		_next_phase(now)


## 역할 공개·아침·투표 동안은 제자리 (자리에 앉아 있음)
func _lock_movement() -> void:
	if phase in ["role", "morning", "vote"]:
		for f in fighters:
			if not f.remote:
				f.lock_timer = maxf(f.lock_timer, 0.15)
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
	# 조명: 밤이면 어둡게 (2초에 걸쳐)
	var want := 1.0 if phase == "night" else 0.0
	night_k = move_toward(night_k, want, delta / 2.0)
	_apply_lighting(night_k)
	# E: 가까운 문
	if human and not human.dead and Input.is_action_just_pressed(&"interact") and not Settings.popup_open \
			and (chat_ui == null or not chat_ui.get("is_open")):
		interact()


## E 키·터치 버튼: 가까운 문 열고 닫기
func interact() -> void:
	if human == null or human.dead:
		return
	var i: int = mansion.nearest_door(human.global_position, DOOR_REACH)
	if i < 0:
		return
	if is_client():
		send_to_server(["door", i])
	else:
		_try_door(human, i)


## HUD: 지금 E 로 할 수 있는 것 (없으면 "")
func interact_hint() -> String:
	if human == null or human.dead or phase in ["role", "morning", "vote", "end", ""]:
		return ""
	var i: int = mansion.nearest_door(human.global_position, DOOR_REACH)
	if i < 0:
		return ""
	return "문 닫기" if bool(mansion.doors[i].open) else "문 열기"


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
				send_to_peer(pid, ["role", roles.get(f.slot, "human"), _allies_of(f)])
				for i in mansion.doors.size():
					if bool(mansion.doors[i].open):
						send_to_peer(pid, ["door", i, true])
		"st":
			if f and not f.dead and msg.size() >= 3 and _loaded.has(pid):
				_server_receive_state(f, float(msg[1]), msg[2])
		"door":
			if f and msg.size() >= 2:
				_try_door(f, int(msg[1]))
		"push":
			if f and msg.size() >= 4 and is_playing():
				_server_receive_push(f, int(msg[1]), msg[2], float(msg[3]))
		"pop":
			if msg.size() >= 4:
				broadcast(["pop", String(msg[1]), msg[2], msg[3]], true, pid)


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
	if a.dead or target_slot < 0 or target_slot >= fighters.size() or phase in ["role", "morning", "vote", "end"]:
		return
	var t := fighters[target_slot]
	if t == a or t.dead:
		return
	if a.global_position.distance_to(t.global_position) > a.push_reach + 1.5:
		return
	var h := Vector3(impulse.x, 0.0, impulse.z).limit_length(Fighter.PUSH_FORCE + 1.0)
	_apply_push(t, Vector3(h.x, clampf(impulse.y, 0.0, 6.0), h.z), clampf(stun, 0.0, Fighter.STUN_MAX), a)


## 밀치기 (낮·밤 모두 밀리기만 — 하트는 다음 단계)
func deliver_push(attacker: Fighter, target: Fighter, impulse: Vector3, stun: float) -> bool:
	if phase in ["role", "morning", "vote", "end"]:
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
	var everyone := phase in ["morning", "vote", "role", "end", ""]
	var night := phase == "night"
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
	return phase in ["morning", "vote", "role", "end"] or can_see(human, f, 40.0)


## 서버: 경기 중 나감 — 캐릭터는 그 자리에 남음 (봇이 이어받지 않음, 규칙대로 판정)
func on_player_left(pid: int) -> void:
	if not _slot_of_peer.has(pid):
		return
	var f := fighters[_slot_of_peer[pid]]
	f.velocity = Vector3.ZERO
	broadcast(["left", f.slot])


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
			if old != phase and hud:
				hud.on_phase(phase, day)
		"role":
			my_role = String(msg[1])
			my_allies = msg[2] if msg.size() > 2 and msg[2] is Array else []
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
		"knock":
			if human and not human.dead:
				human.receive_push(msg[1], float(msg[2]), _fighter_at(int(msg[3])))
		"say":
			if chat_ui and chat_ui.has_method(&"receive"):
				chat_ui.receive(String(msg[2]), String(msg[3]), _fighter_at(int(msg[1])))
		"say_block":
			if hud:
				hud.toast(String(msg[1]))
		"pop":
			popup_text(msg[2], String(msg[1]), msg[3])
		"left":
			var lf := _fighter_at(int(msg[1]))
			if lf and hud:
				hud.toast("누군가 저택을 떠났어요")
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
