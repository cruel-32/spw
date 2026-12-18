extends Node3D
## Small Party World — 공용 월드 (경기 씬 scenes/match.tscn 의 루트)
## 하늘·조명·지형·풀·배경 오브젝트를 만든 뒤, 선택된 게임 모듈의 게임 노드(PartyGame)를 올린다.
## 어떤 게임을 할지: 온라인이면 방장이 고른 Net.match_config.game_id, 오프라인이면 offline_game_id

const GameRegistry := preload("res://scripts/core/game_registry.gd")
const Procedural := preload("res://scripts/world/procedural.gd")
const TERRAIN_SCRIPT := preload("res://scripts/world/terrain.gd")
const GRASS_SCRIPT := preload("res://scripts/world/grass.gd")
const Toon := preload("res://scripts/world/toon.gd")
const Settings := preload("res://scripts/core/settings.gd")
const Water := preload("res://scripts/world/water.gd")
const FighterScript := preload("res://scripts/character/fighter.gd")
const SKY_SHADER := preload("res://shaders/sky.gdshader")
const TERRAIN_SHADER := preload("res://shaders/terrain.gdshader")
const GRASS_SHADER := preload("res://shaders/grass.gdshader")

const GRASS_A := Color(0.22, 0.42, 0.13)
const GRASS_B := Color(0.36, 0.53, 0.16)

@export var grass_density := 2.5     # m²당 풀 덩어리 수 (덩어리 = 3가닥). 사양 낮으면 1.0
@export var grass_radius := 90.0     # 풀은 80m 밖에서 안 그려지므로 그 너머는 심지 않음
@export var tree_count := 55
@export var rock_count := 35
@export var arena_half := 18.0       # 대결 구역(사각형) 반폭

const SCENERY_MARGIN := 4.0          # 아레나 바깥 이만큼부터 나무/바위 배치

var terrain: Node
var _trunk_mesh: CylinderMesh
var _leaf_mesh: SphereMesh
var _scenery_groups := {}
var grass_material: ShaderMaterial
var noise_tex: NoiseTexture2D
var rng := RandomNumberGenerator.new()
## 서버가 방마다 경기를 돌릴 때 Net 이 채운다 (비어 있으면 일반 클라이언트/오프라인)
var server_config: Dictionary = {}
## 메뉴 화면 배경으로 쓸 때 (게임 대신 캐릭터들이 아레나를 돌아다니고 카메라가 천천히 돈다)
var menu_mode := false
var _menu_cam: Camera3D
var _menu_fighters: Array = []
var _menu_t := 0.0


# 잔디와 지형이 같은 색을 써야 풀의 표시 거리 경계가 드러나지 않는다.
var _grass_a := GRASS_A
var _grass_b := GRASS_B
var _theme := ""

var _show_ground := true          ## false = 하늘 위 게임: 땅은 충돌·높이만, 풀·나무·바위·유적 없음


