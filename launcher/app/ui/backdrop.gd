extends Control
## The home page's key art: the game's stills (from its art pack) that slowly push in and
## cross-fade, under a grade that keeps the left side dark for the sign and the buttons,
## drifting haze, dust in the light, film grain and, if the theme flickers, a light that
## dips now and then. With no stills yet it shows the haze alone.

const HOLD := 14.0  ## seconds on each still
const FADE := 2.5

var stills: Array[Texture2D] = []
var _a: TextureRect
var _b: TextureRect
var _i := 0
var _t := 0.0
var _grade: ColorRect
var _fog: ColorRect

const GRADE := """
shader_type canvas_item;
uniform float dip = 0.0;
void fragment() {
	vec2 uv = UV;
	float left = smoothstep(0.78, 0.0, uv.x);
	float bottom = smoothstep(0.42, 1.0, uv.y);
	float top = smoothstep(0.14, 0.0, uv.y);
	float vig = smoothstep(0.4, 1.1, length((uv - vec2(0.64, 0.42)) * vec2(1.25, 1.0)));
	float dark = clamp(left * 0.8 + bottom * 0.62 + top * 0.55 + vig * 0.5, 0.0, 0.95);
	dark = 1.0 - (1.0 - dark) * (1.0 - dip);
	COLOR = vec4(0.035, 0.03, 0.026, dark);
}
"""

const FOG := """
shader_type canvas_item;
render_mode blend_add;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; } return v; }
void fragment() {
	vec2 uv = UV;
	float t = TIME;
	float f = fbm(vec2(uv.x * 2.6 + t * 0.018, uv.y * 1.7 - t * 0.006));
	f = smoothstep(0.42, 0.95, f) * (0.35 + 0.65 * smoothstep(1.0, 0.35, uv.y)) * smoothstep(0.0, 0.5, uv.x);
	float grain = hash(uv * vec2(1280.0, 760.0) + fract(t * 7.0) * 91.0) - 0.5;
	COLOR = vec4(vec3(0.42, 0.36, 0.28) * f * 0.22 + grain * 0.025, 1.0);
}
"""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_a = _still()
	_b = _still()
	_b.modulate.a = 0.0
	_grade = ColorRect.new()
	_grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grade.material = _mat(GRADE)
	add_child(_grade)
	_fog = ColorRect.new()
	_fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fog.material = _mat(FOG)
	add_child(_fog)
	var dust := CPUParticles2D.new()
	dust.amount = 70
	dust.lifetime = 14.0
	dust.preprocess = 14.0
	dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	dust.direction = Vector2(0.3, -1)
	dust.spread = 50.0
	dust.gravity = Vector2(4, -3)
	dust.initial_velocity_min = 2.0
	dust.initial_velocity_max = 9.0
	dust.scale_amount_min = 1.0
	dust.scale_amount_max = 2.6
	dust.color = Color(1.0, 0.86, 0.62, 0.16)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.add_point(0.25, Color(1, 1, 1, 1))
	ramp.add_point(0.75, Color(1, 1, 1, 1))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
	dust.color_ramp = ramp
	dust.name = "Dust"
	add_child(dust)
	resized.connect(_layout)
	_layout()


func _mat(code: String) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	return m


func _still() -> TextureRect:
	var r := TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func _layout() -> void:
	for r in [_a, _b]:
		r.size = size * 1.12
		r.pivot_offset = r.size * 0.5
		r.position = (size - r.size) * 0.5
	_grade.size = size
	_fog.size = size
	var dust := get_node("Dust") as CPUParticles2D
	dust.position = Vector2(size.x * 0.62, size.y * 0.55)
	dust.emission_rect_extents = Vector2(size.x * 0.42, size.y * 0.5)


func set_stills(list: Array[Texture2D]) -> void:
	stills = list
	if stills.is_empty():
		return
	_i = 0
	_a.texture = stills[0]
	_t = 0.0


func _process(delta: float) -> void:
	_t += delta
	var k := clampf(_t / (HOLD + FADE), 0.0, 1.0)
	_a.scale = Vector2.ONE * lerpf(0.94, 1.0, k)
	_a.position.x = (size.x - _a.size.x) * 0.5 + lerpf(-14.0, 14.0, k) * (1.0 if _i % 2 == 0 else -1.0)
	if stills.size() > 1 and _t > HOLD:
		if _b.texture == null or _b.modulate.a == 0.0:
			_b.texture = stills[(_i + 1) % stills.size()]
		_b.modulate.a = clampf((_t - HOLD) / FADE, 0.0, 1.0)
		_b.scale = Vector2.ONE * 0.94
		_b.position.x = _a.position.x
		if _t > HOLD + FADE:
			_i = (_i + 1) % stills.size()
			var swap := _a
			_a = _b
			_b = swap
			move_child(_a, 0)
			_b.modulate.a = 0.0
			_b.texture = null
			_t = FADE
	# a tired light (themes with "flicker"): a short dip every so often
	var dip := 0.0
	if preload("res://app/brand.gd").flicker and fmod(Time.get_ticks_msec() / 1000.0, 9.7) < 0.12:
		dip = 0.28 * randf()
	(_grade.material as ShaderMaterial).set_shader_parameter(&"dip", dip)
