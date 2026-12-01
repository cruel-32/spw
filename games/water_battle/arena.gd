extends Node3D
## 물총 대작전 경기장: 가운데 분수 광장 + 네 귀퉁이 고층 건물(3~4층, 안에 경사로·창문·옥상) +
## 엄폐물(컨테이너·자동차·나무 상자·콘크리트 방벽·물탱크·모래주머니). 4방향 회전 대칭 (어느 출발점이든 공평)
## 모든 단단한 것은 _body(StaticBody3D, 충돌층 1) 하나에 — 봇 길찾기 그물도 여기서 굽는다
## 같은 입력이면 늘 같은 모양 (서버·클라이언트가 따로 지어도 같음)

const Toon := preload("res://scripts/world/toon.gd")

const HALF := 38.0                 ## 경기장 반폭 (m)
const FLOOR_H := 4.0               ## 건물 층 높이
const SLAB := 0.3
const WALL_T := 0.3
const TOWER := 10.0                ## 건물 한 변
const RAMP_W := 2.0

var server := false
var spawns: Array = []             ## 다시 나오는 자리 (경기장 가장자리, 가운데를 봄)
var towers: Array = []             ## [{c: 가운데, floors: 층 수, color}]
var lookouts: Array = []           ## 봇이 올라가 볼 만한 자리 (옥상·창가)
var covers: Array = []             ## 봇이 숨을 만한 자리 (엄폐물 옆)
var _body: StaticBody3D
var _boxes := {}
var _mats := {}


func build(is_server: bool) -> void:
	server = is_server
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	_ground()
	_plaza()
	var cols := [Color(0.55, 0.82, 0.78), Color(0.98, 0.72, 0.58), Color(0.72, 0.66, 0.92), Color(0.6, 0.78, 0.98)]
	for q in 4:
		var a := q * PI * 0.5
		var c := _rot(Vector3(21.0, 0, 21.0), a)
		_tower(c, 4 if q % 2 == 0 else 3, cols[q], a)
	for q in 4:
		_quadrant_cover(q * PI * 0.5)
	_fence()
	for i in 16:
		var a := TAU * (i + 0.5) / 16.0
		var p := Vector3(sin(a), 0, cos(a)) * 33.5
		p.x = clampf(p.x, -34.5, 34.5)
		p.z = clampf(p.z, -34.5, 34.5)
		spawns.append(p)
	_flush()


func _rot(v: Vector3, a: float) -> Vector3:
	return v.rotated(Vector3.UP, a)


# ---------------------------------------------------------------- 바닥 · 길 · 광장
func _ground() -> void:
	# 아스팔트 십자 길 + 보도 (보기만, 얇게)
	var road := Color(0.36, 0.38, 0.42)
	var walk := Color(0.78, 0.76, 0.7)
	_box(Vector3(0, 0.02, 0), Vector3(HALF * 2.0, 0.04, 8.0), road, false)
	_box(Vector3(0, 0.02, 0), Vector3(8.0, 0.04, HALF * 2.0), road, false)
	for s: float in [-1.0, 1.0]:
		_box(Vector3(0, 0.03, s * 5.0), Vector3(HALF * 2.0, 0.06, 2.0), walk, false)
		_box(Vector3(s * 5.0, 0.03, 0), Vector3(2.0, 0.06, HALF * 2.0), walk, false)
	# 길 가운데 흰 점선
	for i in range(-17, 18):
		if absi(i) < 3:
			continue
		_box(Vector3(i * 2.2, 0.05, 0), Vector3(1.1, 0.02, 0.18), Color(0.95, 0.95, 0.9), false)
		_box(Vector3(0, 0.05, i * 2.2), Vector3(0.18, 0.02, 1.1), Color(0.95, 0.95, 0.9), false)


