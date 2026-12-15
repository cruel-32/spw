extends Control
## 조작법 장 그림 위에 겹쳐 그리는 조작 표시 — 이 기기에 맞게 (PC = 키캡·마우스, 모바일 = 스틱·버튼·손가락)
##   kind: move·look·jump·push·zoom·aim·move_jump·bomb·bomb_hold·drum_l·drum_r·view·overview·loft·shoot·weight·lr·tap_lr·pick·aim_shoot·swap, "" = 없음
##   게임 장면 캡처(games/<게임>/tips/<번호>.jpg)는 기기와 상관없이 하나, 그 위 표시만 기기별로 다르게

const INK := Color(0.11, 0.2, 0.34)
const KEY := Color(1, 1, 1, 0.96)
const HOT := Color(1.0, 0.76, 0.2)

var kind := ""
var touch := false


func set_kind(k: String) -> void:
    kind = k
    touch = Fighter.touch_device()
    queue_redraw()


func _draw() -> void:
    if kind == "":
        return
    var font := get_theme_default_font()
    # 480×270 그림 기준으로 그리고 실제 크기에 맞춰 줄임 (오른쪽 아래 반투명 판)
    var k := minf(size.x / 480.0, size.y / 270.0)
    draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k))
    var w := 150.0
    var h := 96.0
    var r := Rect2(size.x / k - w - 10.0, size.y / k - h - 10.0, w, h)
    draw_style_box(_panel(), r)
    var c := r.get_center()
    match kind:
        "move":
            if touch:
                _stick(c, Vector2(0.45, -0.6))
            else:
                _key(c + Vector2(0, -20), Vector2(30, 28), "W", font, false)
                _key(c + Vector2(-33, 13), Vector2(30, 28), "A", font, false)
                _key(c + Vector2(0, 13), Vector2(30, 28), "S", font, false)
                _key(c + Vector2(33, 13), Vector2(30, 28), "D", font, false)
        "look":
            if touch:
                _finger(c + Vector2(-26, 6))
                _arrow(c + Vector2(-26, -18), c + Vector2(34, -18))
            else:
                _mouse(c + Vector2(0, 6), "")
                _arrow(c + Vector2(-26, -30), c + Vector2(-56, -30))
                _arrow(c + Vector2(26, -30), c + Vector2(56, -30))
        "jump":
            if touch:
                _round_button(c, "점프", font)
            else:
                _key(c, Vector2(112, 34), "Space", font, true)
        "push":
            if touch:
                _round_button(c, "밀치기", font)
            else:
                _mouse(c + Vector2(-26, 2), "left")
                _key(c + Vector2(34, 4), Vector2(34, 32), "E", font, true)
        "zoom":
            if touch:
                _finger(c + Vector2(-16, 12))
                _finger(c + Vector2(18, -14))
                _arrow(c + Vector2(-20, 16), c + Vector2(-46, 34))
                _arrow(c + Vector2(22, -18), c + Vector2(48, -36))
            else:
                _mouse(c + Vector2(-14, 4), "wheel")
                _arrow(c + Vector2(34, 2), c + Vector2(34, -30))
                _arrow(c + Vector2(34, 10), c + Vector2(34, 40))
        "aim":
            if touch:
                _round_button(c, "조준", font)
            else:
                _mouse(c, "right")
        "move_jump":
            if touch:
                _stick(c + Vector2(-30, 4), Vector2(0.2, -0.7))
                _round_button(c + Vector2(38, 4), "점프", font, 26.0)
            else:
                _key(c + Vector2(-34, -16), Vector2(26, 24), "W", font, false)
                _key(c + Vector2(-62, 12), Vector2(26, 24), "A", font, false)
                _key(c + Vector2(-34, 12), Vector2(26, 24), "S", font, false)
                _key(c + Vector2(-6, 12), Vector2(26, 24), "D", font, false)
                _key(c + Vector2(42, 12), Vector2(60, 26), "Space", font, true)
        "bomb", "bomb_hold":
            var hold := kind == "bomb_hold"
            if touch:
                _round_button(c + Vector2(0, -6), "던지기", font)
            else:
                _mouse(c + Vector2(-26, -4), "left")
                _key(c + Vector2(34, -2), Vector2(34, 32), "E", font, true)
            _caption(c + Vector2(0, 40), "길게 누르기" if hold else "톡", font)
        "drum_l":
            if touch:
                _round_button(c, "둥", font)
            else:
                _key(c + Vector2(-30, 0), Vector2(70, 32), "Space", font, true)
                _key(c + Vector2(34, 0), Vector2(32, 32), "F", font, true)
        "drum_r":
            if touch:
                _round_button(c, "딱", font)
            else:
                _key(c + Vector2(-30, 0), Vector2(70, 32), "Enter", font, true)
                _key(c + Vector2(34, 0), Vector2(32, 32), "J", font, true)
        "view", "overview":
            if touch:
                _round_button(c, "시점" if kind == "view" else "전체", font)
            else:
                _key(c, Vector2(40, 36), "V", font, true)
        "loft":
            if touch:
                _round_button(c + Vector2(0, -22), "▲", font, 20.0)
                _round_button(c + Vector2(0, 22), "▼", font, 20.0)
            else:
                _key(c + Vector2(-22, 0), Vector2(32, 30), "W", font, true)
                _key(c + Vector2(22, 0), Vector2(32, 30), "S", font, true)
        "shoot":
            if touch:
                _round_button(c + Vector2(0, -6), "치기", font)
            else:
                _mouse(c + Vector2(-30, -4), "left")
                _key(c + Vector2(34, -2), Vector2(62, 30), "Space", font, true)
            _caption(c + Vector2(0, 40), "누르고 있다 떼기", font)
        "weight":
            if touch:
                _round_button(c + Vector2(-26, 0), "−", font, 22.0)
                _round_button(c + Vector2(26, 0), "+", font, 22.0)
            else:
                _key(c + Vector2(-22, 0), Vector2(32, 30), "S", font, true)
                _key(c + Vector2(22, 0), Vector2(32, 30), "W", font, true)
        "lr", "tap_lr":
            if touch:
                _round_button(c + Vector2(-30, -4), "◀", font, 24.0)
                _round_button(c + Vector2(30, -4), "▶", font, 24.0)
            else:
                _key(c + Vector2(-26, -4), Vector2(36, 32), "A", font, true)
                _key(c + Vector2(26, -4), Vector2(36, 32), "D", font, true)
            if kind == "tap_lr":
                _caption(c + Vector2(0, 38), "번갈아 연타!", font)
        "pick":
            if touch:
                _finger(c)
            else:
                for i in 5:
                    _key(c + Vector2(-56 + i * 28, 0), Vector2(24, 28), str(i + 1), font, i == 0)
        "aim_shoot":
            if touch:
                _round_button(c + Vector2(-32, 0), "조준", font, 26.0)
                _round_button(c + Vector2(32, 0), "쏘기", font, 26.0)
            else:
                _mouse(c + Vector2(-24, 0), "right")
                _mouse(c + Vector2(24, 0), "left")
        "swap":
            if touch:
                _finger(c + Vector2(10, 6))
            else:
                _key(c + Vector2(-40, 0), Vector2(30, 30), "1", font, true)
                _key(c + Vector2(-6, 0), Vector2(30, 30), "2", font, true)
                _key(c + Vector2(36, 0), Vector2(30, 30), "R", font, false)