func _ready() -> void:
	# 게임마다 경기장 크기가 다를 수 있다 (지형의 평평한 구역·풀·나무 배치가 이 값을 씀)
	if not menu_mode:
		var cfg: Dictionary = server_config if not server_config.is_empty() else Net.match_config
		var m = GameRegistry.get_or_default(String(cfg.get("game_id", offline_game_id)))
		if m != null and float(m.arena_half_for(cfg)) > 0.0:
			arena_half = float(m.arena_half_for(cfg))
		if m != null and not bool(m.show_ground):
			_show_ground = false
		if m != null:
			_theme = m.id
	if not server_config.is_empty():
		# 서버: 보이는 것 없이 판정에 필요한 지형 충돌만
		_build_terrain()
		_start_game()
		return
	# 그래픽 품질 (옵션, 자동이면 웹·모바일 보통 / PC 높음) — 머티리얼·물·효과를 만들기 전에 정해 둔다
	var q := Settings.quality()
	Toon.outline_enabled = q >= 2
	Water.quality = q
	FighterScript.fx_level = q
	# 보통 이하: GPU 부담을 줄이기 위해 풀 밀도를 낮춘다
	if _low_spec():
		grass_density = minf(grass_density, 1.0 if q >= 2 else 0.5)
		grass_radius = minf(grass_radius, 60.0 if q >= 2 else 40.0)
	rng.seed = 20261124
	_setup_input()
	noise_tex = _make_noise_texture(512, 0.012, 3, 7)
	var began := Time.get_ticks_msec()
	match _theme:
		"drum_echo":
			_grass_a = Color(0.12, 0.24, 0.23)
			_grass_b = Color(0.19, 0.36, 0.29)
		"water_battle":
			_grass_a = Color(0.12, 0.37, 0.28)
			_grass_b = Color(0.24, 0.5, 0.34)
		"gym_lift":
			_grass_a = Color(0.34, 0.34, 0.15)
			_grass_b = Color(0.47, 0.45, 0.18)
		"mugunghwa":
			_grass_a = Color(0.28, 0.41, 0.18)
			_grass_b = Color(0.48, 0.57, 0.25)
		"bomber":
			_grass_a = Color(0.14, 0.31, 0.23)
			_grass_b = Color(0.25, 0.45, 0.28)
	_build_environment()
	_build_terrain()
	print("[load] terrain_ms=", Time.get_ticks_msec() - began)
	began = Time.get_ticks_msec()
	if _show_ground:
		_build_grass()
		print("[load] grass_ms=", Time.get_ticks_msec() - began)
	_apply_low_spec()
	if menu_mode:
		_start_menu_showcase()
	else:
		began = Time.get_ticks_msec()
		_start_game()
		print("[load] game_ms=", Time.get_ticks_msec() - began)
	if _show_ground:
		var game_ready_ms := Time.get_ticks_msec()
		for stage: Callable in [_scatter_trees, _scatter_rocks, _build_ruins]:
			await get_tree().process_frame
			if not is_inside_tree() or is_queued_for_deletion():
				return
			began = Time.get_ticks_msec()
			if not menu_mode and stage == _scatter_trees:
				print("[load] game_to_next_frame_ms=", began - game_ready_ms)
			stage.call()
			print("[load] ", stage.get_method(), "_ms=", Time.get_ticks_msec() - began)


# ---------------------------------------------------------------- 입력
func _setup_input() -> void:
	preload("res://scripts/core/settings.gd").ensure()     # 옵션의 키 설정·소리 크기 (저장해 둔 값) 먼저
	_add_key_action(&"move_forward", [KEY_W, KEY_UP])
	_add_key_action(&"move_back", [KEY_S, KEY_DOWN])
	_add_key_action(&"move_left", [KEY_A, KEY_LEFT])
	_add_key_action(&"move_right", [KEY_D, KEY_RIGHT])
	_add_key_action(&"jump", [KEY_SPACE])
	_add_key_action(&"push", [KEY_E])
	_add_key_action(&"restart", [KEY_R])
	if InputMap.action_get_events(&"push").size() < 2:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event(&"push", mb)


func _add_key_action(action: StringName, keys: Array) -> void:
	if InputMap.has_action(action):
		return   # 재시작(씬 리로드) 시 중복 등록 방지
	InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _in_arena_zone(x: float, z: float, margin: float) -> bool:
	return absf(x) < arena_half + margin and absf(z) < arena_half + margin


func _make_noise_texture(px: int, freq: float, octaves: int, seed_value: int) -> NoiseTexture2D:
	# 공용 하늘과 잔디의 고정 노이즈를 경기 전환마다 새로 생성하지 않는다.
	var key := "spw_noise_%d_%d_%d_%d" % [px, roundi(freq * 1000000.0), octaves, seed_value]
	var root := get_tree().root
	if root.has_meta(key):
		return root.get_meta(key)
	var fn := FastNoiseLite.new()
	fn.seed = seed_value
	fn.frequency = freq
	fn.fractal_octaves = octaves
	var tex := NoiseTexture2D.new()
	tex.width = px
	tex.height = px
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = fn
	root.set_meta(key, tex)
	return tex


