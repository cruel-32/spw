class_name Fighter
extends CharacterBody3D
## 대결 캐릭터 (사람/봇 공용)
## - 이동, 점프
## - 밀치기: 짧게 누르면 제자리 밀기, 길게 누르면 차징(이동 감속 + 화살표) → 떼면 화살표 방향으로 돌진하며 밀쳐냄
##   풀차징: 더 멀리 돌진. 차징이 길수록 쿨타임 증가 (무적은 무적 아이템으로만)
## - 맞으면 넉백 + 경직(조작 불가), 몸끼리 부딪히면 살짝 튕김
## - 낙석에 닿으면 사망
## 사람은 입력을, 봇은 BotBrain이 intent_* 값을 채운다.
## 온라인: remote = true 인 캐릭터는 직접 움직이지 않고 네트워크로 받은 상태를 보여주기만 한다
##   (클라이언트: 나 이외 전원 / 서버: 사람 플레이어 — 각자 자기 PC에서 움직임)

signal died(fighter: Fighter)

const Toon := preload("res://scripts/world/toon.gd")
const Procedural := preload("res://scripts/world/procedural.gd")
const SHIELD_SHADER := preload("res://shaders/shield.gdshader")
const NAME_FONT := preload("res://fonts/Jua-Regular.ttf")
const Settings := preload("res://scripts/core/settings.gd")

@export_group("Move")
@export var move_speed := 6.0
@export var jump_velocity := 9.2         # 점프 높이는 예전(6.5 / 중력 1배)과 비슷하게, 대신 빠르게 오르내림
@export var ground_accel := 14.0
@export var air_accel := 4.0
@export var charge_move_mult := 0.55

@export_group("Push")
@export var charge_max_time := 1.2          # 이 시간 이상 누르면 풀차징
@export var tap_threshold := 0.15           # 이보다 짧게 누르면 '탭 밀기'
@export var tap_cooldown := 0.3            # 탭은 제자리 밀기 대신 쿨타임이 짧다
@export var charge_cooldown_min := 0.6
@export var charge_cooldown_max := 1.8
@export var dash_distance_min := 1.9
@export var dash_distance_max := 6.8
@export var push_reach := 2.5
@export var tap_lock_time := 0.3            # 탭 밀치기 동안 제자리 정지
@export var dash_end_lock_min := 0.4        # 차징 돌진이 빗나갔을 때 제자리 정지 (차징 0%)
@export var dash_end_lock_max := 0.7        # 〃 (풀차징)
@export var dash_hit_lock_min := 0.25       # 차징 돌진으로 맞혔을 때 제자리 정지 (차징 0%) — 헛치면 더 오래 서 있음
@export var dash_hit_lock_max := 0.45       # 〃 (풀차징)

@export_group("Look")
@export var body_color := Color(0.78, 0.58, 0.44)
@export var display_name := "Bot"
@export var is_human := false
@export var look := -1                 # 외형 번호 (머리 모양·피부색). -1 이면 slot 을 씀
@export var mouse_sensitivity := 0.0025   ## (안 씀: 감도는 옵션 Settings.mouse_sensitivity())

## 슬롯(참가 순서)별 몸 색 — 게임 안 캐릭터와 대기룸 초상화(ui/portraits/slot_N.png)가 같은 색을 쓴다
## 팀전 이름표 색 (scripts/core/teams.gd 의 팀 색과 같은 순서, 조금 밝게)
const TEAM_TAG_COLORS: Array[Color] = [Color(1.0, 0.55, 0.55), Color(0.6, 0.78, 1.0), Color(0.6, 0.92, 0.6), Color(1.0, 0.88, 0.4)]
const SLOT_COLORS: Array[Color] = [
    Color(0.90, 0.22, 0.27), Color(0.27, 0.48, 0.62), Color(1.0, 0.72, 0.01),
    Color(0.16, 0.62, 0.56), Color(0.48, 0.37, 0.65), Color(0.96, 0.50, 0.12),
    Color(0.94, 0.44, 0.61), Color(0.42, 0.69, 0.30),
    Color(0.55, 0.36, 0.22), Color(1.0, 0.36, 0.74), Color(0.45, 0.78, 0.86), Color(0.68, 0.71, 0.78),
]
const RADIUS := 0.4
const HEIGHT := 1.65
const COYOTE := 0.1
const JUMP_BUFFER := 0.12
const BUMP_FORCE := 3.5
const MAX_HELMETS := 2
const JUMP_GRAVITY_MULT := 2.0      # 스스로 점프한 동안의 중력 배수 (넉백으로 뜬 것은 1배)
const MAX_STACKS := 3               # 차징 가속·쿨타임 감소·글러브 아이템 최대 중첩 (많이 주운 사람이 너무 앞서가지 않게)
const CHARGE_RATE_PER_STACK := 0.25 # 차징 속도 +25% / 개
const COOLDOWN_PER_STACK := 0.2     # 쿨타임 = 기본 / (1 + 0.2 × 개수)
const GLOVE_FORCE_PER_STACK := 0.07 # 글러브: 밀치기 넉백 +7% / 개
const GLOVE_STUN_PER_STACK := 0.15  # 글러브: 상대 경직 시간 +15% / 개
const WALL_SLAM_STUN_MULT := 1.5
const CHAIN_MIN_SPEED := 5.0
const CLASH_FORCE := 11.0
const PUSH_FORCE := 20.0         # 밀치기 넉백 최대 (풀차징)
const CHARGE_PUSH_FORCE_MIN := 12.0  # 차징 밀치기 넉백 최소 (차징 0%) — 차징할수록 20까지
const TAP_PUSH_FORCE := 9.0      # 탭(제자리) 밀치기 넉백 — 연타보다 차징이 유리하게
const TAP_STUN := 0.25           # 탭 밀치기 경직
const STUN_MAX := 1.5            # 경직은 무엇이든(글러브·벽꽝 포함) 이보다 길어지지 않음
const STUN_GUARD := 0.5          # 경직이 풀린 뒤 이 시간 동안은 다시 경직되지 않음 (넉백은 받음) — 확정 콤보 방지
const PUSH_LIFT := 5.5

var game: Node
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

# 터치 입력 (TouchControls 가 채움)
var touch_mode := false
var touch_move := Vector2.ZERO      # 스틱: x 오른쪽, y 아래(=뒤) — Input.get_vector 와 같은 방향
var touch_jump := false             # 눌린 순간 true, 한 번 쓰고 false
var touch_push := false             # 누르고 있는 동안 true (차징)
var touch_aim := false              # 조준 버튼 토글 (aim_enabled 인 게임)

# 조작 의도
var intent_move := Vector3.ZERO     # 월드 방향, 길이 0~1
var intent_face := Vector3.ZERO     # 봇: 바라볼 방향 (0이면 이동 방향)
var intent_jump := false
var intent_charge := false          # 밀치기 키를 누르고 있는가

# 온라인 동기화
var slot := 0                       # 게임 안 캐릭터 번호 (네트워크 메시지에서 이 번호로 가리킴)
var peer_id := 0                    # 사람 플레이어의 접속 id (봇·오프라인은 0)
var team := -1                      # 팀전 팀 번호 (-1 = 개인전)
var remote := false
var net_on_floor := true
var net_invuln := false             # 주인이 보낸 무적 여부
var net_buffer: Array = []          # 클라이언트: 보간용 상태 버퍼
var net_history: Array = []         # 서버: [[t, pos], ...] 최근 1초 위치 (판정 검증용)
var net_pending: Array = []         # 서버: 아직 낙석 판정하지 않은 사람 플레이어 상태
var net_lag := 0.15                 # 클라이언트: 이 캐릭터 상태가 도착하기까지 걸리는 시간(추정)
var net_rejects := 0                # 서버: 속도 검사에 걸려 무시한 연속 횟수

# 상태
var dead := false
var control_vel := Vector3.ZERO
var knock := Vector3.ZERO
var air_carry := Vector3.ZERO           ## 발사대 등으로 날아갈 때 땅에 닿을 때까지 유지되는 수평 속도
var _air_carry_t := 0.0
var stun_timer := 0.0
var drum_mode := false                 ## 뒷북의 달인: 북 치는 자세 (drum_l/drum_r = 1 이면 방금 친 손)
var lift_mode := 0                     ## 헬창 3대 측정하기: 1 스쿼트 · 2 벤치프레스(누움) · 3 데드리프트 (0 = 아님)
var lift_p := 0.0                      ## 들어 올린 정도 0(바닥·가슴) ~ 1(다 듦)
var lift_tilt := 0.0                   ## 바 기울기 -1~1 (+ = 오른쪽이 높음) — 몸이 따라 기울고 버팀
var lift_strain := 0.0                 ## 힘쓰는 정도 0~1 (부르르 떨림)
var worry_pose := 0.0                  ## 걱정: 두 손으로 머리를 감쌈 (헬창 3대 측정하기 보조)
var cheer_pose := 0.0                 ## 시상식: 0 이 아니면 두 팔 번쩍 들고 흔듦 (1 = 크게, 0.5 = 박수치듯 작게)
var aim_enabled := false               ## 조준 모드를 쓰는 게임 (깜깜 저택): 오른쪽 클릭을 누르고 있는 동안(터치: 조준 버튼 토글) 조준
var aim_fov := 54.0                    ## 조준할 때 시야각 (저격총은 더 좁게 — 게임이 바꿈)
var aiming := false                    ## 조준 중: 몸이 카메라 정면을 보고 옆걸음, 화면 가운데 조준점 (원격 캐릭터는 팔 든 자세만)
var flinch_t := 0.0                    ## 맞아서 움찔 (워터그라운드: 맞을 때마다 잠깐 뒤로 젖혀짐)
var flinch_amt := 1.0
var gun_pose := false                  ## 두 손으로 물총을 앞으로 든 자세 (워터그라운드)
var downed := false                    ## 기절: 엎드려 기어다님 (깜깜 저택)
var ghost := false                     ## 유령 잠옷 (깜깜 저택 저녁): 모두 똑같은 흰 천, 목소리도 같게 — set_ghost()
var _ghost_node: Node3D
var _ghost_head: Node3D
var feeding := false
var light_on := false                  ## 손전등 켬 (깜깜 저택, F_LIGHT 로 남에게도)                   ## 사탕 먹이는 중: 두 손을 앞으로 (회복·좀비 사탕 같은 자세)
var _aim_k := 0.0
var _aim_h := 0.0                      ## 조준 카메라 옆으로 비킴 (흔들림과 더해서 _process 가 넣음)
var _aim_v := 0.0
var cam_rig: Node3D                    ## 카메라 받침 (스프링 팔과 같은 자리)
var _cam_d := 4.0                      ## 카메라가 실제로 있는 거리 (스프링 팔 길이를 부드럽게 따라감)
const SHOULDER_X := 0.55
var _cam_hid := false
var _cam_shape: SphereShape3D
var cam_room_clamp := false            ## 실내 게임(깜깜 저택): 천장·바닥까지 남은 높이만큼만 위아래로 돌게 (카메라가 천장·바닥에 부딪혀 확 당겨지지 않게)
var _pitch_lo := deg_to_rad(-70.0)
var _pitch_hi := deg_to_rad(50.0)
var _cam_r := 1.0
var golf_mode := false                 ## 또르르 골프: 채를 쥔 자세. golf_swing -1(뒤로 든) ~ 0 ~ 1(휘두른 뒤)
var golf_swing := 0.0
const WAIST := 0.45                    # 허리 관절 높이
var drum_l := 0.0
var drum_r := 0.0
var drum_hold_l := false                ## 북을 누르고 있는 중 (피버) → 팔을 내린 채로
var drum_hold_r := false
var stun_guard := 0.0                # 경직 면역 남은 시간 (STUN_GUARD)
var _dash_hit_relief := 0.0          # 차징 돌진이 맞으면 줄여 줄 정지 시간 (헛치면 그대로 오래 정지)
var invuln_timer := 0.0
var cooldown_timer := 0.0
var cooldown_total := 1.0
var charging := false
var charge_time := 0.0
var dash_timer := 0.0
var dash_speed := 0.0
var lock_timer := 0.0               # >0 이면 이동 불가(제자리). 돌진 시간 + 돌진 후 정지 시간
var push_window := 0.0
var push_power := 0.0
var push_tap := true
var net_prev_flags := 0               ## 온라인: 지난번 받은 상태 표시 (새로 켜진 것만 소리 내려고)
var _voice_last := {}
var _cheered := false
var net_charge_voiced := false        ## 온라인: 다른 캐릭터 차징 목소리를 이번 차징에 냈나                ## 경기가 끝났을 때 환호했나                ## 목소리 종류 -> 마지막으로 낸 시각
var push_anim := 0.0
var bump_cooldown := 0.0
var shake := 0.0
var flat_timer := 0.0                # 프레스에 깔려 납작 (보이기만, 0 이 되면 퐁 튀어 오름)

# 아이템
var helmets := 0
var shield_timer := 0.0             # 무적 아이템 (헬멧이 막은 직후의 짧은 무적 invuln_timer 와 별개 — 보호막 연출용)
var charge_stacks := 0              # 차징 가속 아이템 개수 (경기 끝까지 유지, 중첩)
var cooldown_stacks := 0            # 쿨타임 감소 아이템 개수 (〃)
var glove_stacks := 0               # 글러브 아이템 개수 (〃)
var race_dive_enabled := false
var race_speed := 1.0
var _dive_ready := false
var _dive_left := 0.0
var _dive_dir := Vector3.ZERO
var _jump_arc := false
var _air_time := 0.0                # 공중에 있던 시간 (착지음 크기)
var _full_sfx := false              # 이번 차징에서 '풀차징' 소리를 냈는지              # 스스로 점프해서 떠 있는 중 (중력 배수 적용)

# 밀치기 상호작용
var kills := 0
var last_attacker: Fighter = null
var last_attacker_time := -100.0
var wall_slam_armed := false
var chain_armed := false
var chain_hits: Array[Fighter] = []

var _charge_was_pressed := false
var _push_hits: Array[Fighter] = []
var _coyote := 0.0
var _jump_buffer := 0.0
var _t := 0.0
var _anim_time := 0.0
var _anim_amp := 0.0
var _eyes: Node3D
var _mouth: Node3D
var _ankles: Array[Node3D] = []
var _bounce := 1.0
var _blink_offset := 0.0
var _air_blend := 0.0
# 움직임 연출 (보이기만, 조작엔 영향 없음): 착지 찌그러짐·점프 늘어남·방향 틀 때 기울기·먼지
var _was_grounded := true
var _fall_v := 0.0                  # 공중에 있는 동안 가장 빠른 낙하 속도 (착지 세기)
var _squash := 0.0                  # 1 = 막 세게 착지
var _stretch := 0.0                 # 1 = 막 점프
var _bank := 0.0
var _prev_yaw := 0.0
var _step_sign := 1.0
var _dust: CPUParticles3D           # 착지·점프 먼지 (한 번에 터짐)
var _dust_step: CPUParticles3D      # 달릴 때 발밑 작은 먼지
static var _dust_mat: Material
static var fx_level := 3            ## 그래픽 품질 (world 가 정함): 3 먼지 모두, 2 착지·점프 먼지만, 1 먼지 없음
var _hit_fx: CPUParticles3D         # 맞았을 때 노란 별 튀김
var _dizzy: Node3D                  # 경직 중 머리 위를 도는 별
static var _star_mat: Material

