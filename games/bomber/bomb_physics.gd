extends RefCounted
## 크레이지 봄버 폭탄 물리 + 폭발 판정 (서버·클라이언트·혼자 연습 모두 같은 코드)
##   폭탄 = 공 (반지름 R). 블록 = 칸마다 높이만 있는 상자 기둥 (부서지지 않는 기둥 포함)
##   무거운 폭탄: 떨어질 때 '퍽' 하고 수평 속도 대부분을 잃고, 조금만 구르다 선다. 벽에 맞으면 살짝 튕겨 나온다
##   폭발 = 공 모양 (반경 r). 폭발 중심에서 막힘 없이 닿는 블록·캐릭터·아이템·폭탄만 맞는다
##     (사이에 다른 블록이나 부서지지 않는 기둥이 있으면 막힘. 블록끼리도 서로 막아 줌)

const Board := preload("res://games/bomber/board.gd")

const R := 0.6                 ## 폭탄 반지름
const DT := 1.0 / 120.0        ## 물리 한 걸음
const GRAVITY := 20.0
const BOUNCE := 0.2            ## 세게 부딪힐 때 튕기는 정도 (0 = 안 튕김)
const HARD := 2.5              ## 이보다 빠르게 부딪히면 '세게'
const LAND_KEEP := 0.25        ## 떨어질 때 남는 수평 속도 비율 (무거워서 대부분 멈춤)
const WALL_KEEP := 0.5         ## 옆 벽에 부딪힐 때 남는 속도 비율
const ROLL_DECEL := 9.0        ## 굴러가는 감속 (m/s²) — 풀차징으로 던져도 약 1.5m 만 구름
const REST_SPEED := 0.3
const SINK_Y := 0.25           ## 중심이 용암 판 위 이 높이보다 낮으면 빠져 사라짐
const POWER_R := [2.4, 2.4, 3.4]   ## 불꽃 1, 2 → 폭발 반경 (m). 1 ≈ 예전 3×3, 2 ≈ 예전 4×4
const LINE_STEP := 0.15        ## 막힘 검사 간격
const IGNORE_GROW := 0.15      ## 맞는 블록 자기 상자는 이만큼 크게 잡아 막힘 검사에서 뺌


static func blast_radius(power: int) -> float:
	return POWER_R[clampi(power, 0, POWER_R.size() - 1)]


static func new_state(p: Vector3, v: Vector3) -> Dictionary:
	return {"p": p, "v": v, "rest": false, "touched": false}


## 칸 c 기둥 상자 (높이 0 이면 크기 0)
static func _col_box(board: Board, fy: float, c: Vector2i) -> AABB:
	var hh := maxi(board.height(c), 0)
	return AABB(Vector3(board.x0 + c.x * Board.TILE, fy, board.z0 + c.y * Board.TILE), Vector3(Board.TILE, hh * Board.BLOCK, Board.TILE))


## 아래에서 받쳐 주는 블록이 있나 (멈춰 있던 폭탄 밑 블록이 깎이면 다시 떨어짐)
static func _supported(board: Board, fy: float, p: Vector3) -> bool:
	var lo := board.cell_at(p - Vector3(R, 0, R))
	var hi := board.cell_at(p + Vector3(R, 0, R))
	for cy in range(lo.y, hi.y + 1):
		for cx in range(lo.x, hi.x + 1):
			var c := Vector2i(cx, cy)
			if not board.in_bounds(c) or board.height(c) <= 0:
				continue
			var bx := _col_box(board, fy, c)
			var q := p.clamp(bx.position, bx.end)
			if q.y >= bx.end.y - 0.01 and p.distance_to(q) < R + 0.06:
				return true
	return false


## 한 걸음. s = {p, v, rest, touched}. 처음으로 땅이나 벽에 닿은 걸음이면 true (심지 타기 시작)
static func step(board: Board, fy: float, s: Dictionary, dt: float = DT) -> bool:
	if s.rest:
		if _supported(board, fy, s.p):
			return false
		s.rest = false
	var p: Vector3 = s.p
	var v: Vector3 = s.v
	v.y -= GRAVITY * dt
	p += v * dt
	var first := false
	var ground := false
	for _it in 2:
		var hit := false
		var lo := board.cell_at(p - Vector3(R, 0, R))
		var hi := board.cell_at(p + Vector3(R, 0, R))
		for cy in range(lo.y, hi.y + 1):
			for cx in range(lo.x, hi.x + 1):
				var c := Vector2i(cx, cy)
				if not board.in_bounds(c) or board.height(c) <= 0:
					continue
				var bx := _col_box(board, fy, c)
				var q := p.clamp(bx.position, bx.end)
				var d := p - q
				var dist := d.length()
				if dist >= R:
					continue
				var n := Vector3.UP
				var pen := bx.end.y - p.y + R
				if dist > 0.0001:
					n = d / dist
					pen = R - dist
				p += n * pen
				var vn := v.dot(n)
				if vn < 0.0:
					var hard := -vn > HARD
					v -= n * vn * ((1.0 + BOUNCE) if hard else 1.0)
					if n.y > 0.6:
						if hard or not s.touched:
							v.x *= LAND_KEEP
							v.z *= LAND_KEEP
					elif hard:
						v.x *= WALL_KEEP
						v.z *= WALL_KEEP
				if n.y > 0.6:
					ground = true
				if not s.touched:
					s.touched = true
					first = true
				hit = true
		if not hit:
			break
	if ground:
		var hv := Vector2(v.x, v.z)
		var sp := maxf(hv.length() - ROLL_DECEL * dt, 0.0)
		hv = hv.normalized() * sp if sp > 0.0 else Vector2.ZERO
		v.x = hv.x
		v.z = hv.y
		if sp < REST_SPEED and absf(v.y) < 1.0:
			v = Vector3.ZERO
			s.rest = true
	s.p = p
	s.v = v
	return first


