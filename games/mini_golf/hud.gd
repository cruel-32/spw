extends "res://games/rock_dodge/hud.gd"
## 또르르 골프 화면
##   위: 홀 번호·파·남은 시간 / 그 아래: 홀 이름 / 가운데: 카운트다운·"버디!" 같은 큰 글자 / 아래: 힘 막대
##   왼쪽: 지금 순위 (총 타수) / 홀 사이·끝: 점수표 / 터치 기기: 오른쪽 아래 "치기" 버튼 (누르고 있다 떼기)

var _hole_label: Label
var _shot_btn: Button
var _up_btn: Button
var _down_btn: Button
var _view_toggle: Button
var _last_big := -10.0
var _last_c := ""
var _last_s := -1


func _ready() -> void:
	_touch = Fighter.touch_device()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help = _make_label(16)
	if _touch:
		_help.text = "화면을 끌어 시점·방향 · ▲▼ 띄우는 각도 · 치기 버튼을 누르고 있다 떼면 쳐요 (오래 누를수록 세게)"
	else:
		_help.text = "마우스 방향 · W/S 각도 · 클릭/Space 떼기 샷 · 휠 확대 · V 전체 · Q 취소 · Esc 커서%s" \
				% ("" if game.is_online_match() else " · R 재시작")
	_help.position = Vector2(22, 20)
	_help.clip_text = true
	_help.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_build_menu_bar()
	_build_result_box()
	_top = _make_label(24, true)
	_top.add_theme_constant_override("outline_size", 0)
	_top.add_theme_color_override("font_color", UI.CREAM)
	_top.add_theme_stylebox_override("normal", UI.box(UI.INK, 22, 20, UI.INK, 0, 4))
	_hole_label = _make_label(22, true)
	_hole_label.add_theme_constant_override("outline_size", 0)
	_hole_label.add_theme_color_override("font_color", UI.INK)
	_hole_label.add_theme_stylebox_override("normal", UI.box(UI.YELLOW, 16, 16, UI.INK, 3, 4))
	_center = _make_label(84, true)
	_center.add_theme_constant_override("outline_size", 16)
	_sub = _make_label(22, true)
	for i in 5:
		var l := _make_label(18)
		_feed_labels.append(l)
	if _touch:
		_shot_btn = UI.colored_button("치기", UI.PRIMARY, UI.PRIMARY_HOVER)
		_shot_btn.custom_minimum_size = Vector2(170, 170)
		_shot_btn.add_theme_font_size_override("font_size", 34)
		_shot_btn.focus_mode = Control.FOCUS_NONE
		_shot_btn.add_to_group("touch_block")
		_shot_btn.button_down.connect(func(): game.begin_charge())
		_shot_btn.button_up.connect(func(): game.release_charge())
		add_child(_shot_btn)
		for up in [true, false]:
			var b := UI.colored_button("▲" if up else "▼", UI.BLUE, UI.BLUE.lightened(0.15))
			b.custom_minimum_size = Vector2(92, 80)
			b.add_theme_font_size_override("font_size", 30)
			b.focus_mode = Control.FOCUS_NONE
			b.add_to_group("touch_block")
			add_child(b)
			if up:
				_up_btn = b
			else:
				_down_btn = b


## 오른쪽 위: 전체 보기 · 옵션 · (혼자) 다시 하기 · 나가기
func _build_menu_bar() -> void:
	var bar := UI.hbox(12)
	bar.add_to_group("touch_block")
	add_child(bar)
	_bar = bar
	_view_toggle = UI.pill_button("전체 보기", UI.BLUE)
	_view_toggle.focus_mode = Control.FOCUS_NONE
	_view_toggle.pressed.connect(func(): game.overview = not game.overview)
	bar.add_child(_view_toggle)
	bar.add_child(GameChat.button(game))
	bar.add_child(UI.options_button())
	if not game.is_online_match():
		var again := UI.pill_button("다시 하기", UI.YELLOW, UI.INK)
		again.pressed.connect(func(): game.restart_offline())
		bar.add_child(again)
	_leave_btn = UI.pill_button("나가기", UI.RED)
	_leave_btn.pressed.connect(_on_leave_pressed)
	bar.add_child(_leave_btn)


func _on_leave_pressed() -> void:
	var risky: bool = game.is_online_match() and game.state != PartyGame.State.ENDED
	if risky and _leave_armed <= 0.0:
		_leave_armed = 3.0
		_leave_btn.text = "정말 나가기? (기권)"
		return
	game.leave_to_menu()


