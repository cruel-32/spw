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
var survey := false         ## 개발용: 대본 없이 몇 프레임마다 HUD 째로 찍어 장면 살펴보기 → /tmp/tips_survey/<게임>_<n>.jpg


func _initialize() -> void:
    var args := OS.get_cmdline_user_args()
    if not args.is_empty():
        game_id = args[0]
    survey = args.size() > 1 and args[1] == "survey"
    load("res://scripts/world/world.gd").offline_game_id = game_id
    _net().frame_clock = Time.get_ticks_usec() / 1000000.0     # 게임 시계를 프레임에 묶음 (Net.frame_clock)
    m = load("res://scenes/match.tscn").instantiate()
    root.add_child(m)


func _net():
    return load("res://scripts/net/net.gd")


var _fired := {}            ## 이미 찍은 장 번호
var _pending: Array = []    ## [장, 남은 프레임] — 그리기를 켜고 몇 프레임 뒤 찍음
var speed := 1.0            ## 게임 빠르기 (지루한 구간을 건너뛸 때 대본이 올림: 시계·물리 둘 다)


func set_speed(k: float) -> void:
    speed = k
    Engine.time_scale = k


func _process(_d) -> bool:
    frame += 1
    _net().frame_clock += speed / 60.0
    if g == null:
        g = m.get_node_or_null("Game")
        if g:
            g.countdown_time = 4.0 if game_id == "water_battle" else 0.05   # 워터: 카운트다운에 총 고르는 창을 찍음
        return false
    if t0 < 0 and has_method("_pre_" + game_id):
        call("_pre_" + game_id, frame)
    if t0 < 0 and g.is_playing():
        t0 = frame
        for c in g.get_children():
            if c is CanvasLayer:
                c.visible = false
        cam = Camera3D.new()
        cam.fov = 55.0
        if not survey:
            RenderingServer.render_loop_enabled = false
        g.add_child(cam)
        if survey:
            for c in g.get_children():
                if c is CanvasLayer:
                    c.visible = true
            for i in 8:
                shots.append([100 + i, 60 + i * 240])
        else:
            call("_plan_" + game_id)
    if t0 > 0:
        var el := frame - t0
        if has_method("_keep_clear_" + game_id):
            call("_keep_clear_" + game_id, el)
        for e in events:
            if el == int(e[0]):
                (e[1] as Callable).call()
        # 화면 그리기는 찍을 때만 켬 (그리기가 느려 평소엔 꺼 두고 게임만 돌림 → 몇 배 빠름)
        if _pending.size() > 0:
            _pending[1] -= 1
            if _pending[1] <= 0:
                _save(int(_pending[0]))
                _pending = []
                RenderingServer.render_loop_enabled = false
        else:
            for sh in shots:
                # [장, 프레임] 또는 [장, 조건 Callable, 가장 이른 프레임, 늦어도 이 프레임엔 찍기]
                if _fired.has(int(sh[0])) or sh.size() > 4:
                    continue                            # 이미 찍음
                var go := false
                if sh[1] is Callable:
                    go = el >= int(sh[2]) and ((sh[1] as Callable).call() == true or el >= int(sh[3]))
                else:
                    go = el >= int(sh[1]) - 3
                if go:
                    _fired[int(sh[0])] = true
                    _pending = [int(sh[0]), 3]
                    RenderingServer.render_loop_enabled = true
                    break
    if (t0 > 0 and done >= shots.size()) or frame > 20000:
        quit()
    return false


func _save(n: int) -> void:
    var img := root.get_texture().get_image()
    img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
    var dir := "/tmp/tips_survey" if survey else ProjectSettings.globalize_path("res://games/%s/tips" % game_id)
    DirAccess.make_dir_recursive_absolute(dir)
    img.save_jpg(dir + ("/%s_%d.jpg" % [game_id, n] if survey else "/%d.jpg" % n), 0.86)
    print("saved ", game_id, " tip ", n)
    done += 1


# ---------------------------------------------------------------- 도우미
## HUD(화면 글자·버튼) 보이기/숨기기 — 화면 안내가 설명의 일부인 장(점수판·무게·총 고르기 등)은 보이게
func _hud(on: bool) -> void:
    for c in g.get_children():
        if c is CanvasLayer:
            c.visible = on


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