# 노드
var visual: Node3D
var torso: Node3D                      # 허리 관절 (윗몸·머리·팔이 붙음) — 비틀기·숙이기
var head: Node3D
var tall_hair: Array[Node3D] = []      # 헬멧을 쓰면 숨기는 머리·모자 부분
var left_arm: Node3D
var right_arm: Node3D
var left_fore: Node3D                  # 팔꿈치 관절 (아래팔·손)
var right_fore: Node3D
var left_leg: Node3D
var right_leg: Node3D
var skin_mat: ShaderMaterial
var arrow: Node3D
var arrow_shaft: MeshInstance3D
var arrow_head: MeshInstance3D
var arrow_mat: StandardMaterial3D
var name_tag: Label3D
var helmet_mi: Node3D
var helmet_mat: ShaderMaterial
var helmet_trim_mat: ShaderMaterial
var helmet_extra: Node3D
var gloves: Array[Node3D] = []
var shield_mi: Node3D
var shield_mat: ShaderMaterial
var shield_rings: Array[MeshInstance3D] = []
var pitch_pivot: Node3D
var spectating: Fighter = null       # 죽은 뒤 관전 중인 캐릭터 (사람만)
var spring_arm: SpringArm3D
var camera: Camera3D
var cam_min_len := 1.5               ## 마우스 휠 확대 한계 (게임이 바꿀 수 있음)
var cam_max_len := 9.0               ## 〃 축소 한계
var cam_default_len := 4.0           ## 처음 카메라 거리 (게임이 바꿀 수 있음). 시점 버튼: 기본 → 넓게 → 전체 (최대) → 기본
const VIEW_NAMES := ["기본 시점", "넓은 시점", "전체 시점"]
var _view_tw: Tween
var _view_i := 0
var cam_follow: Node3D = null        ## 있으면 카메라 받침대가 이 노드를 따라감 (예: 크레이지 봄버 유령)
var can_jump := true                 ## false 면 점프 키가 게임의 on_action(self) 로 간다 (예: 폭탄 놓기)
var body_scale := 1.0               ## 몸 크기 배수 (add_child 전에 정함. 예: 크레이지 봄버 1.3)
var throw_mode := false              ## true 면 밀치기 키 = 탭: game.on_throw(self, -1) / 차징: game.on_throw(self, 0~1)


func _ready() -> void:
    add_to_group(&"fighters")
    collision_layer = 2               # 캐릭터
    collision_mask = 1 | 2 | 4        # 지형/오브젝트, 캐릭터, 아레나 벽
    floor_snap_length = 0.3
    _build_collision()
    _build_mannequin()
    _merge_parts()
    _build_item_visuals()
    _build_arrow()
    _build_name_tag()
    _build_team_ring()
    if body_scale != 1.0:
        visual.scale = Vector3.ONE * body_scale
        if name_tag:
            name_tag.position.y *= body_scale
    if is_human:
        _build_camera()
        if not touch_device():
            Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ================================================================ 조회
func facing() -> Vector3:
    var f := -global_transform.basis.z
    f.y = 0.0
    return f.normalized()


## 던질 방향 = 밀치기와 같이 몸이 보는 방향 (차징 중에도 이동 키로 몸을 돌려 방향을 정함)
func aim_dir() -> Vector3:
    return facing()


func get_charge_ratio() -> float:
    if not charging:
        return 0.0
    return clampf((charge_time - tap_threshold) / (charge_full_time() - tap_threshold), 0.0, 1.0)


## 풀차징까지 걸리는 시간 (차징 가속 아이템이 많을수록 짧아짐)
func charge_full_time() -> float:
    return tap_threshold + (charge_max_time - tap_threshold) / (1.0 + CHARGE_RATE_PER_STACK * charge_stacks)


## 쿨타임 배수 (쿨타임 감소 아이템이 많을수록 작아짐)
func cooldown_mult() -> float:
    return 1.0 / (1.0 + COOLDOWN_PER_STACK * cooldown_stacks)


func dash_distance_for(c: float) -> float:
    return lerpf(dash_distance_min, dash_distance_max, c)


func is_invulnerable() -> bool:
    return invuln_timer > 0.0 or shield_timer > 0.0 or net_invuln


func is_stunned() -> bool:
    return stun_timer > 0.0


func can_act() -> bool:
    if dead:
        return false
    if game == null or game.is_playing():
        return true
    # 카운트다운에도 움직이게 하는 게임 (워터그라운드: 무기를 고르면 바로 이동, 쏘기는 시작 뒤)
    return game.has_method(&"countdown_move") and bool(game.countdown_move(self))


# ================================================================ 구성
func _build_collision() -> void:
    var col := CollisionShape3D.new()
    var shape := CapsuleShape3D.new()
    shape.radius = RADIUS * body_scale
    shape.height = HEIGHT * body_scale
    col.shape = shape
    col.position.y = HEIGHT * body_scale * 0.5
    add_child(col)


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
    _lower_poly(mesh)
    var mi := MeshInstance3D.new()
    mi.mesh = mesh
    # 눈·단추·볼터치 같은 작은 부품은 그림자를 안 만든다 (그림자 패스 그리기 호출 절약)
    var small := mesh.get_aabb().get_longest_axis_size() < 0.22
    if small:
        mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    # 눈·입·단추 같은 작은 부품엔 외곽선을 안 붙임 (선이 부품을 덮어 뭉개 보여서)
    if small and mat is ShaderMaterial and (mat as ShaderMaterial).next_pass:
        mat = _flat_copy(mat)
    mi.material_override = mat
    mi.position = pos
    parent.add_child(mi)
    return mi


## 관절(피벗)마다 같은 재질 부품들을 메시 하나로 합친다 — 겉모습은 같고 그리기 호출만 줄어듦
## (한 명당 부품 약 40개 → 15개 안팎. 외곽선·그림자도 합친 메시 단위로 한 번씩만 그림)
func _merge_parts() -> void:
    for pivot: Node3D in [visual, torso, head, left_arm, right_arm, left_fore, right_fore, left_leg, right_leg, _eyes, _mouth]:
        if pivot == null:
            continue
        var groups := {}
        for c in pivot.get_children():
            var mi := c as MeshInstance3D
            if mi == null or mi.mesh == null or mi.get_child_count() > 0 or mi.material_override == null:
                continue
            if tall_hair.has(mi as Node3D):
                continue                # 헬멧을 쓰면 따로 숨기는 부분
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
            out.mesh = st.commit()
            out.material_override = list[0].material_override
            out.cast_shadow = list[0].cast_shadow
            pivot.add_child(out)
            for mi: MeshInstance3D in list:
                pivot.remove_child(mi)
                mi.free()


static func _flat_copy(m: Material) -> Material:
    if not m.has_meta(&"flat_copy"):
        var c: Material = m.duplicate()
        c.next_pass = null
        m.set_meta(&"flat_copy", c)
    return m.get_meta(&"flat_copy")


## 기본 도형은 분할 수가 아주 많다(구 하나 ≈ 4천 삼각형) — 작은 몸 부품엔 과해서 크기에 맞게 줄인다
## (캐릭터 1명 약 10만 → 1만 삼각형대. 웹·모바일 프레임에 큰 영향)
static func _lower_poly(mesh: Mesh) -> void:
    if mesh is SphereMesh:
        var seg := clampi(int(mesh.radius * 90.0), 12, 28)
        if fx_level <= 2:
            seg = mini(seg, 18 if fx_level == 1 else 24)
        mesh.radial_segments = mini(mesh.radial_segments, seg)
        mesh.rings = mini(mesh.rings, seg / 2)
    elif mesh is CapsuleMesh:
        mesh.radial_segments = mini(mesh.radial_segments, clampi(int(mesh.radius * 90.0), 10, 20))
        mesh.rings = mini(mesh.rings, 4)
    elif mesh is CylinderMesh:
        mesh.radial_segments = mini(mesh.radial_segments, clampi(int(maxf(mesh.top_radius, mesh.bottom_radius) * 90.0), 10, 24))
        mesh.rings = mini(mesh.rings, 1)
    elif mesh is TorusMesh:
        mesh.rings = mini(mesh.rings, 24)
        mesh.ring_segments = mini(mesh.ring_segments, 8)


func _capsule(radius: float, height: float) -> CapsuleMesh:
    var m := CapsuleMesh.new()
    m.radius = radius
    m.height = height
    return m


func _sphere(radius: float) -> SphereMesh:
    var m := SphereMesh.new()
    m.radius = radius
    m.height = radius * 2.0
    return m


func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
    var p := Node3D.new()
    p.position = pos
    parent.add_child(p)
    return p


## 외형 번호(슬롯)별 머리 모양·머리색·피부색 — 같은 번호면 어디서나(게임·초상화) 같은 아이
const HAIR_STYLES := ["short", "pigtails", "spiky", "bob", "bun", "cap", "beanie", "headband",
        "bald", "bald_pink", "perm", "robot"]
const HAIR_COLORS: Array[Color] = [
    Color(0.30, 0.19, 0.12), Color(0.12, 0.10, 0.10), Color(0.62, 0.36, 0.16), Color(0.85, 0.48, 0.18),
    Color(0.20, 0.13, 0.09), Color(0.93, 0.76, 0.38), Color(0.42, 0.25, 0.14), Color(0.14, 0.12, 0.16),
    Color(0.16, 0.11, 0.08), Color(0.98, 0.45, 0.72), Color(0.86, 0.86, 0.9), Color(0.7, 0.73, 0.8),
]
const SKIN_TONES: Array[Color] = [
    Color(0.98, 0.80, 0.66), Color(0.93, 0.72, 0.56), Color(0.80, 0.57, 0.40), Color(0.99, 0.83, 0.70),
    Color(0.66, 0.45, 0.31), Color(0.96, 0.77, 0.62), Color(0.86, 0.64, 0.48), Color(0.98, 0.79, 0.65),
    Color(0.84, 0.6, 0.44), Color(0.99, 0.82, 0.72), Color(0.97, 0.8, 0.7), Color(0.74, 0.78, 0.86),
]


func _build_mannequin() -> void:
    # 어린아이 체형 (큰 머리, 짧은 팔다리): 크림색 티셔츠 + 캐릭터 색 멜빵바지 + 흰 운동화
    var lk: int = (look if look >= 0 else slot) % HAIR_STYLES.size()
    skin_mat = Toon.make(body_color, {"rim_strength": 0.45, "shade_softness": 0.05})       # 멜빵바지 (캐릭터 색)
    var light := body_color.get_luminance() > 0.8
    var shirt_color := Color(0.62, 0.78, 0.92) if light else Color(0.98, 0.96, 0.9)
    if HAIR_STYLES[lk] == "bald_pink":
        shirt_color = Color(1.0, 0.55, 0.82)                # 핑크 대머리: 핑크 티셔츠
    if team >= 0:
        shirt_color = body_color.lerp(Color.WHITE, 0.3)     # 팀전: 티셔츠도 팀 색 (위아래 모두 팀 색)
    var shirt := Toon.make(shirt_color, {"rim_strength": 0.4, "shade_softness": 0.05})
    var skin := Toon.make(SKIN_TONES[lk], {"rim_strength": 0.3, "shade_softness": 0.08})
    var hair := Toon.make(HAIR_COLORS[lk], {"rim_strength": 0.5, "shade_softness": 0.06})
    var shoe := Toon.make(Color(0.91, 0.90, 0.87), {"rim_strength": 0.12, "shade_softness": 0.05})
    # 낮음에서도 몸통과 신발은 밝은 바닥에 묻히지 않도록 선을 남긴다.
    if not Toon.outline_enabled:
        skin_mat.next_pass = Toon.outline(body_color, 1.6)
        shoe.next_pass = Toon.outline(Color(0.60, 0.58, 0.56), 1.6)
    var sole := Toon.make(Color(0.114, 0.208, 0.341), {"rim_strength": 0.1, "shade_softness": 0.05})
    var button := Toon.make(Color(0.98, 0.97, 0.94), {"rim_strength": 0.5, "shade_softness": 0.05})
    var ink := Toon.make(Color(0.11, 0.13, 0.22), {"rim_strength": 0.0, "shade_softness": 0.3})
    var shine := Toon.make(Color(1, 1, 1), {"rim_strength": 0.0, "shade_softness": 0.5, "shadow_strength": 1.0})
    var blush := Toon.make(SKIN_TONES[lk].lerp(Color(1.0, 0.45, 0.45), 0.45), {"rim_strength": 0.0, "shade_softness": 0.3})

    visual = Node3D.new()
    visual.name = "Kid"
    add_child(visual)

    # 몸통: 티셔츠 위 + 멜빵바지 아래. 허리(높이 WAIST) 위는 torso 에 붙어 비틀고 숙일 수 있음
    var pants := _part(visual, _capsule(0.275, 0.42), Vector3(0, 0.52, 0), skin_mat)
    pants.scale = Vector3(1.0, 1.0, 0.98)
    torso = _pivot(visual, Vector3(0, WAIST, 0))
    _part(torso, _capsule(0.26, 0.6), Vector3(0, 0.68 - WAIST, 0), shirt)
    var belly := _part(torso, _capsule(0.27, 0.34), Vector3(0, 0.56 - WAIST, 0), skin_mat)
    belly.scale = Vector3(1.0, 1.0, 0.98)
    var bib := BoxMesh.new()
    bib.size = Vector3(0.3, 0.2, 0.06)
    _part(torso, bib, Vector3(0, 0.72 - WAIST, -0.235), skin_mat)
    var strap := BoxMesh.new()
    strap.size = Vector3(0.06, 0.34, 0.5)
    for side: float in [-1.0, 1.0]:
        var st := _part(torso, strap, Vector3(side * 0.12, 0.84 - WAIST, 0.0), skin_mat)
        st.scale = Vector3(1.0, 1.0, 1.08)
        _part(torso, _sphere(0.032), Vector3(side * 0.11, 0.8 - WAIST, -0.27), button)

    # 앞주머니의 둥근 V자 스티치와 등쪽 멜빵 단추는 앞 단추와 한 메시로 합친다.
    for side: float in [-1.0, 1.0]:
        var seam := _part(torso, _capsule(0.009, 0.092), Vector3(side * 0.04, 0.675 - WAIST, -0.268), button)
        seam.rotation.z = PI * 0.5 + side * 0.32
        _part(torso, _sphere(0.026), Vector3(side * 0.12, 0.75 - WAIST, 0.27), button)

    # 머리 (얼굴은 -Z 쪽)
    head = _pivot(torso, Vector3(0, 1.2 - WAIST, 0))
    # 양쪽 눈과 입을 각각 묶어 표정이 바뀌어도 부품별로 그리지 않는다.
    _eyes = _pivot(head, Vector3.ZERO)
    _mouth = _pivot(head, Vector3(0, -0.152, -0.348))
    _blink_offset = fposmod(lk * 0.73 + slot * 0.41, 3.7)
    match HAIR_STYLES[lk]:
        "pigtails", "spiky", "cap": _bounce = 1.22
        "beanie", "bald", "robot": _bounce = 0.78
    var skull := _part(head, _sphere(0.38), Vector3.ZERO, skin)
    skull.scale = Vector3(1.04, 0.96, 1.0)
    for side: float in [-1.0, 1.0]:
        var e := _part(_eyes, _sphere(0.055), Vector3(side * 0.13, 0.0, -0.345), ink)
        e.scale = Vector3(0.9, 1.35, 0.55)
        var sh := _part(_eyes, _sphere(0.018), Vector3(side * 0.13 + 0.018, 0.035, -0.38), shine)
        sh.scale = Vector3(1, 1, 0.5)
        var brow := _part(head, _capsule(0.012, 0.09), Vector3(side * 0.13, 0.11, -0.35), hair)
        brow.rotation = Vector3(0, 0, PI * 0.5 + side * 0.12)
        var c := _part(head, _sphere(0.05), Vector3(side * 0.23, -0.1, -0.29), blush)
        c.scale = Vector3(1.3, 0.6, 0.4)
        var ear := _part(head, _sphere(0.075), Vector3(side * 0.38, -0.02, 0.0), skin)
        ear.scale = Vector3(0.6, 1.0, 0.8)
    var nose := _part(head, _sphere(0.035), Vector3(0, -0.06, -0.375), skin)
    nose.scale = Vector3(1.2, 0.9, 0.8)
    # 웃는 입: 짧은 막대 두 개를 살짝 V 로
    for side: float in [-1.0, 1.0]:
        var mo := _part(_mouth, _capsule(0.013, 0.065), Vector3(side * 0.024, 0, 0), ink)
        mo.rotation = Vector3(0.25, 0, PI * 0.5 + side * 0.38)
    _build_hair(HAIR_STYLES[lk], hair)
    if HAIR_STYLES[lk] == "beanie":
        _build_beard(hair)

    # 팔: 반팔(캐릭터 색) + 맨팔 + 손. 팔꿈치(fore)에서 한 번 더 굽힘
    left_arm = _pivot(torso, Vector3(-0.31, 0.88 - WAIST, 0))
    right_arm = _pivot(torso, Vector3(0.31, 0.88 - WAIST, 0))
    for arm in [left_arm, right_arm]:
        _part(arm, _capsule(0.095, 0.2), Vector3(0, -0.07, 0), shirt)
        _part(arm, _capsule(0.072, 0.16), Vector3(0, -0.13, 0), skin)
        var fore := _pivot(arm, Vector3(0, -0.16, 0))
        _part(fore, _capsule(0.07, 0.17), Vector3(0, -0.06, 0), skin)
        _part(fore, _sphere(0.085), Vector3(0, -0.16, 0), skin)
        if arm == left_arm:
            left_fore = fore
        else:
            right_fore = fore

    # 다리: 청바지 + 흰 운동화(빨간 밑창)
    left_leg = _pivot(visual, Vector3(-0.13, 0.36, 0))
    right_leg = _pivot(visual, Vector3(0.13, 0.36, 0))
    for leg in [left_leg, right_leg]:
        _part(leg, _capsule(0.1, 0.32), Vector3(0, -0.14, 0), skin_mat)
        var ankle := _pivot(leg, Vector3(0, -0.22, 0))
        _ankles.append(ankle)
        var foot := _part(ankle, _sphere(0.11), Vector3(0, -0.07, -0.04), shoe)
        foot.scale = Vector3(1.0, 0.68, 1.4)
        var so := _part(ankle, _sphere(0.112), Vector3(0, -0.11, -0.04), sole)
        so.scale = Vector3(1.02, 0.25, 1.42)


