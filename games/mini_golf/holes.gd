extends RefCounted
## 또르르 골프 홀 모음 — 홀 하나 = Hole 노드 (하늘에 떠 있는 판). 좌표는 홀 안쪽 기준: 티 근처가 원점, 앞(-z)으로 진행
## 홀 종류 KINDS 중 판마다 HOLES 개를 무작위로 골라 x 방향으로 늘어놓는다 (방 시드로 모든 기기 같음)
##
## 바닥 종류 (충돌체 meta "surf"): grass 잔디 / sand 모래(금방 멈춤) / ice 얼음(잘 미끄러짐)
## 움직이는 장애물(풍차 날개·회전 원판·미끄러지는 벽)은 꽈당 레이스처럼 서버 시계 t 로만 자세가 정해짐 → 주고받지 않음

const Toon := preload("res://scripts/world/toon.gd")
const Shapes := preload("res://scripts/world/shapes.gd")

const KINDS := ["straight", "elbow", "windmill", "hill", "bridge", "sand_ice", "jump", "zigzag", "disc", "sliders", "two_tier", "boost",
	"pond", "terrace", "fences", "island"]
const NAMES := {
	"straight": "똑바로 또르르", "elbow": "ㄱ자 꺾기", "windmill": "풍차 터널", "hill": "언덕 넘기",
	"bridge": "외나무다리", "sand_ice": "모래와 얼음", "jump": "점프대", "zigzag": "지그재그",
	"disc": "빙글 원판", "sliders": "미끄러지는 벽", "two_tier": "2층 그린", "boost": "가속판 질주",
	"pond": "연못 건너기", "terrace": "계단 그린", "fences": "울타리 넘기", "island": "섬 그린",
}

const C_GRASS := Color(0.3, 0.72, 0.3)
const C_GRASS2 := Color(0.24, 0.62, 0.26)
const C_SAND := Color(0.93, 0.8, 0.5)
const C_ICE := Color(0.62, 0.86, 1.0)
const C_RAIL := Color(0.98, 0.96, 0.9)
const C_WOOD := Color(0.6, 0.38, 0.2)
const C_HAZ := Color(0.88, 0.16, 0.2)
const C_HAZ2 := Color(0.45, 0.2, 0.85)
const C_BOOST := Color(1.0, 0.55, 0.1)

const RAIL_H := 0.5
const RAIL_T := 0.3


static func make(kind: String) -> Hole:
	var h := Hole.new()
	h.kind = kind
	return h


