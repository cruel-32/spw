extends Control
## 터치 기기(모바일 웹·모바일 앱)용 화면 컨트롤
## - 왼쪽 아래: 이동 스틱 (스틱 기본 자리 근처(STICK_ZONE)를 누르면 그 자리에 스틱이 생김. 그 밖 왼쪽 화면은 시점 회전)
## - 오른쪽 화면 드래그: 시점 회전
## - 오른쪽 아래 버튼: 밀치기(길게 누르면 차징), 점프
## (결과 화면 버튼·관전 버튼은 HUD 가 모든 기기 공용으로 만든다)
## 멀티터치(스틱을 움직이며 동시에 시점 회전·버튼)를 지원한다.
## - 점프·밀치기 버튼을 누른 손가락을 그대로 끌면 시점도 함께 돌아간다
## - 시점 회전량은 손가락별로 직접 기록한 위치 차이로 계산한다.
##   (모바일 웹에서 여러 손가락을 동시에 쓰면 드래그 이벤트의 relative 값이 다른 손가락
##    기준으로 계산돼 크게 튀는 경우가 있어, 그 값을 쓰지 않는다)
## - 스틱·버튼이 아닌 곳에 두 손가락을 대고 벌리면 카메라가 다가가고(확대) 오므리면 멀어진다(축소).
##   두 손가락이 닿아 있는 동안은 시점 회전을 멈춘다 (마우스 휠과 같은 범위)

const UI := preload("res://scripts/ui/ui_kit.gd")
const Settings := preload("res://scripts/core/settings.gd")

const STICK_RADIUS := 80.0
const KNOB_RADIUS := 34.0
const STICK_ZONE := 200.0           ## 스틱 기본 자리에서 이 거리 안을 누를 때만 스틱 (그 밖 왼쪽 화면은 시점 회전)
const DEAD_ZONE := 0.15
const BUTTON_LOOK_SLOP := 10.0      # 버튼 손가락이 이만큼(px) 움직여야 시점 회전 시작 (누를 때 떨림 무시)
const MAX_LOOK_STEP := 90.0         # 한 번의 드래그 이벤트에서 인정하는 최대 이동(px) — 튀는 값 방지

var game: Node
var fighter: Fighter

var _stick_index := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _look_index := -1
var _push_index := -1
var _jump_index := -1
var _aim_index := -1
var _pinch_index := -1              # 시점 손가락과 함께 확대·축소에 쓰는 두 번째 손가락
var _pinch_d0 := 1.0                # 두 손가락을 댄 순간의 거리(px)
var _pinch_len0 := 4.0              # 그때의 카메라 거리
var _free_ms := {}                  # 스틱·시점 손가락 index -> 닿은 시각(ms)
const PINCH_PAIR_MS := 350          # 두 손가락이 이 시간 안에 닿으면 (어디든) 확대·축소로 봄
const PINCH_PAIR_SLOP := 40.0       # 먼저 닿은 손가락이 이만큼(px) 넘게 움직였으면 조작 중으로 봄
var _last_pos := {}                 # 손가락 index -> 마지막 위치
var _press_pos := {}                # 손가락 index -> 누른 위치
var _button_looking := {}           # 버튼 손가락이 시점 회전을 시작했는가


## 터치 컨트롤을 켤지: 휴대폰·태블릿
static func should_enable() -> bool:
    return Fighter.touch_device()


func _ready() -> void:
    set_anchors_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    fighter.touch_mode = true


func _scr() -> Vector2:
    return get_viewport_rect().size


func _push_center() -> Vector2:
    var s := _scr()
    return Vector2(s.x - 120, s.y - 120)


func _jump_center() -> Vector2:
    var s := _scr()
    return Vector2(s.x - 255, s.y - 85)


