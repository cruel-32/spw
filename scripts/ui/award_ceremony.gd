extends Control
## 시상식 — 시리즈(모든 라운드)가 끝나면 시상대 위에 1~3위를 세우고 금·은·동 메달, 꽃가루·폭죽·팡파르로 축하한다
##   팀전: 팀 합계 1~3위 팀마다 MVP(개인 활약이 가장 좋은 사람)가 단에 오르고, 1위 팀 나머지 팀원은 아래에서 환호
##   개인전: 합계 1~3위 (공동 순위면 같은 단에 함께)
## 게임 장면과 섞이지 않게 따로 만든 3D 세계(SubViewport own_world_3d)에서 연출한다
## awards = Series.awards() : [{place, name, key, team, points, look: [외형, 몸 색, 팀 번호], mvp, mates, mate_looks}]
##
## 순서: 시상대 앞에 모두 줄지어 섬 → 3위·2위가 차례로 뛰어올라 메달 → 두구두구… → 1위가 빙글 돌며 뛰어올라
##       금메달 + 팡파르 + 꽃가루 대포 + 폭죽 + 관중 환호 → 모두 만세, 행진곡, 폭죽이 계속 터짐

signal closed

const FighterScript := preload("res://scripts/character/fighter.gd")
const Toon := preload("res://scripts/world/toon.gd")
const Shapes := preload("res://scripts/world/shapes.gd")
const UI := preload("res://scripts/ui/ui_kit.gd")

const STEP_H := [1.7, 1.15, 0.75]          ## 1·2·3위 단 높이
const STEP_X := [0.0, -2.75, 2.75]
const STEP_W := 2.6
const STEP_D := 2.4
const MEDAL := [Color(1.0, 0.72, 0.05), Color(0.72, 0.78, 0.88), Color(0.78, 0.42, 0.16)]
const STEP_COL := [Color(0.96, 0.66, 0.06), Color(0.5, 0.56, 0.68), Color(0.74, 0.4, 0.17)]
const MEDAL_NAME := ["금메달", "은메달", "동메달"]
const FIREWORK_COLS := [Color(1.0, 0.85, 0.2), Color(1.0, 0.35, 0.45), Color(0.4, 0.8, 1.0), Color(0.6, 1.0, 0.5),
	Color(1.0, 0.55, 1.0), Color(1.0, 1.0, 1.0)]

var awards: Array = []
var my_name := ""

var _vp: SubViewport
var _world: Node3D
var _cam: Camera3D
var _cam_pos := Vector3(0, 4.4, 12.5)
var _cam_look := Vector3(0, 1.9, 0)
var _cam_goal_pos := Vector3(0, 4.4, 12.5)
var _cam_goal_look := Vector3(0, 1.9, 0)
var _orbit := false
var _t := 0.0
var _events: Array = []                     ## [시각, Callable] (시각 순)
var _puppets: Array = []                    ## {f, step, home, jump: {t0, from, to, dur, spin}, hop_at}
var _spots: Array = []                      ## [SpotLight3D, 기준 x]
var _bulbs: Array = []                      ## 반짝이 전구 [MeshInstance3D]
var _bulb_mats: Array = []
var _confetti: CPUParticles3D
var _cards := {}                            ## 단 번호 -> 카드 (2D)
var _card_row: HBoxContainer
var _title: Label
var _sub: Label
var _btn: Button
var _fade: ColorRect
var _finale := false
var _next_fw := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rng.seed = 7
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.audio_listener_enable_3d = true
	_vp.msaa_3d = Viewport.MSAA_2X
	box.add_child(_vp)
	_world = Node3D.new()
	_vp.add_child(_world)
	_build_stage()
	_build_people()
	_build_overlay()
	_plan()


# ================================================================ 무대
func _mat(c: Color, rim: float = 0.3) -> Material:
	return Toon.make(c, {"rim_strength": rim})


