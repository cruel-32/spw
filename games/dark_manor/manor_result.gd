extends PanelContainer
## 깜깜 저택 끝 화면 (원안 10.2 · 18.5): 이긴 편 → 모든 정체 공개 → 개인 순위·점수, 그리고 기록
##   탭: 정체·점수 / 투표 기록 / 물감·간식 / 내 점수
##   끝나고 조금 뒤 시상식(개인 1~3위가 단에)을 자동으로 한 번 띄우고, 닫으면 이 화면

const UI := preload("res://scripts/ui/ui_kit.gd")
const Ceremony := preload("res://scripts/ui/award_ceremony.gd")
const GEAR := preload("res://games/dark_manor/manor_gear.gd")

const SIDE_NAME := {"human": "사람", "zombie": "꼬마 좀비", "latent": "잠복 좀비"}

var game                                  ## manor_game.gd
var data: Dictionary = {}
var _title: Label
var _sub: Label
var _tabs: HBoxContainer
var _body: VBoxContainer
var _scroll: ScrollContainer
var _tab := 0
var _ceremony_t := -1.0
var _ceremony_layer: CanvasLayer


func _ready() -> void:
	add_theme_stylebox_override("panel", UI.box(UI.CREAM, 26, 24, UI.INK, 6, 8))
	var v := UI.vbox(10)
	add_child(v)
	_title = UI.title("", 46, UI.INK)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_title)
	_sub = UI.label("", 18, UI.INK)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_sub)
	_tabs = UI.hbox(8)
	_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_tabs)
	for i in 4:
		var b := UI.plain_button(["정체·점수", "투표 기록", "물감·간식", "내 점수"][i])
		b.focus_mode = Control.FOCUS_NONE
		var idx: int = i
		b.pressed.connect(func(): _show(idx))
		_tabs.add_child(b)
	_scroll = ScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(980, 380)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_scroll)
	_body = UI.vbox(6)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var cer := UI.plain_button("시상식 보기")
	cer.pressed.connect(open_ceremony)
	row.add_child(cer)
	if not game.is_online_match():
		var again := UI.yellow_button("다시 하기")
		again.pressed.connect(func(): game.restart_offline())
		row.add_child(again)
	var back := UI.cta_button("대기룸으로" if game.is_online_match() else "나가기")
	back.pressed.connect(func(): game.leave_to_menu())
	row.add_child(back)


## 끝 데이터가 오면 채움 (자동 시상식은 2.5초 뒤 한 번)
func fill(d: Dictionary) -> void:
	data = d
	var side := String(d.get("side", ""))
	_title.text = String(d.get("head", "끝"))
	_title.add_theme_color_override("font_color", Color(0.85, 0.55, 0.05) if side == "human" else (Color(0.25, 0.6, 0.2) if side == "zombie" else UI.INK))
	_sub.text = "%s  ·  %d일째에 끝났어요" % [String(d.get("why", "")), int(d.get("days", 0))]
	_show(0)
	if _ceremony_t < 0.0 and not _awards().is_empty():
		_ceremony_t = 2.5


func _process(delta: float) -> void:
	if _ceremony_t > 0.0:
		_ceremony_t -= delta
		if _ceremony_t <= 0.0:
			open_ceremony()


func _show(i: int) -> void:
	_tab = i
	for k in _tabs.get_child_count():
		var b := _tabs.get_child(k) as Button
		b.modulate = Color(1.0, 0.85, 0.3) if k == i else Color.WHITE
	for c in _body.get_children():
		c.queue_free()
	match i:
		0:
			_identity()
		1:
			_votes()
		2:
			_paint_food()
		3:
			_my_score()


func _cell(grid: GridContainer, text: String, color: Color = UI.INK, size: int = 17) -> Label:
	var l := UI.label(text, size, color)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(l)
	return l


func _side_text(r: String) -> String:
	return String(SIDE_NAME.get(r, r))


func _side_col(r: String) -> Color:
	return Color(0.25, 0.55, 0.2) if r in ["zombie", "latent"] else Color(0.7, 0.45, 0.05)


## 모든 정체 공개 + 개인 순위·점수
func _identity() -> void:
	var g := GridContainer.new()
	g.columns = 6
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 6)
	_body.add_child(g)
	for h in ["순위", "이름", "처음 → 끝 편", "좀비가 된 날", "탈락", "점수"]:
		_cell(g, h, UI.MUTED, 15)
	var me: String = game.human.display_name if game.human else ""
	for r in data.get("rows", []):
		var mine := String(r.name) == me
		var col: Color = UI.RED if mine else UI.INK
		_cell(g, "%d위" % int(r.rank), col)
		_cell(g, String(r.name) + ("  (나)" if mine and String(r.name) != "나" else ""), col)
		var fr := String(r.first)
		var la := String(r.last)
		var l := _cell(g, _side_text(fr) if fr == la else "%s → %s" % [_side_text(fr), _side_text(la)], _side_col(la))
		l.add_theme_color_override("font_color", _side_col(la))
		_cell(g, String(r.turned) if String(r.turned) != "" else "-", col)
		_cell(g, String(r.out), col)
		_cell(g, "%d점" % int(r.score), col)