## 털보 아저씨 (털모자 캐릭터): 덥수룩한 턱수염 + 콧수염 + 굵은 눈썹
func _build_beard(hair: Material) -> void:
    var beard := _part(head, _sphere(0.3), Vector3(0, -0.2, -0.2), hair)
    beard.scale = Vector3(1.12, 0.78, 0.72)
    for side: float in [-1.0, 1.0]:
        var cheek := _part(head, _sphere(0.16), Vector3(side * 0.24, -0.12, -0.2), hair)
        cheek.scale = Vector3(0.8, 1.1, 0.9)
        var mus := _part(head, _capsule(0.035, 0.16), Vector3(side * 0.06, -0.11, -0.385), hair)
        mus.rotation = Vector3(0, 0, PI * 0.5 + side * 0.35)
        var brow := _part(head, _capsule(0.03, 0.13), Vector3(side * 0.13, 0.12, -0.355), hair)
        brow.rotation = Vector3(0, 0, PI * 0.5 - side * 0.2)


## 머리 모양. 헬멧을 쓰면 위로 솟은 부분(tall_hair)은 숨긴다
func _build_hair(style: String, hair: Material) -> void:
    if style in ["bald", "bald_pink", "robot"]:
        _build_special_head(style, hair)
        return
    # 공통: 뒤통수·정수리를 덮는 머리 + 앞머리
    var cap := _part(head, _sphere(0.405), Vector3(0, 0.05, 0.035), hair)
    cap.scale = Vector3(1.04, 0.95, 1.0)
    if style != "cap" and style != "beanie" and style != "perm":
        var fringe := _part(head, _capsule(0.09, 0.62), Vector3(0, 0.22, -0.27), hair)
        fringe.rotation = Vector3(0.5, 0, PI * 0.5)
        fringe.scale = Vector3(1.0, 1.0, 0.75)
    var cloth := Toon.make(body_color.lerp(Color.WHITE, 0.15), {"rim_strength": 0.5, "shade_softness": 0.05})
    match style:
        "pigtails":
            for side: float in [-1.0, 1.0]:
                var t := _part(head, _sphere(0.13), Vector3(side * 0.42, 0.06, 0.12), hair)
                t.scale = Vector3(0.9, 1.2, 0.9)
                _part(head, _sphere(0.05), Vector3(side * 0.37, 0.12, 0.1), cloth)
        "spiky":
            var cone := CylinderMesh.new()
            cone.top_radius = 0.0
            cone.bottom_radius = 0.09
            cone.height = 0.2
            for i in 5:
                var a := -0.9 + i * 0.45
                var sp := _part(head, cone, Vector3(sin(a) * 0.2, 0.38, cos(a) * 0.1 + 0.05), hair)
                sp.rotation = Vector3(cos(a) * 0.35, 0, -sin(a) * 0.6)
                tall_hair.append(sp)
        "bob":
            for side: float in [-1.0, 1.0]:
                var sd := _part(head, _capsule(0.12, 0.5), Vector3(side * 0.31, -0.05, 0.06), hair)
                sd.scale = Vector3(0.9, 1.0, 1.3)
        "bun":
            var bun := _part(head, _sphere(0.15), Vector3(0, 0.43, 0.08), hair)
            tall_hair.append(bun)
            var tie := TorusMesh.new()
            tie.inner_radius = 0.07
            tie.outer_radius = 0.11
            var ti := _part(head, tie, Vector3(0, 0.33, 0.07), cloth)
            tall_hair.append(ti)
        "cap":
            var dome := SphereMesh.new()
            dome.radius = 0.45
            dome.height = 0.44
            dome.is_hemisphere = true
            var c := _part(head, dome, Vector3(0, 0.1, 0.03), cloth)
            tall_hair.append(c)
            var brim := CylinderMesh.new()
            brim.top_radius = 0.24
            brim.bottom_radius = 0.24
            brim.height = 0.035
            var b := _part(head, brim, Vector3(0, 0.13, -0.4), Toon.make(body_color.darkened(0.25), {"rim_strength": 0.4}))
            b.scale = Vector3(1.2, 1.0, 1.0)
            b.rotation.x = -0.15
            tall_hair.append(b)
        "beanie":
            var dome := SphereMesh.new()
            dome.radius = 0.455
            dome.height = 0.52
            dome.is_hemisphere = true
            var c := _part(head, dome, Vector3(0, 0.1, 0.03), cloth)
            tall_hair.append(c)
            var fold := CylinderMesh.new()
            fold.top_radius = 0.46
            fold.bottom_radius = 0.465
            fold.height = 0.1
            var f := _part(head, fold, Vector3(0, 0.12, 0.02), Toon.make(Color(0.97, 0.95, 0.9), {"rim_strength": 0.4}))
            tall_hair.append(f)
        "perm":
            # 뽀글머리 할머니: 머리 위·옆에 작은 공을 잔뜩 + 동그란 안경
            for i in 16:
                var a := float(i) / 16.0 * TAU
                var ring_y := 0.18 + 0.12 * (i % 2)
                var pp := Vector3(sin(a) * 0.36, ring_y, cos(a) * 0.3 + 0.05)
                if pp.z < -0.22 and absf(pp.x) < 0.2:
                    pp.y += 0.1                  # 이마 앞은 조금 위로 (눈을 가리지 않게)
                _part(head, _sphere(0.12), pp, hair)
            for i in 5:
                var a := float(i) / 5.0 * TAU
                var top := _part(head, _sphere(0.13), Vector3(sin(a) * 0.16, 0.38, cos(a) * 0.14 + 0.04), hair)
                tall_hair.append(top)
            var frame := Toon.make(Color(0.45, 0.3, 0.55), {"rim_strength": 0.3})
            for side: float in [-1.0, 1.0]:
                var lens := TorusMesh.new()
                lens.inner_radius = 0.065
                lens.outer_radius = 0.085
                var g := _part(head, lens, Vector3(side * 0.13, 0.0, -0.37), frame)
                g.rotation.x = PI * 0.5
            var bridge := _part(head, _capsule(0.012, 0.08), Vector3(0, 0.01, -0.385), frame)
            bridge.rotation.z = PI * 0.5
        "headband":
            var band := TorusMesh.new()
            band.inner_radius = 0.365
            band.outer_radius = 0.425
            var hb := _part(head, band, Vector3(0, 0.19, 0.02), cloth)
            hb.rotation.x = 0.35
        _:
            pass


## 머리카락 없는 머리: 대머리(콧수염 장사) / 핑크 대머리(핑크 하트 안경) / 로봇 헬멧
func _build_special_head(style: String, hair: Material) -> void:
    var shine := Toon.make(Color(1, 1, 1), {"rim_strength": 0.0, "shade_softness": 0.5, "shadow_strength": 1.0})
    if style == "robot":
        var metal := Toon.make(Color(0.72, 0.75, 0.82), {"rim_strength": 0.9, "shade_softness": 0.04})
        var dark := Toon.make(Color(0.1, 0.12, 0.2), {"rim_strength": 0.6})
        var shell := _part(head, _sphere(0.43), Vector3(0, 0.03, 0.02), metal)
        shell.scale = Vector3(1.05, 1.0, 1.0)
        tall_hair.append(shell)
        var visor := BoxMesh.new()
        visor.size = Vector3(0.56, 0.17, 0.12)
        _part(head, visor, Vector3(0, 0.02, -0.36), dark)          # 얼굴 앞 검은 화면
        var eye_mat := Toon.make(Color(0.3, 1.0, 0.85), {"rim_strength": 0.0, "shade_softness": 0.5, "shadow_strength": 1.0})
        for side: float in [-1.0, 1.0]:
            var e := _part(_eyes, _sphere(0.04), Vector3(side * 0.12, 0.02, -0.42), eye_mat)
            e.scale = Vector3(1.4, 0.7, 0.4)
            var bolt := _part(head, _capsule(0.05, 0.12), Vector3(side * 0.44, 0.0, 0.0), metal)
            bolt.rotation.z = PI * 0.5
        var ant := _part(head, _capsule(0.015, 0.22), Vector3(0, 0.52, 0.02), metal)
        tall_hair.append(ant)
        var tip := _part(head, _sphere(0.05), Vector3(0, 0.64, 0.02), Toon.make(Color(1.0, 0.25, 0.2), {"rim_strength": 0.3}))
        tall_hair.append(tip)
        return
    # 반짝이는 정수리 + 귀 위에 남은 머리 조금
    var gloss := _part(head, _sphere(0.08), Vector3(-0.1, 0.33, -0.12), shine)
    gloss.scale = Vector3(1.4, 0.35, 0.9)
    for side: float in [-1.0, 1.0]:
        var tuft := _part(head, _sphere(0.1), Vector3(side * 0.36, 0.06, 0.12), hair)
        tuft.scale = Vector3(0.6, 0.9, 1.2)
    if style == "bald":
        # 장사: 굵은 콧수염 + 굵은 눈썹
        for side: float in [-1.0, 1.0]:
            var mus := _part(head, _capsule(0.045, 0.2), Vector3(side * 0.08, -0.1, -0.375), hair)
            mus.rotation = Vector3(0, 0, PI * 0.5 + side * 0.4)
            var brow := _part(head, _capsule(0.032, 0.14), Vector3(side * 0.13, 0.12, -0.355), hair)
            brow.rotation = Vector3(0, 0, PI * 0.5 - side * 0.25)
    else:
        # 핑크 대머리: 핑크 하트 안경
        var pink := Toon.make(Color(1.0, 0.35, 0.7), {"rim_strength": 0.5})
        for side: float in [-1.0, 1.0]:
            for k: float in [-1.0, 1.0]:
                var lobe := _part(head, _sphere(0.05), Vector3(side * 0.13 + k * 0.035, 0.02, -0.38), pink)
                lobe.scale = Vector3(1.0, 1.0, 0.4)
            var point := _part(head, _sphere(0.045), Vector3(side * 0.13, -0.035, -0.38), pink)
            point.scale = Vector3(0.9, 0.9, 0.4)
        var bridge := _part(head, _capsule(0.012, 0.07), Vector3(0, 0.03, -0.39), pink)
        bridge.rotation.z = PI * 0.5


func _build_item_visuals() -> void:
    # 헬멧: 눈에 띄는 안전모 (돔 + 둥근 챙 + 가운데 볏). 1개 = 노랑, 2개 = 빨강 + 크게
    helmet_mat = Toon.make(Color(1.0, 0.82, 0.05), {"rim_strength": 1.2, "shade_softness": 0.04})
    helmet_trim_mat = Toon.make(Color(1, 1, 1), {"rim_strength": 0.8, "shade_softness": 0.04})
    helmet_mi = Node3D.new()
    helmet_mi.position = Vector3(0, 0.1, 0)
    helmet_mi.visible = false
    head.add_child(helmet_mi)
    var dome := SphereMesh.new()
    dome.radius = 0.48
    dome.height = 0.46
    dome.is_hemisphere = true
    _part(helmet_mi, dome, Vector3.ZERO, helmet_mat)
    var brim := CylinderMesh.new()
    brim.top_radius = 0.6
    brim.bottom_radius = 0.62
    brim.height = 0.05
    _part(helmet_mi, brim, Vector3(0, 0.01, 0), helmet_mat)
    var crest := BoxMesh.new()
    crest.size = Vector3(0.1, 0.08, 0.78)
    _part(helmet_mi, crest, Vector3(0, 0.44, 0), helmet_trim_mat)
    # 2중 헬멧 표시: 흰 띠 + 위로 솟은 두 번째 돔
    helmet_extra = Node3D.new()
    helmet_extra.visible = false
    helmet_mi.add_child(helmet_extra)
    var band := CylinderMesh.new()
    band.top_radius = 0.47
    band.bottom_radius = 0.5
    band.height = 0.1
    _part(helmet_extra, band, Vector3(0, 0.12, 0), helmet_trim_mat)
    var dome2 := SphereMesh.new()
    dome2.radius = 0.3
    dome2.height = 0.26
    dome2.is_hemisphere = true
    _part(helmet_extra, dome2, Vector3(0, 0.36, 0), helmet_mat)

    # 글러브: 손을 덮는 빨간 권투 장갑 (개수가 많을수록 커진다)
    var glove_mat := Toon.make(Color(0.88, 0.16, 0.14), {"rim_strength": 0.5})
    var cuff_mat := Toon.make(Color(1.0, 0.97, 0.9), {"rim_strength": 0.3})
    for arm in [left_arm, right_arm]:
        var g := Node3D.new()
        g.position = Vector3(0, -0.34, 0)
        g.visible = false
        arm.add_child(g)
        var fist := _part(g, _sphere(0.13), Vector3(0, -0.02, -0.02), glove_mat)
        fist.scale = Vector3(1.0, 1.05, 1.15)
        _part(g, _sphere(0.06), Vector3(0.09, 0.01, -0.06), glove_mat)    # 엄지
        var cuff := _part(g, _capsule(0.1, 0.12), Vector3(0, 0.1, 0), cuff_mat)
        cuff.scale = Vector3(1.0, 0.6, 1.0)
        gloves.append(g)

    # 무적 보호막: 몸을 감싸는 빛나는 구(가장자리가 밝음) + 주위를 도는 고리 2개
    shield_mi = Node3D.new()
    shield_mi.position = Vector3(0, HEIGHT * 0.5, 0)
    shield_mi.visible = false
    add_child(shield_mi)
    shield_mat = ShaderMaterial.new()
    shield_mat.shader = SHIELD_SHADER
    var bubble := SphereMesh.new()
    bubble.radius = 0.95
    bubble.height = 1.9
    var bmi := MeshInstance3D.new()
    bmi.mesh = bubble
    bmi.material_override = shield_mat
    bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    shield_mi.add_child(bmi)
    var ring_mat := StandardMaterial3D.new()
    ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    ring_mat.albedo_color = Color(1.0, 0.92, 0.45)
    ring_mat.emission_enabled = true
    ring_mat.emission = Color(1.0, 0.85, 0.3)
    var ring := TorusMesh.new()
    ring.inner_radius = 0.97
    ring.outer_radius = 1.06
    for i in 2:
        var rmi := MeshInstance3D.new()
        rmi.mesh = ring
        rmi.material_override = ring_mat
        rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        rmi.rotation = Vector3(0.6 if i == 0 else -0.6, 0.0, 0.3 if i == 0 else -0.3)
        shield_mi.add_child(rmi)
        shield_rings.append(rmi)

