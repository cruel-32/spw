extends Node3D
## 워터그라운드 경기장: 길로 나뉜 도시 블록(블록 수 × 38m, 인원이 많을수록 넓게) — 블록마다 고층 건물(3~5층,
## 안에 경사로·창문·옥상) / 컨테이너 마당 / 주차장 / 공원, 가운데 분수 광장, 길가 엄폐물, 아이템 자리
## 모든 단단한 것은 _body(StaticBody3D, 충돌층 1) 하나에 — 봇 길찾기 그물도 여기서 굽는다
## 같은 입력이면 늘 같은 모양 (서버·클라이언트가 따로 지어도 같음)

const Toon := preload("res://scripts/world/toon.gd")

const BLOCK := 38.0                ## 도시 블록 한 변 (블록 사이 길 폭 ROAD 포함)
const ROAD := 8.0
const FLOOR_H := 4.0               ## 건물 층 높이
const SLAB := 0.3
const WALL_T := 0.3
const TOWER := 10.0                ## 건물 한 변
const RAMP_W := 2.0

var server := false
var half := 76.0                   ## 경기장 반폭 (m) = 블록 수 × 19
var blocks := 4
var spawns: Array = []             ## 다시 나오는 자리 (경기장 가장자리)
var towers: Array = []             ## [{c: 가운데, floors: 층 수, color}]
var lookouts: Array = []           ## 봇이 올라가 볼 만한 자리 (옥상·창가·컨테이너 위)
var covers: Array = []             ## 봇이 숨을 만한 자리 (엄폐물 옆)
var item_spots: Array = []         ## 아이템이 나오는 자리 (길·마당·옥상)
var doors: Array = []              ## 건물 1층 문 [{p, n, tg, open, leaves}] (자동문은 보기만)
var gadgets: Array = []            ## 장치 [{t: cannon/tramp/track/hole/geyser, p, dir, ...}] — 날리기 판정은 water_game
var _body: StaticBody3D
var _boxes := {}
var _cylinders := {}
var _mats := {}
var _rng := RandomNumberGenerator.new()