## 날마다 누가 누구를 찍었는지
func _votes() -> void:
	var vs: Array = data.get("votes", [])
	if vs.is_empty():
		_body.add_child(UI.label("투표가 한 번도 없었어요", 18, UI.MUTED))
		return
	for v in vs:
		var head := "%d일째 %s — %s" % [int(v.day), String(v.round), ("%s 처형" % String(v.exec)) if String(v.exec) != "" else "처형 없음"]
		_body.add_child(UI.heading(head, 20, UI.INK))
		var parts := PackedStringArray()
		for p in v.picks:
			parts.append("%s → %s" % [String(p[0]), String(p[1])])
		var l := UI.label("   " + "   ·   ".join(parts), 16, UI.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 940
		_body.add_child(l)


## 누가 누구에게 물감을 쐈는지, 날마다 누가 간식을 먹었는지
func _paint_food() -> void:
	_body.add_child(UI.heading("물감", 20, UI.INK))
	var ps: Array = data.get("paint", [])
	if ps.is_empty():
		_body.add_child(UI.label("   아무도 물감을 쏘지 않았어요", 16, UI.MUTED))
	for p in ps:
		var who := String(p[1])
		var tgt := String(p[2])
		var col := String(GEAR.PAINT_NAMES[clampi(int(p[3]), 0, 3)])
		_body.add_child(UI.label("   %d일째  %s → %s  (%s)" % [int(p[0]), who, "자기 자신" if who == tgt else tgt, col], 16, UI.INK))
	_body.add_child(UI.heading("간식", 20, UI.INK))
	var by_day := {}
	for f in data.get("food", []):
		var d := int(f[0])
		if not by_day.has(d):
			by_day[d] = PackedStringArray()
		by_day[d].append(String(f[1]))
	if by_day.is_empty():
		_body.add_child(UI.label("   아무도 간식을 먹지 못했어요", 16, UI.MUTED))
	for d in by_day:
		var l := UI.label("   %d일째 저녁: %s" % [int(d), ", ".join(by_day[d])], 16, UI.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 940
		_body.add_child(l)


## 내 점수가 어떻게 모였는지
func _my_score() -> void:
	var me: String = game.human.display_name if game.human else ""
	for r in data.get("rows", []):
		if String(r.name) != me:
			continue
		_body.add_child(UI.heading("%s  ·  %d위  ·  %d점" % [me, int(r.rank), int(r.score)], 22, UI.INK))
		var lg: Array = r.get("log", [])
		if lg.is_empty():
			_body.add_child(UI.label("   점수 받은 일이 없어요", 16, UI.MUTED))
		for e in lg:
			var pts := int(e[1])
			_body.add_child(UI.label("   %+d   %s" % [pts, String(e[0])], 17, Color(0.2, 0.5, 0.2) if pts > 0 else UI.RED))
		return
	_body.add_child(UI.label("내 기록이 없어요", 16, UI.MUTED))


## 시상식 단에 오를 사람: 개인 1~3위 (점수 0 이하는 빼고, 같은 점수면 같은 단, 최대 6명)
func _awards() -> Array:
	var out := []
	for r in data.get("rows", []):
		if int(r.rank) > 3 or int(r.score) <= 0 or out.size() >= 6:
			continue
		out.append({"place": int(r.rank), "name": String(r.name), "key": String(r.key), "team": "",
			"points": int(r.score), "look": r.get("look", []), "mvp": false, "mates": [], "mate_looks": []})
	return out


func open_ceremony() -> void:
	_ceremony_t = -2.0
	if _ceremony_layer and is_instance_valid(_ceremony_layer):
		return
	var aw := _awards()
	if aw.is_empty():
		return
	_ceremony_layer = CanvasLayer.new()
	_ceremony_layer.layer = 90
	get_tree().root.add_child(_ceremony_layer)
	var c := Ceremony.new()
	c.awards = aw
	c.my_name = game.human.display_name if game.human else ""
	c.theme = UI.make_theme()
	_ceremony_layer.add_child(c)
	c.closed.connect(func():
		_ceremony_layer.queue_free()
		_ceremony_layer = null
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)


func _exit_tree() -> void:
	if _ceremony_layer and is_instance_valid(_ceremony_layer):
		_ceremony_layer.queue_free()