func _update_item_fx() -> void:
    helmet_mi.visible = helmets > 0
    for h in tall_hair:
        h.visible = helmets <= 0
    if helmets >= 2:
        helmet_mat.set_shader_parameter("albedo", Color(0.9, 0.1, 0.08))
        helmet_mi.scale = Vector3.ONE * 1.1
        helmet_extra.visible = true
    else:
        helmet_mat.set_shader_parameter("albedo", Color(1.0, 0.82, 0.05))
        helmet_mi.scale = Vector3.ONE
        helmet_extra.visible = false
    for g in gloves:
        g.visible = glove_stacks > 0
        g.scale = Vector3.ONE * (1.0 + 0.06 * glove_stacks)


func _build_arrow() -> void:
    arrow_mat = StandardMaterial3D.new()
    arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    arrow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    arrow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    arrow_mat.no_depth_test = true
    arrow_mat.render_priority = 2

    arrow = Node3D.new()
    arrow.position.y = 0.08
    arrow.visible = false
    add_child(arrow)

    var shaft := PlaneMesh.new()
    shaft.size = Vector2(0.32, 1.0)
    arrow_shaft = MeshInstance3D.new()
    arrow_shaft.mesh = shaft
    arrow_shaft.material_override = arrow_mat
    arrow_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    arrow.add_child(arrow_shaft)

    arrow_head = MeshInstance3D.new()
    arrow_head.mesh = Procedural.make_arrow_head(0.9, 0.7)
    arrow_head.material_override = arrow_mat
    arrow_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    arrow.add_child(arrow_head)


func _build_name_tag() -> void:
    name_tag = Label3D.new()
    name_tag.text = display_name
    name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    name_tag.font_size = 40
    name_tag.outline_size = 12
    name_tag.font = NAME_FONT
    name_tag.outline_modulate = Color(0.114, 0.208, 0.341)
    name_tag.pixel_size = 0.006
    name_tag.position.y = 2.05
    name_tag.visible = not is_human
    if team >= 0:
        # 팀전: 이름표를 팀 색으로
        name_tag.modulate = TEAM_TAG_COLORS[team % TEAM_TAG_COLORS.size()]
    add_child(name_tag)


## 팀전: 발밑에 팀 색 고리 (위에서 내려다봐도 팀이 한눈에 보이게)
var team_ring: MeshInstance3D


func _build_team_ring() -> void:
    if team < 0:
        return
    var col := body_color          # 팀전에서는 게임이 body_color 를 팀 색으로 정한다
    var torus := TorusMesh.new()
    torus.inner_radius = 0.5
    torus.outer_radius = 0.66
    torus.rings = 32
    torus.ring_segments = 6
    var m := StandardMaterial3D.new()
    m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    m.albedo_color = Color(col.r, col.g, col.b, 0.85)
    m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    m.no_depth_test = false
    team_ring = MeshInstance3D.new()
    team_ring.name = "TeamRing"
    team_ring.mesh = torus
    team_ring.material_override = m
    team_ring.scale = Vector3(1.0, 0.15, 1.0)        # 납작하게
    team_ring.position.y = 0.04
    team_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(team_ring)


func _build_camera() -> void:
    pitch_pivot = _pivot(self, Vector3(0, 1.3, 0))
    pitch_pivot.name = "PitchPivot"
    pitch_pivot.rotation.x = deg_to_rad(-12.0)

    spring_arm = SpringArm3D.new()
    spring_arm.position = Vector3.ZERO     # 몸 가운데에서 뒤로 쏨 (어깨에서 쏘면 벽에 붙었을 때 시작점이 벽 속)
    spring_arm.spring_length = 4.0
    spring_arm.margin = 0.15
    spring_arm.collision_mask = 1          # 지형/오브젝트만 (벽·캐릭터는 통과)
    var probe := SphereShape3D.new()
    probe.radius = 0.2
    spring_arm.shape = probe
    spring_arm.add_excluded_object(get_rid())
    pitch_pivot.add_child(spring_arm)

    # 카메라는 스프링 팔에 바로 달지 않고 같은 자리의 받침(cam_rig)에 단다:
    # 스프링 팔이 벽에 닿아 길이가 확 바뀌어도 카메라는 빠르게(당길 때)·천천히(물러날 때) 따라가서 휙휙 튀지 않게
    cam_rig = Node3D.new()
    cam_rig.name = "CamRig"
    cam_rig.position = spring_arm.position
    pitch_pivot.add_child(cam_rig)
    camera = Camera3D.new()
    camera.fov = 70.0
    camera.far = 600.0
    camera.current = true
    camera.position = Vector3(0, 0, spring_arm.spring_length)
    cam_rig.add_child(camera)
    _cam_d = spring_arm.spring_length


# ================================================================ 입력 (사람)
func _unhandled_input(event: InputEvent) -> void:
    if not is_human:
        return
    var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

    if touch_mode:
        return      # 터치 기기: 시점·버튼은 TouchControls 가 처리 (터치가 흉내 낸 마우스 입력은 무시)
    if event is InputEventMouseMotion and captured:
        var motion := event as InputEventMouseMotion
        if _mouse_spike(motion.relative):
            return
        apply_look(motion.relative * Settings.mouse_sensitivity())
    elif event is InputEventMouseButton and event.pressed:
        var mb := event as InputEventMouseButton
        if not captured and mb.button_index == MOUSE_BUTTON_LEFT:
            Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
            get_viewport().set_input_as_handled()
        elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
            spring_arm.spring_length = clampf(spring_arm.spring_length - _wheel_step(), cam_min_len, cam_max_len)
        elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            spring_arm.spring_length = clampf(spring_arm.spring_length + _wheel_step(), cam_min_len, cam_max_len)
    elif event is InputEventKey and event.is_action_pressed(&"view_cycle") and not event.is_echo():
        cycle_view()
    elif event.is_action_pressed(&"ui_cancel"):
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## 마우스 튐 거르기: 브라우저(특히 크롬)의 포인터 잠금은 가끔 마우스를 한 번에 창 절반만큼 움직인 것처럼
## 엉뚱한 값을 한 번 보낸다(마우스를 한쪽으로 오래 돌릴 때 잘 생김). 그대로 쓰면 시야가 '확' 돌아감
## → 바로 앞 움직임보다 터무니없이 큰 값 한 번은 버림. 진짜 빠른 휙 돌리기는 다음 값부터 그대로 받음
## 마우스를 가둔 직후 잠깐(0.12초)도 버림 (가두는 순간 커서가 가운데로 옮겨지며 큰 값이 옴)
const SPIKE_MIN_PX := 70.0
var _look_avg := 0.0
var _spike_dropped := false
var _was_captured := false
var _capture_guard_ms := 0


func _mouse_spike(rel: Vector2) -> bool:
    var now := Time.get_ticks_msec()
    if now < _capture_guard_ms:
        return true
    var l := rel.length()
    if l > SPIKE_MIN_PX and l > maxf(_look_avg, 8.0) * 7.0 and not _spike_dropped:
        _spike_dropped = true
        return true
    _spike_dropped = false
    _look_avg = lerpf(_look_avg, l, 0.35)
    return false


## 시점 3단계 거리: 기본 / 기본과 최대의 중간 / 최대 (마우스 휠로 끝까지 민 거리)
func view_lengths() -> Array:
    var d := clampf(cam_default_len, cam_min_len, cam_max_len)
    return [d, (d + cam_max_len) * 0.5, cam_max_len]


## 지금 거리에 가장 가까운 시점 번호 (0 기본, 1 넓은, 2 전체)
func view_index() -> int:
    if spring_arm == null:
        return 0
    var ls := view_lengths()
    var best := 0
    for i in ls.size():
        if absf(float(ls[i]) - spring_arm.spring_length) < absf(float(ls[best]) - spring_arm.spring_length):
            best = i
    return best


## 시점 버튼·V 키: 다음 시점으로 (부드럽게 당기거나 밂). 바뀐 시점 이름을 돌려줌
func cycle_view() -> String:
    if spring_arm == null:
        return ""
    var base := _view_i if _view_tw and _view_tw.is_valid() and _view_tw.is_running() else view_index()
    var i := (base + 1) % 3
    _view_i = i
    var target: float = view_lengths()[i]
    if _view_tw and _view_tw.is_valid():
        _view_tw.kill()
    _view_tw = create_tween()
    _view_tw.tween_property(spring_arm, "spring_length", target, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
    return VIEW_NAMES[i]


## 휠 한 칸에 당기는 거리 (멀리 있을수록 크게)
func _wheel_step() -> float:
    return maxf(0.4, spring_arm.spring_length * 0.1)


## 휴대폰·태블릿인가 (모바일 앱, 안드로이드/iOS 웹, iPad 웹)
## 터치스크린 노트북은 제외 — 마우스 조작을 유지한다
static func touch_device() -> bool:
    if OS.get_environment("SPW_TOUCH") == "1":
        return true                    # 개발용: PC 에서 터치 화면 배치 확인
    if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
        return true
    # iPad Safari 는 macOS 로 보고되지만 Mac 에는 터치스크린이 없다
    return OS.has_feature("web_macos") and DisplayServer.is_touchscreen_available()


## 시점 회전 (라디안 단위: x = 좌우, y = 상하). 마우스·터치 공용
func apply_look(delta_rad: Vector2) -> void:
    if pitch_pivot == null:
        return
    if Settings.get_b("invert_y"):
        delta_rad.y = -delta_rad.y     # 옵션: 위아래 시점 반전
    # 마우스·터치는 카메라만 돌린다. 캐릭터는 이동(방향키) 방향을 바라본다
    pitch_pivot.rotation.y -= delta_rad.x
    pitch_pivot.rotation.x = clampf(pitch_pivot.rotation.x - delta_rad.y, _pitch_lo, _pitch_hi)


## 카메라가 바라보는 수평 방향 (방향키는 이 기준). 카메라 받침대는 몸의 자식이라 몸 회전 + 받침대 회전
func _camera_basis() -> Basis:
    if pitch_pivot == null:
        return global_transform.basis
    if pitch_pivot.top_level:
        return Basis(Vector3.UP, pitch_pivot.global_rotation.y)
    return Basis(Vector3.UP, rotation.y + pitch_pivot.rotation.y)


## 사람: 몸을 yaw 쪽으로 돌린다. 카메라 받침대를 반대로 돌려 화면은 그대로 유지
func _turn_body_to(yaw: float, weight: float) -> void:
    var diff := wrapf(yaw - rotation.y, -PI, PI) * weight
    rotation.y += diff
    if pitch_pivot and not pitch_pivot.top_level:
        pitch_pivot.rotation.y -= diff


## 조준 카메라: 어깨 너머로 비켜 서고 살짝 당겨 봄 (조준점 = 화면 가운데)
func _update_aim_camera(delta: float) -> void:
    if camera == null or (not aim_enabled and _aim_k <= 0.0):
        return
    _aim_k = move_toward(_aim_k, 1.0 if aiming and aim_enabled and not spectating else 0.0, delta * 7.0)
    var e := _aim_k * _aim_k * (3.0 - 2.0 * _aim_k)
    camera.fov = lerpf(70.0, aim_fov, e)
    _aim_h = 0.6 * e
    _aim_v = 0.12 * e


## 화면 가운데(조준점)를 지나는 시선: [시작점, 방향]
func aim_ray() -> Array:
    if camera == null:
        return [global_position + Vector3(0, 1.5, 0), facing()]
    var c := get_viewport().get_visible_rect().size * 0.5
    return [camera.project_ray_origin(c), camera.project_ray_normal(c)]


func _read_human_input() -> void:
    if Settings.popup_open:
        # 옵션 창이 떠 있는 동안은 조작하지 않음 (창 버튼 클릭·키 설정 입력이 캐릭터를 움직이지 않게)
        intent_move = Vector3.ZERO
        intent_jump = false
        intent_charge = false
        touch_jump = false
        aiming = false
        return
    if touch_mode:
        var tv := touch_move
        var td := _camera_basis() * Vector3(tv.x, 0.0, tv.y)
        td.y = 0.0
        intent_move = td.normalized() * minf(tv.length(), 1.0) if td.length() > 0.001 else Vector3.ZERO
        intent_jump = touch_jump
        touch_jump = false
        intent_charge = touch_push
        aiming = aim_enabled and touch_aim and not dead and not downed
        return
    var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless"
    var v := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
    var d := _camera_basis() * Vector3(v.x, 0.0, v.y)
    d.y = 0.0
    intent_move = d.normalized() * minf(v.length(), 1.0) if d.length() > 0.001 else Vector3.ZERO
    intent_jump = Input.is_action_just_pressed(&"jump")
    intent_charge = captured and Input.is_action_pressed(&"push")
    aiming = aim_enabled and captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not dead and not downed


# ================================================================ 물리
func _physics_process(delta: float) -> void:
    _t += delta
    _tick_timers(delta)
    if remote:
        # 위치·상태는 게임이 네트워크로 받은 값으로 채운다. 여기선 보이기만.
        _animate(delta)
        if dead:
            return
        _update_arrow()
        _update_invuln_fx()
        _update_item_fx()
        return
    if is_human:
        _read_human_input()

    if not is_on_floor():
        velocity.y -= gravity * (JUMP_GRAVITY_MULT if _jump_arc else 1.0) * delta

    if dead:
        knock *= exp(-5.0 * delta)
        velocity.x = knock.x
        velocity.z = knock.z
        move_and_slide()
        _animate(delta)
        return

    var on_floor := is_on_floor()
    var controllable := can_act() and not is_stunned()
    if on_floor:
        if _air_time > 0.3:
            _sfx("land", 0.0, 1.0 - clampf(_air_time - 0.3, 0.0, 0.6) * 0.3)
        _air_time = 0.0
    else:
        _air_time += delta

    # 점프 (코요테 타임 + 입력 버퍼)
    _coyote = COYOTE if on_floor else _coyote - delta
    if race_dive_enabled:
        _dive_left = maxf(0.0, _dive_left - delta)
        if on_floor or not controllable or not _jump_arc or is_on_wall():
            _dive_left = 0.0
            _dive_ready = false
        # 착지 직전 재입력은 다음 점프에 양보한다.
        if _dive_ready and intent_jump and _air_time >= 0.10 and velocity.y > -5.0 and lock_timer <= 0 and not charging and dash_timer <= 0:
            _dive_ready = false
            _dive_left = 0.24
            _dive_dir = intent_move.normalized() if intent_move.length() > 0.1 else facing()
            velocity.y = minf(velocity.y, 1.0)
            intent_jump = false
            _sfx("jump")
    if controllable and intent_jump and not can_jump:
        if game and game.has_method(&"on_action"):
            game.on_action(self)
        _jump_buffer = 0.0
    elif controllable and intent_jump:
        _jump_buffer = JUMP_BUFFER
    else:
        _jump_buffer -= delta
    intent_jump = false
    if on_floor and velocity.y <= 0.0:
        _jump_arc = false
    if _jump_buffer > 0.0 and _coyote > 0.0 and controllable and lock_timer <= 0.0:
        velocity.y = jump_velocity
        if randf() < 0.45:
            _voice("jump")             # 점프 기합 (매번 내면 시끄러워 가끔)
        _jump_arc = true
        _dive_ready = race_dive_enabled
        _jump_buffer = 0.0
        _coyote = 0.0
        _sfx("jump")

    # 회전: 캐릭터는 이동 방향을 바라본다 (봇은 노리는 상대 쪽). 밀치기는 항상 바라보는 방향으로 나간다
    # 돌진·밀치기 직후 정지 중이나 경직 중엔 돌지 않음 → 상대가 바라보는 방향을 보고 수를 읽을 수 있음
    if controllable and aiming and is_human:
        # 조준: 몸이 카메라 정면을 봄 → 방향키 좌우는 옆걸음, 뒤는 뒷걸음
        var cf := -_camera_basis().z
        _turn_body_to(atan2(-cf.x, -cf.z), clampf(delta * 28.0, 0.0, 1.0))
    elif controllable and lock_timer <= 0.0:
        var look := intent_face if intent_face.length() > 0.01 else intent_move
        look.y = 0.0
        if look.length() > 0.01:
            var yaw := atan2(-look.x, -look.z)
            if is_human:
                _turn_body_to(yaw, clampf(delta * 18.0, 0.0, 1.0))
            else:
                var turn := 14.0 if charging else 9.0
                rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * turn, 0.0, 1.0))

    _update_push(delta, controllable and intent_charge)

    # 수평 이동 = 조작 속도 + 넉백
    var desired := Vector3.ZERO
    if controllable and game and game.has_method(&"adjust_move"):
        intent_move = game.adjust_move(self, intent_move)      # 예: 격자 모퉁이 미끄러짐 보정
    if controllable:
        desired = intent_move.limit_length(1.0) * move_speed * race_speed * (charge_move_mult if charging else 1.0) * (0.75 if aiming else 1.0)
    var accel := ground_accel if on_floor else air_accel
    if is_stunned():
        accel = 3.0
    control_vel = control_vel.lerp(desired, clampf(accel * delta, 0.0, 1.0))

    var h := control_vel + knock
    if _dive_left > 0.0:
        h += _dive_dir * 6.0
    if air_carry != Vector3.ZERO:
        h += air_carry
        _air_carry_t -= delta
        if (_air_carry_t <= 0.0 and on_floor) or is_on_wall():
            air_carry = air_carry * 0.0 if on_floor else air_carry * 0.5
            if air_carry.length() < 0.5:
                air_carry = Vector3.ZERO
    if dash_timer > 0.0:
        h = facing() * dash_speed + knock
        control_vel = Vector3.ZERO
    elif lock_timer > 0.0:
        control_vel = Vector3.ZERO          # 밀치기 동작/돌진 직후 제자리 정지
        h = knock
    velocity.x = h.x
    velocity.z = h.z
    move_and_slide()
    _check_wall_slam()
    knock *= exp(-4.5 * delta)
    if knock.length() < 4.0:
        chain_armed = false

    _check_push_hits()

    if global_position.y < -30.0:
        global_position = Vector3(0, 5, 0)
        velocity = Vector3.ZERO

    if is_human:
        RenderingServer.global_shader_parameter_set(&"player_position", global_position)
        _update_aim_camera(delta)

    _animate(delta)
    _update_arrow()
    _update_invuln_fx()
    _update_item_fx()