# ================================================================ 대본 공통
func _on(f: int, c: Callable) -> void:
    events.append([f, c])


## 조건이 맞는 첫 프레임에 찍기 (from 프레임부터, 늦어도 until 프레임엔)
func _when(n: int, cond: Callable, from: int, until: int) -> void:
    shots.append([n, cond, from, until])


func _at(n: int, f: int) -> void:
    shots.append([n, f])


## 땅 높이 옆 카메라 (점프 높이가 보이게)
func _jump_cam(h) -> void:
    var f: Vector3 = h.facing()
    var right: Vector3 = f.cross(Vector3.UP).normalized()
    var gp: Vector3 = h.global_position
    _fixed_cam(gp + right * 5.2 + f * 0.8 + Vector3.UP * 0.6, gp + Vector3.UP * 2.0, 55.0)


## 위에서 비스듬히 내려다보기 (사람 중심)
func _high_cam(h, dist := 9.0, height := 8.0) -> void:
    var gp: Vector3 = h.global_position
    var f: Vector3 = h.facing()
    _fixed_cam(gp - f * dist + Vector3.UP * height, gp + f * 2.0, 55.0)


# ================================================================ 뒷북의 달인 (HUD 가 곧 설명 — 모두 HUD 보이게)
func _plan_drum_echo() -> void:
    var Chart = load("res://games/drum_echo/chart.gd")
    _on(1, func():
        _hud(true)
        g.my_diff = 2                                           # 어려움: 피버(노란) 노트가 나오게 (설정 파일은 건드리지 않음)
        g.diffs[g.my_slot] = 2)
    _at(1, 560)                                                 # 목표: 노트가 흐르는 판과 무대
    _on(655, func(): g.press(0))
    _on(658, func(): g.release(0))
    _at(2, 660)                                                 # 둥
    _on(895, func(): g.press(1))
    _on(898, func(): g.release(1))
    _at(3, 900)                                                 # 딱
    _when(4, func():                                            # 피버: 노란(길게 누르는) 노트가 보일 때
        var now: float = g.mix_time()
        for k in g.view_notes:
            for n in g.view_notes[k]:
                if Chart.is_fever(n):
                    var at: float = Chart.note_time(g.turns[k], n)
                    if at > now + 0.4 and at < now + 2.2:       # 판 위에 보이는 동안
                        return true
        return false, 960, 7000)
    _on(1100, func():
        g.cycle_view()
        g.cycle_view())                                         # 시점: 전체 보기
    _at(5, 1200)
    _on(1210, func():
        g.cycle_view())


# ================================================================ 무궁화 꽃이 피었습니다
var _mg_go := true             ## 무궁화: 초록불에만 앞으로 (빨간불엔 멈춰 탈락하지 않게)


func _keep_clear_mugunghwa(_el: int) -> void:
    var h = g.human
    var ph = String(g.phase_at(g.net_now())[0])
    h.touch_move = Vector2(0, -1) if _mg_go and ph == "green" else Vector2.ZERO


func _plan_mugunghwa() -> void:
    var h = _human()
    h.touch_mode = true
    _on(5, func(): _fixed_cam(Vector3(7, 6, 35), Vector3(0, 1, 12)))
    _at(1, 60)                                                  # 목표: 출발선에서 결승선·술래까지
    _on(62, func():
        _player_cam()
        _hud(true))
    _when(2, func():
        var ph = g.phase_at(g.net_now())
        if String(ph[0]) == "green" and int(ph[2]) >= 3 and int(ph[2]) <= 6:
            var hp: Vector3 = h.global_position
            _fixed_cam(hp + Vector3(1.5, 2.4, 4.5), hp + Vector3(0, 1.0, -8.0))
            return true
        return false, 90, 600)   # 초록불: 달리는 중
    _when(3, func():                                            # 빨간불: 돌아본 술래 앞에서 멈춘 사람들
        if String(g.phase_at(g.net_now())[0]) == "red":
            _fixed_cam(Vector3(5, 3.2, -16), Vector3(0, 1.0, 4))
            return true
        return false, 200, 900)
    _on(1, func(): pass)
    _when(4, func():                                            # 이동: 다시 초록불에 걷는 뒷모습
        var ph = g.phase_at(g.net_now())
        if String(ph[0]) == "green":
            _player_cam()
            _hud(false)
            return float(ph[1]) > 0.3 and int(ph[2]) <= 6
        return false, 330, 900)
    _on(1510, func():                                           # 점수: 결승선을 넘는 순간 (점수판 보이게)
        h.global_position = Vector3(h.global_position.x, h.global_position.y, g.FINISH_Z + 1.5)
        _hud(true)
        _player_cam())
    _when(5, func(): g.finished.has(h.slot), 1515, 2400)


