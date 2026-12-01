extends Control
## 물총 대작전 화면: 시간·내 순위(위), 쓰러뜨림 알림(오른쪽), 체력(왼쪽 아래), 무기·탄(오른쪽 아래),
## 조준점(가운데, 퍼짐·맞힘 표시, 저격 조준경), 맞으면 가장자리 물빛, 쓰러졌을 때·카운트다운 무기 고르기, Tab 점수표

const UI := preload("res://scripts/ui/ui_kit.gd")
const WPN := preload("res://games/water_battle/weapons.gd")
const Teams := preload("res://scripts/core/teams.gd")

var game

var _time: Label
var _rank: Label
var _feed: VBoxContainer
var _hp_label: Label
var _wpn_label: Label
var _ammo_label: Label
var _center: Label
var _picker: PanelContainer
var _picker_title: Label
var _cards := {}
var _board: PanelContainer
var _board_grid: GridContainer
var _ov: Control
var _touch := false
var _reload_btn: Button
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
	_wpn_label = UI.heading("", 18, UI.CREAM)
	UI.outline(_wpn_label, 6)
	add_child(_wpn_label)
	_ammo_label = UI.title("", 38, UI.CREAM)
	UI.outline(_ammo_label, 8)
	add_child(_ammo_label)
	_center = UI.title("", 40, UI.CREAM)
	UI.outline(_center, 10)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_center)
	_build_picker()
	_build_board()
	if _touch:
		_reload_btn = UI.plain_button("재장전")
		_reload_btn.focus_mode = Control.FOCUS_NONE
		_reload_btn.pressed.connect(func(): game.start_reload())
		add_child(_reload_btn)
	_pick_btn = UI.plain_button("무기 바꾸기 (다음에)")
	_pick_btn.focus_mode = Control.FOCUS_NONE
	_pick_btn.pressed.connect(func():
		game._picker_hold = not game._picker_hold
		game.picker_open = game._picker_hold
		if game.picker_open:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)
	add_child(_pick_btn)


func _build_picker() -> void:
	_picker = PanelContainer.new()
	_picker.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 24, 18, UI.INK, 5, 8))
	var v := UI.vbox(10)
	_picker.add_child(v)
	_picker_title = UI.title("무기를 고르세요", 34, UI.INK)
	_picker_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_picker_title)
	var row := UI.hbox(10)
	v.add_child(row)
	for i in WPN.LIST.size():
		var k: String = WPN.LIST[i]
		var w: Dictionary = WPN.W[k]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(176, 150)
		b.add_theme_font_size_override("font_size", 15)
		b.text = "%d\n%s\n%s\n\n%s" % [i + 1, String(w.name), String(w.kind), String(w.desc)]
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var kk := k
		b.pressed.connect(func(): game.choose_weapon(kk))
		row.add_child(b)
		_cards[k] = b
	var tip := UI.label("숫자 1~5 · 누르면 다음에 다시 나올 때 그 무기로", 15, UI.MUTED)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tip)
	_picker.visible = false
	add_child(_picker)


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
		if k >= KEY_1 and k <= KEY_5:
			game.choose_weapon(WPN.LIST[k - KEY_1])
		elif k == KEY_R:
			game.start_reload()


