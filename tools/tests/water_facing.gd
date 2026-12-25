extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/water_facing.gd
# 워터: 시점은 늘 자유롭게 돌고, 몸은 움직이거나 쏠 때만 카메라 정면을 봄
var bad := 0

func _initialize() -> void:
    create_timer(60).timeout.connect(func(): quit(1))
    run.call_deferred()

func check(ok: bool, what: String) -> void:
    print("ok   " if ok else "FAIL ", what)
    if not ok:
        bad += 1

func steps(n: int) -> void:
    for i in n:
        await physics_frame

func cam_yaw(f) -> float:
    return f._camera_basis().get_euler().y

func gap(f) -> float:
    return absf(wrapf(f.rotation.y - cam_yaw(f), -PI, PI))

func run() -> void:
    load("res://scripts/world/world.gd").offline_game_id = "water_battle"
    var scene = load("res://scenes/match.tscn").instantiate()
    root.add_child(scene)
    var game = scene.get_node("Game")
    game.warm_done = true
    while not game.nav_ready:
        await physics_frame
    var f = game.human
    while not game.is_playing():
        await physics_frame
    if game.picker_open:
        game.choose_weapon("rifle")
    for b in game.fighters:
        if b != f:
            b.set_physics_process(false)
    await steps(40)
    var body: float = f.rotation.y
    var cam := cam_yaw(f)
    f.apply_look(Vector2(1.8, 0))
    await steps(40)
    check(absf(wrapf(cam_yaw(f) - cam + 1.8, -PI, PI)) < 0.02, "서 있을 때 시점이 돌아감")
    check(absf(wrapf(f.rotation.y - body, -PI, PI)) < 0.02, "서 있을 때 몸은 그대로")
    for act in ["move_back", "move_left", "move_right", "move_forward"]:
        f.apply_look(Vector2(0.9, 0))
        cam = cam_yaw(f)
        Input.action_press(act)
        await steps(40)
        check(f.intent_move.length() > 0.5 and gap(f) < 0.05, act + ": 몸이 앞을 봄")
        check(absf(wrapf(cam_yaw(f) - cam, -PI, PI)) < 0.02, act + ": 시점은 그대로")
        Input.action_release(act)
        await steps(5)
    f.apply_look(Vector2(1.5, 0))
    await steps(20)
    check(gap(f) > 1.0, "멈추면 다시 시점만 돌아감")
    Input.action_press("push")
    await steps(20)
    check(gap(f) < 0.1, "쏘면 앞을 봄")
    Input.action_release("push")
    print("Water facing ", "PASS" if bad == 0 else "FAIL")
    quit(bad)