func _process(delta: float) -> void:
	if game == null:
		return
	if _leave_armed > 0.0:
		_leave_armed -= delta
		if _leave_armed <= 0.0:
			_leave_btn.text = "나가기"
	var scr := _screen()
	if _bar:
		_bar.position = Vector2(scr.x - _bar.size.x - 22.0, 18.0)
		_help.size.x = maxf(0.0, _bar.position.x - _help.position.x - 12.0)
	_view_toggle.text = "공 보기" if game.overview else "전체 보기"
	_update_result_box()
	var h = game.hole()
	var me: int = game.me
	var top := "%d번 홀 / %d · 파 %d" % [int(game.hole_i) + 1, game.holes.size(), int(h.par)]
	if game.is_playing() and not game.in_break():
		top += "     %d초" % int(ceil(game.hole_time_left()))
	if int(game.teams) >= 2:
		var tt: Dictionary = game.team_totals()
		var parts := PackedStringArray()
		for t in int(game.teams):
			parts.append("%s %d타" % [Teams.SHORT[t], int(tt.get(t, 0))])
		top += "     " + " · ".join(parts)
	var ser: Dictionary = game.series()
	if int(ser.get("total", 1)) > 1:
		top = "라운드 %d/%d     " % [int(ser.round), int(ser.total)] + top
	_top.text = top
	_place_centered(_top, 52)
	_hole_label.text = String(game.Holes.NAMES.get(h.kind, ""))
	_place_centered(_hole_label, 96)

	var center := ""
	var sub := ""
	var col := UI.YELLOW
	var t_now := Time.get_ticks_msec() / 1000.0
	match game.state:
		PartyGame.State.COUNTDOWN:
			center = str(int(ceil(game.countdown_time - game.state_time)))
			sub = "방향을 정하고, 누르고 있다 떼면 쳐요. 적은 타수로 홀에 넣기!"
			if game.is_client() and game.play_start_t < 0.0:
				center = "…"
				sub = "다른 플레이어를 기다리는 중"
		PartyGame.State.PLAYING:
			if t_now - float(game.big_t) < 2.2:
				center = game.big_text
				col = game.big_col
				_center.pivot_offset = _center.size * 0.5
				_center.scale = Vector2.ONE * (1.0 + 0.3 * maxf(0.0, 1.0 - (t_now - float(game.big_t)) * 3.0))
			else:
				_center.scale = Vector2.ONE
			if game.in_break():
				center = "%d번 홀 끝" % (int(game.hole_i) + 1)
				col = UI.CREAM
				sub = "다음 홀까지 %d초" % int(ceil(maxf(float(game.break_until) - game.net_now(), 0.0)))
			elif me >= 0:
				var st := int(game.strokes.get(me, 0))
				if game.done.has(me):
					sub = "이번 홀 %d타 · 다른 사람을 기다려요" % st
				else:
					sub = "%d타째" % (st + 1)
				sub += "     합계 %d타 (%s)" % [game.total(me), _par_text(game.vs_par(me))]
		PartyGame.State.ENDED:
			center = game.winner_text
			sub = game.human_result
			_center.scale = Vector2.ONE
	_center.text = center
	_center.add_theme_color_override("font_color", col)
	_sub.text = sub
	_place_centered(_center, scr.y * 0.2)
	_place_centered(_sub, scr.y * 0.2 + 104)
	_play_sounds(center)

	var feed: Array = game.feed
	for i in _feed_labels.size():
		var l := _feed_labels[i]
		l.position = Vector2(22, scr.y - 190 - (feed.size() - 1 - i) * 28 if not _touch else 62 + i * 28)
		if i < feed.size():
			var e: Dictionary = feed[i]
			var c: Color = e["color"]
			c.a = clampf(1.0 - (t_now - float(e["time"]) - 5.0), 0.0, 1.0)
			l.text = e["text"]
			l.add_theme_color_override("font_color", c)
			l.visible = c.a > 0.0
		else:
			l.visible = false
	if _shot_btn:
		_shot_btn.visible = me >= 0 and game.state != PartyGame.State.ENDED
		_shot_btn.disabled = not game.can_shoot(me)
		_shot_btn.position = Vector2(scr.x - _shot_btn.size.x - 40.0, scr.y - _shot_btn.size.y - 40.0)
		var can: bool = me >= 0 and game.can_shoot(me) and not game.charging
		for b in [_up_btn, _down_btn]:
			b.visible = _shot_btn.visible
			b.disabled = not can
		_up_btn.position = Vector2(_shot_btn.position.x - _up_btn.size.x - 26.0, _shot_btn.position.y)
		_down_btn.position = Vector2(_up_btn.position.x, _shot_btn.position.y + _shot_btn.size.y - _down_btn.size.y)
		# 누르고 있는 동안 각도가 계속 바뀜
		if _up_btn.button_pressed:
			game.nudge_loft(delta)
		elif _down_btn.button_pressed:
			game.nudge_loft(-delta)
	queue_redraw()


