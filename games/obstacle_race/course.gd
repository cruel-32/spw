extends RefCounted
## 꽈당 레이스 코스 구간 12가지. 판마다 시드로 몇 개를 골라 이어 붙인다 (race_game.gd)
##
## 모든 구간의 공통 약속
##   - 구간 노드의 위치 = (0, 들어오는 바닥 높이, 구간 시작 z). 안쪽 좌표: x = 옆, y = 위(0 = 바닥 윗면), z = 0 → -length (앞으로)
##   - 움직이는 장애물은 서버 시계 t 만으로 자세가 정해진다 → 위치를 주고받지 않아도 모든 기기에서 같다 (update)
##     (예외: 가짜 문을 뚫는 것만 서버가 알림)
##   - affect(f, t, dt): 이 기기가 직접 움직이는 캐릭터(내 캐릭터·봇)에만 — 맞으면 밀려남, 바람·벨트·점프대
##   - bot_hint(f, t): 봇에게 주는 힌트 {x: 갈 옆 위치, wait: 멈춰 기다림, jump: 점프}
##   - 서버(화면 없음)는 충돌 모양만 만든다

const Toon := preload("res://scripts/world/toon.gd")

const KINDS := ["sweep", "pendulum", "doors", "blink", "balls", "movers", "conveyor", "pads", "wind", "discs", "crush", "cannon"]
const NAMES := {
	"sweep": "빙글빙글 막대", "pendulum": "흔들 망치 다리", "doors": "가짜 문 찾기", "blink": "깜빡 발판",
	"balls": "굴러오는 공 언덕", "movers": "움직이는 발판", "conveyor": "벨트 펀치", "pads": "점프대 섬",
	"wind": "바람 다리", "discs": "회전 원판", "crush": "닫히는 벽", "cannon": "대포 다리",
}

const C_FLOOR := Color(0.98, 0.78, 0.36)
const C_FLOOR2 := Color(0.5, 0.86, 0.52)
const C_EDGE := Color(0.95, 0.45, 0.6)
const C_HAZ := Color(0.95, 0.3, 0.35)
const C_HAZ2 := Color(0.62, 0.42, 0.95)
const C_METAL := Color(0.62, 0.66, 0.74)


static func make(kind: String) -> Section:
	match kind:
		"sweep": return Sweep.new()
		"pendulum": return Pendulum.new()
		"doors": return Doors.new()
		"blink": return Blink.new()
		"balls": return Balls.new()
		"movers": return Movers.new()
		"conveyor": return Conveyor.new()
		"pads": return Pads.new()
		"wind": return Wind.new()
		"discs": return Discs.new()
		"crush": return Crush.new()
		"cannon": return Cannon.new()
	return Sweep.new()


# ====================================================================== 공통
class Section extends Node3D:
	var game: Node
	var idx := 0
	var kind := ""
	var z0 := 0.0                  ## 구간 시작 z (출발 쪽)
	var length := 30.0
	var base_y := 0.0              ## 들어오는 바닥 높이 (월드)
	var rise := 0.0                ## 나가는 바닥이 들어오는 바닥보다 이만큼 높음
	var width := 12.0
	var rng := RandomNumberGenerator.new()
	var _cd := {}
	var _mats := {}

	func setup(g: Node, i: int, k: String, z: float, y: float, seed_v: int) -> void:
		game = g
		idx = i
		kind = k
		z0 = z
		base_y = y
		rng.seed = seed_v
		position = Vector3(0, y, z)

	func srv() -> bool:
		return game.is_server()

	func build() -> void:
		pass

	func update(_t: float) -> void:
		pass

	func affect(_f: Fighter, _t: float, _dt: float) -> void:
		pass

	func bot_hint(_f: Fighter, _t: float) -> Dictionary:
		return {}

	func z_end() -> float:
		return z0 - length

	func local(p: Vector3) -> Vector3:
		return p - global_position

	func inside(p: Vector3) -> bool:
		var l := local(p)
		return l.z <= 0.6 and l.z >= -length - 0.6

	func mat(c: Color) -> Material:
		var key := c.to_html()
		if not _mats.has(key):
			_mats[key] = Toon.make(c, {"rim_strength": 0.25})
		return _mats[key]

	## 고정 상자 (윗면 높이 top, 가운데 x·z, 크기)
	func box(center: Vector3, size: Vector3, c: Color, solid: bool = true, parent: Node3D = null) -> Node3D:
		var host: Node3D = parent if parent else self
		var n: Node3D
		if solid:
			var b := StaticBody3D.new()
			b.collision_layer = 1
			b.collision_mask = 0
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = size
			cs.shape = sh
			b.add_child(cs)
			n = b
		else:
			n = Node3D.new()
		host.add_child(n)
		n.position = center
		if not srv():
			var mi := MeshInstance3D.new()
			var m := BoxMesh.new()
			m.size = size
			mi.mesh = m
			mi.material_override = mat(c)
			n.add_child(mi)
		return n

	## 바닥판 (윗면 = y 0 기준 높이 top)
	func floor_box(x: float, z_from: float, z_to: float, w: float, top: float = 0.0, c: Color = C_FLOOR) -> Node3D:
		var ln := absf(z_from - z_to)
		return box(Vector3(x, top - 0.5, (z_from + z_to) * 0.5), Vector3(w, 1.0, ln), c)

	## 움직이는 몸 (위에 서면 같이 움직임, 캐릭터를 밀어냄)
	func mover(shape: Shape3D, mesh: Mesh, c: Color, parent: Node3D = null) -> AnimatableBody3D:
		var b := AnimatableBody3D.new()
		b.sync_to_physics = false     # 코드로 위치를 정하므로 (true 면 정한 위치가 무시됨)
		b.collision_layer = 1
		b.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = shape
		b.add_child(cs)
		(parent if parent else self).add_child(b)
		if not srv() and mesh:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = mat(c)
			b.add_child(mi)
		return b

	static func box_shape(s: Vector3) -> BoxShape3D:
		var sh := BoxShape3D.new()
		sh.size = s
		return sh

	## 둥근 판 충돌 모양 (원기둥 모양은 캐릭터가 빠지는 경우가 있어 볼록 다면체로)
	static func disc_shape(r: float, h: float) -> Shape3D:
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = h
		cm.radial_segments = 32
		return cm.create_convex_shape(true, false)

	static func box_mesh(s: Vector3) -> BoxMesh:
		var m := BoxMesh.new()
		m.size = s
		return m

	## 효과음: 안쪽 위치 lp 에서. 내 캐릭터에서 near m 안일 때만 (멀리 있는 장애물 소리로 시끄럽지 않게)
	func snd(name: String, lp: Vector3, db: float = 0.0, near: float = 28.0) -> void:
		if srv() or game.human == null:
			return
		var gp := global_position + lp
		if gp.distance_to(game.human.global_position) > near:
			return
		Sfx.play_at(name, gp, self, db)

	## 꺼짐 → 켜짐이 되는 순간 true (소리 낼 때)
	var _ev := {}
	func rising(key: Variant, on: bool) -> bool:
		var was: bool = bool(_ev.get(key, on))
		_ev[key] = on
		return on and not was

	## 장애물에 맞음 (같은 사람은 0.7초에 한 번)
	func hit(f: Fighter, imp: Vector3, stun: float = 0.5) -> void:
		var now := Time.get_ticks_msec() * 0.001
		if now < float(_cd.get(f.slot, 0.0)):
			return
		_cd[f.slot] = now + 0.7
		f.receive_push(imp, stun, null, "swat")

	## 봇: 바로 앞 바닥이 없으면 true
	func gap_ahead(f: Fighter, dist: float = 1.6) -> bool:
		var space := f.get_world_3d().direct_space_state
		var from := f.global_position + Vector3(0, 0.6, -dist)
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -2.5, 0), 1)
		return space.intersect_ray(q).is_empty()


