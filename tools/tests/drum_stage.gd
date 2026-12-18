extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/drum_stage.gd
func _initialize() -> void:
    create_timer(20).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    load("res://scripts/world/world.gd").offline_game_id = "drum_echo"
    var scene = load("res://scenes/match.tscn").instantiate()
    root.add_child(scene)
    var game = scene.get_node("Game")
    game.warm_done = true
    game.set_physics_process(false)
    game.set_process(false)
    game.t0 = 1.0
    game._lat = 0.0
    game.my_diff = game.Chart.VARIATION
    game.diffs[game.my_slot] = game.my_diff
    var tr = game.turns[0].duplicate(true)
    tr.start = 1.0
    tr.notes = [[0,0,-1], [1000,0,1500,1], [2000,1,2500]]
    tr.accents = [[500,0,-1]]
    tr.bars = 4
    game.turns[0] = tr
    game._announce(0)
    assert(game.view_notes[0] == game._auth[0].notes_by[game.my_slot])
    assert(game.view_notes[0].size() == 4)
    for hit in game._bot_hits:
        assert(hit[3] <= -90.0)
    for ms in [0, 500, 1000, 1100, 1200, 2000]:
        game._mix_clock = 1.0 + ms * 0.001 + load("res://scripts/core/settings.gd").get_f("drum_sync_ms") * 0.001
        if ms == 2000:
            game._flush_rolls(game.heard_time())
            game.press(1)
        else:
            game.press(0)
            assert(game._sfx_pool.back().playing and game._sfx_pool.back().volume_db == 0.0)
            assert(game._rolls.is_empty())
            game.release(0)
    assert(game.combo == 4 and game.view_roll["0:2"] == 3)
    assert(game._rolls.size() == 1 and game._rolls[0].db > -90.0)
    game._mix_clock += 0.5
    game.release(1)
    assert(game._rolls[0].until == 0.0)
    game._update_rolls(3.2, 3.2)
    assert(game._rolls.is_empty())
    assert(game.combo == 5 and game.scores[game.my_slot] > 0)
    assert(game.view_taken[0][-4] == "perfect")
    game._pulse_lights(1.0, 0)
    var bright: Color = game._bulbs.albedo_color
    game._pulse_lights(1.0 + tr.beat * 0.7, 0)
    assert(bright != game._bulbs.albedo_color)
    # 고정 프레임 테스트에서도 오디오 드라이버는 실시간으로 재생한다.
    for player in game._sfx_pool:
        player.stop()
    OS.delay_msec(120)
    scene.queue_free()
    await process_frame
    await process_frame
    print("Drum stage PASS")
    quit()
