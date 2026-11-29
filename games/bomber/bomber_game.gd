extends PartyGame
## [게임 모듈] 크레이지 봄버 (블록 탑 위에서 폭탄 던지기)
## - 정사각형 격자의 칸마다 2m 정육면체 블록이 4층 평평하게 쌓여 있고, 모두 꼭대기에서 시작한다. 아래는 용암
## - 부서지지 않는 블록(테두리와 짝수·짝수 칸)도 높이가 같아 위에 설 수 있다. 가장자리 밖으로 떨어져도 탈락
## - 밀치기 키(좌클릭·E·터치 "던지기"): 탭 = 발밑에 놓기, 차징 = 차징한 만큼 멀리 던지기 (발 높이에 '서서 평평한 곳에 던질 때' 거리만 표시)
##   폭탄은 물리로 날아가 무거운 공처럼 조금 구르다 선다 (bomb_physics.gd). 처음 땅·벽에 닿고 LAND_FUSE 초 뒤 공 모양으로 터진다
##   (반경 2.4m, 불꽃 아이템 1번 = 3.4m). 폭발 중심에서 막힘 없이 닿는 블록·사람·아이템·폭탄만 맞음 — 사이에 블록·기둥이 있으면 막힘
##   범위 안 폭탄은 연쇄 폭발. 점프로 불길 위로 높이 떠 있으면 안 맞음
## - 맞은 블록이 부서지고 그 위 블록은 내려앉는다. 높이 0 이 되면 구멍 → 용암
## - 폭탄 불길에 맞거나 용암에 떨어지면 바로 탈락 (내 폭탄·아군 폭탄 포함. 날아가는 내 폭탄에는 안 밀림). 마지막까지 남은 사람(팀) 승리
## - 탈락하면 유령이 되어 경기장 바깥 테두리를 돌며 안쪽으로 폭탄을 던진다 (쿨타임)
## - Space 는 점프 (블록 2층까지 한 번에). 날아가는 폭탄에 맞으면 살짝 밀려남
##
## 온라인 (돌피하기·무궁화와 같은 구조)
## - 서버: 폭탄 생성(던진 자리·속도·시각)·물리·폭발·연쇄·블록 깎기·아이템·탈락·승패를 정해 알림. 봇·봇 유령도 서버가
##   움직이는 폭탄 위치·속도는 15Hz 로 알림 (클라이언트도 같은 물리로 굴리다 서버 값으로 맞춤)
## - 클라이언트: 내 캐릭터만 직접 움직여 상태를 보냄. 판정은 "그 시각의 내 위치"가 불길(공 모양, 막힘 고려) 안인지, 용암 높이 아래인지

const Board := preload("res://games/bomber/board.gd")
const BOT_BRAIN := preload("res://games/bomber/bot_brain.gd")
const Phys := preload("res://games/bomber/bomb_physics.gd")
const HUD_SCRIPT := preload("res://games/bomber/hud.gd")
const Toon := preload("res://scripts/world/toon.gd")
const Sync := preload("res://scripts/core/fighter_sync.gd")
const Teams := preload("res://scripts/core/teams.gd")
const NAME_FONT := preload("res://fonts/Jua-Regular.ttf")

# 규칙
const TIME_LIMIT := 150.0
const LAND_FUSE := 1.6            ## 떨어진 뒤 터지기까지 (초)
const FLAME_TIME := 0.4           ## 불길이 남아 있는 시간
const THROW_MIN := 2.0            ## 서서 평평한 곳에 던질 때 거리 (m): 살짝 누름 ~ 끝까지 누름 (봇 판단용, 실제는 물리 계산)
const THROW_MAX := 11.0
const THROW_VH_MIN := 4.5         ## 발사 속도: 수평 (m/s) 살짝 ~ 끝까지 — 빠르고 낮게 (거의 직선)
const THROW_VH_MAX := 20.5
const THROW_VY_MIN := 1.5         ##   위쪽 (m/s) — 꼭대기가 던진 높이(가슴)보다 겨우 0.06~0.23m 위 → 앞에 있는 사람 몸에 맞음
const THROW_VY_MAX := 3.0
const THROW_HAND := 1.0           ## 던지는 높이 (캐릭터 발에서 m, × 몸 크기) — 가슴 높이
const INHERIT_H := 0.6            ## 던질 때 내 몸 속도 중 '앞으로 가는 만큼'만 더함 (옆으로 휘지 않고 똑바로, 달리며 던지면 더 멀리)
const INHERIT_V := 0.6            ##   위아래 (점프해 올라가는 중이면 더 높이·멀리)
const LAVA_OUT := 0.4             ## 발이 용암(바닥) 위 이 높이보다 낮으면 탈락 — 경기장 밖으로 떨어져도
const BODY_SCALE := 1.3           ## 캐릭터 크기 (블록 2m 에 맞춰 키움)
const BASE_SPEED := 7.2           ## 이동 속도 (속도 아이템 1개마다 +SPEED_STEP) — 처음(4.8)의 1.5배
const SPEED_STEP := 0.9
const CHARGE_TIME := 0.7          ## 끝까지 멀리 던지려면 누르는 시간
const THROW_LOCK := 0.2           ## 던지거나 놓은 뒤 이 시간 동안은 움직이지도 못 함 (아주 짧게 — 폭탄이 남아 있으면 곧바로 다음 것)
const RELOAD := 1.8               ## 폭탄 쿨타임: 손의 폭탄을 모두 던진 뒤 이 시간이 지나면 전부 다시 채워짐 (터지는 것과 상관없음)
const COOL_STEP := 0.15           ##   쿨타임 아이템 1개마다 이만큼 줄어듦 (최대 MAX_COOL 개 → 1.35초)
const MAX_COOL := 3
const BOMB_HIT_R := 1.1           ## 날아가는 폭탄이 캐릭터 몸(세로 막대)에 이만큼 가까이 지나가면 맞음 → 살짝 밀려남
const BOMB_HIT_PUSH := 7.0
const START_BOMBS := 1
const START_POWER := 1            ## 불꽃 1 = 폭발 반경 2.4m
const MAX_BOMBS := 6
const MAX_POWER := 2             ## 불꽃은 한 번만 (반경 2.4 → 3.4m), 더 먹어도 그대로
const MAX_SPEED := 3
const ITEM_CHANCE := 0.14         ## 블록이 깎인 칸에서 아이템이 나올 확률
const GHOST_SPEED := 7.0
const GHOST_COOLDOWN := 0.3        ## 유령: 던진 폭탄이 터지면 바로 다시 던질 수 있음 (한 번에 1개)
const GHOST_POWER := 1
const GHOST_DELAY := 1.0
const JUMP_VELOCITY := 13.0      ## 점프 높이 약 4.3m: 블록 2층(4m)까지 한 번에 올라감
const FLOOR_LIFT := 0.45          ## 용암 판을 땅보다 이만큼 높게 (짧은 풀이 뚫고 보이지 않게)
const CAM_DIST := 5.5              ## 기본 카메라 거리 (돌피하기 4m, 캐릭터 1.3배)

const SNAPSHOT_HZ := 20.0
const SEND_HZ := 30.0
const GHOST_HZ := 10.0
const BOMB_HZ := 15.0             ## 서버가 움직이는 폭탄 위치를 알리는 횟수
const HISTORY_SEC := 1.0

## 터치 버튼 이름 (scripts/ui/touch_controls.gd 가 읽음)
var touch_jump_label := "점프"
var touch_push_label := "던지기"
var touch_when_dead := true

@export var bot_count := 5

var board: Board
var teams := 0
var floor_y := 0.0                ## 용암 판 높이 (블록 0층 바닥)
var play_start_t := -1.0
var elapsed := 0.0
var bombs := {}                   ## id -> {id, owner, power, ghost, t0, t: 터질 시각 (닿기 전 INF), s: 물리 상태 {p, v, rest, touched}, node}
var flames: Array = []            ## [{p: 중심, r: 반경, owner, t0, t1}]
var board_ver := 0                ## 지형이 바뀔 때마다 +1 (위험 표시·봇 계산 캐시용)
var items := {}                   ## 칸 -> 아이템 종류
var stats := {}                   ## slot -> [폭탄 수, 불꽃, 속도]
var out_info := {}                ## slot -> [탈락 시각(경기 시작부터), 범인 slot (-1 = 추락)]
var ghosts := {}                  ## slot -> {s, cool, node}
var feed: Array = []
var winner_text := ""
var human_result := ""

var _next_bomb_id := 1
var _rng := RandomNumberGenerator.new()
var _ended := false
var _slot_of_peer := {}
var _loaded := {}
var _wait_time := 0.0
var _snap_timer := 0.0
var _send_timer := 0.0
var _ghost_timer := 0.0
var _bomb_timer := 0.0
var _ghost_send_timer := 0.0
var _ghost_charge_was := false
var _pending_throws := 0          ## (안 씀: 예전 '터져야 다시 던짐' 규칙용)
var _used := {}                   ## slot -> 손에서 던진 폭탄 수 (다 채워지면 0). 서버·오프라인은 모두, 클라이언트는 내 것만
var _refill_at := {}              ## slot -> 전부 다시 채워지는 시각 (모두 던졌을 때 쿨타임 시작)

# 화면
var _col_bodies := {}             ## 칸 -> StaticBody3D (블록 기둥 충돌)
var _block_mm: Array = []         ## [층][색 0/1] -> MultiMeshInstance3D
var _item_nodes := {}
var _aim: Node3D                  ## 내가 던질 때 떨어질 자리 표시
var _aim_arrow: Node3D            ## 떨어질 칸 위에서 아래를 가리키는 큰 화살표
var _mat_bomb: Material
var _mat_fuse: Material
var _mat_spark: StandardMaterial3D
var _mat_flame: StandardMaterial3D
var _mat_flame_core: StandardMaterial3D
var _mat_debris: Material
var _flame_mesh: BoxMesh
var _flame_core_mesh: SphereMesh


func _ready() -> void:
    Sfx.bgm("match")
    _rng.randomize()
    if is_server():
        countdown_time = 3.0
    if not is_online_match() and OS.get_environment("SPW_BOTS") != "":
        bot_count = int(OS.get_environment("SPW_BOTS"))      # 개발용: 혼자 연습 봇 수
    var entries := _entries()
    board = Board.new()
    board.generate(entries.size())
    floor_y = terrain.get_height(0, 0) + FLOOR_LIFT
    _build_board()
    _spawn_fighters(entries)
    if is_server():
        return
    if is_client():
        Net.game_message.connect(on_server_message)
        Net.disconnected.connect(_on_net_disconnected)
        send_loaded_when_settled()
    var layer := CanvasLayer.new()
    add_child(layer)
    var hud: Control = HUD_SCRIPT.new()
    hud.game = self
    layer.add_child(hud)
    add_common_ui(layer)


func top_y(c: Vector2i) -> float:
    return floor_y + board.top(c)


