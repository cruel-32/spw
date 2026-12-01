extends Control
## 깜깜 저택 대기룸 — 저택 현관 홀(3D)에 내 캐릭터로 들어가 기다린다 (기획서 18.3)
##   준비 = 내 의자에 앉기 (E 또는 '의자에 앉기' 버튼). 6명 이상 모두 앉으면 방장이 '시작 종'
##   벽 칠판: 인원 · 이번 판 좀비 수 · 규칙 요약 / '규칙 책': 그림 대신 쪽 넘기는 설명
##   다른 사람 캐릭터는 서버를 거쳐 받은 위치로 움직임 (Net.lobby_moved). 대기룸 채팅은 모두에게 (이름 보임)

const UI := preload("res://scripts/ui/ui_kit.gd")
const Toon := preload("res://scripts/world/toon.gd")
const FighterScript := preload("res://scripts/character/fighter.gd")
const SEAT_R := 4.6
const SEATS := 12
const SEND_HZ := 10.0
const ZOMBIES := {6: 1, 7: 1, 8: 2, 9: 2, 10: 2, 11: 2, 12: 3}
const RULE_PAGES := [
	["깜깜 저택", "저택에 갇힌 사람들 중 몇 명은 꼬마 좀비예요.\n좀비를 모두 찾아내거나 5일을 버티면 사람 승리,\n좀비 수가 나머지와 같아지면 좀비 승리!"],
	["저녁", "불이 꺼지고 누가 누군지 알 수 없어요.\n살아 있는 사람 수만큼 간식이 가구 안에 숨어요.\n옷장·서랍·상자를 뒤져 하나 꼭 먹기 — 못 먹으면 탈락!"],
	["조작", "왼쪽 클릭(또는 E) = 가구 뒤지기 · 문.\n오른쪽 클릭을 누르고 있으면 조준 — 그때 왼쪽 클릭으로\n솜뭉치를 던져요 (하트 5칸, 다 잃으면 기절).\n가방 2칸: 1·2 고르기 · F 쓰기 · G 버리기\n(회복 사탕은 기절한 사람도 일으켜요)."],
	["기절과 사탕", "하트 3칸이 다 닳으면 기절해요.\n회복 사탕으로 일으킬 수 있지만…\n좀비 사탕도 똑같이 생겼어요!"],
	["낮", "회의실에 모여 어젯밤 일을 이야기하고\n투표로 한 명을 처형해요 (정체는 비밀).\n탈락하면 관전만 할 수 있어요."],
]

var app: Node
var _vp: SubViewport
var _world: Node3D
var _me: Fighter
var _others := {}                    ## pid -> Fighter
var _send_t := 0.0
var _seated := false
var _board: Label3D
var _title: Label
var _members_box: VBoxContainer
var _status: Label
var _sit_btn: Button
var _bell_btn: Button
var _max_spin: SpinBox
var _chat_log: RichTextLabel
var _chat_edit: LineEdit
var _book: Control
var _book_title: Label
var _book_body: Label
var _book_page := 0
var _push_e_removed: Array = []
var _mats := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Sfx.bgm("menu")
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(box)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.audio_listener_enable_3d = true
	_vp.msaa_3d = Viewport.MSAA_2X
	box.add_child(_vp)
	_world = Node3D.new()
	_vp.add_child(_world)
	_setup_input()
	_build_foyer()
	_build_ui()
	Net.room_updated.connect(_on_room)
	Net.chat_received.connect(_on_chat)
	Net.lobby_moved.connect(_on_moved)
	for e in Net.chat_log:
		_on_chat(String(e.nick), String(e.text), bool(e.system))
	_on_room(Net.room)