func _process(delta: float) -> void:
    _check_cheer()
    if is_human:
        var cap := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
        if cap and not _was_captured:
            _capture_guard_ms = Time.get_ticks_msec() + 120
            _look_avg = 0.0
        _was_captured = cap
        _look_avg *= exp(-6.0 * delta)          # 멈춰 있으면 평균이 줄어듦 (멈춘 뒤 갑자기 튀는 값도 거름)
    if camera:
        var sk := shake if Settings.get_b("shake") else 0.0     # 옵션: 화면 흔들림 끄기
        # 조준 어깨 너머 + 흔들림 (예전엔 흔들림이 조준 값을 매 화면 덮어써서 조준 중 화면이 떨렸음)
        camera.h_offset = _aim_h * _cam_r + randf_range(-1.0, 1.0) * sk * 0.15
        camera.v_offset = _aim_v + randf_range(-1.0, 1.0) * sk * 0.15
        _update_cam_distance(delta)
    if pitch_pivot and pitch_pivot.top_level:
        # 관전: 카메라 받침대가 다른 캐릭터를 부드럽게 따라간다 (시점 회전은 그대로 내 마우스·터치)
        var who: Node3D = spectating if is_instance_valid(spectating) else self
        if is_instance_valid(cam_follow):
            who = cam_follow
        var goal := who.global_position + Vector3(0, 1.3, 0)
        pitch_pivot.global_position = pitch_pivot.global_position.lerp(goal, 1.0 - exp(-10.0 * delta))


## 카메라 거리: 벽에 막히면 빠르게 당기고(조금 늦게 따라가 휙 튀지 않게), 비면 천천히 물러남 (들락날락 깜빡임 방지)
## 어깨 너머로 비켜 선 정도(오른쪽 0.55m)는 거리에 비례 — 카메라가 가까워져도 캐릭터가 화면 옆으로 확 밀려나지 않음
## 아주 가까워지면 내 캐릭터를 숨김 (몸 속이 보이거나 화면을 가리지 않게)
func _update_cam_distance(delta: float) -> void:
    if spring_arm == null or cam_rig == null:
        return
    var full := maxf(spring_arm.spring_length, 0.01)
    if cam_room_clamp and is_human and not pitch_pivot.top_level:
        _update_pitch_room(full, delta)
    # 지금 방향 + 좌우(±15°)·위아래(±11°)로 조금 돌린 방향까지 미리 재서, 돌리다 벽을 만나기 전에 서서히 당김
    # 지금 방향으로 잰 거리(actual)보다 멀리는 절대 안 감 → 벽 뒤(옆방)가 비치지 않음
    var actual := _cam_cast(0.0, full)
    var target := actual
    if is_human and not pitch_pivot.top_level:
        var near := minf(minf(_cam_cast(0.26, full), _cam_cast(-0.26, full)), minf(_cam_cast(0.0, full, 0.2), _cam_cast(0.0, full, -0.2)))
        target = minf(target, near + 0.35)
    var rate := 10.0 if target < _cam_d else 2.5
    _cam_d = lerpf(_cam_d, target, 1.0 - exp(-rate * delta))
    _cam_d = minf(_cam_d, actual)
    var r := clampf(_cam_d / full, 0.0, 1.0)
    _cam_r = r
    cam_rig.position = Vector3(SHOULDER_X * r, 0, 0)
    camera.position = Vector3(0, 0, _cam_d)
    var hide := is_human and _cam_d < 0.75 and not dead and not (pitch_pivot and pitch_pivot.top_level)
    if visual and hide and visual.visible:
        visual.visible = false
        _cam_hid = true
    elif visual and not hide and _cam_hid:
        visual.visible = true                   # 카메라 때문에 숨긴 것만 되돌림 (게임이 숨긴 건 그대로)
        _cam_hid = false


## 카메라 받침에서 뒤로(yaw·pitch 만큼 돌려) 구를 밀어 벽까지 거리 (스프링 팔과 같은 구·여유)
func _cam_cast(yaw: float, arm: float, pitch: float = 0.0) -> float:
    var pv := pitch_pivot.global_position
    var b := pitch_pivot.global_transform.basis
    var dir := b.z.normalized()
    if pitch != 0.0:
        dir = dir.rotated(b.x.normalized(), pitch)
    if yaw != 0.0:
        dir = dir.rotated(Vector3.UP, yaw)
    if _cam_shape == null:
        _cam_shape = SphereShape3D.new()
        _cam_shape.radius = 0.2
    var q := PhysicsShapeQueryParameters3D.new()
    q.shape = _cam_shape
    q.transform = Transform3D(Basis(), pv)
    q.motion = dir * arm
    q.collision_mask = spring_arm.collision_mask
    var ex: Array[RID] = [get_rid()]
    if spectating and is_instance_valid(spectating):
        ex.append(spectating.get_rid())
    q.exclude = ex
    var r := get_world_3d().direct_space_state.cast_motion(q)
    if r.size() < 1 or float(r[0]) >= 1.0:
        return arm
    return maxf(arm * float(r[0]) - 0.15, 0.0)


## 실내: 머리 위 천장·발밑 바닥까지 남은 높이로 위아래 시점 범위를 정함
## 내려다보면 카메라가 올라가 천장에, 올려다보면 내려가 바닥에 닿아 확 당겨지던 것 → 닿기 전까지만 돎
func _update_pitch_room(arm: float, delta: float) -> void:
    var pv := pitch_pivot.global_position
    var space := get_world_3d().direct_space_state
    var up := 99.0
    var down := 99.0
    var q := PhysicsRayQueryParameters3D.create(pv, pv + Vector3(0, 4.0, 0), 1)
    q.exclude = [get_rid()]
    var hit := space.intersect_ray(q)
    if hit:
        up = hit.position.y - pv.y
    q = PhysicsRayQueryParameters3D.create(pv, pv - Vector3(0, 4.0, 0), 1)
    q.exclude = [get_rid()]
    hit = space.intersect_ray(q)
    if hit:
        down = pv.y - hit.position.y
    const GAP := 0.45                       # 카메라 구(0.2)+여유
    var lo := -asin(clampf((up - GAP) / arm, 0.0, 1.0))         # 내려다보는 한계 (음수)
    var hi := asin(clampf((down - GAP) / arm, 0.0, 1.0))        # 올려다보는 한계
    _pitch_lo = maxf(deg_to_rad(-70.0), minf(lo, deg_to_rad(-15.0)))
    _pitch_hi = minf(deg_to_rad(50.0), maxf(hi, deg_to_rad(5.0)))
    # 범위 밖이면 부드럽게 안으로 (방을 옮겨 천장이 낮아졌을 때 등)
    var px := pitch_pivot.rotation.x
    var cl := clampf(px, _pitch_lo, _pitch_hi)
    if cl != px:
        pitch_pivot.rotation.x = lerpf(px, cl, 1.0 - exp(-12.0 * delta))


## 관전: 내 카메라가 다른 캐릭터를 따라가게 한다. null 이나 자기 자신이면 내 캐릭터로 돌아옴
func set_spectate(target: Fighter) -> void:
    if pitch_pivot == null:
        return
    if target == self:
        target = null
    spectating = target
    if not pitch_pivot.top_level:
        var gt := pitch_pivot.global_transform
        pitch_pivot.top_level = true
        pitch_pivot.global_transform = gt
    spring_arm.clear_excluded_objects()
    spring_arm.add_excluded_object(get_rid())
    if target:
        spring_arm.add_excluded_object(target.get_rid())


func _tick_timers(delta: float) -> void:
    if stun_timer > 0.0:
        stun_timer = maxf(stun_timer - delta, 0.0)
        if stun_timer <= 0.0:
            stun_guard = STUN_GUARD
    else:
        stun_guard = maxf(stun_guard - delta, 0.0)
    invuln_timer = maxf(invuln_timer - delta, 0.0)
    cooldown_timer = maxf(cooldown_timer - delta, 0.0)
    push_anim = maxf(push_anim - delta, 0.0)
    push_window = maxf(push_window - delta, 0.0)
    dash_timer = maxf(dash_timer - delta, 0.0)
    lock_timer = maxf(lock_timer - delta, 0.0)
    bump_cooldown = maxf(bump_cooldown - delta, 0.0)
    shake = maxf(shake - delta * 2.5, 0.0)
    var had_shield := shield_timer > 0.0
    var had_cooldown := cooldown_timer > 0.0
    shield_timer = maxf(shield_timer - delta, 0.0)
    if not remote and not dead:
        if had_shield and shield_timer <= 0.0:
            _sfx("shield_off")
        if is_human and had_cooldown and cooldown_timer <= 0.0 and cooldown_total > 0.6:
            Sfx.play("ready_ping")


# ================================================================ 밀치기
func _update_push(delta: float, pressed: bool) -> void:
    # 땅·공중 모두 밀치기/차징 가능 (점프해도 차징 유지)
    if charging:
        if not can_act() or is_stunned():
            _cancel_charge()
        else:
            var was := charge_time
            charge_time += delta
            # 차징 소리 = 캐릭터 목소리 ("흐으으읍~") — 탭이 아니라 차징이 된 순간 한 번
            if was < tap_threshold and charge_time >= tap_threshold:
                _voice("charge")
            if is_human:
                var r := get_charge_ratio()
                if r >= 1.0 and not _full_sfx:
                    _full_sfx = true
                    Sfx.play("charge_full")
            if not pressed:
                _release_push()
    elif pressed and not _charge_was_pressed and cooldown_timer <= 0.0 and dash_timer <= 0.0 \
            and not (throw_mode and game and game.has_method(&"can_throw") and not game.can_throw(self)):
        # 쿨타임 중에 누른 것은 아예 무시 (탭·차징 모두). 쿨타임이 끝난 뒤 새로 눌러야 함
        # 던지기 모드: 던질 폭탄이 없으면(폭탄 쿨타임 중) 탭·차징 모두 안 됨
        # 게임이 이 누름을 다른 행동(문 열기·가구 뒤지기 등)으로 쓰면 밀치기는 안 함 (깜깜 저택: 한 버튼으로)
        if not (game and game.has_method(&"try_interact") and game.try_interact(self)):
            charging = true
            charge_time = 0.0
            _full_sfx = false
    _charge_was_pressed = pressed


## penalty: 경직 등으로 끊겼을 때 짧은 쿨타임. 점프로 스스로 취소한 경우는 쿨타임 없음
func _cancel_charge(penalty: bool = true) -> void:
    charging = false
    if is_human:
        Sfx.charge_stop()
    if penalty:
        cooldown_total = maxf(cooldown_timer, 0.25)
        cooldown_timer = cooldown_total


func _release_push() -> void:
    if throw_mode:
        # 던지기 모드 (예: 크레이지 봄버): 밀치기 대신 — 탭 = r -1 (발밑에 놓기), 차징 = 차징한 만큼 0~1 (멀리·높이 던지기)
        var r := -1.0 if charge_time < tap_threshold else get_charge_ratio()
        charging = false
        if is_human:
            Sfx.charge_stop()
        var thrown := true
        if game and game.has_method(&"on_throw"):
            thrown = bool(game.on_throw(self, r))
        if not thrown:
            cooldown_total = 0.15          # 폭탄이 없어서 못 던짐: 잠깐만 쉬고 다시 누를 수 있게
            cooldown_timer = cooldown_total
            return
        if r >= 0.0:
            push_anim = 0.35
            _voice("push", 3)          # 차징해서 던질 때 기합 (탭으로 발밑에 놓을 때는 조용히)
        # 쿨타임: 이 동안은 아무것도 못 함 (움직임·점프·다음 던지기)
        cooldown_total = float(game.throw_cooldown(self)) if game and game.has_method(&"throw_cooldown") else 0.3
        cooldown_timer = cooldown_total
        lock_timer = maxf(lock_timer, cooldown_total)
        return
    var tap := charge_time < tap_threshold
    var c := 0.0 if tap else get_charge_ratio()
    charging = false
    if is_human:
        Sfx.charge_stop()
    _voice("push", 3)          # 기합 소리 ("핫!", "얍!", "에잇!")
    if not tap:
        _sfx("dash", 0.0, 0.9 + c * 0.25)
    push_tap = tap
    push_power = c
    _push_hits.clear()
    push_anim = 0.35

    var dash_time: float
    var lock_after := 0.0
    if tap:
        dash_time = 0.12       # 제자리 밀기
        dash_speed = 0.0
        lock_after = maxf(tap_lock_time - dash_time, 0.0)
        cooldown_total = tap_cooldown * cooldown_mult()
    else:
        dash_time = lerpf(0.14, 0.30, c)
        dash_speed = dash_distance_for(c) / dash_time
        cooldown_total = lerpf(charge_cooldown_min, charge_cooldown_max, c) * cooldown_mult()
        lock_after = lerpf(dash_end_lock_min, dash_end_lock_max, c)
        _dash_hit_relief = lock_after - lerpf(dash_hit_lock_min, dash_hit_lock_max, c)
    dash_timer = dash_time
    lock_timer = dash_time + lock_after
    push_window = dash_time + 0.12
    cooldown_timer = cooldown_total


