extends "res://games/rock_dodge/hud.gd"
## 워터그라운드 화면 (다른 파티 게임과 같은 틀: 왼쪽 위 조작 안내, 오른쪽 위 시점·채팅·옵션·다시 하기·나가기 버튼,
## 끝나면 결과 버튼 / 온라인은 라운드 결과 패널 — 돌피하기 화면 것을 그대로 씀)
##   위 가운데: 남은 시간 · 오른쪽: 내 순위·쓰러뜨림 알림 · 왼쪽 아래: 체력·우비·운동화/거품 · 오른쪽 아래: 든 총·탄, 다른 총
##   가운데: 조준점(퍼짐·맞힘·저격 조준경·밀치기 차징), 카운트다운·쓰러짐 글, 무기 고르기 창, Tab 점수표

const WPN := preload("res://games/water_battle/weapons.gd")

var _time: Label
var _rank: Label
var _feed: VBoxContainer
var _hp_label: Label
var _wpn_label: Label
var _ammo_label: Label
var _alt_label: Label
var _status: Label
var _picker: PanelContainer
var _picker_title: Label
var _picker_tip: Label
var _cards := {}
var _board: PanelContainer
var _board_grid: GridContainer
var _ov: Control
var _reload_btn: Button
var _swap_btn: Button
var _pick_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch = Fighter.touch_device()
	_ov = Control.new()
	_ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ov.draw.connect(_draw_ov)
	add_child(_ov)
	_help = _make_label(16)
	if _touch:
		_help.text = "왼쪽 스틱 이동 · 오른쪽 드래그 시점 · 조준 · 쏘기\n탄이 없으면 쏘기 버튼 = 밀치기 (길게 = 차징 돌진)"
	else:
		_help.text = "WASD 이동 · 마우스 시점 · 오른쪽 클릭 조준 · 왼쪽 클릭 쏘기\nR 장전 · 1·2 총 바꾸기 · Tab 점수 · 탄이 없으면 밀치기 (길게 = 차징 돌진)"
	_help.position = Vector2(22, 20)
	_build_menu_bar()
	_build_result_box()
	_time = UI.heading("", 28, UI.CREAM)
	_time.add_theme_stylebox_override("normal", UI.box(UI.INK, 22, 22, UI.INK, 0, 4))
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_time)
	_rank = UI.heading("", 20, UI.INK)
	_rank.add_theme_stylebox_override("normal", UI.box(UI.CREAM, 16, 14, UI.INK, 3, 0))
	add_child(_rank)
	_feed = UI.vbox(4)
	add_child(_feed)
	_hp_label = UI.title("", 30, UI.CREAM)
	UI.outline(_hp_label, 8)
	add_child(_hp_label)
	_status = UI.heading("", 18, UI.CREAM)
	UI.outline(_status, 6)
	add_child(_status)
	_wpn_label = UI.heading("", 18, UI.CREAM)
	UI.outline(_wpn_label, 6)
	add_child(_wpn_label)
	_ammo_label = UI.title("", 38, UI.CREAM)
	UI.outline(_ammo_label, 8)
	add_child(_ammo_label)
	_alt_label = UI.heading("", 16, UI.CREAM)
	UI.outline(_alt_label, 5)
	add_child(_alt_label)
	_center = UI.title("", 40, UI.CREAM)
	UI.outline(_center, 10)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_center)
	_sub = _make_label(20, true)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_picker()
	_build_board()
	_build_slots()
	if _touch:
		_reload_btn = UI.plain_button("재장전")
		_reload_btn.focus_mode = Control.FOCUS_NONE
		_reload_btn.pressed.connect(func(): game.start_reload())
		_reload_btn.add_to_group("touch_block")
		add_child(_reload_btn)
		_swap_btn = UI.plain_button("총 바꾸기")
		_swap_btn.focus_mode = Control.FOCUS_NONE
		_swap_btn.pressed.connect(func(): game.switch_gun())
		_swap_btn.add_to_group("touch_block")
		add_child(_swap_btn)
	_pick_btn = UI.pill_button("다시 나올 때 무기", UI.BLUE)
	_pick_btn.focus_mode = Control.FOCUS_NONE
	_pick_btn.add_to_group("touch_block")
	_pick_btn.pressed.connect(func():
		game._picker_hold = not game._picker_hold
		game.picker_open = game._picker_hold
		if game.picker_open:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)
	add_child(_pick_btn)


