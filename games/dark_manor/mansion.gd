extends Node3D
## 깜깜 저택 맵 — 최대 12명용 3층 저택 하나를 코드로 짓고, 처음 인원에 따라 방을 열고 막는다 (기획서 9장)
##
## 평면 (층마다 같음, x = 동쪽, z = 남쪽, 단위 m)
##   북쪽 방 5개  z -19.5 ~ -11.5   (방마다 8 × 8m, x -20 ~ 20)
##   북쪽 복도    z -11.5 ~ -8
##   가운데 띠    z -8 ~ 8 : 서쪽 연결 복도(x -20~-16) · 가운데(x -16~16) · 동쪽 연결 복도(x 16~20)
##     1층 가운데 = 중앙 홀(회의실). 2·3층 가운데 = 탁 트인 갤러리
##   남쪽 복도    z 8 ~ 11.5
##   남쪽 방 5개  z 11.5 ~ 19.5
## 계단 (경사로)
##   1→2층: 서쪽 연결 복도(남→북으로 오름), 동쪽 연결 복도(북→남으로 오름) — 2층의 연결 복도 자리는 계단 구멍
##   2→3층: 2층 갤러리 안 두 개 (z -6~-2 동쪽으로, z 2~6 서쪽으로) — 3층일 때만
## 열린 방 = 처음 인원 × 2, 10명부터 3층 (층마다 고르게 나눔). 막힌 방은 문 자리가 벽
## 서버는 충돌만, 클라이언트는 보이는 것까지 (재질별로 메시를 하나로 합쳐 그리기 호출을 줄임)

const Toon := preload("res://scripts/world/toon.gd")

const H := 4.0                       ## 층 높이
const SLAB := 0.3                    ## 바닥판 두께
const WALL_T := 0.3
const DOOR_W := 1.6
const DOOR_H := 2.6
const HALF_X := 20.0
const HALF_Z := 19.5
const ROOM_W := 8.0
const ROOM_D := 8.0
const CORR_IN := 8.0                 ## 복도 안쪽 경계 (|z|)
const CORR_OUT := 11.5               ## 복도 바깥 경계 = 방 시작
const CONN_IN := 16.0                ## 연결 복도 안쪽 경계 (|x|)
const RAIL_H := 1.1
const SEATS := 12
const SEAT_R := 4.6                  ## 회의 자리 반지름

const ROOM_NAMES := [
	["응접실", "도서관", "식당", "부엌", "음악실", "온실", "당구장", "의무실", "창고", "세탁실"],
	["큰 침실", "서재", "아이 방", "손님 방", "욕실", "옷 방", "놀이방", "바느질 방", "작은 침실", "화장실"],
	["다락", "천문대", "화실", "장난감 창고", "시계탑 방", "골동품 방", "하인 방", "표본실", "보일러실", "비밀 방"],
]
## 한 층 안에서 방을 여는 순서 (가운데부터 양쪽으로, 북·남 번갈아) — 방 번호: 0~4 북쪽 서→동, 5~9 남쪽 서→동
const OPEN_ORDER := [2, 7, 0, 9, 4, 5, 1, 8, 3, 6]

const C_WALL := [Color(0.5, 0.4, 0.34), Color(0.4, 0.44, 0.5), Color(0.46, 0.38, 0.5)]
const C_ROOM_WALL := [Color(0.66, 0.52, 0.42), Color(0.46, 0.56, 0.52), Color(0.6, 0.48, 0.58), Color(0.68, 0.6, 0.42), Color(0.44, 0.5, 0.64)]
const C_FLOOR := [Color(0.55, 0.38, 0.25), Color(0.47, 0.33, 0.24), Color(0.52, 0.42, 0.3)]
const C_CORR := Color(0.55, 0.27, 0.27)          ## 복도 붉은 카펫
const C_HALL := Color(0.62, 0.52, 0.38)
const C_TRIM := Color(0.36, 0.24, 0.16)
const C_DOOR := Color(0.45, 0.28, 0.16)
const C_BOARD := Color(0.4, 0.3, 0.22)
const C_RAMP := Color(0.5, 0.33, 0.22)

var players := 6
var floors := 2
var server := false
var rooms: Array = []                ## {floor, idx, name, open, rect: Rect2(x,z,w,d), center: Vector3, door: int}
var doors: Array = []                ## {pos: Vector3 (가운데, 바닥), node: Node3D, panel: Node3D, open: bool, room: int, shape: CollisionShape3D, normal: Vector3}
var seats: Array = []                ## 회의 의자 [Vector3, 바라보는 방향 yaw]
var spawn_points: Array = []         ## 1층 열린 방 가운데들

