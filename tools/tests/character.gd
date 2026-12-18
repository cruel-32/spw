extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/character.gd
func _initialize() -> void:
    create_timer(15).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var fighter = load("res://scripts/character/fighter.gd")
    for i in fighter.HAIR_STYLES.size():
        var f = fighter.new()
        f.look = i
        f.remote = true
        f.process_mode = Node.PROCESS_MODE_DISABLED
        root.add_child(f)
        var origin: Transform3D = f.transform
        f.velocity = Vector3(f.move_speed, 0, 0)
        for j in 12:
            f._animate(1.0 / 60)
        assert(minf(f._ankles[0].rotation.x, f._ankles[1].rotation.x) < -0.01)
        f.net_on_floor = false
        f.velocity = Vector3.UP * 6
        for j in 20:
            f._animate(1.0 / 60)
        var lift: float = f.left_leg.rotation.x
        f.velocity = Vector3.DOWN * 6
        for j in 20:
            f._animate(1.0 / 60)
        assert(lift > f.left_leg.rotation.x + 0.3)
        assert(f.transform == origin and f.velocity == Vector3.DOWN * 6)
        f.net_on_floor = true
        f.velocity = Vector3.ZERO
        f.flinch_t = 0.22
        f._animate(1.0 / 60)
        assert(f._eyes.scale.y < 0.2)
        f._t = 3.7 - f._blink_offset
        for pose in ["drum_mode", "gun_pose", "aiming", "downed"]:
            f.set(pose, true)
            for j in 30:
                f._animate(1.0 / 60)
            assert(f.head.transform.is_finite())
            var expected := 0.16 if pose == "downed" else (0.55 if pose == "aiming" else 1.0)
            assert(is_equal_approx(f._eyes.scale.y, expected))
            f.set(pose, false)
        f.free()
    print("Character PASS ", fighter.HAIR_STYLES.size(), " looks")
    quit()