# ====================================================================== 1. 빙글빙글 막대
## 둥근 판 위에서 긴 막대가 돈다 (낮아서 점프로 넘음). 판 위 기둥 몇 개
class Sweep extends Section:
	const R := 10.0
	const W_ := 1.55
	var bar: AnimatableBody3D
	var phase := 0.0
	var dir := 1.0

	func build() -> void:
		length = 2.0 * R + 4.0
		width = 2.0 * R
		phase = rng.randf() * TAU
		dir = 1.0 if rng.randf() < 0.5 else -1.0
		floor_box(0, 0, -2.2, 6)
		floor_box(0, -length + 2.2, -length, 6)
		var disc := StaticBody3D.new()
		disc.collision_layer = 1
		var cs := CollisionShape3D.new()
		cs.shape = disc_shape(R, 1.0)
		disc.add_child(cs)
		add_child(disc)
		disc.position = Vector3(0, -0.5, -2.0 - R)
		if not srv():
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = R
			cm.bottom_radius = R
			cm.height = 1.0
			mi.mesh = cm
			mi.material_override = mat(C_FLOOR2)
			disc.add_child(mi)
		var hub := box(Vector3(0, 1.0, -2.0 - R), Vector3(1.4, 2.0, 1.4), C_METAL)
		hub.name = "Hub"
		var bm := box_mesh(Vector3(2.0 * R - 0.4, 0.5, 0.5))
		bar = mover(box_shape(Vector3(2.0 * R - 0.4, 0.5, 0.5)), bm, C_HAZ)
		bar.position = Vector3(0, 0.45, -2.0 - R)

	func angle(t: float) -> float:
		return wrapf(phase + dir * W_ * t, 0.0, TAU)

	func update(t: float) -> void:
		# 움직이는 몸은 물리 프레임마다 위치까지 다시 정함
		bar.position = Vector3(0, 0.45, -2.0 - R)
		bar.rotation.y = angle(t)
		if game.human and not srv():
			if rising(&"pass", until(game.human, t) < 0.18):
				snd("race_whoosh", local(game.human.global_position) + Vector3(0, 0.5, 0))

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position) - Vector3(0, 0, -2.0 - R)
		var r := Vector2(l.x, l.z).length()
		if r > R or r < 0.8 or l.y > 0.75:
			return
		var a := angle(t)
		var d := Vector3(cos(a), 0, -sin(a))           # 막대 방향
		var perp := absf(d.x * l.z - d.z * l.x)
		if perp < 0.75:
			var tan_v := Vector3(l.z, 0, -l.x).normalized() * dir
			hit(f, tan_v * 13.0 + Vector3(0, 6.0, 0), 0.6)

	## 막대가 봇 자리까지 오는 데 걸리는 시간
	func until(f: Fighter, t: float) -> float:
		var l := local(f.global_position) - Vector3(0, 0, -2.0 - R)
		var r := Vector2(l.x, l.z).length()
		if r < 1.0 or r > R:
			return INF
		var phi := atan2(-l.z, l.x)
		var rel := wrapf((phi - angle(t)) * dir, 0.0, PI)
		return rel / W_

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var u := until(f, t)
		return {"x": 0.0, "jump": u < 0.28}