static func sunk(fy: float, s: Dictionary) -> bool:
	return (s.p as Vector3).y < fy + SINK_Y


## 멈출 때까지 미리 굴려 봄 → [멈춘 자리, 걸린 시간, 처음 닿은 시각(없으면 -1), 빠졌나]
static func predict(board: Board, fy: float, p: Vector3, v: Vector3, max_t: float = 4.0, dt: float = 1.0 / 60.0) -> Array:
	var s := new_state(p, v)
	var t := 0.0
	var touch := -1.0
	while t < max_t:
		if step(board, fy, s, dt):
			touch = t
		t += dt
		if sunk(fy, s):
			return [s.p, t, touch, true]
		if s.rest:
			break
	return [s.p, t, touch, false]


# ---------------------------------------------------------------- 폭발 판정
## 점 q 가 블록 안인가
static func solid_at(board: Board, fy: float, q: Vector3) -> bool:
	var c := board.cell_at(q)
	if not board.in_bounds(c):
		return false
	var l := int(floor((q.y - fy) / Board.BLOCK))
	return l >= 0 and l < board.height(c)


## a → b 사이를 블록이 막지 않나 (ignore 상자 안은 건너뜀)
static func clear(board: Board, fy: float, a: Vector3, b: Vector3, ignore: AABB = AABB()) -> bool:
	var n := maxi(int(ceil(a.distance_to(b) / LINE_STEP)), 1)
	var use_ig := ignore.size != Vector3.ZERO
	for k in range(1, n):
		var q := a.lerp(b, float(k) / n)
		if use_ig and ignore.has_point(q):
			continue
		if solid_at(board, fy, q):
			return false
	return true


## 폭발에 부서지는 블록 [[칸 번호, 층], ...] (폭발 직전 지형 기준. 부서지지 않는 기둥은 빼고, 막는 데만 씀)
static func blast_blocks(board: Board, fy: float, P: Vector3, r: float) -> Array:
	var out: Array = []
	var span := int(ceil(r / Board.TILE)) + 1
	var c0 := board.cell_at(P)
	for dy in range(-span, span + 1):
		for dx in range(-span, span + 1):
			var c := c0 + Vector2i(dx, dy)
			if not board.in_bounds(c) or board.pillar(c):
				continue
			for l in maxi(board.height(c), 0):
				var mn := Vector3(board.x0 + c.x * Board.TILE, fy + l * Board.BLOCK, board.z0 + c.y * Board.TILE)
				var bx := AABB(mn, Vector3(Board.TILE, Board.BLOCK, Board.TILE))
				var q := P.clamp(bx.position, bx.end)
				if P.distance_to(q) > r:
					continue
				if clear(board, fy, P, q, bx.grow(IGNORE_GROW)):
					out.append([board.idx(c), l])
	return out


## 발 위치 feet 에 선 캐릭터(세로 막대 + 굵기)가 폭발에 맞나
static func hits_body(board: Board, fy: float, P: Vector3, r: float, feet: Vector3, body_r: float, body_h: float) -> bool:
	var a := feet + Vector3(0, 0.2, 0)
	var b := feet + Vector3(0, body_h, 0)
	var q := Geometry3D.get_closest_point_to_segment(P, a, b)
	if P.distance_to(q) > r + body_r:
		return false
	if clear(board, fy, P, q):
		return true
	# 몸 일부만 보이는 경우 (모서리 너머 머리만 나와 있는 등)
	for t: Vector3 in [b, a.lerp(b, 0.5), a]:
		if P.distance_to(t) <= r + body_r and clear(board, fy, P, t):
			return true
	return false


## 점 하나가 폭발에 닿나 (아이템·다른 폭탄)
static func hits_point(board: Board, fy: float, P: Vector3, r: float, q: Vector3) -> bool:
	return P.distance_to(q) <= r and clear(board, fy, P, q)


## 칸 위에 서 있으면 맞는 칸들 {칸 번호: true} (봇 판단용)
static func danger_cells(board: Board, fy: float, P: Vector3, r: float, body_r: float, body_h: float) -> Dictionary:
	var out := {}
	var span := int(ceil((r + body_r) / Board.TILE)) + 1
	var c0 := board.cell_at(P)
	for dy in range(-span, span + 1):
		for dx in range(-span, span + 1):
			var c := c0 + Vector2i(dx, dy)
			if not board.standable(c):
				continue
			var feet := board.center(c) + Vector3(0, fy + board.top(c), 0)
			if hits_body(board, fy, P, r, feet, body_r, body_h):
				out[board.idx(c)] = true
	return out
