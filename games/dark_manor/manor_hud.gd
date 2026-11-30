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
	_hint.pressed.connect(func(): game.try_interact(game.human))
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
	var back := UI.cta_button("대기룸으로")
	back.pressed.connect(func(): game.leave_to_menu())
	ev.add_child(back)
	_end_box.visible = false
	add_child(_end_box)


## 게임이 알림: 페이즈가 바뀜
func on_phase(p: String, d: int) -> void:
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
		"vote":
			_banner.text = "투표"
			_banner_sub.text = "(투표는 다음 단계에서 붙어요)"
			_banner.add_theme_color_override("font_color", UI.RED)
		"end":
			_banner_t = 0.0
		_:
			_banner.text = name_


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
	var col: Color = {"evening": Color(0.1, 0.12, 0.3), "day": Color(0.55, 0.32, 0.12), "vote": UI.RED}.get(p, UI.INK)
	_top.add_theme_stylebox_override("normal", UI.box(col, 22, 22, UI.INK, 0, 4))
	_top.reset_size()
	_top.position = Vector2((scr.x - _top.size.x) * 0.5, 16)
	# 남은 10초: 똑딱
	if p in ["evening", "vote"] and secs <= 10 and secs != _last_tick and left > 0.0:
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
		_hint.text = hint if _touch else "클릭 · E   " + hint
		_hint.reset_size()
		_hint.position = Vector2((scr.x - _hint.size.x) * 0.5, scr.y - _hint.size.y - (150.0 if _touch else 60.0))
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
	# 가구 뒤지는 중
	_progress.visible = int(game.searching) >= 0
	if _progress.visible:
		_progress.value = clampf(float(game.search_t) / game.SEARCH_SEC, 0.0, 1.0)
		_progress.position = Vector2((scr.x - _progress.size.x) * 0.5, scr.y * 0.58)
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