# ================================================================ 크레이지 봄버
## 봄버: 사람을 판 가운데 근처 서 있을 수 있는 칸으로 (떨어지거나 구석에 끼어 카메라가 블록 속에 들어가지 않게)
func _bomber_center(h) -> void:
    var b = g.board
    var mid := int(b.w / 2)
    for r in range(0, 4):
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                var c := Vector2i(mid + dx, mid + dy)
                if b.in_bounds(c) and b.standable(c) and not b.pillar(c):
                    var p: Vector3 = b.center(c)
                    h.global_position = Vector3(p.x, g.top_y(c) + 0.05, p.z)
                    h.velocity = Vector3.ZERO
                    return


## 가장 가까운 폭탄에서 먼, 서 있을 수 있는 칸으로
func _bomber_far(h) -> void:
    var b = g.board
    var best := Vector2i(-1, -1)
    var bd := -1.0
    for y in b.w:
        for x in b.w:
            var c := Vector2i(x, y)
            if not b.standable(c) or b.pillar(c):
                continue
            var p: Vector3 = b.center(c)
            var near := INF
            for id in g.bombs:
                near = minf(near, g.bomb_p(g.bombs[id]).distance_to(p))
            var edge := mini(mini(x, y), mini(b.w - 1 - x, b.w - 1 - y))
            var score := minf(near, 12.0) + (3.0 if edge >= 2 else 0.0)
            if score > bd:
                bd = score
                best = c
    if best.x >= 0:
        var p2: Vector3 = b.center(best)
        h.global_position = Vector3(p2.x, g.top_y(best) + 0.05, p2.z)
        h.velocity = Vector3.ZERO


func _plan_bomber() -> void:
    var h = _human()
    h.touch_mode = true
    h.net_invuln = true
    for f in [160, 290, 550, 630]:
        _on(f, func(): _bomber_far(h))
    _on(205, func(): _bomber_far(h))                            # 내 폭탄이 터지기 전에 멀리 (불길에 맞으면 탈락)
    _on(5, func(): _high_cam(h, 14.0, 14.0))
    _at(1, 120)                                                 # 목표: 판 전체
    _on(170, func(): _side_cam(4.6, 2.2))
    _on(180, func(): h.touch_push = true)
    _on(183, func(): h.touch_push = false)
    _on(199, func(): _side_cam(4.6, 2.2))
    _at(2, 200)                                                 # 폭탄 놓기 (발밑)
    _on(300, func(): h.touch_push = true)
    _on(349, func(): _high_cam(h, 4.5, 4.0))
    _at(3, 352)                                                 # 폭탄 던지기: 길게 눌러 떨어질 곳이 보일 때
    _on(353, func(): h.touch_push = false)
    _on(380, func(): _high_cam(h, 7.0, 9.0))
    _when(4, func():                                            # 숨기: 폭발 범위(빨간 칸)가 보일 때
        return g.bombs.size() > 0 if "bombs" in g else true, 380, 520)
    _on(562, func(): h.touch_jump = true)
    _on(576, func(): _side_cam(5.0, 2.6))
    _at(5, 581)                                                 # 점프
    _on(640, func():                                            # 아이템: 가까운 아이템 앞 (능력치 칸 HUD 도)
        _hud(true)
        var best := Vector3.ZERO
        var bd := INF
        for i in g.items:
            var p: Vector3 = g.board.center(g.board.cell(int(i)))
            p.y = g.top_y(g.board.cell(int(i)))
            if p.distance_to(h.global_position) < bd:
                bd = p.distance_to(h.global_position)
                best = p
        if bd < INF:
            _fixed_cam(best + Vector3(3.0, 5.5, 3.6), best + Vector3.UP * 0.3, 50.0)
        else:
            _player_cam())
    _at(6, 660)
    _on(700, func():                                            # 유령: 탈락하면 밖에서 던짐
        h.net_invuln = false
        g._knock_out(h, -1, h.global_position))
    _on(810, func():
        var gh = g.ghosts.get(h.slot, null)
        if gh and gh.node:
            var gp: Vector3 = gh.node.global_position
            _fixed_cam(gp + (gp * Vector3(1, 0, 1)).normalized() * 4.0 + Vector3.UP * 2.0, gp * Vector3(0.6, 1, 0.6), 55.0))
    _at(7, 820)