func _check_push_hits() -> void:
    if push_window <= 0.0:
        return
    var f := facing()
    for o: Fighter in _others():
        if o == self or o.dead or _push_hits.has(o):
            continue
        var to := o.global_position - global_position
        if absf(to.y) > HEIGHT * 0.85:      # 공중 밀치기: 높이가 크게 다르면(머리 위를 지나감) 안 맞음
            continue
        to.y = 0.0
        var d := to.length()
        if d > push_reach or d < 0.001:
            continue
        if f.dot(to / d) < 0.35:
            continue
        _push_hits.append(o)
        var dir := (to / d + f).normalized()

        # 맞밀치기: 서로 마주 보고 동시에 밀면 둘 다 크게 튕김 (무적이면 이긴다)
        # (온라인에서 다른 PC가 움직이는 캐릭터와는 판정하지 않음)
        if not o.remote and o.push_window > 0.0 and o.facing().dot(-to / d) > 0.4:
            o._push_hits.append(self)
            o.receive_push(dir * CLASH_FORCE + Vector3.UP * 3.0, 0.5, self)
            receive_push(-dir * CLASH_FORCE + Vector3.UP * 3.0, 0.5, o)
            _popup((global_position + o.global_position) * 0.5, "맞밀치기!", Color(1.0, 0.9, 0.3))
            return

        # 밀려나는 거리는 탭이든 차징이든 같다 (글러브만 키움). 차징 정도는 경직 시간에 반영
        # 탭은 약하게, 차징은 많이 모을수록 세게 (글러브가 그 위에 곱해짐)
        var force := (TAP_PUSH_FORCE if push_tap else lerpf(CHARGE_PUSH_FORCE_MIN, PUSH_FORCE, push_power)) * glove_force_mult()
        var lift := PUSH_LIFT * (0.6 if push_tap else 1.0)
        var stun := minf((TAP_STUN if push_tap else lerpf(0.8, STUN_MAX, push_power)) * glove_stun_mult(), STUN_MAX)
        if _deliver_push(o, dir * force + Vector3.UP * lift, stun):
            if o.remote:
                o._voice("hit", 3)     # 상대 PC에서 맞는 목소리를 내 PC에서도
            dash_timer = 0.0
            if not push_tap and _dash_hit_relief > 0.0:
                lock_timer = maxf(lock_timer - _dash_hit_relief, 0.0)     # 맞혔으면 빨리 움직일 수 있음
                _dash_hit_relief = 0.0
            knock += -dir * 1.5
            shake = maxf(shake, 0.3)


func _others() -> Array:
    if game and "fighters" in game:
        return game.fighters
    return get_tree().get_nodes_in_group(&"fighters")


## 상대에게 밀치기 전달. 온라인이면 게임이 서버/상대 PC로 보낸다
func _deliver_push(o: Fighter, impulse: Vector3, stun: float) -> bool:
    if game and game.has_method(&"deliver_push"):
        return game.deliver_push(self, o, impulse, stun)
    return o.receive_push(impulse, stun, self)


## 밀치기에 맞음. 무적이면 무시하고 false
## attacker: 킬 크레딧 대상 (연쇄 충돌이면 최초로 민 사람)
## sound: 맞는 소리 ("hit" 밀치기, "swat" 회전 기둥)
func receive_push(impulse: Vector3, stun: float, attacker: Fighter = null, sound: String = "hit") -> bool:
    if dead or is_invulnerable():
        return false
    _sfx(sound, -6.0, 1.0 + randf_range(-0.04, 0.04))     # 맞는 타격음은 작게 깔고
    hit_fx(impulse)
    _voice("hit", 3)                                      # 비명 ("윽!", "으악!", "아얏!")
    if stun_guard > 0.0:
        stun = 0.0              # 방금 경직에서 풀림: 넉백만 받고 경직은 안 걸림 (확정 콤보 방지)
    if stun >= 1.2:
        _sfx("dizzy")
    knock = Vector3(impulse.x, 0.0, impulse.z)
    control_vel = Vector3.ZERO
    # 점프·낙하 중에 맞아도 땅에서 맞은 것과 똑같은 궤적: 세로 속도를 넉백 값으로 덮어쓰고 보통 중력
    velocity.y = impulse.y
    _jump_arc = false
    stun_timer = clampf(maxf(stun_timer, stun), 0.0, STUN_MAX)
    dash_timer = 0.0
    lock_timer = 0.0
    push_window = 0.0
    wall_slam_armed = true
    chain_armed = true
    chain_hits.clear()
    if attacker and attacker != self:
        last_attacker = attacker
        last_attacker_time = Time.get_ticks_msec() * 0.001
    if charging:
        _cancel_charge()
    shake = maxf(shake, 0.6)
    return true


## 몸끼리 부딪혔을 때 살짝 튕김
func bump(impulse: Vector3) -> void:
    if dead or bump_cooldown > 0.0 or dash_timer > 0.0:
        return
    knock += impulse
    bump_cooldown = 0.3
    if impulse.length() > 1.5:
        _sfx("bump")


## 낙석에 맞음. 반환: 0 = 무시(무적), 1 = 사망, 2 = 헬멧이 막음
func kill() -> int:
    if dead or is_invulnerable():
        return 0
    if helmets > 0:
        lose_helmet()
        _popup(global_position, "헬멧 파괴! (%d/%d)" % [helmets, MAX_HELMETS], Color(1.0, 0.8, 0.3))
        return 2
    die()
    return 1


## 헬멧 1개가 낙석을 막고 부서짐
func lose_helmet() -> void:
    helmets = maxi(helmets - 1, 0)
    invuln_timer = maxf(invuln_timer, 0.6)   # 같은 돌에 연속으로 맞지 않게
    shake = maxf(shake, 0.7)
    _sfx("helmet_break")


## 사망 처리 (헬멧·무적 무시). 온라인에서는 서버가 정한 사망을 그대로 반영할 때도 쓴다
func die() -> void:
    if dead:
        return
    dead = true
    charging = false
    _voice("die", 2)          # 떨어지며 지르는 비명
    if is_human and not remote:
        Sfx.charge_stop()
        Sfx.duck(3.0)
        Sfx.play("lose")
    dash_timer = 0.0
    stun_timer = 0.0
    collision_layer = 0
    collision_mask = 1
    arrow.visible = false
    skin_mat.set_shader_parameter("albedo", body_color.darkened(0.5).lerp(Color(0.5, 0.5, 0.5), 0.5))
    skin_mat.set_shader_parameter("rim_strength", 0.1)
    name_tag.modulate = Color(0.6, 0.6, 0.6, 0.6)
    shake = 1.0
    helmet_mi.visible = false
    shield_mi.visible = false
    if team_ring:
        team_ring.visible = false
    if charge_aura:
        charge_aura.visible = false
    died.emit(self)


# ---- 파워업 (게임 모듈의 아이템이 호출하는 공용 효과)
## 헬멧 1개 추가. 이미 최대면 false
func add_helmet() -> bool:
    if helmets >= MAX_HELMETS:
        return false
    helmets += 1
    return true


## 차징 가속 1개 추가 (중첩). 이미 최대면 false
func add_charge_stack() -> bool:
    if charge_stacks >= MAX_STACKS:
        return false
    charge_stacks += 1
    return true


## 쿨타임 감소 1개 추가 (중첩). 이미 최대면 false
func add_cooldown_stack() -> bool:
    if cooldown_stacks >= MAX_STACKS:
        return false
    cooldown_stacks += 1
    cooldown_timer = minf(cooldown_timer, cooldown_total * cooldown_mult())
    return true


## 글러브 1개 추가 (중첩): 밀치기 넉백·상대 경직 증가. 이미 최대면 false
func add_glove_stack() -> bool:
    if glove_stacks >= MAX_STACKS:
        return false
    glove_stacks += 1
    return true


func glove_force_mult() -> float:
    return 1.0 + GLOVE_FORCE_PER_STACK * glove_stacks


func glove_stun_mult() -> float:
    return 1.0 + GLOVE_STUN_PER_STACK * glove_stacks


## 무적 아이템: 보호막 (낙석·밀치기 모두 무시)
func give_invuln(seconds: float) -> void:
    shield_timer = maxf(shield_timer, seconds)
    _sfx("shield_on")


func _check_wall_slam() -> void:
    if not wall_slam_armed:
        return
    if knock.length() < 3.0:
        wall_slam_armed = false
        return
    for i in get_slide_collision_count():
        var col := get_slide_collision(i)
        var other := col.get_collider() as Node
        if other and other.is_in_group(&"arena_wall"):
            var nrm := col.get_normal()
            nrm.y = 0.0
            if nrm.length() < 0.1:
                continue
            nrm = nrm.normalized()
            if knock.dot(nrm) < -2.0:
                wall_slam_armed = false
                stun_timer = minf(stun_timer * WALL_SLAM_STUN_MULT + 0.2, STUN_MAX)
                knock = knock.bounce(nrm) * 0.35
                shake = maxf(shake, 0.8)
                _popup(global_position, "벽꽝!", Color(1.0, 0.55, 0.2))
                _sfx("wall")
                return


## 캐릭터 목소리: 외형 번호마다 음높이가 달라서 누가 소리 냈는지 구분된다
## 목소리: 캐릭터마다 목소리 종류(VOICE_TYPES 개) 하나 + 같은 종류 안에서 음높이를 조금씩 다르게
##   파일 audio/sfx/voice_<종류>_<목소리>_<번호>.wav (tools/audio/gen_voice.py)
const VOICE_TYPES := 9
const VOICE_COUNT := {"push": 4, "hit": 4, "die": 3, "jump": 3, "pickup": 3, "win": 3, "laugh": 2, "surprise": 2, "charge": 2}
## 대사 (TTS, tools/audio/gen_tts_lines.py): audio/sfx/line_<종류>_<목소리>_<번호>.wav — "야호!", "이겼다!", "아이씨!", "짜증나!", "우하하!" …
##   목소리를 낼 때 LINE_CHANCE 확률로 합성 감탄사 대신 대사를 고른다
const LINE_COUNT := {"win": 4, "die": 4, "hit": 3, "pickup": 3, "laugh": 3, "push": 3, "surprise": 3}
const LINE_CHANCE := {"win": 0.6, "die": 0.5, "hit": 0.35, "pickup": 0.6, "laugh": 0.6, "push": 0.3, "surprise": 0.5}
## 캐릭터(외형 = 머리 모양)마다 목소리: [목소리 종류, 음높이 배율] — 8명이 모두 다르게 들리게
##   0 보통 아이 / 1 여자아이 / 2 굵은 목소리 / 3 아주 얇고 높은 목소리 / 4 털보 아저씨 (털모자 캐릭터는 수염도 있음)
const LOOK_VOICE := [
    [0, 1.0],     # short 짧은 머리 → 보통 아이
    [1, 1.0],     # pigtails 양갈래 → 여자아이
    [2, 1.0],     # spiky 삐죽 머리 → 굵은 목소리
    [3, 1.0],     # bob 단발 → 아주 얇고 높은 목소리
    [1, 0.9],     # bun 올림머리 → 조금 낮은 여자아이
    [0, 1.13],    # cap 모자 → 조금 높은 아이
    [4, 1.0],     # beanie 털모자 + 수염 → 털보 아저씨
    [2, 1.15],    # headband 머리띠 → 조금 높은 굵은 목소리
    [5, 1.0],     # bald 대머리 장사 (콧수염) → 털보보다 더 두껍고 낮은 목소리
    [6, 1.0],     # bald_pink 핑크 옷 대머리 → 얇고 하늘하늘한 목소리
    [7, 1.0],     # perm 뽀글머리 할머니 (동그란 안경) → 덜덜 떨리는 목소리
    [8, 1.0],     # robot 로봇 헬멧 → 한 음으로 말하는 전자음 목소리
]


func _look_index() -> int:
    return (look if look >= 0 else maxi(slot, 0)) % HAIR_STYLES.size()


func voice_type() -> int:
    return 0 if ghost else int(LOOK_VOICE[_look_index()][0])


func voice_pitch() -> float:
    return 1.0 if ghost else float(LOOK_VOICE[_look_index()][1])


## 유령 잠옷 켜기·끄기: 몸(머리·옷·팔다리·헬멧)을 숨기고 흰 천을 씌움. visual 아래라 숙이기·눕기(기절)는 그대로 따라감
func set_ghost(on: bool) -> void:
    if on == ghost or visual == null:
        return
    ghost = on
    if on and _ghost_node == null:
        _ghost_node = _build_ghost()
    for c in visual.get_children():
        if c is Node3D and not c.has_meta(&"keep"):          # keep: 게임이 붙인 겉모습 (잠옷이어도 보임)
            (c as Node3D).visible = (c == _ghost_node) == on
    if helmet_mi:
        helmet_mi.visible = not on and helmets > 0


func _build_ghost() -> Node3D:
    var g := Node3D.new()
    g.name = "Ghost"
    visual.add_child(g)
    var cloth := Toon.make(Color(0.93, 0.94, 0.98), {"rim_strength": 0.45, "shade_softness": 0.25})
    var ink := Toon.make(Color(0.08, 0.08, 0.12), {"rim_strength": 0.0, "shade_softness": 0.3})
    var body := CylinderMesh.new()
    body.top_radius = 0.3
    body.bottom_radius = 0.5
    body.height = 1.2
    body.radial_segments = 20
    body.rings = 1
    _part(g, body, Vector3(0, 0.66, 0), cloth)
    # 머리 (목 관절에 달아서 엎드려도 고개를 들 수 있게)
    _ghost_head = Node3D.new()
    _ghost_head.position = Vector3(0, 1.05, 0)
    g.add_child(_ghost_head)
    _part(_ghost_head, _sphere(0.4), Vector3(0, 0.25, 0), cloth)
    # 아래 자락: 물결 모양
    for i in 10:
        var a := TAU * i / 10.0
        var lump := _part(g, _sphere(0.12), Vector3(cos(a) * 0.45, 0.09, sin(a) * 0.45), cloth)
        lump.scale = Vector3(1.0, 0.7, 1.0)
    # 눈 구멍 둘 (얼굴은 -Z)
    for side: float in [-1.0, 1.0]:
        var eye := _part(_ghost_head, _sphere(0.075), Vector3(side * 0.14, 0.31, -0.35), ink)
        eye.scale = Vector3(0.8, 1.25, 0.45)
    return g


## kind: VOICE_COUNT 의 종류. 같은 종류는 0.4초 안에 두 번 내지 않음
##   (내 PC 의 판정과 온라인 상태(경직·밀치기 표시)로 같은 일이 두 번 들어와도 한 번만)
func _voice(kind: String, _n: int = 0) -> void:
    var now := Time.get_ticks_msec() * 0.001
    if now - float(_voice_last.get(kind, -10.0)) < 0.4:
        return
    _voice_last[kind] = now
    if LINE_COUNT.has(kind) and randf() < float(LINE_CHANCE.get(kind, 0.0)):
        _sfx("line_%s_%d_%d" % [kind, voice_type(), randi() % int(LINE_COUNT[kind]) + 1], 0.0, voice_pitch())
        return
    var n: int = VOICE_COUNT.get(kind, 1)
    _sfx("voice_%s_%d_%d" % [kind, voice_type(), randi() % n + 1], 0.0, voice_pitch())


## 경기가 끝나면 살아남은 캐릭터가 환호 (조금씩 다른 때에, 다 같이 내면 시끄러워 일부만)
func _check_cheer() -> void:
    if _cheered or game == null or int(game.get("state")) != PartyGame.State.ENDED:
        return
    _cheered = true
    if not dead and (is_human or randf() < 0.6):
        voice("win", randf_range(0.15, 0.9))


