extends "res://games/rock_dodge/hud.gd"
## 크레이지 봄버 화면
##   위: 남은 시간·생존 / 왼쪽 위 작은 칸: 내 폭탄·범위·속도·쿨타임 (그림 아이콘) / 가운데: 카운트다운·결과 / 아래: 던지기 막대, 유령이면 던지기 안내
##   오른쪽 위 메뉴·결과 버튼은 돌피하기 화면 것을 그대로 씀. 탈락해도 관전 대신 유령으로 계속 참여

var _stats: StatBox
var _ghost: Label
var _cool: Label                   ## 던지기 막대 위 글자: 쿨타임 0.5초 / 차징 / 던지기 준비


func _ready() -> void:
    _touch = Fighter.touch_device()
    set_anchors_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _help = _make_label(16)
    if _touch:
        _help.text = "왼쪽 스틱 이동 · 오른쪽 드래그 시점 · 던지기 버튼 탭 = 발밑에 놓기, 누르다 떼기 = 던지기 · 점프 버튼"
    else:
        _help.text = "WASD 이동 · 마우스 시점 · 휠 확대/축소 · 좌클릭/E 탭 = 발밑에 놓기, 누르다 떼기 = 멀리 던지기 · Space 점프%s" \
                % ("" if game.is_online_match() else " · R 재시작")
    _help.position = Vector2(22, 20)
    _build_menu_bar()
    _build_result_box()
    _build_spectate_bar()
    _top = _make_label(24, true)
    _top.add_theme_constant_override("outline_size", 0)
    _top.add_theme_color_override("font_color", UI.CREAM)
    _top.add_theme_stylebox_override("normal", UI.box(UI.INK, 22, 20, UI.INK, 0, 4))
    _center = _make_label(96, true)
    _center.add_theme_constant_override("outline_size", 16)
    _sub = _make_label(22, true)
    _status_label = _make_label(20, true)
    _stats = StatBox.new()
    _stats.position = Vector2(22, 54)
    add_child(_stats)
    _ghost = _make_label(22, true)
    _cool = _make_label(20, true)
    _cool.add_theme_constant_override("outline_size", 0)
    _cool.add_theme_stylebox_override("normal", UI.box(UI.INK, 12, 2, UI.INK, 0, 4))
    for i in 5:
        var l := _make_label(18)
        l.position = Vector2(22, 54 + StatBox.H + 14 + i * 30)
        _feed_labels.append(l)


func _spectate_candidates() -> Array[Fighter]:
    return []


func _process(delta: float) -> void:
    if game == null:
        return
    _tick_leave(delta)
    if _bar:
        _bar.position = Vector2(_screen().x - _bar.size.x - 22.0, 18.0)
    _update_result_box()
    var scr := _screen()
    var left: float = maxf(game.TIME_LIMIT - game.elapsed, 0.0) if game.state == PartyGame.State.PLAYING else game.TIME_LIMIT
    var alive: int = game.alive_fighters().size()
    _top.text = "%d:%02d     생존 %d / %d" % [int(ceil(left)) / 60, int(ceil(left)) % 60, alive, game.fighters.size()]
    if int(game.teams) >= 2:
        var parts := PackedStringArray()
        for t in int(game.teams):
            var n := 0
            for f: Fighter in game.fighters:
                if f.team == t and not f.dead:
                    n += 1
            parts.append("%s %d" % [Teams.SHORT[t], n])
        _top.text += "     " + " · ".join(parts)
    var ser: Dictionary = game.series()
    if int(ser.get("total", 1)) > 1:
        _top.text = "라운드 %d/%d     " % [int(ser.round), int(ser.total)] + _top.text
    _place_centered(_top, 52)

    var human: Fighter = game.human
    var center := ""
    var sub := ""
    var center_col := UI.YELLOW
    match game.state:
        PartyGame.State.COUNTDOWN:
            center = str(int(ceil(game.countdown_time - game.state_time)))
            sub = "폭탄을 던져 블록을 부수고 상대를 맞혀요! 불길에 맞거나 가시 바닥에 떨어지면 탈락"
            if game.is_client() and game.play_start_t < 0.0:
                center = "…"
                sub = "다른 플레이어를 기다리는 중"
        PartyGame.State.PLAYING:
            if game.state_time < 1.0:
                center = "시작!"
            if human and human.dead:
                sub = game.human_result
        PartyGame.State.ENDED:
            center = game.winner_text
            sub = game.human_result if human and human.dead else ""
    _center.text = center
    _center.add_theme_color_override("font_color", center_col)
    _sub.text = sub
    _play_sounds(center, human)
    _place_centered(_center, scr.y * 0.22)
    _place_centered(_sub, scr.y * 0.22 + 118)

    # 내 능력치 / 유령 안내
    var bottom := scr.y - (250.0 if _touch else 70.0)
    if human and not human.dead and game.state != PartyGame.State.ENDED:
        var s := human.slot
        _stats.set_values(["폭탄 %d" % game.stat(s, 0), "범위 %.1fm" % game.Phys.blast_radius(game.stat(s, 1)),
                "속도 %d" % game.stat(s, 2), "쿨 %.2f초" % game.throw_cooldown(human)])
        _stats.visible = true
        # 던지기 막대 글자 (돌피하기처럼): 쿨타임 남은 시간 / 차징 / 준비
        var col := UI.TEAL
        if human.cooldown_timer > 0.0:
            _cool.text = "쿨타임 %.1f초" % human.cooldown_timer
            col = UI.BLUE
        elif human.charging and human.charge_time >= human.tap_threshold:
            _cool.text = "차징 %d%%" % int(round(human.get_charge_ratio() * 100.0))
            col = UI.YELLOW
        elif game.active_bombs_of(s) >= game.stat(s, 0):
            _cool.text = "폭탄이 터지길 기다리는 중"
            col = UI.CREAM
        else:
            _cool.text = "던지기 준비!"
        _cool.add_theme_color_override("font_color", col.lightened(0.35))
        _cool.visible = game.state == PartyGame.State.PLAYING
        _place_centered(_cool, bottom - 38.0)
    else:
        _stats.visible = false
        _cool.visible = false
    if human and human.dead and game.ghosts.has(human.slot) and game.state == PartyGame.State.PLAYING:
        var cd: float = game.ghost_cooldown_left(human.slot)
        var key := "던지기 버튼" if _touch else "좌클릭/E"
        _ghost.text = "유령: 이동으로 테두리를 돌고 %s로 폭탄 던지기 — %s" % [key, ("%.1f초 뒤 다시 던질 수 있어요" % cd) if cd > 0.0 else "지금 던질 수 있어요!"]
        _ghost.add_theme_color_override("font_color", UI.CREAM if cd > 0.0 else UI.YELLOW)
        _ghost.visible = true
        _place_centered(_ghost, bottom)
    else:
        _ghost.visible = false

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
    if game == null or game.board == null or game.state == PartyGame.State.COUNTDOWN:
        return
    _draw_minimap()
    if game.state == PartyGame.State.PLAYING:
        _draw_cool_bar()