class Hole extends Node3D:
	var kind := ""
	var idx := 0
	var par := 3
	var tee := Vector3.ZERO          ## 티(공을 놓는 곳) — 안쪽 좌표
	var cup := Vector3.ZERO          ## 홀컵
	var aims: Array = []             ## 봇이 차례로 노리는 곳 [Vector3, 힘(0 = 거리로 계산), 띄우는 각도]
	var boosts: Array = []           ## [x0, z0, x1, z1, 높이, 방향]
	var movers: Array = []           ## [몸, 종류, 값들…]
	var game: Node
	var _mats := {}

	func srv() -> bool:
		return game != null and game.is_server()

	## line = false: 줄무늬·컵 같은 얇은 장식 (외곽선 없음)
	func mat(c: Color, line: bool = true) -> Material:
		var key := c.to_html() + ("" if line else "_flat")
		if not _mats.has(key):
			_mats[key] = Toon.make(c, {"rim_strength": 0.15, "outline": Toon.OUTLINE_PX if line else 0.0})
		return _mats[key]

	func world(p: Vector3) -> Vector3:
		return global_transform * p

	func local(p: Vector3) -> Vector3:
		return global_transform.affine_inverse() * p

	# ---------------------------------------------------------------- 만들기 도우미
	func _body(shape: Shape3D, mesh: Mesh, c: Color, surf: String = "") -> StaticBody3D:
		var b := StaticBody3D.new()
		b.collision_layer = 1
		b.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = shape
		b.add_child(cs)
		if surf != "":
			b.set_meta(&"surf", surf)
		var pm := PhysicsMaterial.new()
		pm.friction = 0.6
		pm.bounce = 0.0 if surf != "" else 0.55
		b.physics_material_override = pm
		add_child(b)
		if not srv() and mesh:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = mat(c)
			b.add_child(mi)
		return b

	static func _box_shape(s: Vector3) -> BoxShape3D:
		var sh := BoxShape3D.new()
		sh.size = s
		return sh

	static func _box_mesh(s: Vector3) -> Mesh:
		return Shapes.rounded_box(s)

	## 바닥 (윗면 높이 y, 두께 1). 잔디는 줄무늬 두 색
	func tile(x0: float, z0: float, x1: float, z1: float, y: float = 0.0, surf: String = "grass", thick: float = 1.0) -> void:
		var sx := absf(x1 - x0)
		var sz := absf(z1 - z0)
		var c := C_GRASS
		match surf:
			"sand":
				c = C_SAND
			"ice":
				c = C_ICE
		var b := _body(_box_shape(Vector3(sx, thick, sz)), _box_mesh(Vector3(sx, thick, sz)), c, surf)
		b.position = Vector3((x0 + x1) * 0.5, y - thick * 0.5, (z0 + z1) * 0.5)
		if surf == "grass" and not srv():
			# 잔디 깎은 줄무늬 (보이기만)
			var n := int(sz / 2.0)
			for i in n:
				if i % 2 == 1:
					continue
				var st := MeshInstance3D.new()
				st.mesh = _box_mesh(Vector3(sx - 0.02, 0.02, minf(2.0, sz - i * 2.0)))
				st.material_override = mat(C_GRASS2, false)
				add_child(st)
				st.position = Vector3((x0 + x1) * 0.5, y + 0.005, maxf(z0, z1) - i * 2.0 - 1.0)

	## 비탈 (z0 에서 높이 y0 → z1 에서 y1, x0~x1 폭)
	func ramp(x0: float, z0: float, x1: float, z1: float, y0: float, y1: float, surf: String = "grass") -> void:
		var sx := absf(x1 - x0)
		var dz := z1 - z0
		var dy := y1 - y0
		var ln := sqrt(dz * dz + dy * dy)
		var b := _body(_box_shape(Vector3(sx, 1.0, ln + 0.2)), _box_mesh(Vector3(sx, 1.0, ln + 0.2)), C_GRASS2 if surf == "grass" else C_SAND, surf)
		var ang := atan2(dy, -dz)          # -z 쪽으로 올라가면 +
		b.rotation.x = ang
		var mid := Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
		b.position = mid + Vector3(0, -0.5 * cos(ang), -0.5 * sin(ang))

	## 낮은 난간 (선분 a→b, 밑면 y)
	func rail(ax: float, az: float, bx: float, bz: float, y: float = 0.0, h: float = RAIL_H, c: Color = C_RAIL) -> void:
		var d := Vector2(bx - ax, bz - az)
		var ln := d.length() + RAIL_T
		var b := _body(_box_shape(Vector3(RAIL_T, h, ln)), _box_mesh(Vector3(RAIL_T, h, ln)), c)
		b.position = Vector3((ax + bx) * 0.5, y + h * 0.5, (az + bz) * 0.5)
		b.rotation.y = atan2(d.x, d.y)

	## 이어진 난간 (점들을 차례로 잇기)
	func rails(pts: Array, y: float = 0.0, closed: bool = true) -> void:
		var n := pts.size()
		for i in (n if closed else n - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % n]
			rail(a.x, a.y, b.x, b.y, y)

	## 둥근 범퍼 기둥
	func post(x: float, z: float, r: float = 0.45, y: float = 0.0, h: float = 0.9) -> void:
		var sh := CylinderShape3D.new()
		sh.radius = r
		sh.height = h
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = h
		var b := _body(sh, cm, C_HAZ)
		b.position = Vector3(x, y + h * 0.5, z)

	## 가속판 (보이기 + 공이 지나가면 dir 쪽으로 빨라짐)
	func boost(x: float, z: float, dir: Vector3, y: float = 0.0) -> void:
		boosts.append([x - 1.0, z + 1.0, x + 1.0, z - 1.0, y, dir.normalized()])
		if srv():
			return
		var pad := MeshInstance3D.new()
		pad.mesh = _box_mesh(Vector3(2.0, 0.04, 2.0))
		pad.material_override = mat(C_BOOST, false)
		add_child(pad)
		pad.position = Vector3(x, y + 0.02, z)
		for i in 2:
			var yaw := Node3D.new()
			add_child(yaw)
			yaw.position = Vector3(x, y + 0.06, z) + dir.normalized() * (i * 0.7 - 0.35)
			yaw.rotation.y = atan2(-dir.x, -dir.z)
			var ar := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3(1.2, 0.6, 0.05)
			ar.mesh = pm
			ar.material_override = mat(Color(1, 1, 0.9), false)
			ar.rotation.x = -PI * 0.5
			yaw.add_child(ar)

	## 홀컵 + 깃발
	func put_cup(x: float, z: float, y: float = 0.0) -> void:
		cup = Vector3(x, y, z)
		if srv():
			return
		var hole := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.42
		cm.bottom_radius = 0.42
		cm.height = 0.02
		hole.mesh = cm
		hole.material_override = mat(Color(0.06, 0.07, 0.09), false)
		add_child(hole)
		hole.position = cup + Vector3(0, 0.012, 0)
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.42
		tm.outer_radius = 0.5
		ring.mesh = tm
		ring.material_override = mat(Color(1, 1, 1), false)
		ring.scale = Vector3(1, 0.15, 1)
		add_child(ring)
		ring.position = cup + Vector3(0, 0.01, 0)
		var pole := MeshInstance3D.new()
		var pc := CylinderMesh.new()
		pc.top_radius = 0.035
		pc.bottom_radius = 0.035
		pc.height = 2.6
		pole.mesh = pc
		pole.material_override = mat(Color(0.95, 0.95, 0.95))
		add_child(pole)
		pole.position = cup + Vector3(0, 1.3, 0)
		var flag := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.6, 0.9, 0.04)
		flag.mesh = pm
		flag.material_override = mat(C_HAZ)
		flag.rotation.z = -PI * 0.5
		add_child(flag)
		flag.position = cup + Vector3(0.45, 2.35, 0)
		var num := Label3D.new()
		num.text = str(idx + 1)
		num.font_size = 64
		num.outline_size = 12
		num.pixel_size = 0.008
		num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(num)
		num.position = cup + Vector3(0, 3.0, 0)

	func put_tee(x: float, z: float, y: float = 0.0) -> void:
		tee = Vector3(x, y, z)
		if srv():
			return
		var mi := MeshInstance3D.new()
		mi.mesh = _box_mesh(Vector3(5.0, 0.03, 1.8))
		mi.material_override = mat(Color(0.18, 0.5, 0.22), false)
		add_child(mi)
		mi.position = tee + Vector3(0, 0.015, 0.3)

	func aim(p: Vector3, speed: float = 0.0, loft_deg: float = 0.0) -> void:
		aims.append([p, speed, loft_deg])

	## 낮은 울타리(산울타리) — 굴려서는 못 지나가고 띄워서 넘김
	func hedge(x0: float, x1: float, z: float, y: float = 0.0, h: float = 0.9) -> void:
		var w := absf(x1 - x0)
		var b := _body(_box_shape(Vector3(w, h, 0.6)), _box_mesh(Vector3(w, h, 0.6)), Color(0.12, 0.42, 0.2))
		b.position = Vector3((x0 + x1) * 0.5, y + h * 0.5, z)

	# ---------------------------------------------------------------- 움직이는 장애물
	func _mover(shape: Shape3D, mesh: Mesh, c: Color, parent: Node3D = null) -> AnimatableBody3D:
		var b := AnimatableBody3D.new()
		b.sync_to_physics = false
		b.collision_layer = 1
		b.collision_mask = 0
		var pm := PhysicsMaterial.new()
		pm.bounce = 0.5
		pm.friction = 0.5
		b.physics_material_override = pm
		var cs := CollisionShape3D.new()
		cs.shape = shape
		b.add_child(cs)
		if not srv() and mesh:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = mat(c)
			b.add_child(mi)
		(parent if parent else self).add_child(b)
		return b

	## 풍차: 축(z 방향) 둘레로 도는 날개 넷
	func windmill(x: float, z: float, hub_y: float, omega: float) -> void:
		var root := Node3D.new()
		add_child(root)
		root.position = Vector3(x, hub_y, z)
		var blades: Array = []
		for i in 4:
			var sz := Vector3(0.55, 2.5, 0.25)
			var b := _mover(_box_shape(sz), _box_mesh(sz), C_HAZ if i % 2 == 0 else Color(1, 1, 1))
			blades.append(b)
		movers.append([root, "windmill", blades, omega, Vector3(x, hub_y, z)])
		if not srv():
			var hub := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.3
			cm.bottom_radius = 0.3
			cm.height = 0.5
			hub.mesh = cm
			hub.material_override = mat(Color(0.3, 0.3, 0.36))
			hub.rotation.x = PI * 0.5
			add_child(hub)
			hub.position = Vector3(x, hub_y, z + 0.2)

	## 회전 원판 (윗면 높이 y)
	func spin_disc(x: float, z: float, r: float, y: float, omega: float) -> void:
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = 0.6
		cm.radial_segments = 32
		var sh := cm.create_convex_shape(true, false)
		var b := _mover(sh, cm if not srv() else null, Color(0.98, 0.75, 0.25))
		b.set_meta(&"surf", "grass")
		b.set_meta(&"spin_w", omega)                 # 공이 원판 위에서 멈췄는지 볼 때 원판이 도는 속도를 빼고 봄
		movers.append([b, "disc", omega, Vector3(x, y - 0.3, z)])
		# 원판 위 기둥 둘 (같이 돎)
		for p in 2:
			var a := p * PI
			var pcs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.4
			cyl.height = 1.0
			pcs.shape = cyl
			pcs.position = Vector3(cos(a) * r * 0.55, 0.8, sin(a) * r * 0.55)
			b.add_child(pcs)
			if not srv():
				var mi := MeshInstance3D.new()
				var pcm := CylinderMesh.new()
				pcm.top_radius = 0.4
				pcm.bottom_radius = 0.4
				pcm.height = 1.0
				mi.mesh = pcm
				mi.material_override = mat(C_HAZ2)
				mi.position = pcs.position
				b.add_child(mi)

	## 좌우로 미끄러지는 벽 (가운데 구멍 gap)
	func slider(z: float, half_w: float, gap: float, amp: float, omega: float, phase: float, y: float = 0.0) -> void:
		var b := AnimatableBody3D.new()
		b.sync_to_physics = false
		b.collision_layer = 1
		b.collision_mask = 0
		var pm := PhysicsMaterial.new()
		pm.bounce = 0.5
		b.physics_material_override = pm
		add_child(b)
		var seg := half_w + amp + 1.0
		for s in [-1.0, 1.0]:
			var sz := Vector3(seg, 1.0, 0.6)
			var cs := CollisionShape3D.new()
			cs.shape = _box_shape(sz)
			cs.position = Vector3(s * (gap * 0.5 + seg * 0.5), 0.5, 0)
			b.add_child(cs)
			if not srv():
				var mi := MeshInstance3D.new()
				mi.mesh = _box_mesh(sz)
				mi.material_override = mat(C_HAZ2)
				mi.position = cs.position
				b.add_child(mi)
		movers.append([b, "slider", amp, omega, phase, Vector3(0, y, z)])

	func update(t: float) -> void:
		for m in movers:
			match String(m[1]):
				"windmill":
					var root: Node3D = m[0]
					var c: Vector3 = m[4]
					var a0 := float(m[3]) * t
					var bl: Array = m[2]
					for i in bl.size():
						var a := a0 + i * PI * 0.5
						var b: Node3D = bl[i]
						b.position = c + Vector3(sin(a), cos(a), 0) * 1.25 + Vector3(0, 0, -0.2)
						b.rotation = Vector3(0, 0, -a)
				"disc":
					var b: Node3D = m[0]
					b.position = m[3]
					b.rotation.y = float(m[2]) * t
				"slider":
					var b: Node3D = m[0]
					b.position = (m[5] as Vector3) + Vector3(sin(float(m[3]) * t + float(m[4])) * float(m[2]), 0, 0)

	## 봇: 지금 a → b 로 speed 로 치면 미끄러지는 벽 구멍·풍차 날개 사이를 지나갈 수 있나 (대략)
	func path_clear(a: Vector3, b: Vector3, t: float, speed: float) -> bool:
		for m in movers:
			match String(m[1]):
				"slider":
					var z := (m[5] as Vector3).z
					if (a.z - z) * (b.z - z) >= 0.0:
						continue
					var u := (a.z - z) / (a.z - b.z)
					var x := lerpf(a.x, b.x, u)
					var dist := Vector2(b.x - a.x, b.z - a.z).length() * u
					var at := t + _travel_time(dist, speed)
					var gx := sin(float(m[3]) * at + float(m[4])) * float(m[2])
					if absf(gx - x) > 0.55:
						return false
				"windmill":
					var c: Vector3 = m[4]
					if (a.z - c.z) * (b.z - c.z) >= 0.0:
						continue
					var dist := absf(a.z - c.z)
					var at := t + _travel_time(dist, speed)
					# 날개 넷 중 하나가 거의 바로 아래(터널 입구)에 오면 막힘
					var a0 := fposmod(float(m[3]) * at, PI * 0.5)
					var off := minf(absf(a0 - PI), minf(absf(a0), absf(a0 - PI * 0.5)))
					if off < 0.42:
						return false
		return true

	## 처음 속도 speed 로 dist 만큼 가는 데 걸리는 시간 (잔디 감속 대략)
	static func _travel_time(dist: float, speed: float) -> float:
		var v := maxf(speed * 0.72, 0.5)
		var k := 0.5
		var r := 1.0 - dist * k / v
		if r <= 0.05:
			return 6.0
		return -log(r) / k

	## 이 높이·위치가 가속판 위인가 → 방향 (아니면 ZERO)
	func boost_at(l: Vector3) -> Vector3:
		for b in boosts:
			if l.x > float(b[0]) and l.x < float(b[2]) and l.z < float(b[1]) and l.z > float(b[3]) and absf(l.y - float(b[4])) < 0.6:
				return b[5]
		return Vector3.ZERO

	## 이 홀에서 공이 떨어졌다고 볼 높이 (안쪽 좌표)
	func floor_limit() -> float:
		return -4.0

	# ---------------------------------------------------------------- 홀 모양
	func build() -> void:
		match kind:
			"straight":
				par = 2
				tile(-2.5, 2, 2.5, -20)
				rails([Vector2(-2.5, 2), Vector2(2.5, 2), Vector2(2.5, -20), Vector2(-2.5, -20)])
				hedge(-2.5, 1.0, -9.0)                         # 오른쪽 1.5m 만 열린 산울타리 — 띄워 넘기거나 틈으로
				post(-1.0, -13.0)
				put_tee(0, 0)
				put_cup(0, -17)
				aim(Vector3(0, 0, -12.5), 0.0, 30.0)
				aim(cup)
			"elbow":
				par = 3
				tile(-2.5, 2, 2.5, -11)
				tile(-2.5, -11, 16, -16.5)
				rails([Vector2(-2.5, 2), Vector2(2.5, 2), Vector2(2.5, -11), Vector2(16, -11), Vector2(16, -16.5), Vector2(-2.5, -16.5)])
				post(7.5, -13.6, 0.5)
				put_tee(0, 0)
				put_cup(13, -13.8)
				aim(Vector3(0, 0, -13.5))
				aim(cup)
			"windmill":
				par = 3
				tile(-3, 2, 3, -24)
				rails([Vector2(-3, 2), Vector2(3, 2), Vector2(3, -24), Vector2(-3, -24)])
				# 집 (가운데 터널 폭 1.6)
				for s in [-1.0, 1.0]:
					var w := 3.0 - 0.8
					var b := _body(_box_shape(Vector3(w, 3.0, 2.0)), _box_mesh(Vector3(w, 3.0, 2.0)), Color(0.95, 0.85, 0.7))
					b.position = Vector3(s * (0.8 + w * 0.5), 1.5, -12.0)
				var roof := _body(_box_shape(Vector3(1.6, 1.8, 2.0)), _box_mesh(Vector3(1.6, 1.8, 2.0)), Color(0.95, 0.85, 0.7))
				roof.position = Vector3(0, 2.1, -12.0)
				if not srv():
					var top := MeshInstance3D.new()
					var pm := PrismMesh.new()
					pm.size = Vector3(6.4, 1.6, 2.4)
					top.mesh = pm
					top.material_override = mat(C_HAZ)
					add_child(top)
					top.position = Vector3(0, 3.8, -12.0)
				windmill(0, -10.7, 2.6, 1.5)
				put_tee(0, 0)
				put_cup(0, -20)
				aim(Vector3(0, 0, -17))
				aim(cup)
			"hill":
				par = 3
				tile(-3, 2, 3, -8)
				ramp(-3, -8, 3, -12, 0, 1.4)
				tile(-3, -12, 3, -15, 1.4)
				ramp(-3, -15, 3, -19, 1.4, 0)
				tile(-3, -19, 3, -27)
				for s in [-3.0, 3.0]:
					rail(s, 2, s, -27, 0, 2.2)
				rail(-3, 2, 3, 2)
				rail(-3, -27, 3, -27)
				put_tee(0, 0)
				put_cup(0.8, -23.5)
				aim(cup, 0.0)
			"bridge":
				par = 3
				tile(-4, 2, 8, -4)
				tile(-0.7, -4, 0.7, -16)                      # 외나무다리 (난간 없음)
				tile(4, -4, 8, -16)                           # 돌아가는 길
				tile(-4, -16, 8, -25)
				rails([Vector2(-4, -4), Vector2(-4, 2), Vector2(8, 2), Vector2(8, -25), Vector2(-4, -25), Vector2(-4, -16), Vector2(-0.7, -16)], 0.0, false)
				rail(0.7, -16, 4, -16)
				rail(4, -4, 4, -16)
				rail(0.7, -4, 4, -4)
				put_tee(0, 0)
				put_cup(0, -21)
				aim(Vector3(6, 0, -2))
				aim(Vector3(6, 0, -19))
				aim(cup)
			"sand_ice":
				par = 3
				tile(-3, 2, 3, -10)
				tile(-3, -10, 3, -14, 0, "sand")
				tile(-3, -14, 3, -18)
				tile(-3, -18, 3, -23, 0, "ice")
				tile(-3, -23, 3, -28)
				rails([Vector2(-3, 2), Vector2(3, 2), Vector2(3, -28), Vector2(-3, -28)])
				post(-1.4, -20.5, 0.4)
				post(1.4, -20.5, 0.4)
				put_tee(0, 0)
				put_cup(0, -25.5)
				aim(Vector3(0, 0, -16))
				aim(cup)
			"jump":
				par = 3
				tile(-9, 2, 3, -4)
				tile(-3, -4, 3, -8.5)
				ramp(-3, -8.5, 3, -11, 0, 0.8)
				tile(-9, -4, -5, -14.5)                        # 돌아가는 왼쪽 길
				tile(-9, -14.5, 4, -30)                        # 그린 (점프로 바로 오거나 왼쪽 길로)
				rails([Vector2(-5, -14.5), Vector2(-5, -4), Vector2(-3, -4)], 0.0, false)
				rails([Vector2(-3, -4), Vector2(-3, -8.5)], 0.0, false)
				rail(-3, -8.5, -3, -11, 0, 1.4)
				rail(3, -8.5, 3, -11, 0, 1.4)
				rails([Vector2(3, -8.5), Vector2(3, 2), Vector2(-9, 2), Vector2(-9, -30), Vector2(4, -30), Vector2(4, -14.5), Vector2(3, -14.5)], 0.0, false)
				put_tee(-1, 0)
				put_cup(0, -25)
				aim(Vector3(0, 0, -25), 20.0)
			"zigzag":
				par = 4
				tile(-3, 2, 3, -10)
				tile(-3, -10, 15, -16)
				tile(9, -16, 15, -28)
				tile(-3, -28, 15, -34)
				rails([Vector2(-3, 2), Vector2(3, 2), Vector2(3, -10), Vector2(15, -10), Vector2(15, -34), Vector2(-3, -34),
					Vector2(-3, -28), Vector2(9, -28), Vector2(9, -16), Vector2(-3, -16)])
				post(6.0, -13.0, 0.5)
				post(12.0, -22.0, 0.5)
				post(4.5, -31.0, 0.5)
				put_tee(0, 0)
				put_cup(0, -31)
				aim(Vector3(0, 0, -13))
				aim(Vector3(12, 0, -13))
				aim(Vector3(12, 0, -31))
				aim(cup)
			"disc":
				par = 3
				tile(-3, 2, 3, -8)
				rails([Vector2(-3, -8), Vector2(-3, 2), Vector2(3, 2), Vector2(3, -8)], 0.0, false)
				spin_disc(0, -13.6, 5.2, 0.0, 0.5)
				tile(-4, -19, 4, -29)
				rails([Vector2(-1.6, -19), Vector2(-4, -19), Vector2(-4, -29), Vector2(4, -29), Vector2(4, -19), Vector2(1.6, -19)], 0.0, false)
				put_tee(0, 0)
				put_cup(0, -25)
				aim(cup)
			"sliders":
				par = 3
				tile(-4, 2, 4, -27)
				rails([Vector2(-4, 2), Vector2(4, 2), Vector2(4, -27), Vector2(-4, -27)])
				slider(-10.0, 4.0, 2.4, 2.8, 0.7, 0.0)
				slider(-17.0, 4.0, 2.4, 2.8, 0.95, 2.0)
				put_tee(0, 0)
				put_cup(0, -23)
				aim(cup)
			"two_tier":
				par = 3
				tile(-3, 2, 3, -12, 3.0)
				rails([Vector2(-1.4, -12), Vector2(-3, -12), Vector2(-3, 2), Vector2(3, 2), Vector2(3, -12), Vector2(1.4, -12)], 3.0, false)
				ramp(-1.4, -12, 1.4, -17, 3.0, 0.0)
				rail(-1.4, -12, -1.4, -17, 0.0, 3.4)
				rail(1.4, -12, 1.4, -17, 0.0, 3.4)
				tile(-5, -12, 5, -29)
				rails([Vector2(-5, -12), Vector2(-5, -29), Vector2(5, -29), Vector2(5, -12)], 0.0, false)
				rail(-5, -12, -1.4, -12)
				rail(1.4, -12, 5, -12)
				put_tee(0, 0, 3.0)
				put_cup(2.0, -24)
				aim(Vector3(0, 3.0, -11.5))
				aim(cup)
			"boost":
				par = 3
				tile(-3, 2, 3, -27)
				tile(-3, -27, 3, -31, 0, "sand")
				tile(-3, -31, 3, -42)
				rails([Vector2(-3, 2), Vector2(3, 2), Vector2(3, -42), Vector2(-3, -42)])
				boost(0, -8, Vector3(0, 0, -1))
				boost(-1.2, -19, Vector3(0, 0, -1))
				boost(1.2, -19, Vector3(0, 0, -1))
				post(0, -14, 0.5)
				post(-1.8, -35, 0.45)
				post(1.8, -35, 0.45)
				put_tee(0, 0)
				put_cup(0, -38.5)
				aim(Vector3(0, 0, -10), 9.0)
				aim(cup)
			"pond":
				par = 3
				tile(-4, 2, 4, -6)
				rails([Vector2(-4, -6), Vector2(-4, 2), Vector2(4, 2), Vector2(4, -6)], 0.0, false)
				tile(-5, -16, 5, -28)                          # 연못 건너편 그린 (사이는 물)
				rails([Vector2(-5, -16), Vector2(-5, -28), Vector2(5, -28), Vector2(5, -16)])   # 앞쪽 턱도 (굴러 돌아와 빠지지 않게)
				put_tee(0, 0)
				put_cup(0, -22)
				aim(Vector3(0, 0, -19), 0.0, 40.0)
				aim(cup)
			"terrace":
				par = 3
				tile(-4, 2, 4, -9)
				tile(-4, -9, 4, -17, 1.7, "grass", 2.7)        # 계단 두 층 — 굴려서는 못 올라가고 띄워 올림 (아래까지 꽉 찬 단)
				tile(-4, -17, 4, -28, 3.4, "grass", 4.4)
				for s in [-4.0, 4.0]:
					rail(s, 2, s, -28, 0, 4.2)
				rail(-4, 2, 4, 2)
				rail(-4, -28, 4, -28, 3.4)
				put_tee(0, 0)
				put_cup(0, -23, 3.4)
				aim(Vector3(0, 1.7, -12.5), 0.0, 45.0)
				aim(Vector3(0, 3.4, -20.5), 0.0, 45.0)
				aim(cup)
			"fences":
				par = 3
				tile(-4, 2, 4, -31)
				rails([Vector2(-4, 2), Vector2(4, 2), Vector2(4, -31), Vector2(-4, -31)])
				hedge(-4, 2.4, -8)                             # 틈이 번갈아 있는 울타리 셋
				hedge(-2.4, 4, -15)
				hedge(-4, 2.4, -22)
				put_tee(0, 0)
				put_cup(0, -27)
				aim(Vector3(0, 0, -11.5), 0.0, 35.0)
				aim(Vector3(0, 0, -18.5), 0.0, 35.0)
				aim(Vector3(0, 0, -24.5), 0.0, 35.0)
				aim(cup)
			"island":
				par = 3
				tile(-3, 2, 3, -4)
				rails([Vector2(-3, -4), Vector2(-3, 2), Vector2(3, 2), Vector2(3, -4)], 0.0, false)
				tile(-4.5, -16, 4.5, -25, 1.0)                 # 하늘에 뜬 작은 섬 (낮은 턱만)
				for q in [[-4.5, -16, 4.5, -16], [4.5, -16, 4.5, -25], [4.5, -25, -4.5, -25], [-4.5, -25, -4.5, -16]]:
					rail(q[0], q[1], q[2], q[3], 1.0, 0.25)
				if not srv():
					var col := MeshInstance3D.new()
					col.mesh = _box_mesh(Vector3(2.0, 8.0, 2.0))
					col.material_override = mat(Color(0.55, 0.4, 0.28))
					add_child(col)
					col.position = Vector3(0, -4.0, -20.5)
				put_tee(0, 0)
				put_cup(0, -20.5, 1.0)
				aim(Vector3(0, 1.0, -19.5), 0.0, 50.0)
				aim(cup)
