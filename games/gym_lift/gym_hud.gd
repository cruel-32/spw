extends "res://games/rock_dodge/hud.gd"
## 헬창 3대 측정하기 화면 (다른 파티 게임과 같은 틀: 왼쪽 위 조작 안내, 오른쪽 위 채팅·옵션·다시 하기·나가기, 끝나면 결과)
##   위 가운데: 종목·단계·남은 시간 · 오른쪽: 3대 기록표 · 아래 가운데: 무게 정하기
##   미니게임: 스쿼트 = 양쪽 표식(초록 ↑ 올려! / 빨강 ✕ 참아!) · 벤치 = 양쪽 원형 게이지 · 데드 = 연타 게이지
##   왼쪽·오른쪽 큰 버튼 (마우스·터치), 키보드 A/← · D/→

const Logic := preload("res://games/gym_lift/lift_logic.gd")
const GO_COL := Color(0.2, 0.85, 0.35)
const NO_COL := Color(0.95, 0.25, 0.25)

var _title: Label
var _board: PanelContainer
var _grid: GridContainer
var _setup: PanelContainer
var _setup_title: Label
var _setup_kg: Label
var _setup_diff: Label
var _ready_btn: Button
var _btn_l: Button
var _btn_r: Button
var _ov: Control
var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch = Fighter.touch_device()
	_font = UI.DISPLAY_FONT
	_ov = Control.new()
	_ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ov.draw.connect(_draw_ov)
	add_child(_ov)
	_help = _make_label(16)
	_help.text = "왼쪽 버튼 A·← · 오른쪽 버튼 D·→ (화면 버튼도 됨)\n무게 W·S (↑↓) · Enter 준비 완료" if not _touch else "화면 아래 왼쪽·오른쪽 버튼으로"
	_help.position = Vector2(22, 20)
	_build_menu_bar()
	if _view_btn:
		_view_btn.visible = false
	_build_result_box()
	_title = UI.heading("", 26, UI.CREAM)
	_title.add_theme_stylebox_override("normal", UI.box(UI.INK, 22, 20, UI.INK, 0, 4))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_title)
	_center = _make_label(72, true)
	_center.add_theme_color_override("font_color", UI.YELLOW)
	_center.add_theme_constant_override("outline_size", 14)
	_sub = _make_label(22, true)
	_build_board()
	_build_setup()
	_btn_l = _big_button("◀ 왼쪽", 0)
	_btn_r = _big_button("오른쪽 ▶", 1)


func _big_button(text: String, side: int) -> Button:
	var b := UI.colored_button(text, UI.BLUE, UI.BLUE.lightened(0.15))
	b.custom_minimum_size = Vector2(230, 110)
	b.add_theme_font_size_override("font_size", 30)
	b.focus_mode = Control.FOCUS_NONE
	b.add_to_group("touch_block")
	b.button_down.connect(func(): game.press(side))
	add_child(b)
	return b


func _build_board() -> void:
	_board = PanelContainer.new()
	_board.add_theme_stylebox_override("panel", UI.box(Color(0.1, 0.12, 0.2, 0.82), 16, 12, Color(1, 1, 1, 0.3), 2, 0))
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 2)
	_board.add_child(_grid)
	add_child(_board)


func _build_setup() -> void:
	_setup = PanelContainer.new()
	_setup.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 22, 16, UI.INK, 4, 6))
	_setup.add_to_group("touch_block")
	var v := UI.vbox(6)
	_setup.add_child(v)
	_setup_title = UI.heading("", 24, UI.INK)
	_setup_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_setup_title)
	_setup_kg = UI.title("", 54, UI.INK)
	_setup_kg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_setup_kg)
	_setup_diff = UI.label("", 17, UI.MUTED)
	_setup_diff.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_setup_diff)
	var row := UI.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	for d in [-25, -5, 5, 25]:
		var b := UI.pill_button(("%+d" % d) + "kg", UI.RED if d > 0 else UI.BLUE)
		b.focus_mode = Control.FOCUS_NONE
		var dd: int = d
		b.pressed.connect(func(): game.change_add(dd))
		row.add_child(b)
	_ready_btn = UI.colored_button("준비 완료", UI.CTA, UI.CTA_HOVER)
	_ready_btn.custom_minimum_size = Vector2(260, 54)
	_ready_btn.add_theme_font_size_override("font_size", 22)
	_ready_btn.focus_mode = Control.FOCUS_NONE
	_ready_btn.pressed.connect(func(): game.set_ready(not game.ready_.has(game.my_slot)))
	var rr := UI.hbox(0)
	rr.alignment = BoxContainer.ALIGNMENT_CENTER
	rr.add_child(_ready_btn)
	v.add_child(rr)
	add_child(_setup)