## 던지기 막대 (돌피하기와 같은 모양): 차징 = 노랑→빨강, 쿨타임 = 파랑으로 차오름, 준비 = 꽉 찬 청록
func _draw_cool_bar() -> void:
    var h: Fighter = game.human
    if h == null or h.dead:
        return
    var scr := _screen()
    var pos := Vector2((scr.x - BAR_W) * 0.5, scr.y - (250.0 if _touch else 70.0) + 6.0)
    var frame := StyleBoxFlat.new()
    frame.bg_color = UI.CREAM
    frame.border_color = UI.INK
    frame.set_border_width_all(3)
    frame.set_corner_radius_all(int(BAR_H * 0.5 + 4))
    draw_style_box(frame, Rect2(pos - Vector2(5, 5), Vector2(BAR_W + 10, BAR_H + 10)))
    var fill := 1.0
    var col := UI.TEAL
    if h.cooldown_timer > 0.0:
        fill = 1.0 - h.cooldown_timer / maxf(h.cooldown_total, 0.01)
        col = UI.BLUE
    elif h.charging and h.charge_time >= h.tap_threshold:
        fill = h.get_charge_ratio()
        col = UI.YELLOW.lerp(UI.RED, fill)
        if fill >= 0.999:
            col = col.lerp(Color.WHITE, 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.025))
    elif game.active_bombs_of(h.slot) >= game.stat(h.slot, 0):
        col = Color(UI.INK, 0.3)
    if fill > 0.02:
        var bar := StyleBoxFlat.new()
        bar.bg_color = col
        bar.set_corner_radius_all(int(BAR_H * 0.5))
        draw_style_box(bar, Rect2(pos, Vector2(maxf(BAR_W * fill, BAR_H), BAR_H)))