## 조준 버튼 (게임이 touch_aim_button 을 켠 경우): 왼쪽 이동 스틱 위 (오른쪽에 버튼이 몰리지 않게). 누를 때마다 조준 모드 켜기·끄기
func _has_aim() -> bool:
    return bool(game.get("touch_aim_button")) if game.get("touch_aim_button") != null else false


func _aim_center() -> Vector2:
    var s := _scr()
    return Vector2(150, s.y - 150 - STICK_RADIUS - 74)       # 스틱 기본 자리(150, 아래 150) 바로 위


func _push_radius() -> float:
    return 66.0


func _jump_radius() -> float:
    return 50.0


func _input(event: InputEvent) -> void:
    if fighter == null:
        return
    if event is InputEventScreenTouch:
        var t := event as InputEventScreenTouch
        if t.pressed:
            _on_touch_down(t.index, t.position)
        else:
            _on_touch_up(t.index)
    elif event is InputEventScreenDrag:
        var d := event as InputEventScreenDrag
        var last: Vector2 = _last_pos.get(d.index, d.position)
        _last_pos[d.index] = d.position
        if d.index == _stick_index:
            _stick_pos = d.position
            _update_stick()
        elif _pinch_index != -1 and (d.index == _look_index or d.index == _pinch_index):
            _update_pinch()
        elif d.index == _look_index:
            _look(d.position - last)
        elif d.index == _push_index or d.index == _jump_index:
            # 버튼을 누른 채 끌기 → 시점 회전 (조금 움직인 뒤부터)
            if not _button_looking.get(d.index, false):
                if d.position.distance_to(_press_pos.get(d.index, d.position)) < BUTTON_LOOK_SLOP:
                    return
                _button_looking[d.index] = true
                last = d.position          # 문턱을 넘는 순간 시점이 튀지 않게
            _look(d.position - last)


func _look(delta_px: Vector2) -> void:
    if delta_px.length() > MAX_LOOK_STEP:
        delta_px = delta_px.normalized() * MAX_LOOK_STEP
    fighter.apply_look(delta_px * Settings.touch_sensitivity())


func _on_touch_down(index: int, pos: Vector2) -> void:
    _last_pos[index] = pos
    _press_pos[index] = pos
    _button_looking.erase(index)
    if game.state == PartyGame.State.ENDED:
        return   # 결과 화면에선 버튼(Control)이 처리
    for c in get_tree().get_nodes_in_group("touch_block"):
        if c is Control and (c as Control).is_visible_in_tree() and (c as Control).get_global_rect().grow(8).has_point(pos):
            return   # 화면 위 버튼(소리·나가기 등)을 누른 손가락은 조작에 쓰지 않음
    if pos.distance_to(_push_center()) <= _push_radius() + 12.0:
        _push_index = index
        fighter.touch_push = true
        return
    if _has_aim() and not fighter.dead and pos.distance_to(_aim_center()) <= 46.0 + 12.0:
        _aim_index = index
        fighter.touch_aim = not fighter.touch_aim
        return
    if pos.distance_to(_jump_center()) <= _jump_radius() + 12.0:
        _jump_index = index
        fighter.touch_jump = true
        return
    # 방금(0.35초 안) 버튼 밖에 닿은 손가락이 있으면 → 두 손가락 확대·축소 (스틱 자리에 닿았어도)
    if _pinch_index == -1:
        var first := _recent_free_finger(index)
        if first != -1 and first == _stick_index and _look_index == -1:
            _stick_index = -1            # 스틱으로 잡혔던 첫 손가락을 확대·축소 손가락으로 돌림
            fighter.touch_move = Vector2.ZERO
            _look_index = first
            _begin_pinch(index)
            return
        if first != -1 and first == _look_index:
            _begin_pinch(index)
            return
    _free_ms[index] = Time.get_ticks_msec()
    if _stick_index == -1 and pos.distance_to(_stick_home()) <= STICK_ZONE:
        _stick_index = index
        _stick_origin = pos
        _stick_pos = pos
        _update_stick()
        return
    if _look_index == -1:
        _look_index = index
    elif _pinch_index == -1:
        _begin_pinch(index)