static func diff_name(add: int) -> String:
	if add <= 0:
		return "기본 무게 — 가볍게 몸풀기"
	if add <= 30:
		return "조금 무겁다"
	if add <= 70:
		return "빡세다"
	if add <= 105:
		return "지옥 난이도"
	if add < 150:
		return "인간 한계 도전"
	return "+150 — 전설의 헬창 (거의 불가능)"


func _process(delta: float) -> void:
	if game == null:
		return
	_tick_leave(delta)
	var scr := _screen()
	if _bar:
		_bar.position = Vector2(scr.x - _bar.size.x - 22.0, 18.0)
	_update_result_box()
	var now: float = game.net_now()
	var ph: String = game.phase
	var l: int = game.lift
	var lname: String = game.LIFTS[l].name
	var left := maxf(float(game.phase_end) - now, 0.0)
	var lg = game.logic if game.logic and game._logic_lift == l else null
	var att: int = int(game.attempt)
	var ln := "%d/3 %s %d차 시도" % [l + 1, lname, att + 1]
	match ph:
		"setup":
			_title.text = "%s · 무게 정하기 %d초" % [ln, ceili(left)]
		"count":
			_title.text = "%s · 준비" % ln
		"lift":
			_title.text = "%s · 남은 시간 %.1f초" % [ln, lg.time_left() if lg else left]
		"result":
			_title.text = "%s · 결과" % ln
		"done":
			_title.text = "3대 측정 끝!"
		_:
			_title.text = "헬창 3대 측정하기"
	_place_centered(_title, 14)
	# 기록표
	_fill_board()
	if int(game.teams) >= 2:
		for tm in int(game.teams):
			_grid.add_child(UI.label(Teams.team_name(tm), 15, Teams.color(tm).lightened(0.35)))
			for i in 3:
				_grid.add_child(UI.label("", 14, UI.CREAM))
			_grid.add_child(UI.label("%d" % game.team_total(tm), 15, Teams.color(tm).lightened(0.35)))
	_board.reset_size()
	_board.position = Vector2(scr.x - _board.size.x - 20, (_bar.position.y + _bar.size.y + 12.0) if _bar else 70.0)
	# 무게 정하기
	var me: int = game.my_slot
	var show_setup: bool = ph == "setup" and me >= 0
	_setup.visible = show_setup
	if show_setup:
		var add := int(game.adds[me][l])
		var rd: bool = game.ready_.has(me)
		if att == 0:
			_setup_title.text = "%s 1차 시도 무게를 정하세요 (기본 %dkg, 5kg 씩 최대 +150)" % [lname, int(game.LIFTS[l].base)]
		else:
			var prev: Dictionary = game.tries[me][l][0]
			var pt := ("1차 %dkg 성공 — 더 무겁게 도전해도 1차 기록은 남아요" % int(prev.kg)) if bool(prev.get("ok", false)) else "1차 실패 — 한 번 더 기회!"
			_setup_title.text = "%s 2차 시도 (%s)" % [lname, pt]
		_setup_kg.text = "%dkg  (+%d)" % [int(game.LIFTS[l].base) + add, add]
		_setup_diff.text = diff_name(add) + ("  ·  준비 완료! 다른 사람을 기다려요" if rd else "")
		_ready_btn.text = "준비 취소" if rd else "준비 완료"
		_setup.reset_size()
		_setup.position = Vector2((scr.x - _setup.size.x) * 0.5, scr.y - _setup.size.y - 30)
	# 큰 버튼
	var lifting: bool = (ph == "count" or ph == "lift") and lg != null and not lg.done
	_btn_l.visible = lifting
	_btn_r.visible = lifting
	_btn_l.position = Vector2(30, scr.y - _btn_l.size.y - 30)
	_btn_r.position = Vector2(scr.x - _btn_r.size.x - 30, scr.y - _btn_r.size.y - 30)
	# 가운데 글
	var c := ""
	var sub := ""
	match ph:
		"count":
			var n := ceili(float(game.go_t) - now)
			c = str(n) if n > 0 else "시작!"
			sub = ["초록 ↑ 이면 그쪽 버튼을 빨리! 빨강 ✕ 이면 참기 — 둘 다 한 칸씩 올라가요",
				"바늘이 도는 쪽만! 색칠된 곳(가운데일수록 좋음)에 올 때 그쪽 버튼, 왼쪽·오른쪽 번갈아",
				"신호 뒤에 왼쪽·오른쪽 번갈아 연타! 같은 쪽 연달아는 무효, 미리 누르면 부정 출발"][l]
			if l == 2 and lg and lg.dl_false:
				sub = "부정 출발! 게이지가 깎였어요"
		"lift":
			if lg and lg.done:
				c = "성공!" if lg.ok else "실패…"
				sub = lg.why
		"result":
			if me >= 0:
				var r: Dictionary = game.cur[me]
				if not r.is_empty():
					c = ("성공! %dkg" % int(r.kg)) if bool(r.ok) else "실패…"
					if att == 0:
						sub = ("2차 시도에서 더 무겁게 도전할 수 있어요" if bool(r.ok) else String(r.why) + " — 2차 시도에서 한 번 더!")
					else:
						var best: Dictionary = game.results[me][l]
						sub = ("%s 기록 %dkg · 3대 합계 %dkg" % [lname, int(best.kg), game.total_of(me)]) if bool(best.get("ok", false)) else String(r.why)
		"done":
			c = ""
			sub = String(game.winner_text)
	_center.text = c
	_center.visible = c != ""
	_center.add_theme_color_override("font_color", UI.YELLOW if c != "실패…" else Color(0.7, 0.8, 1.0))
	_place_centered(_center, scr.y * 0.12)
	_sub.text = sub
	_sub.visible = sub != ""
	_place_centered(_sub, scr.y * 0.12 + (_center.size.y if c != "" else 0.0) + 4.0)
	_ov.queue_redraw()


