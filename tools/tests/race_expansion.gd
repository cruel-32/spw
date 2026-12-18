extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/race_expansion.gd
func _initialize() -> void:
    create_timer(60).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var race = load("res://games/obstacle_race/race_game.gd")
    var path := "user://race_test_%d.cfg" % OS.get_process_id()
    assert(race.clock_text(6099) == "1:00.99")
    assert(race.record_time(path, "practice", 9000) == 9000)
    assert(race.record_time(path, "practice", 9100) == 9000)
    assert(race.record_time(path, "practice", 8955) == 8955)
    assert(race.record_time(path, "online", 9200) == 9200)
    assert(race.record_time(path, "practice") == 8955)
    DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
    OS.set_environment("RACE_KINDS", "slalom,pulse")
    load("res://scripts/world/world.gd").offline_game_id = "obstacle_race"
    var scene = load("res://scenes/match.tscn").instantiate()
    root.add_child(scene)
    var game = scene.get_node("Game")
    assert(game.record_key == "")
    game.countdown_time = 0.05
    var f = game.human
    for bot in game.fighters:
        if bot != f:
            bot.process_mode = Node.PROCESS_MODE_DISABLED
            bot.collision_layer = 0
    while not game.is_playing():
        await physics_frame
    var pulse = game.sections[1]
    for tick in 280:
        pulse.update(tick / 100.0)
        for row in 4:
            assert(pulse.bars[row*2].visible != pulse.bars[row*2+1].visible)
    pulse.update(1.1)
    assert(pulse.warnings[1].visible and pulse.bars[0].visible)
    f.global_position = pulse.global_position + Vector3(3, 0, -8)
    pulse.affect(f, 1.1, 0)
    assert(pulse._cd.is_empty())
    f.global_position = pulse.global_position + Vector3(-3, 1, -8)
    pulse.affect(f, 1.1, 0)
    assert(pulse._cd.is_empty())
    f.global_position.y = pulse.base_y
    pulse.affect(f, 1.1, 0)
    assert(pulse._cd.has(f.slot))
    f.global_position = game.sections[0].global_position + Vector3(0, 0.1, 0)
    f.is_human = false
    var brain = race.BOT_BRAIN.new()
    brain.game = game
    f.add_child(brain)
    brain.speed = 0.9
    brain.aggression = 0.0
    for frame in 2800:
        await physics_frame
        if game.is_finished(f):
            print("Race expansion PASS, finish frame ", frame, " ", game.human_result)
            quit()
            return
    print("Stuck ", f.global_position, " checkpoint ", game.cp[f.slot])
    quit(1)