## n_blocks × n_blocks 도시. 블록마다 건물·컨테이너 마당·주차장·공원 중 하나 (모두 같은 씨앗 → 서버·클라이언트 같은 모양)
func build(is_server: bool, n_blocks: int) -> void:
	server = is_server
	blocks = n_blocks
	half = n_blocks * BLOCK * 0.5
	_rng.seed = 2024 + n_blocks * 17
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	_ground()
	# 블록 종류: 고층 건물 하나 35%, 건물 둘 25%, 나머지는 마당·주차장·공원 (가운데는 광장 — 블록 수가 짝수면 길 교차로에 분수)
	var kinds: Array = []
	var cells := n_blocks * n_blocks
	var n_tower := int(round(cells * 0.35))
	var n_twin := int(round(cells * 0.25))
	for i in cells:
		if i < n_tower:
			kinds.append("tower")
		elif i < n_tower + n_twin:
			kinds.append("twin")
		else:
			kinds.append(["yard", "parking", "park"][i % 3])
	# 섞기 (같은 씨앗)
	for i in range(cells - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t = kinds[i]
		kinds[i] = kinds[j]
		kinds[j] = t
	var cols := [Color(0.55, 0.82, 0.78), Color(0.98, 0.72, 0.58), Color(0.72, 0.66, 0.92), Color(0.6, 0.78, 0.98),
		Color(0.95, 0.86, 0.55), Color(0.75, 0.9, 0.6)]
	for bx in n_blocks:
		for bz in n_blocks:
			var c := Vector3(-half + BLOCK * (bx + 0.5), 0, -half + BLOCK * (bz + 0.5))
			var a := _rng.randi_range(0, 3) * PI * 0.5
			var k: String = kinds[bx * n_blocks + bz]
			if n_blocks % 2 == 1 and bx == n_blocks / 2 and bz == n_blocks / 2:
				k = "plaza"
			match k:
				"tower":
					_block_tower(c, a, cols[_rng.randi_range(0, cols.size() - 1)])
				"twin":
					_block_twin(c, a, cols[_rng.randi_range(0, cols.size() - 1)], cols[_rng.randi_range(0, cols.size() - 1)])
				"yard":
					_block_yard(c, a)
				"parking":
					_block_parking(c, a)
				"park":
					_block_park(c, a)
				"plaza":
					_plaza(c)
	if n_blocks % 2 == 0:
		_plaza(Vector3.ZERO)
	_place_cannons()
	_place_holes()
	_road_cover()
	_fence()
	# 다시 나오는 자리: 울타리 안쪽 둘레 10m 간격
	var step := 10.0
	var m := half - 3.0
	var u := -m + 4.0
	while u <= m - 4.0:
		for p in [Vector3(u, 0, -m), Vector3(u, 0, m), Vector3(-m, 0, u), Vector3(m, 0, u)]:
			spawns.append(p)
		u += step
	_flush()


func _rot(v: Vector3, a: float) -> Vector3:
	return v.rotated(Vector3.UP, a)


## 블록 좌표(가운데 c, a 만큼 돌림) → 경기장 좌표
func _bp(c: Vector3, a: float, local: Vector3) -> Vector3:
	return c + _rot(local, a)


# ---------------------------------------------------------------- 바닥 · 길
## 블록 사이 길 (아스팔트 + 보도 + 흰 점선). 보기만 (얇게)
func _ground() -> void:
	var road := Color(0.36, 0.38, 0.42)
	var walk := Color(0.78, 0.76, 0.7)
	var line := Color(0.95, 0.95, 0.9)
	for i in range(1, blocks):
		var x := -half + BLOCK * i
		_box(Vector3(x, 0.02, 0), Vector3(ROAD, 0.04, half * 2.0), road, false)
		_box(Vector3(0, 0.02, x), Vector3(half * 2.0, 0.04, ROAD), road, false)
		for sd: float in [-1.0, 1.0]:
			_box(Vector3(x + sd * (ROAD * 0.5 + 1.0), 0.03, 0), Vector3(2.0, 0.06, half * 2.0), walk, false)
			_box(Vector3(0, 0.03, x + sd * (ROAD * 0.5 + 1.0)), Vector3(half * 2.0, 0.06, 2.0), walk, false)
		var n := int(half * 2.0 / 2.4)
		for j in n:
			var u := -half + 1.2 + j * 2.4
			if _near_cross(u):
				continue
			_box(Vector3(x, 0.05, u), Vector3(0.18, 0.02, 1.1), line, false)
			_box(Vector3(u, 0.05, x), Vector3(1.1, 0.02, 0.18), line, false)
	# 길 교차로마다 아이템 자리 (가운데 분수 빼고)
	for i in range(1, blocks):
		for j in range(1, blocks):
			var p := Vector3(-half + BLOCK * i, 0, -half + BLOCK * j)
			if p.length() < 1.0:
				continue
			item_spots.append(p)


func _near_cross(u: float) -> bool:
	for i in range(1, blocks):
		if absf(u - (-half + BLOCK * i)) < ROAD * 0.5 + 2.0:
			return true
	return false


## 광장: 둥근 분수(허리 높이 엄폐) + 기둥 + 네 모서리 화단
func _plaza(c: Vector3) -> void:
	var stone := Color(0.85, 0.83, 0.78)
	_cyl(c + Vector3(0, 0.45, 0), 3.4, 0.9, stone, 24)
	if not server:
		var water := CylinderMesh.new()
		water.top_radius = 3.0
		water.bottom_radius = 3.0
		water.height = 0.1
		water.radial_segments = 32
		_mesh_mat(water, c + Vector3(0, 0.88, 0), _water_mat())
	_cyl(c + Vector3(0, 1.8, 0), 0.6, 2.8, stone, 12)
	_cyl(c + Vector3(0, 3.3, 0), 1.3, 0.25, stone, 16)
	for q in 4:
		var a := q * PI * 0.5
		covers.append(c + _rot(Vector3(4.6, 0, 0), a))
		var fp := c + _rot(Vector3(9.5, 0, 9.5), a)
		_box(fp + Vector3(0, 0.5, 0), Vector3(3.2, 1.0, 3.2), Color(0.66, 0.6, 0.52))
		_box(fp + Vector3(0, 1.02, 0), Vector3(2.8, 0.06, 2.8), Color(0.35, 0.62, 0.3), false)
		covers.append(c + _rot(Vector3(7.4, 0, 9.5), a))
	item_spots.append(c + Vector3(5.5, 0, 5.5))
	item_spots.append(c + Vector3(-5.5, 0, -5.5))
	for q in 4:
		_geyser(c + _rot(Vector3(0, 0, 6.6), q * PI * 0.5 + PI * 0.25))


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
	item_spots.append(t * Vector3(-last_side * 2.5, top + 0.1, -2.5))
	item_spots.append(t * Vector3(0, 0.15, 0))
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
	# 구멍들 [가운데 위치(벽 따라), 폭, 아래, 위]
	# 1층은 네 면 모두 문 (앞뒤는 가운데, 옆은 경사로 높은 쪽 아래로 — 경사로 밑으로 지나다님)
	var holes: Array = []
	if ground and (side == 0 or side == 2):
		holes.append([0.0, 2.2, 0.0, 2.8])
		holes.append([-3.2, 1.5, 1.0, 2.3])
		holes.append([3.2, 1.5, 1.0, 2.3])
		_door(t, base, n, tg, 0.0, trim)
	elif ground:
		holes.append([-2.4, 2.2, 0.0, 2.8])
		holes.append([2.6, 1.8, 1.0, 2.3])
		_door(t, base, n, tg, -2.4, trim)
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


## 문: 문틀·차양(보기만) + 자동문 두 짝 (사람이 다가가면 옆으로 열림 — 보기만, 막지 않음)
func _door(t: Transform3D, base: Vector3, n: Vector3, tg: Vector3, u: float, trim: Color) -> void:
	var c := base + tg * u
	var frame := trim.darkened(0.2)
	_box_t(t, c + n * 0.18 + tg * 1.18 + Vector3(0, 1.45, 0), _along(tg, 0.16, 2.9) + Vector3(0, 0, 0), frame, false)
	_box_t(t, c + n * 0.18 - tg * 1.18 + Vector3(0, 1.45, 0), _along(tg, 0.16, 2.9), frame, false)
	_box_t(t, c + n * 0.18 + Vector3(0, 2.88, 0), _along(tg, 2.52, 0.16), frame, false)
	# 차양 (밖으로 1.2m)
	var aw := Vector3(maxf(absf(tg.x) * 3.2, absf(n.x) * 1.3), 0.14, maxf(absf(tg.z) * 3.2, absf(n.z) * 1.3))
	_box_t(t, c + n * 0.75 + Vector3(0, 3.15, 0), aw, Color(0.95, 0.45, 0.4), false)
	var wp := t * (c + n * 0.02)        # 경기장 안 좌표
	doors.append({"p": wp, "n": (t.basis * n).normalized(), "tg": (t.basis * tg).normalized(), "open": 0.0, "leaves": []})
	covers.append(t * (c + n * 1.8))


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


# ---------------------------------------------------------------- 블록 (가운데 c, 90° 단위 a 만큼 돌림, 안쪽 ±13m)
const CRATE := Color(0.78, 0.58, 0.34)
const CONCRETE := Color(0.74, 0.74, 0.72)
const SAND := Color(0.76, 0.68, 0.5)
const CONT_COLS := [Color(0.85, 0.3, 0.28), Color(0.25, 0.52, 0.8), Color(0.3, 0.68, 0.38), Color(0.95, 0.72, 0.22)]


## 건물 블록: 한쪽에 고층 건물(3~5층), 나머지에 컨테이너·차·모래주머니·상자
func _block_tower(c: Vector3, a: float, col: Color) -> void:
	_tower(_bp(c, a, Vector3(-5.5, 0, -5.5)), _rng.randi_range(4, 6), col, a)
	_tramp(_bp(c, a, Vector3(2.5, 0, -9.0)))
	var cc := _rng.randi_range(0, 3)
	_container(_bp(c, a, Vector3(6.5, 0, -7.0)), a + PI * 0.5, CONT_COLS[cc])
	covers.append(_bp(c, a, Vector3(4.0, 0, -7.0)))
	_car(_bp(c, a, Vector3(6.0, 0, 7.5)), a, Color(0.95, 0.45, 0.4) if cc % 2 == 0 else Color(0.4, 0.7, 0.95))
	covers.append(_bp(c, a, Vector3(6.0, 0, 5.5)))
	_sandbags(_bp(c, a, Vector3(-6.0, 0, 9.0)), a)
	_crates(_bp(c, a, Vector3(11.0, 0, 1.0)), a)
	item_spots.append(_bp(c, a, Vector3(7.0, 0, 1.5)))
	item_spots.append(_bp(c, a, Vector3(-9.5, 0, 5.0)))


## 건물 둘 블록: 대각선 두 귀퉁이에 낮은 건물(2~4층), 나머지 귀퉁이에 컨테이너·차, 사이에 트램펄린
func _block_twin(c: Vector3, a: float, col1: Color, col2: Color) -> void:
	_tower(_bp(c, a, Vector3(-6.0, 0, -6.0)), _rng.randi_range(2, 4), col1, a)
	_tower(_bp(c, a, Vector3(6.0, 0, 6.0)), _rng.randi_range(2, 4), col2, a + PI)
	_container(_bp(c, a, Vector3(7.5, 0, -7.0)), a + PI * 0.5, CONT_COLS[_rng.randi_range(0, 3)])
	covers.append(_bp(c, a, Vector3(5.0, 0, -7.0)))
	_car(_bp(c, a, Vector3(-7.0, 0, 8.0)), a, Color(0.95, 0.85, 0.4))
	covers.append(_bp(c, a, Vector3(-7.0, 0, 6.0)))
	_tramp(_bp(c, a, Vector3(-8.5, 0, 3.2)))
	item_spots.append(_bp(c, a, Vector3(1.5, 0, -1.5)))


## 컨테이너 마당: 두 개 나란히 + 하나 위에(상자 계단으로 오름), 상자 더미, 낮은 벽
func _block_yard(c: Vector3, a: float) -> void:
	var k := _rng.randi_range(0, 3)
	_container(_bp(c, a, Vector3(0, 0, -6.4)), a, CONT_COLS[k])
	_container(_bp(c, a, Vector3(0, 0, -3.7)), a, CONT_COLS[(k + 1) % 4])
	_container(_bp(c, a, Vector3(0, 2.6, -5.05)), a, CONT_COLS[(k + 2) % 4])
	_box(_bp(c, a, Vector3(4.0, 0.6, -3.5)), Vector3(1.2, 1.2, 1.2), CRATE)
	_box(_bp(c, a, Vector3(5.2, 0.6, -3.5)), Vector3(1.2, 1.2, 1.2), CRATE)
	_box(_bp(c, a, Vector3(5.2, 1.8, -3.5)), Vector3(1.2, 1.2, 1.2), CRATE)
	lookouts.append(_bp(c, a, Vector3(0, 5.3, -5.05)))
	item_spots.append(_bp(c, a, Vector3(-1.5, 5.3, -5.05)))
	covers.append(_bp(c, a, Vector3(0, 0, -9.0)))
	covers.append(_bp(c, a, Vector3(0, 0, -1.4)))
	_crates(_bp(c, a, Vector3(-9.0, 0, 6.0)), a)
	_crates(_bp(c, a, Vector3(9.0, 0, 7.0)), a + PI)
	_box(_bp(c, a, Vector3(0, 0.6, 7.0)), _rot_size(Vector3(5.0, 1.2, 0.5), a), CONCRETE)
	covers.append(_bp(c, a, Vector3(0, 0, 8.2)))
	_barrier_l(_bp(c, a, Vector3(-9.0, 0, -9.5)), a)
	item_spots.append(_bp(c, a, Vector3(0, 0, 3.0)))
	item_spots.append(_bp(c, a, Vector3(10.0, 0, -10.0)))


## 주차장: 차 두 줄, 콘크리트 방벽, 물탱크
func _block_parking(c: Vector3, a: float) -> void:
	var car_cols := [Color(0.95, 0.45, 0.4), Color(0.4, 0.7, 0.95), Color(0.95, 0.85, 0.4), Color(0.5, 0.85, 0.55), Color(0.9, 0.9, 0.92)]
	for row: float in [-6.0, 4.0]:
		for i in 3:
			if _rng.randf() < 0.25:
				continue
			var x := -7.0 + i * 7.0
			_car(_bp(c, a, Vector3(x, 0, row)), a + (PI if _rng.randf() < 0.5 else 0.0), car_cols[_rng.randi_range(0, car_cols.size() - 1)])
			covers.append(_bp(c, a, Vector3(x, 0, row + 2.0)))
	_barrier_l(_bp(c, a, Vector3(9.0, 0, 10.0)), a)
	_cyl(_bp(c, a, Vector3(-10.0, 1.3, 10.0)), 1.4, 2.6, Color(0.55, 0.75, 0.9), 16)
	covers.append(_bp(c, a, Vector3(-10.0, 0, 7.8)))
	_sandbags(_bp(c, a, Vector3(10.0, 0, -11.0)), a + PI)
	item_spots.append(_bp(c, a, Vector3(0, 0, -1.0)))
	item_spots.append(_bp(c, a, Vector3(-10.5, 0, -10.5)))


## 공원: 화단, 정자(지붕 있는 낮은 건물), 물탱크, 낮은 벽
func _block_park(c: Vector3, a: float) -> void:
	for q in 4:
		var aa := a + q * PI * 0.5
		var p := _bp(c, aa, Vector3(7.5, 0, 7.5))
		_box(p + Vector3(0, 0.5, 0), Vector3(3.6, 1.0, 3.6), Color(0.66, 0.6, 0.52))
		_box(p + Vector3(0, 1.02, 0), Vector3(3.2, 0.06, 3.2), Color(0.35, 0.62, 0.3), false)
		covers.append(_bp(c, aa, Vector3(5.2, 0, 7.5)))
	# 정자: 기둥 넷 + 지붕 (올라갈 수 있게 상자 계단)
	var wood := Color(0.62, 0.45, 0.3)
	for q in 4:
		_box(_bp(c, a + q * PI * 0.5, Vector3(2.2, 1.5, 2.2)), Vector3(0.4, 3.0, 0.4), wood)
	_box(_bp(c, a, Vector3(0, 3.15, 0)), Vector3(6.0, 0.3, 6.0), Color(0.8, 0.4, 0.35))
	_box(_bp(c, a, Vector3(3.8, 0.6, 0)), Vector3(1.2, 1.2, 1.2), CRATE)
	_box(_bp(c, a, Vector3(5.0, 0.6, 0)), Vector3(1.2, 1.2, 1.2), CRATE)
	_box(_bp(c, a, Vector3(5.0, 1.8, 0)), Vector3(1.2, 1.2, 1.2), CRATE)
	lookouts.append(_bp(c, a, Vector3(0, 3.35, 0)))
	item_spots.append(_bp(c, a, Vector3(0, 0, 0)))
	item_spots.append(_bp(c, a, Vector3(-1.5, 3.35, -1.5)))
	_box(_bp(c, a, Vector3(-11.0, 0.6, 0)), _rot_size(Vector3(0.5, 1.2, 5.0), a), CONCRETE)
	covers.append(_bp(c, a, Vector3(-9.8, 0, 0)))
	_tramp(_bp(c, a, Vector3(0, 0, -9.0)))
	_geyser(_bp(c, a, Vector3(0, 0, 9.0)))


## 길: 구간(교차로 사이)마다 가속 트랙 30% / 엄폐물(차·방벽·모래주머니) 35% / 빈 길. 발사대 근처는 비움
func _road_cover() -> void:
	for i in range(1, blocks):
		var x := -half + BLOCK * i
		for j in blocks:
			for vert: bool in [true, false]:
				var mid := -half + BLOCK * (j + 0.5)
				var seg_c := Vector3(x, 0, mid) if vert else Vector3(mid, 0, x)
				var near_cannon := false
				for g in gadgets:
					if String(g.t) == "cannon" and (g.p as Vector3).distance_to(seg_c) < 22.0:
						near_cannon = true
				if near_cannon:
					continue
				var r := _rng.randf()
				var along := Vector3(0, 0, 1) if vert else Vector3(1, 0, 0)
				var side := Vector3(1, 0, 0) if vert else Vector3(0, 0, 1)
				if r < 0.3:
					var d := along * (1.0 if _rng.randf() < 0.5 else -1.0)
					_track(seg_c - side * 1.9, d, 20.0)
				elif r < 0.65:
					var u := _rng.randf_range(-6.0, 6.0)
					var p := seg_c + along * u
					match _rng.randi_range(0, 2):
						0:
							_car(p + side * 2.0, 0.0 if not vert else PI * 0.5, Color(0.95, 0.6, 0.35))
							covers.append(p - side * 0.5)
						1:
							_box(p - side * 1.5 + Vector3(0, 0.55, 0), Vector3(3.0, 1.1, 0.6) if not vert else Vector3(0.6, 1.1, 3.0), CONCRETE)
							covers.append(p - side * 2.8)
						_:
							_sandbags(p, 0.0 if vert else PI * 0.5)
							covers.append(p - side * 2.0)


# ---------------------------------------------------------------- 장치 (날리기 판정은 water_game._gadgets_tick)
## 발사대(대포): 네 변 가장자리 길 끝에서 안쪽을 향함. 4초마다 위에 선 사람을 포탄처럼 날림
func _place_cannons() -> void:
	if blocks < 2:
		return
	for sd in 4:
		var a := sd * PI * 0.5
		var p := _rot(Vector3(-half + BLOCK, 0, half - 9.0), a)
		var d := _rot(Vector3(0, 0, -1), a)
		_cannon(p, d, sd)


func _cannon(p: Vector3, d: Vector3, idx: int) -> void:
	var a := atan2(d.x, d.z)
	_box(p + Vector3(0, 0.15, 0), Vector3(3.2, 0.3, 3.2), Color(0.35, 0.38, 0.45))
	_box(p + Vector3(0, 0.31, 0), Vector3(2.6, 0.04, 2.6), Color(0.95, 0.75, 0.2), false)
	var g := {"t": "cannon", "p": p + Vector3(0, 0.3, 0), "dir": d, "phase": idx * 0.9, "period": 4.0, "last": -1, "barrel": null, "lights": []}
	if not server:
		var pivot := Node3D.new()
		pivot.position = p + Vector3(0, 0.32, 0) - d * 1.9
		pivot.rotation.y = a
		add_child(pivot)
		var barrel := Node3D.new()
		barrel.rotation.x = 0.75             # +Y(포신)를 앞(dir)쪽 위로
		pivot.add_child(barrel)
		var bm := CylinderMesh.new()
		bm.top_radius = 0.55
		bm.bottom_radius = 0.7
		bm.height = 2.4
		bm.radial_segments = 14
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = _mat(Color(0.3, 0.32, 0.4))
		mi.position = Vector3(0, 1.2, 0)
		barrel.add_child(mi)
		var rim := TorusMesh.new()
		rim.inner_radius = 0.45
		rim.outer_radius = 0.68
		var ri := MeshInstance3D.new()
		ri.mesh = rim
		ri.material_override = _mat(Color(0.95, 0.75, 0.2))
		ri.position = Vector3(0, 2.4, 0)
		barrel.add_child(ri)
		var wheel := CylinderMesh.new()
		wheel.top_radius = 0.6
		wheel.bottom_radius = 0.6
		wheel.height = 0.25
		for sx: float in [-0.8, 0.8]:
			var w := MeshInstance3D.new()
			w.mesh = wheel
			w.material_override = _mat(Color(0.55, 0.35, 0.2))
			w.position = Vector3(sx, 0.55, 0)
			w.rotation.z = PI * 0.5
			pivot.add_child(w)
		g.barrel = barrel
		# 패드 둘레 불빛 4개: 하나씩 켜지다 다 켜지면 발사
		for k in 4:
			var lm := SphereMesh.new()
			lm.radius = 0.16
			lm.height = 0.32
			var l := MeshInstance3D.new()
			l.mesh = lm
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.3, 0.3, 0.3)
			m.emission_enabled = true
			m.emission = Color(0, 0, 0)
			l.material_override = m
			l.position = p + _rot(Vector3(-1.2 + k * 0.8, 0.4, 1.45), a)
			add_child(l)
			g.lights.append(m)
	gadgets.append(g)


