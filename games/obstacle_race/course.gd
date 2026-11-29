extends RefCounted
## 꽈당 레이스 코스 구간 16가지. 판마다 시드로 몇 개를 골라 이어 붙인다 (race_game.gd)
##
## 모든 구간의 공통 약속
##   - 구간 노드의 위치 = (0, 들어오는 바닥 높이, 구간 시작 z). 안쪽 좌표: x = 옆, y = 위(0 = 바닥 윗면), z = 0 → -length (앞으로)
##   - 움직이는 장애물은 서버 시계 t 만으로 자세가 정해진다 → 위치를 주고받지 않아도 모든 기기에서 같다 (update)
##     (예외: 가짜 문을 뚫는 것만 서버가 알림)
##   - affect(f, t, dt): 이 기기가 직접 움직이는 캐릭터(내 캐릭터·봇)에만 — 맞으면 밀려남, 바람·벨트·점프대
##   - bot_hint(f, t): 봇에게 주는 힌트 {x: 갈 옆 위치, wait: 멈춰 기다림, jump: 점프}
##   - 서버(화면 없음)는 충돌 모양만 만든다

const Toon := preload("res://scripts/world/toon.gd")

const KINDS := ["sweep", "pendulum", "doors", "blink", "balls", "movers", "conveyor", "pads", "wind", "discs", "cannon",
	"windmill", "hop", "logs", "rope", "pistons"]
const NAMES := {
	"sweep": "빙글빙글 막대", "pendulum": "흔들 망치 다리", "doors": "가짜 문 찾기", "blink": "깜빡 발판",
	"balls": "굴러오는 공 언덕", "movers": "움직이는 발판", "conveyor": "벨트 펀치", "pads": "점프대 섬",
	"wind": "바람 다리", "discs": "회전 원판", "cannon": "대포 다리",
	"windmill": "누운 풍차", "hop": "징검다리 기둥", "logs": "통나무 굴리기", "rope": "줄넘기", "pistons": "솟구치는 바닥",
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
		"cannon": return Cannon.new()
		"windmill": return Windmill.new()
		"hop": return Hop.new()
		"logs": return Logs.new()
		"rope": return Rope.new()
		"pistons": return Pistons.new()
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

	## 몸 없이 보이기만 하는 상자 (빠르게 움직이는 장애물 — 맞는 것은 affect 에서. 몸으로 부딪히면 하늘로 튕겨 나가는 일이 생김)
	func ghost(size: Vector3, c: Color) -> Node3D:
		var n := Node3D.new()
		add_child(n)
		if not srv():
			var mi := MeshInstance3D.new()
			mi.mesh = box_mesh(size)
			mi.material_override = mat(c)
			n.add_child(mi)
		return n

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

	## 봇: 안쪽 좌표 방향 dir 로 dist 앞, 높이 위아래 range 안에 디딜 곳이 있나
	func solid_at(f: Fighter, dir: Vector3, dist: float, up: float = 2.5, down: float = 2.5) -> bool:
		var space := f.get_world_3d().direct_space_state
		var d := Vector3(dir.x, 0, dir.z).normalized()
		var from := f.global_position + d * dist + Vector3(0, up, 0)
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -up - down, 0), 1)
		return not space.intersect_ray(q).is_empty()


# ====================================================================== 1. 빙글빙글 막대

# ====================================================================== 빙글빙글 막대
## 반지름 15m 둥근 판. 낮은 막대 둘(발목 — 점프로 넘기)과 높은 막대 둘(머리 위 2.6m — 서 있으면 지나가고 점프하면 맞음)이
## 서로 다른 방향·빠르기로 돈다. 긴 막대는 판 끝까지, 짧은 막대는 안쪽 반만 (폴가이즈 "점프 쇼다운" 참고)
class Sweep extends Section:
	const R := 15.0
	const LOW_Y := 0.45
	const HIGH_Y := 2.65
	var bars: Array = []           ## [몸, 높이, 빠르기, 방향, 위상, 반지름]

	func build() -> void:
		length = 2.0 * R + 4.0
		width = 2.0 * R
		var d0 := 1.0 if rng.randf() < 0.5 else -1.0
		floor_box(0, 0, -2.2, 8)
		floor_box(0, -length + 2.2, -length, 8)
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
		box(Vector3(0, 1.8, -2.0 - R), Vector3(1.6, 3.6, 1.6), C_METAL)
		_bar(R - 0.2, LOW_Y, 0.5, rng.randf_range(1.5, 1.9), d0, C_HAZ)
		_bar(8.0, LOW_Y + 0.12, 0.5, rng.randf_range(2.3, 2.8), -d0, C_EDGE)
		_bar(R - 0.2, HIGH_Y, 0.6, rng.randf_range(1.0, 1.3), -d0, C_HAZ2)
		_bar(9.0, HIGH_Y, 0.6, rng.randf_range(1.7, 2.1), d0, C_HAZ2)

	func _bar(r: float, y: float, th: float, sp: float, dir: float, c: Color) -> void:
		var b := ghost(Vector3(2.0 * r, th, th), c)
		bars.append([b, y, sp, dir, rng.randf() * TAU, r])

	func angle(i: int, t: float) -> float:
		var e: Array = bars[i]
		return wrapf(float(e[4]) + float(e[3]) * float(e[2]) * t, 0.0, TAU)

	func update(t: float) -> void:
		for i in bars.size():
			var b: Node3D = bars[i][0]
			b.position = Vector3(0, float(bars[i][1]), -2.0 - R)      # 움직이는 몸은 물리 프레임마다 위치까지 다시 정함
			b.rotation.y = angle(i, t)
		if game.human and not srv():
			for i in bars.size():
				if rising(i, until(i, game.human, t) < 0.18):
					snd("race_whoosh", local(game.human.global_position) + Vector3(0, float(bars[i][1]), 0))

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position) - Vector3(0, 0, -2.0 - R)
		var r := Vector2(l.x, l.z).length()
		if r < 0.9:
			return
		for i in bars.size():
			if r > float(bars[i][5]):
				continue
			var y := float(bars[i][1])
			# 낮은 막대: 발이 막대 위로 넘어가 있으면 안 맞음 / 높은 막대: 서 있으면 머리 위로 지나감, 떠 있으면 맞음
			if y < 1.0 and l.y > y + 0.32:
				continue
			if y > 1.0 and l.y < 0.2:
				continue
			var a := angle(i, t)
			var d := Vector3(cos(a), 0, -sin(a))
			if absf(d.x * l.z - d.z * l.x) < 0.85:
				var tan_v := Vector3(l.z, 0, -l.x).normalized() * float(bars[i][3])
				hit(f, tan_v * 18.0 + Vector3(0, 7.0, 0), 0.9)

	## 막대 i 가 봇 자리까지 오는 데 걸리는 시간
	func until(i: int, f: Fighter, t: float) -> float:
		var l := local(f.global_position) - Vector3(0, 0, -2.0 - R)
		var r := Vector2(l.x, l.z).length()
		if r < 1.0 or r > float(bars[i][5]):
			return INF
		var phi := atan2(-l.z, l.x)
		var rel := wrapf((phi - angle(i, t)) * float(bars[i][3]), 0.0, PI)
		return rel / float(bars[i][2])

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var lo := minf(until(0, f, t), until(1, f, t))
		var hi := minf(until(2, f, t), until(3, f, t))
		# 낮은 막대가 오면 점프, 단 높은 막대가 곧 오면 점프하지 않고 맞더라도 땅에 붙어 있음
		return {"x": 0.0, "jump": lo < 0.28 and hi > 1.0}