func _fill_board() -> void:
	for ch in _grid.get_children():
		ch.queue_free()
	for h in ["이름", "S", "B", "D", "3대"]:
		_grid.add_child(UI.label(h, 14, UI.MUTED))
	var order: Array = game._order()
	for f: Fighter in order:
		var col: Color = Color(1.0, 0.85, 0.4) if f.slot == game.my_slot else UI.CREAM
		_grid.add_child(UI.label(f.display_name, 16, col if f.team < 0 or f.slot == game.my_slot else Teams.color(f.team).lightened(0.35)))
		for l in 3:
			var r: Dictionary = game.results[f.slot][l]
			var t := "-"
			var cc := col
			if not r.is_empty():
				t = str(r.kg) if bool(r.ok) else "✗"
				cc = Color(0.55, 1.0, 0.6) if bool(r.ok) else Color(1.0, 0.5, 0.5)
			# 지금 종목의 이번 시도 (아직 결과 전): 시도 무게. 2차면 1차 기록 옆에
			var pre := (t + "→") if not r.is_empty() else ""
			if l == game.lift and (game.cur[f.slot] as Dictionary).is_empty():
				if game.phase == "setup":
					t = pre + ("%d✓" if game.ready_.has(f.slot) else "%d…") % game.weight_of(f.slot, l)
				elif game.phase == "count" or game.phase == "lift":
					t = pre + "%d" % game.weight_of(f.slot, l)
			_grid.add_child(UI.label(t, 16, cc))
		_grid.add_child(UI.label("%d" % game.total_of(f.slot), 16, col))


func _draw() -> void:
	pass


# ================================================================ 미니게임 그림
func _draw_ov() -> void:
	var lg = game.logic if game.logic and game._logic_lift == game.lift else null
	if lg == null or not (game.phase == "count" or game.phase == "lift"):
		return
	var scr := _screen()
	# 시간 막대
	if lg.started:
		var tk: float = lg.time_left() / lg.duration()
		var w := scr.x * 0.4
		var x0 := (scr.x - w) * 0.5
		_ov.draw_rect(Rect2(x0, 64, w, 10), Color(0, 0, 0, 0.45))
		_ov.draw_rect(Rect2(x0, 64, w * tk, 10), Color(1.0, 0.85, 0.3) if tk > 0.3 else Color(1.0, 0.4, 0.35))
	match lg.kind:
		0:
			_draw_squat(lg, scr)
		1:
			_draw_bench(lg, scr)
		_:
			_draw_dead(lg, scr)
	_draw_tilt(lg, scr)


