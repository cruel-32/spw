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
	_decorate_corridors(f)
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
	var basis := Basis(side, up, fwd).orthonormalized()        # 오른손 좌표계 (판은 대칭이라 모양은 같음, 길찾기 그물 굽기에 필요)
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


# ================================================================ 가구 — 방 이름에 맞는 가구 + 장식. 뒤질 수 있는 가구(containers)에 간식·아이템이 숨음
## 방 안 좌표 (가구 배치용): 방 가운데 바닥이 원점, +Z = 문 쪽 벽, -Z = 안쪽 벽, ±X = 옆 벽 (북쪽·남쪽 방 모두 같게)
## 자리: B0·B1·B2 안쪽 벽 (왼·가운데·오른) / L0·L1 왼쪽 벽 (안쪽·문쪽) / R0·R1 오른쪽 벽 / K 문 쪽 구석 (문 반대편) / C 가운데
const THEMES := {
	"응접실": [["sofa", "B1"], ["armchair", "L0"], ["armchair", "R0"], ["display", "L1"], ["clock", "R1"], ["rug", "C"], ["plant", "K"]],
	"도서관": [["bookshelf", "B0"], ["bookshelf", "B1"], ["bookshelf", "B2"], ["bookshelf", "L0"], ["desk", "R0"], ["globe", "R1"], ["rug", "C"]],
	"식당": [["table", "C"], ["cupboard", "B1"], ["dresser", "B0"], ["clock", "B2"], ["plant", "K"], ["display", "L0"]],
	"부엌": [["stove", "B0"], ["sink", "B1"], ["fridge", "B2"], ["cupboard", "L0"], ["crate", "R0"], ["barrel", "R1"], ["smalltable", "C"]],
	"음악실": [["piano", "B1"], ["shelf", "L0"], ["chest", "R0"], ["plant", "B2"], ["armchair", "B0"], ["rug", "C"]],
	"온실": [["plant", "B0"], ["crate", "B1"], ["plant", "B2"], ["plant", "L0"], ["barrel", "L1"], ["plant", "R0"], ["shelf", "R1"], ["smalltable", "C"]],
	"당구장": [["billiard", "C"], ["shelf", "B1"], ["armchair", "L0"], ["cupboard", "R0"], ["clock", "B2"], ["chest", "B0"]],
	"의무실": [["bed", "L0"], ["bed", "R0"], ["medcab", "B1"], ["medcab", "B0"], ["display", "B2"], ["desk", "R1"]],
	"창고": [["crate", "B0"], ["crate", "B1"], ["barrel", "B2"], ["shelf", "L0"], ["shelf", "R0"], ["chest", "R1"], ["crate", "L1"]],
	"세탁실": [["washer", "B0"], ["washer", "B1"], ["sink", "B2"], ["shelf", "L0"], ["barrel", "R0"], ["crate", "R1"]],
	"큰 침실": [["bed", "B1"], ["dresser", "B0"], ["dresser", "B2"], ["wardrobe", "L0"], ["vanity", "R0"], ["rug", "C"], ["plant", "K"]],
	"서재": [["desk", "B1"], ["bookshelf", "B0"], ["bookshelf", "B2"], ["chest", "L0"], ["armchair", "R0"], ["globe", "R1"], ["rug", "C"]],
	"아이 방": [["bed", "L0"], ["toybox", "B1"], ["dresser", "B2"], ["toybox", "R0"], ["shelf", "B0"], ["rug", "C"]],
	"손님 방": [["bed", "B1"], ["wardrobe", "L0"], ["dresser", "R0"], ["chest", "R1"], ["plant", "B0"], ["vanity", "B2"]],
	"욕실": [["tub", "B1"], ["sink", "B0"], ["medcab", "B2"], ["toilet", "R0"], ["shelf", "L0"], ["rug", "C"]],
	"옷 방": [["wardrobe", "B0"], ["wardrobe", "B1"], ["wardrobe", "B2"], ["dresser", "L0"], ["vanity", "R0"], ["chest", "R1"]],
	"놀이방": [["toybox", "B0"], ["toybox", "B2"], ["shelf", "B1"], ["crate", "L0"], ["smalltable", "C"], ["armchair", "R0"], ["rug", "K"]],
	"바느질 방": [["desk", "B1"], ["chest", "B0"], ["dresser", "B2"], ["shelf", "L0"], ["armchair", "R0"], ["plant", "K"], ["rug", "C"]],
	"작은 침실": [["bed", "L0"], ["dresser", "B1"], ["wardrobe", "R0"], ["chest", "B2"], ["rug", "C"]],
	"화장실": [["toilet", "B1"], ["sink", "B0"], ["medcab", "B2"], ["shelf", "R0"], ["plant", "L0"]],
	"다락": [["chest", "B0"], ["chest", "B1"], ["crate", "B2"], ["crate", "L0"], ["barrel", "R0"], ["wardrobe", "L1"], ["toybox", "R1"]],
	"천문대": [["telescope", "C"], ["desk", "B1"], ["bookshelf", "B0"], ["chest", "B2"], ["globe", "L0"], ["shelf", "R0"]],
	"화실": [["easel", "C"], ["shelf", "B1"], ["chest", "B0"], ["crate", "B2"], ["smalltable", "L0"], ["plant", "R0"], ["easel", "R1"]],
	"장난감 창고": [["toybox", "B0"], ["toybox", "B1"], ["toybox", "B2"], ["crate", "L0"], ["shelf", "R0"], ["chest", "R1"]],
	"시계탑 방": [["clock", "B0"], ["clock", "B2"], ["chest", "B1"], ["shelf", "L0"], ["crate", "R0"], ["desk", "R1"]],
	"골동품 방": [["armor", "B0"], ["armor", "B2"], ["display", "B1"], ["chest", "L0"], ["globe", "R0"], ["clock", "R1"], ["rug", "C"]],
	"하인 방": [["bed", "L0"], ["dresser", "B1"], ["wardrobe", "B2"], ["chest", "R0"], ["sink", "B0"]],
	"표본실": [["shelf", "B0"], ["shelf", "B1"], ["shelf", "B2"], ["medcab", "L0"], ["table", "C"], ["chest", "R0"]],
	"보일러실": [["boiler", "B1"], ["barrel", "B0"], ["crate", "B2"], ["shelf", "L0"], ["crate", "R0"], ["barrel", "R1"]],
	"비밀 방": [["chest", "B1"], ["bookshelf", "B0"], ["bookshelf", "B2"], ["armor", "L0"], ["desk", "R0"], ["rug", "C"]],
}
## 가구 종류: [크기 (가로, 높이, 깊이), 색, 뒤질 수 있나, 열리는 모양(slide 서랍 · swing 문 · lid 뚜껑 · lift 쿠션), 보이는 이름]
const KINDS := {
	"wardrobe": [Vector3(1.7, 2.3, 0.7), Color(0.5, 0.32, 0.2), true, "swing", "옷장"],
	"dresser": [Vector3(1.5, 1.0, 0.6), Color(0.62, 0.42, 0.28), true, "slide", "서랍장"],
	"bookshelf": [Vector3(2.0, 2.4, 0.5), Color(0.42, 0.27, 0.17), true, "slide", "책장"],
	"bed": [Vector3(1.7, 0.6, 2.4), Color(0.9, 0.88, 0.82), true, "lift", "침대 밑"],
	"fridge": [Vector3(0.9, 2.0, 0.8), Color(0.88, 0.9, 0.92), true, "swing", "냉장고"],
	"cupboard": [Vector3(1.8, 2.0, 0.5), Color(0.55, 0.38, 0.26), true, "swing", "찬장"],
	"sink": [Vector3(1.4, 1.0, 0.7), Color(0.82, 0.84, 0.86), true, "swing", "싱크대 아래"],
	"chest": [Vector3(1.1, 0.7, 0.65), Color(0.55, 0.36, 0.2), true, "lid", "궤짝"],
	"desk": [Vector3(1.7, 0.85, 0.85), Color(0.5, 0.33, 0.22), true, "slide", "책상 서랍"],
	"sofa": [Vector3(2.3, 0.9, 0.95), Color(0.55, 0.25, 0.3), true, "lift", "소파 쿠션 밑"],
	"piano": [Vector3(1.9, 1.3, 0.75), Color(0.12, 0.1, 0.12), true, "lid", "피아노 의자"],
	"medcab": [Vector3(1.0, 1.9, 0.45), Color(0.92, 0.92, 0.9), true, "swing", "약장"],
	"toybox": [Vector3(1.0, 0.7, 0.7), Color(0.85, 0.35, 0.35), true, "lid", "장난감 상자"],
	"crate": [Vector3(1.0, 0.9, 1.0), Color(0.62, 0.48, 0.3), true, "lid", "나무 상자"],
	"washer": [Vector3(0.9, 1.0, 0.8), Color(0.9, 0.92, 0.94), true, "swing", "세탁기"],
	"tub": [Vector3(1.7, 0.7, 0.9), Color(0.94, 0.94, 0.96), true, "lift", "욕조"],
	"barrel": [Vector3(0.9, 1.1, 0.9), Color(0.5, 0.33, 0.2), true, "lid", "물통"],
	"shelf": [Vector3(1.8, 1.9, 0.5), Color(0.6, 0.44, 0.3), true, "slide", "선반"],
	"vanity": [Vector3(1.3, 1.6, 0.55), Color(0.78, 0.6, 0.66), true, "slide", "화장대"],
	"display": [Vector3(1.4, 1.9, 0.5), Color(0.48, 0.3, 0.22), true, "swing", "진열장"],
	"table": [Vector3(2.6, 0.85, 1.3), Color(0.45, 0.28, 0.17), false, "", "식탁"],
	"smalltable": [Vector3(1.2, 0.75, 1.0), Color(0.55, 0.36, 0.22), false, "", "탁자"],
	"stove": [Vector3(1.3, 1.0, 0.8), Color(0.25, 0.25, 0.28), false, "", "화덕"],
	"armchair": [Vector3(1.0, 1.0, 0.9), Color(0.4, 0.45, 0.6), false, "", "안락의자"],
	"clock": [Vector3(0.7, 2.3, 0.5), Color(0.38, 0.24, 0.15), false, "", "괘종시계"],
	"plant": [Vector3(0.7, 1.4, 0.7), Color(0.3, 0.55, 0.3), false, "", "화분"],
	"billiard": [Vector3(2.6, 0.9, 1.5), Color(0.15, 0.45, 0.25), false, "", "당구대"],
	"telescope": [Vector3(0.6, 1.8, 0.6), Color(0.7, 0.55, 0.25), false, "", "망원경"],
	"easel": [Vector3(0.9, 1.8, 0.6), Color(0.6, 0.45, 0.3), false, "", "이젤"],
	"armor": [Vector3(0.7, 2.0, 0.5), Color(0.65, 0.68, 0.72), false, "", "갑옷"],
	"globe": [Vector3(0.7, 1.2, 0.7), Color(0.35, 0.5, 0.75), false, "", "지구본"],
	"boiler": [Vector3(1.8, 2.4, 1.0), Color(0.45, 0.3, 0.25), false, "", "보일러"],
	"toilet": [Vector3(0.6, 0.8, 0.7), Color(0.95, 0.95, 0.95), false, "", "변기"],
	"rug": [Vector3(3.4, 0.03, 2.6), Color(0.6, 0.25, 0.3), false, "", "깔개"],
}