func _exit_tree() -> void:
	for sig in [[Net.room_updated, _on_room], [Net.chat_received, _on_chat], [Net.lobby_moved, _on_moved]]:
		if (sig[0] as Signal).is_connected(sig[1]):
			(sig[0] as Signal).disconnect(sig[1])
	for ev in _push_e_removed:
		InputMap.action_add_event(&"push", ev)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _setup_input() -> void:
	for a in [[&"move_forward", [KEY_W, KEY_UP]], [&"move_back", [KEY_S, KEY_DOWN]], [&"move_left", [KEY_A, KEY_LEFT]],
			[&"move_right", [KEY_D, KEY_RIGHT]], [&"jump", [KEY_SPACE]], [&"push", []], [&"interact", [KEY_E]]]:
		if not InputMap.has_action(a[0]):
			InputMap.add_action(a[0])
			for k in a[1]:
				var ev := InputEventKey.new()
				ev.physical_keycode = k
				InputMap.action_add_event(a[0], ev)
	# 대기룸에선 밀치기 없음 (E = 앉기)
	for ev in InputMap.action_get_events(&"push"):
		var k := ev as InputEventKey
		if k and (k.physical_keycode == KEY_E or k.keycode == KEY_E):
			InputMap.action_erase_event(&"push", ev)
			_push_e_removed.append(ev)


# ================================================================ 현관 홀
func _mat(c: Color, outline := false) -> Material:
	var key := c.to_html() + str(outline)
	if not _mats.has(key):
		_mats[key] = Toon.make(Color.from_hsv(c.h, c.s * 0.95, c.v * 0.88), {"rim_strength": 0.1, "outline": Toon.OUTLINE_PX if outline else 0.0, "detail": 0.06})
	return _mats[key]


func _box(pos: Vector3, size: Vector3, c: Color, solid := true, yaw := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c)
	mi.position = pos
	mi.rotation.y = yaw
	_world.add_child(mi)
	if solid:
		var b := StaticBody3D.new()
		b.collision_layer = 1
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		b.add_child(cs)
		b.position = pos
		b.rotation.y = yaw
		_world.add_child(b)