# ====================================================================== 2. 흔들 망치 다리
## 좁은 다리 위로 큰 망치가 좌우로 흔들린다. 맞으면 다리 밖으로
class Pendulum extends Section:
	const PIVOT := 10.0
	const ARM := 8.6
	var zs: Array = []
	var phases: Array = []
	var heads: Array = []
	var arms: Array = []
	var omega := 2.0

	func build() -> void:
		length = 30.0
		width = 4.6
		omega = rng.randf_range(1.8, 2.3)
		floor_box(0, 0, -length, width)
		for k in 4:
			var z := -5.0 - k * 6.5
			zs.append(z)
			phases.append(rng.randf() * TAU)
			# 위 들보 (보이기만)
			box(Vector3(0, PIVOT, z), Vector3(7.0, 0.5, 0.5), C_METAL, false)
			box(Vector3(-3.4, PIVOT * 0.5, z), Vector3(0.4, PIVOT, 0.4), C_METAL, false)
			box(Vector3(3.4, PIVOT * 0.5, z), Vector3(0.4, PIVOT, 0.4), C_METAL, false)
			var arm := Node3D.new()
			add_child(arm)
			arm.position = Vector3(0, PIVOT, z)
			if not srv():
				var rod := MeshInstance3D.new()
				rod.mesh = box_mesh(Vector3(0.25, ARM, 0.25))
				rod.material_override = mat(C_METAL)
				rod.position.y = -ARM * 0.5
				arm.add_child(rod)
			arms.append(arm)
			var head := mover(box_shape(Vector3(1.6, 1.6, 2.4)), box_mesh(Vector3(1.6, 1.6, 2.4)), C_HAZ2)
			heads.append(head)

	func ang(k: int, t: float) -> float:
		return 1.05 * sin(omega * t + float(phases[k]))

	func head_pos(k: int, t: float) -> Vector3:
		var a := ang(k, t)
		return Vector3(sin(a) * ARM, PIVOT - cos(a) * ARM, float(zs[k]))

	func update(t: float) -> void:
		for k in heads.size():
			(arms[k] as Node3D).rotation.z = ang(k, t)
			(heads[k] as Node3D).position = head_pos(k, t)
			(heads[k] as Node3D).rotation.z = ang(k, t)
			if rising(k, ang(k, t) > 0.0) or rising(k + 100, ang(k, t) < 0.0):
				snd("race_whoosh", head_pos(k, t), 0.0, 18.0)       # 맨 아래를 지날 때 휙

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position) + Vector3(0, 1.0, 0)
		for k in heads.size():
			var hp := head_pos(k, t)
			var d := l - hp
			if absf(d.x) < 1.3 and absf(d.y) < 1.8 and absf(d.z) < 1.6:
				var vx := cos(omega * t + float(phases[k]))       # 흔들리는 방향
				var sx := signf(vx) if absf(vx) > 0.1 else signf(d.x)
				hit(f, Vector3(sx * 15.0, 6.0, 0), 0.7)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in heads.size():
			var dz := l.z - float(zs[k])
			if dz > 0.3 and dz < 3.2:
				var near := false
				for s in 4:                      # 앞으로 0.8초 안에 망치가 다리 위에 오나
					if absf(head_pos(k, t + s * 0.2).x) < 2.6:
						near = true
				return {"x": 0.0, "wait": near}
		return {"x": 0.0}