var containers: Array = []           ## {id, room, kind, name, pos: Vector3 (가구 앞 바닥, 저택 기준), center, lid: Node3D, anim, base: Transform3D, open_t}
var _rng_furn := RandomNumberGenerator.new()


## 방 안 좌표 → 저택 좌표 변환 (가운데 바닥 원점, +Z = 문 쪽)
func _room_frame(r: Dictionary) -> Transform3D:
	var c: Vector3 = r.center
	var b := Basis() if bool(r.north) else Basis(Vector3.UP, PI)
	return Transform3D(b, c)


func _door_local_x(r: Dictionary) -> float:
	var even := int(r.idx) % 2 == 0
	var x := 1.6 if even else -1.6
	return x if bool(r.north) else -x


## 자리 이름 → 방 안 좌표의 [위치, 바라보는 각도] (가구 크기 sz 에 맞춰 벽에 붙임)
func _slot(r: Dictionary, slot: String, sz: Vector3) -> Array:
	var half := ROOM_W * 0.5
	var gap := 0.18
	match slot:
		"B0": return [Vector3(-2.6, 0, -half + sz.z * 0.5 + gap), 0.0]
		"B1": return [Vector3(0.0, 0, -half + sz.z * 0.5 + gap), 0.0]
		"B2": return [Vector3(2.6, 0, -half + sz.z * 0.5 + gap), 0.0]
		"L0": return [Vector3(-half + sz.z * 0.5 + gap, 0, -1.4), PI * 0.5]
		"L1": return [Vector3(-half + sz.z * 0.5 + gap, 0, 1.6), PI * 0.5]
		"R0": return [Vector3(half - sz.z * 0.5 - gap, 0, -1.4), -PI * 0.5]
		"R1": return [Vector3(half - sz.z * 0.5 - gap, 0, 1.6), -PI * 0.5]
		"K":
			var dx := _door_local_x(r)
			return [Vector3(-signf(dx) * 2.7, 0, half - sz.z * 0.5 - gap), PI]
		_: return [Vector3(0, 0, 0.3), 0.0]


