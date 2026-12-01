shader_type spatial;
// 만화풍 물: 잔물결(정점), 보는 각도에 따라 먼 곳은 밝게, 흘러가는 흰 물결 무늬, 해 반짝임
render_mode cull_back, shadows_disabled, unshaded;   // 색을 그대로 내려고 조명 없이, 해 반짝임만 직접 계산

uniform vec4 deep_color : source_color = vec4(0.08, 0.36, 0.72, 1.0);
uniform vec4 far_color : source_color = vec4(0.45, 0.72, 0.92, 1.0);
uniform vec4 foam_color : source_color = vec4(0.92, 0.97, 1.0, 1.0);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float wave_height = 0.35;
uniform float pattern_scale = 0.03;
uniform float flow_speed = 0.02;
uniform vec3 sun_dir = vec3(-0.45, 0.75, -0.48);   // 해 쪽 방향 (월드)

varying vec3 wpos;

void vertex() {
    vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    float h = sin(w.x * 0.11 + TIME * 0.9) * 0.5 + sin(w.z * 0.07 - TIME * 0.7) * 0.5
            + sin((w.x + w.z) * 0.19 + TIME * 1.3) * 0.25;
    VERTEX.y += h * wave_height;
    // 기울기로 법선 근사 (빛·반짝임이 물결 따라 움직이게)
    float dx = cos(w.x * 0.11 + TIME * 0.9) * 0.055 + cos((w.x + w.z) * 0.19 + TIME * 1.3) * 0.0475;
    float dz = cos(w.z * 0.07 - TIME * 0.7) * 0.035 + cos((w.x + w.z) * 0.19 + TIME * 1.3) * 0.0475;
    NORMAL = normalize(vec3(-dx * wave_height, 1.0, -dz * wave_height));
    wpos = w;
}

void fragment() {
    vec2 uv = wpos.xz * pattern_scale;
    vec2 drift = vec2(1.0, 0.6) * TIME * flow_speed;
    float n1 = texture(noise_tex, uv + drift).r;
    float n2 = texture(noise_tex, uv * 1.9 - drift * 1.4 + 0.37).r;
    float n = n1 * 0.6 + n2 * 0.4;
    // 물결 무늬: 잡음의 같은 높이 선을 얇은 띠로 (등고선) → 만화 같은 흰 물결
    float band = abs(fract(n * 4.0 + TIME * 0.05) - 0.5);
    float foam = smoothstep(0.06, 0.02, band) * smoothstep(0.45, 0.6, n);
    float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
    vec3 col = mix(deep_color.rgb, far_color.rgb, clamp(fres * 0.9 + n * 0.12, 0.0, 1.0));
    col = mix(col, foam_color.rgb, foam * 0.6);
    // 해 반짝임: 물결 법선 기준 반사 하이라이트를 띄엄띄엄 (잡음으로 끊음)
    vec3 n_w = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
    vec3 v_w = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
    vec3 hv = normalize(normalize(sun_dir) + v_w);
    float spec = pow(clamp(dot(n_w, hv), 0.0, 1.0), 180.0) * smoothstep(0.5, 0.7, n2);
    col += vec3(1.0) * spec * 0.8;
    ALBEDO = col;
}