## 다른 스크립트(온라인 동기화·게임 모듈)가 목소리를 낼 때. delay 초 뒤에 (여럿이 동시에 내면 겹치지 않게)
func voice(kind: String, delay: float = 0.0) -> void:
    if delay <= 0.0:
        _voice(kind)
        return
    # 메서드에 직접 연결하면 캐릭터가 사라질 때 예약된 호출도 해제된다.
    get_tree().create_timer(delay).timeout.connect(_delayed_voice.bind(kind))


func _delayed_voice(kind: String) -> void:
    if is_inside_tree():
        _voice(kind)


## 소리: 내 캐릭터는 화면 전체로, 다른 캐릭터는 그 위치에서 (멀면 작게)
func _sfx(sound: String, db: float = 0.0, pitch: float = 1.0) -> void:
    if is_human and not remote:
        Sfx.play(sound, db, pitch)
    else:
        Sfx.play_at(sound, global_position, self, db, pitch)


func _popup(pos: Vector3, text: String, color: Color) -> void:
    if game and game.has_method(&"popup_text"):
        game.popup_text(pos + Vector3(0, 2.4, 0), text, color, not remote)


# ================================================================ 연출
## 차징 표시 (모두에게 보임): 발밑에서 커지는 주황→빨강 고리. 풀차징이면 깜빡임
## 방향·거리는 안 보여 줌 — 상대는 '바라보는 방향'으로 수를 읽는다
var charge_aura: MeshInstance3D
var _aura_mat: StandardMaterial3D


func _update_charge_aura() -> void:
    var show := charging and not dead and charge_time >= tap_threshold
    if charge_aura == null:
        if not show:
            return
        var torus := TorusMesh.new()
        torus.inner_radius = 0.78
        torus.outer_radius = 0.92
        torus.rings = 32
        torus.ring_segments = 6
        _aura_mat = StandardMaterial3D.new()
        _aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        _aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        _aura_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
        charge_aura = MeshInstance3D.new()
        charge_aura.name = "ChargeAura"
        charge_aura.mesh = torus
        charge_aura.material_override = _aura_mat
        charge_aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        charge_aura.position.y = 0.06
        add_child(charge_aura)
    charge_aura.visible = show
    if not show:
        return
    var c := get_charge_ratio()
    var col := Color(1.0, 0.75, 0.2).lerp(Color(1.0, 0.18, 0.08), c)
    var a := 0.35 + 0.45 * c
    var sc := lerpf(0.75, 1.25, c)
    if c >= 0.999:
        var p := 0.5 + 0.5 * sin(_t * 25.0)
        a = 0.5 + 0.5 * p
        sc *= 1.0 + 0.06 * p
    _aura_mat.albedo_color = Color(col.r, col.g, col.b, a)
    charge_aura.scale = Vector3(sc, 0.12, sc)


func _update_arrow() -> void:
    _update_charge_aura()
    # 돌진 거리 화살표는 내 캐릭터에만 (상대에겐 차징 중이라는 것만 보이고 방향·거리는 안 보임)
    arrow.visible = charging and is_human and not remote and not throw_mode   # 던지기 게임은 떨어질 칸 화살표로 따로 보여 줌
    if not arrow.visible:
        return
    var c := get_charge_ratio()
    var tapping := charge_time < tap_threshold
    var length := 0.6 if tapping else dash_distance_for(c)
    var start := 0.45
    arrow_shaft.position.z = -(start + length * 0.5)
    arrow_shaft.scale = Vector3(1.0, 1.0, length)
    arrow_head.position.z = -(start + length)

    var col := Color(1.0, 0.88, 0.25).lerp(Color(1.0, 0.22, 0.1), c)
    col.a = 0.55 + 0.25 * c
    if c >= 0.999:
        col = Color(1.0, 0.95, 0.95).lerp(Color(1.0, 0.2, 0.1), 0.5 + 0.5 * sin(_t * 25.0))
        col.a = 0.9
    arrow_mat.albedo_color = col


func _update_invuln_fx() -> void:
    var shielded := shield_timer > 0.0
    shield_mi.visible = shielded and not dead
    if shielded:
        # 끝나기 1.5초 전부터 빠르게 깜빡여 곧 풀린다는 걸 알림 (원격 캐릭터는 남은 시간을 모름 → 깜빡이지 않음)
        var ending := not remote and shield_timer < 1.5
        var pulse := 0.75 + 0.25 * sin(_t * 6.0)
        if ending and fmod(_t * 8.0, 1.0) < 0.45:
            pulse = 0.15
        shield_mat.set_shader_parameter("strength", pulse)
        shield_mi.scale = Vector3.ONE * (1.0 + 0.04 * sin(_t * 5.0))
        shield_rings[0].rotate_object_local(Vector3.UP, 0.05)
        shield_rings[1].rotate_object_local(Vector3.UP, -0.07)
        var k := 0.5 + 0.5 * sin(_t * 7.0)
        skin_mat.set_shader_parameter("albedo", body_color.lerp(Color(1.0, 0.92, 0.55), 0.15 + 0.2 * k))
        skin_mat.set_shader_parameter("rim_strength", 2.0)
    elif is_invulnerable():
        # 헬멧이 막은 직후 등의 짧은 무적: 살짝 깜빡임만
        var k := 0.5 + 0.5 * sin(_t * 30.0)
        skin_mat.set_shader_parameter("albedo", body_color.lerp(Color(1.0, 0.95, 0.7), 0.3 * k))
        skin_mat.set_shader_parameter("rim_strength", 1.0)
    else:
        skin_mat.set_shader_parameter("albedo", body_color)
        skin_mat.set_shader_parameter("rim_strength", 0.4)

func _animate_face(k: float) -> void:
    # 게임 난수와 독립적인 눈 깜박임. 피격 시 눈을 감고 입꼬리를 내린다.
    var blink := absf(fposmod(_t + _blink_offset, 3.7) - 1.85)
    var openness := lerpf(0.14, 1.0, smoothstep(0.02, 0.095, blink))
    var smile := 1.0
    var width := 1.0
    if flinch_t > 0.0 or is_stunned() or downed:
        openness = 0.16
        smile = -1.15
        width = 1.16
        k = 1.0
    elif charging or aiming or lift_strain > 0.5:
        openness *= 0.55
        smile = 0.18
    elif cheer_pose > 0.0:
        smile = 1.45
        width = 1.25
    elif velocity.y > 2.0 and _air_blend > 0.2:
        openness *= 1.18
        width = 0.66
        smile = 1.4
    _eyes.scale.y = openness
    # 0을 가로지르는 스케일 대신 입 전체를 뒤집어 찡그린다.
    _mouth.rotation.z = PI if smile < 0.0 else 0.0
    _mouth.scale = _mouth.scale.lerp(Vector3(width, absf(smile), 1.0), k)


func _animate(delta: float) -> void:
    var k := clampf(delta * 14.0, 0.0, 1.0)

    if dead:
        # 낙석에 깔려 납작해짐
        visual.scale = visual.scale.lerp(Vector3(1.45, 0.16, 1.45), clampf(delta * 20.0, 0.0, 1.0))
        if _dizzy:
            _dizzy.visible = false
        visual.rotation = visual.rotation.lerp(Vector3.ZERO, k)
        return

    var hspeed := Vector2(velocity.x, velocity.z).length()
    var grounded := net_on_floor if remote else is_on_floor()
    var target_amp := 0.0
    if grounded and hspeed > 0.2 and not is_stunned():
        target_amp = clampf(hspeed / move_speed, 0.0, 1.4) * 0.6
        _anim_time += delta * (4.0 + hspeed * 1.3)
    _anim_amp = lerpf(_anim_amp, target_amp, clampf(delta * 10.0, 0.0, 1.0))
    _air_blend = lerpf(_air_blend, 0.0 if grounded else 1.0, clampf(delta * 8.0, 0.0, 1.0))
    var s := sin(_anim_time) * _anim_amp

    var la := -s
    var ra := s
    var arm_spread := _air_blend * 0.7
    var lean := 0.0
    var wobble := 0.0
    var crouch := absf(sin(_anim_time)) * 0.06 * _anim_amp
    var jitter := 0.0
    # 허리·팔꿈치·고개 (뛸 땐 팔꿈치를 굽히고 윗몸을 다리와 반대로 살짝 비틈, 서 있을 땐 숨쉬기)
    var bend := -0.12 * _anim_amp                       # 윗몸 숙이기 (음수 = 앞으로)
    var twist := s * 0.35
    var el := 0.25 + 0.9 * _anim_amp - _air_blend * 0.2   # 팔꿈치 (양수 = 앞으로 굽힘)
    var er := el
    var head_x := 0.0
    var breathe := sin(_t * 2.2) * 0.012 * (1.0 - clampf(_anim_amp * 3.0, 0.0, 1.0))

    var vz := 0.0
    var leg_add := 0.0                 # 두 다리를 함께 앞(+)/뒤(-)로 (앉기·눕기)
    _animate_face(k)
    var ankle_l := 0.0
    var ankle_r := 0.0
    if downed:
        # 기절: 배를 깔고 엎드려 (몸 가운데가 제자리), 고개는 들어 앞을 보고, 팔을 번갈아 앞으로 뻗어 끌고 다리는 버둥
        var amt := clampf(hspeed / 1.2, 0.0, 1.0)
        var ph := _t * 5.0 if amt > 0.05 else 0.0
        var cr := sin(ph) * amt
        la = 2.3 + cr * 0.7                # 한 팔은 앞으로 뻗고
        ra = 2.3 - cr * 0.7                # 다른 팔은 당김
        arm_spread = 0.3
        el = 0.35 + maxf(-cr, 0.0) * 0.6
        er = 0.35 + maxf(cr, 0.0) * 0.6
        lean = -1.48                       # 거의 수평으로 엎드림
        bend = 0.22                        # 윗몸을 살짝 들어 올림
        twist = cr * 0.18
        wobble = cr * 0.07                 # 뻗는 쪽으로 몸이 살짝 기욺
        crouch = 0.3
        vz = 0.7                           # 발이 아니라 몸 가운데가 캐릭터 자리에 오게 뒤로
        head_x = 1.0                       # 고개를 들어 앞(기어가는 쪽)을 봄
        s = sin(ph + 1.2) * amt * 0.35
        k = maxf(k, clampf(delta * 8.0, 0.0, 1.0))
    elif feeding and not is_stunned():
        la = 1.25
        ra = 1.25
        el = 0.6
        er = 0.6
        arm_spread = 0.15
        bend = 0.25
        lean = -0.1
        head_x = 0.25
        k = maxf(k, clampf(delta * 12.0, 0.0, 1.0))
    elif gun_pose and not is_stunned():
        # 물총: 두 손으로 가슴 앞에 들고 앞을 겨눔 (오른손은 손잡이, 왼손은 앞쪽을 받침)
        ra = 1.25
        er = 0.55
        la = 1.5
        el = 0.35
        arm_spread = -0.42
        twist = -0.12
        bend = minf(bend, -0.04)
        k = maxf(k, clampf(delta * 14.0, 0.0, 1.0))
    elif aiming and push_anim <= 0.0 and not is_stunned():
        # 조준: 던질 손(오른손)을 머리 뒤로 들고, 왼손은 앞으로 뻗어 겨냥
        la = 1.45
        el = 0.1
        ra = 2.7
        er = 1.5
        arm_spread = 0.25
        twist = -0.25
        bend = -0.05
        lean = 0.0
        k = maxf(k, clampf(delta * 18.0, 0.0, 1.0))
    elif lift_mode > 0:
        # 헬창 3대 측정하기: 바를 든 자세. 들어 올린 정도(lift_p)에 따라 앉았다 일어서기 · 팔 펴기 · 허리 펴기
        var q := 1.0 - clampf(lift_p, 0.0, 1.0)
        var shake_amt := lift_strain * (0.5 + 0.5 * q)
        jitter = sin(_t * 47.0) * 0.022 * shake_amt
        wobble = lift_tilt * 0.12 + sin(_t * 31.0) * 0.02 * shake_amt
        twist = 0.0
        match lift_mode:
            1:
                # 스쿼트: 바를 어깨 뒤에 메고 엉덩이를 내림 (q = 앉은 깊이)
                crouch = -0.42 * q
                leg_add = 1.25 * q
                bend = -0.38 * q
                lean = 0.06 * q
                la = 2.85
                ra = 2.85
                el = 2.2
                er = 2.2
                arm_spread = 0.55
                head_x = -0.15
            2:
                # 벤치프레스: 벤치에 등을 대고 누워 두 팔로 바를 위로 밂 (팔꿈치를 굽혔다 폄)
                lean = 1.5
                crouch = 0.47
                vz = -0.62
                bend = 0.0
                leg_add = -1.15
                la = 1.57
                ra = 1.57
                el = 1.7 * q
                er = 1.7 * q
                arm_spread = -0.12
                head_x = 0.0
            _:
                # 데드리프트: 허리를 숙여 바닥의 바를 잡고 일어섬 (팔은 늘어뜨려 바를 쥠)
                bend = -1.05 * q
                crouch = -0.22 * q
                leg_add = 0.45 * q
                lean = 0.05 * q
                la = 1.05 * q + 0.05
                ra = la
                el = 0.0
                er = 0.0
                arm_spread = -0.12
                head_x = 0.45 * q
        k = maxf(k, clampf(delta * 14.0, 0.0, 1.0))
    elif worry_pose > 0.0:
        # 걱정: 두 손으로 머리를 감싸고 발을 동동
        la = 2.75
        ra = 2.75
        el = 2.3
        er = 2.3
        arm_spread = 0.7
        head_x = 0.2
        bend = -0.12
        wobble = sin(_t * 9.0) * 0.06
        crouch = absf(sin(_t * 9.0)) * 0.04
        k = maxf(k, clampf(delta * 14.0, 0.0, 1.0))
    elif drum_mode:
        el = 0.35
        er = 0.35
        twist = 0.0
        bend = 0.0
        # 북 치기 (뒷북의 달인): drum_l/drum_r 가 1 이면 막 내리친 순간, 0 이면 들고 있는 자세
        # 친 순간 팔을 확 내리고(바로 그 자세로) 천천히 들어 올림 → 빠르게 쳐도 한 번 한 번이 보이게
        drum_l = maxf(drum_l - delta * 5.0, 0.85 if drum_hold_l else 0.0)
        drum_r = maxf(drum_r - delta * 5.0, 0.85 if drum_hold_r else 0.0)
        var hit := maxf(drum_l, drum_r)
        la = lerpf(1.45, 0.15, drum_l)
        ra = lerpf(1.45, 0.15, drum_r)
        arm_spread = -0.1
        crouch = -0.09 * hit
        lean = 0.08 + 0.12 * hit
        k = 1.0 if hit > 0.6 else maxf(k, clampf(delta * 20.0, 0.0, 1.0))
    elif cheer_pose > 0.0:
        # 시상식 환호: 두 팔을 머리 위로 번쩍 들고 번갈아 흔듦 (작게면 가슴 앞에서 박수)
        var w := sin(_t * 9.0)
        if cheer_pose >= 0.75:
            la = 2.95 + w * 0.15
            ra = 2.95 - w * 0.15
            arm_spread = 0.8 + w * 0.2
            el = 0.15
            er = 0.15
            head_x = -0.25
        else:
            var clap := absf(sin(_t * 7.0))
            la = 1.3
            ra = 1.3
            arm_spread = -0.25 + clap * 0.45
            el = 0.9
            er = 0.9
            head_x = -0.1
        lean = -0.05
        bend = 0.05
        twist = sin(_t * 3.0) * 0.15
        k = maxf(k, clampf(delta * 16.0, 0.0, 1.0))
    elif golf_mode:
        # 골프 자세: 공을 앞에 두고 옆으로 서서(칠 쪽 = 왼쪽) 허리를 숙이고 두 손 모아 채를 쥠
        # golf_swing < 0 백스윙(허리·어깨를 오른쪽으로 비틀며 채를 듦), > 0 휘두른 뒤(왼쪽으로 돌아 마무리)
        var sw := golf_swing
        bend = -0.42 + absf(sw) * 0.12
        twist = sw * 1.05
        # 허리를 숙인 만큼(0.42) 팔을 더 들어야 채 끝이 공(앞 0.78) 바닥에 닿는다
        la = 0.9 + absf(sw) * 0.55
        ra = la
        arm_spread = -0.3 - absf(sw) * 0.1
        el = 0.25 + absf(sw) * 0.25
        er = el
        lean = 0.0
        crouch = -0.08
        head_x = 0.35
        k = maxf(k, clampf(delta * 22.0, 0.0, 1.0))
    elif is_stunned():
        la = 2.6 + sin(_t * 18.0) * 0.5
        ra = 2.6 - sin(_t * 18.0) * 0.5
        el = 0.3
        er = 0.3
        arm_spread = 0.5
        wobble = sin(_t * 22.0) * 0.3
        lean = 0.15
        bend = 0.1
        twist = sin(_t * 9.0) * 0.25
    elif push_anim > 0.0:
        la = 1.55
        ra = 1.55
        el = 0.0
        er = 0.0
        arm_spread = 0.0
        lean = -0.35
        bend = -0.15
        twist = 0.0
    elif charging:
        # 돌진 준비: 무릎을 굽혀 웅크리고 윗몸을 숙이며 두 팔을 뒤로 당김, 고개는 앞을 봄 (다 차면 부르르)
        var c := get_charge_ratio()
        la = -0.5 - 0.75 * c
        ra = la
        el = 0.5 + 0.4 * c
        er = el
        arm_spread = 0.15 + 0.15 * c
        bend = -0.25 - 0.3 * c
        lean = 0.05
        crouch = -0.06 - 0.12 * c
        head_x = 0.25 + 0.3 * c
        twist = 0.0
        if c >= 0.999:
            jitter = sin(_t * 60.0) * 0.025

    else:
        # 일반 이동에만 적용해 양손을 쓰는 종목과 별도 포즈를 보존한다.
        var rise := smoothstep(-3.0, 4.0, velocity.y) * _air_blend
        var fall := _air_blend - rise
        var stride := cos(_anim_time) * _anim_amp
        ankle_l = -0.64 * maxf(stride, 0.0) - rise * 0.35
        ankle_r = -0.64 * maxf(-stride, 0.0) - rise * 0.52
        crouch *= _bounce
        wobble = s * 0.1 * _bounce
        bend -= _anim_amp * 0.14 + rise * 0.14
        la += rise * 0.95
        ra -= rise * 0.48
        arm_spread += fall * 0.58
        head_x += rise * 0.24 - fall * 0.2
        s += rise * 0.34 - fall * 0.24

    _ankles[0].rotation.x = lerpf(_ankles[0].rotation.x, ankle_l, k)
    _ankles[1].rotation.x = lerpf(_ankles[1].rotation.x, ankle_r, k)
    if flinch_t > 0.0 and not downed:
        # 움찔: 윗몸·고개가 뒤로 젖혀지고 팔이 들리며 살짝 떨림 (맞은 순간 가장 크게)
        var fk := clampf(flinch_t / 0.22, 0.0, 1.0)
        fk = fk * fk * (3.0 - 2.0 * fk) * flinch_amt
        flinch_t = maxf(flinch_t - delta, 0.0)
        bend += 0.45 * fk
        lean += 0.18 * fk
        wobble += 0.16 * fk
        twist -= 0.22 * fk
        head_x -= 0.18 * fk
        arm_spread += 0.5 * fk
        la += 0.5 * fk
        ra += 0.35 * fk
        jitter += sin(_t * 70.0) * 0.035 * fk
        k = 1.0
    left_leg.rotation.x = s + _air_blend * 0.5 + leg_add
    right_leg.rotation.x = -s - _air_blend * 0.2 + leg_add
    left_arm.rotation.x = lerpf(left_arm.rotation.x, la, k)
    right_arm.rotation.x = lerpf(right_arm.rotation.x, ra, k)
    left_arm.rotation.z = lerpf(left_arm.rotation.z, -arm_spread, k)
    right_arm.rotation.z = lerpf(right_arm.rotation.z, arm_spread, k)
    if _dive_left > 0.0:
        lean = -1.05
    visual.rotation.x = lerpf(visual.rotation.x, lean, k)
    visual.rotation.z = lerpf(visual.rotation.z - _bank, wobble, k)     # _bank 는 _animate_motion 이 따로 더함
    visual.position = Vector3(jitter, crouch, lerpf(visual.position.z, vz, k))
    torso.rotation.x = lerpf(torso.rotation.x, bend, k)
    torso.rotation.y = lerpf(torso.rotation.y, twist, k)
    torso.position.y = WAIST + breathe
    left_fore.rotation.x = lerpf(left_fore.rotation.x, el, k)
    right_fore.rotation.x = lerpf(right_fore.rotation.x, er, k)
    head.rotation.x = lerpf(head.rotation.x, head_x - bend * 0.5, k)
    if _ghost_head:
        _ghost_head.rotation.x = head.rotation.x + torso.rotation.x
    head.rotation.z = lerpf(head.rotation.z, sin(_anim_time * 0.5) * 0.08 * _anim_amp + wobble * 0.6, k)
    _animate_motion(delta, grounded, hspeed)


