extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/impact_match.gd
func _initialize() -> void:
    create_timer(15).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    load("res://scripts/world/world.gd").offline_game_id = "water_battle"
    var scene = load("res://scenes/match.tscn").instantiate()
    root.add_child(scene)
    var game = scene.get_node("Game")
    game.warm_done = true
    while not game.nav_ready:
        await physics_frame
    assert(game.find_children("*", "NavigationRegion3D", false, false).size() == 1)
    game.on_server_message(["hp", 70, 1, Vector3.RIGHT])
    game.on_server_message(["hp", 32, 1, Vector3.FORWARD])
    assert(game.hp_before_hit == 100 and game.my_hp == 32)
    assert(game.hurt_dir == Vector3.FORWARD)
    game.hurt_t = 0.0
    game.on_server_message(["hp", 22, 1, Vector3.LEFT])
    assert(game.hp_before_hit == 32 and game.my_hp == 22)
    for player in root.find_children("*", "AudioStreamPlayer", true, false):
        player.stop()
    OS.delay_msec(150)
    scene.queue_free()
    await process_frame
    await process_frame
    print("Impact match PASS")
    quit()