# ---------------------------------------------------------------- 하늘 / 조명 / 후처리
func _build_environment() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	match _theme:
		"drum_echo", "gym_lift":
			sky_mat.set_shader_parameter("zenith_color", Color("55578d"))
			sky_mat.set_shader_parameter("horizon_color", Color("ffc699"))
			sky_mat.set_shader_parameter("cloud_shade", Color("ac88ab"))
		"obstacle_race", "mini_golf", "water_battle":
			sky_mat.set_shader_parameter("zenith_color", Color("2367bd"))
			sky_mat.set_shader_parameter("horizon_color", Color("a4e3f1"))
			sky_mat.set_shader_parameter("cloud_coverage", 0.55)
	sky_mat.set_shader_parameter("cloud_noise", _make_noise_texture(512, 0.006, 5, 99))

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# Compatibility는 sRGB 공간에서 합산하므로 밝은 면의 여유를 남긴다.
	var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	env.ambient_light_energy = 0.18 if compatibility else 0.34
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if compatibility else Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0

	# 대기 원근: 멀리 있는 산이 푸르게 바래 보이게
	env.fog_enabled = true
	env.fog_light_color = Color(0.70, 0.80, 0.93)
	env.fog_density = 0.0028
	env.fog_aerial_perspective = 0.55
	env.fog_sky_affect = 0.12
	env.fog_height = 2.0
	env.fog_height_density = 0.02

	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.3

	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	env.adjustment_contrast = 1.02

	# Forward+ 전용 효과 (Compatibility 렌더러에선 지원 안 됨)
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		env.ssao_enabled = true
		env.ssao_radius = 1.5
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.006
		env.volumetric_fog_albedo = Color(0.95, 0.97, 1.0)
		env.volumetric_fog_anisotropy = 0.6
		env.volumetric_fog_length = 120.0

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-38.0, -40.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.light_energy = 0.60 if compatibility else 1.0
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 120.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS     # 4구간 → 2구간: 그림자 그리기 절반 (가까운 그림자 선명도는 거의 같음)
	sun.directional_shadow_split_1 = 0.2
	add_child(sun)


# ---------------------------------------------------------------- 지형 / 풀
func _build_terrain() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = TERRAIN_SHADER
	mat.set_shader_parameter("noise_tex", noise_tex)
	mat.set_shader_parameter("grass_a", _grass_a)
	mat.set_shader_parameter("grass_b", _grass_b)
	mat.set_shader_parameter("shade_softness", 0.25)
	mat.set_shader_parameter("rim_strength", 0.0)
	mat.set_shader_parameter("snow_height", 36.0)

	terrain = TERRAIN_SCRIPT.new()
	terrain.name = "Terrain"
	terrain.flat_half = arena_half + 4.0
	# 넓은 경기장(워터그라운드 큰 도시): 둘레 산맥이 경기장 모서리를 덮지 않게 지형을 넓힘
	var need := (arena_half + 4.0) * 1.42 + 8.0 + 56.0 + 16.0
	if need > 128.0:
		terrain.size = int(ceil(need * 2.0 / 64.0)) * 64
	terrain.headless = not server_config.is_empty() or not _show_ground
	add_child(terrain)
	terrain.generate(mat)


func _build_grass() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = GRASS_SHADER
	mat.set_shader_parameter("noise_tex", noise_tex)
	mat.set_shader_parameter("grass_a", _grass_a)
	mat.set_shader_parameter("grass_b", _grass_b)
	mat.set_shader_parameter("tip_color", Color(0.60, 0.70, 0.30))
	mat.set_shader_parameter("rim_strength", 0.0)
	mat.set_shader_parameter("shade_softness", 0.25)

	var grass := GRASS_SCRIPT.new()
	grass.name = "Grass"
	add_child(grass)
	grass.generate(terrain, mat, grass_density, grass_radius, rng, arena_half + 0.5)
	grass_material = mat


