extends RefCounted
## 만화풍 물 (shaders/water.gdshader). 사용: Water.make_plane(크기, 깊은 색) → MeshInstance3D
const SHADER := preload("res://shaders/water.gdshader")

static var _noise: NoiseTexture2D
static var quality := 3              ## 그래픽 품질 (world 가 정함): 3 촘촘한 물결, 2 성긴 물결, 1 물결 없는 판


static func noise() -> NoiseTexture2D:
	if _noise == null:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.012
		fn.fractal_octaves = 3
		fn.seed = 77
		_noise = NoiseTexture2D.new()
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.generate_mipmaps = true
		_noise.noise = fn
	return _noise


static func material(deep: Color, far: Color = Color(0.45, 0.72, 0.92)) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("deep_color", deep)
	m.set_shader_parameter("far_color", far)
	m.set_shader_parameter("noise_tex", noise())
	return m


## 넓은 바다 판 (가운데가 촘촘해야 물결이 보여서 분할 많이)
static func make_plane(size: float, deep: Color, far: Color = Color(0.45, 0.72, 0.92)) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	var sub: int = [0, 0, 48, 120][clampi(quality, 1, 3)]
	pm.subdivide_width = sub
	pm.subdivide_depth = sub
	mi.mesh = pm
	mi.material_override = material(deep, far)
	if quality <= 1:
		mi.material_override.set_shader_parameter("wave_height", 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