func _build_foyer() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.08, 0.06, 0.12)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.52, 0.45)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_intensity = 0.5
	env.environment = e
	_world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60, -30, 0)
	sun.light_energy = 0.35
	sun.shadow_enabled = true
	_world.add_child(sun)
	var W := 24.0
	var D := 20.0
	var Hh := 7.0
	var wall := Color(0.5, 0.36, 0.42)
	var wood := Color(0.42, 0.27, 0.17)
	_box(Vector3(0, -0.25, 0), Vector3(W, 0.5, D), Color(0.56, 0.44, 0.32))                     # 바닥
	_box(Vector3(0, 0.02, 0), Vector3(12, 0.04, 12), Color(0.55, 0.2, 0.22), false)              # 둥근 자리 깔개 (네모)
	_box(Vector3(0, Hh * 0.5, -D * 0.5), Vector3(W, Hh, 0.4), wall)
	_box(Vector3(0, Hh * 0.5, D * 0.5), Vector3(W, Hh, 0.4), wall)
	_box(Vector3(-W * 0.5, Hh * 0.5, 0), Vector3(0.4, Hh, D), wall)
	_box(Vector3(W * 0.5, Hh * 0.5, 0), Vector3(0.4, Hh, D), wall)
	_box(Vector3(0, Hh + 0.2, 0), Vector3(W, 0.4, D), Color(0.3, 0.2, 0.15), false)              # 천장 (보기만)
	# 큰 계단 (막힘) — 북쪽 벽
	for k in 8:
		_box(Vector3(0, 0.25 + k * 0.5, -D * 0.5 + 0.8 + (7 - k) * 0.55), Vector3(6.0, 0.5, 0.55), wood)
	_box(Vector3(0, 4.3, -D * 0.5 + 0.6), Vector3(7.0, 0.3, 1.2), wood)
	# 벽난로 (동쪽 벽)
	_box(Vector3(W * 0.5 - 0.6, 1.2, 3.0), Vector3(0.8, 2.4, 3.2), Color(0.45, 0.42, 0.42))
	_box(Vector3(W * 0.5 - 0.9, 0.7, 3.0), Vector3(0.3, 1.2, 1.8), Color(0.08, 0.05, 0.05), false)
	var fire := OmniLight3D.new()
	fire.position = Vector3(W * 0.5 - 1.4, 0.8, 3.0)
	fire.light_color = Color(1.0, 0.55, 0.2)
	fire.light_energy = 1.4
	fire.omni_range = 7.0
	_world.add_child(fire)
	# 괘종시계 (서쪽 벽)
	_box(Vector3(-W * 0.5 + 0.5, 1.5, -4.0), Vector3(0.6, 3.0, 1.0), wood)
	_box(Vector3(-W * 0.5 + 0.82, 2.4, -4.0), Vector3(0.05, 0.7, 0.7), Color(0.95, 0.9, 0.75), false)
	# 현관문 (남쪽 벽, 닫혀 있음)
	_box(Vector3(0, 1.6, D * 0.5 - 0.25), Vector3(3.2, 3.2, 0.2), wood, false)
	# 샹들리에
	var chand := OmniLight3D.new()
	chand.position = Vector3(0, 5.0, 0)
	chand.light_color = Color(1.0, 0.85, 0.6)
	chand.light_energy = 1.3
	chand.omni_range = 14.0
	_world.add_child(chand)
	_box(Vector3(0, 5.6, 0), Vector3(1.6, 0.3, 1.6), Color(0.95, 0.78, 0.3), false)
	# 둥근 탁자 + 의자 12개 (게임의 회의 자리와 같은 배치)
	var top := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 3.0
	cm.bottom_radius = 3.0
	cm.height = 0.2
	top.mesh = cm
	top.material_override = _mat(wood, true)
	top.position = Vector3(0, 0.95, 0)
	_world.add_child(top)
	var tb := StaticBody3D.new()
	var tcs := CollisionShape3D.new()
	var tsh := CylinderShape3D.new()
	tsh.radius = 3.0
	tsh.height = 1.1
	tcs.shape = tsh
	tcs.position = Vector3(0, 0.55, 0)
	tb.add_child(tcs)
	_world.add_child(tb)
	for i in SEATS:
		var p := seat_pos(i)
		var yaw := seat_yaw(i)
		_box(p + Vector3(0, 0.25, 0), Vector3(0.9, 0.5, 0.9), Color(0.55, 0.3, 0.2), false, yaw)
		var back := p + Vector3(sin(yaw), 0, cos(yaw)) * 0.42
		_box(back + Vector3(0, 0.8, 0), Vector3(0.9, 1.1, 0.12), Color(0.55, 0.3, 0.2), false, yaw)
		var num := Label3D.new()
		num.text = str(i + 1)
		num.font_size = 40
		num.pixel_size = 0.008
		num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		num.position = p + Vector3(0, 1.7, 0) + Vector3(sin(yaw), 0, cos(yaw)) * 0.42
		num.modulate = Color(1, 0.9, 0.7, 0.8)
		_world.add_child(num)
	# 칠판 (서쪽 벽)
	_box(Vector3(-W * 0.5 + 0.3, 3.0, 4.0), Vector3(0.15, 2.6, 4.4), Color(0.12, 0.22, 0.16), false)
	_board = Label3D.new()
	_board.font_size = 44
	_board.pixel_size = 0.0075
	_board.outline_size = 0
	_board.modulate = Color(0.95, 0.95, 0.88)
	_board.position = Vector3(-W * 0.5 + 0.4, 3.0, 4.0)
	_board.rotation.y = PI * 0.5
	_board.width = 520.0
	_board.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_world.add_child(_board)


static func seat_pos(i: int) -> Vector3:
	var a := TAU * i / SEATS
	return Vector3(sin(a), 0, cos(a)) * SEAT_R


static func seat_yaw(i: int) -> float:
	var p := seat_pos(i)
	return atan2(-p.x, -p.z) + PI