# ====================================================================== 3. 가짜 문 찾기
## 문 다섯 개짜리 벽 세 줄. 줄마다 진짜 문 2개는 부딪히면 뚫리고, 나머지는 막혀 있다
class Doors extends Section:
	const WALLS := 3
	const N := 5
	const DW := 3.2
	var wall_z: Array = []
	var real := {}                 ## 문 번호 -> true (진짜)
	var broken := {}
	var doors := {}                ## 문 번호 -> StaticBody3D

	func build() -> void:
		length = 28.0
		width = N * DW
		floor_box(0, 0, -length, width + 0.6)
		for w in WALLS:
			var z := -6.0 - w * 8.0
			wall_z.append(z)
			var picks := range(N)
			for i in range(N - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp = picks[i]
				picks[i] = picks[j]
				picks[j] = tmp
			real[w * N + int(picks[0])] = true
			real[w * N + int(picks[1])] = true
			box(Vector3(0, 3.9, z), Vector3(width + 0.6, 1.0, 0.6), C_METAL, false)
			for i in N:
				var x := -width * 0.5 + (i + 0.5) * DW
				var d := box(Vector3(x, 1.6, z), Vector3(DW - 0.2, 3.2, 0.5), C_FLOOR2 if (i + w) % 2 == 0 else C_EDGE)
				doors[w * N + i] = d
				box(Vector3(-width * 0.5 + i * DW, 1.9, z), Vector3(0.2, 3.8, 0.7), C_METAL, false)
			box(Vector3(width * 0.5, 1.9, z), Vector3(0.2, 3.8, 0.7), C_METAL, false)

	func door_x(i: int) -> float:
		return -width * 0.5 + (i % N + 0.5) * DW

	func is_real(id: int) -> bool:
		return real.has(id)

	## 문 뚫기 (모든 기기) — 날아가며 사라짐
	func break_door(id: int) -> void:
		if broken.has(id) or not doors.has(id):
			return
		broken[id] = true
		var d: Node3D = doors[id]
		for c in d.get_children():
			if c is CollisionShape3D:
				(c as CollisionShape3D).set_deferred("disabled", true)
		if srv():
			return
		Sfx.play_at("crate_break", d.global_position, self, 4.0)
		Sfx.play_at("race_punch", d.global_position, self, -2.0)
		var tw := d.create_tween()
		tw.set_parallel(true)
		tw.tween_property(d, "position", d.position + Vector3(0, -0.6, -2.5), 0.45)
		tw.tween_property(d, "rotation:x", -1.4, 0.45)
		tw.chain().tween_property(d, "scale", Vector3.ONE * 0.01, 0.2)

	func affect(f: Fighter, _t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for w in WALLS:
			var dz := l.z - float(wall_z[w])
			if dz < 0.0 or dz > 1.05 or l.y > 3.0:
				continue
			var i := clampi(int(floor((l.x + width * 0.5) / DW)), 0, N - 1)
			var id := w * N + i
			if real.has(id) and not broken.has(id):
				game.on_door(idx, id)

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var l := local(f.global_position)
		var w := -1
		for k in WALLS:
			if l.z > float(wall_z[k]) - 0.5:
				w = k
				break
		if w < 0:
			return {"x": 0.0}
		var brain = f.get_meta(&"brain", null)
		var key := "door_%d_%d" % [idx, w]
		var pick := int(brain.memo.get(key, -1)) if brain else -1
		var reroll: bool = brain != null and bool(brain.stuck)
		if pick < 0 or reroll:
			# 뚫린 문이 있으면 그리로, 없으면 아무 문이나 (막혀 있던 문은 다시 안 고름)
			var open: Array = []
			for i in N:
				if broken.has(w * N + i):
					open.append(i)
			if not open.is_empty() and randf() < 0.85:
				pick = int(open[randi() % open.size()])
			else:
				var tried: Dictionary = brain.memo.get(key + "_tried", {}) if brain else {}
				var cand: Array = []
				for i in N:
					if not tried.has(i):
						cand.append(i)
				if cand.is_empty():
					cand = range(N)
				pick = int(cand[randi() % cand.size()])
			if brain:
				var tried2: Dictionary = brain.memo.get(key + "_tried", {})
				if reroll and int(brain.memo.get(key, -1)) >= 0:
					tried2[int(brain.memo.get(key, -1))] = true
				brain.memo[key + "_tried"] = tried2
				brain.memo[key] = pick
				brain.stuck = false
		return {"x": door_x(pick)}


# ====================================================================== 4. 깜빡 발판
## 구멍 위 4×6 발판이 일정하게 사라졌다 나타난다 (사라지기 전에 깜빡). 같은 줄엔 늘 2개 이상 남아 있음
class Blink extends Section:
	const COLS := 4
	const ROWS := 6
	const TS := 3.2
	const SP := 3.6
	const ON := 0.62
	var tiles: Array = []          ## [몸, 주기, 위상, 메쉬]
	var period := 4.0

	func build() -> void:
		length = 2.0 + ROWS * SP + 2.0
		width = COLS * SP
		floor_box(0, 0, -2.0, width)
		floor_box(0, -length + 2.0, -length, width)
		period = rng.randf_range(3.6, 4.6)
		for r in ROWS:
			for c in COLS:
				var x := -width * 0.5 + (c + 0.5) * SP
				var z := -2.0 - (r + 0.5) * SP
				var b := box(Vector3(x, -0.4, z), Vector3(TS, 0.8, TS), C_FLOOR2 if (r + c) % 2 == 0 else C_FLOOR)
				var ph := float(c) / COLS + r * 0.37 + rng.randf_range(-0.05, 0.05)
				tiles.append([b, period, ph, b.get_child(b.get_child_count() - 1) if not srv() else null])

	func solid_u(k: int, t: float) -> float:
		var e: Array = tiles[k]
		return fposmod(t / float(e[1]) + float(e[2]), 1.0)

	func update(t: float) -> void:
		for k in tiles.size():
			var e: Array = tiles[k]
			var u := solid_u(k, t)
			var on := u < ON
			var b: Node3D = e[0]
			var cs := b.get_child(0) as CollisionShape3D
			if cs.disabled == on:
				cs.disabled = not on
			if e[3]:
				var mi := e[3] as MeshInstance3D
				mi.visible = on
				var warn := on and u > ON - 0.22
				mi.transparency = 0.5 if warn and fmod(t * 8.0, 1.0) < 0.5 else 0.0
				if rising(k, warn):
					snd("race_tick", b.position, 0.0, 9.0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var r := clampi(int(floor((-l.z - 2.0) / SP)) + 1, 0, ROWS - 1)
		var best := 0
		var best_v := -1.0
		for c in COLS:
			var k := r * COLS + c
			var u := solid_u(k, t)
			var left := (ON - u) * period if u < ON else -1.0
			var v := left - absf(c - (l.x + width * 0.5) / SP + 0.5) * 0.3
			if v > best_v:
				best_v = v
				best = c
		return {"x": -width * 0.5 + (best + 0.5) * SP, "wait": best_v < 0.5}


# ====================================================================== 5. 굴러오는 공 언덕
## 오르막 위에서 큰 공이 줄줄이 굴러 내려온다. 맞으면 아래로 밀려남
class Balls extends Section:
	const SLOPE := 26.0
	const R_ := 1.3
	const SPEED := 8.0
	var interval := 0.8
	var balls: Array = []          ## 보이는 공 메쉬 묶음
	var lanes := 5

	func build() -> void:
		length = SLOPE + 5.0
		rise = 5.0
		width = 11.0
		interval = rng.randf_range(0.7, 0.95)
		var ang := atan2(rise, SLOPE)
		var hyp := sqrt(SLOPE * SLOPE + rise * rise)
		var s := box(Vector3(0, rise * 0.5 - 0.5 / cos(ang), -SLOPE * 0.5), Vector3(width, 1.0, hyp), C_FLOOR)
		s.rotation.x = ang
		floor_box(0, -SLOPE, -length, width, rise)
		box(Vector3(0, rise + 2.0, -length + 1.0), Vector3(width, 4.0, 0.6), C_METAL, false)
		if srv():
			return
		var sm := SphereMesh.new()
		sm.radius = R_
		sm.height = R_ * 2.0
		for i in 8:
			var mi := MeshInstance3D.new()
			mi.mesh = sm
			mi.material_override = mat(C_HAZ if i % 2 == 0 else C_HAZ2)
			mi.visible = false
			add_child(mi)
			balls.append(mi)

	func slope_y(z: float) -> float:
		return clampf(-z / SLOPE, 0.0, 1.0) * rise

	func lane_x(k: int) -> float:
		var h := (k * 2654435761 + idx * 97) % 1000003
		return -4.0 + float(h % lanes) * 2.0

	## 지금 굴러오는 공들 [번호, 위치]
	func active(t: float) -> Array:
		var out: Array = []
		var life := (SLOPE + 1.0) / SPEED
		var k1 := int(floor(t / interval))
		var k0 := int(floor((t - life) / interval))
		for k in range(maxi(k0, 0), k1 + 1):
			var s := (t - k * interval) * SPEED
			var z := -SLOPE + s
			if z > 0.5:
				continue
			out.append([k, Vector3(lane_x(k), slope_y(z) + R_, z)])
		return out

	func update(t: float) -> void:
		if balls.is_empty():
			return
		var k1 := int(floor(t / interval))
		if int(_ev.get(&"k", k1)) != k1:
			snd("race_roll", Vector3(lane_x(k1), rise + R_, -SLOPE), 0.0, 32.0)
		_ev[&"k"] = k1
		var list := active(t)
		for i in balls.size():
			var mi: MeshInstance3D = balls[i]
			mi.visible = i < list.size()
			if mi.visible:
				mi.position = list[i][1]
				mi.rotation.x = list[i][1].z / R_

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position) + Vector3(0, 1.0, 0)
		for e in active(t):
			if l.distance_to(e[1]) < R_ + 0.7:
				hit(f, Vector3(0, 6.0, 12.0), 0.6)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var best := 0.0
		var best_d := -1.0
		for c in lanes:
			var x := -4.0 + c * 2.0
			var near := INF
			for e in active(t):
				var p: Vector3 = e[1]
				if absf(p.x - x) < 1.6 and p.z < l.z + 0.5:
					near = minf(near, l.z - p.z)
			var v := near - absf(x - l.x) * 0.6
			if v > best_d:
				best_d = v
				best = x
		return {"x": best}


# ====================================================================== 6. 움직이는 발판
## 구멍 위에 좌우·위아래로 움직이는 발판 다섯 개. 위에 서면 같이 움직임
class Movers extends Section:
	var plats: Array = []          ## [몸, 기준 위치, 종류(0 옆·1 위아래), 위상, 진폭]
	var omega := 1.2

	func build() -> void:
		length = 32.0
		width = 10.0
		omega = rng.randf_range(0.85, 1.15)
		floor_box(0, 0, -2.5, 8)
		floor_box(0, -length + 2.5, -length, 8)
		for k in 5:
			var z := -5.2 - k * 5.3
			var kind := 1 if k == 2 else 0
			var amp := rng.randf_range(1.8, 2.8) if kind == 0 else 1.0
			var b := mover(box_shape(Vector3(4.4, 0.6, 4.4)), box_mesh(Vector3(4.4, 0.6, 4.4)), C_FLOOR2 if k % 2 == 0 else C_EDGE)
			plats.append([b, Vector3(0, -0.3, z), kind, rng.randf() * TAU, amp])

	func plat_pos(k: int, t: float) -> Vector3:
		var e: Array = plats[k]
		var p: Vector3 = e[1]
		var s := sin(omega * t + float(e[3])) * float(e[4])
		return p + (Vector3(s, 0, 0) if int(e[2]) == 0 else Vector3(0, s, 0))

	func update(t: float) -> void:
		for k in plats.size():
			(plats[k][0] as Node3D).position = plat_pos(k, t)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		# 다음 발판 (지금 서 있는 곳보다 앞)
		for k in plats.size():
			var p := plat_pos(k, t)
			if p.z < l.z - 1.4:
				var fut := plat_pos(k, t + 0.45)
				var ready: bool = absf(fut.x - l.x) < 1.4 and absf(p.x - l.x) < 1.9 and fut.y < 0.8
				var edge: bool = l.z - p.z < 4.2
				return {"x": l.x if not ready else fut.x, "wait": edge and not ready, "jump": edge and ready and f.is_on_floor()}
		return {"x": 0.0}


# ====================================================================== 7. 벨트 펀치
## 뒤로 흐르는 벨트 위에서 양옆 펀치가 튀어나와 밀쳐 낸다 (난간 없음)
class Conveyor extends Section:
	const BELT := 3.0
	var punches: Array = []        ## [몸, z, 쪽(-1 왼·1 오른), 위상]
	var period := 2.6
	var stripes: Array = []

	func build() -> void:
		length = 30.0
		width = 9.0
		period = rng.randf_range(2.3, 2.9)
		floor_box(0, 0, -length, width, 0.0, Color(0.32, 0.34, 0.4))
		for k in 4:
			var side := -1.0 if k % 2 == 0 else 1.0
			var z := -5.0 - k * 6.3
			box(Vector3(side * (width * 0.5 + 2.4), 0.6, z), Vector3(1.2, 2.2, 2.6), C_METAL)
			var b := mover(box_shape(Vector3(4.0, 1.6, 2.2)), box_mesh(Vector3(4.0, 1.6, 2.2)), C_HAZ)
			punches.append([b, z, side, rng.randf()])
		if srv():
			return
		for i in 10:
			var s := box(Vector3(0, 0.02, -i * 3.0), Vector3(width - 0.4, 0.04, 0.5), Color(0.98, 0.85, 0.3), false)
			stripes.append(s)

	## 펀치가 나온 정도 (0 = 들어감, 1 = 다 나옴), 나오는 중인가
	func ext(k: int, t: float) -> Array:
		var u := fposmod(t / period + float(punches[k][3]), 1.0)
		if u < 0.12:
			return [u / 0.12, true]
		if u < 0.4:
			return [1.0, false]
		if u < 0.65:
			return [1.0 - (u - 0.4) / 0.25, false]
		return [0.0, false]

	func update(t: float) -> void:
		for k in punches.size():
			var e: Array = punches[k]
			var side := float(e[2])
			var x := side * (width * 0.5 + 2.0 - float(ext(k, t)[0]) * 4.6)
			(e[0] as Node3D).position = Vector3(x, 0.8, float(e[1]))
			if rising(k, bool(ext(k, t)[1])):
				snd("race_punch", Vector3(x, 0.8, float(e[1])), 2.0, 22.0)
		for i in stripes.size():
			(stripes[i] as Node3D).position.z = -fposmod(i * 3.0 - t * BELT, length)

	func affect(f: Fighter, t: float, dt: float) -> void:
		var l := local(f.global_position)
		if f.is_on_floor() and absf(l.x) < width * 0.5 and l.y < 0.5:
			f.global_position.z += BELT * dt           # 벨트가 뒤로 민다
		for k in punches.size():
			var e: Array = punches[k]
			var ex: Array = ext(k, t)
			if not bool(ex[1]):
				continue
			var side := float(e[2])
			var face := side * (width * 0.5 + 2.0 - float(ex[0]) * 4.6) - side * 2.0
			if absf(l.z - float(e[1])) < 1.6 and l.y < 1.8 and (l.x - face) * side > -0.6:
				hit(f, Vector3(-side * 15.0, 5.0, 0), 0.5)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in punches.size():
			var e: Array = punches[k]
			var dz := l.z - float(e[1])
			if dz > -1.0 and dz < 4.0:
				var u := fposmod(t / period + float(e[3]), 1.0)
				var soon := u > 0.7 or u < 0.4
				return {"x": -float(e[2]) * 2.6 if soon else 0.0}
		return {"x": 0.0}


# ====================================================================== 8. 점프대 섬
## 섬과 섬 사이가 멀어서 점프대를 밟아야 건넌다 (밟으면 높이 튀어 앞으로)
class Pads extends Section:
	var pads: Array = []           ## 점프대 안쪽 위치

	func build() -> void:
		length = 37.0
		rise = 3.0
		width = 8.0
		var isl := [[0.0, -4.0, 0.0], [-11.0, -17.0, 1.5], [-24.0, -30.0, 3.0], [-33.0, -37.0, 3.0]]
		for k in isl.size():
			var e: Array = isl[k]
			floor_box(0, float(e[0]), float(e[1]), 8.0 if k < 3 else 10.0, float(e[2]), C_FLOOR2 if k % 2 == 0 else C_FLOOR)
			if k < 3:
				var p := Vector3(0, float(e[2]), float(e[1]) + 1.5)
				pads.append(p)
				if not srv():
					var mi := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 1.5
					cm.bottom_radius = 1.6
					cm.height = 0.2
					mi.mesh = cm
					mi.material_override = mat(Color(1.0, 0.85, 0.2))
					add_child(mi)
					mi.position = p + Vector3(0, 0.1, 0)
					var ar := MeshInstance3D.new()
					var pm := PrismMesh.new()
					pm.size = Vector3(1.4, 1.0, 0.1)
					ar.mesh = pm
					ar.material_override = mat(C_EDGE)
					ar.rotation.x = -PI * 0.5
					add_child(ar)
					ar.position = p + Vector3(0, 0.25, -0.2)

	func affect(f: Fighter, _t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for p: Vector3 in pads:
			if Vector2(l.x - p.x, l.z - p.z).length() < 1.6 and absf(l.y - p.y) < 0.4 and f.velocity.y < 3.0:
				# 높이 4.5m, 앞으로 약 9m (넉백은 초당 4.5 비율로 줄어듦 → 처음 넉백 ≈ 거리 × 4.5)
				f.velocity.y = sqrt(2.0 * f.gravity * 4.5)
				f.knock = Vector3(0, 0, -42.0)
				f.control_vel = Vector3.ZERO
				if not srv():
					Sfx.play_at("race_boing", f.global_position, f, 2.0)

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		return {"x": 0.0}


# ====================================================================== 9. 바람 다리
## 좁은 다리 양옆 선풍기가 번갈아 바람을 불어 밀어낸다
class Wind extends Section:
	var fans: Array = []           ## [z, 쪽, 위상, 날개 노드]
	var period := 3.0
	var streaks: Array = []

	func build() -> void:
		length = 30.0
		width = 3.4
		period = rng.randf_range(2.6, 3.4)
		floor_box(0, 0, -length, width)
		for k in 4:
			var side := -1.0 if k % 2 == 0 else 1.0
			var z := -5.0 - k * 6.8
			box(Vector3(side * 6.0, 0.0, z), Vector3(0.6, 4.0, 0.6), C_METAL, false)
			var blade: Node3D = null
			if not srv():
				blade = Node3D.new()
				add_child(blade)
				blade.position = Vector3(side * 5.6, 2.0, z)
				for b in 3:
					var mi := MeshInstance3D.new()
					mi.mesh = box_mesh(Vector3(0.15, 2.6, 0.5))
					mi.material_override = mat(C_FLOOR2)
					mi.rotation.x = b * TAU / 3.0
					blade.add_child(mi)
				for s in 4:
					var st := box(Vector3(0, 1.0 + s * 0.4, z + (s - 1.5) * 0.9), Vector3(1.6, 0.06, 0.06), Color(1, 1, 1, 1), false)
					streaks.append([st, k, side, s])
			fans.append([z, side, rng.randf(), blade])

	func on(k: int, t: float) -> bool:
		return fposmod(t / period + float(fans[k][2]), 1.0) < 0.55

	func update(t: float) -> void:
		for k in fans.size():
			var bl = fans[k][3]
			if bl:
				(bl as Node3D).rotation.x += (0.5 if on(k, t) else 0.05)
			if rising(k, on(k, t)):
				snd("wind", Vector3(float(fans[k][1]) * 5.6, 2.0, float(fans[k][0])), 4.0, 20.0)
		for e in streaks:
			var st: Node3D = e[0]
			var k := int(e[1])
			st.visible = on(k, t)
			var side := float(e[2])
			st.position.x = side * (4.5 - fposmod(t * 9.0 + float(e[3]) * 2.3, 9.0))

	func affect(f: Fighter, t: float, dt: float) -> void:
		var l := local(f.global_position)
		for k in fans.size():
			if absf(l.z - float(fans[k][0])) < 3.2 and on(k, t) and l.y < 4.0:
				f.knock.x += -float(fans[k][1]) * 22.0 * dt

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in fans.size():
			if absf(l.z - float(fans[k][0])) < 3.6 and on(k, t):
				return {"x": float(fans[k][1]) * 0.9}
		return {"x": 0.0}


# ====================================================================== 10. 회전 원판
## 서로 반대로 도는 둥근 판 세 개를 건넌다. 판 위 기둥이 같이 돌며 길을 막음
class Discs extends Section:
	const R := 5.0
	const STEP := 10.4
	var discs: Array = []          ## [몸, 방향]
	var omega := 0.8

	func build() -> void:
		width = 2.0 * R
		length = 0.5 + 2.0 * STEP + 2.0 * R + 1.5
		omega = rng.randf_range(0.65, 0.95)
		floor_box(0, -length + 1.6, -length, 6)
		for k in 3:
			var cy := disc_shape(R, 0.8)
			var cm: CylinderMesh = null
			if not srv():
				cm = CylinderMesh.new()
				cm.top_radius = R
				cm.bottom_radius = R
				cm.height = 0.8
			var b := mover(cy, cm, C_FLOOR2 if k % 2 == 0 else C_FLOOR)
			b.position = Vector3(0, -0.4, -0.5 - R - k * STEP)
			for p in 2:
				var a := p * PI + k
				var post := CollisionShape3D.new()
				post.shape = box_shape(Vector3(0.8, 2.0, 0.8))
				post.position = Vector3(cos(a) * 3.0, 1.4, sin(a) * 3.0)
				b.add_child(post)
				if not srv():
					var mi := MeshInstance3D.new()
					mi.mesh = box_mesh(Vector3(0.8, 2.0, 0.8))
					mi.material_override = mat(C_HAZ)
					mi.position = post.position
					b.add_child(mi)
			discs.append([b, 1.0 if k % 2 == 0 else -1.0])

	func update(t: float) -> void:
		for k in discs.size():
			var b: Node3D = discs[k][0]
			b.position = Vector3(0, -0.4, -0.5 - R - k * STEP)
			b.rotation.y = float(discs[k][1]) * omega * t

	func bot_hint(_f: Fighter, _t: float) -> Dictionary:
		return {"x": 0.0}


# ====================================================================== 11. 닫히는 벽
## 양옆 벽이 가운데로 쾅 닫혔다 열린다. 닫힐 때 사이에 있으면 뒤로 튕겨 남
class Crush extends Section:
	var pairs: Array = []          ## [z, 위상, 왼쪽 몸, 오른쪽 몸]
	var period := 3.2

	func build() -> void:
		length = 30.0
		width = 10.0
		period = rng.randf_range(2.8, 3.6)
		floor_box(0, 0, -length, width + 0.4)
		for k in 4:
			var z := -5.5 - k * 6.4
			var ws := []
			for s in 2:
				var b := mover(box_shape(Vector3(5.0, 3.0, 1.6)), box_mesh(Vector3(5.0, 3.0, 1.6)), C_HAZ2 if s == 0 else C_HAZ)
				ws.append(b)
			pairs.append([z, rng.randf(), ws[0], ws[1]])

	## 벽 사이 반폭 (0 = 닫힘, 5 = 다 열림), 닫히는 중인가
	func gap(k: int, t: float) -> Array:
		var u := fposmod(t / period + float(pairs[k][1]), 1.0)
		if u < 0.5:
			return [5.0, false]
		if u < 0.6:
			return [5.0 * (1.0 - (u - 0.5) / 0.1), true]
		if u < 0.8:
			return [0.0, false]
		return [5.0 * (u - 0.8) / 0.2, false]

	func update(t: float) -> void:
		for k in pairs.size():
			var g := float(gap(k, t)[0])
			var z := float(pairs[k][0])
			(pairs[k][2] as Node3D).position = Vector3(-g - 2.5, 1.5, z)
			(pairs[k][3] as Node3D).position = Vector3(g + 2.5, 1.5, z)
			if rising(k, g <= 0.01):
				snd("race_slam", Vector3(0, 1.5, z), 0.0, 22.0)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in pairs.size():
			var gp: Array = gap(k, t)
			if bool(gp[1]) and absf(l.z - float(pairs[k][0])) < 1.3 and absf(l.x) > float(gp[0]) - 0.7 and l.y < 3.0:
				hit(f, Vector3(-signf(l.x) * 4.0, 5.0, 11.0), 0.6)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in pairs.size():
			var dz := l.z - float(pairs[k][0])
			if dz > 0.8 and dz < 3.5:
				var u := fposmod(t / period + float(pairs[k][1]), 1.0)
				return {"x": 0.0, "wait": u > 0.3 and u < 0.85}
		return {"x": 0.0}


# ====================================================================== 12. 대포 다리
## 왼쪽 대포가 다리를 가로질러 공을 쏜다. 맞으면 오른쪽으로 날아가 떨어짐
class Cannon extends Section:
	const SPEED := 12.0
	const R_ := 0.8
	var guns: Array = []           ## [z, 위상]
	var period := 2.2
	var shots: Array = []

	func build() -> void:
		length = 30.0
		width = 7.0
		period = rng.randf_range(1.9, 2.5)
		floor_box(0, 0, -length, width)
		for k in 4:
			var z := -5.0 - k * 6.5
			guns.append([z, rng.randf()])
			box(Vector3(-width * 0.5 - 2.4, 0.6, z), Vector3(1.6, 1.4, 1.6), C_METAL)
			if not srv():
				var barrel := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.6
				cm.bottom_radius = 0.75
				cm.height = 2.0
				barrel.mesh = cm
				barrel.material_override = mat(Color(0.2, 0.2, 0.26))
				barrel.rotation.z = -PI * 0.5
				add_child(barrel)
				barrel.position = Vector3(-width * 0.5 - 1.6, 1.4, z)
				var sm := SphereMesh.new()
				sm.radius = R_
				sm.height = R_ * 2.0
				var ball := MeshInstance3D.new()
				ball.mesh = sm
				ball.material_override = mat(Color(0.15, 0.15, 0.2))
				ball.visible = false
				add_child(ball)
				shots.append(ball)

	## 공 위치 (없으면 null)
	func shot_pos(k: int, t: float):
		var u := fposmod(t / period + float(guns[k][1]), 1.0) * period
		var x := -width * 0.5 - 1.0 + u * SPEED
		if x > width * 0.5 + 6.0:
			return null
		return Vector3(x, 1.2, float(guns[k][0]))

	func update(t: float) -> void:
		for k in shots.size():
			var p = shot_pos(k, t)
			var mi: MeshInstance3D = shots[k]
			mi.visible = p != null
			if p != null:
				mi.position = p
			var u := fposmod(t / period + float(guns[k][1]), 1.0)
			if rising(k, u < 0.15):
				snd("race_cannon", Vector3(-width * 0.5 - 1.6, 1.4, float(guns[k][0])), 0.0, 26.0)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position) + Vector3(0, 1.0, 0)
		for k in guns.size():
			var p = shot_pos(k, t)
			if p != null and l.distance_to(p) < R_ + 0.7:
				hit(f, Vector3(15.0, 5.0, 0), 0.6)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in guns.size():
			var dz := l.z - float(guns[k][0])
			if dz > 0.6 and dz < 3.0:
				var danger := false
				for s in 5:
					var p = shot_pos(k, t + s * 0.18)
					if p != null and absf((p as Vector3).x - l.x) < 2.2:
						danger = true
				return {"x": 0.0, "wait": danger}
		return {"x": 0.0}
