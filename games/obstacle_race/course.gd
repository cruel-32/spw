extends RefCounted
## 꽈당 레이스 코스 구간 18가지. 판마다 시드로 몇 개를 골라 이어 붙인다 (race_game.gd)
##
## 모든 구간의 공통 약속
##   - 구간 노드의 위치 = (0, 들어오는 바닥 높이, 구간 시작 z). 안쪽 좌표: x = 옆, y = 위(0 = 바닥 윗면), z = 0 → -length (앞으로)
##   - 움직이는 장애물은 서버 시계 t 만으로 자세가 정해진다 → 위치를 주고받지 않아도 모든 기기에서 같다 (update)
##     (예외: 가짜 문을 뚫는 것만 서버가 알림)
##   - affect(f, t, dt): 이 기기가 직접 움직이는 캐릭터(내 캐릭터·봇)에만 — 맞으면 밀려남, 바람·벨트·점프대
##   - bot_hint(f, t): 봇에게 주는 힌트 {x: 갈 옆 위치, wait: 멈춰 기다림, jump: 점프}
##   - 서버(화면 없음)는 충돌 모양만 만든다

const Toon := preload("res://scripts/world/toon.gd")
const Shapes := preload("res://scripts/world/shapes.gd")

const ENTRY := ["sweep", "doors", "balls", "logs"]
const MIDDLE := ["pendulum", "blink", "conveyor", "cannon", "holes", "discs", "slalom"]
const FINAL := ["steps", "pads", "windmill", "press", "drum", "pulse"]
const KINDS := ENTRY + MIDDLE + FINAL + ["fork"]