## 바 기울기 (화면 아래 가운데): 수평이면 초록, 기울수록 빨강
func _draw_tilt(lg, scr: Vector2) -> void:
	var c := Vector2(scr.x * 0.5, scr.y - 70)
	var tl: float = lg.tilt()
	var a := -tl * 0.45
	var dir := Vector2(cos(a), sin(a))
	var col := Color(0.35, 0.95, 0.45).lerp(Color(1.0, 0.3, 0.3), clampf(absf(tl), 0.0, 1.0))
	_ov.draw_line(c - dir * 130, c + dir * 130, Color(0, 0, 0, 0.6), 12.0)
	_ov.draw_line(c - dir * 130, c + dir * 130, col, 7.0)
	for s: float in [-1.0, 1.0]:
		_ov.draw_circle(c + dir * 130 * s, 16, Color(0.15, 0.15, 0.2))
	_ov.draw_string(_font, c + Vector2(-60, 34), "바 기울기", HORIZONTAL_ALIGNMENT_CENTER, 120, 16, Color(1, 1, 1, 0.85))


func _side_x(scr: Vector2, s: int) -> float:
	return scr.x * (0.27 if s == 0 else 0.73)


## 스쿼트: 양쪽 표식 카드 + 가운데 진행 막대 하나 (양쪽 합산)
func _draw_squat(lg, scr: Vector2) -> void:
	for s in 2:
		var cx := _side_x(scr, s)
		var cy := scr.y * 0.45
		var box := Rect2(cx - 95, cy - 95, 190, 190)
		_ov.draw_rect(box, Color(0, 0, 0, 0.3))
		_ov.draw_rect(box, Color(1, 1, 1, 0.35), false, 3.0)
		var card: Dictionary = lg.sq_card[s]
		if not card.is_empty():
			var life := 1.0 - (float(lg.t) - float(card.t0)) / float(card.life)
			if String(card.type) == "go":
				_ov.draw_circle(Vector2(cx, cy), 80, GO_COL)
				_ov.draw_arc(Vector2(cx, cy), 88, -PI * 0.5, -PI * 0.5 + TAU * life, 40, Color(1, 1, 1, 0.9), 6.0)
				var pts := PackedVector2Array([Vector2(cx, cy - 55), Vector2(cx + 42, cy - 5), Vector2(cx + 16, cy - 5), Vector2(cx + 16, cy + 45),
						Vector2(cx - 16, cy + 45), Vector2(cx - 16, cy - 5), Vector2(cx - 42, cy - 5)])
				_ov.draw_colored_polygon(pts, Color(1, 1, 1))
				_ov.draw_string(_font, Vector2(cx - 80, cy + 125), "올려!", HORIZONTAL_ALIGNMENT_CENTER, 160, 34, GO_COL)
			else:
				_ov.draw_rect(Rect2(cx - 75, cy - 75, 150, 150), NO_COL)
				_ov.draw_line(Vector2(cx - 45, cy - 45), Vector2(cx + 45, cy + 45), Color(1, 1, 1), 16.0)
				_ov.draw_line(Vector2(cx + 45, cy - 45), Vector2(cx - 45, cy + 45), Color(1, 1, 1), 16.0)
				_ov.draw_string(_font, Vector2(cx - 80, cy + 125), "참아!", HORIZONTAL_ALIGNMENT_CENTER, 160, 34, NO_COL)
		else:
			_ov.draw_string(_font, Vector2(cx - 80, cy + 10), "…", HORIZONTAL_ALIGNMENT_CENTER, 160, 40, Color(1, 1, 1, 0.4))
		# 최근 판정 반짝임
		for e in lg.events:
			if int(e[0]) == s and float(lg.t) - float(e[2]) < 0.3:
				var col := Color(0.4, 1.0, 0.5, 0.5) if String(e[1]) == "good" or String(e[1]) == "pass" else Color(1.0, 0.3, 0.3, 0.5)
				_ov.draw_rect(box.grow(10), col, false, 8.0)
			if String(e[1]) == "pass" and int(e[0]) == s and float(lg.t) - float(e[2]) < 0.5:
				_ov.draw_string(_font, Vector2(cx - 80, cy + 10), "잘 참았어!", HORIZONTAL_ALIGNMENT_CENTER, 160, 30, Color(0.5, 1.0, 0.6))
		_ov.draw_string(_font, Vector2(cx - 80, cy - 110), ["왼쪽 (A·←)", "오른쪽 (D·→)"][s], HORIZONTAL_ALIGNMENT_CENTER, 160, 18, Color(1, 1, 1, 0.9))
	# 진행 막대 하나 (위 가운데, 가로 — 인형을 가리지 않게): '올려!' 를 누르거나 '참아!' 를 참고 넘기면 한 칸씩
	var bw := 420.0
	var by := 112.0                         # 위 제목·시간 막대 밑 (아래 가운데는 바 기울기 표시)
	var bx := (scr.x - bw) * 0.5
	_ov.draw_rect(Rect2(bx, by, bw, 26), Color(0, 0, 0, 0.55))
	var pk := float(lg.sq_total)
	_ov.draw_rect(Rect2(bx, by, bw * pk, 26), Color(1.0, 0.8, 0.3))
	for k in range(1, int(lg.sq_need)):
		var xx := bx + bw * float(k) / float(lg.sq_need)
		_ov.draw_line(Vector2(xx, by), Vector2(xx, by + 26), Color(0, 0, 0, 0.35), 2.0)
	_ov.draw_string(_font, Vector2(scr.x * 0.5 - 150, by - 8), "들어 올리기 %d / %d" % [roundi(pk * float(lg.sq_need)), int(lg.sq_need)], HORIZONTAL_ALIGNMENT_CENTER, 300, 22, Color(1, 1, 1))