func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _label3d(text: String, size: int, pos: Vector3, col: Color, parent: Node3D = null) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UI.DISPLAY_FONT
	l.font_size = size
	l.outline_size = maxi(size / 6, 6)
	l.modulate = col
	l.outline_modulate = UI.INK
	l.pixel_size = 0.01
	l.position = pos
	(parent if parent else _world).add_child(l)
	return l


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.09, 0.08, 0.22)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.72, 0.95)
	e.ambient_light_energy = 0.45
	e.glow_enabled = true
	e.glow_intensity = 0.45
	e.glow_hdr_threshold = 1.2
	env.environment = e
	_world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -25, 0)
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	_world.add_child(sun)
	# 스포트라이트 셋 (단마다), 1위가 가장 밝게 — 시상 전엔 어둡게
	for i in 3:
		var sp := SpotLight3D.new()
		sp.position = Vector3(STEP_X[i], 9.0, 4.0)
		sp.spot_range = 16.0
		sp.spot_angle = 16.0 if i == 0 else 13.0
		sp.light_energy = 0.0
		sp.light_color = Color(1.0, 0.92, 0.7) if i == 0 else Color(0.9, 0.95, 1.0)
		sp.shadow_enabled = false
		_world.add_child(sp)
		sp.look_at_from_position(sp.position, Vector3(STEP_X[i], STEP_H[i], 0), Vector3.UP)
		_spots.append([sp, STEP_X[i]])
	# 무대 바닥: 붉은 원형 무대 + 금색 테두리, 앞으로 레드 카펫
	var disc := CylinderMesh.new()
	disc.top_radius = 9.5
	disc.bottom_radius = 9.8
	disc.height = 0.4
	disc.radial_segments = 48
	_mesh(_world, disc, Vector3(0, -0.2, 0), _mat(Color(0.55, 0.1, 0.18)))
	var ring := CylinderMesh.new()
	ring.top_radius = 9.9
	ring.bottom_radius = 10.1
	ring.height = 0.36
	ring.radial_segments = 48
	_mesh(_world, ring, Vector3(0, -0.24, 0), _mat(Color(1.0, 0.78, 0.25), 0.6))
	_mesh(_world, Shapes.rounded_box(Vector3(3.2, 0.06, 9.0)), Vector3(0, 0.02, 5.5), _mat(Color(0.82, 0.12, 0.16)))
	var under := PlaneMesh.new()
	under.size = Vector2(200, 200)
	_mesh(_world, under, Vector3(0, -0.45, 0), _mat(Color(0.14, 0.12, 0.3), 0.0))
	# 시상대 세 단 (앞면에 1·2·3)
	for i in 3:
		var h: float = STEP_H[i]
		_mesh(_world, Shapes.rounded_box(Vector3(STEP_W, h, STEP_D)), Vector3(STEP_X[i], h * 0.5, 0), _mat(STEP_COL[i], 0.55))
		_mesh(_world, Shapes.rounded_box(Vector3(STEP_W + 0.12, 0.1, STEP_D + 0.12)), Vector3(STEP_X[i], h, 0), _mat(STEP_COL[i].lightened(0.3), 0.4))
		var num := _label3d(str(i + 1), 150, Vector3(STEP_X[i], h * 0.5, STEP_D * 0.5 + 0.02), Color(1, 1, 1))
		num.outline_size = 22
	# 뒤 배경판: 커튼 + 금 테두리 + 'CHAMPIONS'
	_mesh(_world, Shapes.rounded_box(Vector3(13.0, 7.5, 0.4)), Vector3(0, 3.75, -3.2), _mat(Color(0.42, 0.1, 0.42), 0.2))
	for k in 9:
		_mesh(_world, Shapes.rounded_box(Vector3(0.18, 7.1, 0.2)), Vector3(-5.6 + k * 1.4, 3.75, -2.95), _mat(Color(0.5, 0.14, 0.5), 0.2))
	_mesh(_world, Shapes.rounded_box(Vector3(13.4, 0.35, 0.6)), Vector3(0, 7.55, -3.1), _mat(Color(1.0, 0.78, 0.25), 0.6))
	for sx in [-1.0, 1.0]:
		_mesh(_world, Shapes.rounded_box(Vector3(0.45, 7.6, 0.6)), Vector3(sx * 6.7, 3.8, -3.1), _mat(Color(1.0, 0.78, 0.25), 0.6))
	var ttl := _label3d("CHAMPIONS", 190, Vector3(0, 6.1, -2.9), Color(1.0, 0.86, 0.3))
	ttl.outline_size = 28
	for sx in [-1.0, 1.0]:
		_trophy(Vector3(sx * 5.1, 2.6, -2.6), 0.95)
	# 반짝이 전구 (배경판 둘레) — 번갈아 깜빡
	for c in FIREWORK_COLS:
		_bulb_mats.append(_glow_mat(c * 1.6))
	var bulb := SphereMesh.new()
	bulb.radius = 0.09
	bulb.height = 0.18
	var n := 0
	for k in 27:
		var p := Vector3(-6.5 + k * 0.5, 7.85, -2.75)
		_bulbs.append(_mesh(_world, bulb, p, _bulb_mats[n % _bulb_mats.size()]))
		n += 1
	for k in 15:
		for sx in [-1.0, 1.0]:
			_bulbs.append(_mesh(_world, bulb, Vector3(sx * 7.05, 0.4 + k * 0.5, -2.75), _bulb_mats[n % _bulb_mats.size()]))
			n += 1
	# 꽃가루 (처음엔 멈춤)
	_confetti = _make_confetti()
	_world.add_child(_confetti)
	_confetti.position = Vector3(0, 10.0, 0.5)
	_cam = Camera3D.new()
	_cam.fov = 50
	_cam.current = true
	_world.add_child(_cam)
	_cam.look_at_from_position(_cam_pos, _cam_look, Vector3.UP)


