extends SceneTree
## 개발용: 조작법 슬라이드(game_tips.gd) 장마다 그 설명에 맞는 게임 장면 캡처
##   xvfb-run godot --rendering-method gl_compatibility --resolution 1280x720 --fixed-fps 60 --path . -s tools/render_tips.gd -- rock_dodge
##   → games/<게임>/tips/<장 번호>.jpg (480×270). 조작 표시(키캡·버튼)는 캡처가 아니라 게임이 그 위에 그림 (tips_view.gd)
## 장면 대본: SCRIPTS[게임][장 번호] = { "at": 경기 시작 후 프레임, "cam": 카메라 종류, 하는 일 ... }

const SIZE := Vector2i(480, 270)

var game_id := "rock_dodge"
var m: Node
var g
var frame := 0
var t0 := -1
var cam: Camera3D
var events: Array = []      ## [[경기 시작 후 프레임, Callable]] — 준비·동작
var shots: Array = []       ## [[장 번호, 프레임]] — 찍기
var done := 0


func _initialize() -> void:
    var args := OS.get_cmdline_user_args()
    if not args.is_empty():
        game_id = args[0]
    load("res://scripts/world/world.gd").offline_game_id = game_id
    m = load("res://scenes/match.tscn").instantiate()
    root.add_child(m)


func _process(_d) -> bool:
    frame += 1
    if g == null:
        g = m.get_node_or_null("Game")
        if g:
            g.countdown_time = 0.05
        return false
    if t0 < 0 and g.is_playing():
        t0 = frame
        for c in g.get_children():
            if c is CanvasLayer:
                c.visible = false
        cam = Camera3D.new()
        cam.fov = 55.0
        g.add_child(cam)
        call("_plan_" + game_id)
    if t0 > 0:
        var el := frame - t0
        if has_method("_keep_clear_" + game_id):
            call("_keep_clear_" + game_id, el)
        for e in events:
            if el == int(e[0]):
                (e[1] as Callable).call()
        for sh in shots:
            if el == int(sh[1]):
                _save(int(sh[0]))
    if (t0 > 0 and done >= shots.size()) or frame > 4000:
        quit()
    return false


func _save(n: int) -> void:
    var img := root.get_texture().get_image()
    img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
    var dir := ProjectSettings.globalize_path("res://games/%s/tips" % game_id)
    DirAccess.make_dir_recursive_absolute(dir)
    img.save_jpg(dir + "/%d.jpg" % n, 0.86)
    print("saved ", game_id, " tip ", n)
    done += 1


# ---------------------------------------------------------------- 도우미
func _player_cam() -> void:
    cam.current = false
    var h = g.human
    if h and h.has_node("SpringArm3D/Camera3D"):
        h.get_node("SpringArm3D/Camera3D").current = true


func _fixed_cam(pos: Vector3, look: Vector3, fov := 55.0) -> void:
    cam.fov = fov
    cam.global_position = pos
    cam.look_at(look, Vector3.UP)
    cam.current = true


## 사람 캐릭터 옆에서 비스듬히 (캐릭터를 따라감)
func _side_cam(dist := 4.2, height := 1.6, side := 1.0) -> void:
    var h: Node3D = g.human
    var f: Vector3 = h.facing()
    var right := f.cross(Vector3.UP).normalized() * side
    _fixed_cam(h.global_position + right * dist + f * 1.2 + Vector3.UP * height, h.global_position + Vector3.UP * 0.9, 50.0)


func _human():
    return g.human


func _nearest_bot():
    var best = null
    for f in g.fighters:
        if f != g.human and not f.dead and (best == null or f.global_position.distance_to(g.human.global_position) < best.global_position.distance_to(g.human.global_position)):
            best = f
    return best