func _furnish(r: Dictionary) -> void:
	_rng_furn.seed = hash(String(r.name)) + int(r.floor) * 31
	var frame := _room_frame(r)
	var theme: Array = THEMES.get(String(r.name), [["chest", "B1"], ["shelf", "L0"], ["crate", "R0"]])
	var used := {}
	for e in theme:
		var kind: String = e[0]
		var k: Array = KINDS[kind]
		var sz: Vector3 = k[0]
		var sl := _slot(r, String(e[1]), sz)
		used[String(e[1])] = true
		var t := frame * Transform3D(Basis(Vector3.UP, float(sl[1])), sl[0])
		_piece(kind, t, r)
	# 장식: 옆 벽 위쪽 액자 둘, 천장 등, 빈 구석 화분
	_painting(frame * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-ROOM_W * 0.5 + 0.17, 2.85, 0.0)))
	_painting(frame * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(ROOM_W * 0.5 - 0.17, 2.85, 0.0)))
	_painting(frame * Transform3D(Basis(), Vector3(0.0, 3.0, -ROOM_W * 0.5 + 0.17)), Vector2(1.6, 0.7))
	_box_t(frame * Transform3D(Basis(), Vector3(0, H - 0.08, 0)), Vector3(0.9, 0.12, 0.9), Color(0.95, 0.85, 0.55), false)
	if not used.has("K"):
		_piece("plant", frame * Transform3D(Basis(Vector3.UP, PI), Vector3(-signf(_door_local_x(r)) * 3.2, 0, ROOM_W * 0.5 - 0.6)), r)