## 벤치프레스: 원형 게이지 둘 (색칠된 영역: 바깥 노랑·안 주황·가운데 빨강), 바늘, 지금 누를 쪽 강조
func _draw_bench(lg, scr: Vector2) -> void:
	for s in 2:
		var c := Vector2(_side_x(scr, s), scr.y * 0.45)
		var r := 95.0
		var active: bool = lg.bp_active == s and lg.bp_hold <= 0.0
		var full: bool = float(lg.bp_prog[s]) >= 1.0
		var judging: bool = lg.bp_active == s and lg.bp_hold > 0.0       # 방금 누른 쪽 (판정 보여 주는 중)
		# 지금 누를 쪽만 또렷하게. 차례가 아닌 쪽·다 든 쪽은 흐리게 + 바늘 멈춤 (헷갈리지 않게)
		var a: float = 1.0 if active or judging else 0.22
		_ov.draw_circle(c, r + 14, Color(0, 0, 0, 0.45 if active else 0.6))
		_ov.draw_arc(c, r, 0, TAU, 64, Color(1, 1, 1, 0.25 * a), 18.0)
		if not full:
			var zc := deg_to_rad(float(lg.bp_zone[s]) - 90.0)
			var w := deg_to_rad(float(lg.bp_ok_w))
			_ov.draw_arc(c, r, zc - w, zc + w, 32, Color(1.0, 0.85, 0.25, a), 18.0)
			_ov.draw_arc(c, r, zc - w * 0.55, zc + w * 0.55, 24, Color(1.0, 0.55, 0.2, a), 18.0)
			_ov.draw_arc(c, r, zc - w * 0.2, zc + w * 0.2, 12, Color(1.0, 0.2, 0.25, a), 18.0)
			var na := deg_to_rad(float(lg.bp_ang[s]) - 90.0)
			var tip := c + Vector2(cos(na), sin(na)) * (r + 10)
			_ov.draw_line(c, tip, Color(0, 0, 0, 0.7 * a), 8.0)
			_ov.draw_line(c, tip, Color(1, 1, 1, a), 4.0)
			_ov.draw_circle(c, 9, Color(1, 1, 1, maxf(a, 0.4)))
		if full:
			_ov.draw_string(_font, c + Vector2(-80, 14), "완료 ✓", HORIZONTAL_ALIGNMENT_CENTER, 160, 36, Color(0.55, 1.0, 0.6))
		elif not active and not judging:
			_ov.draw_string(_font, c + Vector2(-80, r + 56), "기다려", HORIZONTAL_ALIGNMENT_CENTER, 160, 26, Color(1, 1, 1, 0.5))
		if active:
			_ov.draw_arc(c, r + 22, 0, TAU, 64, Color(0.4, 0.9, 1.0, 0.6 + 0.3 * sin(float(lg.t) * 10.0)), 5.0)
			_ov.draw_string(_font, c + Vector2(-80, r + 56), "지금!", HORIZONTAL_ALIGNMENT_CENTER, 160, 30, Color(0.5, 0.95, 1.0))
		var last := String(lg.bp_last[s])
		if last != "":
			var names := {"perfect": "완벽!", "good": "좋아!", "ok": "통과", "miss": "놓침!"}
			var cols := {"perfect": Color(1.0, 0.4, 0.4), "good": Color(1.0, 0.7, 0.3), "ok": Color(1.0, 0.9, 0.4), "miss": Color(0.7, 0.8, 1.0)}
			_ov.draw_string(_font, c + Vector2(-80, 12), String(names[last]), HORIZONTAL_ALIGNMENT_CENTER, 160, 30, cols[last])
		# 진행 (아래 막대)
		var pk := float(lg.bp_prog[s])
		_ov.draw_rect(Rect2(c.x - 90, c.y - r - 46, 180, 14), Color(0, 0, 0, 0.45))
		_ov.draw_rect(Rect2(c.x - 90, c.y - r - 46, 180 * pk, 14), Color(1.0, 0.8, 0.3))
		_ov.draw_string(_font, c + Vector2(-80, -r - 54), ["왼쪽 (A·←)", "오른쪽 (D·→)"][s], HORIZONTAL_ALIGNMENT_CENTER, 160, 18, Color(1, 1, 1, 0.9))