## 금 트로피 (배경판 앞)
func _trophy(pos: Vector3, s: float) -> void:
	var gold := _mat(Color(1.0, 0.78, 0.15), 0.8)
	var root := Node3D.new()
	root.position = pos
	root.scale = Vector3.ONE * s
	_world.add_child(root)
	_mesh(root, Shapes.rounded_box(Vector3(0.9, 0.25, 0.9)), Vector3(0, -1.0, 0), _mat(Color(0.3, 0.2, 0.35)))
	var stem := CylinderMesh.new()
	stem.top_radius = 0.08
	stem.bottom_radius = 0.22
	stem.height = 0.5
	_mesh(root, stem, Vector3(0, -0.65, 0), gold)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.48
	cup.bottom_radius = 0.12
	cup.height = 0.75
	cup.radial_segments = 24
	_mesh(root, cup, Vector3(0, 0.0, 0), gold)
	var handle := TorusMesh.new()
	handle.inner_radius = 0.14
	handle.outer_radius = 0.22
	for sx in [-1.0, 1.0]:
		var h := _mesh(root, handle, Vector3(sx * 0.48, 0.08, 0), gold)
		h.rotation.x = PI * 0.5
	var star := _label3d("★", 70, Vector3(0, 0.0, 0.33), Color(1, 1, 1), root)
	star.pixel_size = 0.006


# ================================================================ 사람
func _step_of(place: int) -> int:
	return clampi(place, 1, 3) - 1


func _puppet(look: Array, name_: String, pos: Vector3) -> Fighter:
	var f: Fighter = FighterScript.new()
	f.remote = true
	f.net_on_floor = true
	f.is_human = false
	f.display_name = name_
	if look.size() >= 3:
		f.look = int(look[0])
		f.body_color = Color.html(String(look[1]))
		f.team = int(look[2])
	else:
		var h := absi(name_.hash())
		f.look = h % 12
		f.body_color = FighterScript.SLOT_COLORS[h % FighterScript.SLOT_COLORS.size()]
	_world.add_child(f)
	f.position = pos
	f.rotation.y = PI                 # 얼굴(-Z)이 카메라(+Z) 쪽으로
	return f