## 가구 하나: 몸통(합친 메시 + 충돌) + 뒤질 수 있으면 열리는 부분(따로 메시)
func _piece(kind: String, t: Transform3D, r: Dictionary) -> void:
	var k: Array = KINDS[kind]
	var sz: Vector3 = k[0]
	var c: Color = k[1]
	var dark := c.darkened(0.3)
	var light := c.lightened(0.25)
	var lid: Array = []              ## [가운데, 크기, 색]
	match kind:
		"wardrobe", "cupboard", "display", "medcab":
			_pc(t, Vector3(0, sz.y * 0.5, -0.03), Vector3(sz.x, sz.y, sz.z - 0.06), c, true)
			_pc(t, Vector3(0, sz.y + 0.06, 0), Vector3(sz.x + 0.14, 0.12, sz.z + 0.1), dark)
			if kind == "display":
				for k2 in 3:
					_pc(t, Vector3(0, 0.5 + k2 * 0.5, sz.z * 0.5 - 0.1), Vector3(sz.x - 0.2, 0.04, 0.2), light)
			lid = [Vector3(0, sz.y * 0.5, sz.z * 0.5 - 0.02), Vector3(sz.x - 0.12, sz.y - 0.16, 0.06), light if kind == "medcab" else dark]
			if kind == "medcab":
				_pc(t, Vector3(0, sz.y * 0.7, sz.z * 0.5 + 0.03), Vector3(0.3, 0.08, 0.02), Color(0.85, 0.15, 0.15))
				_pc(t, Vector3(0, sz.y * 0.7, sz.z * 0.5 + 0.03), Vector3(0.08, 0.3, 0.02), Color(0.85, 0.15, 0.15))
		"dresser", "desk", "vanity", "shelf", "bookshelf":
			var h := sz.y if kind != "vanity" else 0.9
			_pc(t, Vector3(0, h * 0.5, -0.03), Vector3(sz.x, h, sz.z - 0.06), c, true)
			if kind == "desk":
				_pc(t, Vector3(0, sz.y - 0.04, 0), Vector3(sz.x + 0.1, 0.08, sz.z + 0.1), dark)
				lid = [Vector3(0.4, sz.y - 0.22, sz.z * 0.5 - 0.02), Vector3(0.6, 0.2, 0.06), light]
			elif kind == "vanity":
				_pc(t, Vector3(0, 1.25, -sz.z * 0.5 + 0.05), Vector3(0.8, 0.7, 0.05), Color(0.75, 0.85, 0.95))
				lid = [Vector3(0, 0.7, sz.z * 0.5 - 0.02), Vector3(sz.x - 0.2, 0.25, 0.06), light]
			elif kind == "bookshelf" or kind == "shelf":
				var rows := 4 if kind == "bookshelf" else 3
				for row in rows:
					var y := 0.35 + row * (sz.y - 0.4) / rows
					_pc(t, Vector3(0, y - 0.05, 0.02), Vector3(sz.x - 0.1, 0.05, sz.z - 0.1), dark)
					var x := -sz.x * 0.5 + 0.15
					while x < sz.x * 0.5 - 0.2:
						var bw := _rng_furn.randf_range(0.08, 0.18)
						var bh := _rng_furn.randf_range(0.22, 0.38) if kind == "bookshelf" else _rng_furn.randf_range(0.15, 0.3)
						if _rng_furn.randf() < 0.85:
							_pc(t, Vector3(x + bw * 0.5, y + bh * 0.5, 0.05), Vector3(bw, bh, sz.z * 0.6),
									Color.from_hsv(_rng_furn.randf(), 0.5, 0.6))
						x += bw + 0.02
				lid = [Vector3(0, 0.2, sz.z * 0.5 - 0.02), Vector3(sz.x - 0.2, 0.22, 0.06), dark]
			else:
				_pc(t, Vector3(0, sz.y + 0.03, 0), Vector3(sz.x + 0.06, 0.06, sz.z + 0.04), dark)
				_pc(t, Vector3(0, sz.y * 0.28, sz.z * 0.5), Vector3(sz.x - 0.2, sz.y * 0.36, 0.04), light)
				lid = [Vector3(0, sz.y * 0.7, sz.z * 0.5 - 0.02), Vector3(sz.x - 0.2, sz.y * 0.36, 0.06), light]
		"bed":
			_pc(t, Vector3(0, 0.25, 0), Vector3(sz.x, 0.5, sz.z), Color(0.45, 0.3, 0.2), true)
			_pc(t, Vector3(0, 0.58, 0.1), Vector3(sz.x - 0.1, 0.18, sz.z - 0.3), c)
			_pc(t, Vector3(0, 0.75, -sz.z * 0.5 + 0.35), Vector3(sz.x - 0.4, 0.16, 0.45), Color(1, 1, 1))
			_pc(t, Vector3(0, 0.75, -sz.z * 0.5 + 0.06), Vector3(sz.x, 1.0, 0.12), Color(0.45, 0.3, 0.2), true)
			lid = [Vector3(0, 0.7, 0.45), Vector3(sz.x - 0.08, 0.12, sz.z * 0.55), Color.from_hsv(_rng_furn.randf(), 0.35, 0.8)]
		"sofa":
			_pc(t, Vector3(0, 0.22, 0), Vector3(sz.x, 0.44, sz.z), c, true)
			_pc(t, Vector3(0, 0.65, -sz.z * 0.5 + 0.15), Vector3(sz.x, 0.75, 0.3), c, true)
			for sx in [-1.0, 1.0]:
				_pc(t, Vector3(sx * (sz.x * 0.5 - 0.12), 0.55, 0), Vector3(0.24, 0.3, sz.z), dark)
			lid = [Vector3(0, 0.52, 0.12), Vector3(sz.x - 0.5, 0.16, sz.z - 0.35), light]
		"piano":
			_pc(t, Vector3(0, 0.75, -0.1), Vector3(sz.x, 1.0, 0.55), c, true)
			_pc(t, Vector3(0, 0.75, 0.22), Vector3(sz.x - 0.1, 0.06, 0.25), Color(0.95, 0.95, 0.9))
			for leg in [-1.0, 1.0]:
				_pc(t, Vector3(leg * (sz.x * 0.5 - 0.1), 0.25, 0.15), Vector3(0.1, 0.5, 0.1), c)
			_pc(t, Vector3(0, 0.22, 0.75), Vector3(0.8, 0.44, 0.4), c, true)
			lid = [Vector3(0, 0.47, 0.75), Vector3(0.8, 0.06, 0.4), dark]
		"chest", "toybox", "crate", "barrel":
			var body_h := sz.y - 0.1
			_pc(t, Vector3(0, body_h * 0.5, 0), Vector3(sz.x, body_h, sz.z), c, true)
			if kind == "chest":
				_pc(t, Vector3(0, body_h * 0.5, sz.z * 0.5 + 0.01), Vector3(0.18, 0.22, 0.03), Color(0.95, 0.78, 0.3))
			elif kind == "toybox":
				_pc(t, Vector3(0, body_h * 0.5, sz.z * 0.5 + 0.01), Vector3(sz.x * 0.6, 0.1, 0.02), Color(1, 0.9, 0.3))
			elif kind == "barrel":
				for band in [0.2, body_h - 0.2]:
					_pc(t, Vector3(0, band, 0), Vector3(sz.x + 0.04, 0.06, sz.z + 0.04), Color(0.3, 0.3, 0.32))
			else:
				_pc(t, Vector3(0, body_h * 0.5, sz.z * 0.5 + 0.01), Vector3(sz.x, 0.08, 0.02), dark)
			lid = [Vector3(0, body_h + 0.05, 0), Vector3(sz.x + 0.04, 0.1, sz.z + 0.04), dark if kind != "toybox" else Color(0.35, 0.55, 0.85)]
		"fridge", "washer", "sink":
			_pc(t, Vector3(0, sz.y * 0.5, -0.03), Vector3(sz.x, sz.y, sz.z - 0.06), c, true)
			if kind == "sink":
				_pc(t, Vector3(0, sz.y + 0.02, 0), Vector3(sz.x + 0.06, 0.05, sz.z + 0.04), Color(0.6, 0.62, 0.66))
				_pc(t, Vector3(0, sz.y + 0.2, -sz.z * 0.5 + 0.1), Vector3(0.06, 0.35, 0.06), Color(0.75, 0.75, 0.8))
				lid = [Vector3(0, sz.y * 0.42, sz.z * 0.5 - 0.02), Vector3(sz.x - 0.12, sz.y * 0.7, 0.05), Color(0.7, 0.74, 0.78)]
			elif kind == "washer":
				lid = [Vector3(0, sz.y * 0.5, sz.z * 0.5 - 0.02), Vector3(0.55, 0.55, 0.05), Color(0.6, 0.75, 0.9)]
			else:
				_pc(t, Vector3(0, sz.y * 0.72, sz.z * 0.5 - 0.01), Vector3(sz.x - 0.06, 0.03, 0.04), Color(0.7, 0.7, 0.72))
				lid = [Vector3(0, sz.y * 0.36, sz.z * 0.5 - 0.02), Vector3(sz.x - 0.08, sz.y * 0.68, 0.06), light]
		"tub":
			_pc(t, Vector3(0, 0.3, 0), Vector3(sz.x, 0.6, sz.z), c, true)
			_pc(t, Vector3(0, 0.55, 0), Vector3(sz.x - 0.2, 0.06, sz.z - 0.2), Color(0.6, 0.8, 0.95))
			lid = [Vector3(0, 0.62, 0), Vector3(sz.x - 0.3, 0.05, sz.z - 0.3), Color(1, 1, 1)]
		"table", "smalltable":
			_pc(t, Vector3(0, sz.y - 0.05, 0), Vector3(sz.x, 0.1, sz.z), c, true)
			for lx in [-1.0, 1.0]:
				for lz in [-1.0, 1.0]:
					_pc(t, Vector3(lx * (sz.x * 0.5 - 0.1), (sz.y - 0.1) * 0.5, lz * (sz.z * 0.5 - 0.1)), Vector3(0.1, sz.y - 0.1, 0.1), c.darkened(0.2))
			if kind == "table":
				for cx in [-0.8, 0.0, 0.8]:
					for cz in [-1.0, 1.0]:
						_pc(t, Vector3(cx, 0.25, cz * (sz.z * 0.5 + 0.35)), Vector3(0.45, 0.5, 0.45), Color(0.5, 0.32, 0.2))
				_pc(t, Vector3(0, sz.y + 0.1, 0), Vector3(0.2, 0.2, 0.2), Color(0.95, 0.9, 0.7))
			else:
				_pc(t, Vector3(0.2, sz.y + 0.06, 0.1), Vector3(0.25, 0.12, 0.25), Color.from_hsv(_rng_furn.randf(), 0.4, 0.8))
		"stove":
			_pc(t, Vector3(0, sz.y * 0.5, 0), sz, c, true)
			_pc(t, Vector3(0, sz.y * 0.4, sz.z * 0.5 + 0.01), Vector3(0.6, 0.35, 0.02), Color(0.9, 0.45, 0.15))
			_pc(t, Vector3(0.3, sz.y + 0.12, 0), Vector3(0.35, 0.25, 0.35), Color(0.6, 0.6, 0.62))
		"armchair":
			_pc(t, Vector3(0, 0.22, 0), Vector3(sz.x, 0.44, sz.z), c, true)
			_pc(t, Vector3(0, 0.7, -sz.z * 0.5 + 0.12), Vector3(sz.x, 0.7, 0.24), c, true)
			_pc(t, Vector3(0, 0.48, 0.05), Vector3(sz.x - 0.3, 0.1, sz.z - 0.3), c.lightened(0.15))
		"clock":
			_pc(t, Vector3(0, sz.y * 0.5, 0), sz, c, true)
			_pc(t, Vector3(0, sz.y - 0.4, sz.z * 0.5 + 0.01), Vector3(0.45, 0.45, 0.02), Color(0.95, 0.92, 0.8))
			_pc(t, Vector3(0, 0.8, sz.z * 0.5 + 0.01), Vector3(0.1, 0.6, 0.02), Color(0.95, 0.78, 0.3))
		"plant":
			_pc(t, Vector3(0, 0.25, 0), Vector3(0.5, 0.5, 0.5), Color(0.7, 0.4, 0.25), true)
			_pc(t, Vector3(0, 0.85, 0), Vector3(0.7, 0.7, 0.7), c)
			_pc(t, Vector3(0.1, 1.25, -0.05), Vector3(0.45, 0.4, 0.45), c.lightened(0.1))
		"billiard":
			_pc(t, Vector3(0, sz.y - 0.12, 0), Vector3(sz.x, 0.24, sz.z), Color(0.35, 0.22, 0.14), true)
			_pc(t, Vector3(0, sz.y + 0.01, 0), Vector3(sz.x - 0.2, 0.02, sz.z - 0.2), c)
			_pc(t, Vector3(0, (sz.y - 0.24) * 0.5, 0), Vector3(sz.x - 0.5, sz.y - 0.24, sz.z - 0.5), Color(0.35, 0.22, 0.14), true)
			for b in 5:
				_pc(t, Vector3(-0.6 + b * 0.25, sz.y + 0.07, (b % 2) * 0.2 - 0.1), Vector3(0.1, 0.1, 0.1), Color.from_hsv(b * 0.2, 0.7, 0.9))
		"telescope":
			_pc(t, Vector3(0, 0.55, 0), Vector3(0.1, 1.1, 0.1), Color(0.3, 0.3, 0.32), true)
			var tt := Transform3D(Basis(Vector3.RIGHT, 0.6), Vector3(0, 1.3, 0))
			_box_t(t * tt, Vector3(0.22, 0.22, 1.3), c, false)
		"easel":
			_pc(t, Vector3(0, 0.9, 0), Vector3(0.08, 1.8, 0.08), c, true)
			_pc(t, Vector3(0, 1.2, 0.08), Vector3(0.8, 0.6, 0.04), Color.from_hsv(_rng_furn.randf(), 0.35, 0.95))
		"armor":
			_pc(t, Vector3(0, 0.1, 0), Vector3(0.7, 0.2, 0.5), Color(0.35, 0.25, 0.2), true)
			_pc(t, Vector3(0, 0.9, 0), Vector3(0.45, 1.3, 0.35), c, true)
			_pc(t, Vector3(0, 1.75, 0), Vector3(0.35, 0.4, 0.35), c.lightened(0.15))
			_pc(t, Vector3(0.4, 1.0, 0.1), Vector3(0.06, 1.8, 0.06), Color(0.8, 0.8, 0.85))
		"globe":
			_pc(t, Vector3(0, 0.4, 0), Vector3(0.12, 0.8, 0.12), Color(0.45, 0.3, 0.2), true)
			_pc(t, Vector3(0, 0.95, 0), Vector3(0.55, 0.55, 0.55), c)
		"boiler":
			_pc(t, Vector3(0, sz.y * 0.5, 0), sz, c, true)
			for py in [0.6, 1.4, 2.0]:
				_pc(t, Vector3(0, py, sz.z * 0.5 + 0.05), Vector3(sz.x + 0.2, 0.12, 0.12), Color(0.6, 0.45, 0.3))
			_pc(t, Vector3(0.4, 0.9, sz.z * 0.5 + 0.02), Vector3(0.3, 0.3, 0.04), Color(1.0, 0.5, 0.2))
		"toilet":
			_pc(t, Vector3(0, 0.25, 0.05), Vector3(0.45, 0.5, 0.55), c, true)
			_pc(t, Vector3(0, 0.6, -0.25), Vector3(0.5, 0.5, 0.2), c, true)
		"rug":
			_pc(t, Vector3(0, 0.015, 0), sz, c)
			_pc(t, Vector3(0, 0.02, 0), Vector3(sz.x - 0.4, 0.02, sz.z - 0.4), c.lightened(0.2))
	if bool(k[2]) and not lid.is_empty():
		var id := containers.size()
		var local_front: Vector3 = Vector3(0, 0, sz.z * 0.5 + 0.7)
		var front := t * local_front
		containers.append({"id": id, "room": rooms.find(r), "kind": kind, "name": String(k[4]),
				"pos": front, "center": t * Vector3(0, 0, 0), "anim": String(k[3]), "lid": _lid(t, lid), "open_t": 0.0,
				"t": t, "lid_c": lid[0], "half": sz.x * 0.5})