# ---------------------------------------------------------------- 나무 / 바위 / 유적 (임시 에셋)
func _ground_point(x: float, z: float) -> Vector3:
	return Vector3(x, terrain.get_height(x, z), z)


func _scatter_trees() -> void:
	_trunk_mesh = CylinderMesh.new()
	_trunk_mesh.top_radius = 0.16
	_trunk_mesh.bottom_radius = 0.30
	_trunk_mesh.height = 3.4
	_leaf_mesh = SphereMesh.new()
	_leaf_mesh.radius = 1.0
	_leaf_mesh.height = 2.0
	_leaf_mesh.radial_segments = 20
	_leaf_mesh.rings = 10
	var trunk_mat := Toon.make(Color(0.42, 0.30, 0.20), {"rim_strength": 0.15})
	var leaf_mats: Array[ShaderMaterial] = [
		Toon.make(Color(0.26, 0.47, 0.17), {"shade_softness": 0.15, "rim_strength": 0.45}),
		Toon.make(Color(0.34, 0.54, 0.19), {"shade_softness": 0.15, "rim_strength": 0.45}),
		Toon.make(Color(0.42, 0.58, 0.20), {"shade_softness": 0.15, "rim_strength": 0.45}),
	]
	var placed := 0
	var tries := 0
	while placed < tree_count and tries < 3000:
		tries += 1
		var span := maxf(100.0, arena_half + 30.0)        # 넓은 경기장이면 그 둘레에
		var x := rng.randf_range(-span, span)
		var z := rng.randf_range(-span, span)
		var d := Vector2(x, z).length()
		if d > span - 5.0 + maxf(arena_half - 70.0, 0.0) * 0.42 or _in_arena_zone(x, z, SCENERY_MARGIN):
			continue
		if terrain.get_slope(x, z) > 0.25 or terrain.get_height(x, z) > 14.0:
			continue
		_make_tree(_ground_point(x, z), rng.randf_range(0.8, 1.4), trunk_mat,
				leaf_mats[rng.randi() % leaf_mats.size()])
		placed += 1
	_flush_scenery()


func _make_tree(pos: Vector3, s: float, trunk_mat: Material, leaf_mat: Material) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.y = rng.randf() * TAU
	add_child(body)

	var trunk_h := 3.4 * s
	var trunk_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), Vector3.UP * (trunk_h * 0.5 - 0.2))
	_add_scenery(_trunk_mesh, trunk_mat, body.transform * trunk_xf)

	var shape := CylinderShape3D.new()
	shape.radius = 0.3 * s
	shape.height = trunk_h
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = trunk_h * 0.5
	body.add_child(col)

	# 잎: 구를 뭉쳐 부드러운 덩어리 실루엣
	var blobs: Array = [[Vector3(0, 3.7, 0), 1.6], [Vector3(0, 4.8, 0.1), 1.1]]
	for i in 5:
		var a := i * TAU / 5.0 + rng.randf() * 0.5
		blobs.append([Vector3(cos(a) * 1.1, 3.3 + rng.randf() * 0.7, sin(a) * 1.1), rng.randf_range(0.9, 1.25)])
	for blob in blobs:
		var r: float = blob[1] * s
		var leaf_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * r), (blob[0] as Vector3) * s)
		_add_scenery(_leaf_mesh, leaf_mat, body.transform * leaf_xf)