func _plaza() -> void:
	# 가운데 분수: 둥근 물통(허리 높이 엄폐) + 가운데 기둥
	var stone := Color(0.85, 0.83, 0.78)
	_cyl(Vector3(0, 0.45, 0), 4.2, 0.9, stone, 24)
	if not server:
		var water := CylinderMesh.new()
		water.top_radius = 3.8
		water.bottom_radius = 3.8
		water.height = 0.1
		water.radial_segments = 32
		_mesh_mat(water, Vector3(0, 0.88, 0), _water_mat())
	_cyl(Vector3(0, 1.8, 0), 0.7, 2.8, stone, 12)
	_cyl(Vector3(0, 3.3, 0), 1.6, 0.25, stone, 16)
	covers.append(Vector3(5.2, 0, 0))
	covers.append(Vector3(-5.2, 0, 0))
	covers.append(Vector3(0, 0, 5.2))
	covers.append(Vector3(0, 0, -5.2))
	# 광장 네 모서리 낮은 화단 (허리 엄폐)
	for q in 4:
		var a := q * PI * 0.5
		var p := _rot(Vector3(8.5, 0, 8.5), a)
		_box(p + Vector3(0, 0.5, 0), Vector3(3.2, 1.0, 3.2), Color(0.66, 0.6, 0.52))
		_box(p + Vector3(0, 1.02, 0), Vector3(2.8, 0.06, 2.8), Color(0.35, 0.62, 0.3), false)
		covers.append(_rot(Vector3(6.4, 0, 8.5), a))


# ---------------------------------------------------------------- 고층 건물
## 건물: 층마다 창문(사방 2개씩), 1층 문 두 개, 안에 층마다 번갈아 동·서쪽 벽을 따라 오르는 경사로, 옥상 난간
func _tower(c: Vector3, floors: int, col: Color, a: float) -> void:
	var h := TOWER * 0.5
	var t := Transform3D(Basis(Vector3.UP, a), c)
	towers.append({"c": c, "floors": floors, "color": col})
	var wall := col
	var trim := col.darkened(0.35)
	var slab_c := Color(0.72, 0.72, 0.74)
	for f in floors:
		var y := f * FLOOR_H
		# 바닥판 (1층은 땅 위 얇은 판, 위층은 경사로 구멍을 뺀 판)
		var ramp_side := 1.0 if f % 2 == 0 else -1.0          # 이 층에서 위로 가는 경사로가 있는 쪽 (x)
		if f == 0:
			_box_t(t, Vector3(0, 0.05, 0), Vector3(TOWER, 0.1, TOWER), slab_c)
		else:
			var below_side := 1.0 if (f - 1) % 2 == 0 else -1.0   # 아래층 경사로가 올라오는 구멍
			_slab_with_hole(t, y, below_side, slab_c)
		# 벽 4면 (창문·문 구멍)
		for side in 4:
			_tower_wall(t, side, y, f == 0, wall, trim)
		# 위층으로 가는 경사로
		if f < floors:
			var x := ramp_side * (h - WALL_T - RAMP_W * 0.5)
			_ramp(t * Vector3(x, y, 3.6), t * Vector3(x, y + FLOOR_H, -3.6), RAMP_W, trim.lightened(0.2))
		lookouts.append(t * Vector3(-ramp_side * 2.5, y + 0.1, -2.5))
	# 옥상: 판 + 난간 (마지막 경사로가 올라오는 구멍)
	var top := floors * FLOOR_H
	var last_side := 1.0 if (floors - 1) % 2 == 0 else -1.0
	_slab_with_hole(t, top, last_side, slab_c.darkened(0.1))
	for side in 4:
		var n := _side_normal(side)
		var tangent := Vector3(-n.z, 0, n.x)
		var mid := n * (h - WALL_T * 0.5)
		_box_t(t, mid + Vector3(0, top + 0.55, 0), _along(tangent, TOWER, 1.1), trim)
	lookouts.append(t * Vector3(0, top + 0.1, 0))
	# 옥상 물탱크 (엄폐)
	_cyl(t * Vector3(-2.0, top + 1.0, 2.0), 1.0, 2.0, Color(0.85, 0.85, 0.88), 14)
	# 1층 문 앞 엄폐
	covers.append(t * Vector3(0, 0, h + 1.6))
	covers.append(t * Vector3(0, 0, -h - 1.6))


func _side_normal(side: int) -> Vector3:
	return [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0)][side]


func _along(tangent: Vector3, length: float, height: float) -> Vector3:
	return Vector3(maxf(absf(tangent.x) * length, WALL_T), height, maxf(absf(tangent.z) * length, WALL_T))