## 움직임 연출: 착지하면 위아래로 눌렸다 펴지고, 뛰어오르면 살짝 늘어나고, 달리며 방향을 틀면 안쪽으로 기울고, 먼지가 인다
## 모두 visual(겉모습)만 바꾼다 — 위치·속도·충돌·조작은 그대로
func _animate_motion(delta: float, grounded: bool, hspeed: float) -> void:
    var still := golf_mode or drum_mode or lift_mode > 0
    if not grounded:
        _fall_v = minf(_fall_v, velocity.y)
        if _was_grounded and velocity.y > 2.0 and not still:
            _stretch = 1.0
            _puff(false, 0.6)
    elif not _was_grounded:
        var hit := clampf((-_fall_v - 3.0) / 12.0, 0.0, 1.0)      # 낙하 3m/s 이하는 거의 없음, 15m/s 이상이면 최대
        if hit > 0.05 and not still:
            _squash = maxf(_squash, 0.35 + 0.65 * hit)
            _puff(false, 0.4 + 0.6 * hit)
        _fall_v = 0.0
    _was_grounded = grounded
    # 찌그러짐은 빠르게 되돌아오며 살짝 튕김 (감쇠 진동)
    _squash = maxf(_squash - delta * 4.5, 0.0)
    _stretch = maxf(_stretch - delta * 3.0, 0.0)
    var sq := sin(_squash * PI * 0.5) * 0.24 - sin(_squash * PI * 2.0) * 0.03 * _squash
    var st := _stretch * 0.12
    var sy := 1.0 - sq + st
    var sxz := 1.0 + sq * 0.6 - st * 0.45
    if flat_timer > 0.0:
        flat_timer -= delta
        visual.scale = visual.scale.lerp(Vector3(1.55, 0.2, 1.55) * body_scale, clampf(delta * 30.0, 0.0, 1.0))
        if flat_timer <= 0.0:
            _stretch = 1.0
    else:
        visual.scale = Vector3(sxz, sy, sxz) * body_scale
    # 방향 틀 때 안쪽으로 기울기 (빨리 달릴수록 크게)
    var yaw_rate := wrapf(rotation.y - _prev_yaw, -PI, PI) / maxf(delta, 0.001)
    _prev_yaw = rotation.y
    var bank_goal := 0.0
    if grounded and not still:
        bank_goal = clampf(yaw_rate * 0.035 * clampf(hspeed / move_speed, 0.0, 1.2), -0.22, 0.22)
    _bank = lerpf(_bank, bank_goal, clampf(delta * 10.0, 0.0, 1.0))
    visual.rotation.z += _bank
    # 달릴 때 발이 땅에 닿는 순간마다 작은 먼지
    if grounded and hspeed > move_speed * 0.7 and not still:
        var sg := signf(sin(_anim_time))
        if sg != _step_sign:
            _step_sign = sg
            _puff(true, 1.0)
    _update_dizzy(delta)


## 먼지 한 번 (step = 발걸음 작은 먼지)
func _puff(step: bool, strength: float) -> void:
    if DisplayServer.get_name() == "headless" or not is_inside_tree() or not visible:
        return
    if fx_level < (3 if step else 2):
        return
    var p := _dust_step if step else _dust
    if p == null:
        p = _make_dust(step)
        if step:
            _dust_step = p
        else:
            _dust = p
    p.global_position = global_position + Vector3(0, 0.05, 0)
    p.scale_amount_min = (0.5 if step else 0.7) * strength
    p.scale_amount_max = (0.8 if step else 1.2) * strength
    p.restart()


func _make_dust(step: bool) -> CPUParticles3D:
    if _dust_mat == null:
        var m := StandardMaterial3D.new()
        m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        m.vertex_color_use_as_albedo = true
        m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
        m.albedo_color = Color(1, 1, 1)
        # 가운데가 진하고 가장자리로 흐려지는 동그란 점
        var gt := GradientTexture2D.new()
        gt.width = 32
        gt.height = 32
        gt.fill = GradientTexture2D.FILL_RADIAL
        gt.fill_from = Vector2(0.5, 0.5)
        gt.fill_to = Vector2(0.5, 0.0)
        var gg := Gradient.new()
        gg.set_color(0, Color(1, 1, 1, 1))
        gg.set_color(1, Color(1, 1, 1, 0))
        gg.add_point(0.55, Color(1, 1, 1, 0.8))
        gt.gradient = gg
        m.albedo_texture = gt
        _dust_mat = m
    var p := CPUParticles3D.new()
    p.top_level = true
    p.emitting = false
    p.one_shot = true
    p.explosiveness = 1.0
    p.amount = 4 if step else 10
    p.lifetime = 0.35 if step else 0.5
    var q := QuadMesh.new()
    q.size = Vector2(0.3, 0.3)
    q.material = _dust_mat
    p.mesh = q
    p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
    p.emission_ring_axis = Vector3.UP
    p.emission_ring_radius = 0.25
    p.emission_ring_inner_radius = 0.1
    p.emission_ring_height = 0.0
    p.direction = Vector3(0, 0.4, 0)
    p.spread = 90.0
    p.flatness = 0.7
    p.initial_velocity_min = 0.6 if step else 1.2
    p.initial_velocity_max = 1.2 if step else 2.4
    p.gravity = Vector3(0, 0.6, 0)
    p.damping_min = 3.0
    p.damping_max = 4.0
    var c := Curve.new()
    c.add_point(Vector2(0.0, 0.6))
    c.add_point(Vector2(0.3, 1.0))
    c.add_point(Vector2(1.0, 0.0))
    p.scale_amount_curve = c
    var g := Gradient.new()
    g.set_color(0, Color(0.97, 0.95, 0.9, 0.85))
    g.set_color(1, Color(0.97, 0.95, 0.9, 0.0))
    p.color_ramp = g
    add_child(p)
    return p



## 날리기 (발사대·트램펄린·물기둥): v.y 로 솟고 v 의 수평은 땅에 닿을 때까지 유지
func launch(v: Vector3) -> void:
    velocity.y = v.y
    air_carry = Vector3(v.x, 0.0, v.z)
    _air_carry_t = 0.25
    _jump_arc = false
    knock = Vector3.ZERO
    dash_timer = 0.0
    if charging:
        _cancel_charge()


## 물에 맞음 (보기만): 움찔 + 몸이 눌렸다 펴짐. amt 0~1.5 (큰 피해일수록 크게)
func water_hit(amt: float) -> void:
    flinch_t = 0.22
    flinch_amt = clampf(amt, 0.4, 1.5)
    _squash = maxf(_squash, 0.25 + 0.35 * clampf(amt, 0.0, 1.0))


## 맞은 순간: 맞은 쪽(밀린 방향 반대)에서 노란·흰 별이 튄다 (원격 캐릭터는 동기화가 경직 시작 때 부름)
func hit_fx(impulse: Vector3 = Vector3.ZERO) -> void:
    if DisplayServer.get_name() == "headless" or not is_inside_tree() or not visible:
        return
    if _hit_fx == null:
        var p := CPUParticles3D.new()
        p.top_level = true
        p.emitting = false
        p.one_shot = true
        p.explosiveness = 1.0
        p.amount = 12
        p.lifetime = 0.45
        var q := QuadMesh.new()
        q.size = Vector2(0.26, 0.26)
        q.material = _star_material()
        p.mesh = q
        p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
        p.emission_sphere_radius = 0.15
        p.spread = 180.0
        p.initial_velocity_min = 3.0
        p.initial_velocity_max = 5.5
        p.gravity = Vector3(0, -6.0, 0)
        p.damping_min = 4.0
        p.damping_max = 6.0
        p.angle_min = -180.0
        p.angle_max = 180.0
        var c := Curve.new()
        c.add_point(Vector2(0.0, 1.0))
        c.add_point(Vector2(0.6, 0.8))
        c.add_point(Vector2(1.0, 0.0))
        p.scale_amount_curve = c
        var g := Gradient.new()
        g.set_color(0, Color(1.0, 1.0, 0.85, 1.0))
        g.set_color(1, Color(1.0, 0.75, 0.2, 0.0))
        p.color_ramp = g
        add_child(p)
        _hit_fx = p
    var back := Vector3(-impulse.x, 0.0, -impulse.z).normalized() * 0.3
    _hit_fx.global_position = global_position + Vector3(0, 0.9 * body_scale, 0) + back
    _hit_fx.restart()
    const Impact := preload("res://scripts/world/impact.gd")
    Impact.play(game, _hit_fx.global_position, Impact.HIT, body_scale * clampf(0.9 + impulse.length() * 0.045, 0.9, 1.65), fx_level)


## 경직 중 머리 위를 빙글빙글 도는 별 세 개
func _update_dizzy(delta: float) -> void:
    var on := is_stunned() and not dead and not golf_mode
    if not on:
        if _dizzy:
            _dizzy.visible = false
        return
    if DisplayServer.get_name() == "headless":
        return
    if _dizzy == null:
        _dizzy = Node3D.new()
        head.add_child(_dizzy)
        _dizzy.position = Vector3(0, 0.48, 0)
        for i in 3:
            var mi := MeshInstance3D.new()
            var q := QuadMesh.new()
            q.size = Vector2(0.2, 0.2)
            q.material = _star_material()
            mi.mesh = q
            mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            var a := TAU * i / 3.0
            mi.position = Vector3(cos(a) * 0.32, 0.0, sin(a) * 0.32)
            _dizzy.add_child(mi)
    _dizzy.visible = true
    _dizzy.rotation.y += delta * 6.0
    for i in _dizzy.get_child_count():
        var mi: Node3D = _dizzy.get_child(i)
        mi.position.y = sin(_t * 8.0 + i * 2.1) * 0.04


## 별 모양 점 (흰색 → 파티클·정점 색으로 물들임, 경직 별은 노랑)
static func _star_material() -> Material:
    if _star_mat == null:
        var img := Image.create(48, 48, false, Image.FORMAT_RGBA8)
        var pts := PackedVector2Array()
        for i in 10:
            var a := -PI * 0.5 + TAU * i / 10.0
            var r := 22.0 if i % 2 == 0 else 9.5
            pts.append(Vector2(24, 25) + Vector2(cos(a), sin(a)) * r)
        for y in 48:
            for x in 48:
                # 테두리를 부드럽게: 4점 표본
                var hit := 0
                for o: Vector2 in [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.25, 0.75), Vector2(0.75, 0.75)]:
                    if Geometry2D.is_point_in_polygon(Vector2(x, y) + o, pts):
                        hit += 1
                img.set_pixel(x, y, Color(1, 1, 1, hit / 4.0))
        var m := StandardMaterial3D.new()
        m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        m.vertex_color_use_as_albedo = true
        m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
        m.albedo_color = Color(1.0, 0.88, 0.25)
        m.albedo_texture = ImageTexture.create_from_image(img)
        _star_mat = m
    return _star_mat