func _scatter_rocks() -> void:
	var rock_mats: Array[ShaderMaterial] = [
		Toon.make(Color(0.44, 0.43, 0.45), {"shade_softness": 0.04, "rim_strength": 0.25}),
		Toon.make(Color(0.50, 0.48, 0.45), {"shade_softness": 0.04, "rim_strength": 0.25}),
	]
	var meshes: Array[ArrayMesh] = []
	for i in 4:
		meshes.append(Procedural.make_rock_mesh(100 + i))

	var placed := 0
	var tries := 0
	while placed < rock_count and tries < 3000:
		tries += 1
		var rspan := maxf(105.0, arena_half + 35.0)
		var x := rng.randf_range(-rspan, rspan)
		var z := rng.randf_range(-rspan, rspan)
		if _in_arena_zone(x, z, SCENERY_MARGIN):
			continue
		var s := rng.randf_range(0.5, 2.6)
		var mesh: ArrayMesh = meshes[rng.randi() % meshes.size()]

		var body := StaticBody3D.new()
		body.position = _ground_point(x, z) - Vector3(0, 0.25 * s, 0)
		body.rotation.y = rng.randf() * TAU
		body.scale = Vector3.ONE * s
		add_child(body)

		_add_scenery(mesh, rock_mats[rng.randi() % rock_mats.size()], body.transform)
		var col := CollisionShape3D.new()
		col.shape = mesh.create_convex_shape()
		body.add_child(col)
		placed += 1
	_flush_scenery()


func _build_ruins() -> void:
	var stone := Toon.make(Color(0.60, 0.58, 0.53), {"shade_softness": 0.05, "rim_strength": 0.3})
	var center := _ground_point(36.0, -34.0)

	var base := CylinderMesh.new()
	base.top_radius = 7.0
	base.bottom_radius = 7.4
	base.height = 0.6
	var base_body := StaticBody3D.new()
	base_body.position = center + Vector3(0, 0.1, 0)
	add_child(base_body)
	var bmi := MeshInstance3D.new()
	bmi.mesh = base
	bmi.material_override = stone
	base_body.add_child(bmi)
	var bcol := CollisionShape3D.new()
	bcol.shape = base.create_convex_shape()
	base_body.add_child(bcol)

	var pillar_heights: Array[float] = [5.0, 2.2, 4.6, 1.4, 5.0, 3.1, 0.8]
	for i in pillar_heights.size():
		var a := i * TAU / pillar_heights.size()
		var h := pillar_heights[i]
		var p := center + Vector3(cos(a) * 5.5, 0.4 + h * 0.5, sin(a) * 5.5)
		var pm := CylinderMesh.new()
		pm.top_radius = 0.45
		pm.bottom_radius = 0.5
		pm.height = h
		pm.radial_segments = 12
		var body := StaticBody3D.new()
		body.position = p
		add_child(body)
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.material_override = stone
		body.add_child(mi)
		var shape := CylinderShape3D.new()
		shape.radius = 0.5
		shape.height = h
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)


# ---------------------------------------------------------------- 성능
## 웹(WebGL)·모바일: 그리기 부담을 줄인다
func _low_spec() -> bool:
	return Settings.quality() <= 2


func _apply_low_spec() -> void:
	# 루트 뷰포트와 렌더링 서버 설정은 경기 장면을 바꿔도 유지된다.
	var q := Settings.quality()
	get_viewport().scaling_3d_scale = 0.75 if q == 1 else 1.0
	if q >= 3:
		get_viewport().msaa_3d = ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")
		RenderingServer.directional_soft_shadow_filter_set_quality(ProjectSettings.get_setting(
				"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"))
		return
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if q == 1 else Viewport.MSAA_2X
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		sun.directional_shadow_max_distance = 60.0
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	if q == 1:
		if sun:
			sun.directional_shadow_max_distance = 35.0
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL


## 같은 모양과 재질을 공유하는 배경은 셀별로 함께 그린다. 충돌체는 각 소품의 원래 위치에 둔다.
const BATCH_CELL := 50.0


func _add_scenery(mesh: Mesh, mat: Material, xf: Transform3D) -> void:
	var key := "%d|%d|%d|%d" % [mesh.get_instance_id(), mat.get_instance_id(),
			floori(xf.origin.x / BATCH_CELL), floori(xf.origin.z / BATCH_CELL)]
	if not _scenery_groups.has(key):
		_scenery_groups[key] = {"mesh": mesh, "material": mat, "transforms": []}
	_scenery_groups[key].transforms.append(xf)