func _pc(t: Transform3D, off: Vector3, size: Vector3, col: Color, solid: bool = false) -> void:
	_box_t(t * Transform3D(Basis(), off), size, col, solid)


## 복도·갤러리 장식: 벽 액자, 촛대, 화분, 긴 의자
func _decorate_corridors(f: int) -> void:
	if server:
		return
	var y := f * H
	for north in [true, false]:
		var wall_z := (-CORR_OUT + 0.17) if north else (CORR_OUT - 0.17)
		var yaw := 0.0 if north else PI
		for col in 5:
			var x0 := -HALF_X + col * ROOM_W
			for side in [1.5, 6.5]:
				var x: float = x0 + side
				if absf(x - (x0 + ROOM_W * 0.5 + 1.6)) < 1.3 or absf(x - (x0 + ROOM_W * 0.5 - 1.6)) < 1.3:
					continue
				_painting(Transform3D(Basis(Vector3.UP, yaw), Vector3(x, y + 2.2, wall_z)), Vector2(0.8, 1.0))
		# 촛대 (복도 벽, 방 사이)
		for col in 6:
			var x := -HALF_X + col * ROOM_W
			if absf(x) >= HALF_X:
				continue
			_box_t(Transform3D(Basis(), Vector3(x, y + 2.6, wall_z + (0.08 if north else -0.08))), Vector3(0.12, 0.3, 0.12), Color(0.95, 0.85, 0.5), false)
	# 복도 양 끝 화분
	for x in [-HALF_X + 0.6, HALF_X - 0.6]:
		for z in [-(CORR_OUT + CORR_IN) * 0.5, (CORR_OUT + CORR_IN) * 0.5]:
			if f == 1 and false:
				continue
			_pc(Transform3D(Basis(), Vector3(x, y, z)), Vector3(0, 0.25, 0), Vector3(0.5, 0.5, 0.5), Color(0.7, 0.4, 0.25), true)
			_pc(Transform3D(Basis(), Vector3(x, y, z)), Vector3(0, 0.85, 0), Vector3(0.7, 0.7, 0.7), Color(0.3, 0.55, 0.3))
	# 갤러리 (2·3층 가운데): 긴 의자·화분
	if f >= 1:
		for x in [-12.0, 12.0]:
			for z in [-6.5, 6.5]:
				_pc(Transform3D(Basis(), Vector3(x, y, z)), Vector3(0, 0.25, 0), Vector3(2.0, 0.5, 0.6), Color(0.45, 0.28, 0.17), true)
	else:
		# 중앙 홀: 네 귀퉁이 화분, 벽 액자
		for x in [-14.5, 14.5]:
			for z in [-6.5, 6.5]:
				_pc(Transform3D(Basis(), Vector3(x, y, z)), Vector3(0, 0.3, 0), Vector3(0.6, 0.6, 0.6), Color(0.7, 0.4, 0.25), true)
				_pc(Transform3D(Basis(), Vector3(x, y, z)), Vector3(0, 1.0, 0), Vector3(0.9, 0.9, 0.9), Color(0.3, 0.55, 0.3))
		for x in [-CONN_IN + 0.32, CONN_IN - 0.32]:
			_painting(Transform3D(Basis(Vector3.UP, PI * 0.5 * (1.0 if x < 0 else -1.0)), Vector3(x, y + 2.3, 0)), Vector2(2.4, 1.4))