## 트램펄린: 밟으면 높이 튀어 오름 (2층 창문 높이까지)
func _tramp(p: Vector3) -> void:
	_box(p + Vector3(0, 0.2, 0), Vector3(2.8, 0.4, 2.8), Color(0.25, 0.3, 0.45))
	var g := {"t": "tramp", "p": p + Vector3(0, 0.4, 0), "half": 1.35, "squash": 0.0, "mem": null}
	if not server:
		var mem := MeshInstance3D.new()
		var mm := BoxMesh.new()
		mm.size = Vector3(2.4, 0.06, 2.4)
		mem.mesh = mm
		mem.material_override = _mat(Color(0.2, 0.75, 0.95))
		mem.position = p + Vector3(0, 0.43, 0)
		add_child(mem)
		g.mem = mem
	gadgets.append(g)


## 가속 트랙: 밟는 동안 화살표 방향으로 빠르게 밀림 (보기만 — 충돌 없음, 화살표가 흐름)
func _track(p: Vector3, d: Vector3, length: float) -> void:
	var w := 3.0
	var size := Vector3(absf(d.x) * length + absf(d.z) * w, 0.04, absf(d.z) * length + absf(d.x) * w)
	_box(p + Vector3(0, 0.07, 0), size, Color(0.2, 0.22, 0.3), false)
	var g := {"t": "track", "p": p + Vector3(0, 0.07, 0), "dir": d, "len": length, "w": w, "arrows": []}
	if not server:
		var a := atan2(d.x, d.z)
		var n := int(length / 2.5)
		for i in n:
			var ar := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3(1.6, 1.1, 0.05)
			ar.mesh = pm
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(1.0, 0.85, 0.2)
			ar.material_override = m
			ar.rotation = Vector3(PI * 0.5, a, 0)        # 꼭짓점이 dir(밀리는 방향)을 가리키게
			add_child(ar)
			g.arrows.append(ar)
	gadgets.append(g)