## 벽 한 면: 창문 두 개 (높이 1.0~2.3), 1층 앞뒤(side 0·2)는 가운데 문 (폭 2.2, 높이 2.8)
func _tower_wall(t: Transform3D, side: int, y: float, ground: bool, col: Color, trim: Color) -> void:
	var h := TOWER * 0.5
	var n := _side_normal(side)
	var tg := Vector3(-n.z, 0, n.x)
	var base := n * (h - WALL_T * 0.5)
	var door := ground and (side == 0 or side == 2)
	# 구멍들 [가운데 위치(벽 따라), 폭, 아래, 위]
	var holes: Array = []
	if door:
		holes.append([0.0, 2.2, 0.0, 2.8])
		holes.append([-3.2, 1.5, 1.0, 2.3])
		holes.append([3.2, 1.5, 1.0, 2.3])
	else:
		holes.append([-2.4, 1.8, 1.0, 2.3])
		holes.append([2.4, 1.8, 1.0, 2.3])
	# 구멍 사이 기둥 (전체 높이)
	var edges: Array = [-h]
	for ho in holes:
		edges.append(float(ho[0]) - float(ho[1]) * 0.5)
		edges.append(float(ho[0]) + float(ho[1]) * 0.5)
	edges.append(h)
	for i in range(0, edges.size(), 2):
		var u0: float = edges[i]
		var u1: float = edges[i + 1]
		if u1 - u0 > 0.05:
			_box_t(_tr(t), base + tg * ((u0 + u1) * 0.5) + Vector3(0, y + FLOOR_H * 0.5, 0), _along(tg, u1 - u0, FLOOR_H), col)
	# 구멍 위·아래 채우기
	for ho in holes:
		var u := float(ho[0])
		var w := float(ho[1])
		var lo := float(ho[2])
		var hi := float(ho[3])
		if lo > 0.0:
			_box_t(_tr(t), base + tg * u + Vector3(0, y + lo * 0.5, 0), _along(tg, w, lo), col)
			# 창틀 (보기만)
			_box_t(_tr(t), base + n * 0.12 + tg * u + Vector3(0, y + lo - 0.05, 0), _along(tg, w + 0.2, 0.1) + Vector3(0, 0, 0), trim, false)
		_box_t(_tr(t), base + tg * u + Vector3(0, y + (hi + FLOOR_H) * 0.5, 0), _along(tg, w, FLOOR_H - hi), col)


func _tr(t: Transform3D) -> Transform3D:
	return t


## 층 바닥판: side 쪽(x) 경사로 띠(폭 RAMP_W, z -3.6~3.6)만 비움
func _slab_with_hole(t: Transform3D, y: float, side: float, col: Color) -> void:
	var h := TOWER * 0.5 - WALL_T
	var hx0 := h - RAMP_W if side > 0 else -h
	var hx1 := h if side > 0 else -h + RAMP_W
	var hz0 := -3.6
	var hz1 := 3.6
	# 구멍 옆 큰 판
	var ox0 := -h if side > 0 else hx1
	var ox1 := hx0 if side > 0 else h
	_box_t(t, Vector3((ox0 + ox1) * 0.5, y - SLAB * 0.5, 0), Vector3(ox1 - ox0, SLAB, h * 2.0), col)
	# 구멍 앞뒤
	_box_t(t, Vector3((hx0 + hx1) * 0.5, y - SLAB * 0.5, (hz1 + h) * 0.5), Vector3(hx1 - hx0, SLAB, h - hz1), col)
	_box_t(t, Vector3((hx0 + hx1) * 0.5, y - SLAB * 0.5, (hz0 - h) * 0.5), Vector3(hx1 - hx0, SLAB, hz0 + h), col)


## a(아래) → b(위) 경사로 판 (오른손 좌표계 기저 — 길찾기 그물에서 빠지지 않게)
func _ramp(a: Vector3, b: Vector3, width: float, col: Color) -> void:
	var d := b - a
	var fwd := d.normalized()
	var side := Vector3.UP.cross(Vector3(d.x, 0, d.z).normalized()).normalized()
	var up := fwd.cross(side).normalized()
	if up.y < 0.0:
		up = -up
		side = -side
	var basis := Basis(side, up, fwd).orthonormalized()
	var center := (a + b) * 0.5 - up * 0.15
	_box_raw(Transform3D(basis, center), Vector3(width, 0.3, d.length() + 0.2), col)