## 열리는 부분 (따로 메시 — 열릴 때 움직임)
func _lid(t: Transform3D, lid: Array) -> Node3D:
	if server:
		return null
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = lid[1]
	mi.mesh = bm
	mi.material_override = _mat(lid[2])
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = t * Transform3D(Basis(), lid[0])
	add_child(mi)
	return mi


## 뒤진 가구가 잠깐 열렸다 닫힘 (보기만)
func open_container(i: int) -> void:
	if i >= 0 and i < containers.size():
		containers[i].open_t = 1.6


func animate_containers(delta: float) -> void:
	for c in containers:
		var ot := float(c.open_t)
		if ot <= 0.0 or c.lid == null:
			continue
		ot = maxf(ot - delta, 0.0)
		c.open_t = ot
		var k := clampf(minf(1.6 - ot, ot) / 0.25, 0.0, 1.0)       # 0.25초에 열리고, 끝나기 0.25초 전부터 닫힘
		var t: Transform3D = c.t
		var lc: Vector3 = c.lid_c
		var off := Transform3D(Basis(), lc)
		match String(c.anim):
			"slide":
				off = Transform3D(Basis(), lc + Vector3(0, 0, 0.35 * k))
			"swing":
				var hinge := Vector3(-float(c.half), 0, lc.z)
				off = Transform3D(Basis(), hinge) * Transform3D(Basis(Vector3.UP, -1.6 * k), Vector3(float(c.half), lc.y, 0))
			"lid":
				var back := Vector3(0, lc.y, -0.3)
				off = Transform3D(Basis(), back) * Transform3D(Basis(Vector3.RIGHT, -1.1 * k), Vector3(0, 0, 0.3))
			"lift":
				off = Transform3D(Basis(Vector3.RIGHT, -0.35 * k), lc + Vector3(0, 0.25 * k, 0))
		(c.lid as Node3D).transform = t * off


