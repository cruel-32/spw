extends Control
## 깜깜 저택 화면
##   위 가운데: 며칠째 · 낮/밤/아침 회의/투표 · 남은 시간 / 왼쪽 위: 내 편, 지금 있는 곳 / 오른쪽 위: 채팅·옵션·나가기
##   가운데: 페이즈가 바뀔 때 큰 글자, 역할 공개 카드 / 아래: E 로 할 수 있는 것 (터치 기기는 버튼)
##   밤: 화면 가장자리가 어두움 / 끝: 결과와 '대기룸으로'

const UI := preload("res://scripts/ui/ui_kit.gd")
const GameChat := preload("res://scripts/ui/game_chat.gd")

var game: Node
var _top: Label
var _place: Label
var _role_chip: Label
var _banner: Label
var _banner_sub: Label
var _banner_t := 0.0
var _role_card: PanelContainer
var _role_title: Label
var _role_body: Label
var _hint: Button
var _vignette: ColorRect
var _end_box: PanelContainer
var _end_text: Label
var _toast: Label
var _toast_t := 0.0
var _bar: HBoxContainer
var _touch := false
var _last_tick := -1
var _food: Label
var _warn: Label
var _beat_t := 0.0
var _progress: ProgressBar
var _spec: HBoxContainer
var _spec_label: Label
var _hit_t := 0.0
var _down_label: Label
var _aim_tip: Label
var _slot_btns: Array = []           ## 가방 2칸 (누르면 고르기, 고른 칸을 또 누르면 쓰기)
var _bag_keys: Label                ## PC 키 안내 / 터치 쓰기·버리기 버튼 줄
var _use_btn: Button
var _drop_btn: Button
var _slot_sel: StyleBox = UI.box(UI.YELLOW, 12, 10, UI.INK, 3, 0)
var _slot_off: StyleBox = UI.box(Color(0.12, 0.12, 0.2, 0.78), 12, 10, Color(1, 1, 1, 0.5), 2, 0)
var _zc_btn: Button                 ## 좀비 사탕 (좀비만)
var _zombie_t := -1.0               ## 잠복 → 좀비 알림을 띄울 때까지 (저녁 배너 뒤에)
var _vote_box: PanelContainer       ## 투표 (후보 버튼 + 기권)
var _vote_title: Label
var _vote_grid: GridContainer
var _vote_btns := {}                ## slot -> Button (-1 = 기권)
var _vote_note: Label
var _sel_box: StyleBox = UI.box(UI.YELLOW, 14, 10, UI.INK, 3, 0)
var _ov: Control                    ## 하트·조준점을 그리는 맨 위 층 (밤 가장자리 어둠보다 위)