## 돌피하기 화면의 바람·밀치기 막대는 안 그림 (조준점 칸에서 따로)
func _draw() -> void:
	pass


func _build_picker() -> void:
	_picker = PanelContainer.new()
	_picker.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 24, 18, UI.INK, 5, 8))
	var v := UI.vbox(10)
	_picker.add_child(v)
	_picker_title = UI.title("무기를 고르세요", 34, UI.INK)
	_picker_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_picker_title)
	var grid := GridContainer.new()
	grid.columns = WPN.LIST.size()
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	for i in WPN.LIST.size():
		var k: String = WPN.LIST[i]
		var w: Dictionary = WPN.W[k]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(190, 200)
		b.add_theme_font_size_override("font_size", 14)
		b.text = "%d  %s\n%s\n%s" % [i + 1, String(w.name), String(w.kind), String(w.desc)]
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.icon = icon(k)                                    # 총 그림 (위) + 글 (아래)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 170)
		var kk := k
		b.pressed.connect(func(): game.choose_weapon(kk))
		grid.add_child(b)
		_cards[k] = b
	_picker_tip = UI.label("", 15, UI.MUTED)
	_picker_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_picker_tip)
	_picker.visible = false
	add_child(_picker)


## 총 그림 (tools/render_weapon_icons.gd 로 만든 것)
static func icon(k: String) -> Texture2D:
	var path := "res://games/water_battle/icons/%s.png" % k
	return load(path) if ResourceLoader.exists(path) else null


## 오른쪽 아래 1·2 칸: 가진 총 그림 + 번호 + 남은 탄, 든 칸은 노란 테두리
var _slot_box: HBoxContainer
var _slots: Array = []                 ## [[패널, 그림, 글]]


