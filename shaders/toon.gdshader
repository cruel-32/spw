shader_type spatial;
// 단색 오브젝트용 툰 머티리얼 (캐릭터, 나무, 바위, 유적)

uniform vec4 albedo : source_color = vec4(1.0);
// 표면 얼룩 (0 = 없음). 물체 기준 좌표의 부드러운 잡음으로 색을 살짝 어둡게 — 넓은 단색 면이 밋밋해 보이지 않게
uniform float detail : hint_range(0.0, 0.5) = 0.0;
uniform float detail_scale = 1.3;

varying vec3 obj_pos;

float _hash(vec3 p) {
    p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
    p *= 17.0;
    return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float _vnoise(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(_hash(i), _hash(i + vec3(1, 0, 0)), f.x),
                   mix(_hash(i + vec3(0, 1, 0)), _hash(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(_hash(i + vec3(0, 0, 1)), _hash(i + vec3(1, 0, 1)), f.x),
                   mix(_hash(i + vec3(0, 1, 1)), _hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
    obj_pos = VERTEX;
}

#include "res://shaders/toon_light.gdshaderinc"

void fragment() {
    vec3 c = albedo.rgb;
    if (detail > 0.0) {
        vec3 q = obj_pos * detail_scale;
        float n = _vnoise(q) * 0.65 + _vnoise(q * 2.7 + 7.0) * 0.35;
        c *= 1.0 - detail * smoothstep(0.35, 0.85, n);
    }
    ALBEDO = c;
    ROUGHNESS = 1.0;
    SPECULAR = 0.0;
}