# ================================================================ 꽈당 레이스
func _plan_obstacle_race() -> void:
    var h = _human()
    h.touch_mode = true
    _on(5, func(): _fixed_cam(h.global_position + Vector3(10, 10, 14), h.global_position + Vector3(0, 0, -12)))
    _at(1, 60)                                                  # 목표: 출발선에서 본 코스
    _on(62, func():
        h.touch_move = Vector2(0, -1)
        _player_cam())
    _on(110, func(): h.touch_jump = true)
    _on(113, func(): _jump_cam(h))
    _at(2, 128)                                                 # 이동·점프
    _on(130, func():
        h.touch_move = Vector2(0, -1)
        _player_cam())
    _on(300, func():                                            # 깃발: 지나간 깃발이 보이게
        if g.checkpoints.size() > 1:
            var cp = g.checkpoints[1]
            h.global_position = Vector3(0, float(cp.y) + 1.0, float(cp.z) + 2.5)
        _player_cam())
    _at(3, 330)
    _on(380, func():
        if g.checkpoints.size() > 1:
            var cp = g.checkpoints[1]
            h.global_position = Vector3(0, float(cp.y) + 1.0, float(cp.z) - 3.0)
        _setup_push(h))
    _on(392, func(): h.touch_push = true)
    _on(398, func(): h.touch_push = false)
    _on(403, func(): _pair_cam())
    _at(4, 404)                                                 # 밀치기
    _on(420, func():                                            # 시간: 1등이 들어온 뒤 남은 시간 (HUD)
        _push_bot = null
        _hud(true)
        h.touch_move = Vector2.ZERO
        h.global_position = Vector3(0, g.finish_y + 1.0, g.finish_z + 7.0)
        var b = _nearest_bot()
        if b:
            b.global_position = Vector3(1.5, g.finish_y + 1.0, g.finish_z + 1.0)
        _player_cam())
    _when(5, func(): g.finished.size() > 0, 440, 700)


## 꽈당 레이스: 이동·점프 장면에서 사람 둘레의 봇을 비키게
func _keep_clear_obstacle_race(el: int) -> void:
    if el < 60 or el > 140:
        return
    var h: Node3D = g.human
    for f in g.fighters:
        if f == h or f.dead:
            continue
        var d: Vector3 = f.global_position - h.global_position
        d.y = 0.0
        if d.length() < 8.0:
            f.global_position += (d.normalized() if d.length() > 0.1 else Vector3.RIGHT) * (8.5 - d.length())


# ================================================================ 또르르 골프 (게임 카메라 그대로, 조준 화살표 등 HUD 보이게)
func _plan_mini_golf() -> void:
    _on(1, func(): _hud(true))
    _on(60, func(): g.overview = true)
    _at(1, 110)                                                 # 목표: 홀 전체
    _on(112, func():
        g.overview = false
        g.aim_yaw += 0.6)
    _at(2, 160)                                                 # 방향
    _on(162, func(): g.loft = 35.0)
    _at(3, 200)                                                 # 각도
    _on(202, func():
        g.loft = 10.0
        g.aim_yaw -= 0.6
        g.begin_charge())
    _at(4, 245)                                                 # 치기: 힘이 차는 중
    _on(246, func(): g.release_charge())
    _on(420, func():                                            # 물·낭떠러지: 옆으로 세게 쳐서 빠뜨림
        g.aim_yaw += PI * 0.5
        g.loft = 0.0
        g.begin_charge())
    _on(520, func(): g.release_charge())
    _when(5, func(): String(g.big_text) != "" and g.net_now() - float(g.big_t) < 1.0, 525, 760)
    _on(800, func(): g.overview = true)
    _at(6, 850)                                                 # 전체 보기
    _on(852, func():
        g.overview = false
        g._zoom = 3.6)
    _at(7, 900)                                                 # 확대


