extends Node
## 화면 픽셀 단위의 키보드 높이를 게임 좌표로 환산한다. 컨테이너가 정한 입력칸 위치는 유지한다.
var _lift := 0.0
var _base_y := 0.0


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    set_process(false)
    var field := get_parent() as LineEdit
    field.focus_entered.connect(func(): set_process(true))
    field.focus_exited.connect(_restore)


func _process(_delta: float) -> void:
    var field := get_parent() as LineEdit
    if not field.has_focus() or not field.is_visible_in_tree():
        _restore()
        return
    adjust(DisplayServer.virtual_keyboard_get_height(), DisplayServer.window_get_size().y)


func adjust(keyboard_px: int, window_px: int) -> void:
    var field := get_parent() as LineEdit
    var vp := get_viewport()
    var scale_y := vp.get_stretch_transform().y.length()
    var bottom := (field.get_global_transform_with_canvas() * field.size).y
    var visible_y := (window_px - keyboard_px) / maxf(scale_y, 0.001)
    var lift := maxf(0.0, bottom + 16.0 - visible_y) if keyboard_px > 0 else 0.0
    _set_lift(lift)


func _set_lift(value: float) -> void:
    if is_equal_approx(value, _lift):
        return
    var vp := get_viewport()
    var xf := vp.global_canvas_transform
    if _lift == 0.0:
        _base_y = xf.origin.y
    xf.origin.y = _base_y - value
    vp.global_canvas_transform = xf
    _lift = value


func _restore() -> void:
    set_process(false)
    _set_lift(0.0)


func _exit_tree() -> void:
    _restore()