func _build_people() -> void:
	# 같은 단에 여럿(공동 순위)이면 나란히
	var per_step := {}
	for a in awards:
		var st := _step_of(int(a.place))
		per_step[st] = int(per_step.get(st, 0)) + 1
	var used := {}
	for a in awards:
		var st := _step_of(int(a.place))
		var cnt: int = per_step[st]
		var idx: int = used.get(st, 0)
		used[st] = idx + 1
		var dx := (idx - (cnt - 1) * 0.5) * minf(1.1, STEP_W / cnt)
		var home := Vector3(STEP_X[st] + dx, STEP_H[st], 0.1)
		# 기다리는 자리: 1위는 시상대 뒤에 숨어 있다가 짠 하고, 2·3위는 무대 앞 양쪽 모서리
		var wait := Vector3(dx, 0.0, -2.1) if st == 0 else Vector3(signf(STEP_X[st]) * 5.0 + dx, 0.0, 2.3)
		var f := _puppet(a.get("look", []), String(a.name), wait)
		_puppets.append({"f": f, "step": st, "home": home, "a": a, "jump": {}, "hop_at": 0.0, "on": false})
	# 팀전: 1위 팀의 나머지 팀원들 — 단 아래 양옆에 서서 응원
	for a in awards:
		if int(a.place) != 1 or not bool(a.get("mvp", false)):
			continue
		var mates: Array = a.get("mates", [])
		var ml: Array = a.get("mate_looks", [])
		for k in mates.size():
			var side := -1.0 if k % 2 == 0 else 1.0
			var x := side * (6.4 + (k / 2) * 0.9)
			var f := _puppet(ml[k] if k < ml.size() and ml[k] is Array else [], String(mates[k]), Vector3(x, 0, 0.6 + (k / 2) * 0.9))
			f.rotation.y = PI + side * 0.35
			_puppets.append({"f": f, "step": -1, "home": f.position, "a": {}, "jump": {}, "hop_at": 0.0, "on": false, "mate": true})
		break


# ================================================================ 2D 글자·카드
func _build_overlay() -> void:
	var top := UI.vbox(2)
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.position.y = 22
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	_title = UI.title("시상식", 60, Color(1.0, 0.85, 0.3))
	UI.outline(_title, 12)
	top.add_child(_title)
	var team_mode := false
	for a in awards:
		team_mode = team_mode or bool(a.get("mvp", false))
	_sub = UI.title("팀 MVP 시상" if team_mode else "최종 순위", 26, Color(1, 1, 1))
	UI.outline(_sub, 8)
	top.add_child(_sub)
	top.modulate.a = 0.0
	top.set_meta(&"intro", true)
	_title.set_meta(&"box", top)
	# 아래: 2위 · 1위 · 3위 카드 자리
	_card_row = UI.hbox(18)
	_card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_card_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	add_child(_card_row)
	for st in [1, 0, 2]:
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(250, 120)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_card_row.add_child(slot)
		_cards[st] = slot
	_btn = UI.secondary_button("건너뛰기  ▶")
	_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_btn.pressed.connect(_close)
	add_child(_btn)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 1)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_fade)
	create_tween().tween_property(_fade, "color:a", 0.0, 0.7)


