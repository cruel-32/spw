extends SceneTree
# 실제 렌더러에서 시상식의 별도 SubViewport와 수명 종료를 검증한다.
func _initialize() -> void:
    create_timer(15).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    assert(DisplayServer.get_name() != "headless")
    var ceremony = load("res://scripts/ui/award_ceremony.gd").new()
    ceremony.awards = [{"place": 1, "name": "Test", "points": 15, "team": ""}]
    root.add_child(ceremony)
    ceremony._events.clear()
    ceremony._gold()
    var pool = ceremony._world.get_node("ImpactPool")
    assert(pool.get_viewport() == ceremony._vp)
    assert(pool._slots.size() == 1 and pool._slots[0].kind == pool.GOLD)
    await RenderingServer.frame_post_draw
    assert(pool.get_child(0).is_visible_in_tree())
    pool._process(0.8)
    assert(not pool.is_processing() and not pool.get_child(0).visible)
    for player in root.find_children("*", "AudioStreamPlayer", true, false):
        player.stop()
    OS.delay_msec(150)
    ceremony.queue_free()
    await process_frame
    await process_frame
    assert(not is_instance_valid(pool))
    print("Award render PASS")
    quit()