## 맨홀 순간이동: 짝끼리 연결 (경기장 반대편). 들어가면 짝 맨홀에서 튀어나옴
func _place_holes() -> void:
	if blocks < 2:
		return
	var e := half - BLOCK
	var pairs := [[Vector3(-e, 0, -e), Vector3(e, 0, e)], [Vector3(-e, 0, e), Vector3(e, 0, -e)]]
	for pr in pairs:
		var i0 := gadgets.size()
		_hole(pr[0] + Vector3(2.6, 0, 2.6), i0 + 1)
		_hole(pr[1] + Vector3(-2.6, 0, -2.6), i0)


func _hole(p: Vector3, pair: int) -> void:
	_box(p + Vector3(0, 0.06, 0), Vector3(1.9, 0.06, 1.9), Color(0.3, 0.3, 0.32), false)
	var g := {"t": "hole", "p": p + Vector3(0, 0.08, 0), "pair": pair, "ring": null}
	if not server:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.6
		tm.outer_radius = 0.85
		ring.mesh = tm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.6, 0.35, 1.0)
		ring.material_override = m
		ring.position = p + Vector3(0, 0.12, 0)
		ring.scale = Vector3(1, 0.4, 1)
		add_child(ring)
		g.ring = ring
	gadgets.append(g)