## 같은 시드면 서버·클라이언트 모두 같은 순서. 갈림길은 중반 또는 역전 구간에 나온다.
static func route(course_seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = course_seed
	var route_ids := []
	for tier in [ENTRY, MIDDLE, FINAL]:
		var pool: Array = tier.duplicate()
		var count := 3 if tier == MIDDLE else 2
		for i in count:
			route_ids.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	route_ids.insert(3 if rng.randi_range(0, 1) == 0 else 6, "fork")
	return route_ids


const NAMES := {
	"slalom": "지그재그 골목", "pulse": "번쩍 전류문",
	"fork": "두 갈래 하늘길",
	"sweep": "빙글빙글 막대", "pendulum": "흔들 망치 다리", "doors": "가짜 문 찾기", "blink": "깜빡 발판",
	"balls": "굴러오는 공 언덕", "steps": "움직이는 징검다리", "conveyor": "벨트 펀치", "pads": "점프대 섬",
	"discs": "회전 원판", "cannon": "대포 다리",
	"windmill": "누운 풍차", "press": "쿵쿵 프레스", "logs": "통나무 굴리기", "drum": "회전 통 탈출", "holes": "구멍 벽",
}

const C_FLOOR := Color(0.97, 0.7, 0.24)
const C_FLOOR2 := Color(0.32, 0.76, 0.4)
const C_EDGE := Color(0.93, 0.22, 0.52)
const C_HAZ := Color(0.88, 0.1, 0.14)          ## 장애물 — 바닥(노랑·초록)과 확 구분되는 진한 빨강
const C_HAZ2 := Color(0.42, 0.16, 0.86)        ## 장애물 2 — 진한 보라
const C_METAL := Color(0.3, 0.34, 0.44)


static func make(kind: String) -> Section:
	match kind:
		"fork": return Fork.new()
		"slalom": return Slalom.new()
		"pulse": return Pulse.new()
		"sweep": return Sweep.new()
		"pendulum": return Pendulum.new()
		"doors": return Doors.new()
		"blink": return Blink.new()
		"balls": return Balls.new()
		"steps": return Steps.new()
		"conveyor": return Conveyor.new()
		"pads": return Pads.new()
		"discs": return Discs.new()
		"cannon": return Cannon.new()
		"windmill": return Windmill.new()
		"press": return Press.new()
		"logs": return Logs.new()
		"drum": return Drum.new()
		"holes": return HoleWalls.new()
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
	var merge_boxes := true        ## 고정 상자 메시를 재질별로 합침 (상자를 나중에 움직이거나 숨기는 구간은 false)
	var _static_meshes: Array = []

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

	## line = false: 바닥 줄무늬처럼 얇은 장식 (외곽선 없음)
	func mat(c: Color, line: bool = true) -> Material:
		var key := c.to_html() + ("" if line else "_flat")
		if not _mats.has(key):
			# 하늘 위 밝은 조명에서 색이 바래 보여서, 채도는 올리고 밝기는 낮춰 진하게
			var hc := Color.from_hsv(c.h, clampf(c.s * 1.3 + 0.05, 0.0, 1.0), c.v * 0.8, c.a)
			_mats[key] = Toon.make(hc, {"rim_strength": 0.15, "outline": Toon.OUTLINE_PX if line else 0.0,
					"detail": 0.09 if line else 0.0})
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
			mi.mesh = box_mesh(size)
			mi.material_override = mat(c, minf(size.x, minf(size.y, size.z)) >= 0.1)
			if minf(size.x, minf(size.y, size.z)) < 0.25:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF     # 얇은 띠·장식은 그림자 안 만듦
			n.add_child(mi)
			if host == self:
				_static_meshes.append(mi)
		return n

	## 나중에 움직이거나 숨길 상자: 합치기에서 뺀다 (상자 노드를 그대로 돌려줌)
	func keep(n: Node3D) -> Node3D:
		for c in n.get_children():
			_static_meshes.erase(c)
		return n

	## 한 노드(예: 도는 통나무) 아래 같은 재질 메시들을 하나로 합침 (노드째 움직이는 건 괜찮음)
	func merge_children(n: Node3D) -> void:
		if srv() or n == null:
			return
		var groups := {}
		for c in n.get_children():
			var mi := c as MeshInstance3D
			if mi == null or mi.mesh == null or mi.material_override == null or mi.get_child_count() > 0:
				continue
			var key := "%d|%d" % [mi.material_override.get_instance_id(), mi.cast_shadow]
			if not groups.has(key):
				groups[key] = []
			groups[key].append(mi)
		for key in groups:
			var list: Array = groups[key]
			if list.size() < 2:
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for mi: MeshInstance3D in list:
				for si in mi.mesh.get_surface_count():
					st.append_from(mi.mesh, si, mi.transform)
			var out := MeshInstance3D.new()
			out.name = "Merged"
			out.mesh = st.commit()
			out.material_override = list[0].material_override
			out.cast_shadow = list[0].cast_shadow
			n.add_child(out)
			for mi: MeshInstance3D in list:
				n.remove_child(mi)
				mi.free()

	## 다 만든 뒤 (클라이언트): 구간에 바로 붙은 고정 상자들의 메시를 재질별로 하나로 합침 → 그리기 호출 감소
	## 충돌체는 그대로 두고 보이는 메시만 합친다
	func merge_static() -> void:
		if srv() or not merge_boxes or not is_inside_tree():
			return
		var inv := global_transform.affine_inverse()
		var groups := {}
		for mi: MeshInstance3D in _static_meshes:
			if not is_instance_valid(mi) or not mi.is_inside_tree() or not mi.visible:
				continue
			var key := "%d|%d" % [mi.material_override.get_instance_id(), mi.cast_shadow]
			if not groups.has(key):
				groups[key] = []
			groups[key].append(mi)
		for key in groups:
			var list: Array = groups[key]
			if list.size() < 2:
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for mi: MeshInstance3D in list:
				for si in mi.mesh.get_surface_count():
					st.append_from(mi.mesh, si, inv * mi.global_transform)
			var out := MeshInstance3D.new()
			out.name = "Merged"
			out.mesh = st.commit()
			out.material_override = list[0].material_override
			out.cast_shadow = list[0].cast_shadow
			add_child(out)
			for mi: MeshInstance3D in list:
				mi.get_parent().remove_child(mi)
				mi.free()
		_static_meshes.clear()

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

	## 가시 띠 (보이기만 — 밟으면 어지러운 건 affect 에서). 가운데 바닥 높이 c.y, 크기 sz (x, z)
	func spike_strip(c: Vector3, sz: Vector2) -> void:
		if srv():
			return
		box(c + Vector3(0, 0.05, 0), Vector3(sz.x, 0.1, sz.y), Color(0.5, 0.2, 0.25), false)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.22
		cone.height = 0.6
		cone.radial_segments = 8
		cone.rings = 1
		var nx := maxi(int(sz.x / 0.55), 1)
		var nz := maxi(int(sz.y / 0.5), 1)
		for i in nx:
			for j in nz:
				var mi := MeshInstance3D.new()
				mi.mesh = cone
				mi.material_override = mat(Color(0.3, 0.3, 0.38))
				add_child(mi)
				mi.position = c + Vector3(-sz.x * 0.5 + (i + 0.5) * sz.x / nx, 0.4, -sz.y * 0.5 + (j + 0.5) * sz.y / nz)
				_static_meshes.append(mi)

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

	static func box_mesh(s: Vector3) -> Mesh:
		return Shapes.rounded_box(s)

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


# ====================================================================== 빙글빙글 막대
## 넓은 바닥 위 회전축 5개가 지그재그로 서서 서로 맞물리며 반대로 돈다 (톱니처럼 날개가 엇갈려 지나감).
## 축마다 십자 막대 — 낮은 막대(발목, 점프로 넘기) 축과 높은 막대(2.65m, 서 있으면 머리 위로 지나가고 점프하면 맞음) 축이 번갈아
class Sweep extends Section:
	const R := 8.5
	const LOW_Y := 0.45
	const HIGH_Y := 2.65
	const STEP := 12.0
	const N := 5
	var hubs: Array = []           ## [보이는 몸, 가운데, 막대 높이, 방향, 위상]
	var omega := 2.5

	func build() -> void:
		width = 26.0
		omega = rng.randf_range(1.9, 2.3)
		length = R + 1.0 + (N - 1) * STEP + R + 2.0
		floor_box(0, 0, -length, width)
		var prev := Vector3.ZERO
		var prev_ph := 0.0
		for k in N:
			var c := Vector3(-4.5 if k % 2 == 0 else 4.5, 0, -(R + 1.0) - k * STEP)
			var y := LOW_Y if k % 2 == 0 else HIGH_Y
			var dir := 1.0 if k % 2 == 0 else -1.0
			var ph := rng.randf() * TAU
			if k > 0:
				# 맞물림: 앞 축의 날개가 두 축을 잇는 선에 올 때 이 축의 날개는 45° 비켜 있게
				var v := c - prev
				var phi := atan2(-v.z, v.x)
				ph = 2.0 * phi - prev_ph + PI + PI * 0.5
			var root := Node3D.new()
			add_child(root)
			if not srv():
				var mi := MeshInstance3D.new()
				mi.mesh = box_mesh(Vector3(2.0 * R, 0.6, 0.6))
				mi.material_override = mat(C_HAZ if y < 1.0 else C_HAZ2)
				root.add_child(mi)
			box(c + Vector3(0, 1.9, 0), Vector3(1.4, 3.8, 1.4), C_METAL)
			hubs.append([root, c, y, dir, ph])
			prev = c
			prev_ph = ph

	func angle(k: int, t: float) -> float:
		var e: Array = hubs[k]
		return float(e[4]) + float(e[3]) * omega * t

	func update(t: float) -> void:
		for k in hubs.size():
			var e: Array = hubs[k]
			var root: Node3D = e[0]
			root.position = (e[1] as Vector3) + Vector3(0, float(e[2]), 0)
			root.rotation.y = angle(k, t)
			if game.human and not srv() and rising(k, until(k, game.human, t) < 0.15):
				snd("race_whoosh", local(game.human.global_position) + Vector3(0, float(e[2]), 0), 0.0, 14.0)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in hubs.size():
			var e: Array = hubs[k]
			var rel := l - (e[1] as Vector3)
			var r := Vector2(rel.x, rel.z).length()
			if r > R + 0.4 or r < 0.8:
				continue
			var y := float(e[2])
			if y < 1.0 and l.y > y + 0.32:
				continue
			if y > 1.0 and l.y < 0.2:
				continue
			var a := angle(k, t)
			var d := Vector3(cos(a), 0, -sin(a))
			if absf(d.x * rel.z - d.z * rel.x) < 0.85:
				var tan_v := Vector3(rel.z, 0, -rel.x).normalized() * float(e[3])
				tan_v.z = absf(tan_v.z) * 0.5          # 앞으로 날려 보내 지름길이 되지 않게
				hit(f, tan_v * 18.0 + Vector3(0, 7.0, 0), 0.8)
				return

	## 축 k 의 날개가 봇 자리까지 오는 시간
	func until(k: int, f: Fighter, t: float) -> float:
		var e: Array = hubs[k]
		var rel := local(f.global_position) - (e[1] as Vector3)
		var r := Vector2(rel.x, rel.z).length()
		if r < 0.8 or r > R + 0.6:
			return INF
		var phi := atan2(-rel.z, rel.x)
		return wrapf((phi - angle(k, t)) * float(e[3]), 0.0, PI) / omega

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var lo := INF
		var hi := INF
		for k in hubs.size():
			if float(hubs[k][2]) < 1.0:
				lo = minf(lo, until(k, f, t))
			else:
				hi = minf(hi, until(k, f, t))
		return {"x": 0.0, "jump": lo < 0.24 and hi > 0.9}


# ====================================================================== 흔들 망치 다리
## 폭 7m 다리 위로 거대한 망치 6개가 다리를 가로질러 흔들린다. 망치마다 빠르기가 달라 박자를 하나로 못 맞춤
class Pendulum extends Section:
	const PIVOT := 19.0
	const ARM := 16.0
	const HEAD := Vector3(5.0, 4.0, 4.4)   ## 기본 크기 — 망치마다 0.65~1.45배
	var sizes: Array = []
	var zs: Array = []
	var phases: Array = []
	var omegas: Array = []
	var heads: Array = []
	var arms: Array = []

	func build() -> void:
		length = 60.0
		width = 8.0
		floor_box(0, 0, -length, width)
		for k in 6:
			var z := -6.0 - k * 9.4
			zs.append(z)
			phases.append(rng.randf() * TAU)
			var sc := rng.randf_range(0.65, 1.45)
			omegas.append(rng.randf_range(1.2, 2.5 if sc < 1.1 else 1.9))     # 큰 망치는 조금 느리게
			sizes.append(Vector3(HEAD.x * sc, HEAD.y * sc, 3.4))              # 두께는 같게 (지나갈 틈이 있게)
			box(Vector3(0, PIVOT, z), Vector3(14.0, 0.9, 0.9), C_METAL, false)
			box(Vector3(-6.8, PIVOT * 0.5, z), Vector3(0.7, PIVOT, 0.7), C_METAL, false)
			box(Vector3(6.8, PIVOT * 0.5, z), Vector3(0.7, PIVOT, 0.7), C_METAL, false)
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
				hm.mesh = box_mesh(sizes[k])
				hm.material_override = mat(C_HAZ2 if k % 2 == 0 else C_HAZ)
				hd.add_child(hm)
			heads.append(hd)

	func ang(k: int, t: float) -> float:
		return 1.0 * sin(float(omegas[k]) * t + float(phases[k]))

	func head_pos(k: int, t: float) -> Vector3:
		var a := ang(k, t)
		return Vector3(sin(a) * ARM, PIVOT - cos(a) * ARM + maxf((sizes[k] as Vector3).y * 0.5 - 2.6, 0.0), float(zs[k]))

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
			var hs: Vector3 = sizes[k]
			if absf(d.x) < hs.x * 0.5 + 0.5 and absf(d.y) < hs.y * 0.5 + 1.0 and absf(d.z) < hs.z * 0.5 + 0.5:
				var vx := cos(float(omegas[k]) * t + float(phases[k]))       # 흔들리는 방향
				var sx := signf(vx) if absf(vx) > 0.1 else signf(d.x)
				hit(f, Vector3(sx * 24.0, 8.0, 0), 1.0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in heads.size():
			var zone := (sizes[k] as Vector3).z * 0.5 + 0.7
			var dz := l.z - float(zs[k])
			if dz < -zone:
				continue
			if dz <= zone:
				return {"x": 0.0}                # 망치 길 안: 멈추지 말고 빠져나감
			if dz < zone + 2.0:
				var near := false
				var cross := (dz + zone) / 5.5
				var s := 0.0
				while s <= cross + 0.1:           # 지나가는 동안 망치가 다리 위에 오나
					if absf(head_pos(k, t + s).x) < (sizes[k] as Vector3).x * 0.5 + 1.2:
						near = true
					s += 0.1
				return {"x": 0.0, "wait": near}
			return {"x": 0.0}
		return {"x": 0.0}


# ====================================================================== 가짜 문 찾기
## 문 6개짜리 벽 5줄. 진짜 문은 줄마다 3·2·2·1·1개만 부딪히면 뚫리고, 가짜 문은 막혀 있어 튕겨 나옴
class Doors extends Section:
	const WALLS := 5
	const N := 6
	const DW := 4.0
	const REAL := [3, 2, 2, 1, 1]
	var wall_z: Array = []
	var real := {}                 ## 문 번호 -> true (진짜)
	var broken := {}
	var doors := {}

	func build() -> void:
		length = 56.0
		width = N * DW
		floor_box(0, 0, -length, width + 0.6)
		for w in WALLS:
			var z := -6.0 - w * 10.2
			wall_z.append(z)
			var picks := range(N)
			for i in range(N - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp = picks[i]
				picks[i] = picks[j]
				picks[j] = tmp
			for r in int(REAL[w]):
				real[w * N + int(picks[r])] = true
			box(Vector3(0, 5.0, z), Vector3(width + 0.6, 1.2, 0.7), C_METAL, false)
			for i in N:
				var x := -width * 0.5 + (i + 0.5) * DW
				doors[w * N + i] = keep(box(Vector3(x, 2.2, z), Vector3(DW - 0.2, 4.4, 0.6), C_FLOOR2 if (i + w) % 2 == 0 else C_EDGE))
				box(Vector3(-width * 0.5 + i * DW, 2.5, z), Vector3(0.25, 5.0, 0.8), C_METAL, false)
			box(Vector3(width * 0.5, 2.5, z), Vector3(0.25, 5.0, 0.8), C_METAL, false)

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
## 구멍 위 6×9 발판이 주기마다 사라졌다 나타난다 (사라지기 전에 깜빡). 줄마다 높이가 달라(1.4m 계단) 점프로 오르내림
class Blink extends Section:
	const COLS := 6
	const ROWS := 9
	const TS := 3.96
	const SP := 4.0
	const ON := 0.72
	const STEP_H := 1.7
	var tiles: Array = []
	var hs: Array = []             ## 줄 높이
	var period := 3.0

	func build() -> void:
		length = 3.0 + ROWS * SP + 3.0
		width = COLS * SP
		floor_box(0, 0, -3.0, width)
		period = rng.randf_range(2.8, 3.2)
		var h := 0.0
		for r in ROWS:
			var u := rng.randf()
			if r == 0:
				h = STEP_H if u < 0.5 else 0.0
			elif u < 0.5 and h < STEP_H * 3.0:
				h += STEP_H
			elif u < 0.75 and h > 0.0:
				h -= STEP_H
			hs.append(h)
		rise = float(hs[ROWS - 1])
		floor_box(0, -length + 3.0, -length, width, rise)
		for r in ROWS:
			for c in COLS:
				var x := -width * 0.5 + (c + 0.5) * SP
				var z := -3.0 - (r + 0.5) * SP
				var b := keep(box(Vector3(x, float(hs[r]) - 0.4, z), Vector3(TS, 0.8, TS), C_FLOOR2 if (r + c) % 2 == 0 else C_FLOOR))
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
		var cur := int(floor((-l.z - 3.0) / SP))
		var r := clampi(cur + 1, 0, ROWS - 1)
		var best := 0
		var best_v := -1.0
		for c in COLS:
			var u := solid_u(r * COLS + c, t)
			var left := (ON - u) * period if u < ON else -1.0
			var v := left - absf(c - (l.x + width * 0.5) / SP + 0.5) * 0.3
			if v > best_v:
				best_v = v
				best = c
		var to_edge := l.z - (-3.0 - r * SP)
		var up := float(hs[r]) - l.y > 0.4
		var jump := f.is_on_floor() and up and to_edge < 1.4 and to_edge > 0.0 and best_v > 0.5
		return {"x": col_x(best), "wait": best_v < 0.5, "jump": jump}


# ====================================================================== 굴러오는 공 언덕
## 40m 오르막 위에서 거대한 공(반지름 2.4m)이 줄줄이 굴러 내려온다. 맞으면 언덕 아래로 크게 밀림
class Balls extends Section:
	const SLOPE := 46.0
	const R_ := 2.8
	const SPEED := 13.0
	const LANES := 6
	const LSP := 3.7
	var interval := 0.8
	var balls: Array = []

	func build() -> void:
		length = SLOPE + 6.0
		rise = 8.0
		width = 23.0
		interval = rng.randf_range(0.7, 0.85)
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


# ====================================================================== 벨트 펀치
## 벨트 여러 토막이 제각각 — 앞으로·뒤로·왼쪽·오른쪽, 길이·빠르기도 다름. 양옆에서 높이 5m 펀치(점프로 못 넘음)가
## 가운데 너머까지 튀어나온다 (난간 없음 — 옆으로 흐르는 벨트에선 버티지 않으면 떨어짐)
class Conveyor extends Section:
	const REACH := 10.0
	const PL := 11.0
	var segs: Array = []           ## [z 시작, z 끝, 방향, 빠르기, 줄무늬들]
	var punches: Array = []
	var period := 2.2

	func build() -> void:
		width = 14.0
		period = rng.randf_range(2.0, 2.5)
		var z := 0.0
		var last := -1
		while z > -54.0:
			var ln := rng.randf_range(5.0, 11.0)
			var kind := rng.randi_range(0, 4)
			if kind == last:
				kind = (kind + 1 + rng.randi_range(0, 3)) % 5
			last = kind
			var dir: Vector3 = [Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(1, 0, 0)][kind]
			var sp := rng.randf_range(2.8, 3.6) if dir.z > 0.0 else (rng.randf_range(4.0, 5.5) if dir.z < 0.0 else rng.randf_range(2.4, 3.4))
			var col := Color(0.32, 0.34, 0.4) if dir.z > 0.0 else (Color(0.28, 0.42, 0.36) if dir.z < 0.0 else Color(0.42, 0.32, 0.4))
			floor_box(0, z, z - ln, width, 0.0, col)
			var st: Array = []
			if not srv():
				var span := ln if dir.x == 0.0 else width
				for i in int(span / 2.5):
					if dir.x == 0.0:
						st.append(keep(box(Vector3(0, 0.02, z), Vector3(width - 0.4, 0.04, 0.45), Color(0.98, 0.85, 0.3), false)))
					else:
						st.append(keep(box(Vector3(0, 0.02, z - ln * 0.5), Vector3(0.45, 0.04, ln - 0.3), Color(0.98, 0.85, 0.3), false)))
			segs.append([z, z - ln, dir, sp, st])
			z -= ln
		length = -z
		var n := int(length / 8.6)
		for k in n:
			var side := -1.0 if k % 2 == 0 else 1.0
			var pz := -5.0 - k * 8.6
			box(Vector3(side * (width * 0.5 + 6.0), 2.7, pz), Vector3(10.0, 5.8, 3.2), C_METAL, false)
			var b := ghost(Vector3(PL, 5.0, 2.4), C_HAZ)
			punches.append([b, pz, side, rng.randf()])

	func ext(k: int, t: float) -> Array:
		var u := fposmod(t / period + float(punches[k][3]), 1.0)
		if u < 0.07:
			return [u / 0.07, true]
		if u < 0.24:
			return [1.0, false]
		if u < 0.38:
			return [1.0 - (u - 0.24) / 0.14, false]
		return [0.0, false]

	func face(k: int, t: float) -> float:
		return float(punches[k][2]) * (width * 0.5 + 0.2 - float(ext(k, t)[0]) * REACH)

	func update(t: float) -> void:
		for k in punches.size():
			var e: Array = punches[k]
			var side := float(e[2])
			(e[0] as Node3D).position = Vector3(face(k, t) + side * PL * 0.5, 2.5, float(e[1]))
			if rising(k, bool(ext(k, t)[1])):
				snd("race_punch", Vector3(face(k, t), 1.5, float(e[1])), 3.0, 24.0)
		for s in segs:
			var st: Array = s[4]
			var dir: Vector3 = s[2]
			var zf := float(s[0])
			var ln := zf - float(s[1])
			for i in st.size():
				var n: Node3D = st[i]
				if dir.x == 0.0:
					var u := fposmod(i * 2.5 + t * float(s[3]), ln)
					n.position.z = (float(s[1]) + u) if dir.z > 0.0 else (zf - u)
				else:
					var u := fposmod(i * 2.5 + t * float(s[3]), width - 0.6)
					n.position.x = (-width * 0.5 + 0.3 + u) if dir.x > 0.0 else (width * 0.5 - 0.3 - u)

	func seg_at(z: float) -> Array:
		for s in segs:
			if z <= float(s[0]) and z >= float(s[1]):
				return s
		return []

	func affect(f: Fighter, t: float, dt: float) -> void:
		var l := local(f.global_position)
		if f.is_on_floor() and absf(l.x) < width * 0.5 and l.y < 0.5:
			var s := seg_at(l.z)
			if not s.is_empty():
				f.global_position += (s[2] as Vector3) * float(s[3]) * dt
		for k in punches.size():
			var e: Array = punches[k]
			var ex: Array = ext(k, t)
			if not bool(ex[1]) and float(ex[0]) < 0.3:
				continue
			var side := float(e[2])
			if absf(l.z - float(e[1])) < 1.6 and l.y < 5.0 and (l.x - face(k, t)) * side > -0.6:
				hit(f, Vector3(-side * 22.0, 7.0, 0), 1.0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var s := seg_at(l.z)
		var lean := 0.0
		if not s.is_empty():
			lean = -(s[2] as Vector3).x * 3.0          # 옆으로 흐르면 거슬러 붙음
		for k in punches.size():
			var dz := l.z - float(punches[k][1])
			if dz > -1.7 and dz < 6.0:
				var side := float(punches[k][2])
				var u := fposmod(t / period + float(punches[k][3]), 1.0)
				var cross := (dz + 1.7) / 4.5
				var safe := u >= 0.36 and (1.0 - u) * period > cross
				return {"x": -side * 1.5 + lean * 0.5, "wait": dz > 1.6 and dz < 2.6 and not safe}
		return {"x": lean}


# ====================================================================== 점프대 섬
## 2칸 × 3줄 섬이 높이가 제각각(1.7m 단위). 섬마다 점프대가 8방향 중 0~2개 — 앞으로만 가는 게 아니라 옆·뒤로 보내는 것도,
## 점프대가 아예 없는 섬도 있다(옆 섬으로 걸어·점프해 건너가야 함). 어느 길로 가야 결승에 닿는지 고르는 게 승부
class Pads extends Section:
	const COLS := [-7.5, 7.5]
	const ROWS := 3
	const ZS := 13.0
	const IS := 7.0
	const ENTRY := 4.0
	var isl := {}                  ## 섬 번호(r*2+c) -> 윗면 가운데
	var pads: Array = []           ## [점프대 위치, 날아갈 곳, 날아갈 섬 번호(-1 출구)]
	var dist := {}                 ## 섬 번호 -> 출구까지 점프대 몇 번 (봇)
	var aim := {}
	var flying := {}               ## 점프대로 날아가는 중 (조작으로 방향을 못 틀게 — 화살표 쪽으로 정확히)
	var exit_z := 0.0

	func lock_move(f: Fighter) -> bool:
		if not flying.has(f.slot):
			return false
		if f.is_on_floor() and Time.get_ticks_msec() - int(flying[f.slot]) > 250:
			flying.erase(f.slot)
			return false
		return true

	func build() -> void:
		width = 30.0
		floor_box(0, 0, -ENTRY, 26.0)
		for r in ROWS:
			for c in 2:
				var h := float(rng.randi_range(0, 3)) * 1.7
				var p := Vector3(float(COLS[c]) + rng.randf_range(-1.5, 1.5), h, -ENTRY - 8.0 - r * ZS)
				isl[r * 2 + c] = p
				floor_box(p.x, p.z + IS * 0.5, p.z - IS * 0.5, IS, h, C_FLOOR2 if (r + c) % 2 == 0 else C_FLOOR)
				if h > 0.5 and not srv():
					box(p + Vector3(0, -h * 0.5 - 1.0, 0), Vector3(IS - 1.0, h + 1.0, IS - 1.0), Color(0.55, 0.75, 0.9), false)
		rise = 3.4 if rng.randf() < 0.5 else 1.7
		exit_z = -ENTRY - 8.0 - (ROWS - 1) * ZS - 14.0
		length = -exit_z + 4.0
		floor_box(0, exit_z + 4.0, -length, 26.0, rise)
		# 점프대 고르기: 출구까지 길이 생길 때까지 다시 뽑음 (같은 시드 → 모든 기기 같음)
		var plan := {}
		var ok := false
		for tries in 40:
			plan = _plan()
			if _solve(plan):
				ok = true
				break
		if not ok:                     # 그래도 안 되면 앞으로 가는 점프대를 하나씩 보탬
			for key in plan.keys():
				var r := int(key) / 2
				var fw: int = -1 if r == ROWS - 1 else int(key) + 2   # 바로 앞 섬
				if not (plan[key] as Array).has(fw):
					(plan[key] as Array).append(fw)
			_solve(plan)
		for c in 2:
			_pad(Vector3(float(isl[c].x), 0, -ENTRY + 1.7), isl[c], c)
		for key in plan.keys():
			var p: Vector3 = isl[key]
			for tk in plan[key]:
				var tgt: Vector3 = Vector3(p.x, rise, exit_z) if int(tk) < 0 else isl[int(tk)]
				var d := Vector3(tgt.x - p.x, 0, tgt.z - p.z).normalized()
				_pad(p + d * 1.9, tgt, int(tk))

	## 섬마다 날아갈 섬 0~2개 (8방향 이웃 중, 마지막 줄은 출구도)
	func _plan() -> Dictionary:
		var plan := {}
		for key in isl.keys():
			var r := int(key) / 2
			var c := int(key) % 2
			var cand: Array = []
			for dr in [-1, 0, 1]:
				for dc in [-1, 0, 1]:
					if dr == 0 and dc == 0:
						continue
					var rr: int = r + dr
					var cc: int = c + dc
					if rr >= 0 and rr < ROWS and cc >= 0 and cc < 2:
						cand.append(rr * 2 + cc)
			if r == ROWS - 1:
				cand.append(-1)
			# 대각선은 자주 나오게 (무게 3), 출구 2, 나머지 1
			var bag: Array = []
			for tk in cand:
				var w := 2 if int(tk) < 0 else (3 if int(tk) >= 0 and (int(tk) / 2) != r and (int(tk) % 2) != c else 1)
				for i in w:
					bag.append(tk)
			var n: int = [1, 1, 2, 2, 2][rng.randi_range(0, 4)]
			var picks: Array = []
			for i in 6:
				if picks.size() >= n:
					break
				var tk = bag[rng.randi_range(0, bag.size() - 1)]
				if not picks.has(tk):
					picks.append(tk)
			plan[key] = picks
		return plan

	## 출구까지 점프대 몇 번 (섬 사이는 걸어서 못 건넘). 첫 줄 섬 둘 다 닿아야 true
	func _solve(plan: Dictionary) -> bool:
		dist.clear()
		var changed := true
		while changed:
			changed = false
			for key in plan.keys():
				var best := INF
				for tk in plan[key]:
					var dd: float = 0.0 if int(tk) < 0 else float(dist.get(int(tk), INF))
					best = minf(best, dd + 1.0)
				if best < float(dist.get(key, INF)):
					dist[key] = best
					changed = true
		return dist.has(0) and dist.has(1)

	func _pad(p: Vector3, tgt: Vector3, tk: int) -> void:
		pads.append([p, tgt, tk])
		if srv():
			return
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.2
		cm.bottom_radius = 1.3
		cm.height = 0.2
		mi.mesh = cm
		var back := tgt.z > p.z + 1.0
		var side := absf(tgt.z - p.z) < 1.0
		mi.material_override = mat(Color(1.0, 0.45, 0.3) if back else (Color(0.55, 0.8, 1.0) if side else Color(1.0, 0.85, 0.2)))
		add_child(mi)
		mi.position = p + Vector3(0, 0.1, 0)
		var yaw := Node3D.new()
		add_child(yaw)
		yaw.position = p + Vector3(0, 0.32, 0)
		var d := Vector3(tgt.x - p.x, 0, tgt.z - p.z)
		yaw.rotation.y = atan2(-d.x, -d.z)
		var ar := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(1.6, 1.4, 0.18)
		ar.mesh = pm
		ar.material_override = mat(Color(0.12, 0.12, 0.2))
		ar.rotation.x = -PI * 0.5
		yaw.add_child(ar)

	func affect(f: Fighter, _t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for e in pads:
			var p: Vector3 = e[0]
			if Vector2(l.x - p.x, l.z - p.z).length() < 1.25 and absf(l.y - p.y) < 0.4 and f.velocity.y < 3.0:
				var tgt: Vector3 = e[1]
				var dh := tgt.y - p.y
				var hgt := maxf(dh, 0.0) + 3.6
				var g := f.gravity
				var vy := sqrt(2.0 * g * hgt)
				var tt := vy / g + sqrt(2.0 * maxf(hgt - dh, 0.1) / g)
				var dd := Vector2(tgt.x - l.x, tgt.z - l.z).length()
				var k := dd * 4.5 / (1.0 - exp(-4.5 * tt))
				f.velocity.y = vy
				f.knock = Vector3(tgt.x - l.x, 0, tgt.z - l.z).normalized() * k
				f.control_vel = Vector3.ZERO
				aim[f.slot] = tgt
				flying[f.slot] = Time.get_ticks_msec()
				if not srv():
					Sfx.play_at("race_boing", f.global_position, f, 2.0)
				return

	func island_at(l: Vector3) -> int:
		for key in isl.keys():
			var p: Vector3 = isl[key]
			if absf(p.x - l.x) < IS * 0.5 + 0.3 and absf(p.z - l.z) < IS * 0.5 + 0.3 and absf(p.y - l.y) < 0.7:
				return int(key)
		return -2

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var l := local(f.global_position)
		if not f.is_on_floor():
			if aim.has(f.slot):
				var a: Vector3 = aim[f.slot]
				return {"x": a.x, "tz": a.z}
			return {"x": l.x, "tz": l.z}
		if l.z < exit_z + 4.5:
			return {"x": 0.0}
		var here := -1 if l.z > -ENTRY - 0.3 else island_at(l)
		if here == -2:
			return {"x": l.x}
		# 출구까지 가장 가까운 점프대 (같은 줄 옆 섬으로 걸어가는 게 낫다면 그쪽)
		var best: Array = []
		for e in pads:
			var p: Vector3 = e[0]
			var mine := (here == -1 and p.z > -ENTRY) or (here >= 0 and absf(p.x - (isl[here] as Vector3).x) < IS * 0.5 and absf(p.z - (isl[here] as Vector3).z) < IS * 0.5)
			if not mine:
				continue
			var tk := int(e[2])
			var score := (0.0 if tk < 0 else float(dist.get(tk, 99.0))) + absf(p.x - l.x) * 0.02
			if best.is_empty() or score < float(best[1]):
				best = [p, score]
		if best.is_empty():
			return {"x": l.x}
		var bp: Vector3 = best[0]
		return {"x": bp.x, "tz": bp.z}


# ====================================================================== 회전 원판
## 높이가 다른(1.4m 계단) 원판 다섯 개가 천천히 돌고, 가운데 기둥에 달린 판(날개)이 빠르게 반대로 돌며 쓸어 냄 — 맞으면 날아감, 점프로 넘기
class Discs extends Section:
	const R := 7.0
	const STEP := 14.4
	const BOARD_TOP := 1.35
	var discs: Array = []          ## [몸, 가운데, 방향]
	var arms: Array = []           ## [보이는 몸, 가운데, 방향, 위상, 빠르기]
	var hs: Array = []
	var omega_d := 0.6

	func build() -> void:
		width = 2.0 * R
		length = 0.5 + 4.0 * STEP + 2.0 * R + 3.0
		omega_d = rng.randf_range(0.5, 0.7)
		var h := 0.0
		for k in 5:
			var u := rng.randf()
			if k == 0:
				h = 1.7 if u < 0.5 else 0.0
			elif u < 0.55 and h < 5.1:
				h += 1.7
			elif u < 0.85 and h > 0.0:
				h -= 1.7
			elif h < 5.1:
				h += 1.7
			hs.append(h)
		rise = float(hs[4])
		floor_box(0, -length + 3.2, -length, 10, rise)
		for k in 5:
			var c := Vector3(0, float(hs[k]), -0.5 - R - k * STEP)
			var cm: CylinderMesh = null
			if not srv():
				cm = CylinderMesh.new()
				cm.top_radius = R
				cm.bottom_radius = R
				cm.height = 0.8
			var b := mover(disc_shape(R, 0.8), cm, C_FLOOR2 if k % 2 == 0 else C_FLOOR)
			var dir := 1.0 if k % 2 == 0 else -1.0
			discs.append([b, c, dir])
			box(c + Vector3(0, 1.8, 0), Vector3(1.2, 3.6, 1.2), C_METAL)
			var root := Node3D.new()
			add_child(root)
			if not srv():
				var mi := MeshInstance3D.new()
				mi.mesh = box_mesh(Vector3(2.0 * R - 0.8, BOARD_TOP - 0.25, 0.4))
				mi.material_override = mat(C_HAZ)
				mi.position.y = (BOARD_TOP + 0.25) * 0.5
				root.add_child(mi)
				var rod := MeshInstance3D.new()
				rod.mesh = box_mesh(Vector3(2.0 * R - 0.8, 0.2, 0.2))
				rod.material_override = mat(C_METAL)
				rod.position.y = BOARD_TOP + 0.1
				root.add_child(rod)
			arms.append([root, c, -dir, rng.randf() * TAU, rng.randf_range(1.9, 2.4)])

	func arm_angle(k: int, t: float) -> float:
		var e: Array = arms[k]
		return float(e[3]) + float(e[2]) * float(e[4]) * t

	func update(t: float) -> void:
		for k in discs.size():
			var b: Node3D = discs[k][0]
			b.position = (discs[k][1] as Vector3) + Vector3(0, -0.4, 0)
			b.rotation.y = float(discs[k][2]) * omega_d * t
			var a: Node3D = arms[k][0]
			a.position = arms[k][1]
			a.rotation.y = arm_angle(k, t)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in arms.size():
			var e: Array = arms[k]
			var rel := l - (e[1] as Vector3)
			if rel.y > BOARD_TOP - 0.05 or rel.y < -0.5:
				continue
			var r := Vector2(rel.x, rel.z).length()
			if r > R or r < 0.7:
				continue
			var a := arm_angle(k, t)
			var d := Vector3(cos(a), 0, -sin(a))
			if absf(d.x * rel.z - d.z * rel.x) < 0.75:
				var tan_v := Vector3(rel.z, 0, -rel.x).normalized() * float(e[2])
				tan_v.z = absf(tan_v.z)          # 앞으로 날려 보내 지름길이 되지 않게
				hit(f, tan_v * 24.0 + Vector3(0, 10.0, 0), 0.9)
				snd("race_punch", rel + (e[1] as Vector3), 0.0, 18.0)

	func until(k: int, f: Fighter, t: float) -> float:
		var e: Array = arms[k]
		var rel := local(f.global_position) - (e[1] as Vector3)
		var r := Vector2(rel.x, rel.z).length()
		if r < 0.7 or r > R + 0.5 or absf(rel.y) > 1.0:
			return INF
		var phi := atan2(-rel.z, rel.x)
		return wrapf((phi - arm_angle(k, t)) * float(e[2]), 0.0, PI) / float(e[4])

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var soon := INF
		for k in arms.size():
			soon = minf(soon, until(k, f, t))
		var jump := soon < 0.22
		# 다음 판이 더 높으면 가장자리에서 점프
		for k in discs.size():
			var c: Vector3 = discs[k][1]
			if absf(l.z - c.z) <= R + 0.3:
				var edge := l.z - (c.z - R)
				var nh := rise if k == discs.size() - 1 else float(hs[k + 1])
				if nh - l.y > 0.4 and edge < 1.5 and absf(l.x) < 2.5:
					jump = true
				break
		return {"x": 0.0, "jump": jump and f.is_on_floor()}


# ====================================================================== 대포 다리
## 두 줄 다리가 토막마다 높이가 다르다(1.4m 계단) — 높은 길·낮은 길을 오르내림. 군데군데 가시(밟으면 어지러움).
## 양쪽 대포 10문이 번갈아 가로질러 쏨 — 높은 쪽 토막 높이에 맞춰 쏘므로 낮은 길은 머리 위로 지나가기도
class Cannon extends Section:
	const SEG := 5.0
	const NSEG := 10
	const SPEED := 18.0
	const R_ := 1.0
	var hl: Array = []             ## [왼쪽 높이들, 오른쪽 높이들]
	var spikes: Array = []         ## [x0, x1, z0, z1, 높이]
	var guns: Array = []
	var period := 1.5
	var shots: Array = []

	func build() -> void:
		width = 14.0
		length = 3.0 + NSEG * SEG + 3.0
		period = rng.randf_range(1.3, 1.7)
		floor_box(0, 0, -3.0, width)
		hl = [[], []]
		for lane in 2:
			var h := 0.0
			for k in NSEG:
				var u := rng.randf()
				if u < 0.4 and h < 5.1:
					h += 1.7
				elif u < 0.7 and h > 0.0:
					h -= 1.7
				hl[lane].append(h)
		# 끝 토막은 두 줄 같은 높이 (나가는 바닥)
		rise = float(hl[0][NSEG - 1])
		if absf(float(hl[1][NSEG - 2]) - rise) > 1.7:
			hl[1][NSEG - 2] = rise
		hl[1][NSEG - 1] = rise
		floor_box(0, -length + 3.0, -length, width, rise)
		for lane in 2:
			var x := -3.5 if lane == 0 else 3.5
			for k in NSEG:
				var h := float(hl[lane][k])
				var z0 := -3.0 - k * SEG
				box(Vector3(x, (h - 3.0) * 0.5, z0 - SEG * 0.5), Vector3(7.0, h + 3.0, SEG), C_FLOOR if (k + lane) % 2 == 0 else C_FLOOR2)
				if k > 0 and k < NSEG - 1 and rng.randf() < 0.3:
					var sz := z0 - rng.randf_range(1.6, SEG - 1.6)
					spikes.append([x - 3.4, x + 3.4, sz + 0.5, sz - 0.5, h])
					spike_strip(Vector3(x, h, sz), Vector2(6.8, 1.0))
		for k in NSEG:
			var z := -3.0 - (k + 0.5) * SEG
			var side := -1.0 if k % 2 == 0 else 1.0
			var top := maxf(float(hl[0][k]), float(hl[1][k]))
			var y := top + (0.75 if k % 3 == 2 else 1.5)
			guns.append([z, rng.randf(), side, y])
			box(Vector3(side * (width * 0.5 + 2.4), y - 0.5, z), Vector3(1.8, 1.6, 1.8), C_METAL)
			box(Vector3(side * (width * 0.5 + 2.4), (y - 1.3 - 4.0) * 0.5, z), Vector3(1.0, y - 1.3 + 4.0, 1.0), C_METAL, false)
			if not srv():
				var barrel := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.75
				cm.bottom_radius = 0.9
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

	func lane_h(x: float, z: float) -> float:
		var k := clampi(int(floor((-z - 3.0) / SEG)), 0, NSEG - 1)
		if z > -3.0:
			return 0.0
		return float(hl[0 if x < 0.0 else 1][k])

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
				snd("race_cannon", Vector3(float(guns[k][2]) * (width * 0.5 + 1.6), float(guns[k][3]), float(guns[k][0])), 0.0, 26.0)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in guns.size():
			var p = shot_pos(k, t)
			if p == null:
				continue
			var q: Vector3 = p
			if absf(q.x - l.x) < R_ + 0.5 and absf(q.z - l.z) < R_ + 0.5 and q.y > l.y - R_ and q.y < l.y + 2.1 + R_:
				hit(f, Vector3(-float(guns[k][2]) * 22.0, 7.0, 0), 1.0)
		for s in spikes:
			if l.x > float(s[0]) and l.x < float(s[1]) and l.z < float(s[2]) and l.z > float(s[3]) and l.y < float(s[4]) + 0.5:
				hit(f, Vector3(0, 6.0, 5.0), 1.6)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var lx := -3.5 if f.slot % 2 == 0 else 3.5
		var on := f.is_on_floor()
		var jump := false
		# 바로 앞 토막이 더 높으면 / 가시가 바로 앞이면 점프
		var ahead := lane_h(lx, l.z - 1.3)
		if ahead - l.y > 0.4:
			jump = true
		for s in spikes:
			if l.x > float(s[0]) and l.x < float(s[1]) and l.z - float(s[2]) > 0.2 and l.z - float(s[2]) < 1.5:
				jump = true
		var wait := false
		for k in guns.size():
			var dz := l.z - float(guns[k][0])
			if dz > -0.8 and dz < 3.0:
				var low := float(guns[k][3]) - lane_h(lx, l.z) < 1.0
				for s in 5:
					var p = shot_pos(k, t + s * 0.15)
					if p != null and absf((p as Vector3).x - l.x) < 2.6 and (p as Vector3).y < l.y + 2.6:
						if low and s <= 1 and absf(dz) < 1.0:
							jump = true
						elif not low and dz > 0.6:
							wait = true
				break
		return {"x": lx, "jump": jump and on, "wait": wait and not jump}


# ====================================================================== 누운 풍차
## 거대한 풍차 셋이 누워서(날개가 바닥과 나란히) 양쪽에서 엇갈려 돈다. 도는 날개 위에 올라타 점프로 다음 풍차로 건너감
class Windmill extends Section:
	const BLADES := 6
	const HS := [0.0, 1.7, 0.0]
	var rotors: Array = []         ## [몸, 중심, 방향, 위상, 빠르기, 반지름]

	func build() -> void:
		width = 34.0
		floor_box(0, 0, -3.0, 10)
		var d0 := 1.0 if rng.randf() < 0.5 else -1.0
		var prev := Vector3.ZERO
		var prev_r := 0.0
		for k in 3:
			# 풍차마다 크기(반지름 10~16m)·빠르기(0.3~0.75)가 다름. 이웃 날개 끝이 4.5m 겹치게 배치
			var R := rng.randf_range(10.0, 16.0)
			var HUB := R * 0.34
			var BW := R * 0.3
			var c := Vector3(-5.0 if k % 2 == 0 else 5.0, float(HS[k]), -3.0 - R + 2.0)
			if k > 0:
				var d := prev_r + R - 4.5
				c.z = prev.z - sqrt(maxf(d * d - 100.0, 4.0))
			var b := AnimatableBody3D.new()
			b.sync_to_physics = false
			b.collision_layer = 1
			b.collision_mask = 0
			add_child(b)
			# 가운데 둥근 판 + 날개 네 장 (윗면 = 높이 0)
			var hub := CollisionShape3D.new()
			hub.shape = disc_shape(HUB, 0.74)
			hub.position.y = -0.33
			b.add_child(hub)
			for w in BLADES:
				var a := w * TAU / BLADES
				var bl := CollisionShape3D.new()
				# 날개끼리·가운데 판과 겹치는 면이 같은 높이면 깜빡거림 → 날개마다 살짝 다른 높이, 가운데 판이 제일 위
				var bl_len := R - HUB * 0.7
				var bl_mid := HUB * 0.7 + bl_len * 0.5
				bl.shape = box_shape(Vector3(bl_len, 0.7, BW))
				bl.position = Vector3(cos(a) * bl_mid, -0.36 - w * 0.006, -sin(a) * bl_mid)
				bl.rotation.y = a
				b.add_child(bl)
				if not srv():
					var mi := MeshInstance3D.new()
					mi.mesh = box_mesh(Vector3(bl_len, 0.7, BW))
					mi.material_override = mat(C_FLOOR2 if w % 2 == 0 else C_FLOOR)
					mi.position = bl.position
					mi.rotation.y = a
					b.add_child(mi)
			if not srv():
				var hm := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = HUB
				cm.bottom_radius = HUB
				cm.height = 0.74
				hm.mesh = cm
				hm.material_override = mat(C_EDGE)
				hm.position.y = -0.33
				b.add_child(hm)
				# 아래로 내려가는 기둥 (보이기만)
				box(c + Vector3(0, -12.0, 0), Vector3(1.6, 22.0, 1.6), C_METAL, false)
			rotors.append([b, c, d0 * (1.0 if k % 2 == 0 else -1.0), rng.randf() * TAU, rng.randf_range(0.3, 0.75), R])
			prev = c
			prev_r = R
		var last: Vector3 = rotors[2][1]
		length = -(last.z - prev_r + 2.0) + 3.0
		floor_box(0, -length + 3.0, -length, 10)

	func update(t: float) -> void:
		for e in rotors:
			var b: Node3D = e[0]
			b.position = e[1]
			b.rotation.y = float(e[3]) + float(e[2]) * float(e[4]) * t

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


# ====================================================================== 움직이는 징검다리
## 구멍 위 두 줄 지그재그 발판. 높낮이가 제각각이고 발판마다 움직임이 다르다 —
## 가만히 / 위아래 / 좌우 / 대각선(↗) / 반대 대각선(↖) / 앞뒤 / 빙글(원). 가만히·위아래는 둥근 기둥, 나머지는 떠 있는 판.
## 움직이는 발판은 위에 서면 같이 움직임 (예전 '움직이는 발판' + '징검다리 기둥' 을 합침)
class Steps extends Section:
	const MOVES := ["still", "up", "side", "diag", "anti", "fwd", "circle"]
	const PLATE := Vector3(3.8, 0.7, 3.8)
	var steps: Array = []		  ## [몸, 가운데 윗면, 움직임, 위상, 줄(-1 왼쪽 / 1 오른쪽), 반지름(판이면 0)]
	var omega := 1.5

	func _move_list(n: int) -> Array:
		var list: Array = MOVES.duplicate() + MOVES.duplicate()		  # 일곱 가지가 적어도 두 번씩
		while list.size() < n:
			list.append(["still", "up", "side", "diag", "anti"][rng.randi_range(0, 4)])
		for i in range(list.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = list[i]
			list[i] = list[j]
			list[j] = tmp
		# 같은 줄에서 앞뒤로 움직이는 발판이 연달아 오지 않게 (서로 겹침)
		for i in range(2, list.size()):
			if list[i] in ["fwd", "circle"] and list[i - 2] in ["fwd", "circle"]:
				for j in range(i + 1, list.size()):
					if not (list[j] in ["fwd", "circle"]):
						var tmp = list[i]
						list[i] = list[j]
						list[j] = tmp
						break
		return list

	func build() -> void:
		width = 14.0
		omega = rng.randf_range(1.35, 1.65)
		floor_box(0, 0, -3.0, 14)
		var moves := _move_list(20)
		var z := -3.0
		var y := 0.0
		for n in 20:				  # 두 줄 (왼쪽·오른쪽), 줄마다 10개
			var k := n / 2
			var lane := -1.0 if n % 2 == 0 else 1.0
			if n % 2 == 0:
				z -= rng.randf_range(4.7, 5.1)
				y = clampf(y + rng.randf_range(-1.0, 1.4), -1.0, 4.0)
			var mv: String = moves[n]
			var x := lane * 3.6
			if mv in ["still", "up", "fwd"]:
				x += rng.randf_range(-0.9, 0.9) * (1.0 if k % 2 == 0 else -1.0)
			var top := Vector3(x, y + (rng.randf_range(-0.4, 0.4) if lane > 0 else 0.0), z)
			var body: Node3D
			var r := 0.0
			if mv in ["still", "up"]:
				r = rng.randf_range(1.8, 2.1)
				var cm: CylinderMesh = null
				if not srv():
					cm = CylinderMesh.new()
					cm.top_radius = r
					cm.bottom_radius = r * 0.85
					cm.height = 3.0
				body = mover(disc_shape(r, 3.0), cm, (C_FLOOR2 if k % 2 == 0 else C_FLOOR) if mv == "still" else C_EDGE)
				body.position = top - Vector3(0, 1.5, 0)
			elif rng.randf() < 0.5:
				r = rng.randf_range(1.9, 2.1)
				var cm2: CylinderMesh = null
				if not srv():
					cm2 = CylinderMesh.new()
					cm2.top_radius = r
					cm2.bottom_radius = r * 0.7
					cm2.height = PLATE.y
				body = mover(disc_shape(r, PLATE.y), cm2, C_EDGE)
				r = -r				 # 떠 있는 둥근 판 (두께 PLATE.y)
			else:
				body = mover(box_shape(PLATE), box_mesh(PLATE), C_EDGE)
			steps.append([body, top, mv, rng.randf() * TAU, lane, r])
		rise = y
		length = -z + 5.0
		floor_box(0, z - 2.0, -length, 14, y)
		update(0.0)

	## 발판 윗면 가운데 (시각 t)
	func top_at(k: int, t: float) -> Vector3:
		var e: Array = steps[k]
		var a := omega * t + float(e[3])
		var s := sin(a)
		var off := Vector3.ZERO
		match String(e[2]):
			"up": off = Vector3(0, s * 1.3, 0)
			"side": off = Vector3(s * 1.7, 0, 0)
			"diag": off = Vector3(s * 1.4, s * 1.1, 0)			# 오른쪽 위 ↔ 왼쪽 아래
			"anti": off = Vector3(-s * 1.4, s * 1.1, 0)		   # 왼쪽 위 ↔ 오른쪽 아래
			"fwd": off = Vector3(0, 0, s * 0.6)
			"circle": off = Vector3(cos(a) * 1.2, 0, s * 0.55)
		return (e[1] as Vector3) + off

	func update(t: float) -> void:
		for k in steps.size():
			var e: Array = steps[k]
			if String(e[2]) == "still" and t > 0.0:
				continue
			var half := 1.5 if float(e[5]) > 0.0 else PLATE.y * 0.5
			(e[0] as Node3D).position = top_at(k, t) - Vector3(0, half, 0)

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		var target := Vector3(0, rise, -length - 4.0)
		var lane := -1.0 if f.slot % 2 == 0 else 1.0
		var best := INF
		for k in steps.size():
			var p := top_at(k, t + 0.5)          # 날아가는 동안 움직일 것까지
			if p.z < l.z - 1.3:
				var d := Vector2(p.x - l.x, p.z - l.z).length() + (0.0 if float(steps[k][4]) == lane else 1.5)
				if d < best:
					best = d
					target = p
				if p.z < l.z - 7.0:
					break
		var dir := Vector3(target.x - l.x, 0, target.z - l.z)
		if not f.is_on_floor() or solid_at(f, dir, 1.0, 1.0, 2.0):
			return {"x": target.x, "tz": target.z}
		# 발판 끝: 다음 발판이 너무 높지 않고 너무 멀지 않을 때 점프
		var can := target.y - l.y < 1.5 and Vector2(target.x - l.x, target.z - l.z).length() - 1.9 < 3.4
		return {"x": target.x, "tz": target.z, "jump": can, "wait": not can}


# ====================================================================== 쿵쿵 프레스
## 넓은 다리 위로 거대한 프레스가 줄마다 쿵! 떨어진다. 떨어지기 전에 부르르 떨며(예고) 바닥 표시가 빨개짐.
## 깔리면 납작해져 한동안 못 움직임. 떨어지는 순간 바닥으로 충격파가 퍼져 근처에 서 있으면 튕겨 나감 — 점프로 피하기.
## 줄마다 한 덩어리(다리 전체) / 두 덩어리(번갈아) / 세 덩어리(물결처럼 차례로)
class Press extends Section:
	const TOP := 5.4			   ## 올라가 있을 때 프레스 바닥 높이
	const HEAD_H := 1.6
	const WARN := 0.55
	const SLAM := 0.12
	const HOLD := 0.55
	const RISE := 0.9
	const WAVE := 1.9			  ## 충격파가 닿는 거리 (프레스 가장자리에서)
	const W := 12.0
	var presses: Array = []		## [머리, 가운데 x·z, 크기(x, z), 주기, 위상, 바닥 표시, 줄]
	var rows: Array = []		   ## 줄 가운데 z
	var _warn_mat: Material
	var _calm_mat: Material

	func build() -> void:
		width = W
		merge_boxes = true
		var nrows := 6
		var z := -6.0
		floor_box(0, 0, -6.0, W)
		if not srv():
			_warn_mat = mat(Color(0.95, 0.15, 0.15), false)
			_calm_mat = mat(Color(0.28, 0.24, 0.32), false)
		var patterns := [1, 2, 3, 2, 3, 1]
		for i in range(patterns.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = patterns[i]
			patterns[i] = patterns[j]
			patterns[j] = tmp
		for r in nrows:
			var depth := rng.randf_range(3.6, 4.4)
			var cz := z - depth * 0.5 - 1.2
			rows.append(cz)
			var n: int = patterns[r]
			var period := rng.randf_range(3.0, 3.6)
			var base_ph := rng.randf() * period
			for c in n:
				var w := W / n - (0.3 if n > 1 else 0.0)
				var cx := -W * 0.5 + (c + 0.5) * W / n
				var ph := base_ph
				if n == 2:
					ph += period * 0.5 * c				   # 번갈아
				elif n == 3:
					ph -= period * 0.22 * c				  # 왼쪽부터 차례로 (물결)
				_press(Vector3(cx, 0, cz), Vector2(w, depth), period, ph, r)
			# 기둥 둘 + 가로 들보 (보이기만, 바닥 밖)
			if not srv():
				for sx in [-1.0, 1.0]:
					box(Vector3(sx * (W * 0.5 + 0.6), 6.5, cz), Vector3(0.7, 15.0, 0.7), C_METAL, false)
				box(Vector3(0, 13.6, cz), Vector3(W + 2.0, 0.8, 0.9), C_METAL, false)
			z = cz - depth * 0.5 - rng.randf_range(2.6, 3.4)
		length = -z + 4.0
		floor_box(0, z, -length, W, 0.0, C_FLOOR2)
		# 바닥 (프레스 구간 전체) — 줄무늬 두 색
		var zz := -6.0
		var flip := false
		while zz > z:
			var z2 := maxf(zz - 4.0, z)
			floor_box(0, zz, z2, W, 0.0, C_FLOOR if flip else C_FLOOR2)
			flip = not flip
			zz = z2
		update(0.0)

	func _press(c: Vector3, size: Vector2, period: float, ph: float, row: int) -> void:
		var head := ghost(Vector3(size.x, HEAD_H, size.y), C_HAZ2)
		if not srv():
			box(Vector3(0, -HEAD_H * 0.5 - 0.06, 0), Vector3(size.x - 0.1, 0.14, size.y - 0.1), C_HAZ, false, head)
			box(Vector3(0, HEAD_H * 0.5 + 6.0, 0), Vector3(minf(size.x, 1.4) * 0.5, 12.0, 0.7), C_METAL, false, head)
			merge_children(head)
		var mark: MeshInstance3D = null
		if not srv():
			var n := keep(box(c + Vector3(0, 0.02, 0), Vector3(size.x - 0.2, 0.04, size.y - 0.2), Color(0.28, 0.24, 0.32), false))
			mark = n.get_child(0) as MeshInstance3D
		presses.append([head, c, size, period, ph, mark, row])

	## 한 주기 안 위치: 0 위(쉼) → 예고 → 쿵 → 깔고 있음 → 올라감
	func phase(k: int, t: float) -> Array:
		var e: Array = presses[k]
		var p := float(e[3])
		var cyc := fposmod(t + float(e[4]), p)
		var up_end := p - (WARN + SLAM + HOLD + RISE)
		if cyc < up_end:
			return ["up", cyc / up_end, up_end - cyc]
		cyc -= up_end
		if cyc < WARN:
			return ["warn", cyc / WARN, WARN - cyc]
		cyc -= WARN
		if cyc < SLAM:
			return ["slam", cyc / SLAM, SLAM - cyc]
		cyc -= SLAM
		if cyc < HOLD:
			return ["hold", cyc / HOLD, HOLD - cyc]
		cyc -= HOLD
		return ["rise", cyc / RISE, RISE - cyc]

	## 프레스 바닥 높이
	func bottom(k: int, t: float) -> float:
		var ph := phase(k, t)
		var u := float(ph[1])
		match String(ph[0]):
			"warn": return TOP - 0.45 * u
			"slam": return lerpf(TOP - 0.45, 0.0, u * u)
			"hold": return 0.0
			"rise": return lerpf(0.0, TOP, u * u * (3.0 - 2.0 * u))
		return TOP

	func update(t: float) -> void:
		for k in presses.size():
			var e: Array = presses[k]
			var ph := phase(k, t)
			var kind := String(ph[0])
			var head: Node3D = e[0]
			var c: Vector3 = e[1]
			var jig := Vector3.ZERO
			if kind == "warn":
				jig = Vector3(sin(t * 61.0) * 0.07, 0, cos(t * 53.0) * 0.05)
			head.position = c + Vector3(0, bottom(k, t) + HEAD_H * 0.5, 0) + jig
			if srv():
				continue
			var mark := e[5] as MeshInstance3D
			if mark:
				var hot := kind == "warn" or kind == "slam"
				mark.material_override = _warn_mat if hot and (kind == "slam" or fmod(t * 9.0, 1.0) < 0.6) else _calm_mat
			if rising(["w", k], kind == "warn"):
				snd("race_tick", c, -2.0, 14.0)
			if rising(["s", k], kind == "hold"):
				snd("race_punch", c, 2.0, 30.0)
				var sz: Vector2 = e[2]
				if game.has_method("_burst"):
					game._burst(global_position + c + Vector3(0, 0.3, 0), int(10 + sz.x * 2.0), 5.0, 0.5)
				# 깔린 캐릭터는 (누가 움직이든) 이 화면에서 납작하게 보임
				for f: Fighter in game.fighters:
					if _under(k, local(f.global_position), 0.1) and local(f.global_position).y < 1.6:
						f.flat_timer = 1.0
				if game.human and _near(k, local(game.human.global_position), 6.0):
					game.human.shake = maxf(game.human.shake, 0.35)

	## 프레스 바로 아래 (여유 m)
	func _under(k: int, l: Vector3, m: float) -> bool:
		var e: Array = presses[k]
		var c: Vector3 = e[1]
		var s: Vector2 = e[2]
		return absf(l.x - c.x) < s.x * 0.5 + m and absf(l.z - c.z) < s.y * 0.5 + m

	func _near(k: int, l: Vector3, m: float) -> bool:
		return _under(k, l, m)

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var l := local(f.global_position)
		for k in presses.size():
			if not _near(k, l, WAVE + 0.5):
				continue
			var e: Array = presses[k]
			var c: Vector3 = e[1]
			var s: Vector2 = e[2]
			var ph := phase(k, t)
			var kind := String(ph[0])
			var b := bottom(k, t)
			var under := _under(k, l, 0.25)
			# 쿵: 아래에 있으면 깔림 (납작 + 오래 경직), 앞뒤 가까운 쪽으로 밀려남
			if under and kind == "slam" and float(ph[1]) > 0.5 and l.y < b + 0.2:
				var dz := signf(l.z - c.z) if absf(l.z - c.z) > 0.05 else 1.0
				hit(f, Vector3(0, 3.0, dz * 4.0), 1.6)
				f.flat_timer = 1.0
				continue
			# 깔고 있는 동안·올라가는 중 낮을 때는 벽처럼 막음 (가까운 앞뒤 가장자리로 밀어냄)
			if under and b < 1.7 and l.y < b + 0.2 and kind in ["hold", "rise", "slam"]:
				var front := c.z + s.y * 0.5 + 0.45
				var back := c.z - s.y * 0.5 - 0.45
				var nz := front if absf(l.z - front) < absf(l.z - back) else back
				f.global_position.z = global_position.z + nz
				if f.velocity.z * (nz - c.z) < 0.0:
					f.velocity.z = 0.0
				continue
			# 충격파: 쿵 하는 순간 둘레 WAVE m 안 바닥에 서 있으면 튕김 (점프 중이면 무사)
			if kind == "hold" and float(ph[1]) < 0.18 and not under and _near(k, l, WAVE) and f.is_on_floor() and l.y < 0.5:
				var dx := clampf(l.x - c.x, -s.x * 0.5, s.x * 0.5)
				var dz2 := clampf(l.z - c.z, -s.y * 0.5, s.y * 0.5)
				var out := Vector3(l.x - c.x - dx, 0, l.z - c.z - dz2)
				out = out.normalized() if out.length() > 0.05 else Vector3(0, 0, 1)
				hit(f, out * 5.0 + Vector3(0, 6.0, 0), 0.6)

	## 지금부터 프레스가 머리 높이(2m) 아래로 내려오기까지 남은 시간 (지금 막혀 있으면 -1)
	func clear_for(k: int, t: float) -> float:
		if bottom(k, t) < 2.0:
			return -1.0
		var e: Array = presses[k]
		var p := float(e[3])
		var cyc := fposmod(t + float(e[4]), p)
		var slam_at := p - (SLAM + HOLD + RISE)
		return slam_at - cyc if cyc < slam_at else p - cyc + slam_at

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		# 쿵 직전이면 근처에선 점프 (충격파 피하기)
		for k in presses.size():
			var ph := phase(k, t)
			if String(ph[0]) == "slam" and _near(k, l, WAVE) and not _under(k, l, 0.0) and f.is_on_floor():
				return {"x": l.x, "jump": true}
		# 아직 다 못 지난 첫 줄
		var row := -1
		var depth := 0.0
		for k in presses.size():
			var c: Vector3 = presses[k][1]
			var s: Vector2 = presses[k][2]
			if l.z > c.z - s.y * 0.5 - 0.5:
				row = int(presses[k][6])
				depth = s.y
				break
		if row < 0:
			return {"x": 0.0}
		var rz := float(rows[row])
		var front := rz + depth * 0.5
		var best_x := 0.0
		var best_v := -INF
		for k in presses.size():
			if int(presses[k][6]) != row:
				continue
			var c: Vector3 = presses[k][1]
			var s: Vector2 = presses[k][2]
			var need := (maxf(l.z - (rz - depth * 0.5), 0.0) + 0.8) / 5.0
			var v := clear_for(k, t) - need - absf(c.x - l.x) * 0.12
			if v > best_v:
				best_v = v
				best_x = clampf(c.x, -W * 0.5 + 1.5, W * 0.5 - 1.5)
		var inside := l.z < front + 0.3
		var wait := not inside and l.z - front < WAVE + 1.2 and best_v < 0.0
		return {"x": best_x, "wait": wait}


# ====================================================================== 통나무 굴리기
## 구멍 위로 가로누운 큰 통나무 8개가 뒤로 굴러간다 (위에 서면 뒤로 밀림). 통나무 몇 개엔 가시가 붙어 같이 돌아 —
## 가시가 위로 올라왔을 때 밟으면 어지러워 쓰러짐. 통나무 사이는 점프로
class Logs extends Section:
	const LR := 1.8
	const STEP := 5.0
	var logs: Array = []           ## [보이는 몸, z, 빠르기, 가시들 [[x0, x1, 각도]]]

	func build() -> void:
		width = 16.0
		floor_box(0, 0, -2.5, 12)
		var spiky := 0
		for k in 8:
			var z := -2.5 - LR - 0.3 - k * STEP
			var b := StaticBody3D.new()
			b.collision_layer = 1
			b.collision_mask = 0
			var cs := CollisionShape3D.new()
			cs.shape = _log_shape()
			cs.rotation.z = PI * 0.5
			b.add_child(cs)
			add_child(b)
			b.position = Vector3(0, -LR, z)
			var sp: Array = []
			if k > 0 and (rng.randf() < 0.9 or spiky < 5):
				spiky += 1
				for p in rng.randi_range(3, 5):
					var ln := rng.randf_range(3.0, 5.5)
					var x0 := rng.randf_range(-width * 0.5, width * 0.5 - ln)
					sp.append([x0, x0 + ln, rng.randf() * TAU])
			var vis: Node3D = null
			if not srv():
				vis = Node3D.new()
				b.add_child(vis)
				var mi := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = LR
				cm.bottom_radius = LR
				cm.height = width
				mi.mesh = cm
				mi.material_override = mat(C_FLOOR if k % 2 == 0 else Color(0.85, 0.6, 0.35))
				mi.rotation.z = PI * 0.5
				vis.add_child(mi)
				for r in 3:
					var st := MeshInstance3D.new()
					st.mesh = box_mesh(Vector3(width + 0.04, 0.12, 0.5))
					st.material_override = mat(Color(0.55, 0.35, 0.2))
					var a := r * TAU / 3.0
					st.position = Vector3(0, sin(a) * LR, cos(a) * LR)
					st.rotation.x = -a
					vis.add_child(st)
				var cone := CylinderMesh.new()
				cone.top_radius = 0.0
				cone.bottom_radius = 0.3
				cone.height = 0.9
				cone.radial_segments = 8
				cone.rings = 1
				for s in sp:
					var x := float(s[0]) + 0.3
					while x < float(s[1]):
						for da in [-0.22, 0.0, 0.22]:
							var a: float = float(s[2]) + da
							var c := MeshInstance3D.new()
							c.mesh = cone
							c.material_override = mat(Color(0.3, 0.3, 0.38))
							c.position = Vector3(x, sin(a) * (LR + 0.4), cos(a) * (LR + 0.4))
							c.rotation.x = PI * 0.5 - a
							vis.add_child(c)
						x += 0.55
				merge_children(vis)     # 가시 수십~백 개를 통나무마다 메시 하나로
			logs.append([vis, z, rng.randf_range(1.8, 2.1), sp])
		length = 2.5 + 8.0 * STEP + 3.0
		floor_box(0, -length + 3.0, -length, 12)

	func _log_shape() -> Shape3D:
		var cm := CylinderMesh.new()
		cm.top_radius = LR
		cm.bottom_radius = LR
		cm.height = width
		cm.radial_segments = 20
		return cm.create_convex_shape(true, false)

	func update(t: float) -> void:
		for e in logs:
			if e[0]:
				(e[0] as Node3D).rotation.x = float(e[2]) * t

	func affect(f: Fighter, t: float, dt: float) -> void:
		if not f.is_on_floor():
			return
		var l := local(f.global_position)
		for e in logs:
			if absf(l.z - float(e[1])) < LR + 0.3 and l.y > -1.0:
				f.global_position.z += float(e[2]) * LR * dt
				var th := float(e[2]) * t
				for s in e[3]:
					if l.x > float(s[0]) - 0.4 and l.x < float(s[1]) + 0.4 and absf(wrapf(float(s[2]) - th - PI * 0.5, -PI, PI)) < 0.55:
						hit(f, Vector3(0, 5.0, 0), 1.2)
				return

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var l := local(f.global_position)
		var cur: Array = []
		for e in logs:
			if absf(l.z - float(e[1])) < LR + 0.4:
				cur = e[3]
		for e in logs:
			var z := float(e[1])
			if z < l.z - 0.6:
				# 지금 통나무와 다음 통나무에서 가시가 없는 자리로
				var bx := 0.0
				var bv := -INF
				for cx in [-6.0, -3.5, -1.0, 1.0, 3.5, 6.0]:
					var v := -absf(cx - l.x) * 0.15
					for s in e[3] + cur:
						if cx > float(s[0]) - 1.0 and cx < float(s[1]) + 1.0:
							var th: float = float(e[2]) * game.net_now()
							var off := wrapf(float(s[2]) - th - PI * 0.5, -PI, PI)
							v -= 10.0 if absf(off) < 1.6 else 3.0
					if v > bv:
						bv = v
						bx = cx
				var d := l.z - z
				return {"x": bx, "jump": f.is_on_floor() and d < STEP + 0.4 and d > 2.6 and absf(bx - l.x) < 1.5}
		return {"x": 0.0}


# ====================================================================== 회전 통 탈출
## 거대한 통(반지름 8.5m, 길이 24m) 안. 통이 돌면서 안쪽 발판(관람차처럼 수평 유지) 네 줄이 빙빙 돈다.
## 발판을 타고 올라가며 앞 줄 발판으로 점프 점프 — 마지막 줄에서 높이 올라가 끝 벽의 출구 구멍(높이 9m)으로 빠져나감
class Drum extends Section:
	const RD := 8.5
	const RP := 5.5
	const YC := 7.0
	const DL := 21.5
	const D0 := 2.0
	const EXIT_Y := 9.0
	const RINGS := [-7.0, -11.6, -16.2, -20.8]
	const PER := 4
	const PW := Vector3(3.6, 0.5, 3.6)
	var gond: Array = []           ## [몸, 줄, 위상, 막대]
	var omega := 0.6
	var hole_x := 5.2
	var tube: Node3D = null

	func build() -> void:
		width = 2.0 * RD
		omega = rng.randf_range(0.55, 0.7)
		length = D0 + DL + 5.0
		rise = EXIT_Y
		floor_box(0, 0, -D0, 10)
		# 통 바닥(평평한 곳)과 둥근 벽 — 충돌은 가만히, 보이는 통만 돈다
		var half := sqrt(RD * RD - YC * YC)
		floor_box(0, -D0, -D0 - DL, half * 2.0, 0.0, Color(0.6, 0.62, 0.7))
		var seg := 24
		for i in seg:
			var a := i * TAU / seg
			var p := Vector3(cos(a) * (RD + 0.3), YC + sin(a) * (RD + 0.3), -D0 - DL * 0.5)
			if p.y < 0.5:
				continue
			var b := StaticBody3D.new()
			b.collision_layer = 1
			var cs := CollisionShape3D.new()
			cs.shape = box_shape(Vector3(TAU * RD / seg + 0.4, 0.6, DL))
			b.add_child(cs)
			add_child(b)
			b.position = p
			b.rotation.z = a + PI * 0.5
		# 끝 벽 (출구 구멍 하나) — 가만히
		var sp := asin((EXIT_Y + 0.25 - YC - PW.y) / RP)
		hole_x = cos(sp) * RP
		var hx0 := hole_x - 2.4
		var hx1 := minf(hole_x + 2.4, RD - 0.2)
		var zc := -D0 - DL - 0.4
		var cap := [[-RD - 1.0, hx0, -1.0, YC + RD + 1.0], [hx1, RD + 1.0, -1.0, YC + RD + 1.0],
				[hx0, hx1, -1.0, EXIT_Y], [hx0, hx1, EXIT_Y + 3.8, YC + RD + 1.0]]
		for q in cap:
			var w := float(q[1]) - float(q[0])
			var h := float(q[3]) - float(q[2])
			if w > 0.05 and h > 0.05:
				box(Vector3((float(q[0]) + float(q[1])) * 0.5, (float(q[2]) + float(q[3])) * 0.5, zc), Vector3(w, h, 0.8), Color(0.62, 0.66, 0.74))
		floor_box(0, zc - 0.4, -length, 18.0, EXIT_Y)
		# 들어가는 쪽 위 테두리 (보이기만)
		if not srv():
			tube = Node3D.new()
			add_child(tube)
			tube.position = Vector3(0, YC, -D0 - DL * 0.5)
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = RD + 0.6
			cm.bottom_radius = RD + 0.6
			cm.height = DL
			cm.cap_top = false
			cm.cap_bottom = false
			mi.mesh = cm
			# 반투명 통: 안쪽 면(뒤)을 먼저, 바깥 면(앞)을 나중에 그려 돌 때 깨져 보이지 않게
			for pass_i in 2:
				var m := StandardMaterial3D.new()
				m.albedo_color = Color(0.3, 0.5, 0.95, 0.3)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.cull_mode = BaseMaterial3D.CULL_FRONT if pass_i == 0 else BaseMaterial3D.CULL_BACK
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m.render_priority = pass_i
				var mm := mi if pass_i == 0 else MeshInstance3D.new()
				mm.mesh = cm
				mm.material_override = m
				mm.rotation.x = PI * 0.5
				mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				tube.add_child(mm)
			for i in 8:                     # 도는 게 보이게 띠
				var a := i * TAU / 8.0
				var st := MeshInstance3D.new()
				st.mesh = box_mesh(Vector3(0.5, 0.2, DL))
				st.material_override = mat(C_EDGE)
				st.position = Vector3(cos(a) * (RD + 0.5), sin(a) * (RD + 0.5), 0)
				st.rotation.z = a + PI * 0.5
				tube.add_child(st)
		for r in RINGS.size():
			for i in PER:
				var b := mover(box_shape(PW), box_mesh(PW), C_FLOOR2 if (r + i) % 2 == 0 else C_FLOOR)
				var rod: Node3D = null
				if not srv():
					rod = ghost(Vector3(0.35, RD - RP, 0.35), C_METAL)
				gond.append([b, r, i * TAU / PER + r * 0.16, rod])

	func gpos(k: int, t: float) -> Vector3:
		var e: Array = gond[k]
		var a := float(e[2]) + omega * t - PI * 0.5
		return Vector3(cos(a) * RP, YC + sin(a) * RP, float(RINGS[int(e[1])]))

	func update(t: float) -> void:
		for k in gond.size():
			var p := gpos(k, t)
			(gond[k][0] as Node3D).position = p
			var rod = gond[k][3]
			if rod:
				var dir := Vector3(p.x, p.y - YC, 0).normalized()
				(rod as Node3D).position = p + dir * (RD - RP) * 0.5
				(rod as Node3D).rotation.z = atan2(dir.y, dir.x) - PI * 0.5
		if tube:
			tube.rotation.z = omega * t

	## 이 캐릭터가 서 있는 발판 (-1: 없음)
	func on_gond(l: Vector3, t: float) -> int:
		for k in gond.size():
			var p := gpos(k, t)
			if absf(l.x - p.x) < PW.x * 0.5 + 0.2 and absf(l.z - p.z) < PW.z * 0.5 + 0.2 and absf(l.y - (p.y + PW.y * 0.5)) < 0.5:
				return k
		return -1

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		if l.z < -D0 - DL:
			return {"x": 0.0}
		var on := f.is_on_floor()
		var g := on_gond(l, t)
		if g < 0 and l.y > 1.2:
			# 발판 위에서 살짝 뜬 순간도 그 발판으로 (같은 줄에서 가장 가까운 것)
			var bd0 := INF
			for k in gond.size():
				var p := gpos(k, t)
				var d := Vector2(p.x - l.x, p.z - l.z).length() + absf(p.y - l.y)
				if d < bd0 and d < 3.5:
					bd0 = d
					g = k
		var ring := -1 if g < 0 else int(gond[g][1])
		if g >= 0 and ring == RINGS.size() - 1:
			# 마지막 줄: 출구 높이까지 올라가면 구멍으로
			var p := gpos(g, t)
			var top := p.y + PW.y * 0.5
			if top > EXIT_Y - 1.6 and p.x > 0.5 and top < EXIT_Y + 1.6:
				var dir := Vector3(hole_x - l.x, 0, -D0 - DL - 3.0 - l.z)
				return {"x": hole_x, "tz": -D0 - DL - 3.0, "jump": on and not solid_at(f, dir, 0.8, 0.6, 1.2)}
			return {"x": p.x, "tz": p.z}
		# 다음 줄 발판 중 지금 높이에서 점프로 닿는 것
		var nxt := ring + 1
		var best := -1
		var bd := INF
		for k in gond.size():
			if int(gond[k][1]) != nxt:
				continue
			var p := gpos(k, t + 0.35)
			var top := p.y + PW.y * 0.5
			var dh := top - l.y
			var hd := Vector2(p.x - l.x, p.z - l.z).length()
			if dh > -2.5 and dh < (1.95 if g < 0 else 1.5) and hd < bd:
				bd = hd
				best = k
		if g < 0:
			# 통 바닥: 첫 줄 발판이 내려오는 곳(가운데 아래) 앞에서 기다렸다 올라탐
			if best >= 0 and bd < 3.8:
				var bp := gpos(best, t + 0.35)
				return {"x": bp.x, "tz": bp.z, "jump": on and bd < 3.0}
			var wz := float(RINGS[0]) + 2.6
			return {"x": 0.0, "tz": wz, "wait": absf(l.z - wz) < 0.8 and absf(l.x) < 1.5}
		if best >= 0 and bd < 5.2:
			# 다음 줄 발판 쪽으로 걸어가 내 발판 끝에서 점프
			var bp := gpos(best, t + 0.35)
			var dir := Vector3(bp.x - l.x, 0, bp.z - l.z)
			return {"x": bp.x, "tz": bp.z, "jump": on and not solid_at(f, dir, 0.8, 0.6, 1.2)}
		var mp := gpos(g, t)
		return {"x": mp.x, "tz": mp.z}


# ====================================================================== 구멍 벽
## 높이 5m 벽 7장이 좌우로 미끄러지며 지나간다. 벽마다 구멍 하나 — 구멍 위치가 맞을 때 빠져나가야 함.
## 어떤 구멍은 바닥에서 1.7m 위에 있어 점프로 뛰어들어야 함. 벽마다 빠르기·폭이 다름
class HoleWalls extends Section:
	const WH := 5.0
	const HW := 3.4
	var walls: Array = []          ## [몸, z, 진폭, 빠르기, 위상, 구멍 바닥 높이]

	func build() -> void:
		width = 16.0
		length = 62.0
		floor_box(0, 0, -length, width)
		for k in 7:
			var z := -6.0 - k * 8.0
			var amp := rng.randf_range(4.0, 6.0)
			var hb := 1.7 if rng.randf() < 0.4 else 0.0
			var b := AnimatableBody3D.new()
			b.sync_to_physics = false
			b.collision_layer = 1
			b.collision_mask = 0
			add_child(b)
			var side_w := width + amp + 2.0
			for sgn in [-1.0, 1.0]:
				var sz := Vector3(side_w, WH, 1.0)
				var cs := CollisionShape3D.new()
				cs.shape = box_shape(sz)
				cs.position = Vector3(sgn * (HW * 0.5 + side_w * 0.5), WH * 0.5, 0)
				b.add_child(cs)
				if not srv():
					var mi := MeshInstance3D.new()
					mi.mesh = box_mesh(sz)
					mi.material_override = mat(C_HAZ2 if k % 2 == 0 else C_EDGE)
					mi.position = cs.position
					b.add_child(mi)
			if hb > 0.0:
				var sz2 := Vector3(HW, hb, 1.0)
				var cs2 := CollisionShape3D.new()
				cs2.shape = box_shape(sz2)
				cs2.position = Vector3(0, hb * 0.5, 0)
				b.add_child(cs2)
				if not srv():
					var mi2 := MeshInstance3D.new()
					mi2.mesh = box_mesh(sz2)
					mi2.material_override = mat(C_HAZ)
					mi2.position = cs2.position
					b.add_child(mi2)
			var top_h := WH - 3.2 - hb
			if top_h > 0.05:
				var sz3 := Vector3(HW, top_h, 1.0)
				var cs3 := CollisionShape3D.new()
				cs3.shape = box_shape(sz3)
				cs3.position = Vector3(0, WH - top_h * 0.5, 0)
				b.add_child(cs3)
				if not srv():
					var mi3 := MeshInstance3D.new()
					mi3.mesh = box_mesh(sz3)
					mi3.material_override = mat(C_HAZ2 if k % 2 == 0 else C_EDGE)
					mi3.position = cs3.position
					b.add_child(mi3)
			walls.append([b, z, amp, rng.randf_range(0.7, 1.3), rng.randf() * TAU, hb])

	func hole_x(k: int, t: float) -> float:
		var e: Array = walls[k]
		return sin(float(e[3]) * t + float(e[4])) * float(e[2])

	func update(t: float) -> void:
		for k in walls.size():
			(walls[k][0] as Node3D).position = Vector3(hole_x(k, t), 0, float(walls[k][1]))

	func bot_hint(f: Fighter, t: float) -> Dictionary:
		var l := local(f.global_position)
		for k in walls.size():
			var dz := l.z - float(walls[k][1])
			if dz < -0.8:
				continue
			if dz < 0.8:
				return {"x": hole_x(k, t)}           # 구멍 안: 그대로 빠져나감
			var hx := clampf(hole_x(k, t + 0.4), -width * 0.5 + 1.0, width * 0.5 - 1.0)
			var lined := absf(hole_x(k, t) - l.x) < 0.7 and absf(hole_x(k, t + 0.4) - l.x) < 1.0
			var hb := float(walls[k][5])
			if dz < 3.0:
				return {"x": hx, "wait": not lined, "jump": lined and hb > 0.0 and dz < 1.9 and f.is_on_floor()}
			return {"x": hx}
		return {"x": 0.0}


## 같은 높이로 합류하는 두 경로. 오른쪽은 3번 점프해야 가속을 유지한다.
class Fork extends Section:
	const SAFE_X := -4.5
	const FAST_X := 4.5
	const RUN_IN := 10.0
	const STRIDE := 11.0
	const LAND := 7.0

	func build() -> void:
		width = 18.0
		length = RUN_IN + 3 * STRIDE + 8.0
		var join := length - 8.0
		floor_box(0, 0, -RUN_IN, width)
		floor_box(SAFE_X, -RUN_IN, -join, 8.0, 0, C_FLOOR2)
		floor_box(0, -join, -length, width)
		for i in 3:
			var z := -RUN_IN - STRIDE * i
			floor_box(FAST_X, z, z - LAND, 3.6, 0, C_EDGE)
			if not srv():
				for side in [-1, 1]:
					var arrow := box(Vector3(FAST_X + side * 0.46, 0.024, z - 4.5),
							Vector3(0.32, 0.045, 1.52), Color.WHITE, false)
					arrow.rotation.y = side * 0.78
				box(Vector3(FAST_X, 0.024, z - LAND + 0.35), Vector3(3.4, 0.045, 0.35), C_FLOOR, false)

	func affect(f: Fighter, _t: float, _dt: float) -> void:
		var p := local(f.global_position)
		if absf(p.x - FAST_X) <= 2.0 and -p.z >= RUN_IN - 2.0 and -p.z < length - 8.0 and p.y >= -0.2:
			f.race_speed = 1.5

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var d := -local(f.global_position).z
		return {"x": SAFE_X + (f.slot % 5 - 2) * 0.85 if d < length - 7.0 else 0.0,
				"align": d < RUN_IN and f.global_position.x > -0.8}


## 바깥쪽으로 크게 돌아도 되고 벽 모서리를 바짝 붙어 돌아도 된다.
class Slalom extends Section:
	const GATES := [8.0, 16.0, 24.0, 32.0]
	var first := 1.0

	func build() -> void:
		length = 40.0
		first = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
		floor_box(0, 0, -length, width)
		for i in GATES.size():
			var side := opening(i)
			var z := -float(GATES[i])
			box(Vector3(-side * 2.0, 1.7, z), Vector3(8, 3.4, 0.8), C_HAZ2)
			if not srv():
				box(Vector3(side * 1.9, 1.7, z + 0.41), Vector3(0.2, 3.4, 0.04), C_EDGE, false)
				for j in 2:
					var arrow := box(Vector3(side * 3.9, 0.02, z + 1.4),
							Vector3(0.26, 0.04, 1.4), Color.WHITE, false)
					arrow.position.x += 0.45 if j else -0.45
					arrow.rotation.y = 0.78 if j else -0.78

	func opening(i: int) -> float:
		return first if i % 2 == 0 else -first

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var d := -local(f.global_position).z
		for i in GATES.size():
			if d < float(GATES[i]) + 0.95:
				return {"x": opening(i) * (3.55 + (f.slot % 3) * 0.35), "align": true}
		return {"x": 0.0}


## 두 반쪽이 번갈아 켜진다. 점등 전 노란 예고선, 점등 중 빨간 낮은 장벽.
class Pulse extends Section:
	const ROWS := [8.0, 16.5, 24.0, 30.5]
	const PERIOD := 2.8
	var bars: Array[Node3D] = []
	var warnings: Array[Node3D] = []

	func build() -> void:
		length = 38.0
		floor_box(0, 0, -length, width, 0, C_FLOOR2)
		if srv():
			return
		for d: float in ROWS:
			box(Vector3(0, 0.02, -d), Vector3(width, 0.04, 0.72), C_METAL, false)
			for x in [-3, 3]:
				var mount := Node3D.new()
				add_child(mount)
				mount.position = Vector3(x, 0, -d)
				bars.append(box(Vector3(0, 0.45, 0), Vector3(6, 0.9, 0.6), C_HAZ, false, mount))
				warnings.append(box(Vector3(0, 0.06, 0), Vector3(6, 0.04, 0.68), Color.YELLOW, false, mount))

	func phase(t: float, row: int) -> float:
		return fposmod(t + row * 0.87, PERIOD)

	func update(t: float) -> void:
		if bars.is_empty():
			return
		# 한 행은 같은 위상에서 양쪽을 결정해야 전환 순간에도 한쪽만 켜진다.
		for row in ROWS.size():
			var p := phase(t, row)
			var left := p < PERIOD * 0.5
			var i := row * 2
			bars[i].visible = left
			bars[i + 1].visible = not left
			warnings[i].visible = p >= PERIOD - 0.5
			warnings[i + 1].visible = left and p >= PERIOD * 0.5 - 0.5

	func affect(f: Fighter, t: float, _dt: float) -> void:
		var p := local(f.global_position)
		if p.y >= 0.9 or p.y < -0.5 or absf(p.x) > 6.3:
			return
		for i in ROWS.size():
			if absf(p.z + float(ROWS[i])) <= 0.6:
				var center := -3.0 if phase(t, i) < PERIOD * 0.5 else 3.0
				if absf(p.x - center) <= 3.3:
					hit(f, Vector3(0, 4, 7), 0.28)
				return

	func bot_hint(f: Fighter, _t: float) -> Dictionary:
		var d := -local(f.global_position).z
		for row: float in ROWS:
			if row > d:
				return {"x": -2.5 if f.slot % 2 == 0 else 2.5, "jump": row - d < 2.1 and f.is_on_floor()}
		return {}