var _body: StaticBody3D
var _boxes := {}                     ## 재질 키 → [[Transform3D, size]]
var _mats := {}


## 짓기 (players: 처음 인원)
func build(p: int, is_server: bool) -> void:
	players = clampi(p, 1, 12)
	server = is_server
	floors = 3 if players >= 10 else 2
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	_plan_rooms()
	for f in floors:
		_build_floor(f)
	_build_roof()
	_build_ramps()
	_build_hall()
	_flush_meshes()


# ================================================================ 방 계획
func _plan_rooms() -> void:
	var total := players * 2
	var per := []
	for f in floors:
		per.append(total / floors + (1 if f < total % floors else 0))
	for f in floors:
		var open_set := {}
		for k in mini(int(per[f]), 10):
			open_set[OPEN_ORDER[k]] = true
		for i in 10:
			var north := i < 5
			var col := i % 5
			var x0 := -HALF_X + col * ROOM_W
			var z0 := -HALF_Z if north else CORR_OUT
			var rect := Rect2(x0, z0, ROOM_W, ROOM_D)
			rooms.append({"floor": f, "idx": i, "name": String(ROOM_NAMES[f][i]), "open": open_set.has(i), "rect": rect,
					"north": north, "center": Vector3(x0 + ROOM_W * 0.5, f * H, z0 + ROOM_D * 0.5), "door": -1})
	for r in rooms:
		if r.floor == 0 and r.open:
			spawn_points.append(r.center)


func open_rooms() -> Array:
	return rooms.filter(func(r): return r.open)


## 그 위치가 어느 방 안인지 (없으면 -1)
func room_at(p: Vector3) -> int:
	var f := clampi(int(floor((p.y - global_position.y + 0.5) / H)), 0, floors - 1)
	var lp := p - global_position
	for i in rooms.size():
		var r: Dictionary = rooms[i]
		if int(r.floor) == f and (r.rect as Rect2).has_point(Vector2(lp.x, lp.z)):
			return i
	return -1


## 그 위치의 층·장소 이름 ("2층 서재", "1층 중앙 홀", "2층 복도")
func place_name(p: Vector3) -> String:
	var lp := p - global_position
	var f := clampi(int(floor((lp.y + 0.5) / H)), 0, floors - 1)
	var i := room_at(p)
	if i >= 0:
		return "%d층 %s" % [f + 1, rooms[i].name]
	if f == 0 and absf(lp.x) < CONN_IN and absf(lp.z) < CORR_IN:
		return "1층 중앙 홀"
	return "%d층 복도" % (f + 1)