## 물기둥(간헐천): 7초마다 1.3초 동안 솟구침 — 그 위에 있으면 하늘 높이
func _geyser(p: Vector3) -> void:
	_cyl(p + Vector3(0, 0.12, 0), 1.1, 0.24, Color(0.6, 0.6, 0.62), 16)
	var g := {"t": "geyser", "p": p + Vector3(0, 0.24, 0), "phase": fposmod(p.x * 0.37 + p.z * 0.21, 7.0), "period": 7.0, "col": null}
	if not server:
		var col := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.5
		cm.bottom_radius = 0.85
		cm.height = 1.0
		cm.radial_segments = 14
		col.mesh = cm
		col.material_override = _water_mat()
		col.position = p + Vector3(0, 0.24, 0)
		col.visible = false
		add_child(col)
		g.col = col
	gadgets.append(g)


## 보이기만: 자동문 열림, 대포 불빛·반동, 트랙 화살표 흐름, 맨홀 회전, 물기둥, 트램펄린 출렁
func animate(now: float, delta: float, people: Array) -> void:
	if server:
		return
	for d in doors:
		if d.leaves.is_empty():
			for k in 2:
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(1.1, 2.7, 0.06)
				mi.mesh = bm
				var m := StandardMaterial3D.new()
				m.albedo_color = Color(0.65, 0.85, 0.95, 0.55)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mi.material_override = m
				mi.rotation.y = atan2(d.n.x, d.n.z)
				add_child(mi)
				d.leaves.append(mi)
		var near := false
		for f in people:
			if (f as Node3D).global_position.distance_to(global_position + (d.p as Vector3)) < 3.5:
				near = true
				break
		d.open = move_toward(float(d.open), 1.0 if near else 0.0, delta * 3.0)
		for k in 2:
			var sgn := -1.0 if k == 0 else 1.0
			(d.leaves[k] as Node3D).position = (d.p as Vector3) + Vector3(0, 1.36, 0) + (d.tg as Vector3) * sgn * (0.55 + float(d.open) * 1.0)
	for g in gadgets:
		match String(g.t):
			"cannon":
				var cyc := fposmod(now + float(g.phase), float(g.period)) / float(g.period)
				for k in g.lights.size():
					var on := cyc >= float(k) / 4.0
					(g.lights[k] as StandardMaterial3D).emission = Color(1.0, 0.45, 0.2) * 2.0 if on else Color(0, 0, 0)
				if g.barrel:
					var rec := clampf(1.0 - cyc * 8.0, 0.0, 1.0)
					(g.barrel as Node3D).rotation.x = 0.75 - rec * 0.25
			"track":
				var n: int = g.arrows.size()
				for i in n:
					var u := fposmod(float(i) * 2.5 + now * 6.0, float(g.len)) - float(g.len) * 0.5
					(g.arrows[i] as Node3D).position = (g.p as Vector3) + (g.dir as Vector3) * u + Vector3(0, 0.04, 0)
			"hole":
				if g.ring:
					(g.ring as Node3D).rotation.y += delta * 3.0
			"geyser":
				if g.col:
					var cyc2 := fposmod(now + float(g.phase), float(g.period))
					var up := cyc2 < 1.3
					var c: MeshInstance3D = g.col
					c.visible = up or cyc2 > float(g.period) - 0.6
					var hgt := 9.0 if up else 0.4 + (cyc2 - (float(g.period) - 0.6)) * 0.8
					if up:
						hgt = 9.0 * clampf(cyc2 / 0.25, 0.1, 1.0) * (1.0 if cyc2 < 1.0 else clampf((1.3 - cyc2) / 0.3, 0.05, 1.0))
					c.scale = Vector3(1, maxf(hgt, 0.05), 1)
					c.position = (g.p as Vector3) + Vector3(0, maxf(hgt, 0.05) * 0.5, 0)
			"tramp":
				if g.mem:
					g.squash = maxf(float(g.squash) - delta * 3.0, 0.0)
					(g.mem as Node3D).position.y = (g.p as Vector3).y + 0.03 - sin(float(g.squash) * PI) * 0.25


