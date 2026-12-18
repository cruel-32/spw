extends SceneTree
# godot --headless -s tools/tests/terrain_perf.gd
func _initialize() -> void:
    create_timer(30).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var grass_script = load("res://scripts/world/grass.gd")
    var terrain_script = load("res://scripts/world/terrain.gd")
    for half in [18, 76]:
        var terrain = terrain_script.new()
        terrain.flat_half = half + 4.0
        terrain.size = 256 if half == 18 else 448
        root.add_child(terrain)
        var start := Time.get_ticks_usec()
        terrain.generate(null)
        print("terrain ", half, " us ", Time.get_ticks_usec() - start, " height hash ", hash(terrain.heights))
        for quality in [1, 2, 3]:
            OS.set_environment("SPW_QUALITY", str(quality))
            var signature := []
            for trial in 3:
                var rng := RandomNumberGenerator.new()
                rng.seed = 20261124
                var grass = grass_script.new()
                root.add_child(grass)
                var mat := ShaderMaterial.new()
                start = Time.get_ticks_usec()
                grass.generate(terrain, mat, [0.5,1.0,2.5][quality-1], [40,60,90][quality-1], rng, half + 0.5)
                var elapsed := Time.get_ticks_usec() - start
                var count := 0
                var triangles := 0
                for chunk in grass.get_children():
                    var mm: MultiMesh = chunk.multimesh
                    assert(chunk.material_override == mat or mm.mesh.surface_get_material(0) == mat)
                    count += mm.instance_count
                    triangles += mm.instance_count * mm.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3
                var stats := [count, triangles, rng.state]
                if trial == 0:
                    signature = stats
                assert(signature == stats and count > 0)
                print("grass ", half, " ", quality, " ", trial, " us ", elapsed, " ", stats)
                grass.free()
        terrain.free()
    print("Terrain PASS")
    quit()
