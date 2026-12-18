extends SceneTree
# godot --headless --fixed-fps 60 -s tools/tests/backdrop.gd
func _initialize() -> void:
    create_timer(45).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var world = load("res://scripts/world/world.gd")
    var builder = load("res://scripts/world/backdrop.gd")
    var registry = load("res://scripts/core/game_registry.gd")
    for module in registry.all():
        var id: String = module.id
        world.offline_game_id = id
        var scene = load("res://scenes/match.tscn").instantiate()
        root.add_child(scene)
        assert(scene._theme == id)
        var game = scene.get_node("Game")
        var art = game.get_node_or_null("Backdrop")
        assert(art != null)
        art.free()
        var counts := []
        for quality in [1, 2, 3]:
            builder.new().build(game, id, quality)
            art = game.get_node("Backdrop")
            assert(art is MeshInstance3D and art.get_child_count() == 0)
            assert(art.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
            assert(art.mesh.get_surface_count() == 1)
            var vertices = art.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
            if id == "obstacle_race":
                var bounds: AABB = art.get_aabb()
                assert(bounds.position.x < -20 and bounds.end.x > 20)
            for v in vertices:
                assert(v.is_finite())
                if id == "obstacle_race":
                    assert(absf(v.x) > 20)
                if id in ["water_battle", "rock_dodge", "bomber", "gym_lift", "mugunghwa"]:
                    assert(maxf(absf(v.x), absf(v.z)) > game.arena_half)
            counts.append(vertices.size() / 3)
            art.free()
        assert(counts[0] < counts[1] and counts[1] == counts[2])
        print(id, " triangles ", counts)
        scene.queue_free()
        await process_frame
        await process_frame
    print("Backdrop PASS")
    quit()