func _panel() -> StyleBoxFlat:
    var sb := StyleBoxFlat.new()
    sb.bg_color = Color(0.06, 0.09, 0.16, 0.62)
    sb.set_corner_radius_all(16)
    return sb


func _key(center: Vector2, sz: Vector2, text: String, font: Font, hot: bool) -> void:
    var r := Rect2(center - sz * 0.5, sz)
    var sb := StyleBoxFlat.new()
    sb.bg_color = HOT if hot else KEY
    sb.set_corner_radius_all(7)
    sb.border_width_bottom = 4
    sb.border_color = Color(0, 0, 0, 0.35)
    draw_style_box(sb, r)
    var fs := 16
    var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
    draw_string(font, Vector2(center.x - tw * 0.5, center.y + fs * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK)


func _mouse(center: Vector2, hot: String) -> void:
    var r := Rect2(center - Vector2(18, 26), Vector2(36, 52))
    var sb := StyleBoxFlat.new()
    sb.bg_color = KEY
    sb.set_corner_radius_all(18)
    draw_style_box(sb, r)
    var top := center.y - 26.0
    if hot == "left":
        draw_rect(Rect2(center.x - 16, top + 3, 15, 20), HOT)
    elif hot == "right":
        draw_rect(Rect2(center.x + 1, top + 3, 15, 20), HOT)
    draw_line(Vector2(center.x, top + 2), Vector2(center.x, top + 24), INK, 2.0)
    draw_line(Vector2(center.x - 17, top + 24), Vector2(center.x + 17, top + 24), INK, 2.0)
    var wheel := Rect2(center.x - 3.5, top + 7, 7, 13)
    draw_rect(wheel, HOT if hot == "wheel" else INK)


func _stick(center: Vector2, dir: Vector2) -> void:
    draw_circle(center, 36.0, Color(1, 1, 1, 0.22))
    draw_arc(center, 36.0, 0, TAU, 40, Color(1, 1, 1, 0.9), 3.0, true)
    var k := center + dir * 22.0
    draw_circle(k, 16.0, KEY)
    _arrow(center + dir * 6.0, center + dir * 44.0)


func _round_button(center: Vector2, text: String, font: Font, rad := 36.0) -> void:
    draw_circle(center, rad, Color(0.08, 0.1, 0.18, 0.7))
    draw_arc(center, rad, 0, TAU, 40, HOT, 4.0, true)
    var fs := 17
    var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
    draw_string(font, Vector2(center.x - tw * 0.5, center.y + fs * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _caption(center: Vector2, text: String, font: Font) -> void:
    var fs := 14
    var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
    draw_string(font, Vector2(center.x - tw * 0.5, center.y + fs * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _finger(p: Vector2) -> void:
    draw_circle(p, 13.0, Color(1, 1, 1, 0.35))
    draw_circle(p, 8.0, KEY)


func _arrow(a: Vector2, b: Vector2) -> void:
    draw_line(a, b, HOT, 4.0, true)
    var d := (b - a).normalized()
    var n := Vector2(-d.y, d.x)
    draw_colored_polygon(PackedVector2Array([b + d * 6.0, b - d * 7.0 + n * 7.0, b - d * 7.0 - n * 7.0]), HOT)
