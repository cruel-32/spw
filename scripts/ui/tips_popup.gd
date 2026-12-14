extends ColorRect
## 로비·대기실의 '조작법' 창: 위에 게임 고르기 + 닫기, 가운데 조작법 슬라이드 (불러오는 화면과 같은 장)
##   TipsPopup.open(self, "rock_dodge")   # 첫 장부터. 게임은 위 칸에서 바꿀 수 있음

const UI := preload("res://scripts/ui/ui_kit.gd")
const TipsView := preload("res://scripts/ui/tips_view.gd")
const GameRegistry := preload("res://scripts/core/game_registry.gd")

var _view: TipsView
var _pick: OptionButton
var _ids: Array = []


static func open(parent: Node, game_id: String = "") -> void:
	var p: Node = load("res://scripts/ui/tips_popup.gd").new()
	parent.add_child(p)
	p.call("show_game", game_id)


## 화면 위 버튼 하나 (로비·대기실 위 막대에 붙임). get_game: 누를 때 보여 줄 게임 id
static func button(parent_for_popup: Node, get_game: Callable) -> Button:
	var b := UI.pill_button("조작법", UI.YELLOW, UI.INK)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func(): open(parent_for_popup, String(get_game.call())))
	return b


func _init() -> void:
	color = Color(UI.INK, 0.6)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 50
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 60)
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 36)
	add_child(m)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(Color(0.97, 0.91, 0.80), 28, 24, UI.INK, 3, 8))
	m.add_child(panel)
	var col := UI.vbox(14)
	panel.add_child(col)
	var top := UI.hbox(12)
	col.add_child(top)
	top.add_child(UI.heading("조작법", 32, UI.INK))
	_pick = OptionButton.new()
	_pick.add_theme_font_size_override("font_size", 22)
	_pick.custom_minimum_size = Vector2(300, 52)
	_pick.focus_mode = Control.FOCUS_NONE
	for mod in GameRegistry.all():
		_ids.append(String(mod.id))
		_pick.add_item(String(mod.display_name))
	_pick.item_selected.connect(func(i): _view.set_game(String(_ids[i]), false))
	top.add_child(_pick)
	top.add_child(UI.spacer())
	var close := UI.pill_button("닫기", UI.INK, UI.CREAM)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(queue_free)
	top.add_child(close)
	_view = TipsView.new()
	_view.set_sizes(52, 30, 26)
	col.add_child(_view)


func show_game(game_id: String) -> void:
	var i := maxi(_ids.find(game_id), 0)
	_pick.select(i)
	_view.set_game(String(_ids[i]) if not _ids.is_empty() else game_id, false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		queue_free()
		get_viewport().set_input_as_handled()