## 두 번째 빈 손가락이 닿음 → 확대·축소 시작 (지금 카메라 거리 기준)
func _begin_pinch(index: int) -> void:
    _pinch_index = index
    _pinch_d0 = maxf(_finger_dist(), 20.0)
    var arm := fighter.spring_arm
    if arm == null:
        return
    if fighter._view_tw and fighter._view_tw.is_valid():
        fighter._view_tw.kill()      # 시점 버튼으로 움직이던 중이면 멈추고 손가락을 따름
    _pinch_len0 = arm.spring_length


func _finger_dist() -> float:
    var a: Vector2 = _last_pos.get(_look_index, Vector2.ZERO)
    var b: Vector2 = _last_pos.get(_pinch_index, Vector2.ZERO)
    return a.distance_to(b)


## 벌린 만큼 다가가고 오므린 만큼 멀어짐 (게임이 정한 cam_min_len~cam_max_len 안에서)
func _update_pinch() -> void:
    var arm := fighter.spring_arm
    if arm == null:
        return
    var d := maxf(_finger_dist(), 1.0)
    arm.spring_length = clampf(_pinch_len0 * _pinch_d0 / d, fighter.cam_min_len, fighter.cam_max_len)


## 방금 버튼 밖(스틱·시점)에 닿고 아직 거의 안 움직인 다른 손가락
func _recent_free_finger(except: int) -> int:
    var now := Time.get_ticks_msec()
    for i in [_stick_index, _look_index]:
        if i == -1 or i == except or not _free_ms.has(i):
            continue
        if now - int(_free_ms[i]) > PINCH_PAIR_MS:
            continue
        var p0: Vector2 = _press_pos.get(i, Vector2.ZERO)
        var p1: Vector2 = _last_pos.get(i, p0)
        if p0.distance_to(p1) <= PINCH_PAIR_SLOP:
            return i
    return -1


func _on_touch_up(index: int) -> void:
    _free_ms.erase(index)
    _last_pos.erase(index)
    _press_pos.erase(index)
    _button_looking.erase(index)
    if index == _stick_index:
        _stick_index = -1
        fighter.touch_move = Vector2.ZERO
    elif index == _look_index:
        # 확대하던 중 시점 손가락을 떼면 남은 손가락이 시점 손가락이 됨
        _look_index = _pinch_index
        _pinch_index = -1
    elif index == _pinch_index:
        _pinch_index = -1
    elif index == _push_index:
        _push_index = -1
        fighter.touch_push = false
    elif index == _jump_index:
        _jump_index = -1
    elif index == _aim_index:
        _aim_index = -1


func _update_stick() -> void:
    var off := _stick_pos - _stick_origin
    if off.length() > STICK_RADIUS:
        off = off.normalized() * STICK_RADIUS
    var v := off / STICK_RADIUS
    fighter.touch_move = v if v.length() > DEAD_ZONE else Vector2.ZERO


func _process(_delta: float) -> void:
    var ended: bool = game.state == PartyGame.State.ENDED
    if ended:
        _stick_index = -1
        _look_index = -1
        _pinch_index = -1
        fighter.touch_move = Vector2.ZERO
        fighter.touch_push = false
    queue_redraw()


## 스틱 기본 자리 (왼쪽 아래). 누르면 누른 곳이 스틱 가운데가 된다
func _stick_home() -> Vector2:
    return Vector2(150, _scr().y - 150)