## 손이 닿는 가장 가까운 가구 (앞쪽 1.3m 안)
func nearest_container(p: Vector3, max_d: float) -> int:
	var best := -1
	var best_d := max_d
	for c in containers:
		var fp: Vector3 = global_position + (c.pos as Vector3)
		if absf(p.y - fp.y) > 1.5:
			continue
		var d := Vector2(p.x - fp.x, p.z - fp.z).length()
		if d < best_d:
			best_d = d
			best = int(c.id)
	return best


func container_world_pos(i: int) -> Vector3:
	return global_position + (containers[i].pos as Vector3)


## 액자 (벽 위쪽, 보기만)
func _painting(t: Transform3D, size := Vector2(1.1, 0.8)) -> void:
	if server:
		return
	_box_t(t, Vector3(size.x + 0.14, size.y + 0.14, 0.05), Color(0.6, 0.45, 0.2), false)
	_box_t(t * Transform3D(Basis(), Vector3(0, 0, 0.03)), Vector3(size.x, size.y, 0.02), Color.from_hsv(_rng_furn.randf(), 0.35, 0.65), false)
	_box_t(t * Transform3D(Basis(), Vector3(_rng_furn.randf_range(-0.2, 0.2), _rng_furn.randf_range(-0.1, 0.1), 0.045)),
			Vector3(size.x * 0.35, size.y * 0.45, 0.01), Color.from_hsv(_rng_furn.randf(), 0.5, 0.85), false)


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