func _ready() -> void:
	_touch = Fighter.touch_device()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 밤 가장자리 어둠
	_vignette = ColorRect.new()
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float k = 0.0;
void fragment() {
	vec2 d = UV - vec2(0.5);
	float r = length(d * vec2(1.6, 1.0));
	COLOR = vec4(0.0, 0.0, 0.03, smoothstep(0.35, 0.95, r) * 0.85 * k);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_vignette.material = mat
	add_child(_vignette)

	_top = UI.heading("", 26, UI.CREAM)
	_top.add_theme_stylebox_override("normal", UI.box(UI.INK, 22, 22, UI.INK, 0, 4))
	_top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_top)
	_role_chip = UI.heading("", 18, UI.INK)
	add_child(_role_chip)
	_place = UI.label("", 18, UI.CREAM)
	UI.outline(_place, 6)
	add_child(_place)

	_banner = UI.title("", 84, UI.YELLOW)
	UI.outline(_banner, 16)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_banner)
	_banner_sub = UI.title("", 26, UI.CREAM)
	UI.outline(_banner_sub, 8)
	add_child(_banner_sub)

	_role_card = PanelContainer.new()
	_role_card.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 26, 30, UI.INK, 6, 8))
	_role_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rv := UI.vbox(10)
	_role_card.add_child(rv)
	_role_title = UI.title("", 54, UI.INK)
	rv.add_child(_role_title)
	_role_body = UI.label("", 20, UI.INK)
	_role_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_role_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_role_body.custom_minimum_size.x = 520
	rv.add_child(_role_body)
	_role_card.visible = false
	add_child(_role_card)

	_hint = UI.yellow_button("")
	_hint.focus_mode = Control.FOCUS_NONE
	_hint.pressed.connect(func():
		if _hint.text.begins_with("회복 사탕 먹이기") or _hint.text.begins_with("F  "):
			game.use_candy("heal", false)
		else:
			game.try_interact(game.human))
	for i in game.BAG:
		var sb := Button.new()
		sb.focus_mode = Control.FOCUS_NONE
		sb.add_theme_font_size_override("font_size", 16)
		sb.custom_minimum_size = Vector2(230, 40)
		sb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var idx: int = i
		sb.pressed.connect(func():
			if int(game.sel) == idx:
				game.use_selected(false)
			else:
				game.select_slot(idx))
		add_child(sb)
		_slot_btns.append(sb)
	_bag_keys = UI.label("1·2 고르기 · F 쓰기 · R 나에게 · G 버리기", 14, UI.CREAM)
	UI.outline(_bag_keys, 5)
	add_child(_bag_keys)
	_use_btn = UI.plain_button("쓰기")
	_use_btn.focus_mode = Control.FOCUS_NONE
	_use_btn.pressed.connect(func(): game.use_selected(false))
	add_child(_use_btn)
	_drop_btn = UI.plain_button("버리기")
	_drop_btn.focus_mode = Control.FOCUS_NONE
	_drop_btn.pressed.connect(func(): game.drop_selected())
	add_child(_drop_btn)
	_zc_btn = UI.plain_button("")
	_zc_btn.focus_mode = Control.FOCUS_NONE
	_zc_btn.add_theme_font_size_override("font_size", 16)
	_zc_btn.add_theme_stylebox_override("normal", UI.box(Color(0.3, 0.55, 0.28), 14, 12))
	_zc_btn.pressed.connect(func(): game.use_candy("zombie", false))
	add_child(_zc_btn)
	_hint.visible = false
	add_child(_hint)

	_toast = UI.heading("", 20, UI.CREAM)
	_toast.add_theme_stylebox_override("normal", UI.box(UI.INK, 20, 18, UI.INK, 0, 4))
	_toast.visible = false
	add_child(_toast)

	_food = UI.heading("", 20, UI.CREAM)
	_food.add_theme_stylebox_override("normal", UI.box(Color(0.1, 0.12, 0.3, 0.9), 18, 16))
	_food.visible = false
	add_child(_food)
	_warn = UI.title("", 30, Color(1.0, 0.4, 0.4))
	UI.outline(_warn, 8)
	_warn.visible = false
	add_child(_warn)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(220, 18)
	_progress.show_percentage = false
	_progress.max_value = 1.0
	_progress.visible = false
	add_child(_progress)
	_down_label = UI.title("기절!  엉금엉금 기어서 다른 사람에게 일으켜 달라고 해요", 24, Color(1.0, 0.6, 0.5))
	UI.outline(_down_label, 8)
	_down_label.visible = false
	add_child(_down_label)
	_aim_tip = UI.label("", 17, UI.CREAM)
	UI.outline(_aim_tip, 6)
	add_child(_aim_tip)
	_spec = UI.hbox(10)
	_spec.visible = false
	add_child(_spec)
	_spec_label = UI.heading("관전 중 · 탈락하면 채팅할 수 없어요", 20, UI.CREAM)
	_spec_label.add_theme_stylebox_override("normal", UI.box(UI.INK, 18, 16))
	_spec.add_child(_spec_label)
	var nxt := UI.pill_button("다음 사람 ▶", UI.TEAL)
	nxt.focus_mode = Control.FOCUS_NONE
	nxt.pressed.connect(func(): game.spectate_next())
	_spec.add_child(nxt)

	_bar = UI.hbox(8)
	add_child(_bar)
	_bar.add_child(GameChat.button(game))
	var opt := UI.options_button()
	_bar.add_child(opt)
	var leave := UI.pill_button("나가기", UI.RED)
	leave.focus_mode = Control.FOCUS_NONE
	leave.pressed.connect(func(): game.leave_to_menu())
	_bar.add_child(leave)

	_end_box = PanelContainer.new()
	_end_box.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 26, 30, UI.INK, 6, 8))
	var ev := UI.vbox(16)
	_end_box.add_child(ev)
	_end_text = UI.title("", 34, UI.INK)
	ev.add_child(_end_text)
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	ev.add_child(row)
	if not game.is_online_match():
		var again := UI.yellow_button("다시 하기")
		again.pressed.connect(func(): game.restart_offline())
		row.add_child(again)
	var back := UI.cta_button("대기룸으로" if game.is_online_match() else "나가기")
	back.pressed.connect(func(): game.leave_to_menu())
	row.add_child(back)
	_end_box.visible = false
	add_child(_end_box)
	_vote_box = PanelContainer.new()
	_vote_box.add_theme_stylebox_override("panel", UI.box(UI.CREAM, 22, 18, UI.INK, 5, 8))
	var vv := UI.vbox(10)
	_vote_box.add_child(vv)
	_vote_title = UI.title("누구를 처형할까요?", 30, UI.INK)
	_vote_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vv.add_child(_vote_title)
	_vote_grid = GridContainer.new()
	_vote_grid.columns = 3
	_vote_grid.add_theme_constant_override("h_separation", 10)
	_vote_grid.add_theme_constant_override("v_separation", 10)
	vv.add_child(_vote_grid)
	_vote_note = UI.label("누가 누구를 찍었는지는 안 보여요 · 끝나기 전엔 바꿀 수 있어요", 15, UI.INK)
	_vote_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vv.add_child(_vote_note)
	_vote_box.visible = false
	add_child(_vote_box)
	_ov = Control.new()
	_ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ov.draw.connect(_draw_overlay)
	add_child(_ov)
	move_child(_ov, 1)                 # 어둠 바로 위, 글자·버튼 아래