static func _par_text(d: int) -> String:
	return "파" if d == 0 else "%+d" % d


func _draw() -> void:
	if game == null:
		return
	var scr := _screen()
	if game.state == PartyGame.State.ENDED or game.in_break():
		_draw_card(scr)
	else:
		_draw_standings(scr)
	_draw_power(scr)
	_draw_loft(scr)


## 아래 가운데 힘 막대 (칠 수 있을 때)
func _draw_power(scr: Vector2) -> void:
	var me: int = game.me
	if me < 0 or not game.can_shoot(me):
		return
	var w := minf(scr.x * 0.4, 420.0)
	var rect := Rect2(Vector2((scr.x - w) * 0.5, scr.y - (230.0 if _touch else 90.0)), Vector2(w, 26))
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.08, 0.1, 0.18, 0.55)
	frame.border_color = UI.INK
	frame.set_border_width_all(3)
	frame.set_corner_radius_all(13)
	draw_style_box(frame, rect.grow(4))
	var c: float = game.charge
	if c > 0.0:
		var fill := Rect2(rect.position, Vector2(rect.size.x * c, rect.size.y))
		var col := UI.GREEN.lerp(UI.YELLOW, clampf(c * 1.6, 0.0, 1.0)).lerp(UI.RED, clampf((c - 0.6) * 2.5, 0.0, 1.0))
		draw_rect(fill, col)
	var font := get_theme_default_font()
	var txt := "힘 %d%%" % int(c * 100.0) if game.charging else ("누르고 있다 떼면 쳐요" if not _touch else "")
	draw_string(font, rect.position + Vector2(0, -16), txt, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 18, UI.CREAM)


## 힘 막대 왼쪽: 띄우는 각도 막대 (0~60°) + 옆에서 본 각도 그림
func _draw_loft(scr: Vector2) -> void:
	var me: int = game.me
	if me < 0 or not game.can_shoot(me):
		return
	var w := minf(scr.x * 0.4, 420.0)
	var bottom := scr.y - (230.0 if _touch else 90.0) + 26.0
	var x := (scr.x - w) * 0.5 - 70.0
	var h := 120.0
	var rect := Rect2(Vector2(x, bottom - h), Vector2(22, h))
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.08, 0.1, 0.18, 0.55)
	frame.border_color = UI.INK
	frame.set_border_width_all(3)
	frame.set_corner_radius_all(11)
	draw_style_box(frame, rect.grow(4))
	var u: float = float(game.loft) / float(game.MAX_LOFT)
	if u > 0.0:
		draw_rect(Rect2(Vector2(rect.position.x, rect.end.y - h * u), Vector2(rect.size.x, h * u)), UI.BLUE.lightened(0.2))
	# 옆에서 본 각도: 바닥 선 + 띄우는 방향 선
	var o := Vector2(x - 58.0, bottom - 8.0)
	var a := deg_to_rad(float(game.loft))
	draw_line(o, o + Vector2(46, 0), Color(UI.CREAM, 0.8), 3.0)
	draw_line(o, o + Vector2(cos(a), -sin(a)) * 46.0, UI.YELLOW, 5.0)
	draw_circle(o, 6.0, Color(1, 1, 1))
	var font := get_theme_default_font()
	draw_string(font, Vector2(x - 44.0, bottom - h - 16.0), "각도 %d°" % int(round(float(game.loft))), HORIZONTAL_ALIGNMENT_CENTER, 110, 18, UI.CREAM)


## 왼쪽: 지금 순위 (총 타수)
func _draw_standings(scr: Vector2) -> void:
	var order: Array = game.standings()
	var font := get_theme_default_font()
	var x := 22.0
	var y := 150.0
	var n := mini(order.size(), 6)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.08, 0.1, 0.18, 0.5)
	panel.set_corner_radius_all(12)
	draw_style_box(panel, Rect2(Vector2(x - 8, y - 26), Vector2(250, 30 + (n + 1) * 26)))
	draw_string(font, Vector2(x, y), "순위 (총 타수)", HORIZONTAL_ALIGNMENT_LEFT, 240, 17, UI.YELLOW)
	var shown_me := false
	for i in order.size():
		var f: Fighter = order[i]
		var mine: bool = f.slot == game.me
		if i >= n and not mine:
			continue
		if i >= n and mine:
			y += 6
		shown_me = shown_me or mine
		y += 26
		var col := UI.YELLOW if mine else UI.CREAM
		var mark := "✔ " if game.done.has(f.slot) else ""
		draw_circle(Vector2(x + 6, y - 6), 6, f.body_color)
		draw_string(font, Vector2(x + 18, y), "%d. %s%s" % [i + 1, mark, f.display_name], HORIZONTAL_ALIGNMENT_LEFT, 160, 17, col)
		draw_string(font, Vector2(x + 170, y), "%d (%s)" % [game.total(f.slot), _par_text(game.vs_par(f.slot))], HORIZONTAL_ALIGNMENT_RIGHT, 70, 17, col)