func _show_card(st: int) -> void:
	var slot: Control = _cards.get(st)
	if slot == null:
		return
	var list := []
	for p in _puppets:
		if int(p.step) == st:
			list.append(p.a)
	if list.is_empty():
		return
	var a: Dictionary = list[0]
	var mine := false
	var names := PackedStringArray()
	for x in list:
		names.append(String(x.name))
		mine = mine or String(x.name) == my_name
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 20, 16, MEDAL[st].darkened(0.15), 6, 6))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UI.vbox(2)
	card.add_child(v)
	var h := UI.hbox(8)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h)
	h.add_child(UI.badge("%d위 %s" % [st + 1, MEDAL_NAME[st]], MEDAL[st].darkened(0.25)))
	if bool(a.get("mvp", false)):
		h.add_child(UI.badge("MVP", UI.RED))
	var nm := UI.title(", ".join(names), 30 if names.size() == 1 else 22, UI.CTA if mine else UI.INK)
	nm.clip_text = true
	v.add_child(nm)
	var info := ("%s · %d점" % [String(a.team), int(a.points)]) if String(a.get("team", "")) != "" else "%d점" % int(a.points)
	var il := UI.label(info, 17, UI.MUTED)
	il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(il)
	slot.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.pivot_offset = slot.custom_minimum_size * 0.5
	card.scale = Vector2(0.2, 0.2)
	var tw := create_tween()
	tw.tween_property(card, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ================================================================ 순서
func _at(t: float, fn: Callable) -> void:
	_events.append([t, fn])


func _plan() -> void:
	var steps := {}
	for p in _puppets:
		if int(p.step) >= 0:
			steps[int(p.step)] = true
	_at(0.4, func():
		var box: Control = _title.get_meta(&"box")
		var tw := create_tween()
		tw.tween_property(box, "modulate:a", 1.0, 0.4)
		tw.tween_interval(2.6)
		tw.tween_property(box, "modulate:a", 0.0, 0.5)
		Sfx.play("award_medal", -4.0))
	var t := 1.4
	for st in [2, 1]:
		if not steps.has(st):
			continue
		var s_: int = st
		_at(t - 0.5, func(): _focus(s_))
		_at(t, func(): _jump_step(s_, false))
		_at(t + 0.75, func(): _awarded(s_))
		t += 2.4
	if steps.has(0):
		_at(t - 0.4, func():
			_focus(0, true)
			Sfx.duck(4.0)
			Sfx.play("award_roll"))
		_at(t + 1.75, func(): _jump_step(0, true))
		_at(t + 2.55, func(): _gold())
		t += 2.55
	_at(t + 0.9, func(): Sfx.bgm("award", 1.2))
	_at(t + 1.2, func():
		_finale = true
		_orbit = true
		_btn.text = "결과표 보기"
		for p in _puppets:
			(p.f as Fighter).cheer_pose = 1.0)
	_events.sort_custom(func(x, y): return float(x[0]) < float(y[0]))


func _focus(st: int, close: bool = false) -> void:
	_cam_goal_look = Vector3(STEP_X[st], STEP_H[st] + 1.0, 0)
	_cam_goal_pos = Vector3(STEP_X[st] * 0.7, STEP_H[st] + (2.0 if close else 2.4), 6.2 if close else 7.2)
	for i in _spots.size():
		var sp: SpotLight3D = _spots[i][0]
		if i == st:
			create_tween().tween_property(sp, "light_energy", 3.5 if st == 0 else 2.5, 0.4)


func _jump_step(st: int, spin: bool) -> void:
	for p in _puppets:
		if int(p.step) != st:
			continue
		var f: Fighter = p.f
		p.jump = {"t0": _t, "from": f.position, "to": p.home, "dur": 0.8 if spin else 0.65, "spin": spin, "h": 2.4 if spin else 1.6}
		f.net_on_floor = false
		f.voice("jump")


func _awarded(st: int) -> void:
	Sfx.play("award_medal")
	_show_card(st)
	for p in _puppets:
		if int(p.step) == st:
			_hang_medal(p.f, MEDAL[st])
			(p.f as Fighter).cheer_pose = 0.5
	_burst_confetti(Vector3(STEP_X[st], STEP_H[st] + 3.0, 0.5), 60)


func _gold() -> void:
	Sfx.play("award_fanfare")
	Sfx.play("award_cheer")
	_show_card(0)
	for p in _puppets:
		if int(p.step) == 0:
			_hang_medal(p.f, MEDAL[0])
			(p.f as Fighter).voice("win", 0.3)
		(p.f as Fighter).cheer_pose = 1.0
	_confetti.emitting = true
	const Impact := preload("res://scripts/world/impact.gd")
	Impact.play(_world, Vector3(0, STEP_H[0] + 1.0, -0.65), Impact.GOLD, 2.45, FighterScript.fx_level)
	for sx in [-1.0, 1.0]:
		_cannon(Vector3(sx * 6.2, 0.3, 2.0), sx)
	for k in 4:
		_at(_t + 0.2 + k * 0.35, func(): _firework())
	_events.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	_cam_goal_pos = Vector3(0, 4.2, 10.5)
	_cam_goal_look = Vector3(0, 2.2, 0)
	for i in _spots.size():
		create_tween().tween_property(_spots[i][0], "light_energy", 3.5 if i == 0 else 2.2, 0.3)
	_next_fw = _t + 1.6


# ================================================================ 메달·꽃가루·폭죽
func _hang_medal(f: Fighter, col: Color) -> void:
	if f.torso == null:
		return
	var m := Node3D.new()
	m.position = Vector3(0, 0.34, -0.29)
	f.torso.add_child(m)
	var rib := _mat(Color(0.2, 0.35, 0.85), 0.2)
	for sx in [-1.0, 1.0]:
		var r := _mesh(m, Shapes.rounded_box(Vector3(0.06, 0.36, 0.02)), Vector3(sx * 0.07, 0.12, 0.0), rib)
		r.rotation.z = sx * 0.38
	var disc := CylinderMesh.new()
	disc.top_radius = 0.13
	disc.bottom_radius = 0.13
	disc.height = 0.04
	disc.radial_segments = 20
	var d := _mesh(m, disc, Vector3(0, -0.1, -0.02), Toon.make(col, {"rim_strength": 0.9}))
	d.rotation.x = PI * 0.5
	var star := Label3D.new()
	star.text = "★"
	star.font_size = 36
	star.pixel_size = 0.005
	star.modulate = col.lightened(0.5)
	star.outline_size = 0
	star.position = Vector3(0, -0.1, -0.05)
	star.rotation.y = PI
	m.add_child(star)
	m.scale = Vector3.ONE * 0.01
	create_tween().tween_property(m, "scale", Vector3.ONE * 1.25, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _confetti_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _make_confetti() -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.amount = 420
	c.lifetime = 6.0
	c.emitting = false
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.08)
	q.material = _confetti_mat()
	c.mesh = q
	c.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	c.emission_box_extents = Vector3(9.0, 0.5, 5.0)
	c.direction = Vector3(0, -1, 0)
	c.spread = 25.0
	c.initial_velocity_min = 0.5
	c.initial_velocity_max = 1.5
	c.gravity = Vector3(0, -1.2, 0)
	c.damping_min = 0.4
	c.damping_max = 0.9
	c.angular_velocity_min = -540.0
	c.angular_velocity_max = 540.0
	c.particle_flag_rotate_y = false
	c.angle_min = 0.0
	c.angle_max = 360.0
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
	g.colors = PackedColorArray([Color(1.0, 0.3, 0.35), Color(1.0, 0.8, 0.15), Color(0.35, 0.85, 0.4),
			Color(0.3, 0.65, 1.0), Color(0.8, 0.45, 1.0), Color(1.0, 0.55, 0.8)])
	c.color_initial_ramp = g
	c.local_coords = false
	return c


func _burst_confetti(pos: Vector3, amount: int) -> void:
	var c := _make_confetti()
	c.one_shot = true
	c.explosiveness = 0.95
	c.amount = amount
	c.lifetime = 3.0
	c.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	c.emission_sphere_radius = 0.4
	c.direction = Vector3(0, 1, 0)
	c.spread = 70.0
	c.initial_velocity_min = 3.0
	c.initial_velocity_max = 6.0
	c.gravity = Vector3(0, -3.5, 0)
	_world.add_child(c)
	c.position = pos
	c.emitting = true
	get_tree().create_timer(3.5).timeout.connect(c.queue_free)


## 꽃가루 대포 (무대 양옆에서 가운데 위로 펑)
func _cannon(pos: Vector3, side: float) -> void:
	var c := _make_confetti()
	c.one_shot = true
	c.explosiveness = 0.85
	c.amount = 220
	c.lifetime = 4.5
	c.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	c.emission_sphere_radius = 0.2
	c.direction = Vector3(-side * 0.45, 1, 0)
	c.spread = 18.0
	c.initial_velocity_min = 9.0
	c.initial_velocity_max = 13.0
	c.gravity = Vector3(0, -3.0, 0)
	c.damping_min = 1.5
	c.damping_max = 2.5
	_world.add_child(c)
	c.position = pos
	c.emitting = true
	get_tree().create_timer(5.0).timeout.connect(c.queue_free)
	Sfx.play("race_cannon", -4.0)


## 폭죽: 빛 꼬리가 솟아오르다가 펑 — 색 불꽃 공
func _firework() -> void:
	var col: Color = FIREWORK_COLS[_rng.randi_range(0, FIREWORK_COLS.size() - 1)]
	var at := Vector3(_rng.randf_range(-9.0, 9.0), _rng.randf_range(8.0, 12.0), _rng.randf_range(-8.0, -4.0))
	var trail := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	trail.mesh = sm
	trail.material_override = _glow_mat(col * 1.8)
	_world.add_child(trail)
	trail.position = Vector3(at.x, 0.0, at.z)
	var tw := create_tween()
	tw.tween_property(trail, "position", at, 0.55).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(func():
		trail.queue_free()
		var p := CPUParticles3D.new()
		var s := SphereMesh.new()
		s.radius = 0.09
		s.height = 0.18
		s.radial_segments = 6
		s.rings = 3
		s.material = _glow_mat(col * 2.0)
		p.mesh = s
		p.one_shot = true
		p.explosiveness = 1.0
		p.amount = 110
		p.lifetime = 1.6
		p.direction = Vector3(0, 1, 0)
		p.spread = 180.0
		p.initial_velocity_min = 5.0
		p.initial_velocity_max = 6.5
		p.gravity = Vector3(0, -2.5, 0)
		p.damping_min = 2.0
		p.damping_max = 3.0
		var curve := Curve.new()
		curve.add_point(Vector2(0, 1))
		curve.add_point(Vector2(0.7, 0.8))
		curve.add_point(Vector2(1, 0))
		p.scale_amount_curve = curve
		_world.add_child(p)
		p.position = at
		p.emitting = true
		get_tree().create_timer(2.0).timeout.connect(p.queue_free)
		Sfx.play("race_firework", -3.0, _rng.randf_range(0.85, 1.15)))


# ================================================================ 매 프레임
func _process(delta: float) -> void:
	_t += delta
	while not _events.is_empty() and float(_events[0][0]) <= _t:
		var e: Array = _events.pop_front()
		(e[1] as Callable).call()
	# 뛰어오르기
	for p in _puppets:
		var f: Fighter = p.f
		var j: Dictionary = p.jump
		if not j.is_empty():
			var u := clampf((_t - float(j.t0)) / float(j.dur), 0.0, 1.0)
			var from: Vector3 = j.from
			var to: Vector3 = j.to
			var top := maxf(from.y, to.y) + float(j.h)
			var y := lerpf(from.y, to.y, u) + 4.0 * u * (1.0 - u) * (top - (from.y + to.y) * 0.5)
			f.position = Vector3(lerpf(from.x, to.x, u), y, lerpf(from.z, to.z, u))
			f.rotation.y = PI + (TAU * u if bool(j.spin) else 0.0)
			if u >= 1.0:
				p.jump = {}
				f.position = to
				f.rotation.y = PI
				f.net_on_floor = true
				f._squash = 1.0
				f._puff(false, 1.0)
				p.on = true
		elif _finale and _t > float(p.hop_at):
			# 마무리: 가끔 제자리에서 폴짝
			p.hop_at = _t + _rng.randf_range(1.2, 3.0)
			p.jump = {"t0": _t, "from": f.position, "to": f.position, "dur": 0.45, "spin": _rng.randf() < 0.25, "h": 0.7}
			f.net_on_floor = false
	# 2D 배치 (화면 크기에 맞춰)
	var box: Control = _title.get_meta(&"box")
	box.position = Vector2((size.x - box.size.x) * 0.5, 18.0)
	_card_row.position = Vector2((size.x - _card_row.size.x) * 0.5, size.y - _card_row.size.y - 84.0)
	_btn.position = Vector2(size.x - _btn.size.x - 24.0, size.y - _btn.size.y - 20.0)
	# 카메라
	if _orbit:
		var a := sin(_t * 0.22) * 0.38
		_cam_goal_pos = Vector3(sin(a) * 11.0, 4.0 + sin(_t * 0.31) * 0.6, cos(a) * 11.0)
		_cam_goal_look = Vector3(0, 2.3, 0)
	var k := 1.0 - exp(-2.2 * delta)
	_cam_pos = _cam_pos.lerp(_cam_goal_pos, k)
	_cam_look = _cam_look.lerp(_cam_goal_look, k)
	_cam.look_at_from_position(_cam_pos, _cam_look, Vector3.UP)
	# 조명 흔들기·전구 깜빡
	for i in _spots.size():
		var sp: SpotLight3D = _spots[i][0]
		var x: float = _spots[i][1]
		var tgt := Vector3(x + (sin(_t * 1.3 + i) * 0.4 if _finale else 0.0), STEP_H[i], 0)
		sp.look_at_from_position(sp.position, tgt, Vector3.UP)
	var phase := int(_t * (6.0 if _finale else 2.5))
	for b in _bulbs.size():
		(_bulbs[b] as MeshInstance3D).visible = (b + phase) % 3 != 0
	if _finale and _t > _next_fw:
		_next_fw = _t + _rng.randf_range(0.7, 1.4)
		_firework()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE]:
		_close()
		get_viewport().set_input_as_handled()


func _close() -> void:
	if not is_inside_tree():
		return
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func():
		closed.emit()
		queue_free())