# ================================================================ 층
func _build_floor(f: int) -> void:
	var y := f * H
	var wall_c: Color = C_WALL[f % C_WALL.size()]
	# 바닥판 (윗면 = y)
	for r in rooms:
		if int(r.floor) != f:
			continue
		var rect: Rect2 = r.rect
		_slab(rect, y, C_FLOOR[f % C_FLOOR.size()] if r.open else C_BOARD)
	_slab(Rect2(-HALF_X, -CORR_OUT, HALF_X * 2.0, CORR_OUT - CORR_IN), y, C_CORR)
	_slab(Rect2(-HALF_X, CORR_IN, HALF_X * 2.0, CORR_OUT - CORR_IN), y, C_CORR)
	if f != 1:                       # 2층 연결 복도 자리는 1→2층 계단 구멍
		_slab(Rect2(-HALF_X, -CORR_IN, HALF_X - CONN_IN, CORR_IN * 2.0), y, C_CORR)
		_slab(Rect2(CONN_IN, -CORR_IN, HALF_X - CONN_IN, CORR_IN * 2.0), y, C_CORR)
	if f == 0:
		_slab(Rect2(-CONN_IN, -CORR_IN, CONN_IN * 2.0, CORR_IN * 2.0), y, C_HALL)
	elif f == 2:
		# 3층 갤러리: 2→3층 계단 두 개 자리 구멍 (z -6~-2 의 x -10~6, z 2~6 의 x -6~10)
		_slab(Rect2(-CONN_IN, -CORR_IN, CONN_IN * 2.0, 2.0), y, C_HALL)            # z -8~-6
		_slab(Rect2(-CONN_IN, -6.0, 6.0, 4.0), y, C_HALL)                            # x -16~-10
		_slab(Rect2(6.0, -6.0, 10.0, 4.0), y, C_HALL)                                # x 6~16
		_slab(Rect2(-CONN_IN, -2.0, CONN_IN * 2.0, 4.0), y, C_HALL)                  # z -2~2
		_slab(Rect2(-CONN_IN, 2.0, 10.0, 4.0), y, C_HALL)                            # x -16~-6
		_slab(Rect2(10.0, 2.0, 6.0, 4.0), y, C_HALL)                                 # x 10~16
		_slab(Rect2(-CONN_IN, 6.0, CONN_IN * 2.0, 2.0), y, C_HALL)                   # z 6~8
		_rail_box(Vector3(-2.0, y, -6.0), Vector3(16.0, 0, 0))                     # 구멍 가장자리 난간
		_rail_box(Vector3(-2.0, y, -2.0), Vector3(16.0, 0, 0))
		_rail_box(Vector3(-10.0, y, -4.0), Vector3(0, 0, 4.0))
		_rail_box(Vector3(2.0, y, 2.0), Vector3(16.0, 0, 0))
		_rail_box(Vector3(2.0, y, 6.0), Vector3(16.0, 0, 0))
		_rail_box(Vector3(10.0, y, 4.0), Vector3(0, 0, 4.0))
	else:
		_slab(Rect2(-CONN_IN, -CORR_IN, CONN_IN * 2.0, CORR_IN * 2.0), y, C_HALL)
	# 바깥벽 (사방)
	_wall_x(-HALF_X, HALF_X, -HALF_Z - WALL_T * 0.5, y, H, wall_c)
	_wall_x(-HALF_X, HALF_X, HALF_Z + WALL_T * 0.5, y, H, wall_c)
	_wall_z(-HALF_Z, HALF_Z, -HALF_X - WALL_T * 0.5, y, H, wall_c)
	_wall_z(-HALF_Z, HALF_Z, HALF_X + WALL_T * 0.5, y, H, wall_c)
	# 방 사이 벽 + 복도 쪽 벽(문)
	for r in rooms:
		if int(r.floor) != f:
			continue
		var rect: Rect2 = r.rect
		var rc: Color = C_ROOM_WALL[(int(r.idx) + f * 3) % C_ROOM_WALL.size()]
		var rz0 := rect.position.y
		var rz1 := rect.position.y + rect.size.y
		if int(r.idx) % 5 != 4:
			_wall_z(rz0, rz1, rect.position.x + rect.size.x, y, H, rc)
		var door_z := rz1 if bool(r.north) else rz0
		var cx := rect.position.x + rect.size.x * 0.5
		var dx := cx + (1.6 if int(r.idx) % 2 == 0 else -1.6)        # 문은 가운데에서 조금 비켜서
		if r.open:
			_wall_x(rect.position.x, dx - DOOR_W * 0.5, door_z, y, H, rc)
			_wall_x(dx + DOOR_W * 0.5, rect.position.x + rect.size.x, door_z, y, H, rc)
			_box(Vector3(dx, y + (DOOR_H + H) * 0.5, door_z), Vector3(DOOR_W, H - DOOR_H, WALL_T), rc)
			r.door = _door(Vector3(dx, y, door_z), Vector3(0, 0, -1.0 if bool(r.north) else 1.0), rooms.find(r))
			_sign(Vector3(dx, y + DOOR_H + 0.55, door_z + (WALL_T * 0.5 + 0.03) * (1.0 if bool(r.north) else -1.0)),
					String(r.name), bool(r.north))
			_furnish(r)
		else:
			_wall_x(rect.position.x, rect.position.x + rect.size.x, door_z, y, H, rc)
			# 막힌 방: 판자 붙은 문 모양 (장식)
			_box(Vector3(dx, y + DOOR_H * 0.5, door_z + (0.2 if not bool(r.north) else -0.2) * -1.0), Vector3(DOOR_W + 0.3, DOOR_H, 0.1), C_BOARD, false)
			for k in 2:
				var plank := Transform3D(Basis(Vector3(0, 0, 1), 0.5 if k == 0 else -0.5), Vector3(dx, y + 1.3, door_z + (0.27 if not bool(r.north) else -0.27) * -1.0))
				_box_t(plank, Vector3(DOOR_W + 0.4, 0.22, 0.08), C_TRIM, false)
	# 1층: 중앙 홀 벽 (북·남에 큰 아치 두 개씩, 동·서는 계단이라 막힘)
	if f == 0:
		for zs in [-CORR_IN, CORR_IN]:
			var zz: float = zs + (WALL_T * 0.5 if zs < 0 else -WALL_T * 0.5)
			_wall_x(-CONN_IN, -10.0, zz, y, H, C_HALL)
			_wall_x(-6.0, 6.0, zz, y, H, C_HALL)
			_wall_x(10.0, CONN_IN, zz, y, H, C_HALL)
			for ax in [-8.0, 8.0]:
				_box(Vector3(ax, y + 3.4, zz), Vector3(4.0, H - 3.4, WALL_T), C_HALL)
		_wall_z(-CORR_IN, CORR_IN, -CONN_IN + WALL_T * 0.5, y, H, C_HALL)
		_wall_z(-CORR_IN, CORR_IN, CONN_IN - WALL_T * 0.5, y, H, C_HALL)
	elif f == 1:
		# 2층: 계단 구멍 둘레 난간 (갤러리 쪽·복도 끝 쪽)
		_rail_box(Vector3(-CONN_IN, y, 0.0), Vector3(0, 0, CORR_IN * 2.0))
		_rail_box(Vector3(CONN_IN, y, 0.0), Vector3(0, 0, CORR_IN * 2.0))
		_rail_box(Vector3(-(HALF_X + CONN_IN) * 0.5, y, CORR_IN), Vector3(HALF_X - CONN_IN, 0, 0))       # 서쪽 계단은 북쪽 끝이 위
		_rail_box(Vector3((HALF_X + CONN_IN) * 0.5, y, -CORR_IN), Vector3(HALF_X - CONN_IN, 0, 0))       # 동쪽 계단은 남쪽 끝이 위