func _build_slots() -> void:
	_slot_box = UI.hbox(8)
	_slot_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_slot_box)
	for i in WPN.MAX_GUNS:
		var pc := PanelContainer.new()
		pc.mouse_filter = Control.MOUSE_FILTER_STOP if _touch else Control.MOUSE_FILTER_IGNORE
		var v := UI.vbox(0)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pc.add_child(v)
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(120, 60)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(tr)
		var l := UI.label("", 14, UI.CREAM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
		var idx := i
		if _touch:
			pc.add_to_group("touch_block")
			pc.gui_input.connect(func(e: InputEvent):
				if (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed):
					game.select_gun(idx))
		_slot_box.add_child(pc)
		_slots.append([pc, tr, l])


func _update_slots(scr: Vector2, top: float, show: bool) -> void:
	_slot_box.visible = show
	if not show:
		return
	var fist: bool = game.my_weapon() == WPN.FIST
	for i in _slots.size():
		var pc: PanelContainer = _slots[i][0]
		var tr: TextureRect = _slots[i][1]
		var l: Label = _slots[i][2]
		var on: bool = i == game.cur and not fist and i < game.inv.size()
		pc.add_theme_stylebox_override("panel", UI.box(Color(0.1, 0.13, 0.22, 0.72), 10, 6,
				UI.YELLOW if on else Color(1, 1, 1, 0.25), 3 if on else 1, 0))
		if i < game.inv.size():
			var g: Dictionary = game.inv[i]
			var mag: int = int(game.ammo) if i == game.cur else int(g.mag)
			var tot: int = mag + int(g.res)
			tr.texture = icon(String(g.k))
			tr.modulate = Color.WHITE if tot > 0 else Color(1, 1, 1, 0.35)
			l.text = "%d  %s\n%s" % [i + 1, String(WPN.get_w(String(g.k)).name), ("%d발" % tot) if tot > 0 else "빔"]
		else:
			tr.texture = null
			l.text = "%d  빈 칸\n " % (i + 1)
	_slot_box.reset_size()
	_slot_box.position = Vector2(scr.x - _slot_box.size.x - 28, top - _slot_box.size.y)


func _build_board() -> void:
	_board = PanelContainer.new()
	_board.add_theme_stylebox_override("panel", UI.box(Color(0.1, 0.12, 0.2, 0.88), 20, 16, Color(1, 1, 1, 0.4), 2, 0))
	_board_grid = GridContainer.new()
	_board_grid.columns = 4
	_board_grid.add_theme_constant_override("h_separation", 28)
	_board_grid.add_theme_constant_override("v_separation", 4)
	_board.add_child(_board_grid)
	_board.visible = false
	add_child(_board)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if game.picker_open and k >= KEY_1 and k < KEY_1 + WPN.LIST.size():
			game.choose_weapon(WPN.LIST[k - KEY_1])
		elif k == KEY_1 or k == KEY_2:
			game.select_gun(k - KEY_1)               # 1·2 = 가진 총 바꾸기
		elif k == KEY_R:
			game.start_reload()
		elif k == KEY_Q:
			game.switch_gun()


func _process(delta: float) -> void:
	if game == null:
		return
	_tick_leave(delta)
	var scr := get_viewport_rect().size
	if _bar:
		_bar.position = Vector2(scr.x - _bar.size.x - 22.0, 18.0)
	_update_result_box()
	var me: Fighter = game.human
	var now: float = game.net_now()
	# 시간 (+ 라운드)
	var left := 0.0
	if game.state == game.State.COUNTDOWN:
		left = game.TIME_LIMIT
	elif game.play_start_t > 0.0:
		left = maxf(game.TIME_LIMIT - (now - game.play_start_t), 0.0)
	_time.text = "%d:%02d" % [int(left) / 60, int(left) % 60]
	var ser: Dictionary = game.series()
	if int(ser.get("total", 1)) > 1:
		_time.text = "라운드 %d/%d   " % [int(ser.round), int(ser.total)] + _time.text
	_time.reset_size()
	_time.position = Vector2((scr.x - _time.size.x) * 0.5, 14)
	# 내 순위
	var top_y: float = (_bar.position.y + _bar.size.y + 12.0) if _bar else 70.0
	if me:
		var order: Array = game._solo_order()
		var r := order.find(me) + 1
		var t := "%d위 · %d KO · %d번 쓰러짐" % [r, int(game.kos.get(me.slot, 0)), int(game.deaths.get(me.slot, 0))]
		if game.teams >= 2:
			var ts: Dictionary = game._team_scores()
			var parts := PackedStringArray()
			for tm in ts:
				parts.append("%s %d" % [Teams.team_name(int(tm)), int(ts[tm])])
			t = " · ".join(parts) + "\n" + t
		_rank.text = t
		_rank.reset_size()
		_rank.position = Vector2(scr.x - _rank.size.x - 20, top_y)
	# 알림
	var tnow := Time.get_ticks_msec() / 1000.0
	for c in _feed.get_children():
		c.queue_free()
	for e in game.feed:
		if tnow - float(e[2]) > 6.0:
			continue
		var l := UI.label(String(e[0]), 17, e[1])
		UI.outline(l, 5)
		_feed.add_child(l)
	_feed.position = Vector2(scr.x - 420, top_y + _rank.size.y + 14.0)
	# 체력 · 상태
	var alive: bool = me != null and not game.is_ko(me)
	var touch_up := 330.0 if _touch else 0.0        # 터치: 왼쪽 스틱·조준 버튼 위로
	_hp_label.visible = me != null
	_hp_label.text = "체력 %d" % int(ceil(game.my_hp)) + ("   우비 %d" % int(ceil(game.my_armor)) if game.my_armor > 0.0 else "")
	_hp_label.reset_size()
	_hp_label.position = Vector2(28, scr.y - 92 - touch_up)
	var st := PackedStringArray()
	if now < game.my_boost_until:
		st.append("운동화 %d초" % ceili(game.my_boost_until - now))
	if now < game.my_slow_until:
		st.append("거품! 느려짐 %d초" % ceili(game.my_slow_until - now))
	_status.text = " · ".join(st)
	_status.visible = alive and not st.is_empty()
	_status.reset_size()
	_status.position = Vector2(28, scr.y - 128 - touch_up)
	# 든 총 · 탄
	var wk: String = game.my_weapon()
	var fist: bool = wk == WPN.FIST
	var ay := scr.y - 80 - (260.0 if _touch else 0.0)
	if fist:
		_wpn_label.text = "맨손 밀치기"
		_ammo_label.text = "탄 없음"
		_alt_label.text = "총이나 탄약통을 주우세요 · 꾹 눌렀다 떼면 차징 돌진"
	else:
		var w: Dictionary = WPN.get_w(wk)
		var res := 0
		if game.cur < game.inv.size():
			res = int(game.inv[game.cur].res)
		_wpn_label.text = "%s%s  ·  %s" % [("%d " % (game.cur + 1)) if game.inv.size() > 1 and not _touch else "", String(w.name), String(w.kind)]
		_ammo_label.text = ("재장전…" if game.reload_t > 0.0 else "%d / %d" % [int(game.ammo), res])
		_alt_label.text = "1·2 키로 바꾸기" if game.inv.size() > 1 and not _touch else ""
	for l: Label in [_wpn_label, _ammo_label, _alt_label]:
		l.reset_size()
		l.visible = me != null
	_ammo_label.position = Vector2(scr.x - _ammo_label.size.x - 28, ay)
	_wpn_label.position = Vector2(scr.x - _wpn_label.size.x - 28, ay - 26)
	_alt_label.position = Vector2(scr.x - _alt_label.size.x - 28, ay + _ammo_label.size.y + 2)
	_update_slots(scr, ay - 34.0, me != null and alive and not game.picker_open)
	var btn_y: float = (_slot_box.position.y if _slot_box.visible else ay - 30.0) - 62.0
	if _reload_btn:
		_reload_btn.visible = alive and not fist
		_reload_btn.reset_size()
		_reload_btn.position = Vector2(scr.x - _reload_btn.size.x - 28, btn_y)
	if _swap_btn:
		_swap_btn.visible = alive and game.inv.size() >= 2
		_swap_btn.reset_size()
		_swap_btn.position = Vector2(scr.x - _swap_btn.size.x - 28 - (_reload_btn.size.x + 10.0 if _reload_btn else 0.0), btn_y)
	_pick_btn.visible = me != null and game.state == game.State.PLAYING
	_pick_btn.text = "닫기" if game._picker_hold else "다시 나올 때 무기"
	_pick_btn.reset_size()
	_pick_btn.position = Vector2(22, 74)
	# 가운데 글
	var txt := ""
	var sub := ""
	if game.state == game.State.COUNTDOWN:
		var c := ceili(game.countdown_time - game.state_time)
		txt = "%d" % c if c > 0 else "시작!"
		if game.is_client() and game.play_start_t < 0.0:
			txt = "…"
			sub = "다른 플레이어를 기다리는 중"
		elif me and not game.picked.has(me.slot):
			sub = "무기를 고르면 바로 움직일 수 있어요"
		else:
			sub = "움직여서 자리를 잡으세요! 쏘기는 %d초 뒤부터" % maxi(c, 0)
	elif game.state == game.State.PLAYING and game.state_time < 1.0 and game.elapsed < 1.5:
		txt = "시작!"
	elif game.state == game.State.ENDED:
		txt = String(game.winner_text)
	elif me and game.is_ko(me):
		var rs := maxf(float(game.ko_until.get(me.slot, 0.0)) - now, 0.0)
		txt = "흠뻑 젖었어요!  %d초 뒤 다시" % ceili(rs)
	_center.text = txt
	_center.visible = txt != ""
	_center.reset_size()
	_center.position = Vector2((scr.x - _center.size.x) * 0.5, scr.y * 0.17)
	_sub.text = sub
	_sub.visible = sub != ""
	_place_centered(_sub, scr.y * 0.17 + _center.size.y + 4.0)
	# 무기 고르기
	var show_pick: bool = game.picker_open and game.state != game.State.ENDED
	_picker.visible = show_pick
	if show_pick:
		var cd: bool = game.state == game.State.COUNTDOWN
		_picker_title.text = "무기를 고르세요" if cd else "다시 나올 때 무기"
		_picker_tip.text = "숫자 1~5 · 고르면 바로 움직일 수 있어요 (쏘기는 시작 뒤)" if cd else "숫자 1~5 · 다음에 다시 나올 때 그 무기로 · 경기장의 총·물병·탄약통도 주워요"
		var nx := String(game.next_weapon.get(me.slot, "")) if me else ""
		for k in _cards:
			var b: Button = _cards[k]
			b.modulate = Color(1.0, 0.85, 0.35) if k == nx else Color.WHITE
		_picker.reset_size()
		_picker.position = Vector2((scr.x - _picker.size.x) * 0.5, scr.y * 0.36)
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 점수표 (Tab · 끝)
	var ended: bool = game.state == game.State.ENDED
	var board: bool = (Input.is_key_pressed(KEY_TAB) and not ended) or (ended and not game.is_online_match())
	_board.visible = board
	if board:
		_fill_board()
		_board.reset_size()
		_board.position = Vector2((scr.x - _board.size.x) * 0.5, scr.y * 0.25)
	_ov.queue_redraw()


func _fill_board() -> void:
	for c in _board_grid.get_children():
		c.queue_free()
	for h in ["순위", "이름", "KO", "쓰러짐"]:
		_board_grid.add_child(UI.label(h, 15, UI.MUTED))
	var order: Array = game._solo_order()
	for i in order.size():
		var f: Fighter = order[i]
		var col: Color = Color(1.0, 0.85, 0.4) if f == game.human else (Teams.color(f.team) if f.team >= 0 else UI.CREAM)
		_board_grid.add_child(UI.label("%d" % (i + 1), 17, col))
		_board_grid.add_child(UI.label(f.display_name, 17, col))
		_board_grid.add_child(UI.label("%d" % int(game.kos.get(f.slot, 0)), 17, col))
		_board_grid.add_child(UI.label("%d" % int(game.deaths.get(f.slot, 0)), 17, col))


## 조준점·맞힘·저격 조준경·맞았을 때 물빛·체력 막대
func _draw_ov() -> void:
	var me: Fighter = game.human
	if me == null:
		return
	var scr := get_viewport_rect().size
	var c := scr * 0.5
	var wk: String = game.my_weapon()
	var w: Dictionary = WPN.get_w(wk)
	var alive: bool = not game.is_ko(me) and game.state != game.State.ENDED
	# 저격 조준경
	if wk == "sniper" and me.aiming and alive:
		var r := scr.y * 0.42
		var dark := Color(0, 0, 0, 0.82)
		_ov.draw_rect(Rect2(0, 0, c.x - r, scr.y), dark)
		_ov.draw_rect(Rect2(c.x + r, 0, scr.x - c.x - r, scr.y), dark)
		_ov.draw_rect(Rect2(c.x - r, 0, r * 2, c.y - r), dark)
		_ov.draw_rect(Rect2(c.x - r, c.y + r, r * 2, scr.y - c.y - r), dark)
		for i in 24:
			var a0 := TAU * i / 24.0
			var a1 := TAU * (i + 1) / 24.0
			var p0 := c + Vector2(cos(a0), sin(a0)) * r
			var p1 := c + Vector2(cos(a1), sin(a1)) * r
			var p2 := c + Vector2(cos(a0), sin(a0)) * (r + 400)
			var p3 := c + Vector2(cos(a1), sin(a1)) * (r + 400)
			_ov.draw_colored_polygon(PackedVector2Array([p0, p2, p3, p1]), dark)
		_ov.draw_arc(c, r, 0, TAU, 64, Color(0, 0, 0, 1), 6.0)
		_ov.draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0, 0, 0, 0.8), 2.0)
		_ov.draw_line(c - Vector2(0, r), c + Vector2(0, r), Color(0, 0, 0, 0.8), 2.0)
	# 맨손: 작은 원 + 차징 고리
	if alive and wk == WPN.FIST:
		_ov.draw_arc(c, 10.0, 0, TAU, 24, Color(1, 1, 1, 0.8), 2.0)
		if me.charging:
			var cr := me.get_charge_ratio()
			_ov.draw_arc(c, 22.0, -PI * 0.5, -PI * 0.5 + TAU * cr, 32, Color(1.0, 0.8, 0.3) if cr < 1.0 else Color(1.0, 0.4, 0.3), 4.0, true)
		alive = false
	# 조준점 (퍼짐만큼 벌어짐)
	if alive:
		var spread := float(w.aim) if me.aiming else float(w.hip)
		var gap := 6.0 + spread * 4.0
		var col := Color(1, 1, 1, 0.95) if game.reload_t <= 0.0 else Color(1, 1, 1, 0.4)
		if not (wk == "sniper" and me.aiming):
			for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				_ov.draw_line(c + d * gap, c + d * (gap + 9.0), Color(0, 0, 0, 0.6), 4.0)
				_ov.draw_line(c + d * gap, c + d * (gap + 9.0), col, 2.0)
		_ov.draw_circle(c, 2.0, col)
		if game.reload_t > 0.0:
			var f := 1.0 - float(game.reload_t) / float(w.reload)
			_ov.draw_arc(c, 24.0, -PI * 0.5, -PI * 0.5 + TAU * f, 32, Color(0.5, 0.85, 1.0, 0.9), 3.0, true)
		if float(w.spin) > 0.0 and game.spin > 0.0 and game.spin < 1.0:
			_ov.draw_arc(c, 30.0, -PI * 0.5, -PI * 0.5 + TAU * float(game.spin), 32, Color(1, 1, 1, 0.6), 2.0, true)
	# 맞힘 표시
	if game.hitmark_t > 0.0:
		var hc := Color(1.0, 0.35, 0.3) if game.hitmark_ko else Color(1, 1, 1)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var spread := 8.0 + 6.0 * clampf(float(game.hitmark_t) / (0.45 if game.hitmark_ko else 0.22), 0.0, 1.0)
			var start: Vector2 = c + d * spread
			var end: Vector2 = start + d * (12.0 if game.hitmark_ko else 8.0)
			_ov.draw_line(start, end, UI.INK, 6.0, true)
			_ov.draw_line(start, end, hc, 3.0, true)
	# 맞았을 때 가장자리 물빛 + 맞은 쪽 표시
	if game.hurt_t > 0.0:
		var a := float(game.hurt_t) / 0.5 * 0.45
		var e := 30.0
		var bc := Color(0.25, 0.55, 1.0, a)
		_ov.draw_rect(Rect2(0, 0, scr.x, e), bc)
		_ov.draw_rect(Rect2(0, scr.y - e, scr.x, e), bc)
		_ov.draw_rect(Rect2(0, 0, e, scr.y), bc)
		_ov.draw_rect(Rect2(scr.x - e, 0, e, scr.y), bc)
		var hd: Vector3 = game.hurt_dir
		if Vector2(hd.x, hd.z).length() > 0.1:
			var cb := me._camera_basis()
			var from := -hd                                  # 날아온 쪽
			var lx := from.dot(cb.x)
			var lz := from.dot(-cb.z)
			var ang := atan2(lx, lz)
			var dir := Vector2(sin(ang), -cos(ang))
			var p := c + dir * clampf(scr.y * 0.15, 72, 120)
			var wing := dir.orthogonal() * 19.0
			var arrow := PackedVector2Array([p + wing, p + dir * 13.0, p - wing])
			_ov.draw_polyline(arrow, Color(UI.INK, a * 2.0), 12, true)
			_ov.draw_polyline(arrow, Color(0.4, 0.91, 1, a * 2.0), 6, true)
	# 낮은 체력: 화면이 물에 젖은 듯
	if alive and game.my_hp < 40.0:
		var k: float = (40.0 - game.my_hp) / 40.0 * 0.25
		_ov.draw_rect(Rect2(Vector2.ZERO, scr), Color(0.2, 0.45, 0.9, k * 0.5))
	# 체력 막대 (+ 우비 막대)
	var bw := 260.0
	var by := scr.y - 46 - (330.0 if _touch else 0.0)
	_ov.draw_rect(Rect2(28, by, bw, 18), Color(0, 0, 0, 0.5))
	var hpk := clampf(float(game.my_hp) / 100.0, 0.0, 1.0)
	if game.hurt_t > 0.0:
		var prior := clampf(float(game.hp_before_hit) / 100.0, hpk, 1.0)
		var trail := lerpf(hpk, prior, smoothstep(0.0, 0.34, float(game.hurt_t)))
		_ov.draw_rect(Rect2(28, by, bw * trail, 18), Color("ffcf66"))
	_ov.draw_rect(Rect2(28, by, bw * hpk, 18), Color(0.35, 0.8, 1.0) if hpk > 0.35 else Color(1.0, 0.45, 0.4))
	for i in range(1, 4):
		var tick := Vector2(28 + bw * i / 4.0, by)
		_ov.draw_line(tick, tick + Vector2.DOWN * 18, Color(UI.INK, 0.55), 2.0)
	_ov.draw_rect(Rect2(28, by, bw, 18), Color(1, 1, 1, 0.8), false, 2.0)
	if game.my_armor > 0.0:
		var ak := clampf(float(game.my_armor) / float(game.ARMOR_ITEM), 0.0, 1.0)
		_ov.draw_rect(Rect2(28, by - 10, bw * ak, 7), Color(1.0, 0.88, 0.25))
		_ov.draw_rect(Rect2(28, by - 10, bw, 7), Color(1, 1, 1, 0.6), false, 1.0)
	# 맞았을 때 (크게 맞을수록 진한) 하얀 번쩍임
	if game.hurt_t > 0.38:
		_ov.draw_rect(Rect2(Vector2.ZERO, scr), Color(0.85, 0.93, 1.0, (game.hurt_t - 0.38) * 1.6))
