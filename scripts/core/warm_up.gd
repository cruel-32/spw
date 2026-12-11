extends RefCounted
## 경기 전에 미리 데우기 (불러오는 화면에서 — 경기 중 처음 나오는 것 때문에 멈칫하지 않게)
##   PartyGame.warm_up() 이 부른다: 효과음 전부 불러오기 · 글자 미리 그리기 · 연출(입자·폭발·물 튀김 등)을 카메라 앞에서 몇 프레임 그리기
##   글자: 게임마다 나올 수 있는 한글(scripts/core/glyph_text.gd, tools/gen_glyph_warm.py 가 만듦)을 자주 쓰는 크기로 글꼴 캐시에 그려 둠

const GlyphText := preload("res://scripts/core/glyph_text.gd")
const UI := preload("res://scripts/ui/ui_kit.gd")

## [글꼴, [크기, 외곽선]] — 머리 위 글씨(Label3D 56/12)와 HUD 에서 자주 쓰는 크기
const BODY_SIZES := [Vector2i(56, 12), Vector2i(18, 0), Vector2i(22, 0), Vector2i(26, 0), Vector2i(30, 0)]
const DISPLAY_SIZES := [Vector2i(22, 0), Vector2i(26, 0), Vector2i(30, 0), Vector2i(40, 0), Vector2i(52, 0), Vector2i(64, 0)]

static var _glyphs_done := {}           ## 게임 id → true (글꼴 캐시는 앱이 켜져 있는 동안 남음)


static func glyphs(tree: SceneTree, game_id: String, frame_budget_ms: int = 30) -> void:
    var text := ""
    if not _glyphs_done.has(""):
        text += GlyphText.COMMON + "0123456789+-%!?.:()/×★"
        _glyphs_done[""] = true
    if not _glyphs_done.has(game_id):
        text += String(GlyphText.GAMES.get(game_id, ""))
        _glyphs_done[game_id] = true
    if text == "":
        return
    var ts := TextServerManager.get_primary_interface()
    var t := Time.get_ticks_msec()
    var t_all := t
    var n := 0
    for pair in [[UI.BODY_FONT, BODY_SIZES], [UI.DISPLAY_FONT, DISPLAY_SIZES]]:
        var font: Font = pair[0]
        for sz: Vector2i in pair[1]:
            for rid in font.get_rids():
                for i in text.length():
                    var gi := ts.font_get_glyph_index(rid, sz.x, text.unicode_at(i), 0)
                    if gi != 0:
                        ts.font_render_glyph(rid, sz, gi)
                        n += 1
                if Time.get_ticks_msec() - t > frame_budget_ms:
                    await tree.process_frame
                    t = Time.get_ticks_msec()
    print("[load] glyphs=%d ms=%d" % [n, Time.get_ticks_msec() - t_all])
