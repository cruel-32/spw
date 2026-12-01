extends SceneTree
## 워터그라운드 무기 아이콘 다시 만들기 (개발용, 빌드에서 제외):
##   xvfb-run -a godot --path . --rendering-method gl_compatibility -s tools/render_weapon_icons.gd
## → games/water_battle/icons/<무기>.png (256×128, 배경 투명, 총구가 오른쪽). 모양은 water_game._gun_model 그대로

const WPN := preload("res://games/water_battle/weapons.gd")
var _vp: SubViewport
var _i := 0
var _wait := 0
var _cur: Node3D


func _initialize() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(256, 128)
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.position = Vector3(3, 0, 0)
	cam.rotation = Vector3(0, PI * 0.5, 0)          # +X 쪽에서 -X 를 봄 → 총구(-Z)가 오른쪽
	_vp.add_child(cam)
	cam.current = true
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.9, 0)
	sun.light_energy = 1.2
	_vp.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.7
	_vp.add_child(env)


func _process(_d) -> bool:
	if _cur == null:
		if _i >= WPN.LIST.size():
			print("아이콘 %d개" % WPN.LIST.size())
			quit()
			return false
		var game = load("res://games/water_battle/water_game.gd").new()
		_cur = game._gun_model(WPN.LIST[_i])
		game.free()
		_vp.add_child(_cur)
		_cur.rotation = Vector3(0.12, 0.35, 0)
		# 크기 맞추기: 모든 조각의 상자를 합쳐 가운데로, 가로 폭이 그림의 85% 가 되게
		var box := AABB()
		var first := true
		for c in _cur.get_children():
			if c is MeshInstance3D:
				var b: AABB = _cur.transform * (c.transform * (c as MeshInstance3D).mesh.get_aabb())
				box = b if first else box.merge(b)
				first = false
		var cam: Camera3D = _vp.get_camera_3d()
		var span := maxf(box.size.z, box.size.y * 2.0)
		cam.size = span / 2.0 / 0.85
		cam.position = Vector3(3, box.get_center().y, box.get_center().z)
		_wait = 4
		return false
	_wait -= 1
	if _wait > 0:
		return false
	var img := _vp.get_texture().get_image()
	img.save_png("res://games/water_battle/icons/%s.png" % WPN.LIST[_i])
	_cur.queue_free()
	_cur = null
	_i += 1
	return false
