extends RefCounted
## 경기장 밖 소품. 정점에 색과 음영을 구워 한 표면으로 제출한다.
## 별도 물리 노드, 게임 난수, 프레임 갱신이 없다.
const CREAM := Color("fff0bb")
const CORAL := Color("ea6965")
const TEAL := Color("4bafb0")
const GOLD := Color("ffbc4f")
const WOOD := Color("774553")
const NAVY := Color("41456b")
var _mesh := SurfaceTool.new()
var _low := false


func build(game: Node3D, id: String, quality: int) -> void:
	_low = quality <= 1
	_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	match id:
		"drum_echo":
			_festival(game.terrain.get_height(0, 0), game.stage_radius())
		"obstacle_race":
			var count := 5 if _low else 10
			for i in count:
				var z := lerpf(game.start_z, game.finish_z, (i + 1.0) / count)
				var x := (28.0 + (i % 3) * 8.0) * (-1 if i % 2 else 1)
				_balloon(Vector3(x, game.course_y + 3 + (i * 7) % 12, z), [CORAL, TEAL, GOLD][i % 3])
		"mini_golf":
			for i in range(-3, 4):
				var p := Vector3(i * 55, game.course_y - 12, -86 - (i % 2) * 9)
				_band(p, 0, 3, 11, 8, CREAM)
				_tower(p + Vector3.UP * 3, CORAL, false)
		"rock_dodge", "water_battle":
			var coast := id == "water_battle"
			var d: float = game.arena_half + (12.0 if coast else 9.0)
			for i in 4:
				var p := Vector3(d * 0.5, 0, -d).rotated(Vector3.UP, i * PI / 2)
				p.y = game.terrain.get_height(p.x, p.z) - 1.0
				_tower(p, CORAL if coast else TEAL, not coast)
		"gym_lift", "mugunghwa", "bomber":
			var accent := {"gym_lift": CORAL, "mugunghwa": Color("ef94b5"), "bomber": TEAL}
			for side in [-1, 1]:
				var z: float = side * (game.arena_half + 3.5)
				var y: float = game.terrain.get_height(0, z)
				_garland(Vector3(-14, y, z), Vector3(14, y, z), accent[id], false)
		_:
			return
	var art := MeshInstance3D.new()
	art.name = "Backdrop"
	art.mesh = _mesh.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	art.material_override = mat
	art.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.add_child(art)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	_mesh.set_color(color)
	for v: Vector3 in [a, b, c, a, c, d]:
		_mesh.add_vertex(v)


# 중심축 둘레의 한 단. 반지름을 달리해 지붕, 갓, 풍선의 곡면을 만든다.
func _band(p: Vector3, lo: float, hi: float, bottom: float, top: float, color: Color, striped := false) -> void:
	var sides := 8 if _low else 12
	for i in sides:
		var angle := TAU * i / sides
		var a := Vector3.RIGHT.rotated(Vector3.UP, angle)
		var b := Vector3.RIGHT.rotated(Vector3.UP, angle + TAU / sides)
		var tint := CREAM if striped and i % 2 else color
		var shade := 0.15 * (1.0 + sin(angle - 0.5))
		_quad(p + a * bottom + Vector3.UP * lo, p + b * bottom + Vector3.UP * lo,
				p + b * top + Vector3.UP * hi, p + a * top + Vector3.UP * hi, tint.darkened(shade))


func _balloon(p: Vector3, color: Color) -> void:
	_band(p, -6, -4.5, 0.8, 1.1, WOOD)
	_band(p, -4.5, -4.2, 1.2, 1.2, GOLD)
	for side in [-1, 1]:
		var a := p + Vector3(side, -4.2, 0)
		_quad(a, a + Vector3.RIGHT * 0.13, a + Vector3(0.13, 2, 0), a + Vector3.UP * 2, WOOD)
	_band(p, -2.6, 1.8, 1.3, 4.3, color, true)
	_band(p, 1.8, 4.5, 4.3, 4.4, color, true)
	_band(p, 4.5, 7, 4.4, 2.8, color, true)
	_band(p, 7, 7.9, 2.8, 0, color, true)


func _tower(p: Vector3, color: Color, mill: bool) -> void:
	_band(p, 0, 5, 3.2, 2.6, CREAM)
	_band(p, 5, 7, 2.6, 2.35, color)
	_band(p, 7, 10, 2.35, 2, CREAM)
	_band(p, 10, 10.5, 2.6, 2.6, NAVY)
	_band(p, 10.5, 12, 1.6, 1.6, GOLD)
	_band(p, 12, 14, 2.5, 0, color)
	if mill:
		var hub := p + Vector3(0, 9, 2.8).rotated(Vector3.UP, atan2(-p.x, -p.z))
		var axis := Vector3(-p.x, 0, -p.z).normalized()
		for i in 4:
			var ray := Vector3.UP.rotated(axis, 0.67 + i * PI / 2)
			var edge := ray.cross(axis)
			_quad(hub - edge * 0.12, hub + edge * 0.12, hub + ray * 6 + edge * 0.12, hub + ray * 6 - edge * 0.12, WOOD)
			_quad(hub + ray * 1.5, hub + ray * 6, hub + ray * 6 + edge * 1.35, hub + ray * 1.5 + edge * 0.45, CORAL)


func _festival(y: float, r: float) -> void:
	for side in [-1, 1]:
		var post := Vector3(side * 1.8, y, -r - 3)
		_garland(post, Vector3(side * (r + 5), y, -r), CORAL, true)


func _garland(a: Vector3, b: Vector3, color: Color, lanterns: bool) -> void:
	var height := 3.4 if lanterns else 5.5
	for end in [a, b]:
		_band(end, -0.5, height, 0.12, 0.08, WOOD)
		_band(end, height, height + 0.22, 0.17, 0.1, GOLD)
	var count := 6 if lanterns else 16
	var last := a + Vector3.UP * height
	for i in range(1, count + 1):
		var u := float(i) / count
		var pos := a.lerp(b, u) + Vector3.UP * (height - sin(PI * u) * 0.65)
		var lip := Vector3.UP * 0.05
		_quad(last, pos, pos + lip, last + lip, WOOD)
		var mid := (last + pos) * 0.5
		var tint: Color = [color, GOLD, TEAL, CREAM][i % 4]
		if lanterns:
			_band(mid, -0.18, 0, 0.34, 0.16, tint)
			_band(mid, -0.64, -0.18, 0.34, 0.34, tint)
			_band(mid, -0.8, -0.64, 0.16, 0.34, tint)
			_band(mid, -0.9, -0.8, 0.15, 0.15, NAVY)
		else:
			_quad(last.lerp(pos, 0.1), last.lerp(pos, 0.9), mid - Vector3.UP, mid - Vector3.UP, tint)
		last = pos
