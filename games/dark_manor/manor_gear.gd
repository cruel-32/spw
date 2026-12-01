extends Node3D
## 깜깜 저택: 캐릭터에 붙는 겉모습 (Fighter.visual 아래, 유령 잠옷이어도 보임 — meta "keep")
## - 들고 있는 아이템 (고른 칸): 물풍선 · 물감총(색) · 손전등 · 회복 사탕 · 헬멧
## - 쓰고 있는 헬멧 (가방에 헬멧이 있으면)
## - 손전등 빛 (켜면 앞 14m · 50도, 빛줄기는 남에게도 보임)
## - 몸에 묻은 물감 무늬 (빨강 X · 파랑 O · 노랑 △ · 초록 □, 가슴·등)

const PAINT_COLORS := [Color(0.95, 0.2, 0.2), Color(0.25, 0.5, 1.0), Color(1.0, 0.85, 0.15), Color(0.3, 0.85, 0.35)]
const PAINT_NAMES := ["빨강 X", "파랑 O", "노랑 △", "초록 □"]

var held_kind := ""
var held_color := 0
var helmet_on := false
var light_on := false
var show_beam := true                   ## 내 캐릭터는 빛줄기를 안 그림 (화면을 가림)
var marks: Array = []                   ## 묻은 물감 색 번호

var _held: Node3D
var _helmet: Node3D
var _light: SpotLight3D
var _beam: MeshInstance3D
var _marks: Node3D
var _mat_cache := {}


func _ready() -> void:
	set_meta(&"keep", true)
	_held = Node3D.new()
	_held.position = Vector3(0.36, 0.95, -0.3)
	add_child(_held)
	_helmet = Node3D.new()
	_helmet.visible = false
	add_child(_helmet)
	var dome := SphereMesh.new()
	dome.radius = 0.44
	dome.height = 0.44
	dome.is_hemisphere = true
	_mi(_helmet, dome, Vector3(0, 1.5, 0), _mat(Color(0.95, 0.75, 0.2)))
	var brim := CylinderMesh.new()
	brim.top_radius = 0.47
	brim.bottom_radius = 0.47
	brim.height = 0.05
	_mi(_helmet, brim, Vector3(0, 1.5, 0), _mat(Color(0.8, 0.55, 0.1)))
	_light = SpotLight3D.new()
	_light.position = Vector3(0.36, 1.0, -0.4)
	_light.spot_range = 14.0
	_light.spot_angle = 25.0
	_light.light_energy = 4.0
	_light.light_color = Color(1.0, 0.95, 0.8)
	_light.visible = false
	add_child(_light)
	# 빛줄기: 남에게도 손전등이 켜진 게 보이게 (흐린 원뿔)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.05
	cone.bottom_radius = 2.2
	cone.height = 5.0
	cone.cap_top = false
	cone.cap_bottom = false
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.albedo_color = Color(1.0, 0.95, 0.7, 0.07)
	_beam = MeshInstance3D.new()
	_beam.mesh = cone
	_beam.material_override = bm
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.position = Vector3(0.36, 1.0, -0.4 - 2.5)
	_beam.rotation = Vector3(PI * 0.5, 0, 0)        # 좁은 쪽이 손, 넓은 쪽이 앞
	_beam.visible = false
	add_child(_beam)
	_marks = Node3D.new()
	add_child(_marks)


func set_held(kind: String, color: int) -> void:
	if kind == held_kind and color == held_color:
		return
	held_kind = kind
	held_color = color
	for c in _held.get_children():
		c.queue_free()
	match kind:
		"balloon":
			var b := _mi(_held, _sphere(0.13), Vector3.ZERO, _mat(Color(0.35, 0.6, 1.0)))
			b.scale = Vector3(1.0, 1.15, 1.0)
		"paint":
			var col: Color = PAINT_COLORS[clampi(color, 0, 3)]
			var body := BoxMesh.new()
			body.size = Vector3(0.1, 0.12, 0.3)
			_mi(_held, body, Vector3.ZERO, _mat(col))
			var grip := BoxMesh.new()
			grip.size = Vector3(0.08, 0.16, 0.08)
			_mi(_held, grip, Vector3(0, -0.12, 0.08), _mat(col.darkened(0.4)))
		"light":
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.05
			cyl.bottom_radius = 0.06
			cyl.height = 0.3
			var l := _mi(_held, cyl, Vector3.ZERO, _mat(Color(0.25, 0.25, 0.3)))
			l.rotation.x = PI * 0.5
		"candy":
			_mi(_held, _sphere(0.08), Vector3.ZERO, _mat(Color(1.0, 0.5, 0.75)))
		"helmet":
			var d := SphereMesh.new()
			d.radius = 0.15
			d.height = 0.15
			d.is_hemisphere = true
			_mi(_held, d, Vector3.ZERO, _mat(Color(0.95, 0.75, 0.2)))


func set_helmet(on: bool) -> void:
	helmet_on = on
	_helmet.visible = on


func set_light(on: bool) -> void:
	light_on = on
	_light.visible = on
	_beam.visible = on and show_beam


func set_marks(cols: Array) -> void:
	marks = cols.duplicate()
	for c in _marks.get_children():
		c.queue_free()
	var i := 0
	for col in cols:
		var ci := clampi(int(col), 0, 3)
		var off := Vector2(-0.12 if i % 2 == 0 else 0.12, 1.0 if i < 2 else 0.74)
		var r := 0.3 + 0.2 * (1.26 - off.y) / 1.2 + 0.03     # 유령 잠옷 겉면 (낮 옷보다 조금 큼)
		for z: float in [-r, r]:                # 가슴 · 등
			_symbol(ci, Vector3(off.x, off.y, z))
		i += 1


func _symbol(ci: int, pos: Vector3) -> void:
	var m := _mat(PAINT_COLORS[ci])
	var root := Node3D.new()
	root.position = pos
	_marks.add_child(root)
	match ci:
		0:          # X
			for a: float in [PI * 0.25, -PI * 0.25]:
				var bar := BoxMesh.new()
				bar.size = Vector3(0.2, 0.05, 0.03)
				var b := _mi(root, bar, Vector3.ZERO, m)
				b.rotation.z = a
		1:          # O
			var t := TorusMesh.new()
			t.inner_radius = 0.06
			t.outer_radius = 0.1
			var o := _mi(root, t, Vector3.ZERO, m)
			o.rotation.x = PI * 0.5
		2:          # △
			var tri := CylinderMesh.new()
			tri.top_radius = 0.1
			tri.bottom_radius = 0.1
			tri.height = 0.03
			tri.radial_segments = 3
			var tr := _mi(root, tri, Vector3.ZERO, m)
			tr.rotation.x = PI * 0.5
		3:          # □
			var sq := BoxMesh.new()
			sq.size = Vector3(0.16, 0.16, 0.03)
			_mi(root, sq, Vector3.ZERO, m)


func _mi(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 12
	s.rings = 6
	return s


func _mat(c: Color) -> Material:
	if _mat_cache.has(c):
		return _mat_cache[c]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c * 0.35                 # 어두운 저녁에도 색이 보이게
	_mat_cache[c] = m
	return m