func _sandbags(p: Vector3, a: float) -> void:
	for i in 5:
		var aa := -0.9 + i * 0.45
		var p2 := Vector3(sin(aa), 0, cos(aa)) * -2.4 + Vector3(0, 0.4, 0)
		_box(p + _rot(p2, a), _rot_size(Vector3(1.2, 0.8, 0.7), a), SAND)
	covers.append(p + _rot(Vector3(0, 0, 0.5), a))


func _crates(p: Vector3, a: float) -> void:
	for o in [Vector3(0, 0.7, 0), Vector3(1.4, 0.7, 0), Vector3(0.7, 2.1, 0), Vector3(0, 0.7, 1.4)]:
		_box(p + _rot(o, a), Vector3(1.4, 1.4, 1.4), CRATE)
	covers.append(p + _rot(Vector3(-1.4, 0, 0.6), a))


func _barrier_l(p: Vector3, a: float) -> void:
	_box(p + _rot(Vector3(0, 0.55, 0), a), _rot_size(Vector3(3.0, 1.1, 0.6), a), CONCRETE)
	_box(p + _rot(Vector3(-1.2, 0.55, 1.5), a), _rot_size(Vector3(0.6, 1.1, 2.4), a), CONCRETE)
	covers.append(p + _rot(Vector3(0.5, 0, 1.3), a))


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
		_box(n * (half + 0.3) + Vector3(0, 0.5, 0), _along(tg, half * 2.0 + 0.6, 1.0), c)
		if true:
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = _along(tg, half * 2.0 + 0.6, 8.0)
			cs.shape = sh
			cs.position = n * (half + 0.3) + Vector3(0, 4.0, 0)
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
	# 고정 원기둥도 같은 재질끼리 합친다. 충돌체는 각각 유지한다.
	var key := c.to_html()
	if not _cylinders.has(key):
		_cylinders[key] = [c, []]
	_cylinders[key][1].append([Transform3D(Basis(), center), m])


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
	for key in _cylinders:
		var batch := SurfaceTool.new()
		batch.begin(Mesh.PRIMITIVE_TRIANGLES)
		for entry in _cylinders[key][1]:
			batch.append_from(entry[1], 0, entry[0])
		_mesh_mat(batch.commit(), Vector3.ZERO, _mat(_cylinders[key][0]))
	_cylinders.clear()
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