func _build_roof() -> void:
	var y := floors * H
	_slab(Rect2(-HALF_X, -HALF_Z, HALF_X * 2.0, HALF_Z * 2.0), y, C_TRIM)


# ================================================================ 계단 (경사로)
func _build_ramps() -> void:
	var run := CORR_IN * 2.0
	# 1→2층: 서쪽 (z 8 → -8 로 오름), 동쪽 (z -8 → 8 로 오름)
	_ramp(Vector3(-(HALF_X + CONN_IN) * 0.5, 0.0, CORR_IN), Vector3(-(HALF_X + CONN_IN) * 0.5, H, -CORR_IN), HALF_X - CONN_IN)
	_ramp(Vector3((HALF_X + CONN_IN) * 0.5, 0.0, -CORR_IN), Vector3((HALF_X + CONN_IN) * 0.5, H, CORR_IN), HALF_X - CONN_IN)
	if floors >= 3:
		_ramp(Vector3(-10.0, H, -4.0), Vector3(6.0, 2.0 * H, -4.0), 4.0)
		_ramp(Vector3(10.0, H, 4.0), Vector3(-6.0, 2.0 * H, 4.0), 4.0)
		# 2층 갤러리 위 경사로 옆 난간 (떨어지지 않게)
	var _unused := run


## 경사로: a(아래 끝 가운데, 바닥 높이) → b(위 끝). width = 폭
func _ramp(a: Vector3, b: Vector3, width: float) -> void:
	var d := b - a
	var horiz := Vector3(d.x, 0, d.z)
	var length := sqrt(horiz.length_squared() + d.y * d.y)
	var fwd := d.normalized()
	var side := Vector3.UP.cross(horiz.normalized()).normalized()
	var up := fwd.cross(side).normalized()
	if up.y < 0.0:
		up = -up
		side = -side
	var basis := Basis(side, up, -fwd).orthonormalized()
	# 판 (윗면이 a~b 를 잇게)
	var center := (a + b) * 0.5 - up * 0.15
	_box_t(Transform3D(basis, center), Vector3(width, 0.3, length), C_RAMP)
	# 계단 무늬 (보이기만)
	if not server:
		var steps := int(length / 0.5)
		for k in steps:
			var p := a + d * ((k + 0.5) / steps) + up * 0.02
			_box_t(Transform3D(basis, p), Vector3(width - 0.2, 0.04, 0.12), C_TRIM, false)