## 점수표 (홀 사이·끝): 이름 · 홀마다 타수 · 합계
func _draw_card(scr: Vector2) -> void:
	var order: Array = game.standings()
	var holes: int = game.holes.size()
	var font := get_theme_default_font()
	var cw := 46.0
	var name_w := 180.0
	var w := name_w + cw * (holes + 1) + 70.0
	var rows := order.size() + 2
	var rh := 30.0
	var x := (scr.x - w) * 0.5
	var y := scr.y * 0.2 + 150.0
	if game.state == PartyGame.State.ENDED:
		y = scr.y * 0.2 + 140.0
	y = minf(y, scr.y - rows * rh - (130.0 if game.state == PartyGame.State.ENDED else 30.0))
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(UI.CREAM, 0.95)
	panel.border_color = UI.INK
	panel.set_border_width_all(3)
	panel.set_corner_radius_all(14)
	draw_style_box(panel, Rect2(Vector2(x - 14, y - 10), Vector2(w + 28, rows * rh + 16)))
	var yy := y + 20
	draw_string(font, Vector2(x, yy), "홀", HORIZONTAL_ALIGNMENT_LEFT, name_w, 17, UI.MUTED)
	for i in holes:
		var cur: bool = i == int(game.hole_i)
		draw_string(font, Vector2(x + name_w + i * cw, yy), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, cw, 17, UI.RED if cur else UI.MUTED)
	draw_string(font, Vector2(x + name_w + holes * cw, yy), "합계", HORIZONTAL_ALIGNMENT_CENTER, cw + 30, 17, UI.MUTED)
	yy += rh
	draw_string(font, Vector2(x, yy), "파", HORIZONTAL_ALIGNMENT_LEFT, name_w, 17, UI.MUTED)
	for i in holes:
		draw_string(font, Vector2(x + name_w + i * cw, yy), str(int(game.holes[i].par)), HORIZONTAL_ALIGNMENT_CENTER, cw, 17, UI.MUTED)
	draw_string(font, Vector2(x + name_w + holes * cw, yy), str(game.par_total(holes)), HORIZONTAL_ALIGNMENT_CENTER, cw + 30, 17, UI.MUTED)
	for r in order.size():
		var f: Fighter = order[r]
		yy += rh
		var mine: bool = f.slot == game.me
		if mine:
			draw_rect(Rect2(Vector2(x - 6, yy - 21), Vector2(w + 12, rh - 2)), Color(UI.YELLOW, 0.35))
		draw_circle(Vector2(x + 6, yy - 6), 6, f.body_color)
		draw_string(font, Vector2(x + 18, yy), "%d. %s" % [r + 1, f.display_name], HORIZONTAL_ALIGNMENT_LEFT, name_w - 20, 17, UI.INK)
		var c: Array = game.card.get(f.slot, [])
		for i in holes:
			if i >= c.size():
				continue
			var v := int(c[i])
			var p := int(game.holes[i].par)
			var col := UI.INK
			if v < p:
				col = UI.RED
			elif v > p:
				col = UI.BLUE
			draw_string(font, Vector2(x + name_w + i * cw, yy), str(v), HORIZONTAL_ALIGNMENT_CENTER, cw, 18, col)
		draw_string(font, Vector2(x + name_w + holes * cw, yy), "%d (%s)" % [game.total(f.slot), _par_text(game.vs_par(f.slot))],
				HORIZONTAL_ALIGNMENT_CENTER, cw + 40, 18, UI.INK)


func _play_sounds(center: String) -> void:
	if center != _last_c and game.state == PartyGame.State.COUNTDOWN and center.is_valid_int():
		Sfx.play("count_tick")
	if game.state != _last_s and game.state == PartyGame.State.ENDED:
		var order: Array = game.standings()
		if game.me >= 0 and not order.is_empty() and game.total(game.me) == game.total((order[0] as Fighter).slot):
			Sfx.play("win")
		else:
			Sfx.play("whistle")
	_last_c = center
	_last_s = game.state
