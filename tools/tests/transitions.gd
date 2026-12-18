extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/transitions.gd
func _initialize() -> void:
    create_timer(120).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var world = load("res://scripts/world/world.gd")
    var registry = load("res://scripts/core/game_registry.gd")
    var scene_file = load("res://scenes/match.tscn")
    var cases := ["rock_dodge", "rock_dodge", "rock_dodge"]
    for module in registry.all():
        cases.append(module.id)
    var tex: NoiseTexture2D
    for i in cases.size():
        var quality: int = [1, 2, 3][i % 3]
        OS.set_environment("SPW_QUALITY", str(quality))
        world.offline_game_id = cases[i]
        var scene = scene_file.instantiate()
        root.add_child(scene)
        var game = scene.get_node("Game")
        game.warm_done = true
        assert(scene._theme == cases[i])
        assert(is_equal_approx(root.scaling_3d_scale, 0.75 if quality == 1 else 1.0))
        assert(root.msaa_3d == [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][quality-1])
        if tex:
            assert(tex == scene.noise_tex)
        tex = scene.noise_tex
        for frame in 8:
            await process_frame
        for player in root.find_children("*", "AudioStreamPlayer", true, false):
            player.stop()
        game.leave_after_disconnect(0.1)
        if game.human:
            game.human.voice("win", 0.1)
        var scene_ref: WeakRef = weakref(game)
        scene.queue_free()
        await process_frame
        await process_frame
        assert(not is_instance_valid(game) and not is_instance_valid(scene))
        if cases[i] == "water_battle":
            game = null
            load("res://games/water_battle/water_game.gd")._nav_baked(scene_ref, NavigationMesh.new())
        assert(get_nodes_in_group("fighters").is_empty())
        print("released ", cases[i], " quality ", quality, " nodes ", get_node_count())
    for frame in 150:
        await process_frame
    OS.delay_msec(150)
    print("Transitions PASS")
    quit()