# ================================================================ 중앙 홀 (회의 자리)
func _build_hall() -> void:
	# 둥근 탁자 + 의자 12개
	if not server:
		var top := CylinderMesh.new()
		top.top_radius = 3.0
		top.bottom_radius = 3.0
		top.height = 0.2
		top.radial_segments = 32
		_mesh(top, Vector3(0, 0.95, 0), C_TRIM)
		var leg := CylinderMesh.new()
		leg.top_radius = 0.5
		leg.bottom_radius = 0.9
		leg.height = 0.9
		_mesh(leg, Vector3(0, 0.45, 0), C_TRIM)
		var lamp := Label3D.new()
		lamp.text = "중앙 홀"
		lamp.font_size = 64
		lamp.pixel_size = 0.01
		lamp.outline_size = 10
		lamp.position = Vector3(0, 3.4, CORR_IN - 0.25)
		lamp.rotation.y = PI
		add_child(lamp)
	_cyl_collision(Vector3(0, 0.55, 0), 3.0, 1.1)
	for i in SEATS:
		var a := TAU * i / SEATS
		var p := Vector3(sin(a), 0, cos(a)) * SEAT_R
		var yaw := atan2(-p.x, -p.z)         # 탁자(가운데)를 바라봄 (캐릭터 얼굴은 -Z)
		seats.append([p, yaw + PI])
		if not server:
			var t := Transform3D(Basis(Vector3.UP, yaw), p + Vector3(0, 0.25, 0))
			_box_t(t, Vector3(0.9, 0.5, 0.9), C_DOOR, false)
			_box_t(t.translated_local(Vector3(0, 0.55, 0.42)), Vector3(0.9, 1.1, 0.12), C_DOOR, false)


func seat_pos(i: int) -> Vector3:
	return global_position + (seats[i % SEATS][0] as Vector3)


func seat_yaw(i: int) -> float:
	return float(seats[i % SEATS][1])


# ================================================================ 문
func _door(pos: Vector3, outward: Vector3, room_i: int) -> int:
	var root := Node3D.new()
	root.position = pos + Vector3(-DOOR_W * 0.5, 0, 0)     # 경첩 (서쪽 끝)
	add_child(root)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(DOOR_W - 0.05, DOOR_H, 0.14)
	cs.shape = sh
	cs.position = Vector3(DOOR_W * 0.5, DOOR_H * 0.5, 0)
	body.add_child(cs)
	if not server:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(DOOR_W - 0.05, DOOR_H, 0.12)
		mi.mesh = bm
		mi.material_override = _mat(C_DOOR, true)
		mi.position = cs.position
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)
		var knob := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.07
		sm.height = 0.14
		knob.mesh = sm
		knob.material_override = _mat(Color(0.95, 0.78, 0.3), true)
		knob.position = Vector3(DOOR_W - 0.25, 1.1, 0.0)
		knob.scale = Vector3(1, 1, 2.6)
		body.add_child(knob)
	doors.append({"pos": pos, "node": root, "open": false, "room": room_i, "shape": cs, "out": outward, "angle": 0.0})
	return doors.size() - 1


## 문 열기·닫기 (보기 + 충돌). 열린 문은 방 안쪽으로 젖혀지고 몸이 없음
func set_door(i: int, open: bool) -> void:
	if i < 0 or i >= doors.size():
		return
	var d: Dictionary = doors[i]
	d.open = open
	(d.shape as CollisionShape3D).set_deferred("disabled", open)


## 매 프레임: 문이 부드럽게 돎 (0.4초)
func animate_doors(delta: float) -> void:
	for d in doors:
		var target := 0.0
		if d.open:
			target = deg_to_rad(100.0) * (1.0 if (d.out as Vector3).z > 0.0 else -1.0)    # 방 안쪽으로
		d.angle = move_toward(float(d.angle), target, delta * deg_to_rad(100.0) / 0.4)
		(d.node as Node3D).rotation.y = d.angle


## 가장 가까운 문 (거리 안)
func nearest_door(p: Vector3, max_d: float) -> int:
	var best := -1
	var best_d := max_d
	for i in doors.size():
		var dp: Vector3 = global_position + (doors[i].pos as Vector3) + Vector3(0, 1.0, 0)
		var dd := Vector3(p.x - dp.x, (p.y + 1.0 - dp.y) * 2.0, p.z - dp.z).length()
		if dd < best_d:
			best_d = dd
			best = i
	return best


func door_world_pos(i: int) -> Vector3:
	return global_position + (doors[i].pos as Vector3)