# ================================================================ 경기장
func _build_board() -> void:
    var W := board.w
    var H := board.h
    var T := Board.TILE
    var pillar_h := Board.LAYERS * Board.BLOCK
    # 용암 판 (떨어지면 여기 닿고 탈락)
    var lava_body := StaticBody3D.new()
    lava_body.collision_layer = 1
    lava_body.collision_mask = 0
    add_child(lava_body)
    var lcol := CollisionShape3D.new()
    var lshape := BoxShape3D.new()
    lshape.size = Vector3(W * T, 1.0, H * T)
    lcol.shape = lshape
    lava_body.add_child(lcol)
    lava_body.global_position = Vector3(0, floor_y - 0.5, 0)
    # 부서지지 않는 블록: 몸통 하나에 상자 여러 개 (블록 기둥과 같은 8번 층 — 위에 설 수 있음)
    var pillars := StaticBody3D.new()
    pillars.collision_layer = 8
    pillars.collision_mask = 0
    add_child(pillars)
    var pshape := BoxShape3D.new()
    pshape.size = Vector3(T, pillar_h, T)
    var pillar_cells: Array[Vector2i] = []
    for y in H:
        for x in W:
            var c := Vector2i(x, y)
            if board.pillar(c):
                pillar_cells.append(c)
                var col := CollisionShape3D.new()
                col.shape = pshape
                col.position = board.center(c) + Vector3(0, floor_y + pillar_h * 0.5, 0)
                pillars.add_child(col)
            else:
                _make_column(c)
    if is_server():
        return
    _make_materials()
    # 바닥 = 가시 구덩이 (떨어지면 죽는다는 게 한눈에 보이게): 어두운 바닥 + 촘촘한 쇠 가시. 블록이 있는 칸은 블록에 가려 안 보이고
    #   구멍이 뚫리면 드러남. 경기장 바깥 둘레에도 가시 띠 (가장자리 밖으로 떨어져도 탈락)
    var lava := MeshInstance3D.new()
    var lp := PlaneMesh.new()
    lp.size = Vector2(W * T, H * T)
    lava.mesh = lp
    lava.material_override = Toon.make(Color(0.16, 0.08, 0.08), {"rim_strength": 0.0})
    lava.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(lava)
    lava.global_position = Vector3(0, floor_y + 0.01, 0)
    _build_spikes(W * T * 0.5, H * T * 0.5, floor_y, 0.0)
    _build_spikes(W * T * 0.5 + SPIKE_RING, H * T * 0.5 + SPIKE_RING, floor_y - FLOOR_LIFT, W * T * 0.5 + 0.2)
    var side := MeshInstance3D.new()
    var sb := BoxMesh.new()
    sb.size = Vector3(W * T + 0.2, FLOOR_LIFT + 0.3, H * T + 0.2)
    side.mesh = sb
    side.material_override = Toon.make(Color(0.3, 0.24, 0.2), {"rim_strength": 0.0})
    add_child(side)
    side.global_position = Vector3(0, floor_y - (FLOOR_LIFT + 0.3) * 0.5 - 0.01, 0)
    # 블록 모양: 2m 정육면체, 모서리 테두리 선 (shaders/block.gdshader)
    var bmesh := BoxMesh.new()
    bmesh.size = Vector3(T, Board.BLOCK, T)
    # 부서지지 않는 블록: 회색 돌 (층마다 하나씩 쌓아 그림)
    var mm := MultiMesh.new()
    mm.transform_format = MultiMesh.TRANSFORM_3D
    mm.mesh = bmesh
    mm.instance_count = pillar_cells.size() * Board.LAYERS
    var k := 0
    for c in pillar_cells:
        for layer in Board.LAYERS:
            mm.set_instance_transform(k, Transform3D(Basis.IDENTITY, board.center(c) + Vector3(0, floor_y + (layer + 0.5) * Board.BLOCK, 0)))
            k += 1
    var mmi := MultiMeshInstance3D.new()
    mmi.multimesh = mm
    mmi.material_override = _block_mat(Color(0.44, 0.47, 0.55), Color(0.16, 0.17, 0.22))
    add_child(mmi)
    # 부서지는 블록 (층·체크무늬 색마다 한 묶음)
    for layer in Board.LAYERS:
        var row: Array = []
        for kk in 2:
            var inst := MultiMeshInstance3D.new()
            var m := MultiMesh.new()
            m.transform_format = MultiMesh.TRANSFORM_3D
            m.mesh = bmesh
            inst.multimesh = m
            inst.material_override = _block_mat(_layer_color(layer, kk), Color(0.22, 0.1, 0.04))
            add_child(inst)
            row.append(inst)
        _block_mm.append(row)
    _rebuild_blocks()
    # 유령 길 (테두리 바깥 띠)
    var g := board.ghost_half()
    var ring_mat := Toon.make(Color(0.55, 0.5, 0.75), {"rim_strength": 0.0})
    for i in 4:
        var band := MeshInstance3D.new()
        var bm := BoxMesh.new()
        var horiz := i < 2
        bm.size = Vector3(g.x * 2.0 + 1.0, FLOOR_LIFT + 0.2, 1.0) if horiz else Vector3(1.0, FLOOR_LIFT + 0.2, g.y * 2.0 + 1.0)
        band.mesh = bm
        band.material_override = ring_mat
        band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(band)
        var sgn := -1.0 if i % 2 == 0 else 1.0
        var by := floor_y - FLOOR_LIFT + (FLOOR_LIFT + 0.2) * 0.5 - 0.1
        band.global_position = Vector3(0, by, sgn * g.y) if horiz else Vector3(sgn * g.x, by, 0)
    # 던질 거리 표시: 발 높이에 앞으로 흐르는 하늘색 점선 + 떨어질 거리 끝에 동그라미와 화살촉 (남색 외곽선, 블록에 가려지지 않게 위에 그림)
    _aim = Node3D.new()
    add_child(_aim)
    var am := StandardMaterial3D.new()
    am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    am.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    am.no_depth_test = true
    am.render_priority = 6
    am.albedo_color = Color(0.3, 0.92, 1.0, 0.95)    # 하늘색: 노란 블록·빨간 범위와 다른 색
    var dark := StandardMaterial3D.new()
    dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    dark.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    dark.no_depth_test = true
    dark.render_priority = 5
    dark.albedo_color = Color(0.1, 0.14, 0.24, 0.9)
    var dashes: Array = []
    for i in 22:
        var dn := Node3D.new()
        for layer in 2:
            var m := MeshInstance3D.new()
            var bm := BoxMesh.new()
            bm.size = Vector3(0.3, 0.05, 0.42) if layer == 1 else Vector3(0.44, 0.04, 0.56)
            m.mesh = bm
            m.material_override = am if layer == 1 else dark
            m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            dn.add_child(m)
        _aim.add_child(dn)
        dashes.append(dn)
    _aim.set_meta("dashes", dashes)
    _aim_arrow = Node3D.new()
    _aim.add_child(_aim_arrow)
    for layer in 2:
        var ring := MeshInstance3D.new()
        var tm := TorusMesh.new()
        tm.inner_radius = 0.62 if layer == 1 else 0.54
        tm.outer_radius = 0.86 if layer == 1 else 0.94
        ring.mesh = tm
        ring.scale = Vector3(1, 0.05, 1)
        ring.material_override = am if layer == 1 else dark
        ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _aim_arrow.add_child(ring)
    # 거리 끝 위에 아래를 가리키는 큰 화살표 (낮은 시점에서도 몸에 가려지지 않게 떠 있음)
    var bob := Node3D.new()
    bob.name = "Bob"
    _aim_arrow.add_child(bob)
    for layer in 2:
        var gw := 0.0 if layer == 1 else 0.08
        var shaft := MeshInstance3D.new()
        var cm := CylinderMesh.new()
        cm.top_radius = 0.17 + gw
        cm.bottom_radius = 0.17 + gw
        cm.height = 0.9 + gw * 2.0
        shaft.mesh = cm
        shaft.material_override = am if layer == 1 else dark
        shaft.position.y = 1.15
        shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        bob.add_child(shaft)
        var head := MeshInstance3D.new()
        var hm := CylinderMesh.new()
        hm.top_radius = 0.5 + gw
        hm.bottom_radius = 0.0
        hm.height = 0.65 + gw * 2.0
        head.mesh = hm
        head.material_override = am if layer == 1 else dark
        head.position.y = 0.4
        head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        bob.add_child(head)
    _aim.visible = false


## 쇠 가시 밭: 반폭 hx·hz 사각형 안 (inner > 0 이면 그 안쪽은 비움 = 둘레 띠), 바닥 높이 y
const SPIKE_STEP := 0.8
const SPIKE_H := 1.6
const SPIKE_RING := 3.0


func _build_spikes(hx: float, hz: float, y: float, inner: float) -> void:
    var cone := CylinderMesh.new()
    cone.top_radius = 0.0
    cone.bottom_radius = 0.32
    cone.height = SPIKE_H
    cone.radial_segments = 6
    cone.rings = 1
    var pts: Array[Vector3] = []
    var rng := RandomNumberGenerator.new()
    rng.seed = 7
    var nx := int(hx * 2.0 / SPIKE_STEP)
    var nz := int(hz * 2.0 / SPIKE_STEP)
    for iz in nz:
        for ix in nx:
            var x := -hx + (ix + 0.5) * SPIKE_STEP + rng.randf_range(-0.12, 0.12)
            var z := -hz + (iz + 0.5) * SPIKE_STEP + rng.randf_range(-0.12, 0.12)
            if inner > 0.0 and absf(x) < inner and absf(z) < inner * hz / hx:
                continue
            pts.append(Vector3(x, y + SPIKE_H * 0.5 * rng.randf_range(0.8, 1.0), z))
    var mm := MultiMesh.new()
    mm.transform_format = MultiMesh.TRANSFORM_3D
    mm.mesh = cone
    mm.instance_count = pts.size()
    for i in pts.size():
        var s := rng.randf_range(0.8, 1.15)
        mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(1, s, 1)), pts[i]))
    var mi := MultiMeshInstance3D.new()
    mi.multimesh = mm
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.86, 0.88, 0.94)
    mat.metallic = 0.5
    mat.roughness = 0.3
    mat.emission_enabled = true            # 깊은 구멍 그늘에서도 잘 보이게 살짝 빛남
    mat.emission = Color(0.35, 0.37, 0.42)
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)


## 층마다 색 (아래는 진한 흙, 위로 갈수록 밝은 주황). k = 체크무늬 (이웃 칸끼리 색이 살짝 다름)
static func _layer_color(layer: int, k: int) -> Color:
    var a := Color(0.55, 0.28, 0.14)
    var b := Color(0.98, 0.62, 0.22)
    var c := a.lerp(b, float(layer) / float(Board.LAYERS - 1))
    return c.darkened(0.14) if k == 1 else c


const BLOCK_SHADER := preload("res://shaders/block.gdshader")


static func _block_mat(col: Color, edge: Color) -> ShaderMaterial:
    var m := ShaderMaterial.new()
    m.shader = BLOCK_SHADER
    m.set_shader_parameter("albedo", col)
    m.set_shader_parameter("edge_color", edge)
    m.set_shader_parameter("half_size", Board.BLOCK * 0.5)
    return m


func _make_column(c: Vector2i) -> void:
    var body := StaticBody3D.new()
    body.collision_layer = 8          # 카메라 팔(1번 층만 봄)에 걸리지 않게 따로
    body.collision_mask = 0
    add_child(body)
    var p := board.center(c)
    body.global_position = Vector3(p.x, floor_y, p.z)
    var col := CollisionShape3D.new()
    col.shape = BoxShape3D.new()
    body.add_child(col)
    _col_bodies[board.idx(c)] = body
    _update_column(c)


func _update_column(c: Vector2i) -> void:
    var body: StaticBody3D = _col_bodies.get(board.idx(c))
    if body == null:
        return
    var col: CollisionShape3D = body.get_child(0)
    var hm := board.top(c)
    col.disabled = hm <= 0.0
    (col.shape as BoxShape3D).size = Vector3(Board.TILE, maxf(hm, 0.1), Board.TILE)
    col.position.y = hm * 0.5