# ---------------------------------------------------------------- 엄폐물 (한 사분면, 4번 돌려서)
func _quadrant_cover(a: float) -> void:
	var crate := Color(0.78, 0.58, 0.34)
	var concrete := Color(0.74, 0.74, 0.72)
	# 컨테이너 마당 (건물 사이, 길가): 두 개 나란히 + 하나 위에
	var cc := [Color(0.85, 0.3, 0.28), Color(0.25, 0.52, 0.8), Color(0.3, 0.68, 0.38), Color(0.95, 0.72, 0.22)]
	var k := int(round(a / (PI * 0.5))) % 4
	_container(_rot(Vector3(21.0, 0, 6.5), a), a, cc[k])
	_container(_rot(Vector3(21.0, 0, 9.2), a), a, cc[(k + 1) % 4])
	_container(_rot(Vector3(21.0, 2.6, 7.85), a), a, cc[(k + 2) % 4])
	# 컨테이너에 오르는 상자 계단
	_box(_rot(Vector3(25.0, 0.6, 9.4), a), Vector3(1.2, 1.2, 1.2), crate)
	_box(_rot(Vector3(26.2, 0.6, 9.4), a), Vector3(1.2, 1.2, 1.2), crate)
	_box(_rot(Vector3(26.2, 1.8, 9.4), a), Vector3(1.2, 1.2, 1.2), crate)
	covers.append(_rot(Vector3(21.0, 0, 4.0), a))
	covers.append(_rot(Vector3(21.0, 0, 11.6), a))
	lookouts.append(_rot(Vector3(21.0, 5.3, 7.85), a))
	# 길가 주차된 자동차 둘
	_car(_rot(Vector3(10.0, 0, -6.6), a), a, Color(0.95, 0.45, 0.4))
	_car(_rot(Vector3(-12.0, 0, -6.6), a), a + PI, Color(0.4, 0.7, 0.95))
	covers.append(_rot(Vector3(10.0, 0, -8.6), a))
	# 콘크리트 방벽 (L 자)
	_box(_rot(Vector3(13.5, 0.55, 13.5), a), _rot_size(Vector3(3.0, 1.1, 0.6), a), concrete)
	_box(_rot(Vector3(12.3, 0.55, 15.0), a), _rot_size(Vector3(0.6, 1.1, 2.4), a), concrete)
	covers.append(_rot(Vector3(12.8, 0, 12.2), a))
	# 나무 상자 무더기
	for p in [Vector3(30.0, 0.7, 14.0), Vector3(31.4, 0.7, 14.0), Vector3(30.7, 2.1, 14.0), Vector3(30.0, 0.7, 15.4)]:
		_box(_rot(p, a), Vector3(1.4, 1.4, 1.4), crate)
	covers.append(_rot(Vector3(28.6, 0, 14.6), a))
	# 모래주머니 (낮은 반원)
	for i in 5:
		var aa := -0.9 + i * 0.45
		var p2 := Vector3(30.0, 0.4, 28.5) + Vector3(sin(aa), 0, cos(aa)) * -2.4
		_box(_rot(p2, a), _rot_size(Vector3(1.2, 0.8, 0.7), a), Color(0.76, 0.68, 0.5))
	covers.append(_rot(Vector3(30.0, 0, 29.0), a))
	# 큰 물탱크 (둥근 엄폐)
	_cyl(_rot(Vector3(6.5, 1.3, 25.0), a), 1.4, 2.6, Color(0.55, 0.75, 0.9), 16)
	covers.append(_rot(Vector3(6.5, 0, 22.8), a))
	# 낮은 벽 (길 건너 엄폐)
	_box(_rot(Vector3(2.5, 0.6, 17.0), a), _rot_size(Vector3(0.5, 1.2, 4.0), a), concrete)
	covers.append(_rot(Vector3(3.6, 0, 17.0), a))