## 게임이 알림: 페이즈가 바뀜
func on_phase(p: String, d: int) -> void:
	if p == "verdict":
		return                          # 투표 결과 배너(on_vote_result)를 그대로 둠
	var name_: String = game.PHASE_NAMES.get(p, p)
	_banner_t = 2.6
	match p:
		"role":
			_banner.text = ""
			_banner_sub.text = ""
			_banner_t = 0.0
		"evening":
			_banner.text = "%d일째 저녁" % d
			_banner_sub.text = "불이 꺼졌어요… 가구를 뒤져 간식을 찾아요"
			_banner.add_theme_color_override("font_color", Color(0.6, 0.7, 1.0))
			Sfx.play("whistle", -8.0, 0.6)
		"day":
			_banner.text = "%d일째 낮" % d
			var outs: Array = game.out_names
			_banner_sub.text = ("어젯밤 탈락: %s" % ", ".join(PackedStringArray(outs))) if not outs.is_empty() else "어젯밤엔 아무도 탈락하지 않았어요"
			_banner.add_theme_color_override("font_color", Color(1.0, 0.75, 0.4))
			_banner_t = 5.0
			Sfx.play("count_go", -6.0, 1.2)
		"vote", "revote":
			if p == "vote":
				_banner.text = "투표"
				_banner_sub.text = "수상한 사람에게 한 표 — 기권이 과반이면 아무도 처형하지 않아요"
			_banner.add_theme_color_override("font_color", UI.RED)
			if game.human and not game.human.dead and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		"end":
			_banner_t = 0.0
		_:
			_banner.text = name_


## 투표 후보가 정해짐 → 버튼을 새로 만듦
func on_vote_cands() -> void:
	for c in _vote_grid.get_children():
		c.queue_free()
	_vote_btns.clear()
	var me: Fighter = game.human
	for c in game.vote_cands:
		var f: Fighter = game._fighter_at(int(c))
		if f == null or f == me:
			continue
		var b := UI.plain_button(f.display_name)
		b.custom_minimum_size = Vector2(180, 48)
		b.focus_mode = Control.FOCUS_NONE
		var slot := int(c)
		b.pressed.connect(func(): game.cast_vote(slot))
		_vote_grid.add_child(b)
		_vote_btns[slot] = b
	var ab := UI.plain_button("기권")
	ab.custom_minimum_size = Vector2(180, 48)
	ab.focus_mode = Control.FOCUS_NONE
	ab.pressed.connect(func(): game.cast_vote(-1))
	_vote_grid.add_child(ab)
	_vote_btns[-1] = ab