# ====================================================================== 흔들 망치 다리
## 폭 7m 다리 위로 거대한 망치 6개가 다리를 가로질러 흔들린다. 망치마다 빠르기가 달라 박자를 하나로 못 맞춤
class Pendulum extends Section:
	const PIVOT := 17.0
	const ARM := 14.5
	const HEAD := Vector3(4.2, 3.4, 3.6)
	var zs: Array = []
	var phases: Array = []
	var omegas: Array = []
	var heads: Array = []
	var arms: Array = []

	func build() -> void:
		length = 52.0
		width = 7.0
		floor_box(0, 0, -length, width)
		for k in 6:
			var z := -5.0 - k * 8.2
			zs.append(z)
			phases.append(rng.randf() * TAU)
			omegas.append(rng.randf_range(1.1, 2.1))
			box(Vector3(0, PIVOT, z), Vector3(12.0, 0.8, 0.8), C_METAL, false)
			box(Vector3(-5.8, PIVOT * 0.5, z), Vector3(0.6, PIVOT, 0.6), C_METAL, false)
			box(Vector3(5.8, PIVOT * 0.5, z), Vector3(0.6, PIVOT, 0.6), C_METAL, false)
			var arm := Node3D.new()
			add_child(arm)
			arm.position = Vector3(0, PIVOT, z)
			if not srv():
				var rod := MeshInstance3D.new()
				rod.mesh = box_mesh(Vector3(0.45, ARM, 0.45))
				rod.material_override = mat(C_METAL)
				rod.position.y = -ARM * 0.5
				arm.add_child(rod)
			arms.append(arm)
			var hd := Node3D.new()            # 맞는 것은 affect 로만 (몸으로 부딪히면 엉뚱하게 하늘로 튕겨 나감)
			add_child(hd)
			if not srv():
				var hm := MeshInstance3D.new()
				hm.mesh = box_mesh(HEAD)
				hm.material_override = mat(C_HAZ2 if k % 2 == 0 else C_HAZ)
				hd.add_child(hm)
			heads.append(hd)

	func ang(k: int, t: float) -> float:
		return 1.0 * sin(float(omegas[k]) * t + float(phases[k]))

	func head_pos(k: int, t: float) -> Vector3:
		var a := ang(k, t)
		return Vector3(sin(a) * ARM, PIVOT - cos(a) * ARM, float(zs[k]))

	func update(t: float) -> void:
		for k in heads.size():
			(arms[k] as Node3D).rotation.z = ang(k, t)
			(heads[k] as Node3D).position = head_pos(k, t)
			(heads[k] as Node3D).rotation.z = ang(k, t)
			if rising(k, ang(k, t) > 0.0) or rising(k + 100, ang(k, t) < 0.0):
				snd("race_whoosh", head_pos(k, t), 3.0, 22.0)       # 맨 아래를 지날 때 휙

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position) + Vector3(0, 1.0, 0)
		for k in heads.size():
			var d := l - head_pos(k, t)
			if absf(d.x) < HEAD.x * 0.5 + 0.5 and absf(d.y) < HEAD.y * 0.5 + 1.0 and absf(d.z) < HEAD.z * 0.5 + 0.5:
				var vx := cos(float(omegas[k]) * t + float(phases[k]))       # 흔들리는 방향
				var sx := signf(vx) if absf(vx) > 0.1 else signf(d.x)
				hit(f, Vector3(sx * 24.0, 8.0, 0), 1.0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in heads.size():
			var dz := l.z - float(zs[k])
			if dz > 0.6 and dz < 4.5:
				var near := false
				for s in 5:                      # 앞으로 1초 안에 망치가 다리 위에 오나
					if absf(head_pos(k, t + s * 0.2).x) < 4.5:
						near = true
				return {"x": 0.0, "wait": near}
		return {"x": 0.0}


# ====================================================================== 가짜 문 찾기
## 문 6개짜리 벽 5줄. 진짜 문은 줄마다 3·2·2·1·1개만 부딪히면 뚫리고, 가짜 문은 막혀 있어 튕겨 나옴
class Doors extends Section:
	const WALLS := 5
	const N := 6
	const DW := 3.6
	const REAL := [3, 2, 2, 1, 1]
	var wall_z: Array = []
	var real := {}                 ## 문 번호 -> true (진짜)
	var broken := {}
	var doors := {}

	func build() -> void:
		length = 50.0
		width = N * DW
		floor_box(0, 0, -length, width + 0.6)
		for w in WALLS:
			var z := -6.0 - w * 9.0
			wall_z.append(z)
			var picks := range(N)
			for i in range(N - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp = picks[i]
				picks[i] = picks[j]
				picks[j] = tmp
			for r in int(REAL[w]):
				real[w * N + int(picks[r])] = true
			box(Vector3(0, 4.4, z), Vector3(width + 0.6, 1.2, 0.7), C_METAL, false)
			for i in N:
				var x := -width * 0.5 + (i + 0.5) * DW
				doors[w * N + i] = box(Vector3(x, 1.9, z), Vector3(DW - 0.2, 3.8, 0.6), C_FLOOR2 if (i + w) % 2 == 0 else C_EDGE)
				box(Vector3(-width * 0.5 + i * DW, 2.2, z), Vector3(0.25, 4.4, 0.8), C_METAL, false)
			box(Vector3(width * 0.5, 2.2, z), Vector3(0.25, 4.4, 0.8), C_METAL, false)

	func door_x(i: int) -> float:
		return -width * 0.5 + (i % N + 0.5) * DW

	func is_real(id: int) -> bool:
		return real.has(id)

	func wall_of(id: int) -> int:
		return id / N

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
			if dz < 0.0 or dz > 1.1 or l.y > 3.5:
				continue
			var i := clampi(int(floor((l.x + width * 0.5) / DW)), 0, N - 1)
			var id := w * N + i
			if real.has(id) and not broken.has(id):
				game.on_door(idx, id)
			elif not real.has(id) and dz < 0.8 and f.velocity.z < -2.0:
				hit(f, Vector3(randf_range(-2.0, 2.0), 3.0, 10.0), 0.5)     # 가짜 문: 쿵 튕겨 나옴
				snd("bump", Vector3(door_x(id), 1.6, float(wall_z[w])), 0.0, 14.0)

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


# ====================================================================== 깜빡 발판
## 구멍 위 6×10 발판이 주기마다 사라졌다 나타난다 (사라지기 전에 깜빡). 같은 줄엔 늘 몇 개 남아 있음 — 빈 칸은 점프로
class Blink extends Section:
	const COLS := 6
	const ROWS := 9
	const TS := 3.56
	const SP := 3.6
	const ON := 0.65
	var tiles: Array = []
	var period := 3.3

	func build() -> void:
		length = 2.0 + ROWS * SP + 2.0
		width = COLS * SP
		floor_box(0, 0, -2.0, width)
		floor_box(0, -length + 2.0, -length, width)
		period = rng.randf_range(3.0, 3.6)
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

	func col_x(c: int) -> float:
		return -width * 0.5 + (c + 0.5) * SP

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var r := clampi(int(floor((-l.z - 2.0) / SP)) + 1, 0, ROWS - 1)
		var best := 0
		var best_v := -1.0
		for c in COLS:
			var u := solid_u(r * COLS + c, t)
			var left := (ON - u) * period if u < ON else -1.0
			var v := left - absf(c - (l.x + width * 0.5) / SP + 0.5) * 0.3
			if v > best_v:
				best_v = v
				best = c
		return {"x": col_x(best), "wait": best_v < 0.5}


# ====================================================================== 굴러오는 공 언덕
## 40m 오르막 위에서 거대한 공(반지름 2.4m)이 줄줄이 굴러 내려온다. 맞으면 언덕 아래로 크게 밀림
class Balls extends Section:
	const SLOPE := 40.0
	const R_ := 2.4
	const SPEED := 11.0
	const LANES := 6
	const LSP := 3.4
	var interval := 0.8
	var balls: Array = []

	func build() -> void:
		length = SLOPE + 6.0
		rise = 7.0
		width = 20.0
		interval = rng.randf_range(0.7, 0.9)
		var ang := atan2(rise, SLOPE)
		var hyp := sqrt(SLOPE * SLOPE + rise * rise)
		var s := box(Vector3(0, rise * 0.5 - 0.5 / cos(ang), -SLOPE * 0.5), Vector3(width, 1.0, hyp), C_FLOOR)
		s.rotation.x = ang
		floor_box(0, -SLOPE, -length, width, rise)
		box(Vector3(0, rise + 3.0, -length + 1.0), Vector3(width, 6.0, 0.8), C_METAL, false)
		if srv():
			return
		var sm := SphereMesh.new()
		sm.radius = R_
		sm.height = R_ * 2.0
		for i in 22:
			var mi := MeshInstance3D.new()
			mi.mesh = sm
			mi.material_override = mat(C_HAZ if i % 2 == 0 else C_HAZ2)
			mi.visible = false
			add_child(mi)
			balls.append(mi)

	func slope_y(z: float) -> float:
		return clampf(-z / SLOPE, 0.0, 1.0) * rise

	func lane_i(k: int) -> int:
		return ((k * 2654435761 + idx * 97) % 1000003) % LANES

	func lane_x(k: int) -> float:
		return -LSP * (LANES - 1) * 0.5 + float(lane_i(k)) * LSP

	## 세 번에 한 번은 공이 두 개 (다른 줄에)
	func lane_x2(k: int) -> float:
		return -LSP * (LANES - 1) * 0.5 + float((lane_i(k) + 2 + (k / 3) % 3) % LANES) * LSP

	func active(t: float) -> Array:
		var out: Array = []
		var life := (SLOPE + 1.0) / SPEED
		var k1 := int(floor(t / interval))
		var k0 := int(floor((t - life) / interval))
		for k in range(maxi(k0, 0), k1 + 1):
			var z := -SLOPE + (t - k * interval) * SPEED
			if z > 0.5:
				continue
			out.append([k, Vector3(lane_x(k), slope_y(z) + R_, z)])
			if k % 3 == 0:
				out.append([k, Vector3(lane_x2(k), slope_y(z) + R_, z)])
		return out

	func update(t: float) -> void:
		if balls.is_empty():
			return
		var k1 := int(floor(t / interval))
		if int(_ev.get(&"k", k1)) != k1:
			snd("race_roll", Vector3(lane_x(k1), rise + R_, -SLOPE), 3.0, 40.0)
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
			if l.distance_to(e[1]) < R_ + 0.6:
				hit(f, Vector3(signf(l.x - (e[1] as Vector3).x) * 6.0, 9.0, 22.0), 1.0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var best := 0.0
		var best_d := -INF
		for c in LANES:
			var x := -LSP * (LANES - 1) * 0.5 + c * LSP
			var near := INF
			for e in active(t):
				var p: Vector3 = e[1]
				if absf(p.x - x) < R_ + 0.8 and p.z < l.z + 1.0:
					near = minf(near, l.z - p.z)
			var v := near - absf(x - l.x) * 0.6
			if v > best_d:
				best_d = v
				best = x
		return {"x": best}


# ====================================================================== 움직이는 발판
## 구멍 위에 좌우·위아래로 움직이는 발판 일곱 개. 위에 서면 같이 움직임
class Movers extends Section:
	var plats: Array = []
	var omega := 1.15

	func build() -> void:
		length = 43.0
		width = 14.0
		omega = rng.randf_range(1.0, 1.3)
		floor_box(0, 0, -2.5, 10)
		floor_box(0, -length + 2.5, -length, 10)
		for k in 7:
			var z := -5.2 - k * 5.3
			var kind := 1 if k % 3 == 1 else 0
			var amp := rng.randf_range(2.2, 3.2) if kind == 0 else 1.2
			var b := mover(box_shape(Vector3(4.2, 0.6, 4.0)), box_mesh(Vector3(4.2, 0.6, 4.0)), C_FLOOR2 if k % 2 == 0 else C_EDGE)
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
		for k in plats.size():
			var p := plat_pos(k, t)
			if p.z < l.z - 1.4:
				var fut := plat_pos(k, t + 0.45)
				var ready: bool = absf(fut.x - l.x) < 1.4 and absf(p.x - l.x) < 1.9 and fut.y < 0.8
				var edge: bool = l.z - p.z < 4.2
				return {"x": l.x if not ready else fut.x, "wait": edge and not ready, "jump": edge and ready and f.is_on_floor()}
		return {"x": 0.0, "jump": f.is_on_floor() and gap_ahead(f, 1.2)}


# ====================================================================== 벨트 펀치
## 뒤로 흐르는 벨트 위에서 양옆의 높은 펀치(4.5m — 점프로 못 넘음) 8개가 반대편 끝까지 튀어나온다 (난간 없음)
class Conveyor extends Section:
	const BELT := 2.4
	const REACH := 9.0
	const PL := 10.0
	var punches: Array = []
	var period := 2.0
	var stripes: Array = []

	func build() -> void:
		length = 48.0
		width = 12.0
		period = rng.randf_range(2.2, 2.8)
		floor_box(0, 0, -length, width, 0.0, Color(0.32, 0.34, 0.4))
		for k in 7:
			var side := -1.0 if k % 2 == 0 else 1.0
			var z := -4.5 - k * 6.4
			box(Vector3(side * (width * 0.5 + 5.6), 2.4, z), Vector3(9.0, 5.2, 3.2), C_METAL, false)
			var b := ghost(Vector3(PL, 4.5, 2.2), C_HAZ)
			punches.append([b, z, side, rng.randf()])
		if srv():
			return
		for i in 16:
			stripes.append(box(Vector3(0, 0.02, -i * 3.0), Vector3(width - 0.4, 0.04, 0.5), Color(0.98, 0.85, 0.3), false))

	func ext(k: int, t: float) -> Array:
		var u := fposmod(t / period + float(punches[k][3]), 1.0)
		if u < 0.07:
			return [u / 0.07, true]
		if u < 0.24:
			return [1.0, false]
		if u < 0.38:
			return [1.0 - (u - 0.24) / 0.14, false]
		return [0.0, false]

	## 펀치 앞면 x (안쪽 좌표)
	func face(k: int, t: float) -> float:
		var side := float(punches[k][2])
		return side * (width * 0.5 + 0.2 - float(ext(k, t)[0]) * REACH)

	func update(t: float) -> void:
		for k in punches.size():
			var e: Array = punches[k]
			var side := float(e[2])
			(e[0] as Node3D).position = Vector3(face(k, t) + side * PL * 0.5, 2.25, float(e[1]))
			if rising(k, bool(ext(k, t)[1])):
				snd("race_punch", Vector3(face(k, t), 1.5, float(e[1])), 3.0, 24.0)
		for i in stripes.size():
			(stripes[i] as Node3D).position.z = -fposmod(i * 3.0 - t * BELT, length)

	func affect(f: Fighter, t: float, dt: float) -> void:
		var l := local(f.global_position)
		if f.is_on_floor() and absf(l.x) < width * 0.5 and l.y < 0.5:
			f.global_position.z += BELT * dt
		for k in punches.size():
			var e: Array = punches[k]
			var ex: Array = ext(k, t)
			if not bool(ex[1]) and float(ex[0]) < 0.3:
				continue
			var side := float(e[2])
			if absf(l.z - float(e[1])) < 1.5 and l.y < 4.5 and (l.x - face(k, t)) * side > -0.6:
				hit(f, Vector3(-side * 22.0, 7.0, 0), 1.0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in punches.size():
			var dz := l.z - float(punches[k][1])
			if dz > -1.6 and dz < 6.0:
				# 펀치가 들어가 있는 동안 지나갈 수 있을 때만 들어감 (아니면 펀치 앞에서 기다림 — 벨트에 조금씩 밀려남)
				var side := float(punches[k][2])
				var u := fposmod(t / period + float(punches[k][3]), 1.0)
				var cross := (dz + 1.6) / 3.0
				var safe := u >= 0.36 and (1.0 - u) * period > cross
				return {"x": -side * 1.5, "wait": dz > 1.5 and dz < 2.6 and not safe}
		return {"x": 0.0}


# ====================================================================== 점프대 섬
## 좁은 섬 다섯 개가 옆으로 어긋나 있어, 점프대로 날아가는 동안 방향을 틀어 내려앉아야 함
class Pads extends Section:
	var pads: Array = []
	var isl: Array = []            ## [z 시작, z 끝, 높이, x]

	func build() -> void:
		width = 10.0
		var z := 0.0
		var y := 0.0
		var x := 0.0
		for k in 5:
			var ln := 6.0 if k == 4 else 4.6
			isl.append([z, z - ln, y, x])
			z -= ln + 8.2
			y += 1.0
			x = rng.randf_range(1.4, 2.4) * (1.0 if rng.randf() < 0.5 else -1.0) if k < 3 else 0.0
		length = -float(isl[4][1])
		rise = float(isl[4][2])
		for k in isl.size():
			var e: Array = isl[k]
			floor_box(float(e[3]), float(e[0]), float(e[1]), 5.2 if k in [1, 2, 3] else 10.0, float(e[2]), C_FLOOR2 if k % 2 == 0 else C_FLOOR)
			if k < 4:
				var p := Vector3(float(e[3]), float(e[2]), float(e[1]) + 1.4)
				pads.append(p)
				if not srv():
					var mi := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 1.3
					cm.bottom_radius = 1.4
					cm.height = 0.2
					mi.mesh = cm
					mi.material_override = mat(Color(1.0, 0.85, 0.2))
					add_child(mi)
					mi.position = p + Vector3(0, 0.1, 0)
					var ar := MeshInstance3D.new()
					var pm := PrismMesh.new()
					pm.size = Vector3(1.2, 0.9, 0.1)
					ar.mesh = pm
					ar.material_override = mat(C_EDGE)
					ar.rotation.x = -PI * 0.5
					add_child(ar)
					ar.position = p + Vector3(0, 0.25, -0.2)

	func affect(f: Fighter, _t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for p: Vector3 in pads:
			if Vector2(l.x - p.x, l.z - p.z).length() < 1.4 and absf(l.y - p.y) < 0.4 and f.velocity.y < 3.0:
				f.velocity.y = sqrt(2.0 * f.gravity * 4.8)
				f.knock = Vector3(0, 0, -44.0)
				f.control_vel = Vector3.ZERO
				if not srv():
					Sfx.play_at("race_boing", f.global_position, f, 2.0)

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in isl.size():
			var e: Array = isl[k]
			if l.z > float(e[1]) - 0.5:
				return {"x": float(e[3])}
		return {"x": 0.0}


# ====================================================================== 바람 다리
## 폭 3m 다리 양옆 선풍기 일곱 대가 번갈아 센 바람을 불어 밀어낸다
class Wind extends Section:
	var fans: Array = []
	var period := 2.6
	var streaks: Array = []

	func build() -> void:
		length = 50.0
		width = 3.2
		period = rng.randf_range(2.2, 3.0)
		floor_box(0, 0, -length, width)
		for k in 7:
			var side := -1.0 if k % 2 == 0 else 1.0
			var z := -4.0 - k * 6.6
			box(Vector3(side * 6.5, 0.0, z), Vector3(0.7, 5.0, 0.7), C_METAL, false)
			var blade: Node3D = null
			if not srv():
				blade = Node3D.new()
				add_child(blade)
				blade.position = Vector3(side * 6.0, 2.4, z)
				for b in 3:
					var mi := MeshInstance3D.new()
					mi.mesh = box_mesh(Vector3(0.18, 3.4, 0.6))
					mi.material_override = mat(C_FLOOR2)
					mi.rotation.x = b * TAU / 3.0
					blade.add_child(mi)
				for s in 4:
					streaks.append([box(Vector3(0, 1.0 + s * 0.45, z + (s - 1.5) * 0.9), Vector3(1.6, 0.06, 0.06), Color(1, 1, 1, 1), false), k, side, s])
			fans.append([z, side, rng.randf(), blade])

	func on(k: int, t: float) -> bool:
		return fposmod(t / period + float(fans[k][2]), 1.0) < 0.6

	func update(t: float) -> void:
		for k in fans.size():
			var bl = fans[k][3]
			if bl:
				(bl as Node3D).rotation.x += (0.5 if on(k, t) else 0.05)
			if rising(k, on(k, t)):
				snd("wind", Vector3(float(fans[k][1]) * 6.0, 2.0, float(fans[k][0])), 4.0, 20.0)
		for e in streaks:
			var st: Node3D = e[0]
			st.visible = on(int(e[1]), t)
			st.position.x = float(e[2]) * (5.0 - fposmod(t * 9.0 + float(e[3]) * 2.3, 10.0))

	func affect(f: Fighter, t: float, dt: float) -> void:
		var l := local(f.global_position)
		for k in fans.size():
			if absf(l.z - float(fans[k][0])) < 2.8 and on(k, t) and l.y < 4.0:
				f.knock.x += -float(fans[k][1]) * 30.0 * dt

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in fans.size():
			if absf(l.z - float(fans[k][0])) < 3.6 and on(k, t):
				return {"x": float(fans[k][1]) * 0.8}
		return {"x": 0.0}


# ====================================================================== 회전 원판
## 서로 반대로 도는 큰 원판 다섯 개. 판마다 기둥 셋이 같이 돌며 길을 막음
class Discs extends Section:
	const R := 6.5
	const STEP := 13.4
	var discs: Array = []
	var omega := 1.1

	func build() -> void:
		width = 2.0 * R
		length = 0.5 + 4.0 * STEP + 2.0 * R + 1.5
		omega = rng.randf_range(0.9, 1.2)
		floor_box(0, -length + 1.6, -length, 8)
		for k in 5:
			var cm: CylinderMesh = null
			if not srv():
				cm = CylinderMesh.new()
				cm.top_radius = R
				cm.bottom_radius = R
				cm.height = 0.8
			var b := mover(disc_shape(R, 0.8), cm, C_FLOOR2 if k % 2 == 0 else C_FLOOR)
			for p in 3:
				var a := p * TAU / 3.0 + k
				var post := CollisionShape3D.new()
				post.shape = box_shape(Vector3(1.0, 2.4, 1.0))
				post.position = Vector3(cos(a) * 3.8, 1.6, sin(a) * 3.8)
				b.add_child(post)
				if not srv():
					var mi := MeshInstance3D.new()
					mi.mesh = box_mesh(Vector3(1.0, 2.4, 1.0))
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


# ====================================================================== 대포 다리
## 양쪽 대포 10문이 번갈아 다리를 가로질러 공을 쏜다. 세 문에 하나는 낮게 쏴서 점프로 넘어야 함
class Cannon extends Section:
	const SPEED := 16.0
	const R_ := 0.9
	var guns: Array = []           ## [z, 위상, 쪽, 높이]
	var period := 1.6
	var shots: Array = []

	func build() -> void:
		length = 52.0
		width = 9.0
		period = rng.randf_range(1.4, 1.8)
		floor_box(0, 0, -length, width)
		for k in 10:
			var z := -3.5 - k * 4.6
			var side := -1.0 if k % 2 == 0 else 1.0
			var y := 0.75 if k % 3 == 2 else 1.4
			guns.append([z, rng.randf(), side, y])
			box(Vector3(side * (width * 0.5 + 2.4), y - 0.5, z), Vector3(1.8, 1.6, 1.8), C_METAL)
			if not srv():
				var barrel := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.7
				cm.bottom_radius = 0.85
				cm.height = 2.2
				barrel.mesh = cm
				barrel.material_override = mat(Color(0.2, 0.2, 0.26))
				barrel.rotation.z = -PI * 0.5 * side
				add_child(barrel)
				barrel.position = Vector3(side * (width * 0.5 + 1.6), y, z)
				var sm := SphereMesh.new()
				sm.radius = R_
				sm.height = R_ * 2.0
				var ball := MeshInstance3D.new()
				ball.mesh = sm
				ball.material_override = mat(Color(0.15, 0.15, 0.2))
				ball.visible = false
				add_child(ball)
				shots.append(ball)

	func shot_pos(k: int, t: float):
		var u := fposmod(t / period + float(guns[k][1]), 1.0) * period
		var side := float(guns[k][2])
		var d := u * SPEED
		if d > width + 8.0:
			return null
		return Vector3(side * (width * 0.5 + 1.0 - d), float(guns[k][3]), float(guns[k][0]))

	func update(t: float) -> void:
		for k in shots.size():
			var p = shot_pos(k, t)
			var mi: MeshInstance3D = shots[k]
			mi.visible = p != null
			if p != null:
				mi.position = p
		for k in guns.size():
			var u := fposmod(t / period + float(guns[k][1]), 1.0)
			if rising(k, u < 0.15):
				snd("race_cannon", Vector3(float(guns[k][2]) * (width * 0.5 + 1.6), 1.4, float(guns[k][0])), 0.0, 26.0)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in guns.size():
			var p = shot_pos(k, t)
			if p == null:
				continue
			var q: Vector3 = p
			# 몸(발 ~ 머리)과 공이 겹치면
			if absf(q.x - l.x) < R_ + 0.5 and absf(q.z - l.z) < R_ + 0.5 and q.y > l.y - R_ and q.y < l.y + 2.1 + R_:
				hit(f, Vector3(-float(guns[k][2]) * 22.0, 7.0, 0), 1.0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in guns.size():
			var dz := l.z - float(guns[k][0])
			if dz > -0.8 and dz < 3.0:
				var low := float(guns[k][3]) < 1.0
				var danger := false
				var jump := false
				for s in 5:
					var p = shot_pos(k, t + s * 0.15)
					if p != null and absf((p as Vector3).x - l.x) < 2.4:
						danger = true
						if low and s <= 1 and absf(dz) < 1.0:
							jump = true
				if low:
					return {"x": 0.0, "jump": jump}
				return {"x": 0.0, "wait": danger and dz > 0.6}
		return {"x": 0.0}


# ====================================================================== 누운 풍차
## 거대한 풍차 셋이 누워서(날개가 바닥과 나란히) 양쪽에서 엇갈려 돈다. 도는 날개 위에 올라타 점프로 다음 풍차로 건너감
class Windmill extends Section:
	const R := 12.0
	const BW := 4.0
	const HUB := 4.5
	const BLADES := 6
	const GAP := 17.0
	var rotors: Array = []         ## [몸, 중심, 방향, 위상]
	var omega := 0.5

	func build() -> void:
		width = 30.0
		omega = rng.randf_range(0.3, 0.4)
		floor_box(0, 0, -3.0, 8)
		var d0 := 1.0 if rng.randf() < 0.5 else -1.0
		for k in 3:
			var c := Vector3(-5.0 if k % 2 == 0 else 5.0, 0.0 if k % 2 == 0 else 1.0, -3.0 - R + 2.0 - k * GAP)
			var b := AnimatableBody3D.new()
			b.sync_to_physics = false
			b.collision_layer = 1
			b.collision_mask = 0
			add_child(b)
			# 가운데 둥근 판 + 날개 네 장 (윗면 = 높이 0)
			var hub := CollisionShape3D.new()
			hub.shape = disc_shape(HUB, 0.7)
			hub.position.y = -0.35
			b.add_child(hub)
			for w in BLADES:
				var a := w * TAU / BLADES
				var bl := CollisionShape3D.new()
				bl.shape = box_shape(Vector3(R - 1.5, 0.7, BW))
				bl.position = Vector3(cos(a) * (R * 0.5 + 0.75), -0.35, -sin(a) * (R * 0.5 + 0.75))
				bl.rotation.y = a
				b.add_child(bl)
				if not srv():
					var mi := MeshInstance3D.new()
					mi.mesh = box_mesh(Vector3(R - 1.5, 0.7, BW))
					mi.material_override = mat(C_FLOOR2 if w % 2 == 0 else C_FLOOR)
					mi.position = bl.position
					mi.rotation.y = a
					b.add_child(mi)
			if not srv():
				var hm := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = HUB
				cm.bottom_radius = HUB
				cm.height = 0.7
				hm.mesh = cm
				hm.material_override = mat(C_EDGE)
				hm.position.y = -0.35
				b.add_child(hm)
				# 아래로 내려가는 기둥 (보이기만)
				box(c + Vector3(0, -12.0, 0), Vector3(1.6, 22.0, 1.6), C_METAL, false)
			rotors.append([b, c, d0 * (1.0 if k % 2 == 0 else -1.0), rng.randf() * TAU])
		var last: Vector3 = rotors[2][1]
		length = -(last.z - R + 2.0) + 3.0
		floor_box(0, -length + 3.0, -length, 10)

	func update(t: float) -> void:
		for e in rotors:
			var b: Node3D = e[0]
			b.position = e[1]
			b.rotation.y = float(e[3]) + float(e[2]) * omega * t

	## 봇: 지금 올라탄 풍차 다음 것의 가운데(또는 출구)로 곧장 감. 발밑 앞이 비면 건너편에 디딜 곳이 있을 때만 점프, 없으면 기다림(날개가 돌아옴)
	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var l := local(f.global_position)
		var target := Vector3(0, rise, -length - 4.0)
		for e in rotors:
			var c: Vector3 = e[1]
			if l.z > c.z + 1.5:
				target = c
				break
		var dir := Vector3(target.x - l.x, 0, target.z - l.z)
		if not f.is_on_floor():
			return {"x": target.x, "tz": target.z}
		var gap := not solid_at(f, dir, 1.3, 1.5, 2.0)
		if not gap:
			return {"x": target.x, "tz": target.z}
		var land := solid_at(f, dir, 3.2, 2.5, 1.5) or solid_at(f, dir, 4.2, 2.5, 1.5)
		return {"x": target.x, "tz": target.z, "jump": land, "wait": not land}


# ====================================================================== 징검다리 기둥
## 구멍 위로 지그재그로 늘어선 둥근 기둥. 높이가 서로 다르고 몇 개는 위아래로 오르내림 — 점프 타이밍
class Hop extends Section:
	var pillars: Array = []        ## [몸(정지면 null), 위치, 오르내림 폭, 위상]
	var omega := 1.4

	func build() -> void:
		width = 14.0
		omega = rng.randf_range(1.2, 1.6)
		floor_box(0, 0, -3.0, 14)
		var z := -3.0
		var y := 0.0
		for n in 22:                  # 두 줄 (왼쪽·오른쪽), 줄마다 11개
			var k := n / 2
			var lane := -1.0 if n % 2 == 0 else 1.0
			if n % 2 == 0:
				z -= rng.randf_range(4.0, 4.6)
				y = clampf(y + rng.randf_range(-0.6, 0.9), -0.5, 2.5)
			var x := lane * 3.6 + rng.randf_range(-1.0, 1.0) * (1.0 if k % 2 == 0 else -1.0)
			var bob := 0.0 if (k + (1 if lane > 0 else 0)) % 3 != 2 else rng.randf_range(1.0, 1.6)
			var top := Vector3(x, y + (rng.randf_range(-0.4, 0.4) if lane > 0 else 0.0), z)
			var r := rng.randf_range(1.5, 1.9)
			var body: Node3D
			if bob > 0.0:
				var cm: CylinderMesh = null
				if not srv():
					cm = CylinderMesh.new()
					cm.top_radius = r
					cm.bottom_radius = r * 0.85
					cm.height = 3.0
				body = mover(disc_shape(r, 3.0), cm, C_EDGE)
			else:
				var sb := StaticBody3D.new()
				sb.collision_layer = 1
				var cs := CollisionShape3D.new()
				cs.shape = disc_shape(r, 3.0)
				sb.add_child(cs)
				add_child(sb)
				if not srv():
					var mi := MeshInstance3D.new()
					var cm2 := CylinderMesh.new()
					cm2.top_radius = r
					cm2.bottom_radius = r * 0.85
					cm2.height = 3.0
					mi.mesh = cm2
					mi.material_override = mat(C_FLOOR2 if k % 2 == 0 else C_FLOOR)
					sb.add_child(mi)
				sb.position = top - Vector3(0, 1.5, 0)
				body = sb
			pillars.append([body, top, bob, rng.randf() * TAU, lane])
		rise = y
		length = -z + 5.0
		floor_box(0, z - 1.5, -length, 14, y)

	func top_at(k: int, t: float) -> Vector3:
		var e: Array = pillars[k]
		return (e[1] as Vector3) + Vector3(0, sin(omega * t + float(e[3])) * float(e[2]), 0)

	func update(t: float) -> void:
		for k in pillars.size():
			if float(pillars[k][2]) > 0.0:
				(pillars[k][0] as Node3D).position = top_at(k, t) - Vector3(0, 1.5, 0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var target := Vector3(0, rise, -length - 4.0)
		var lane := -1.0 if f.slot % 2 == 0 else 1.0
		var best := INF
		for k in pillars.size():
			var p := top_at(k, t)
			if p.z < l.z - 1.3:
				var d := Vector2(p.x - l.x, p.z - l.z).length() + (0.0 if float(pillars[k][4]) == lane else 1.5)
				if d < best:
					best = d
					target = p
				if p.z < l.z - 7.0:
					break
		var dir := Vector3(target.x - l.x, 0, target.z - l.z)
		if not f.is_on_floor() or solid_at(f, dir, 1.0, 1.0, 2.0):
			return {"x": target.x, "tz": target.z}
		# 기둥 끝: 다음 기둥이 너무 높지 않을 때 점프 (오르내리는 기둥은 내려올 때까지 기다림)
		var can := target.y - l.y < 1.2
		return {"x": target.x, "tz": target.z, "jump": can, "wait": not can}


# ====================================================================== 통나무 굴리기
## 구멍 위로 가로로 누운 통나무 여덟 개가 뒤로 굴러간다 (위에 서면 뒤로 밀림). 통나무 사이를 점프로 건넘
class Logs extends Section:
	const LR := 1.5
	const STEP := 4.6
	var logs: Array = []           ## [몸, z, 빠르기]

	func build() -> void:
		width = 14.0
		floor_box(0, 0, -2.5, 10)
		for k in 8:
			var z := -2.5 - LR - 0.3 - k * STEP
			var cm: CylinderMesh = null
			if not srv():
				cm = CylinderMesh.new()
				cm.top_radius = LR
				cm.bottom_radius = LR
				cm.height = width
			# 충돌 모양은 가만히 있고(움직이는 몸은 엉뚱하게 튕겨 낼 수 있어서) 보이는 통나무만 돈다. 미는 것은 affect 에서
			var b := StaticBody3D.new()
			b.collision_layer = 1
			b.collision_mask = 0
			var cs := CollisionShape3D.new()
			cs.shape = _log_shape()
			cs.rotation.z = PI * 0.5
			b.add_child(cs)
			add_child(b)
			b.position = Vector3(0, -LR, z)
			var vis: Node3D = null
			if cm:
				vis = Node3D.new()
				b.add_child(vis)
				var mi := MeshInstance3D.new()
				mi.mesh = cm
				mi.material_override = mat(C_FLOOR if k % 2 == 0 else Color(0.85, 0.6, 0.35))
				mi.rotation.z = PI * 0.5
				vis.add_child(mi)
				for r in 3:                   # 굴러가는 게 보이게 줄무늬
					var st := MeshInstance3D.new()
					st.mesh = box_mesh(Vector3(width + 0.04, 0.12, 0.5))
					st.material_override = mat(Color(0.55, 0.35, 0.2))
					var a := r * TAU / 3.0
					st.position = Vector3(0, sin(a) * LR, cos(a) * LR)
					st.rotation.x = -a
					vis.add_child(st)
			logs.append([vis, z, rng.randf_range(1.6, 2.6)])
		length = 2.5 + 8.0 * STEP + 3.0
		floor_box(0, -length + 3.0, -length, 10)

	func _log_shape() -> Shape3D:
		var cm := CylinderMesh.new()
		cm.top_radius = LR
		cm.bottom_radius = LR
		cm.height = width
		cm.radial_segments = 20
		var sh := cm.create_convex_shape(true, false)
		return sh

	func update(t: float) -> void:
		for e in logs:
			if e[0]:
				(e[0] as Node3D).rotation.x = float(e[2]) * t

	## 통나무 위에 서 있으면 뒤로 밀림 (윗면이 뒤로 굴러감)
	func affect(f: Fighter, _t: float, dt: float) -> void:
		if not f.is_on_floor():
			return
		var l := local(f.global_position)
		for e in logs:
			if absf(l.z - float(e[1])) < LR + 0.3 and l.y > -1.0:
				f.global_position.z += float(e[2]) * LR * dt
				return

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var l := local(f.global_position)
		for e in logs:
			var z := float(e[1])
			if z < l.z - 0.6:
				var d := l.z - z
				return {"x": 0.0, "jump": f.is_on_floor() and d < STEP + 0.4 and d > 2.4}
		return {"x": 0.0}


# ====================================================================== 줄넘기
## 다리 위를 가로지르는 긴 막대가 앞뒤로 왔다 갔다. 낮은 막대는 점프로 넘고, 높은 막대(머리 위)는 점프하면 맞음
class Rope extends Section:
	var ropes: Array = []          ## [몸, 가운데 z, 폭(앞뒤), 높이, 빠르기, 위상]

	func build() -> void:
		length = 54.0
		width = 12.0
		floor_box(0, 0, -length, width)
		for k in 5:
			var zc := -6.0 - k * 10.5
			var high := k % 2 == 1
			var y := 2.65 if high else 0.45
			var b := ghost(Vector3(width + 2.0, 0.55, 0.55), C_HAZ2 if high else C_HAZ)
			ropes.append([b, zc, 4.5, y, rng.randf_range(1.6, 2.4), rng.randf() * TAU])
			box(Vector3(-width * 0.5 - 1.2, y * 0.5 + 0.5, zc), Vector3(0.4, y + 1.0, 9.6), C_METAL, false)
			box(Vector3(width * 0.5 + 1.2, y * 0.5 + 0.5, zc), Vector3(0.4, y + 1.0, 9.6), C_METAL, false)

	func rope_z(k: int, t: float) -> float:
		var e: Array = ropes[k]
		return float(e[1]) + sin(float(e[4]) * t + float(e[5])) * float(e[2])

	func rope_v(k: int, t: float) -> float:
		var e: Array = ropes[k]
		return cos(float(e[4]) * t + float(e[5])) * float(e[2]) * float(e[4])

	func update(t: float) -> void:
		for k in ropes.size():
			var e: Array = ropes[k]
			(e[0] as Node3D).position = Vector3(0, float(e[3]), rope_z(k, t))
			if rising(k, rope_v(k, t) > 0.0) or rising(k + 100, rope_v(k, t) < 0.0):
				snd("race_whoosh", Vector3(0, float(e[3]), rope_z(k, t)), 0.0, 16.0)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in ropes.size():
			var y := float(ropes[k][3])
			if absf(l.z - rope_z(k, t)) > 0.75:
				continue
			if (y < 1.0 and l.y > y + 0.32) or (y > 1.0 and l.y < 0.2):
				continue
			hit(f, Vector3(0, 7.0, signf(rope_v(k, t)) * 18.0), 0.9)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in ropes.size():
			var y := float(ropes[k][3])
			var dz := l.z - rope_z(k, t)
			var fz := l.z - rope_z(k, t + 0.25)
			if absf(l.z - float(ropes[k][1])) < 6.5:
				if y < 1.0:
					return {"x": 0.0, "jump": absf(fz) < 1.0 and f.is_on_floor()}
				return {"x": 0.0}
		return {"x": 0.0}


# ====================================================================== 솟구치는 바닥
## 5×8 바닥 칸이 차례로 4m 높이까지 쾅 솟았다 내려간다. 솟는 칸 위에 있으면 공중으로 튕겨 나감, 솟은 칸은 벽이 됨
class Pistons extends Section:
	const COLS := 5
	const ROWS := 8
	const SP := 3.6
	const UP := 4.0
	var cells: Array = []          ## [몸, 위상]
	var period := 2.8

	func build() -> void:
		width = COLS * SP
		length = 2.0 + ROWS * SP + 2.0
		period = rng.randf_range(2.5, 3.1)
		floor_box(0, 0, -2.0, width)
		floor_box(0, -length + 2.0, -length, width)
		for r in ROWS:
			for c in COLS:
				var sz := Vector3(SP - 0.06, 8.0, SP - 0.06)
				var b := mover(box_shape(sz), box_mesh(sz), C_FLOOR if (r + c) % 2 == 0 else C_FLOOR2)
				cells.append([b, rng.randf()])

	func cell_pos(k: int) -> Vector3:
		var r := k / COLS
		var c := k % COLS
		return Vector3(-width * 0.5 + (c + 0.5) * SP, 0, -2.0 - (r + 0.5) * SP)

	## 칸 k 높이 (0 = 바닥, UP = 솟음), 솟는 중인가
	func lift(k: int, t: float) -> Array:
		var u := fposmod(t / period + float(cells[k][1]), 1.0)
		if u < 0.68:
			return [0.0, false]
		if u < 0.76:
			return [(u - 0.68) / 0.08 * UP, true]
		if u < 0.88:
			return [UP, false]
		return [UP * (1.0 - (u - 0.88) / 0.12), false]

	func update(t: float) -> void:
		for k in cells.size():
			var lf: Array = lift(k, t)
			(cells[k][0] as Node3D).position = cell_pos(k) + Vector3(0, float(lf[0]) - 4.0, 0)
			if rising(k, bool(lf[1])):
				snd("race_slam", cell_pos(k) + Vector3(0, UP, 0), -4.0, 14.0)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in cells.size():
			var p := cell_pos(k)
			if absf(l.x - p.x) < SP * 0.5 and absf(l.z - p.z) < SP * 0.5:
				var lf: Array = lift(k, t)
				if bool(lf[1]) and l.y < float(lf[0]) + 0.6:
					hit(f, Vector3(randf_range(-9.0, 9.0), 13.0, randf_range(2.0, 9.0)), 0.8)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var r := clampi(int(floor((-l.z - 2.0) / SP)) + 1, 0, ROWS - 1)
		var best := 0
		var bv := -INF
		for c in COLS:
			var u := fposmod(t / period + float(cells[r * COLS + c][1]), 1.0)
			var calm := (0.68 - u) * period if u < 0.68 else -1.0     # 솟기 전까지 남은 시간
			var v := calm - absf(c - ((l.x + width * 0.5) / SP - 0.5)) * 0.25
			if v > bv:
				bv = v
				best = c
		return {"x": -width * 0.5 + (best + 0.5) * SP, "wait": bv < 0.6, "align": true}