func _rebuild_blocks() -> void:
    if _block_mm.is_empty():
        return
    var lists: Array = []
    for layer in Board.LAYERS:
        lists.append([[], []])
    for y in board.h:
        for x in board.w:
            var c := Vector2i(x, y)
            var hh := board.height(c)
            if board.pillar(c):
                continue
            var p := board.center(c)
            for layer in hh:
                lists[layer][(x + y) % 2].append(Vector3(p.x, floor_y + (layer + 0.5) * Board.BLOCK, p.z))
    for layer in Board.LAYERS:
        for k in 2:
            var m: MultiMesh = (_block_mm[layer][k] as MultiMeshInstance3D).multimesh
            var arr: Array = lists[layer][k]
            m.instance_count = arr.size()
            for i in arr.size():
                m.set_instance_transform(i, Transform3D(Basis.IDENTITY, arr[i]))


func _make_materials() -> void:
    _mat_bomb = Toon.make(Color(0.13, 0.13, 0.18), {"rim_strength": 0.6})
    _mat_fuse = Toon.make(Color(0.55, 0.42, 0.3), {"rim_strength": 0.0})
    _mat_spark = StandardMaterial3D.new()
    _mat_spark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _mat_spark.albedo_color = Color(1.0, 0.85, 0.3)
    _mat_flame = StandardMaterial3D.new()
    _mat_flame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _mat_flame.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    _mat_flame.albedo_color = Color(1.0, 0.45, 0.1, 0.85)
    _mat_flame.cull_mode = BaseMaterial3D.CULL_DISABLED
    _mat_flame_core = StandardMaterial3D.new()
    _mat_flame_core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _mat_flame_core.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    _mat_flame_core.albedo_color = Color(1.0, 0.92, 0.5, 0.95)
    _mat_debris = Toon.make(Color(0.7, 0.55, 0.35), {"rim_strength": 0.0})
    _flame_mesh = BoxMesh.new()
    _flame_mesh.size = Vector3(1.7, 1.6, 1.7)
    _flame_core_mesh = SphereMesh.new()
    _flame_core_mesh.radius = 0.75
    _flame_core_mesh.height = 1.5


## 칸이 깎임 (모든 기기)
func _lower(i: int, n: int) -> void:
    var c := board.cell(i)
    var before := board.height(c)
    if before <= 0:
        return
    board.hgt[i] = maxi(before - n, 0)
    board_ver += 1
    _update_column(c)
    if is_server():
        return
    # 블록 조각이 튄다
    var p := board.center(c) + Vector3(0, floor_y + before * Board.BLOCK - 0.5, 0)
    for k in 5:
        var d := MeshInstance3D.new()
        var bm := BoxMesh.new()
        bm.size = Vector3(0.5, 0.4, 0.5)
        d.mesh = bm
        d.material_override = _block_mm[clampi(before - 1, 0, Board.LAYERS - 1)][0].material_override
        add_child(d)
        d.global_position = p + Vector3(randf_range(-0.6, 0.6), 0.2, randf_range(-0.6, 0.6))
        var to := d.global_position + Vector3(randf_range(-2.0, 2.0), randf_range(0.8, 2.2), randf_range(-2.0, 2.0))
        var tw := create_tween()
        tw.set_parallel(true)
        tw.tween_property(d, "global_position", to, 0.35).set_ease(Tween.EASE_OUT)
        tw.tween_property(d, "rotation", Vector3(randf() * 6, randf() * 6, randf() * 6), 0.7)
        tw.chain().tween_property(d, "global_position:y", floor_y - 1.0, 0.45).set_ease(Tween.EASE_IN)
        tw.chain().tween_callback(d.queue_free)


# ================================================================ 참가자
func _entries() -> Array:
    var entries: Array = []
    teams = int(online_match.get("teams", 0)) if is_online_match() else 0
    if is_online_match() and teams >= 2:
        var size := int(online_match.get("team_size", 0))
        var bot_n := 0
        for t in teams:
            var n := 0
            for m in online_match.members:
                if int(m.get("team", 0)) == t:
                    entries.append({"peer": int(m.id), "name": String(m.nick), "team": t})
                    n += 1
            while n < size:
                bot_n += 1
                entries.append({"peer": 0, "name": "Bot %d" % bot_n, "team": t})
                n += 1
    elif is_online_match():
        for m in online_match.members:
            entries.append({"peer": int(m.id), "name": String(m.nick)})
        var total_slots: int = int(online_match.max) if online_match.bot_fill else online_match.members.size()
        for b in range(maxi(total_slots - entries.size(), 0)):
            entries.append({"peer": 0, "name": "Bot %d" % (b + 1)})
    else:
        entries.append({"peer": 0, "name": "나"})
        for b in bot_count:
            entries.append({"peer": 0, "name": "Bot %d" % (b + 1)})
    return entries


func _spawn_fighters(entries: Array) -> void:
    var my_id := int(online_match.get("my_id", 0))
    var spots := mixed_spots(entries.map(func(e): return int(e.get("team", -1))))
    for i in entries.size():
        var e: Dictionary = entries[i]
        var f := Fighter.new()
        f.game = self
        f.slot = i
        f.peer_id = e.peer
        f.display_name = e.name
        f.team = int(e.get("team", -1))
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
        if f.team >= 0:
            f.body_color = Teams.color(f.team)
        else:
            f.body_color = Color(0.95, 0.95, 0.92) if f.is_human else Fighter.SLOT_COLORS[i % Fighter.SLOT_COLORS.size()]
        f.look = i
        f.throw_mode = true
        f.jump_velocity = JUMP_VELOCITY
        f.move_speed = BASE_SPEED
        f.ground_accel = 40.0
        f.air_accel = 14.0
        f.charge_max_time = CHARGE_TIME
        f.body_scale = BODY_SCALE
        var c: Vector2i = board.spawns[int(spots[i])]
        var p := board.center(c)
        f.position = Vector3(p.x, top_y(c) + 0.2, p.z)
        f.rotation.y = atan2(p.x, p.z)          # 가운데를 바라봄 (얼굴 = -Z)
        stats[i] = [START_BOMBS, START_POWER, 0, 0]       # 폭탄 수, 불꽃(반경), 속도, 쿨타임 줄임
        if not f.is_human and not f.remote:
            var brain := BOT_BRAIN.new()
            brain.game = self
            f.add_child(brain)
        add_child(f)
        f.collision_mask = 1 | 4 | 8      # 사람끼리는 통과 (좁은 1칸 길에서 막히지 않게) + 블록 기둥
        fighters.append(f)
        if f.is_human:
            human = f
            _setup_camera(f)


## 기본 카메라: 돌피하기와 같은 3인칭 (캐릭터가 1.3배라 조금만 더 멀리). 마우스·터치로 돌리고 휠로 당기거나 밀 수 있다
func _setup_camera(f: Fighter) -> void:
    if f.pitch_pivot == null:
        return
    f.cam_min_len = 2.5
    f.cam_max_len = 24.0
    f.spring_arm.spring_length = CAM_DIST
    f.cam_default_len = CAM_DIST


func stat(slot: int, k: int) -> int:
    return int(stats[slot][k]) if stats.has(slot) else 0


## 던지거나 놓은 뒤 잠깐 멈춤 (Fighter 가 던질 때 물어봄 — 이 동안 움직이지도 못함)
func throw_cooldown(_f: Fighter) -> float:
    return THROW_LOCK


## 폭탄 쿨타임: 손의 폭탄을 모두 던진 뒤 전부 다시 채워지기까지 (쿨타임 아이템으로 줄어듦)
func reload_time(slot: int) -> float:
    return RELOAD - COOL_STEP * stat(slot, 3)


## 지금 손에 있는 폭탄 수. 폭탄 개수만큼 쿨타임 없이 연달아 던지고, 모두 던진 뒤 쿨타임이 지나면 한꺼번에 다시 채워짐
##   (폭탄이 안 터져도 상관없음)
func bombs_ready(slot: int, at: float = -1.0) -> int:
    var now := net_now() if at < 0.0 else at
    var used := int(_used.get(slot, 0))
    if float(_refill_at.get(slot, INF)) <= now:
        used = 0
    return maxi(stat(slot, 0) - used, 0)


## 다시 채워지기까지 남은 시간 (손에 하나라도 있으면 0)
func next_reload_in(slot: int) -> float:
    if bombs_ready(slot) > 0:
        return 0.0
    return maxf(float(_refill_at.get(slot, 0.0)) - net_now(), 0.0)


func _use_bomb(slot: int) -> void:
    var now := net_now()
    if float(_refill_at.get(slot, INF)) <= now:
        _used[slot] = 0
        _refill_at.erase(slot)
    _used[slot] = int(_used.get(slot, 0)) + 1
    if int(_used[slot]) >= stat(slot, 0) and not _refill_at.has(slot):
        _refill_at[slot] = now + reload_time(slot)      # 마지막 폭탄을 던진 순간부터 쿨타임


## Fighter 가 누르기 시작할 때 물어봄: 던질 폭탄이 없으면 탭·차징 모두 안 됨
func can_throw(f: Fighter) -> bool:
    return not f.dead and is_playing() and bombs_ready(f.slot) > 0


func active_bombs_of(slot: int, ghost: bool = false) -> int:
    var n := _pending_throws if (human and slot == human.slot and not ghost and is_client()) else 0
    for id in bombs:
        var b: Dictionary = bombs[id]
        if int(b.owner) == slot and bool(b.ghost) == ghost:
            n += 1
    return n


# ================================================================ 던지기
## 던지기는 물리: 발사 속도(차징 비율) + 내 몸 속도 일부(점프 중이면 위로 더, 달리면 앞으로 더) + 중력.
##   떨어진 뒤엔 무거운 공처럼 조금 구르고, 기둥에 부딪히면 튕기고, 구멍·낭떠러지로는 굴러 떨어진다 (칸에 맞춰 옮기지 않음)
static func throw_velocity(dir: Vector3, r: float, body_vel: Vector3) -> Vector3:
    var k := clampf(r, 0.0, 1.0)
    var d := Vector3(dir.x, 0.0, dir.z)
    d = d.normalized() if d.length() > 0.01 else Vector3(0, 0, -1)
    var fwd := maxf(Vector3(body_vel.x, 0.0, body_vel.z).dot(d), 0.0) * INHERIT_H     # 앞 방향 성분만 → 바라보는 쪽으로 똑바로
    return d * (lerpf(THROW_VH_MIN, THROW_VH_MAX, k) + fwd) + Vector3(0, lerpf(THROW_VY_MIN, THROW_VY_MAX, k) + body_vel.y * INHERIT_V, 0)


## 서서 평평한 곳에 던졌을 때 떨어지는 거리 (조준 표시: 늘 이 고정 거리만 보여 줌 — 높이·구르기는 직접 가늠)
static func flat_range(r: float) -> float:
    var k := clampf(r, 0.0, 1.0)
    var vh := lerpf(THROW_VH_MIN, THROW_VH_MAX, k)
    var vy := lerpf(THROW_VY_MIN, THROW_VY_MAX, k)
    var h := THROW_HAND * BODY_SCALE - Phys.R
    var t := (vy + sqrt(vy * vy + 2.0 * Phys.GRAVITY * h)) / Phys.GRAVITY
    return vh * t


func hand_pos(f: Fighter) -> Vector3:
    return f.global_position + Vector3(0, THROW_HAND * BODY_SCALE, 0)


## 지금 손을 떼면 던질 [시작점, 속도]. r < 0 = 탭 → 발밑에 내려놓기
func throw_start(f: Fighter, r: float, dir: Vector3 = Vector3.ZERO) -> Array:
    if r < 0.0:
        return [f.global_position + Vector3(0, Phys.R + 0.05, 0), Vector3.ZERO]
    if dir == Vector3.ZERO:
        dir = f.aim_dir()           # 사람: 카메라가 보는 수평 방향 / 봇: 몸이 보는 방향
    var vel := f.velocity if not f.remote else Vector3.ZERO
    return [hand_pos(f), throw_velocity(dir, r, vel)]