## 오른쪽 아래 작은 지도: 기둥·상자·폭탄·사람 (카메라를 가까이 당겨도 전체 상황이 보이게)
func _draw_minimap() -> void:
    var b = game.board
    var cell := 7.0
    var size := Vector2(b.w, b.h) * cell
    var scr := _screen()
    var origin := Vector2(scr.x - size.x - 18.0, scr.y - size.y - (250.0 if _touch else 18.0))
    if origin.y < 160.0:
        return
    draw_rect(Rect2(origin - Vector2(4, 4), size + Vector2(8, 8)), Color(UI.INK, 0.8))
    for y in b.h:
        for x in b.w:
            var c0 := Vector2i(x, y)
            var hh: int = b.height(c0)
            var col := Color(0.42, 0.44, 0.52)
            if hh == 0:
                col = Color(1.0, 0.36, 0.08)
            elif hh > 0:
                col = Color(0.45, 0.3, 0.2).lerp(Color(0.92, 0.8, 0.52), float(hh) / 5.0)
            draw_rect(Rect2(origin + Vector2(x, y) * cell, Vector2(cell - 1, cell - 1)), col)
    var now: float = game.net_now()
    for fl in game.flames:
        if now < float(fl.t1):
            var fp: Vector3 = fl.p
            draw_circle(origin + Vector2((fp.x - b.x0) / b.TILE, (fp.z - b.z0) / b.TILE) * cell, float(fl.r) / b.TILE * cell, Color(1.0, 0.92, 0.25, 0.85))
    for id in game.bombs:
        var bp: Vector3 = game.bombs[id].s.p
        draw_circle(origin + Vector2((bp.x - b.x0) / b.TILE, (bp.z - b.z0) / b.TILE) * cell, cell * 0.4, Color(0.1, 0.1, 0.12))
    for f: Fighter in game.fighters:
        if f.dead:
            continue
        var p: Vector3 = f.global_position
        var m := origin + Vector2((p.x - b.x0) / b.TILE, (p.z - b.z0) / b.TILE) * cell
        var r := 4.5 if f == game.human else 3.0
        draw_circle(m, r + 1.5, UI.INK)
        draw_circle(m, r, f.body_color)


# ---- 소리: 카운트다운·끝
var _last_c := ""
var _last_s := -1


func _play_sounds(center: String, human: Fighter) -> void:
    if center != _last_c and game.state == PartyGame.State.COUNTDOWN and center.is_valid_int():
        Sfx.play("count_tick")
    if center == "시작!" and _last_c != center:
        Sfx.play("count_go")
    if game.state != _last_s and game.state == PartyGame.State.ENDED:
        if human and not human.dead:
            Sfx.play("win")
        else:
            Sfx.play("whistle")
    _last_c = center
    _last_s = game.state


## 왼쪽 위 작은 능력치 칸: 그림 아이콘(폭탄·불꽃·속도·시계) + 값. 글꼴에 없는 이모지 대신 직접 그림
class StatBox extends Control:
    const W := 150.0
    const H := 116.0
    const ROW := 26.0
    var _vals: Array = ["", "", "", ""]

    func _init() -> void:
        mouse_filter = Control.MOUSE_FILTER_IGNORE
        size = Vector2(W, H)
        custom_minimum_size = size

    func set_values(v: Array) -> void:
        if v != _vals:
            _vals = v
            queue_redraw()

    func _draw() -> void:
        draw_style_box(UI.box(Color(UI.INK, 0.82), 12, 0), Rect2(Vector2.ZERO, size))
        var font := get_theme_default_font()
        for i in 4:
            var c := Vector2(20, 18 + i * ROW)
            match i:
                0:      # 폭탄: 검은 공 + 심지 + 불똥
                    draw_circle(c + Vector2(0, 2), 7.5, Color(0.12, 0.12, 0.16))
                    draw_circle(c + Vector2(-2.5, -0.5), 2.2, Color(1, 1, 1, 0.35))
                    draw_line(c + Vector2(4, -4), c + Vector2(7, -8), Color(0.75, 0.6, 0.4), 2.0)
                    draw_circle(c + Vector2(7.5, -8.5), 2.4, UI.YELLOW)
                1:      # 불꽃: 주황 물방울 + 노란 속
                    var pts := PackedVector2Array([c + Vector2(0, -9)])
                    for k in 13:
                        var a := -0.15 * PI + 1.3 * PI * k / 12.0      # 아래쪽 둥근 부분
                        pts.append(c + Vector2(cos(a), sin(a)) * 6.5 + Vector2(0, 2))
                    draw_colored_polygon(pts, Color(1.0, 0.45, 0.1))
                    draw_circle(c + Vector2(0, 3), 3.4, Color(1.0, 0.85, 0.3))
                2:      # 속도: 하늘색 겹화살
                    for k in 2:
                        var o := c + Vector2(-5 + k * 6, 0)
                        draw_polyline(PackedVector2Array([o + Vector2(-3, -6), o + Vector2(3, 0), o + Vector2(-3, 6)]), Color(0.45, 0.85, 1.0), 3.0)
                3:      # 쿨타임: 초록 시계
                    draw_arc(c, 7.5, 0, TAU, 20, Color(0.45, 0.9, 0.5), 2.5)
                    draw_line(c, c + Vector2(0, -5), Color(0.45, 0.9, 0.5), 2.0)
                    draw_line(c, c + Vector2(4, 0), Color(0.45, 0.9, 0.5), 2.0)
            draw_string(font, Vector2(36, 24 + i * ROW), String(_vals[i]), HORIZONTAL_ALIGNMENT_LEFT, W - 42, 16, UI.CREAM)
