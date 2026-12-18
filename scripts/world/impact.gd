extends Node3D
## 짧은 충격선과 파동. 같은 경기에서 메시를 공유하고 사용한 슬롯을 재사용한다.
const HIT := 0
const BLAST := 1
const GOLD := 2
const LIFE := [0.24, 0.38, 0.72]
var _shapes := {}
var _slots: Array[Dictionary] = []


static func play(host: Node, point: Vector3, kind: int, radius: float, quality: int) -> void:
	if host == null or not host.is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var pool = host.get_node_or_null("ImpactPool")
	if pool == null:
		pool = new()
		pool.name = "ImpactPool"
		host.add_child(pool)
	pool.emit_at(point, kind, radius, quality)


func emit_at(point: Vector3, kind: int, radius: float, quality: int) -> void:
	var slot := {}
	for item in _slots:
		if not item.node.visible:
			slot = item
			break
	if slot.is_empty():
		if _slots.size() >= (3 if quality <= 1 else 8):
			if kind != GOLD:
				return
			slot = _slots[0]
		else:
			var node := MeshInstance3D.new()
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			node.material_override = mat
			add_child(node)
			slot = {"node": node, "mat": mat}
			_slots.append(slot)
	if not _shapes.has(kind):
		_shapes[kind] = _shape(kind)
	var fx: MeshInstance3D = slot.node
	fx.mesh = _shapes[kind]
	fx.global_position = point
	fx.rotation.x = -PI / 2 if kind == BLAST else 0.0
	var material: StandardMaterial3D = slot.mat
	material.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if kind == BLAST else BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	slot.kind = kind
	slot.age = 0.0
	slot.radius = radius
	fx.visible = true
	_pose(slot, 0.0)
	set_process(true)


func _process(delta: float) -> void:
	var active := false
	for slot in _slots:
		if not slot.node.visible:
			continue
		slot.age += delta
		var t := float(slot.age) / float(LIFE[slot.kind])
		if t >= 1.0:
			slot.node.visible = false
		else:
			_pose(slot, t)
			active = true
	if not active:
		set_process(false)


func _pose(slot: Dictionary, t: float) -> void:
	var k := minf(t * (3.8 if slot.kind == BLAST else 1.5), 1.0)
	var size := 1.0 - 0.76 * (1.0 - k) * (1.0 - k)
	slot.node.scale = Vector3.ONE * float(slot.radius) * size
	slot.mat.albedo_color = Color(1, 1, 1, 1.0 - smoothstep(0.34, 1.0, t))


func _shape(kind: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 16 if kind == GOLD else 10
	var accent := Color("ff8738") if kind == BLAST else Color("ffca37")
	var edge := 0.99 if kind == BLAST else 0.64
	for i in count * 4:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / (count * 4))
		var b := Vector3.RIGHT.rotated(Vector3.BACK, TAU * (i + 1) / (count * 4))
		# 폭발은 실제 반지름 안에만 표시한다. 타격은 가운데를 비워 얼굴이 보인다.
		if kind == BLAST or i % 4 != 3:
			st.set_color(Color("fff6c8") if kind != GOLD else accent)
			var inner := edge - (0.055 if kind == BLAST else 0.036)
			for v in [a * inner, a * edge, b * edge, a * inner, b * edge, b * inner]:
				st.add_vertex(v)
		if i % 4 == 0:
			var tangent := Vector3(-a.y, a.x, 0) * 0.064
			var base := a * (0.93 if kind == BLAST else 0.69)
			var tip := 0.74 if kind == BLAST else (1.0 if i % 8 == 0 else 0.87)
			st.set_color(accent if i % 8 == 0 else Color.WHITE)
			st.add_vertex(base - tangent)
			st.add_vertex(a * tip)
			st.add_vertex(base + tangent)
	return st.commit()