# ================================================================ 가구 (보이기만 + 큰 것만 충돌)
func _furnish(r: Dictionary) -> void:
	var rect: Rect2 = r.rect
	var y := int(r.floor) * H
	var back_z := rect.position.y + 0.9 if bool(r.north) else rect.position.y + rect.size.y - 0.9
	var cx := rect.position.x + rect.size.x * 0.5
	var kind := (int(r.idx) + int(r.floor) * 4) % 5
	match kind:
		0:   # 침대
			_box(Vector3(cx - 1.8, y + 0.35, back_z + (0.8 if bool(r.north) else -0.8)), Vector3(1.8, 0.7, 2.4), Color(0.9, 0.88, 0.82))
		1:   # 책장
			_box(Vector3(cx, y + 1.2, back_z - (0.1 if bool(r.north) else -0.1)), Vector3(4.0, 2.4, 0.6), C_TRIM)
		2:   # 식탁
			_box(Vector3(cx, y + 0.45, rect.position.y + rect.size.y * 0.5), Vector3(2.6, 0.9, 1.4), C_DOOR)
		3:   # 소파
			_box(Vector3(cx + 1.5, y + 0.4, back_z), Vector3(2.6, 0.8, 1.0), Color(0.55, 0.25, 0.3))
		4:   # 상자 더미
			_box(Vector3(cx - 2.2, y + 0.5, back_z), Vector3(1.0, 1.0, 1.0), C_BOARD)
			_box(Vector3(cx - 1.0, y + 0.4, back_z), Vector3(0.8, 0.8, 0.8), C_BOARD)


func _sign(pos: Vector3, text: String, north: bool) -> void:
	if server:
		return
	var l := Label3D.new()
	l.text = text
	l.font_size = 48
	l.pixel_size = 0.008
	l.outline_size = 8
	l.modulate = Color(1.0, 0.92, 0.75)
	l.outline_modulate = Color(0.2, 0.12, 0.08)
	l.position = pos
	l.rotation.y = 0.0 if north else PI
	add_child(l)


# ================================================================ 상자 도우미
func _mat(c: Color, outline: bool = false) -> Material:
	var key := c.to_html() + ("o" if outline else "")
	if not _mats.has(key):
		c = Color.from_hsv(c.h, clampf(c.s * 0.95, 0.0, 1.0), c.v * 0.88)     # 조명에 바래 보이지 않게 (꽈당 레이스와 같은 방식)
		_mats[key] = Toon.make(c, {"rim_strength": 0.08, "outline": Toon.OUTLINE_PX if outline else 0.0, "detail": 0.06})
	return _mats[key]


func _slab(rect: Rect2, top: float, c: Color) -> void:
	_box(Vector3(rect.position.x + rect.size.x * 0.5, top - SLAB * 0.5, rect.position.y + rect.size.y * 0.5),
			Vector3(rect.size.x, SLAB, rect.size.y), c)


## x 방향으로 긴 벽 (x0~x1, z 위치, 바닥 높이 y, 높이 h)
func _wall_x(x0: float, x1: float, z: float, y: float, h: float, c: Color) -> void:
	if x1 - x0 < 0.05:
		return
	_box(Vector3((x0 + x1) * 0.5, y + h * 0.5, z), Vector3(x1 - x0, h, WALL_T), c)


func _wall_z(z0: float, z1: float, x: float, y: float, h: float, c: Color) -> void:
	if z1 - z0 < 0.05:
		return
	_box(Vector3(x, y + h * 0.5, (z0 + z1) * 0.5), Vector3(WALL_T, h, z1 - z0), c)


## 난간: 가운데(바닥 높이) + 길이 벡터(x 또는 z 방향)
func _rail_box(center: Vector3, along: Vector3) -> void:
	var size := Vector3(maxf(absf(along.x), 0.15), RAIL_H, maxf(absf(along.z), 0.15))
	_box(center + Vector3(0, RAIL_H * 0.5, 0), size, C_TRIM)


func _box(center: Vector3, size: Vector3, c: Color, solid: bool = true) -> void:
	_box_t(Transform3D(Basis(), center), size, c, solid)


func _box_t(t: Transform3D, size: Vector3, c: Color, solid: bool = true) -> void:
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


func _cyl_collision(center: Vector3, r: float, h: float) -> void:
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = r
	sh.height = h
	cs.shape = sh
	cs.position = center
	_body.add_child(cs)


func _mesh(m: Mesh, pos: Vector3, c: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = _mat(c, true)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## 재질별로 상자를 한 메시로 (그림자 없음: 지붕·바닥판이 해를 가리지 않게 — 집 안도 낮엔 밝음)
func _flush_meshes() -> void:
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
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_boxes.clear()