## 투표 결과 (표 수만, 누가 누구를 찍었는지·처형된 사람의 편은 안 보임)
func on_vote_result(res: Dictionary) -> void:
	var parts := PackedStringArray()
	for r in res.get("counts", []):
		parts.append("%s %d표" % [String(r[0]), int(r[1])])
	parts.append("기권 %d" % int(res.get("abstain", 0)))
	var tally := " · ".join(parts)
	_banner_t = 5.0
	if bool(res.get("revote", false)):
		_banner.text = "동점! 재투표"
		_banner_sub.text = "%s\n후보: %s" % [tally, ", ".join(PackedStringArray(res.get("cands", [])))]
		_banner.add_theme_color_override("font_color", UI.RED)
		Sfx.play("whistle", -6.0, 1.1)
	elif String(res.get("exec", "")) != "":
		_banner.text = "%s 처형" % String(res.exec)
		_banner_sub.text = tally + "\n(처형된 사람의 정체는 알려주지 않아요)"
		_banner.add_theme_color_override("font_color", Color(1.0, 0.55, 0.4))
		Sfx.play("bump", 0.0, 0.5)
	else:
		_banner.text = "처형 없음"
		_banner_sub.text = tally
		_banner.add_theme_color_override("font_color", UI.CREAM)


## 맞았을 때 화면 가장자리가 붉게 번쩍
func flash_hit() -> void:
	_hit_t = 0.45


## 잠복 좀비였던 내가 이번 저녁부터 좀비 (저녁 배너가 지나간 뒤 크게)
func became_zombie() -> void:
	_zombie_t = 2.8


func toast(text: String) -> void:
	_toast.text = text
	_toast_t = 2.5