# ================================================================ 워터그라운드
func _pre_water_battle(fr: int) -> void:
    if fr == 40:
        for c in g.get_children():
            if c is CanvasLayer:
                c.visible = true
    if fr == 70:
        _save(2)                                                # 총 고르기 창 (카운트다운)
        g.choose_weapon("rifle" if load("res://games/water_battle/weapons.gd").W.has("rifle") else String(load("res://games/water_battle/weapons.gd").LIST[0]))


func _plan_water_battle() -> void:
    var h = _human()
    h.touch_mode = true
    h.net_invuln = true
    shots.append([2, -1, 0, 0, true])                           # 카운트다운에 이미 찍음
    _on(5, func(): _high_cam(h, 16.0, 16.0))
    _at(1, 60)                                                  # 목표: 도시 경기장
    _on(62, func():
        _hud(true)
        _player_cam()
        h.touch_aim = true)
    _on(95, func(): h.touch_push = true)
    _at(3, 110)                                                 # 조준·쏘기
    _on(112, func():
        h.touch_push = false
        h.touch_aim = false)
    _at(4, 150)                                                 # 총 바꾸기: 오른쪽 아래 총 칸 (HUD)
    _on(160, func():                                            # 아이템: 가까운 아이템 앞
        _hud(false)
        var best = null
        for id in g.items:
            var it = g.items[id]
            if best == null or (it.p as Vector3).distance_to(h.global_position) < (best.p as Vector3).distance_to(h.global_position):
                best = it
        if best:
            _fixed_cam(best.p + Vector3(2.4, 1.8, 2.4), best.p + Vector3.UP * 0.4, 50.0))
    _at(5, 190)
    _on(200, func():                                            # 장치: 발사대·트램펄린 등
        var gd = g.arena.gadgets
        if gd.size() > 0:
            var gp: Vector3 = gd[0].p
            _fixed_cam(gp + Vector3(5, 4, 5), gp, 50.0))
    _at(6, 230)
    _on(240, func():                                            # 맨손: 가까운 봇 밀기
        _setup_push(h))
    _on(252, func(): h.touch_push = true)
    _on(258, func(): h.touch_push = false)
    _on(263, func(): _pair_cam())
    _at(7, 264)


var _lift_frames := 0


# ================================================================ 헬창 3대 측정하기 (HUD 가 곧 설명)
func _plan_gym_lift() -> void:
    _on(1, func():
        _hud(true)
        set_speed(1.0))
    _when(1, func(): g.phase == "setup" and g.lift == 0, 30, 600)              # 목표: 무대와 세 종목
    _when(2, func():                                                           # 무게: 무게 고르기
        if g.phase == "setup":
            g.change_add(5)
            return true
        return false, 100, 700)
    _on(140, func(): set_speed(4.0))
    _when(3, func():                                                           # 버튼: 왼쪽·오른쪽
        if g.phase == "lift":
            set_speed(1.0)
            return true
        return false, 141, 3000)
    _when(4, func():                                                           # 스쿼트: 시작하고 1.5초쯤 (누르면서)
        if g.phase == "lift" and g.lift == 0:
            _lift_frames += 1
            g.press(int(frame / 4) % 2)
            return _lift_frames > 90
        return false, 142, 4000)
    _when(5, func():                                                           # 벤치프레스
        if g.lift == 1 and g.phase == "lift":
            set_speed(1.0)
            return true
        if g.phase != "lift":
            set_speed(4.0)
        return false, 400, 9000)
    _when(6, func():                                                           # 데드리프트: 번갈아 연타
        if g.lift == 2 and g.phase == "lift":
            set_speed(1.0)
            g.press(int(frame / 3) % 2)
            return true
        if g.phase != "lift":
            set_speed(4.0)
        return false, 600, 15000)
    _when(7, func():                                                           # 기회: 결과
        if g.phase == "result":
            set_speed(1.0)
            return true
        return false, 700, 18000)