## 데드리프트: 가운데 큰 게이지(목표선) + 양손 연타 막대
func _draw_dead(lg, scr: Vector2) -> void:
	var cx := scr.x * 0.2                   # 인형을 가리지 않게 왼쪽에
	var top := scr.y * 0.22
	var h := scr.y * 0.42
	var w := 70.0
	_ov.draw_rect(Rect2(cx - w * 0.5, top, w, h), Color(0, 0, 0, 0.5))
	var g: float = lg.dl_gauge
	var gk := clampf(g, 0.0, 1.0)
	_ov.draw_rect(Rect2(cx - w * 0.5, top + h * (1.0 - gk), w, h * gk), Color(1.0, 0.55, 0.2).lerp(Color(1.0, 0.95, 0.3), gk))
	if g < 0.0:
		_ov.draw_rect(Rect2(cx - w * 0.5, top + h, w, h * -g * 0.5), Color(0.9, 0.2, 0.2, 0.8))
	_ov.draw_line(Vector2(cx - w * 0.5 - 14, top), Vector2(cx + w * 0.5 + 14, top), Color(1, 1, 1), 4.0)
	_ov.draw_string(_font, Vector2(cx - 80, top - 10), "목표", HORIZONTAL_ALIGNMENT_CENTER, 160, 20, Color(1, 1, 1))
	for s in 2:
		var n: int = (lg.dl_taps[s] as Array).size()
		var bx := cx + (110.0 if s == 1 else -150.0)
		var k := clampf(n / 7.0, 0.0, 1.0)
		_ov.draw_rect(Rect2(bx, top + h * 0.3, 40, h * 0.7), Color(0, 0, 0, 0.4))
		_ov.draw_rect(Rect2(bx, top + h - h * 0.7 * k, 40, h * 0.7 * k), Color(0.5, 0.85, 1.0))
		_ov.draw_string(_font, Vector2(bx - 60, top + h + 26), ["왼손", "오른손"][s], HORIZONTAL_ALIGNMENT_CENTER, 160, 18, Color(1, 1, 1, 0.9))
	var unb := false
	for e in lg.events:
		if String(e[1]) == "unbalanced" and float(lg.t) - float(e[2]) < 0.4:
			unb = true
	if unb:
		_ov.draw_string(_font, Vector2(scr.x * 0.5 - 200, scr.y * 0.3), "왼쪽·오른쪽 번갈아!", HORIZONTAL_ALIGNMENT_CENTER, 400, 34, Color(1.0, 0.45, 0.4))
	elif lg.started and not lg.done:
		_ov.draw_string(_font, Vector2(scr.x * 0.5 - 200, scr.y * 0.3), "연타!! 연타!!", HORIZONTAL_ALIGNMENT_CENTER, 400, 30, Color(1.0, 0.9, 0.35))
