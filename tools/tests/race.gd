extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/race.gd
func _initialize() -> void:
    create_timer(45).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var course = load("res://games/obstacle_race/course.gd")
    for i in 1000:
        var ids: Array = course.route(i)
        assert(ids == course.route(i) and ids.size() == 8)
        assert(ids[0] in course.ENTRY and ids.back() in course.FINAL)
        assert(ids.find("fork") in [3, 6])
        for id in ids:
            assert(ids.count(id) == 1 and id in course.KINDS)
    OS.set_environment("RACE_KINDS","fork,sweep")
    load("res://scripts/world/world.gd").offline_game_id = "obstacle_race"
    var scene = load("res://scenes/match.tscn").instantiate()
    root.add_child(scene)
    var game = scene.get_node("Game")
    game.countdown_time = 0.05
    var f = game.human
    for bot in game.fighters:
        if bot != f:
            bot.process_mode = Node.PROCESS_MODE_DISABLED
            bot.collision_layer = 0
    while not game.is_playing():
        await physics_frame
    f.is_human = false
    var fork = game.sections[0]
    # 첫 가속 발판에서 점프를 놓치면 출발 깃발로 돌아와야 한다.
    f.global_position = fork.global_position + Vector3(4.5, 0.05, 0)
    var fell := false
    var returned := false
    for frame in 420:
        f.intent_move = Vector3.ZERO if fell else Vector3.FORWARD
        await physics_frame
        if f.global_position.y < fork.base_y - 9:
            fell = true
            game._local_tick(f, game.net_now(), 1.0 / 60)
            game._local_tick(f, game.net_now() + game.RESPAWN_DELAY + 0.01, 1.0 / 60)
        if fell and f.global_position.z > fork.z0:
            returned = true
            break
    assert(returned and game.cp[f.slot] == 0)
    var times := []
    for fast in [false, true]:
        f.global_position = fork.global_position + Vector3(4.5 if fast else -4.5, 0.05, 0)
        f.velocity = Vector3.ZERO
        f.control_vel = Vector3.ZERO
        var jumps := 0
        var frames := 0
        while fork.z0 - f.global_position.z < fork.length + 1:
            var distance: float = fork.z0 - f.global_position.z
            assert(frames < 660 and f.global_position.y > fork.base_y - 1)
            f.intent_move = Vector3.FORWARD
            if fast and jumps < 3 and distance >= 15.0 + 11.0 * jumps:
                f.intent_jump = true
                jumps += 1
            frames += 1
            await physics_frame
        assert(f.is_on_floor())
        times.append(frames)
    assert(times[1] < times[0] * 0.85)
    f.intent_move = Vector3.ZERO
    f.intent_jump = true
    for i in 20:
        await physics_frame
    f.intent_jump = true
    await physics_frame
    assert(f._dive_left > 0)
    var left: float = f._dive_left
    f.intent_jump = true
    await physics_frame
    assert(f._dive_left < left)
    print("Race PASS: 1000 seeds, safe/fast frames ", times, ", single dive")
    quit()