## 봇: 그렇게 던지면 멈출 자리 [자리, 시간, 처음 닿은 시각, 빠졌나]
func throw_predict(f: Fighter, r: float, dir: Vector3 = Vector3.ZERO) -> Array:
    var st := throw_start(f, r, dir)
    return Phys.predict(board, floor_y, st[0], st[1])


## Fighter 가 밀치기 키를 뗐다 (던지기 모드): 탭 r = -1 → 발밑에 놓기, 차징 r = 0~1 → 멀리 던지기
func on_throw(f: Fighter, r: float) -> bool:
    if f.dead or not is_playing() or f.remote:
        return false
    if bombs_ready(f.slot) <= 0:
        return false
    var st := throw_start(f, r)
    _use_bomb(f.slot)
    if is_client():
        send_to_server(["throw", st[0], st[1]])
        return true
    _create_bomb(f.slot, stat(f.slot, 1), false, st[0], st[1])
    return true


## 서버·오프라인: 폭탄 만들기
func _create_bomb(owner: int, power: int, ghost: bool, from: Vector3, vel: Vector3) -> void:
    var id := _next_bomb_id
    _next_bomb_id += 1
    var now := net_now()
    _add_bomb(id, owner, power, ghost, from, vel, now)
    if is_server():
        broadcast(["bomb", id, owner, power, ghost, from, vel, now])


func _add_bomb(id: int, owner: int, power: int, ghost: bool, from: Vector3, vel: Vector3, t0: float) -> void:
    var b := {"id": id, "owner": owner, "power": power, "ghost": ghost, "t0": t0, "t": INF,
            "s": Phys.new_state(from, vel), "node": null, "hit": {}, "prev_p": from, "acc": 0.0,
            "landed": false, "dz": {}, "dz_key": "", "zone_key": ""}
    bombs[id] = b
    # 서버 시각 t0 에 던진 것 → 지금까지 미리 굴림 (클라이언트는 몇십 ms 늦게 받음)
    var lag := clampf(net_now() - t0, 0.0, 0.5)
    while lag >= Phys.DT:
        _step_bomb(b, net_now() - lag)
        lag -= Phys.DT
    if is_server():
        return
    var vis := Node3D.new()
    add_child(vis)
    var ball := MeshInstance3D.new()
    var sm := SphereMesh.new()
    sm.radius = Phys.R
    sm.height = Phys.R * 2.0
    ball.mesh = sm
    ball.material_override = _mat_bomb
    vis.add_child(ball)
    var fuse := MeshInstance3D.new()
    var cm := CylinderMesh.new()
    cm.top_radius = 0.07
    cm.bottom_radius = 0.09
    cm.height = 0.35
    fuse.mesh = cm
    fuse.material_override = _mat_fuse
    fuse.position = Vector3(0, 0.72, 0)
    fuse.rotation.z = 0.3
    vis.add_child(fuse)
    var spark := MeshInstance3D.new()
    var sp := SphereMesh.new()
    sp.radius = 0.13
    sp.height = 0.26
    spark.mesh = sp
    spark.material_override = _mat_spark
    spark.position = Vector3(-0.07, 0.92, 0)
    spark.name = "Spark"
    vis.add_child(spark)
    var ring := MeshInstance3D.new()
    var tm := TorusMesh.new()
    tm.inner_radius = 0.53
    tm.outer_radius = 0.66
    ring.mesh = tm
    var oc: Color = fighters[owner].body_color if owner >= 0 and owner < fighters.size() else Color.WHITE
    ring.material_override = Toon.make(oc, {"rim_strength": 0.0})
    vis.add_child(ring)
    b.node = vis
    b.zone = _make_zone(Phys.blast_radius(power))
    vis.global_position = from
    Sfx.play_at("ghost_throw" if ghost else "bomb_place", from, self, -4.0)


## 폭탄 한 걸음 (모든 기기). 처음 땅·벽에 닿으면 심지가 타기 시작
func _step_bomb(b: Dictionary, now: float) -> void:
    b.prev_p = b.s.p
    if Phys.step(board, floor_y, b.s) and float(b.t) == INF:
        b.t = now + LAND_FUSE


func bomb_p(b: Dictionary) -> Vector3:
    return b.s.p


## 모든 폭탄을 물리 시간만큼 굴림 (모든 기기)
func _step_bombs(delta: float, now: float) -> void:
    for id in bombs:
        var b: Dictionary = bombs[id]
        b.acc = float(b.acc) + delta
        while float(b.acc) >= Phys.DT:
            b.acc = float(b.acc) - Phys.DT
            _step_bomb(b, now)
            if not b.s.touched and not is_client():
                _flight_hits(b)