## 크기를 90° 단위 회전에 맞춰 (x·z 바꿈)
func _rot_size(s: Vector3, a: float) -> Vector3:
	var q := int(round(a / (PI * 0.5))) % 4
	return Vector3(s.z, s.y, s.x) if q % 2 == 1 else s


func _container(p: Vector3, a: float, col: Color) -> void:
	_box(p + Vector3(0, 1.3, 0), _rot_size(Vector3(6.0, 2.6, 2.4), a), col)
	if server:
		return
	# 골판 무늬 (보기만)
	for i in 7:
		var u := -2.7 + i * 0.9
		_box(p + _rot(Vector3(u, 1.3, 0), a), _rot_size(Vector3(0.12, 2.5, 2.46), a), col.darkened(0.18), false)


func _car(p: Vector3, a: float, col: Color) -> void:
	_box(p + Vector3(0, 0.65, 0), _rot_size(Vector3(4.2, 0.9, 1.9), a), col)
	_box(p + _rot(Vector3(-0.2, 1.35, 0), a), _rot_size(Vector3(2.2, 0.6, 1.7), a), Color(0.75, 0.88, 0.95))
	if server:
		return
	for s in [Vector3(1.3, 0.35, 0.95), Vector3(-1.3, 0.35, 0.95), Vector3(1.3, 0.35, -0.95), Vector3(-1.3, 0.35, -0.95)]:
		_box(p + _rot(s, a), _rot_size(Vector3(0.7, 0.7, 0.3), a), Color(0.15, 0.15, 0.18), false)


## 경기장 가장자리 낮은 울타리 (밖으로 못 나가게 — 보이는 높이는 낮고 충돌은 높게)
func _fence() -> void:
	var c := Color(0.95, 0.95, 0.95)
	for side in 4:
		var n := _side_normal(side)
		var tg := Vector3(-n.z, 0, n.x)
		_box(n * (HALF + 0.3) + Vector3(0, 0.5, 0), _along(tg, HALF * 2.0 + 0.6, 1.0), c)
		if true:
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = _along(tg, HALF * 2.0 + 0.6, 8.0)
			cs.shape = sh
			cs.position = n * (HALF + 0.3) + Vector3(0, 4.0, 0)
			_body.add_child(cs)


# ---------------------------------------------------------------- 도우미
func _mat(c: Color) -> Material:
	var key := c.to_html()
	if not _mats.has(key):
		_mats[key] = Toon.make(c, {"rim_strength": 0.1, "detail": 0.05})
	return _mats[key]


func _water_mat() -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.35, 0.7, 1.0, 0.75)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = Color(0.1, 0.3, 0.5)
	return m


func _box(center: Vector3, size: Vector3, c: Color, solid: bool = true) -> void:
	_box_raw(Transform3D(Basis(), center), size, c, solid)


## 건물 좌표(t) 안의 상자 (t 의 회전은 90° 단위라 크기도 그대로 돌림)
func _box_t(t: Transform3D, local: Vector3, size: Vector3, c: Color, solid: bool = true) -> void:
	_box_raw(Transform3D(t.basis, t * local), size, c, solid)


func _box_raw(t: Transform3D, size: Vector3, c: Color, solid: bool = true) -> void:
	if solid:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.transform = t
		_body.add_child(cs)
	if server:
		return
	var key := c.to_html()
	if not _boxes.has(key):
		_boxes[key] = [c, []]
	(_boxes[key][1] as Array).append([t, size])


func _cyl(center: Vector3, r: float, h: float, c: Color, seg: int) -> void:
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = r
	sh.height = h
	cs.shape = sh
	cs.position = center
	_body.add_child(cs)
	if server:
		return
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = seg
	m.rings = 1
	_mesh_mat(m, center, _mat(c))


func _mesh_mat(m: Mesh, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	add_child(mi)


## 재질별로 상자를 한 메시로
func _flush() -> void:
	if server:
		return
	for key in _boxes:
		var c: Color = _boxes[key][0]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for e in _boxes[key][1]:
			var bm := BoxMesh.new()
			bm.size = e[1]
			st.append_from(bm, 0, e[0])
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = _mat(c)
		add_child(mi)
	_boxes.clear()
