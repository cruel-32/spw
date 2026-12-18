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
    game.set_physics_process(false)
    var f = game.human
    game._hp[f.slot] = 22.0
    game._authority_tick(10.0, game.net_now() + 10.0)
    assert(game._hp[f.slot] == 22.0)
    for old in game.items.keys():
        game._item_remove_node(old)
    game.items.clear()
    game._regen.clear()
    game._spot_t.fill(0.0)
    game.items[9999] = {"k":"g:shotgun", "p":f.global_position, "spot":0, "node":null}
    game._item_show(9999)
    var model = game.items[9999].node
    game._items_tick(game.net_now())
    assert(not game.items.has(9999) and not model.visible and model.is_queued_for_deletion())
    assert(game.my_weapon() == "shotgun" and game.ammo > 0)
    assert(not game._take_item(f, 9999) and game._regen.size() == 1)
    var due: float = game._regen[0]
    game._items_tick(due - 0.01)
    assert(game.items.is_empty())
    game._items_tick(due)
    assert(game.items.size() == 1 and game._regen.is_empty())
    game.items[9998] = {"k":"hp", "p":f.global_position, "spot":1, "node":null}
    assert(game._take_item(f, 9998) and game.my_hp > 22.0)
    for player in root.find_children("*", "AudioStreamPlayer", true, false):
        player.stop()
    OS.delay_msec(150)
    scene.queue_free()
    await process_frame
    await process_frame
    print("Impact match PASS")
    quit()
