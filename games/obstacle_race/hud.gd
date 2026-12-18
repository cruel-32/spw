extends "res://games/rock_dodge/hud.gd"
## 꽈당 레이스 화면
##   위: 남은 시간·도착 수 / 그 아래: 지금 구간 이름 / 가운데: 카운트다운·"출발!"·결과 / 오른쪽: 진행 막대(모두의 위치)
##   오른쪽 위 메뉴·결과 버튼·관전은 돌피하기 화면 것을 그대로 씀

var _chant: Label               ## 지금 구간 이름
var _go_t := -10.0
var _result_shown := false


func _ready() -> void:
    _touch = Fighter.touch_device()
    set_anchors_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _help = _make_label(16)
    if _touch:
        _help.text = "스틱 이동 · 드래그 시점 · 점프 중 한 번 더 눌러 다이빙 · 추락 시 깃발에서 다시"
    else:
        _help.text = "WASD 이동 · Space 점프 / 공중 재입력 다이빙 · 좌클릭/E 밀치기(길게 돌진)%s" \
                % ("" if game.is_online_match() else " · R 재시작")
    _help.position = Vector2(22, 20)
    _build_menu_bar()
    _build_result_box()
    _build_spectate_bar()
    _top = _make_label(24, true)
    _top.add_theme_constant_override("outline_size", 0)
    _top.add_theme_color_override("font_color", UI.CREAM)
    _top.add_theme_stylebox_override("normal", UI.box(UI.INK, 22, 20, UI.INK, 0, 4))
    _chant = _make_label(22, true)
    _chant.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _chant.add_theme_constant_override("outline_size", 0)
    _chant.add_theme_color_override("font_color", UI.INK)
    _chant.add_theme_stylebox_override("normal", UI.box(UI.YELLOW, 16, 16, UI.INK, 3, 4))
    _center = _make_label(96, true)
    _center.add_theme_constant_override("outline_size", 16)
    _sub = _make_label(22, true)
    _status_label = _make_label(20, true)
    for i in 5:
        var l := _make_label(18)
        l.position = Vector2(22, 62 + i * 30)
        _feed_labels.append(l)


func _spectate_candidates() -> Array[Fighter]:
    var out: Array[Fighter] = []
    for f: Fighter in game.runners():
        if f != game.human:
            out.append(f)
    return out


func _process(delta: float) -> void:
    if game == null:
        return
    _tick_leave(delta)
    if _bar:
        _bar.position = Vector2(_screen().x - _bar.size.x - 22.0, 18.0)
    _update_result_box()
    _update_spectate(delta)
    var scr := _screen()
    var now: float = game.net_now()
    var left: float = game.time_left()
    _top.text = "%d초     도착 %d / %d" % [int(ceil(left)), game.finished.size(), game.fighters.size()]
    if int(game.teams) >= 2:
        var tp: Dictionary = game.team_points()
        var parts := PackedStringArray()
        for t in int(game.teams):
            parts.append("%s %d점" % [Teams.SHORT[t], int(tp.get(t, 0))])
        _top.text += "     " + " · ".join(parts)
    var ser: Dictionary = game.series()
    if int(ser.get("total", 1)) > 1:
        _top.text = "라운드 %d/%d     " % [int(ser.round), int(ser.total)] + _top.text
    _place_centered(_top, 52)

    var human: Fighter = game.human
    var center := ""
    var sub := ""
    var center_col := UI.YELLOW
    var sec_text := ""
    match game.state:
        PartyGame.State.COUNTDOWN:
            center = str(int(ceil(game.countdown_time - game.state_time)))
            sub = "장애물을 피해 결승선까지! 떨어지면 마지막 깃발에서 다시 시작해요"
            if game.record_cs > 0:
                sub = "무작위 코스 · 내 최고 기록 " + game.clock_text(game.record_cs)
            if game.is_client() and game.play_start_t < 0.0:
                center = "…"
                sub = "다른 플레이어를 기다리는 중"
            _go_t = -10.0
        PartyGame.State.PLAYING:
            if _go_t < 0.0:
                _go_t = now
            if now - _go_t < 1.0:
                center = "출발!"
                center_col = Color(0.55, 1.0, 0.6)
            if human and game.is_finished(human) and now - float(game.goal_t) < 2.4:
                center = "1등 골인!" if int(game.finished[human.slot][0]) == 1 else "골인!"
                center_col = UI.YELLOW
                _center.pivot_offset = _center.size * 0.5
                _center.scale = Vector2.ONE * (1.0 + 0.35 * maxf(0.0, 1.0 - (now - float(game.goal_t)) * 3.0))
            else:
                _center.scale = Vector2.ONE
            if human and game.is_finished(human):
                sub = game.human_result + " · 다른 사람을 기다려요"
            elif human:
                var cs := maxi(0, int((now - float(game.play_start_t)) * 100))
                var pace: String = game.clock_text(cs)
                if game.record_cs > 0:
                    pace += "  /  최고 " + game.clock_text(game.record_cs)
                if not game.finished.is_empty():
                    for result in game.finished.values():
                        if int(result[0]) == 1:
                            pace += "  ·  1등 " + game.clock_text(roundi(float(result[1]) * 100))
                            break
                var s = game.section_at(human.global_position.z)
                if s:
                    sec_text = "구간 %d/%d · %s" % [int(s.idx) + 1, game.sections.size(), String(game.Course.NAMES.get(s.kind, ""))]
                    if s.kind == "fork":
                        sec_text = "← 초록 안전길    |    분홍 가속길 ×1.5 →  점프 3회"
                    elif s.kind == "pulse":
                        sec_text = "노랑은 예고 · 빨강은 점프!"
                    elif s.kind == "slalom":
                        sec_text = "지그재그 골목 · 흰 화살표를 따라가세요"
                sec_text = sec_text + "\n" + pace if sec_text != "" else pace
        PartyGame.State.ENDED:
            center = game.winner_text
            center_col = UI.YELLOW
            sub = game.human_result
    _chant.text = sec_text
    _chant.visible = sec_text != ""
    _center.text = center
    _center.add_theme_color_override("font_color", center_col)
    _sub.text = sub
    _play_sounds(center, human)
    _place_centered(_chant, 96)
    _place_centered(_center, scr.y * 0.24)
    _place_centered(_sub, scr.y * 0.24 + 118)

    var feed: Array = game.feed
    var t_now := Time.get_ticks_msec() / 1000.0
    for i in _feed_labels.size():
        var l := _feed_labels[i]
        if i < feed.size():
            var e: Dictionary = feed[i]
            var c: Color = e["color"]
            c.a = clampf(1.0 - (t_now - float(e["time"]) - 5.0), 0.0, 1.0)
            l.text = e["text"]
            l.add_theme_color_override("font_color", c)
            l.visible = c.a > 0.0
        else:
            l.visible = false
    queue_redraw()