func _process(delta: float) -> void:
	if game == null:
		return
	var scr := get_viewport_rect().size
	var me: Fighter = game.human
	# 시간
	var left := 0.0
	if game.state == game.State.COUNTDOWN:
		left = game.TIME_LIMIT
	elif game.play_start_t > 0.0:
		left = maxf(game.TIME_LIMIT - (game.net_now() - game.play_start_t), 0.0)
	_time.text = "%d:%02d" % [int(left) / 60, int(left) % 60]
	_time.reset_size()
	_time.position = Vector2((scr.x - _time.size.x) * 0.5, 14)
	# 내 순위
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
		_rank.position = Vector2(scr.x - _rank.size.x - 20, 70)
	# 알림
	var now := Time.get_ticks_msec() / 1000.0
	for c in _feed.get_children():
		c.queue_free()
	for e in game.feed:
		if now - float(e[2]) > 6.0:
			continue
		var l := UI.label(String(e[0]), 17, e[1])
		UI.outline(l, 5)
		_feed.add_child(l)
	_feed.position = Vector2(scr.x - 360, 140)
	# 체력 · 탄
	var alive: bool = me != null and not game.is_ko(me)
	_hp_label.visible = me != null
	_hp_label.text = "물기 %d%%" % int(round(100.0 - game.my_hp)) if false else "체력 %d" % int(ceil(game.my_hp))
	_hp_label.reset_size()
	_hp_label.position = Vector2(28, scr.y - 92 - (190.0 if _touch else 0.0))
	var wk: String = game.my_weapon()
	var w: Dictionary = WPN.get_w(wk)
	_wpn_label.text = "%s  ·  %s" % [String(w.name), String(w.kind)]
	_wpn_label.reset_size()
	_ammo_label.text = ("재장전…" if game.reload_t > 0.0 else "%d / %d" % [int(game.ammo), int(w.mag)])
	_ammo_label.reset_size()
	var ay := scr.y - 80 - (260.0 if _touch else 0.0)
	_ammo_label.position = Vector2(scr.x - _ammo_label.size.x - 28, ay)
	_wpn_label.position = Vector2(scr.x - _wpn_label.size.x - 28, ay - 26)
	if _reload_btn:
		_reload_btn.visible = alive
		_reload_btn.reset_size()
		_reload_btn.position = Vector2(scr.x - _reload_btn.size.x - 28, ay - 70)
	_pick_btn.visible = me != null and game.state == game.State.PLAYING and alive
	_pick_btn.text = "닫기" if game._picker_hold else "무기 바꾸기 (다음에)"
	_pick_btn.reset_size()
	_pick_btn.position = Vector2(20, 16)
	# 가운데 글
	var txt := ""
	if game.state == game.State.COUNTDOWN:
		var c := ceili(game.countdown_time - game.state_time)
		txt = "%d" % c if c > 0 else "시작!"
	elif game.state == game.State.ENDED:
		txt = String(game.winner_text)
	elif me and game.is_ko(me):
		var rs := maxf(float(game.ko_until.get(me.slot, 0.0)) - game.net_now(), 0.0)
		txt = "흠뻑 젖었어요!  %d초 뒤 다시" % ceili(rs)
	_center.text = txt
	_center.visible = txt != ""
	_center.reset_size()
	_center.position = Vector2((scr.x - _center.size.x) * 0.5, scr.y * 0.2)
	# 무기 고르기
	var show_pick: bool = game.picker_open and game.state != game.State.ENDED
	_picker.visible = show_pick
	if show_pick:
		_picker_title.text = "무기를 고르세요" if game.state == game.State.COUNTDOWN else "다시 나올 때 무기"
		var nx := String(game.next_weapon.get(me.slot, "")) if me else ""
		for k in _cards:
			var b: Button = _cards[k]
			b.modulate = Color(1.0, 0.85, 0.35) if k == nx else Color.WHITE
		_picker.reset_size()
		_picker.position = Vector2((scr.x - _picker.size.x) * 0.5, scr.y * 0.34)
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 점수표 (Tab · 끝)
	var board: bool = Input.is_key_pressed(KEY_TAB) or game.state == game.State.ENDED
	_board.visible = board
	if board:
		_fill_board()
		_board.reset_size()
		_board.position = Vector2((scr.x - _board.size.x) * 0.5, scr.y * (0.32 if game.state == game.State.ENDED else 0.25))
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
			_ov.draw_line(c + d * 8.0, c + d * 16.0, hc, 3.0)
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
		if hd.length() > 0.1:
			var cb := me._camera_basis()
			var from := -hd                                  # 날아온 쪽
			var lx := from.dot(cb.x)
			var lz := from.dot(-cb.z)
			var ang := atan2(lx, lz)
			var p := c + Vector2(sin(ang), -cos(ang)) * 120.0
			_ov.draw_circle(p, 12.0, Color(0.3, 0.6, 1.0, a * 2.0))
	# 낮은 체력: 화면이 물에 젖은 듯
	if alive and game.my_hp < 40.0:
		var k: float = (40.0 - game.my_hp) / 40.0 * 0.25
		_ov.draw_rect(Rect2(Vector2.ZERO, scr), Color(0.2, 0.45, 0.9, k * 0.5))
	# 체력 막대
	var bw := 260.0
	var by := scr.y - 46 - (190.0 if _touch else 0.0)
	_ov.draw_rect(Rect2(28, by, bw, 18), Color(0, 0, 0, 0.5))
	var hpk := clampf(float(game.my_hp) / 100.0, 0.0, 1.0)
	_ov.draw_rect(Rect2(28, by, bw * hpk, 18), Color(0.35, 0.8, 1.0) if hpk > 0.35 else Color(1.0, 0.45, 0.4))
	_ov.draw_rect(Rect2(28, by, bw, 18), Color(1, 1, 1, 0.8), false, 2.0)