func _draw() -> void:
    if game.state == PartyGame.State.ENDED or (fighter.dead and not game.get("touch_when_dead")):
        return
    var s := _scr()
    # 이동 스틱 (누르지 않을 땐 기본 위치에 흐리게)
    var origin := _stick_origin if _stick_index != -1 else _stick_home()
    var knob := origin + fighter.touch_move * STICK_RADIUS if _stick_index != -1 else origin
    # 밝은 배경(하늘·바다·흰 바닥)에서도 보이게 어두운 바탕 + 흰 테두리 + 진한 손잡이
    draw_circle(origin, STICK_RADIUS, Color(0.08, 0.1, 0.18, 0.42 if _stick_index != -1 else 0.3))
    draw_arc(origin, STICK_RADIUS, 0, TAU, 48, Color(0.08, 0.1, 0.18, 0.7), 7.0, true)
    draw_arc(origin, STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.85), 3.0, true)
    draw_circle(knob, KNOB_RADIUS + 3.0, Color(0.08, 0.1, 0.18, 0.75))
    draw_circle(knob, KNOB_RADIUS, Color(1, 1, 1, 0.95 if _stick_index != -1 else 0.75))

    # 밀치기 버튼 (차징 게이지 링 포함)
    var pc := _push_center()
    var pushing := _push_index != -1
    var cd_ready := fighter.cooldown_timer <= 0.0
    var push_col := UI.PRIMARY if cd_ready else Color(0.55, 0.58, 0.65)
    push_col.a = 0.95 if pushing else 0.82
    draw_circle(pc, _push_radius(), push_col)
    draw_arc(pc, _push_radius(), 0, TAU, 48, Color(UI.INK, 0.8), 4.0, true)
    if fighter.charging:
        var c := fighter.get_charge_ratio()
        draw_arc(pc, _push_radius() + 7, -PI * 0.5, -PI * 0.5 + TAU * c, 48, UI.YELLOW, 7.0, true)
    elif not cd_ready:
        var f := 1.0 - fighter.cooldown_timer / maxf(fighter.cooldown_total, 0.01)
        draw_arc(pc, _push_radius() + 7, -PI * 0.5, -PI * 0.5 + TAU * f, 48, Color(1, 1, 1, 0.6), 5.0, true)
    _draw_label(pc, String(game.get("touch_push_label")) if game.get("touch_push_label") != null else "밀치기", 22)

    # 조준 버튼 (켜져 있으면 빨갛게)
    if _has_aim():
        var ac := _aim_center()
        var on := fighter.touch_aim
        var acol := Color(0.9, 0.3, 0.3, 0.95) if on else Color(0.22, 0.2, 0.32, 0.82)
        draw_circle(ac, 46.0, acol)
        draw_arc(ac, 46.0, 0, TAU, 40, Color(1, 1, 1, 0.85), 3.0, true)
        draw_arc(ac, 16.0, 0, TAU, 24, Color.WHITE, 3.0, true)
        draw_line(ac + Vector2(-26, 0), ac + Vector2(-10, 0), Color.WHITE, 3.0)
        draw_line(ac + Vector2(10, 0), ac + Vector2(26, 0), Color.WHITE, 3.0)
        draw_line(ac + Vector2(0, -26), ac + Vector2(0, -10), Color.WHITE, 3.0)
        draw_line(ac + Vector2(0, 10), ac + Vector2(0, 26), Color.WHITE, 3.0)
        _draw_label(ac + Vector2(96 if on else 80, 0), "조준 끄기" if on else "조준", 17)      # 오른쪽 옆에 (위는 체력 막대)

    # 점프 버튼
    var jc := _jump_center()
    var jcol := UI.TEAL
    jcol.a = 0.95 if _jump_index != -1 else 0.82
    draw_circle(jc, _jump_radius(), jcol)
    draw_arc(jc, _jump_radius(), 0, TAU, 48, Color(UI.INK, 0.8), 4.0, true)
    _draw_label(jc, String(game.get("touch_jump_label")) if game.get("touch_jump_label") != null else "점프", 20)


func _draw_label(center: Vector2, text: String, size: int) -> void:
    var font: Font = UI.DISPLAY_FONT
    var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
    draw_string(font, center + Vector2(-w * 0.5, size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)