# ================================================================ 캐릭터
func _make_fighter(i: int, nick: String, human: bool) -> Fighter:
	var f: Fighter = FighterScript.new()
	f.display_name = nick
	f.look = i
	f.body_color = Fighter.SLOT_COLORS[i % Fighter.SLOT_COLORS.size()]
	f.is_human = human
	f.remote = not human
	f.net_on_floor = true
	f.move_speed = 5.0
	_world.add_child(f)
	var a := TAU * i / SEATS + 0.3
	f.position = Vector3(sin(a), 0.1, cos(a)) * 7.5
	f.rotation.y = a
	if human:
		f.cam_default_len = 4.0
	return f


func _index_of(pid: int) -> int:
	var ms: Array = Net.room.get("members", [])
	for i in ms.size():
		if int(ms[i].id) == pid:
			return i
	return 0


func _on_room(r: Dictionary) -> void:
	if r.is_empty() or String(r.get("kind", "")) != "manor":
		return
	var ms: Array = r.get("members", [])
	var ids := {}
	for i in ms.size():
		var m: Dictionary = ms[i]
		var pid := int(m.id)
		ids[pid] = true
		if pid == Net.my_id:
			if _me == null:
				_me = _make_fighter(i, String(m.nick), true)
			var want := bool(m.get("ready", false))
			if want != _seated:
				_seated = want
				if _seated:
					_sit(_me, i)
		elif not _others.has(pid):
			_others[pid] = _make_fighter(i, String(m.nick), false)
	for pid in _others.keys():
		if not ids.has(pid):
			(_others[pid] as Node).queue_free()
			_others.erase(pid)
	_refresh_ui(r)


func _sit(f: Fighter, i: int) -> void:
	f.global_position = seat_pos(i) + Vector3(0, 0.55, 0)
	f.velocity = Vector3.ZERO
	f.rotation.y = seat_yaw(i)
	if f.pitch_pivot:
		f.pitch_pivot.rotation.y = 0.0


func _on_moved(pid: int, pos: Vector3, rot: float) -> void:
	var f: Fighter = _others.get(pid)
	if f == null:
		return
	f.set_meta(&"goal", pos)
	f.set_meta(&"goal_rot", rot)


func _toggle_sit() -> void:
	Net.set_ready(not _seated)
	Sfx.play("ready_off" if _seated else "ready_on")