func _draw() -> void:
    if game == null:
        return
    _draw_progress(_screen())


## 오른쪽 세로 막대: 아래 = 출발선, 위 = 결승선. 점 = 각 참가자 (나는 크게, 탈락은 회색)
func _draw_progress(scr: Vector2) -> void:
    var x := scr.x - 46.0
    var top := 150.0
    var bottom := scr.y - (230.0 if _touch else 150.0)
    if bottom - top < 120.0:
        return
    var frame := StyleBoxFlat.new()
    frame.bg_color = Color(UI.CREAM, 0.85)
    frame.border_color = UI.INK
    frame.set_border_width_all(3)
    frame.set_corner_radius_all(12)
    draw_style_box(frame, Rect2(Vector2(x - 12, top - 14), Vector2(24, bottom - top + 28)))
    draw_line(Vector2(x - 10, top), Vector2(x + 10, top), UI.RED, 4.0)
    var font := get_theme_default_font()
    draw_string(font, Vector2(x - 40, top - 22), "결승", HORIZONTAL_ALIGNMENT_CENTER, 80, 16, UI.INK)
    var me: Fighter = game.human
    for f: Fighter in game.fighters:
        if f == me:
            continue
        _dot(f, x, top, bottom, 6.0)
    if me:
        _dot(me, x, top, bottom, 10.0)


func _dot(f: Fighter, x: float, top: float, bottom: float, r: float) -> void:
    var p: float = game.progress(f)
    var y := lerpf(bottom, top, p)
    var col: Color = f.body_color
    if game.is_finished(f):
        col = UI.YELLOW
    draw_circle(Vector2(x, y), r + 2.0, UI.INK)
    draw_circle(Vector2(x, y), r, col)


# ---- 소리: 카운트다운·통과·끝
var _last_c := ""
var _last_s := -1
var _last_result := ""


func _play_sounds(center: String, human: Fighter) -> void:
    if center != _last_c and game.state == PartyGame.State.COUNTDOWN and center.is_valid_int():
        Sfx.play("count_tick")
    if game.human_result != _last_result and human and game.is_finished(human):
        Sfx.play("count_go")
    if game.state != _last_s and game.state == PartyGame.State.ENDED:
        if human and game.is_finished(human) and int(game.finished[human.slot][0]) == 1:
            Sfx.play("win")
        else:
            Sfx.play("whistle")
    _last_c = center
    _last_s = game.state
    _last_result = game.human_result
