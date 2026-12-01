extends RefCounted
## 툰 머티리얼 생성 헬퍼. 사용: const Toon := preload("res://scripts/world/toon.gd") → Toon.make(color)
## 모든 툰 머티리얼엔 외곽선(outline.gdshader)이 next_pass 로 붙는다 — 색은 바탕색을 진하게 낮춘 것
## params 의 "outline": 선 굵기(픽셀, 0 이면 없음, 기본 OUTLINE_PX)

const TOON_SHADER := preload("res://shaders/toon.gdshader")
const OUTLINE_SHADER := preload("res://shaders/outline.gdshader")
const OUTLINE_PX := 2.2

static var _outlines := {}
static var outline_enabled := true          ## 그래픽 품질 "낮음"이면 끔 (머티리얼 만들 때만 반영)


static func make(color: Color, params: Dictionary = {}) -> ShaderMaterial:
    var m := ShaderMaterial.new()
    m.shader = TOON_SHADER
    m.set_shader_parameter("albedo", color)
    var px := OUTLINE_PX
    for key in params:
        if key == "outline":
            px = float(params[key])
            continue
        m.set_shader_parameter(key, params[key])
    if px > 0.0 and outline_enabled:
        m.next_pass = outline(color, px)
    return m


## 바탕색에 맞춘 진한 외곽선 머티리얼 (색·굵기별로 같이 씀)
static func outline(color: Color, px: float = OUTLINE_PX) -> ShaderMaterial:
    var lc := Color.from_hsv(color.h, clampf(color.s * 1.1 + 0.1, 0.0, 1.0), clampf(color.v * 0.32, 0.06, 0.3))
    var key := "%s_%.2f" % [lc.to_html(false), px]
    if not _outlines.has(key):
        var m := ShaderMaterial.new()
        m.shader = OUTLINE_SHADER
        m.set_shader_parameter("line_color", lc)
        m.set_shader_parameter("width_px", px)
        _outlines[key] = m
    return _outlines[key]