# ================================================================ 화면
func _build_ui() -> void:
	# 왼쪽 위: 방 이름 · 코드 · 사람 목록
	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", UI.box(Color(0.1, 0.08, 0.16, 0.85), 18, 16, Color(1.0, 0.8, 0.45), 2))
	left.position = Vector2(18, 18)
	left.custom_minimum_size.x = 300
	add_child(left)
	var lv := UI.vbox(8)
	left.add_child(lv)
	_title = UI.heading("", 24, Color(1.0, 0.86, 0.55))
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.custom_minimum_size.x = 270
	lv.add_child(_title)
	_members_box = UI.vbox(4)
	lv.add_child(_members_box)
	var mh := UI.hbox(8)
	lv.add_child(mh)
	mh.add_child(UI.label("최대", 15, Color(0.85, 0.82, 0.92)))
	_max_spin = SpinBox.new()
	_max_spin.min_value = Net.MANOR_MIN
	_max_spin.max_value = Net.MANOR_MAX
	_max_spin.suffix = "명"
	_max_spin.value_changed.connect(func(v): if Net.is_host() and int(v) != int(Net.room.get("max", 0)): Net.update_settings({"max": int(v)}))
	mh.add_child(_max_spin)
	# 오른쪽 위: 버튼
	var tr := UI.hbox(8)
	tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tr.position = Vector2(-430, 18)
	add_child(tr)
	var bk := UI.pill_button("규칙 책", Color(0.45, 0.3, 0.6))
	bk.pressed.connect(func():
		_book_page = 0
		_show_page()
		_book.visible = true)
	tr.add_child(bk)
	tr.add_child(UI.options_button())
	var lv_btn := UI.pill_button("방 나가기", UI.RED)
	lv_btn.pressed.connect(func(): Net.leave_room())
	tr.add_child(lv_btn)
	# 아래 가운데: 상태 + 앉기 + 종
	var bottom := UI.vbox(8)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.position = Vector2(-260, -150)
	bottom.custom_minimum_size.x = 520
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(bottom)
	_status = UI.heading("", 20, UI.CREAM)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_stylebox_override("normal", UI.box(Color(0.1, 0.08, 0.16, 0.85), 18, 16))
	bottom.add_child(_status)
	var bh := UI.hbox(12)
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_child(bh)
	_sit_btn = UI.yellow_button("의자에 앉기 (E)")
	_sit_btn.custom_minimum_size = Vector2(220, 56)
	_sit_btn.focus_mode = Control.FOCUS_NONE
	_sit_btn.pressed.connect(_toggle_sit)
	bh.add_child(_sit_btn)
	_bell_btn = UI.cta_button("시작 종 울리기")
	_bell_btn.custom_minimum_size = Vector2(220, 56)
	_bell_btn.focus_mode = Control.FOCUS_NONE
	_bell_btn.pressed.connect(func():
		Sfx.play("whistle", -4.0, 0.7)
		Net.start_game())
	bh.add_child(_bell_btn)
	# 오른쪽 아래: 채팅
	var chat := PanelContainer.new()
	chat.add_theme_stylebox_override("panel", UI.box(Color(0.1, 0.08, 0.16, 0.85), 16, 12))
	chat.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	chat.custom_minimum_size = Vector2(380, 260)
	chat.position = Vector2(-398, -280)
	add_child(chat)
	var cv := UI.vbox(6)
	chat.add_child(cv)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = true
	_chat_log.scroll_following = true
	_chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log.add_theme_color_override("default_color", UI.CREAM)
	_chat_log.add_theme_font_size_override("normal_font_size", 15)
	_chat_log.add_theme_font_size_override("bold_font_size", 15)
	_chat_log.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	cv.add_child(_chat_log)
	_chat_edit = UI.line_edit("메시지 입력 후 Enter", "", Net.CHAT_MAX)
	_chat_edit.text_submitted.connect(func(t):
		if t.strip_edges() != "":
			Net.send_chat(t)
		_chat_edit.text = ""
		_chat_edit.release_focus())
	cv.add_child(_chat_edit)
	# 규칙 책
	_book = ColorRect.new()
	(_book as ColorRect).color = Color(0.05, 0.04, 0.1, 0.7)
	_book.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_book.visible = false
	add_child(_book)
	var bv := UI.centered_panel(_book, 620)
	_book_title = UI.title("", 40, UI.INK)
	bv.add_child(_book_title)
	_book_body = UI.label("", 20, UI.INK)
	_book_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_book_body.custom_minimum_size.y = 140
	bv.add_child(_book_body)
	var nav := UI.hbox(10)
	bv.add_child(nav)
	var prev := UI.plain_button("◀ 앞")
	prev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prev.pressed.connect(func():
		_book_page = maxi(_book_page - 1, 0)
		_show_page())
	nav.add_child(prev)
	var close := UI.plain_button("닫기")
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(func(): _book.visible = false)
	nav.add_child(close)
	var nxt := UI.secondary_button("뒤 ▶")
	nxt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nxt.pressed.connect(func():
		_book_page = mini(_book_page + 1, RULE_PAGES.size() - 1)
		_show_page())
	nav.add_child(nxt)


func _show_page() -> void:
	_book_title.text = "%s  (%d/%d)" % [RULE_PAGES[_book_page][0], _book_page + 1, RULE_PAGES.size()]
	_book_body.text = RULE_PAGES[_book_page][1]


