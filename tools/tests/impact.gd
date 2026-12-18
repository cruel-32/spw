extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/impact.gd
func _initialize() -> void:
    create_timer(15).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var effect = load("res://scripts/world/impact.gd")
    assert(load("res://scripts/ui/award_ceremony.gd").can_instantiate())
    for quality in [1, 2, 3]:
        var pool = effect.new()
        root.add_child(pool)
        for i in 40:
            pool.emit_at(Vector3.RIGHT * i, i % 2, 2.0, quality)
        var limit := 3 if quality == 1 else 8
        assert(pool.get_child_count() == limit)
        pool.emit_at(Vector3.UP, effect.GOLD, 2.0, quality)
        assert(pool._slots[0].kind == effect.GOLD)
        assert(pool._shapes.size() == 3)
        pool._process(0.12)
        for node in pool.get_children():
            assert(node.visible and node.scale.x <= 2.0 and node.scale.x > 0.0)
            assert(node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
        pool._process(0.3)
        assert(pool.get_child(0).visible and not pool.get_child(1).visible)
        pool._process(0.4)
        assert(not pool.is_processing())
        pool.emit_at(Vector3.ZERO, effect.BLAST, 3.0, quality)
        assert(pool.is_processing() and pool.get_child_count() == limit)
        assert(pool.get_child(0).material_override.billboard_mode == BaseMaterial3D.BILLBOARD_DISABLED)
        for v in pool.get_child(0).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
            assert(v.length() <= 1.0)
        pool.free()
    var game = load("res://games/water_battle/water_game.gd").new()
    game.on_server_message(["hp", 70, 1, Vector3.RIGHT])
    game.on_server_message(["hp", 32, 1, Vector3.FORWARD])
    assert(game.hp_before_hit == 100 and game.my_hp == 32)
    assert(game.hurt_dir == Vector3.FORWARD)
    game.hurt_t = 0.0
    game.on_server_message(["hp", 22, 1, Vector3.LEFT])
    assert(game.hp_before_hit == 32 and game.my_hp == 22)
    game.free()
    print("Impact PASS")
    quit()