func _flush_scenery() -> void:
	for group: Dictionary in _scenery_groups.values():
		var transforms: Array = group.transforms
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = group.mesh
		batch.instance_count = transforms.size()
		for i in transforms.size():
			batch.set_instance_transform(i, transforms[i])
		var visual := MultiMeshInstance3D.new()
		visual.name = "Scenery"
		visual.multimesh = batch
		visual.material_override = group.material
		add_child(visual)
	_scenery_groups.clear()


# ---------------------------------------------------------------- 게임
## 오프라인 연습에서 고른 게임 (메뉴가 경기 씬으로 넘어가기 전에 설정)
static var offline_game_id := ""


func _start_game() -> void:
	var cfg: Dictionary = server_config if not server_config.is_empty() else Net.match_config
	var game_id := String(cfg.get("game_id", offline_game_id))
	var module = GameRegistry.get_or_default(game_id)
	var game: Node3D = module.create_game()
	game.name = "Game"
	game.terrain = terrain
	game.grass_material = grass_material
	game.arena_half = arena_half
	game.online_match = cfg
	if not server_config.is_empty():
		game.net_role = PartyGame.NetRole.SERVER
	elif not cfg.is_empty():
		game.net_role = PartyGame.NetRole.CLIENT
		# 여러 라운드: 다음 라운드가 시작되면 경기 씬을 새로 연다
		Net.game_started.connect(_on_next_round)
	add_child(game)
	if server_config.is_empty():
		preload("res://scripts/world/backdrop.gd").new().build(game, module.id, Settings.quality())


func _on_next_round(_room: Dictionary) -> void:
	var ov = load("res://scripts/ui/loading_overlay.gd")
	ov.show_game(get_tree(), String(Net.match_config.get("game_id", "")))
	await ov.open_and_wait(get_tree(), "다음 라운드 불러오는 중…")
	get_tree().change_scene_to_file("res://scenes/match.tscn")


# ---------------------------------------------------------------- 메뉴 배경
func _start_menu_showcase() -> void:
	_menu_cam = Camera3D.new()
	_menu_cam.fov = 55.0
	_menu_cam.far = 600.0
	add_child(_menu_cam)
	_menu_cam.current = true
	for i in 7:
		var f := Fighter.new()
		f.body_color = Fighter.SLOT_COLORS[i % Fighter.SLOT_COLORS.size()]
		f.look = i
		f.display_name = ""
		var a := i * TAU / 7.0
		var p := Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(3.0, 9.0)
		f.position = _ground_point(p.x, p.z) + Vector3(0, 0.2, 0)
		add_child(f)
		f.name_tag.visible = false
		f.set_meta("wander", Vector3.ZERO)
		f.set_meta("timer", 0.0)
		_menu_fighters.append(f)
	set_process(true)


func _process(delta: float) -> void:
	if not menu_mode or _menu_cam == null:
		return
	_menu_t += delta
	# 카메라: 아레나를 천천히 한 바퀴
	var a := _menu_t * 0.06
	_menu_cam.global_position = Vector3(cos(a) * 15.0, 5.5, sin(a) * 15.0)
	_menu_cam.look_at(Vector3(0, 1.6, 0), Vector3.UP)
	# 캐릭터: 여기저기 걷다 가끔 점프
	for f: Fighter in _menu_fighters:
		var t: float = f.get_meta("timer") - delta
		if t <= 0.0:
			t = rng.randf_range(1.2, 3.5)
			var target := Vector3(rng.randf_range(-9, 9), 0, rng.randf_range(-9, 9))
			f.set_meta("wander", target)
			if rng.randf() < 0.35:
				f.intent_jump = true
		f.set_meta("timer", t)
		var to: Vector3 = f.get_meta("wander") - f.global_position
		to.y = 0.0
		f.intent_move = to.normalized() * 0.55 if to.length() > 1.0 else Vector3.ZERO