func _refresh_ui(r: Dictionary) -> void:
	var ms: Array = r.get("members", [])
	var code := String(r.get("code", ""))
	_title.text = String(r.get("name", "")) + ("\n초대 코드 %s" % code if code != "" else "")
	for c in _members_box.get_children():
		c.queue_free()
	var seated := 0
	for i in ms.size():
		var m: Dictionary = ms[i]
		var row := UI.hbox(6)
		var sit := bool(m.get("ready", false))
		seated += 1 if sit else 0
		var nm := UI.label("%d. %s%s" % [i + 1, String(m.nick), "  (방장)" if bool(m.get("host", false)) else ""], 16,
				UI.YELLOW if int(m.id) == Net.my_id else UI.CREAM)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		row.add_child(UI.label("앉음" if sit else "서성임", 14, Color(0.6, 0.9, 0.6) if sit else Color(0.7, 0.68, 0.78)))
		_members_box.add_child(row)
	_max_spin.set_value_no_signal(int(r.get("max", 10)))
	_max_spin.editable = Net.is_host()
	var need := int(r.get("min", Net.MANOR_MIN))
	var n := ms.size()
	var z := int(ZOMBIES.get(clampi(n, 6, 12), 1))
	_board.text = "※ 실험 중 · 미완성 게임\n지금 %d명 (최대 %d명)\n%s\n이번 판 꼬마 좀비: %d명\n\n· 저녁마다 가구를 뒤져 간식 먹기\n· 낮엔 회의하고 투표로 처형\n· 탈락하면 관전만" % [
			n, int(r.get("max", 10)), ("%d명 더 오면 시작할 수 있어요" % (need - n)) if n < need else "시작할 수 있는 인원이에요!", z]
	var reason: String = Net.start_block_reason(r)
	if n < need:
		_status.text = "%d명 이상 모여야 해요  (지금 %d명)" % [need, n]
	elif reason != "":
		_status.text = "모두 의자에 앉으면 방장이 종을 울려요  (%d/%d)" % [seated, n]
	else:
		_status.text = "모두 앉았어요! 방장이 종을 울리면 시작해요" if not Net.is_host() else "모두 앉았어요! 종을 울려 시작하세요"
	_bell_btn.visible = Net.is_host()
	_bell_btn.disabled = reason != ""
	_sit_btn.text = ("일어나기" if _seated else "의자에 앉기") + ("" if Fighter.touch_device() else " (E)")


func _on_chat(nick: String, text: String, system: bool) -> void:
	if system:
		_chat_log.append_text("[color=#ffd166]%s[/color]\n" % text.replace("[", "[lb]"))
	else:
		_chat_log.append_text("[b][color=#8fe3ff]%s[/color][/b]  %s\n" % [nick.replace("[", "[lb]"), text.replace("[", "[lb]")])


# ================================================================ 매 프레임
func _process(delta: float) -> void:
	if _me:
		if _seated:
			var i := _index_of(Net.my_id)
			_me.lock_timer = 0.2
			_me.global_position = seat_pos(i) + Vector3(0, 0.55, 0)
			_me.velocity = Vector3.ZERO
		if Input.is_action_just_pressed(&"interact") and not _chat_edit.has_focus():
			var i := _index_of(Net.my_id)
			if _seated or _me.global_position.distance_to(seat_pos(i)) < 2.2:
				_toggle_sit()
			else:
				_popup("%d번 의자로 가서 E (또는 버튼)" % (i + 1))
		_send_t -= delta
		if _send_t <= 0.0:
			_send_t = 1.0 / SEND_HZ
			Net.send_lobby_pos(_me.global_position, _me.rotation.y)
	for f: Fighter in _others.values():
		if f.has_meta(&"goal"):
			var g: Vector3 = f.get_meta(&"goal")
			var old := f.global_position
			f.global_position = old.lerp(g, 1.0 - exp(-12.0 * delta))
			f.rotation.y = lerp_angle(f.rotation.y, float(f.get_meta(&"goal_rot")), 1.0 - exp(-12.0 * delta))
			f.velocity = (f.global_position - old) / maxf(delta, 0.001)
	if Input.is_key_pressed(KEY_ENTER) and not _chat_edit.has_focus() and not _book.visible:
		_chat_edit.grab_focus()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _popup(text: String) -> void:
	if app and app.has_method(&"toast"):
		app.toast(text)