# ---------------------------------------------------------------- 돌피하기
func _plan_rock_dodge() -> void:
    var h = _human()
    h.touch_mode = true
    h.net_invuln = true                     # 찍는 동안 돌에 맞아 쓰러지지 않게
    var on := func(f: int, c: Callable): events.append([f, c])
    # 1 목표: 돌이 쏟아지는 경기장 전체
    on.call(200, func(): _fixed_cam(Vector3(0, 15, 15), Vector3(0, 0, -1)))
    shots.append([1, 240])
    on.call(245, func():                    # 회전 막대가 장면을 가리지 않게 치움
        g.sweeper.visible = false
        g.sweeper.process_mode = Node.PROCESS_MODE_DISABLED
        g.sweeper.global_position.y = -50.0)
    # 2 이동: 앞으로 걷는 뒷모습 (플레이어 카메라)
    on.call(250, func():
        h.touch_move = Vector2(0.35, -1.0)
        _player_cam())
    shots.append([2, 290])
    # 3 카메라: 옆으로 돌린 시점
    on.call(292, func():
        h.touch_move = Vector2.ZERO
        h.apply_look(Vector2(1.0, 0.2)))
    shots.append([3, 330])
    # 4 점프: 뛰어오른 순간 옆에서
    on.call(335, func(): h.apply_look(Vector2(-1.0, -0.2)))
    on.call(378, func():                    # 땅 높이에 둔 고정 카메라 → 뛰어오른 높이가 보이게
        var f: Vector3 = h.facing()
        var right: Vector3 = f.cross(Vector3.UP).normalized()
        var gp: Vector3 = h.global_position
        _fixed_cam(gp + right * 5.2 + f * 0.8 + Vector3.UP * 0.6, gp + Vector3.UP * 2.0, 55.0))
    on.call(380, func(): h.touch_jump = true)
    on.call(399, func(): print("jump height ", h.global_position.y))
    shots.append([4, 400])
    # 5 밀치기: 가까운 봇 옆으로 옮겨 밀기
    on.call(440, func(): _setup_push(h))
    on.call(452, func(): h.touch_push = true)
    on.call(458, func():
        h.touch_push = false)
    on.call(463, func(): _pair_cam())
    shots.append([5, 464])
    on.call(470, func(): _push_bot = null)
    # 6 확대: 카메라를 바짝 당긴 모습
    on.call(500, func():
        h.spring_arm.spring_length = 1.7
        _player_cam())
    on.call(520, func(): h.spring_arm.spring_length = 1.7)
    shots.append([6, 530])


var _push_bot = null


## 돌피하기: 찍는 동안(막대를 치운 뒤) 사람 근처·카메라 앞의 돌과 다른 봇을 치워 장면을 가리지 않게
func _keep_clear_rock_dodge(el: int) -> void:
    if el < 246 or el > 540:
        return
    var h: Node3D = g.human
    var cp: Vector3 = root.get_camera_3d().global_position
    for r in g.rocks.duplicate():
        if is_instance_valid(r) and (r.global_position.distance_to(h.global_position) < 5.0 or r.global_position.distance_to(cp) < 6.0):
            g.rocks.erase(r)
            r.queue_free()
    for f in g.fighters:
        if f == h or f == _push_bot or f.dead:
            continue
        var d: Vector3 = f.global_position - h.global_position
        d.y = 0.0
        if d.length() < 6.0:
            var away: Vector3 = d.normalized() if d.length() > 0.1 else Vector3.RIGHT
            f.global_position = Vector3(h.global_position.x, f.global_position.y, h.global_position.z) + away * 9.0


## 사람과 밀린 봇이 둘 다 보이게 옆에서
func _pair_cam() -> void:
    var h: Node3D = g.human
    var mid: Vector3 = h.global_position
    if _push_bot:
        mid = (h.global_position + _push_bot.global_position) * 0.5
    _fixed_cam(mid + Vector3(0, 1.8, 5.0), mid + Vector3.UP * 0.7, 50.0)


func _setup_push(h) -> void:
    var b = _nearest_bot()
    if b == null:
        return
    _push_bot = b
    b.net_invuln = false
    b.set_physics_process(false)            # 봇이 도망가지 않게 잠깐 멈춤
    h.global_position = Vector3(b.global_position.x + 1.3, h.global_position.y, b.global_position.z)
    var to: Vector3 = b.global_position - h.global_position
    h.rotation.y = atan2(-to.x, -to.z)
    _pair_cam()
    var restart := func(): b.set_physics_process(true)
    events.append([frame - t0 + 14, restart])