func _process(delta: float) -> void:
	if game == null:
		return
	var scr := get_viewport_rect().size
	var p: String = game.phase
	# 위 가운데: 날짜 · 페이즈 · 남은 시간
	var left: float = game.time_left()
	var secs := int(ceil(left))
	if p == "" :
		_top.text = "저택에 들어가는 중…"
	elif p == "end":
		_top.text = "끝"
	elif p == "role":
		_top.text = "역할 공개  %d" % secs
	else:
		_top.text = "%d일째 · %s · %d:%02d" % [int(game.day), String(game.PHASE_NAMES.get(p, p)), secs / 60, secs % 60]
	var col: Color = {"evening": Color(0.1, 0.12, 0.3), "day": Color(0.55, 0.32, 0.12), "vote": UI.RED, "revote": UI.RED, "verdict": Color(0.4, 0.2, 0.2)}.get(p, UI.INK)
	_top.add_theme_stylebox_override("normal", UI.box(col, 22, 22, UI.INK, 0, 4))
	_top.reset_size()
	_top.position = Vector2((scr.x - _top.size.x) * 0.5, 16)
	# 남은 10초: 똑딱
	if p in ["evening", "vote", "revote"] and secs <= 10 and secs != _last_tick and left > 0.0:
		_last_tick = secs
		Sfx.play("count_tick", -10.0)
	# 왼쪽 위: 내 편 · 지금 있는 곳
	var role: String = game.my_role
	_role_chip.visible = role != ""
	if role == "zombie":
		_role_chip.text = "꼬마 좀비"
		_role_chip.add_theme_stylebox_override("normal", UI.box(Color(0.45, 0.8, 0.4), 16, 14))
	else:
		_role_chip.text = "사람"
		_role_chip.add_theme_stylebox_override("normal", UI.box(UI.YELLOW, 16, 14))
	_role_chip.position = Vector2(20, 18)
	if game.human:
		var who: Node3D = game.spectating if game.human.dead and game.spectating else game.human
		_place.text = game.mansion.place_name(who.global_position) + ("  (관전)" if game.human.dead else "")
	_place.position = Vector2(20, 58)
	# 오른쪽 위 메뉴
	_bar.reset_size()
	_bar.position = Vector2(scr.x - _bar.size.x - 18, 16)
	# 밤 가장자리
	(_vignette.material as ShaderMaterial).set_shader_parameter("k", float(game.night_k))
	# 큰 글자
	_banner_t = maxf(_banner_t - delta, 0.0)
	var a := clampf(_banner_t / 0.6, 0.0, 1.0)
	_banner.modulate.a = a
	_banner_sub.modulate.a = a
	_banner.reset_size()
	_banner.position = Vector2((scr.x - _banner.size.x) * 0.5, scr.y * 0.3)
	_banner_sub.reset_size()
	_banner_sub.position = Vector2((scr.x - _banner_sub.size.x) * 0.5, scr.y * 0.3 + _banner.size.y)
	# 역할 카드
	_role_card.visible = p == "role" and role != ""
	if _role_card.visible:
		if role == "zombie":
			_role_title.text = "당신은 꼬마 좀비"
			_role_title.add_theme_color_override("font_color", Color(0.2, 0.55, 0.25))
			var al: Array = game.my_allies
			_role_body.text = "저녁마다 좀비 사탕으로 한 명씩 좀비로 만들어요.\n들키지 마세요!" \
					+ ("\n\n동료 좀비: %s" % ", ".join(PackedStringArray(al)) if not al.is_empty() else "\n\n이번 판 좀비는 당신 혼자예요")
		else:
			_role_title.text = "당신은 사람"
			_role_title.add_theme_color_override("font_color", Color(0.75, 0.5, 0.05))
			_role_body.text = "저택 어딘가에 꼬마 좀비가 숨어 있어요.\n저녁마다 가구를 뒤져 간식을 찾아 먹고, 낮엔 투표로 좀비를 찾아내요"
		_role_card.reset_size()
		_role_card.position = (scr - _role_card.size) * 0.5
	# 아래: E 로 할 수 있는 것
	var hint: String = game.interact_hint()
	_hint.visible = hint != ""
	if _hint.visible:
		if hint.ends_with("중…"):
			_hint.text = hint
		elif hint.begins_with("F  "):
			_hint.text = hint.substr(3) if _touch else hint
		else:
			_hint.text = hint if _touch else "클릭 · E   " + hint
		_hint.reset_size()
		_hint.position = Vector2((scr.x - _hint.size.x) * 0.5, scr.y - _hint.size.y - (150.0 if _touch else 60.0))
	# 투표 상자
	var voting: bool = p in game.VOTE_PHASES and game.human != null and not game.human.dead
	_vote_box.visible = voting
	if voting:
		_vote_title.text = ("재투표 — 동점자 중 한 명" if p == "revote" else "누구를 처형할까요?") + "   %d" % secs
		for k in _vote_btns:
			var b: Button = _vote_btns[k]
			var on := int(game.my_vote) == int(k)
			b.text = ("✔ " if on else "") + (b.text.trim_prefix("✔ "))
			if on:
				b.add_theme_stylebox_override("normal", _sel_box)
				b.add_theme_stylebox_override("hover", _sel_box)
				b.add_theme_color_override("font_color", UI.INK)
				b.add_theme_color_override("font_hover_color", UI.INK)
			else:
				b.remove_theme_stylebox_override("normal")
				b.remove_theme_stylebox_override("hover")
				b.remove_theme_color_override("font_color")
				b.remove_theme_color_override("font_hover_color")
		_vote_box.reset_size()
		_vote_box.position = Vector2((scr.x - _vote_box.size.x) * 0.5, scr.y * 0.5 - _vote_box.size.y * 0.35)
	# 사탕 (하트 아래)
	var me_ok: bool = game.human != null and not game.human.dead and p in ["evening", "day", "vote", "revote", "verdict"]
	var y := 126.0
	for i in _slot_btns.size():
		var sb: Button = _slot_btns[i]
		sb.visible = me_ok
		if not me_ok:
			continue
		var it: Dictionary = game.bag[i]
		var lbl: String = game.item_label(it)
		var lit: bool = String(it.get("k", "")) == "light" and game.human.light_on
		sb.text = "%d  %s%s" % [i + 1, lbl if lbl != "" else "(빈 칸)", "  · 켜짐" if lit else ""]
		var on := int(game.sel) == i
		sb.add_theme_stylebox_override("normal", _slot_sel if on else _slot_off)
		sb.add_theme_stylebox_override("hover", _slot_sel if on else _slot_off)
		sb.add_theme_stylebox_override("pressed", _slot_sel)
		sb.add_theme_color_override("font_color", UI.INK if on else UI.CREAM)
		sb.add_theme_color_override("font_hover_color", UI.INK if on else UI.CREAM)
		sb.position = Vector2(20, y)
		sb.reset_size()
		y += sb.size.y + 6
	_bag_keys.visible = me_ok and not _touch
	_use_btn.visible = me_ok and _touch
	_drop_btn.visible = me_ok and _touch
	if me_ok:
		if _touch:
			_use_btn.position = Vector2(20, y)
			_use_btn.reset_size()
			_drop_btn.position = Vector2(30 + _use_btn.size.x, y)
			_drop_btn.reset_size()
			y += _use_btn.size.y + 6
		else:
			_bag_keys.position = Vector2(22, y)
			_bag_keys.reset_size()
			y += _bag_keys.size.y + 6
	_zc_btn.visible = me_ok and game.my_role == "zombie" and bool(game.zcandy)
	if _zc_btn.visible:
		_zc_btn.text = "좀비 사탕" + ("" if _touch else "   Z (동료에게 주기도)")
		_zc_btn.reset_size()
		_zc_btn.position = Vector2(20, y)
	if _zombie_t >= 0.0:
		_zombie_t -= delta
		if _zombie_t < 0.0:
			_banner.text = "넌 이제 꼬마 좀비야!"
			_banner.add_theme_color_override("font_color", Color(0.5, 0.95, 0.45))
			var al: Array = game.my_allies
			_banner_sub.text = ("동료: %s" % ", ".join(PackedStringArray(al))) if not al.is_empty() else "이제 좀비 편이에요"
			_banner_t = 4.5
			Sfx.play("bump", -2.0, 0.6)
	# 간식 현황 (저녁) — 오른쪽 위 메뉴 아래
	var evening := p == "evening"
	var alive: bool = game.human != null and not game.human.dead
	_food.visible = evening
	if evening:
		_food.text = "간식 %d / %d   ·   나: %s" % [int(game.food_eaten), int(game.food_total), "먹었어요" if game.fed else ("관전 중" if not alive else "아직!")]
		_food.reset_size()
		_food.position = Vector2(scr.x - _food.size.x - 18, 64)
	# 간식을 못 먹었는데 30초 남음: 경고 + 심장 소리
	var hungry: bool = evening and alive and not game.fed and left < game.HUNGER_WARN and left > 0.0
	_warn.visible = hungry
	if hungry:
		_warn.text = "간식을 못 먹으면 탈락해요!  %d" % secs
		_warn.modulate.a = 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.008)
		_warn.reset_size()
		_warn.position = Vector2((scr.x - _warn.size.x) * 0.5, 96)
		_beat_t -= delta
		if _beat_t <= 0.0:
			_beat_t = 0.9 if left > 10.0 else 0.55
			Sfx.play("bump", -2.0, 0.55)
	# 가구 뒤지는 중 · 일으키는 중
	var pr: float = game.progress_ratio()
	_progress.visible = pr >= 0.0
	if _progress.visible:
		_progress.value = pr
		_progress.position = Vector2((scr.x - _progress.size.x) * 0.5, scr.y * 0.58)
	# 기절 안내
	var downed: bool = game.human != null and game.human.downed and not game.human.dead and evening
	_down_label.visible = downed
	if downed:
		_down_label.reset_size()
		_down_label.position = Vector2((scr.x - _down_label.size.x) * 0.5, scr.y * 0.68)
	# 조준 안내 (저녁, 처음 몇 초 + 조준 중)
	var can_aim: bool = evening and alive and not downed
	_aim_tip.visible = can_aim
	if can_aim:
		if game.human.aiming:
			_aim_tip.text = ("던지기 버튼 = 솜뭉치 던지기   ·   조준 버튼 = 조준 끄기" if _touch else "왼쪽 클릭 = 솜뭉치 던지기   ·   오른쪽 클릭을 떼면 조준 끝")
		else:
			_aim_tip.text = ("조준 버튼 → 솜뭉치 던지기" if _touch else "오른쪽 클릭을 누르고 있으면 조준")
		_aim_tip.reset_size()
		_aim_tip.position = Vector2(20, scr.y - _aim_tip.size.y - (220.0 if _touch else 20.0))
	_hit_t = maxf(_hit_t - delta, 0.0)
	_ov.queue_redraw()
	# 관전
	_spec.visible = game.human != null and game.human.dead and p != "end"
	if _spec.visible:
		_spec.reset_size()
		_spec.position = Vector2((scr.x - _spec.size.x) * 0.5, scr.y - _spec.size.y - 26)
	# 알림
	_toast_t = maxf(_toast_t - delta, 0.0)
	_toast.visible = _toast_t > 0.0
	if _toast.visible:
		_toast.reset_size()
		_toast.position = Vector2((scr.x - _toast.size.x) * 0.5, scr.y * 0.18)
	# 끝
	_end_box.visible = p == "end"
	if _end_box.visible:
		_end_text.text = String(game.result_text)
		_end_box.reset_size()
		_end_box.position = (scr - _end_box.size) * 0.5
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## 하트(왼쪽 위)·조준점(가운데)·맞았을 때 붉은 테두리
func _draw_overlay() -> void:
	if game == null or game.human == null:
		return
	var scr := get_viewport_rect().size
	var p: String = game.phase
	var me: Fighter = game.human
	if p in ["evening", "day", "vote", "revote", "verdict"] and not me.dead:
		var hp := int(game.hearts)
		for i in game.HEARTS:
			_heart(Vector2(34 + i * 34, 104), 13.0, i < hp)
	if me.aiming and not me.dead:
		var c := scr * 0.5
		var cd: float = me.cooldown_timer
		var col := Color(1, 1, 1, 0.95) if cd <= 0.0 else Color(1, 1, 1, 0.45)
		var gap := 7.0 + cd * 10.0
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			_ov.draw_line(c + d * gap, c + d * (gap + 10.0), Color(0, 0, 0, 0.6), 4.0)
			_ov.draw_line(c + d * gap, c + d * (gap + 10.0), col, 2.0)
		_ov.draw_circle(c, 2.2, col)
		if cd > 0.0:
			var f := 1.0 - cd / maxf(me.cooldown_total, 0.01)
			_ov.draw_arc(c, 22.0, -PI * 0.5, -PI * 0.5 + TAU * f, 32, Color(1, 1, 1, 0.5), 2.0, true)
	if _hit_t > 0.0:
		var a := _hit_t / 0.45 * 0.5
		var w := 26.0
		_ov.draw_rect(Rect2(0, 0, scr.x, w), Color(1, 0.1, 0.1, a))
		_ov.draw_rect(Rect2(0, scr.y - w, scr.x, w), Color(1, 0.1, 0.1, a))
		_ov.draw_rect(Rect2(0, 0, w, scr.y), Color(1, 0.1, 0.1, a))
		_ov.draw_rect(Rect2(scr.x - w, 0, w, scr.y), Color(1, 0.1, 0.1, a))


func _heart(c: Vector2, r: float, full: bool) -> void:
	var pts := PackedVector2Array()
	for k in 32:
		var t := TAU * k / 32.0
		var x := 16.0 * pow(sin(t), 3)
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		pts.append(c + Vector2(x, -y) * (r / 16.0))
	var outline := pts.duplicate()
	outline.append(pts[0])
	_ov.draw_colored_polygon(pts, Color(0.95, 0.25, 0.35) if full else Color(0.15, 0.12, 0.2, 0.7))
	_ov.draw_polyline(outline, Color(1, 1, 1, 0.9), 2.0, true)