# ---------------------------------------------------------------- 위험 표시
## 터질 범위 표시: 폭탄을 감싼 빨간 공(테두리만 진하게) + 곧 부서질 블록은 여섯 면 모두 빨갛게.
##   날아가는 동안은 옅게, 떨어진 뒤엔 진하게, 터질 때가 가까울수록 빨리 깜빡인다. 굴러가면 같이 따라감
const ZONE_RED := Color(0.92, 0.02, 0.08)
const BOT_MARGIN := 0.9           ## 봇은 폭발 반경보다 이만큼 더 넓게 피함
const ZONE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.1, 0.1, 1.0);
uniform float fill_a = 0.15;
uniform float edge_a = 0.9;
uniform float glow = 1.0;
void fragment() {
    float rim = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
    float e = smoothstep(0.55, 0.95, rim);
    float stripe = step(0.5, fract((UV.x * 24.0 + UV.y * 12.0) - TIME * 1.2));
    ALBEDO = mix(col.rgb * mix(1.0, 0.6, stripe), vec3(1.0, 0.85, 0.85), e * 0.5) * glow;
    ALPHA = mix(fill_a, edge_a, e);
}
"""
const ZONE_BLOCKS := 48
var _zone_shader: Shader
var _zone_cube: BoxMesh
var _zone_sphere: SphereMesh


func _make_zone(r: float) -> Node3D:
    if _zone_shader == null:
        _zone_shader = Shader.new()
        _zone_shader.code = ZONE_SHADER
        _zone_cube = BoxMesh.new()
        _zone_cube.size = Vector3(Board.TILE + 0.06, Board.BLOCK + 0.06, Board.TILE + 0.06)
        _zone_sphere = SphereMesh.new()
        _zone_sphere.radius = 1.0
        _zone_sphere.height = 2.0
        _zone_sphere.radial_segments = 40
        _zone_sphere.rings = 20
    var z := Node3D.new()
    z.visible = false
    add_child(z)
    var mat := ShaderMaterial.new()
    mat.shader = _zone_shader
    mat.set_shader_parameter("col", ZONE_RED)
    mat.render_priority = 2
    z.set_meta("mat", mat)
    var sph := MeshInstance3D.new()
    sph.mesh = _zone_sphere
    sph.material_override = mat
    sph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    sph.scale = Vector3.ONE * r
    sph.name = "Sphere"
    z.add_child(sph)
    var cmat := _block_mat(ZONE_RED.darkened(0.05), ZONE_RED.darkened(0.7))
    z.set_meta("cmat", cmat)
    var boxes: Array = []
    for k in ZONE_BLOCKS:
        var cb := MeshInstance3D.new()
        cb.mesh = _zone_cube
        cb.material_override = cmat
        cb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        cb.visible = false
        cb.top_level = true
        z.add_child(cb)
        boxes.append(cb)
    z.set_meta("boxes", boxes)
    return z


## 표시를 폭탄 자리로. blocks = 부서질 블록도 칠함 (폭탄이 0.2m 넘게 움직였거나 지형이 바뀌었을 때만 다시 계산)
func _place_zone(b: Dictionary, p: Vector3, fill_a: float, edge_a: float, glow: float, blocks: bool) -> void:
    var z: Node3D = b.get("zone")
    if z == null or not is_instance_valid(z):
        return
    z.visible = true
    z.global_position = p
    var mat: ShaderMaterial = z.get_meta("mat")
    mat.set_shader_parameter("fill_a", fill_a)
    mat.set_shader_parameter("edge_a", edge_a)
    mat.set_shader_parameter("glow", glow)
    var cmat: ShaderMaterial = z.get_meta("cmat")
    cmat.set_shader_parameter("albedo", ZONE_RED * glow)
    var boxes: Array = z.get_meta("boxes")
    var key := "%d|%d|%d|%d" % [roundi(p.x * 5.0), roundi(p.y * 5.0), roundi(p.z * 5.0), board_ver] if blocks else ""
    if key == String(b.zone_key):
        return
    b.zone_key = key
    var list: Array = Phys.blast_blocks(board, floor_y, p, Phys.blast_radius(int(b.power))) if blocks else []
    for k in boxes.size():
        var cb: MeshInstance3D = boxes[k]
        cb.visible = k < list.size()
        if cb.visible:
            var c := board.cell(int(list[k][0]))
            var ctr := board.center(c)
            cb.global_position = Vector3(ctr.x, floor_y + (int(list[k][1]) + 0.5) * Board.BLOCK, ctr.z)


func _free_zone(b: Dictionary) -> void:
    var z = b.get("zone")
    if z != null and is_instance_valid(z):
        (z as Node3D).queue_free()


## 봇: 이 폭탄이 터지면 위험한 칸 {칸: true} — 멈출 자리를 미리 계산해 캐시 (0.15초·지형 바뀔 때마다 새로)
func bomb_danger(b: Dictionary) -> Dictionary:
    var now := net_now()
    var key := "%d" % board_ver
    if key == String(b.dz_key) and now < float(b.get("dz_t", 0.0)):
        return b.dz
    var s: Dictionary = b.s
    var rest: Vector3 = s.p
    var eta := float(b.t) - now
    if not s.rest:
        var pr := Phys.predict(board, floor_y, s.p, s.v, 3.0)
        rest = pr[0]
        if float(b.t) == INF:
            eta = (float(pr[2]) if float(pr[2]) >= 0.0 else float(pr[1])) + LAND_FUSE
    b.dz = Phys.danger_cells(board, floor_y, rest, Phys.blast_radius(int(b.power)) + BOT_MARGIN, Fighter.RADIUS * BODY_SCALE, Fighter.HEIGHT * BODY_SCALE)
    b.dz_key = key
    b.dz_t = now + 0.15
    b.eta_at = now + maxf(eta, 0.0)
    return b.dz


## 봇: 그 자리에서 터지면 위험한 칸
func danger_at(p: Vector3, power: int) -> Dictionary:
    return Phys.danger_cells(board, floor_y, p, Phys.blast_radius(power) + BOT_MARGIN, Fighter.RADIUS * BODY_SCALE, Fighter.HEIGHT * BODY_SCALE)


## 시간이 된 폭탄 터뜨리기, 구멍·경기장 밖으로 떨어진 폭탄은 용암에 빠져 사라짐, 불길에 닿은 폭탄은 바로 (서버·오프라인)
func _update_bombs(now: float) -> void:
    var due: Array = []
    var sunk: Array = []
    for id in bombs:
        var b: Dictionary = bombs[id]
        var p: Vector3 = b.s.p
        if Phys.sunk(floor_y, b.s) or (not b.s.touched and now > float(b.t0) + 5.0):
            sunk.append(int(id))
        elif float(b.t) <= now or _in_flame_point(p, now):
            due.append(int(id))
    for id in sunk:
        _sink_bomb(id)
        if is_server():
            broadcast(["sink", id])
    if not due.is_empty():
        _explode(due, now)


## 날아가는 폭탄이 캐릭터에 맞으면 날아가던 쪽으로 살짝 밀림 → 폭탄은 몸에 막혀 뒤로 살짝 튕겨 떨어짐 (한 사람에 한 번)
func _flight_hits(b: Dictionary) -> void:
    var p: Vector3 = b.s.p
    var prev: Vector3 = b.prev_p
    var v: Vector3 = b.s.v
    var dir := Vector3(v.x, 0, v.z)
    if dir.length() < 3.0:
        return
    dir = dir.normalized()
    var hit: Dictionary = b.hit
    for f in fighters:
        if f.dead or hit.has(f.slot) or f.slot == int(b.owner):
            continue          # 내가 던진 폭탄은 날아가는 동안 나를 안 맞힘 (터지면 맞음)
        var feet := f.global_position
        var near := INF
        for q in 3:
            var bp := prev.lerp(p, q / 2.0)
            var yy := clampf(bp.y, feet.y + 0.2, feet.y + Fighter.HEIGHT * BODY_SCALE)
            near = minf(near, bp.distance_to(Vector3(feet.x, yy, feet.z)))
        if near > BOMB_HIT_R:
            continue
        hit[f.slot] = true
        var impulse := dir * BOMB_HIT_PUSH + Vector3(0, 3.5, 0)
        var attacker: Fighter = fighters[int(b.owner)] if int(b.owner) >= 0 and int(b.owner) < fighters.size() else null
        if f.remote:
            send_to_peer(f.peer_id, ["knock", impulse, 0.25, int(b.owner)])
        else:
            f.receive_push(impulse, 0.25, attacker)
        if is_server():
            broadcast(["pop", "퍽!", f.global_position + Vector3(0, 2.6, 0), Color(1.0, 0.85, 0.4)])
        else:
            popup_text(f.global_position + Vector3(0, 2.6, 0), "퍽!", Color(1.0, 0.85, 0.4))
        b.s.v = Vector3(-v.x * 0.15, minf(v.y, 1.0), -v.z * 0.15)      # 몸에 막혀 툭 떨어짐
        _bomb_sync(b)


## 서버: 폭탄 상태가 크게 바뀜 → 바로 알림 (평소엔 snapshot 으로)
func _bomb_sync(b: Dictionary) -> void:
    if is_server():
        broadcast(["bst", net_now(), _bomb_state_data([b])])


func _bomb_state_data(list: Array) -> Array:
    var out: Array = []
    for b in list:
        var s: Dictionary = b.s
        out.append([int(b.id), s.p, s.v, bool(s.rest), bool(s.touched), float(b.t) if float(b.t) != INF else -1.0])
    return out


## 클라이언트: 서버가 보낸 폭탄 상태로 맞추고, 그 뒤 지난 시간만큼 다시 굴림
func _apply_bomb_states(base_t: float, data: Array) -> void:
    var now := net_now()
    for e in data:
        var b: Dictionary = bombs.get(int(e[0]), {})
        if b.is_empty():
            continue
        var s: Dictionary = b.s
        s.p = e[1]
        s.v = e[2]
        s.rest = bool(e[3])
        s.touched = bool(e[4])
        b.t = float(e[5]) if float(e[5]) >= 0.0 else INF
        var lag := clampf(now - base_t, 0.0, 0.4)
        while lag >= Phys.DT:
            Phys.step(board, floor_y, s)
            lag -= Phys.DT


func _sink_bomb(id: int) -> void:
    var b: Dictionary = bombs.get(id, {})
    if b.is_empty():
        return
    bombs.erase(id)
    _free_zone(b)
    if is_instance_valid(b.node):
        var n: Node3D = b.node
        var tw := create_tween()
        tw.tween_property(n, "global_position:y", floor_y - 1.5, 0.4)
        tw.tween_callback(n.queue_free)


## 연쇄 폭발 처리 → 알림. 모든 판정은 터지기 직전 지형으로 (먼저 부서진 블록도 뒤를 막아 줌)
func _explode(ids: Array, now: float) -> void:
    var queue: Array = ids.duplicate()
    var done := {}
    var groups: Array = []            # [[중심, 반경, 주인]]
    var broken := {}                  # 칸 * 16 + 층 -> true
    var burned := {}
    while not queue.is_empty():
        var id: int = queue.pop_front()
        if done.has(id) or not bombs.has(id):
            continue
        done[id] = true
        var b: Dictionary = bombs[id]
        var P: Vector3 = b.s.p
        var r := Phys.blast_radius(int(b.power))
        groups.append([P, r, int(b.owner)])
        for e in Phys.blast_blocks(board, floor_y, P, r):
            broken[int(e[0]) * 16 + int(e[1])] = true
        for i in items:
            var ip := board.center(board.cell(int(i))) + Vector3(0, top_y(board.cell(int(i))) + 0.6, 0)
            if Phys.hits_point(board, floor_y, P, r, ip):
                burned[int(i)] = true
        for oid in bombs:
            if done.has(int(oid)):
                continue
            var op: Vector3 = bombs[oid].s.p
            if P.distance_to(op) <= r + Phys.R and Phys.clear(board, floor_y, P, op):
                queue.append(int(oid))
    var lower := {}
    for k in broken:
        var i := int(k) / 16
        lower[i] = int(lower.get(i, 0)) + 1
    # 새 아이템 (깎인 칸에서, 깎인 뒤에도 서 있을 수 있으면)
    var new_items := PackedInt32Array()
    for i in lower:
        if board.height(board.cell(int(i))) - int(lower[i]) > 0 and not items.has(int(i)) and _rng.randf() < ITEM_CHANCE:
            var r := _rng.randf()
            new_items.append(int(i))
            # 쿨타임 줄임이 가장 잘 나오고, 불꽃(범위)은 드물게
            new_items.append(Board.ITEM_FIRE if r < 0.14 else (Board.ITEM_BOMB if r < 0.38 else (Board.ITEM_SPEED if r < 0.58 else Board.ITEM_COOL)))
    var low := PackedInt32Array()
    for i in lower:
        low.append(int(i))
        low.append(int(lower[i]))
    var ids_arr := PackedInt32Array(done.keys())
    var burned_arr := PackedInt32Array(burned.keys())
    _apply_boom(ids_arr, groups, low, burned_arr, new_items, now)
    if is_server():
        broadcast(["boom", now, ids_arr, groups, low, burned_arr, new_items])


## 폭발 결과 반영 (모든 기기). groups = [[중심, 반경, 주인]], low = [칸, 층 수, ...], new_items = [칸, 종류, ...]
func _apply_boom(ids: PackedInt32Array, groups: Array, low: PackedInt32Array, burned: PackedInt32Array,
        new_items: PackedInt32Array, t: float) -> void:
    for id in ids:
        var b: Dictionary = bombs.get(int(id), {})
        if b.is_empty():
            continue
        if is_instance_valid(b.node):
            (b.node as Node3D).queue_free()
        _free_zone(b)
        bombs.erase(int(id))
    for i in burned:
        _remove_item(int(i), true)
    for gr in groups:
        flames.append({"p": gr[0], "r": float(gr[1]), "owner": int(gr[2]), "t0": t, "t1": t + FLAME_TIME})
    var low_pos: Array = []
    for k in range(0, low.size() - 1, 2):
        var c := board.cell(low[k])
        low_pos.append(board.center(c) + Vector3(0, top_y(c) - 1.0, 0))
        _lower(low[k], low[k + 1])
        if board.height(c) <= 0 and items.has(low[k]):
            _remove_item(low[k], true)
    for k in range(0, new_items.size() - 1, 2):
        _add_item(new_items[k], new_items[k + 1])
    _rebuild_blocks()
    if is_server():
        return
    var center := Vector3.ZERO
    for gr in groups:
        _show_blast(gr[0], float(gr[1]))
        center += gr[0] as Vector3
    center /= maxf(groups.size(), 1.0)
    for lp in low_pos:
        _show_flame_at(lp)
    Sfx.play_at("boom", center, self, minf(ids.size() - 1, 4) * 1.0)
    if human and human.camera:
        var d := human.global_position.distance_to(center) if not human.dead else 10.0
        human.shake = maxf(human.shake, clampf(1.0 - d / 20.0, 0.0, 1.0) * (0.5 + 0.15 * ids.size()))


## 공 모양 불길: 안쪽 밝은 공 + 바깥 주황 공이 반경까지 퍼졌다 사라짐
func _show_blast(p: Vector3, r: float) -> void:
    var outer := MeshInstance3D.new()
    outer.mesh = _flame_core_mesh
    outer.material_override = _mat_flame
    outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(outer)
    outer.global_position = p
    outer.scale = Vector3.ONE * 0.3
    var core := MeshInstance3D.new()
    core.mesh = _flame_core_mesh
    core.material_override = _mat_flame_core
    core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(core)
    core.global_position = p
    core.scale = Vector3.ONE * 0.2
    var full := r / 0.75                 # 구 메쉬 반지름 0.75
    var tw := create_tween()
    tw.set_parallel(true)
    tw.tween_property(outer, "scale", Vector3.ONE * full, 0.1).set_ease(Tween.EASE_OUT)
    tw.tween_property(core, "scale", Vector3.ONE * full * 0.55, 0.1).set_ease(Tween.EASE_OUT)
    tw.chain().tween_interval(FLAME_TIME - 0.2)
    tw.chain().tween_property(outer, "scale", Vector3.ONE * full * 0.15, 0.2).set_ease(Tween.EASE_IN)
    tw.parallel().tween_property(core, "scale", Vector3.ZERO, 0.2)
    tw.chain().tween_callback(outer.queue_free)
    tw.chain().tween_callback(core.queue_free)


## 부서진 블록 자리에 짧은 불기둥
func _show_flame_at(p: Vector3) -> void:
    var m := MeshInstance3D.new()
    m.mesh = _flame_mesh
    m.material_override = _mat_flame
    m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(m)
    m.global_position = p
    m.scale = Vector3(0.3, 0.2, 0.3)
    var tw := create_tween()
    tw.tween_property(m, "scale", Vector3(0.9, 1.1, 0.9), 0.1).set_ease(Tween.EASE_OUT)
    tw.tween_interval(FLAME_TIME - 0.25)
    tw.tween_property(m, "scale", Vector3(0.2, 2.0, 0.2), 0.2).set_ease(Tween.EASE_IN)
    tw.tween_callback(m.queue_free)


## 그 시각에 발 위치 feet 에 서 있던 캐릭터가 불길에 맞으면 불길 주인 slot, 아니면 -2 (내 폭탄 불길에도 맞음)
func _in_flame(feet: Vector3, t: float) -> int:
    for fl in flames:
        if t >= float(fl.t0) and t < float(fl.t1):
            if Phys.hits_body(board, floor_y, fl.p, float(fl.r), feet, Fighter.RADIUS * BODY_SCALE, Fighter.HEIGHT * BODY_SCALE):
                return int(fl.owner)
    return -2


func _in_flame_point(p: Vector3, t: float) -> bool:
    for fl in flames:
        if t >= float(fl.t0) and t < float(fl.t1) and Phys.hits_point(board, floor_y, fl.p, float(fl.r) + Phys.R, p):
            return true
    return false


## 봇: 불길이 덮은 칸
func flame_cells(fl: Dictionary) -> Dictionary:
    if not fl.has("cells"):
        fl.cells = Phys.danger_cells(board, floor_y, fl.p, float(fl.r) + BOT_MARGIN, Fighter.RADIUS * BODY_SCALE, Fighter.HEIGHT * BODY_SCALE)
    return fl.cells


func _prune_flames(now: float) -> void:
    while not flames.is_empty() and float(flames[0].t1) < now - HISTORY_SEC - 0.5:
        flames.pop_front()


# ================================================================ 아이템
## 아이템 종류별 이름·색 (HUD·도움말도 씀)
const ITEM_NAMES := ["범위 +", "폭탄 +1", "속도 +", "쿨타임 -"]
const ITEM_COLORS := [Color(1.0, 0.32, 0.12), Color(0.55, 0.4, 1.0), Color(0.2, 0.75, 1.0), Color(0.3, 0.9, 0.35)]


func _add_item(i: int, kind: int) -> void:
    items[i] = kind
    if is_server():
        return
    var root := Node3D.new()
    add_child(root)
    root.global_position = board.center(board.cell(i)) + Vector3(0, top_y(board.cell(i)) + 0.7, 0)
    var colr: Color = ITEM_COLORS[kind]
    # 바닥 빛 고리 (아이템 색) — 멀리서도 아이템 칸이 보이게
    var halo := MeshInstance3D.new()
    var hm := TorusMesh.new()
    hm.inner_radius = 0.62
    hm.outer_radius = 0.8
    halo.mesh = hm
    var hmat := StandardMaterial3D.new()
    hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    hmat.albedo_color = colr
    halo.material_override = hmat
    halo.position.y = -0.55
    halo.name = "Halo"
    root.add_child(halo)
    var spin := Node3D.new()
    spin.name = "Spin"
    root.add_child(spin)
    _build_item_icon(spin, kind, colr)
    var l := Label3D.new()
    l.text = ITEM_NAMES[kind]
    l.font = NAME_FONT
    l.font_size = 72
    l.outline_size = 18
    l.outline_modulate = colr.darkened(0.55)
    l.pixel_size = 0.006
    l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    l.no_depth_test = true
    l.modulate = colr.lightened(0.45)
    l.position.y = 0.95
    root.add_child(l)
    root.scale = Vector3.ONE * 0.1
    var tw := create_tween()
    tw.tween_property(root, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
    _item_nodes[i] = root


## 아이템 모양: 불꽃 = 불꽃 모양(겹친 원뿔), 폭탄 = 작은 폭탄 + 심지, 속도 = 빨리감기 화살표 ▶▶, 쿨타임 = 시계
func _build_item_icon(root: Node3D, kind: int, colr: Color) -> void:
    var mat := Toon.make(colr, {"rim_strength": 0.6})
    match kind:
        Board.ITEM_FIRE:
            for k in 3:
                var cone := MeshInstance3D.new()
                var cm := CylinderMesh.new()
                cm.top_radius = 0.0
                cm.bottom_radius = [0.42, 0.3, 0.18][k]
                cm.height = [0.95, 0.75, 0.5][k]
                cone.mesh = cm
                cone.material_override = Toon.make([colr, Color(1.0, 0.62, 0.1), Color(1.0, 0.95, 0.4)][k], {"rim_strength": 0.5})
                cone.position = Vector3(0, -0.1 + [0.0, -0.06, -0.12][k], [0.0, 0.08, 0.16][k])
                root.add_child(cone)
            var ball := MeshInstance3D.new()
            var sm := SphereMesh.new()
            sm.radius = 0.42
            sm.height = 0.6
            ball.mesh = sm
            ball.material_override = mat
            ball.position.y = -0.4
            root.add_child(ball)
        Board.ITEM_BOMB:
            var ball := MeshInstance3D.new()
            var sm := SphereMesh.new()
            sm.radius = 0.38
            sm.height = 0.76
            ball.mesh = sm
            ball.material_override = mat          # 진짜 폭탄(검정)과 헷갈리지 않게 아이템 색 (보라)
            root.add_child(ball)
            var band := MeshInstance3D.new()
            var tm := TorusMesh.new()
            tm.inner_radius = 0.34
            tm.outer_radius = 0.44
            band.mesh = tm
            band.material_override = mat
            band.rotation.x = PI * 0.5
            root.add_child(band)
            var fuse := MeshInstance3D.new()
            var cm := CylinderMesh.new()
            cm.top_radius = 0.05
            cm.bottom_radius = 0.07
            cm.height = 0.28
            fuse.mesh = cm
            fuse.material_override = _mat_fuse
            fuse.position = Vector3(0.08, 0.45, 0)
            fuse.rotation.z = -0.4
            root.add_child(fuse)
            var spark := MeshInstance3D.new()
            var sp := SphereMesh.new()
            sp.radius = 0.1
            sp.height = 0.2
            spark.mesh = sp
            spark.material_override = _mat_spark
            spark.position = Vector3(0.15, 0.6, 0)
            root.add_child(spark)
        Board.ITEM_SPEED:
            # ▶▶ (두 겹 화살표), 양쪽에서 보이도록 두께 있는 상자로
            for j in 2:
                for k in 2:
                    var bar := MeshInstance3D.new()
                    var bm := BoxMesh.new()
                    bm.size = Vector3(0.52, 0.16, 0.2)
                    bar.mesh = bm
                    bar.material_override = mat
                    var sgn := 1.0 if k == 0 else -1.0
                    bar.position = Vector3(-0.22 + j * 0.36, sgn * 0.16, 0)
                    bar.rotation.z = -sgn * PI * 0.25
                    root.add_child(bar)
        Board.ITEM_COOL:
            var disc := MeshInstance3D.new()
            var cm := CylinderMesh.new()
            cm.top_radius = 0.44
            cm.bottom_radius = 0.44
            cm.height = 0.16
            disc.mesh = cm
            disc.material_override = mat
            disc.rotation.x = PI * 0.5
            root.add_child(disc)
            var face := MeshInstance3D.new()
            var fm := CylinderMesh.new()
            fm.top_radius = 0.34
            fm.bottom_radius = 0.34
            fm.height = 0.2
            face.mesh = fm
            face.material_override = Toon.make(Color(0.98, 0.97, 0.9), {"rim_strength": 0.0})
            face.rotation.x = PI * 0.5
            root.add_child(face)
            var hand_mat := Toon.make(Color(0.12, 0.12, 0.15), {"rim_strength": 0.0})
            for side in [-1.0, 1.0]:
                for k in 2:
                    var hand := MeshInstance3D.new()
                    var bm := BoxMesh.new()
                    bm.size = Vector3(0.06, [0.26, 0.18][k], 0.04)
                    hand.mesh = bm
                    hand.material_override = hand_mat
                    var ang: float = [0.0, -PI * 0.5][k]
                    var half: float = [0.13, 0.09][k]
                    hand.rotation.z = ang
                    hand.position = Vector3(-sin(ang) * half, cos(ang) * half, side * 0.11)
                    root.add_child(hand)


func _remove_item(i: int, burned: bool) -> void:
    items.erase(i)
    var n: Node3D = _item_nodes.get(i)
    _item_nodes.erase(i)
    if n == null:
        return
    if burned:
        n.queue_free()
        return
    var tw := create_tween()
    tw.tween_property(n, "scale", Vector3.ONE * 1.5, 0.08)
    tw.tween_property(n, "scale", Vector3.ZERO, 0.12)
    tw.tween_callback(n.queue_free)


func _pick_item(f: Fighter, i: int) -> void:
    var kind := int(items[i])
    _remove_item(i, false)
    _apply_item(f, kind)
    if is_server():
        broadcast(["item", i, f.slot, kind])


func _apply_item(f: Fighter, kind: int) -> void:
    var s: Array = stats[f.slot]
    match kind:
        Board.ITEM_FIRE:
            s[1] = mini(int(s[1]) + 1, MAX_POWER)
        Board.ITEM_BOMB:
            s[0] = mini(int(s[0]) + 1, MAX_BOMBS)
        Board.ITEM_SPEED:
            s[2] = mini(int(s[2]) + 1, MAX_SPEED)
            f.move_speed = BASE_SPEED + SPEED_STEP * int(s[2])
        Board.ITEM_COOL:
            s[3] = mini(int(s[3]) + 1, MAX_COOL)
    if not is_server():
        var txt: String = ["범위 +1m!", "폭탄 +1", "속도 +1", "쿨타임 -0.15초"][kind]
        popup_text(f.global_position + Vector3(0, 2.4, 0), txt, (ITEM_COLORS[kind] as Color).lightened(0.3))
        if f == human:
            Sfx.play("pickup")
        else:
            Sfx.play_at("pickup", f.global_position, self, -6.0)
        f.voice("pickup", 0.1)


# ================================================================ 판정 (서버·오프라인)
## 위치 하나로 판정: 용암·불길·아이템
func _judge_sample(f: Fighter, t: float, pos: Vector3) -> void:
    if f.dead or _ended or play_start_t < 0.0 or t < play_start_t:
        return
    if pos.y < floor_y + LAVA_OUT:
        _knock_out(f, -1, pos)
        return
    var c := board.cell_at(pos)
    var i := board.idx(c)
    var who := _in_flame(pos, t)                 # 내 폭탄 불길에도 맞는다 (안 맞는 건 던질 때 날아가는 폭탄뿐). 사이에 블록이 있으면 막힘
    if who > -2:
        _knock_out(f, who, pos)
        return
    if items.has(i) and absf(pos.y - top_y(c)) < 2.2:
        _pick_item(f, i)


func _knock_out(f: Fighter, killer: int, pos: Vector3) -> void:
    out_info[f.slot] = [maxf(net_now() - play_start_t, 0.0), killer]
    if is_server():
        broadcast(["out", f.slot, killer, pos])
    _on_out(f, killer)


func _on_out(f: Fighter, killer: int) -> void:
    if not f.remote and not f.dead and killer >= 0:
        f.velocity.y = 8.0
        f.knock = Vector3(randf() - 0.5, 0, randf() - 0.5).normalized() * 3.0
    f.die()
    var kname := ""
    if killer == -1:
        kname = "떨어짐"
    elif killer == f.slot:
        kname = "자폭"
    elif killer >= 0 and killer < fighters.size():
        kname = fighters[killer].display_name + "의 폭탄"
        if not is_server() and not fighters[killer].dead:
            fighters[killer].voice("laugh", 0.4)      # 맞힌 사람이 웃음
    _feed("%s 탈락 (%s)" % [f.display_name, kname], Color(1.0, 0.5, 0.45) if f == human else Color(0.9, 0.9, 0.9))
    if f == human:
        human_result = "탈락 — " + kname + " · 유령이 되어 밖에서 폭탄을 던질 수 있어요"
    if not is_server():
        popup_text(f.global_position + Vector3(0, 2.4, 0), "펑!" if killer >= 0 else "앗 뜨거!", Color(1.0, 0.55, 0.25))
        get_tree().create_timer(0.7).timeout.connect(func():
            if is_instance_valid(f) and f.visual:
                f.visual.visible = false
                if f.name_tag:
                    f.name_tag.visible = false)
    get_tree().create_timer(GHOST_DELAY).timeout.connect(func():
        if is_inside_tree() and not _ended:
            _make_ghost(f))


func _feed(text: String, color: Color) -> void:
    feed.append({"text": text, "color": color, "time": Time.get_ticks_msec() / 1000.0})
    if feed.size() > 5:
        feed.pop_front()

func _check_end() -> void:
    if _ended or play_start_t < 0.0:
        return
    var t := net_now()
    var alive := alive_fighters()
    var over := t - play_start_t >= TIME_LIMIT
    if not over:
        if teams >= 2:
            var tset := {}
            for f in alive:
                tset[f.team] = true
            if tset.size() > 1:
                return
        elif alive.size() > 1:
            return
    _ended = true
    state = State.ENDED
    state_time = 0.0
    var places := _placements()
    winner_text = _winner_text(alive, over)
    if is_server():
        broadcast(["end", winner_text, elapsed])
        print("[server] 경기 종료 #%d %s" % [room_id(), winner_text])
        report_result(places)

func _winner_text(alive: Array[Fighter], over: bool) -> String:
    if alive.is_empty():
        return "무승부! 모두 날아갔어요"
    if teams >= 2:
        var tset := {}
        for f in alive:
            tset[f.team] = true
        if tset.size() == 1:
            return "%s 승리!" % Teams.team_name(alive[0].team)
        return "시간 종료 — 무승부"
    if alive.size() == 1:
        return "%s 승리!" % alive[0].display_name
    return "시간 종료 — %d명 공동 1등" % alive.size() if over else "무승부"


## 순위: 살아남은 사람 > 늦게 탈락한 사람

func _score(f: Fighter) -> float:
    if not f.dead:
        return 1.0e6
    return float(out_info[f.slot][0]) if out_info.has(f.slot) else 0.0

func _placements() -> Array:
    if teams >= 2:
        return _team_placements()
    var order := fighters.duplicate()
    order.sort_custom(func(a: Fighter, b: Fighter): return _score(a) > _score(b))
    var out := []
    var rank := 0
    var prev := INF
    for i in order.size():
        var f: Fighter = order[i]
        var s := _score(f)
        if i == 0 or absf(s - prev) > 0.01:
            rank = i + 1
        prev = s
        out.append({"rank": rank, "members": [participant(f)], "team": ""})
    return out


## 팀 순위: 살아남은 팀원 수 → 마지막 팀원이 탈락한 시각

func _team_placements() -> Array:
    var key := {}
    var members := {}
    for f in fighters:
        if not key.has(f.team):
            key[f.team] = [0, 0.0]
            members[f.team] = []
        members[f.team].append(participant(f))
        var k: Array = key[f.team]
        if not f.dead:
            k[0] += 1
        elif out_info.has(f.slot):
            k[1] = maxf(float(k[1]), float(out_info[f.slot][0]))
    var order: Array = key.keys()
    order.sort_custom(func(a, b): return _team_key(key[a]) > _team_key(key[b]))
    var out := []
    var rank := 0
    var prev := INF
    for i in order.size():
        var tm: int = order[i]
        var s := _team_key(key[tm])
        if i == 0 or absf(s - prev) > 0.01:
            rank = i + 1
        prev = s
        out.append({"rank": rank, "members": members[tm], "team": Teams.team_name(tm)})
    return out

static func _team_key(k: Array) -> float:
    return float(k[0]) * 10000.0 + float(k[1])


# ================================================================ 유령
func _make_ghost(f: Fighter) -> void:
    if ghosts.has(f.slot):
        return
    var s := board.ghost_project(f.global_position)
    var g := {"s": s, "cool": net_now() + 1.5, "node": null, "target_s": s}
    ghosts[f.slot] = g
    if is_server():
        return
    var root := Node3D.new()
    add_child(root)
    var col := f.body_color
    var body_mat := StandardMaterial3D.new()
    body_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    body_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    body_mat.albedo_color = Color(col.lerp(Color.WHITE, 0.45), 0.7)
    var head := MeshInstance3D.new()
    var sm := SphereMesh.new()
    sm.radius = 0.55
    sm.height = 1.1
    head.mesh = sm
    head.material_override = body_mat
    head.position.y = 0.6
    root.add_child(head)
    var tail := MeshInstance3D.new()
    var cm := CylinderMesh.new()
    cm.top_radius = 0.55
    cm.bottom_radius = 0.05
    cm.height = 0.9
    tail.mesh = cm
    tail.material_override = body_mat
    tail.position.y = 0.05
    root.add_child(tail)
    for sx in [-0.2, 0.2]:
        var eye := MeshInstance3D.new()
        var em := SphereMesh.new()
        em.radius = 0.09
        em.height = 0.18
        eye.mesh = em
        eye.material_override = Toon.make(Color(0.1, 0.1, 0.15), {"rim_strength": 0.0})
        eye.position = Vector3(sx, 0.72, -0.48)
        root.add_child(eye)
    var l := Label3D.new()
    l.text = f.display_name
    l.font = NAME_FONT
    l.font_size = 48
    l.outline_size = 10
    l.pixel_size = 0.006
    l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    l.no_depth_test = true
    l.modulate = Color(col.lerp(Color.WHITE, 0.5), 0.85)
    l.position.y = 1.5
    root.add_child(l)
    root.global_position = board.ghost_pos(s) + Vector3(0, floor_y + Board.LAYERS * Board.BLOCK + 1.2, 0)
    g.node = root
    if f == human:
        f.set_spectate(null)
        f.cam_follow = root
        f.spring_arm.spring_length = maxf(f.spring_arm.spring_length, 12.0)     # 유령은 밖에서 넓게

func ghost_cooldown_left(slot: int) -> float:
    if not ghosts.has(slot):
        return 0.0
    return maxf(float(ghosts[slot].cool) - net_now(), 0.0)


## 사람 유령 조작 (이 기기의 내 유령)


## 사람 유령 조작 (이 기기의 내 유령): 이동으로 테두리를 돌고, 던지기 키를 누르면 던짐
func _drive_my_ghost(delta: float) -> void:
    if human == null or not ghosts.has(human.slot) or not is_playing():
        return
    var g: Dictionary = ghosts[human.slot]
    var tan := board.ghost_tangent(float(g.s))
    var mv := human.intent_move
    g.s = fposmod(float(g.s) + mv.dot(tan) * GHOST_SPEED * delta, board.ghost_len())
    var pressed := human.intent_charge or human.intent_jump
    if pressed and not _ghost_charge_was and ghost_cooldown_left(human.slot) <= 0.0:
        if is_client():
            send_to_server(["gthrow", float(g.s)])
            g.cool = net_now() + 0.4
        else:
            _ghost_throw(human.slot, float(g.s))
    _ghost_charge_was = pressed
    human.intent_jump = false


## 서버·오프라인: 유령 던지기
func _ghost_throw(slot: int, s: float) -> void:
    if not ghosts.has(slot) or not is_playing():
        return
    var g: Dictionary = ghosts[slot]
    if net_now() < float(g.cool) or active_bombs_of(slot, true) > 0:
        return
    var c := board.ghost_target(s)
    if c.x < 0:
        return
    g.cool = net_now() + GHOST_COOLDOWN
    if is_server():
        broadcast(["gcool", slot, float(g.cool)])
    var from := board.ghost_pos(s) + Vector3(0, floor_y + Board.LAYERS * Board.BLOCK + 1.6, 0)
    # 그 칸 꼭대기에 떨어지게 속도를 거꾸로 계산 (떨어진 뒤엔 똑같이 조금 구름)
    var to := board.center(c) + Vector3(0, top_y(c) + Phys.R, 0)
    var tm := 0.7 + Vector2(to.x - from.x, to.z - from.z).length() / 25.0
    var vel := (to - from) / tm + Vector3(0, Phys.GRAVITY * tm * 0.5, 0)
    _create_bomb(slot, GHOST_POWER, true, from, vel)


func _drive_bot_ghosts(delta: float) -> void:
    for slot in ghosts:
        var f: Fighter = fighters[slot]
        if f.peer_id != 0 or f == human:
            continue
        var g: Dictionary = ghosts[slot]
        var best: Fighter = null
        var bd := INF
        var gp := board.ghost_pos(float(g.s))
        for o in fighters:
            if o.dead or (f.team >= 0 and o.team == f.team):
                continue
            var d := o.global_position.distance_to(gp)
            if d < bd:
                bd = d
                best = o
        if best == null:
            continue
        var ts := board.ghost_project(best.global_position)
        var L := board.ghost_len()
        var diff := fposmod(ts - float(g.s) + L * 0.5, L) - L * 0.5
        g.s = fposmod(float(g.s) + clampf(diff, -1.0, 1.0) * GHOST_SPEED * 0.6 * delta, L)
        if absf(diff) < 1.2 and ghost_cooldown_left(slot) <= 0.0 and _rng.randf() < delta * 1.2:
            _ghost_throw(slot, float(g.s))

func _update_ghost_nodes(delta: float) -> void:
    var t := Time.get_ticks_msec() * 0.001
    for slot in ghosts:
        var g: Dictionary = ghosts[slot]
        var n: Node3D = g.node
        if n == null:
            continue
        var goal := board.ghost_pos(float(g.s)) + Vector3(0, floor_y + Board.LAYERS * Board.BLOCK + 1.2 + sin(t * 2.5 + slot) * 0.15, 0)
        if n.global_position.distance_to(goal) > 6.0:
            n.global_position = goal
        else:
            n.global_position = n.global_position.lerp(goal, 1.0 - exp(-12.0 * delta))
        var inward := board.ghost_tangent(float(g.s)).cross(Vector3.UP)
        n.rotation.y = atan2(-inward.x, -inward.z)


# ================================================================ 진행
func _physics_process(delta: float) -> void:
    match net_role:
        NetRole.SERVER:
            _server_tick(delta)
            return
        NetRole.CLIENT:
            _client_tick(delta)
            _drive_my_ghost(delta)
            _update_ghost_nodes(delta)
            return
    state_time += delta
    var now := net_now()
    match state:
        State.COUNTDOWN:
            if state_time >= countdown_time:
                state = State.PLAYING
                state_time = 0.0
                play_start_t = now
        State.PLAYING:
            elapsed = now - play_start_t
            _step_bombs(delta, now)
            _update_bombs(now)
            for f in fighters:
                _judge_sample(f, now, f.global_position)
            _drive_my_ghost(delta)
            _drive_bot_ghosts(delta)
            _prune_flames(now)
            _check_end()
    _update_ghost_nodes(delta)


func _process(delta: float) -> void:
    if is_server():
        return
    var t := net_now()
    for id in bombs:
        var b: Dictionary = bombs[id]
        var vis: Node3D = b.node
        if not is_instance_valid(vis):
            continue
        var p: Vector3 = b.s.p
        # 서버 위치로 고쳐질 때 툭 튀지 않게 살짝 따라감 (날아가는 중엔 바로)
        vis.global_position = vis.global_position.lerp(p, 1.0 - exp(-25.0 * delta)) if b.s.touched else p
        if not b.s.touched:
            var zn = b.get("zone")
            if zn != null and is_instance_valid(zn):
                (zn as Node3D).visible = false           # 날아가는 중엔 범위를 안 보여 줌 (어디서 멈출지는 직접 가늠)
            continue                                     # 날아가는 동안 돌지 않고 반듯하게 (헷갈리지 않게)
        if not b.landed:
            b.landed = true
            Sfx.play_at("kick", p, self, -6.0)
            _surprise_near(b)
        var left := float(b.t) - t
        var k := 1.0 - clampf(left / LAND_FUSE, 0.0, 1.0)          # 0 → 1 (터질 때)
        var blink := 0.5 + 0.5 * sin(t * lerpf(6.0, 26.0, k))
        _place_zone(b, vis.global_position, 0.14, 0.95, lerpf(0.8, 1.25, blink * k + (1.0 - k) * 0.5), true)
        var rate := lerpf(16.0, 4.0, clampf(left / LAND_FUSE, 0.0, 1.0))
        vis.scale = Vector3.ONE * (1.0 + 0.1 * sin(Time.get_ticks_msec() * 0.001 * rate) + clampf(0.6 - left, 0.0, 0.6) * 0.35)
        var spark: Node3D = vis.get_node_or_null("Spark")
        if spark:
            spark.scale = Vector3.ONE * randf_range(0.7, 1.4)
    for i in _item_nodes:
        var n: Node3D = _item_nodes[i]
        if is_instance_valid(n):
            var sp: Node3D = n.get_node_or_null("Spin")
            if sp:
                sp.rotation.y += delta * 1.6
            var ty := top_y(board.cell(int(i))) + 0.7 + sin(Time.get_ticks_msec() * 0.003 + int(i)) * 0.12
            n.global_position.y = lerpf(n.global_position.y, ty, 1.0 - exp(-12.0 * delta))
    # 던질 거리 표시 (내가 누르고 있는 동안): 발 높이에서 앞으로, 서서 평평한 곳에 던졌을 때 떨어지는 거리만큼 (늘 같은 거리)
    if _aim:
        var show := human != null and not human.dead and human.charging and is_playing() and human.charge_time >= human.tap_threshold
        _aim.visible = show
        if show:
            var d := flat_range(human.get_charge_ratio())
            var fw := human.aim_dir()
            _aim.global_position = human.global_position + Vector3(0, 0.12, 0)
            _aim.rotation = Vector3(0, atan2(-fw.x, -fw.z), 0)
            var dashes: Array = _aim.get_meta("dashes")
            var gap := 0.75
            var scroll := fmod(Time.get_ticks_msec() * 0.0015, gap)
            for i in dashes.size():
                var z := 1.0 + scroll + i * gap
                var dn: Node3D = dashes[i]
                dn.visible = z < d - 0.8
                dn.position = Vector3(0, 0, -z)
            _aim_arrow.position = Vector3(0, 0, -d)
            (_aim_arrow.get_node("Bob") as Node3D).position.y = 0.2 + 0.3 * absf(sin(Time.get_ticks_msec() * 0.006))


## 폭탄이 처음 떨어졌을 때 터질 범위 안에 있으면 그 캐릭터가 "헉!" (던진 사람 빼고)
func _surprise_near(b: Dictionary) -> void:
    var r := Phys.blast_radius(int(b.power))
    for f in fighters:
        if f.dead or f.slot == int(b.owner):
            continue
        if Phys.hits_body(board, floor_y, b.s.p, r, f.global_position, Fighter.RADIUS * BODY_SCALE, Fighter.HEIGHT * BODY_SCALE):
            f.voice("surprise", randf_range(0.0, 0.12))


## 밀치기는 이 게임에 없음 (밀치기 키 = 던지기)
func deliver_push(_attacker: Fighter, _target: Fighter, _impulse: Vector3, _stun: float) -> bool:
    return false


# ================================================================ 서버
func _server_tick(delta: float) -> void:
    var now := net_now()
    match state:
        State.COUNTDOWN:
            if play_start_t < 0.0:
                _wait_time += delta
                if _all_loaded() or _wait_time > LOAD_WAIT_MAX:
                    play_start_t = now + countdown_time
                    broadcast(["start", play_start_t])
            elif now >= play_start_t:
                state = State.PLAYING
                state_time = 0.0
                for f in fighters:
                    f.net_pending.clear()
        State.PLAYING:
            elapsed = now - play_start_t
            state_time += delta
            _step_bombs(delta, now)
            _update_bombs(now)
            for f in fighters:
                if f.remote:
                    for e in f.net_pending:
                        _judge_sample(f, float(e[0]), e[1])
                    f.net_pending.clear()
                else:
                    _judge_sample(f, now, f.global_position)
            _drive_bot_ghosts(delta)
            _prune_flames(now)
            _check_end()
        State.ENDED:
            state_time += delta
    for f in fighters:
        if not f.remote:
            _record_history(f, now, f.global_position)
    if play_start_t < 0.0:
        return
    _snap_timer -= delta
    if _snap_timer <= 0.0:
        _snap_timer += 1.0 / SNAPSHOT_HZ
        var data := PackedFloat32Array()
        for f in fighters:
            var t: float = f.net_history[-1][0] if f.remote and not f.net_history.is_empty() else now
            Sync.append(data, f, t - now)
        broadcast(["snap", now, data], false)
    _bomb_timer -= delta
    if _bomb_timer <= 0.0 and not bombs.is_empty():
        _bomb_timer += 1.0 / BOMB_HZ
        var moving: Array = []
        for id in bombs:
            if not bombs[id].s.rest or not bombs[id].get("rest_sent", false):
                moving.append(bombs[id])
                bombs[id].rest_sent = bool(bombs[id].s.rest)
        if not moving.is_empty():
            broadcast(["bst", now, _bomb_state_data(moving)], false)
    _ghost_timer -= delta
    if _ghost_timer <= 0.0 and not ghosts.is_empty():
        _ghost_timer += 1.0 / GHOST_HZ
        var gd := PackedFloat32Array()
        for slot in ghosts:
            gd.append(float(slot))
            gd.append(float(ghosts[slot].s))
        broadcast(["ghs", gd], false)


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
    var ok := f != null and _loaded.has(pid) and is_playing()
    match String(msg[0]):
        "loaded":
            _loaded[pid] = true
        "st":
            # 이전 라운드 화면이 보내던 상태는 버린다 (loaded 이후 + 경기 시작 이후 것만)
            if f and not f.dead and msg.size() >= 3 and _loaded.has(pid) and play_start_t > 0.0 and float(msg[1]) >= play_start_t:
                _server_receive_state(f, float(msg[1]), msg[2])
        "throw":
            # 클라이언트 시계가 조금 빠를 수 있어 0.2초 여유
            if ok and not f.dead and msg.size() >= 3 and msg[1] is Vector3 and msg[2] is Vector3 \
                    and bombs_ready(f.slot, net_now() + 0.2) > 0:
                _use_bomb(f.slot)
                var from: Vector3 = msg[1]
                var vel: Vector3 = msg[2]
                if from.distance_to(hand_pos(f)) < 4.0:
                    # 속도는 던질 수 있는 범위로 자름 (달리며·점프하며 던지는 만큼 여유)
                    var hv := Vector2(vel.x, vel.z).limit_length(THROW_VH_MAX + 8.0)
                    vel = Vector3(hv.x, clampf(vel.y, -16.0, THROW_VY_MAX + 10.0), hv.y)
                    _create_bomb(f.slot, stat(f.slot, 1), false, from, vel)
        "gh":
            if f and f.dead and ghosts.has(f.slot) and msg.size() >= 2:
                ghosts[f.slot].s = fposmod(float(msg[1]), board.ghost_len())
        "gthrow":
            if ok and f.dead and ghosts.has(f.slot) and msg.size() >= 2:
                var s := fposmod(float(msg[1]), board.ghost_len())
                ghosts[f.slot].s = s
                _ghost_throw(f.slot, s)
        "pop":
            if msg.size() >= 4:
                broadcast(["pop", String(msg[1]), msg[2], msg[3]], true, pid)


func _server_receive_state(f: Fighter, t: float, data: PackedFloat32Array) -> void:
    if data.size() < Sync.STRIDE:
        return
    var now := net_now()
    t = clampf(t, now - HISTORY_SEC, now + 0.05)
    var e := Sync.entry_at(data, 0, t)
    var pos: Vector3 = e[1]
    if not f.net_history.is_empty():
        var last: Array = f.net_history[-1]
        var dt := maxf(t - float(last[0]), 0.016)
        if pos.distance_to(last[1]) > 40.0 * dt + 1.0:
            f.net_rejects += 1
            if f.net_rejects < 20:
                return
    f.net_rejects = 0
    f.global_position = pos
    f.rotation.y = e[2]
    f.velocity = e[3]
    Sync.apply_flags(f, int(e[4]), float(e[5]))
    _record_history(f, t, pos)
    f.net_pending.append([t, pos, e[2], e[3], e[4]])

func on_player_left(pid: int) -> void:
    if not _slot_of_peer.has(pid):
        return
    var f := fighters[_slot_of_peer[pid]]
    if teams >= 2:
        _slot_of_peer.erase(pid)
        f.peer_id = 0
        f.remote = false
        f.display_name = "Bot (%s)" % f.display_name
        f.net_history.clear()
        if not f.dead:
            var brain := BOT_BRAIN.new()
            brain.game = self
            f.add_child(brain)
        broadcast(["takeover", f.slot, f.display_name])
        return
    if not f.dead and state != State.ENDED:
        _knock_out(f, -1, f.global_position)


# ================================================================ 클라이언트
func _client_tick(delta: float) -> void:
    var now := net_now()
    match state:
        State.COUNTDOWN:
            if play_start_t > 0.0:
                state_time = clampf(countdown_time - (play_start_t - now), 0.0, countdown_time)
                if now >= play_start_t:
                    state = State.PLAYING
                    state_time = 0.0
            else:
                state_time = 0.0
        State.PLAYING:
            elapsed = maxf(now - play_start_t, 0.0)
            state_time += delta
            _step_bombs(delta, now)
        State.ENDED:
            state_time += delta
    for f in fighters:
        if f.remote and not f.dead:
            Sync.apply_interpolated(f, _render_time(f))
    _send_timer -= delta
    if _send_timer <= 0.0 and human and not human.dead:
        _send_timer += 1.0 / SEND_HZ
        _send_timer = maxf(_send_timer, 0.0)
        var data := PackedFloat32Array()
        Sync.append(data, human, 0.0)
        send_to_server(["st", now, data], false)
    _ghost_send_timer -= delta
    if human and human.dead and ghosts.has(human.slot) and _ghost_send_timer <= 0.0:
        _ghost_send_timer = 1.0 / 15.0
        send_to_server(["gh", float(ghosts[human.slot].s)], false)

func _render_time(f: Fighter) -> float:
    return net_now() - clampf(f.net_lag + 0.05, 0.08, 0.4)


func on_server_message(msg: Array) -> void:
    if msg.is_empty():
        return
    var now := net_now()
    match String(msg[0]):
        "start":
            play_start_t = float(msg[1])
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
        "bomb":
            if not bombs.has(int(msg[1])):
                _add_bomb(int(msg[1]), int(msg[2]), int(msg[3]), bool(msg[4]), msg[5], msg[6], float(msg[7]))
        "sink":
            _sink_bomb(int(msg[1]))
        "bst":
            _apply_bomb_states(float(msg[1]), msg[2])
        "boom":
            _apply_boom(msg[2], msg[3], msg[4], msg[5], msg[6], float(msg[1]))
        "item":
            var f := _fighter_at(int(msg[2]))
            if items.has(int(msg[1])):
                _remove_item(int(msg[1]), false)
            if f:
                _apply_item(f, int(msg[3]))
        "out":
            var f := _fighter_at(int(msg[1]))
            if f and not f.dead:
                if f.remote and msg.size() >= 4:
                    f.global_position = msg[3]
                out_info[f.slot] = [elapsed, int(msg[2])]
                _on_out(f, int(msg[2]))
        "ghs":
            var gd: PackedFloat32Array = msg[1]
            for k in range(0, gd.size() - 1, 2):
                var slot := int(gd[k])
                if ghosts.has(slot) and not (human and slot == human.slot):
                    ghosts[slot].s = gd[k + 1]
        "gcool":
            if ghosts.has(int(msg[1])):
                ghosts[int(msg[1])].cool = float(msg[2])
        "pop":
            popup_text(msg[2], String(msg[1]), msg[3])
        "knock":
            if human and not human.dead:
                human.receive_push(msg[1], float(msg[2]), _fighter_at(int(msg[3])))
        "end":
            state = State.ENDED
            state_time = 0.0
            winner_text = String(msg[1])
            elapsed = float(msg[2])
            _ended = true
        "takeover":
            var tf := _fighter_at(int(msg[1]))
            if tf:
                tf.display_name = String(msg[2])
                if tf.name_tag:
                    tf.name_tag.text = tf.display_name


func _fighter_at(slot: int) -> Fighter:
    return fighters[slot] if slot >= 0 and slot < fighters.size() else null

func _on_net_disconnected() -> void:
    _feed("서버와 연결이 끊어졌습니다", Color(1.0, 0.5, 0.45))
    get_tree().create_timer(2.0).timeout.connect(func():
        if is_inside_tree():
            leave_to_menu())

func _exit_tree() -> void:
    if Net.game_message.is_connected(on_server_message):
        Net.game_message.disconnect(on_server_message)
    if Net.disconnected.is_connected(_on_net_disconnected):
        Net.disconnected.disconnect(_on_net_disconnected)

