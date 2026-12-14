extends Control
## Glowing sign lettering: each letter is its own tube with a halo behind. With
## `flicker` above 0 the tubes hum, dip and now and then die for a moment.

const Pal := preload("res://app/pal.gd")

var text := ""
var font_size := 96
var tube := Pal.ACCENT
var core := Pal.ACCENT_CORE
var dead: PackedInt32Array = []
var flicker := 1.0
var spacing := 4
var font: Font
var halo := 0.55

var _letters: Array[Label] = []
var _glows: Array = []
var _energy: PackedFloat32Array = []
var _target: PackedFloat32Array = []
var _box: HBoxContainer
var _halo: TextureRect
var _t := 0.0
var _power := 1.0


func setup(t: String, fs: int, tube_col: Color, core_col: Color, f: Font = null) -> Control:
	text = t
	font_size = fs
	tube = tube_col
	core = core_col
	font = f
	return self


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_halo = TextureRect.new()
	_halo.texture = Pal.GLOW
	_halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_halo.stretch_mode = TextureRect.STRETCH_SCALE
	_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_halo.modulate = Color(tube, halo * 0.5)
	add_child(_halo)
	_box = HBoxContainer.new()
	_box.add_theme_constant_override(&"separation", spacing)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	var ls := LabelSettings.new()
	ls.font = font if font else Pal.oswald(500)
	ls.font_size = font_size
	ls.font_color = core
	ls.outline_size = maxi(2, font_size / 22)
	ls.outline_color = tube
	ls.shadow_size = maxi(8, font_size / 5)
	ls.shadow_color = Color(tube, 0.33)
	ls.shadow_offset = Vector2.ZERO
	for i in text.length():
		var l := Label.new()
		l.text = text[i]
		l.label_settings = ls
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box.add_child(l)
		if text[i] != " ":
			var g := TextureRect.new()
			g.texture = Pal.GLOW
			g.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			g.stretch_mode = TextureRect.STRETCH_SCALE
			g.mouse_filter = Control.MOUSE_FILTER_IGNORE
			g.show_behind_parent = true
			g.self_modulate = Color(tube, 0.55)
			l.add_child(g)
			_glows.append([i, g])
			l.resized.connect(func():
				g.size = l.size * Vector2(1.9, 1.5)
				g.position = (l.size - g.size) * 0.5)
		_letters.append(l)
	_energy.resize(_letters.size())
	_target.resize(_letters.size())
	_energy.fill(1.0)
	_target.fill(1.0)
	_box.resized.connect(_fit)
	_fit.call_deferred()


func _fit() -> void:
	custom_minimum_size = _box.get_combined_minimum_size()
	_box.size = custom_minimum_size
	var pad := Vector2(font_size * 1.2, font_size * 0.9)
	_halo.position = -pad
	_halo.size = custom_minimum_size + pad * 2.0


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	for i in _letters.size():
		var is_dead := dead.has(i)
		if randf() < delta * 0.5 * flicker:
			_target[i] = randf_range(0.05, 0.6)
		elif randf() < delta * 4.0:
			_target[i] = 1.0 if not is_dead else randf_range(0.12, 0.22)
		if is_dead and randf() < delta * 0.25 * flicker:
			_target[i] = 0.9
		_energy[i] = lerpf(_energy[i], _target[i], clampf(delta * 28.0, 0.0, 1.0))
		var hum := 0.96 + 0.04 * sin(_t * 120.0 + i)
		var e := _energy[i] * hum * _power
		var lit := 0.3 + 0.7 * clampf(e, 0.0, 1.0)
		_letters[i].modulate = Color(lit, lit * (0.92 + 0.08 * e), lit * (0.85 + 0.15 * e), 1.0)
	for pair in _glows:
		(pair[1] as TextureRect).self_modulate.a = 0.55 * clampf(_energy[pair[0]] * _power, 0.0, 1.0) / maxf(0.3, _letters[pair[0]].modulate.r)
	var avg := 0.0
	for e in _energy:
		avg += e
	avg /= maxf(1.0, _energy.size())
	_halo.modulate.a = halo * 0.5 * avg * _power


## Flickers the sign on like a cold tube catching.
func power_on(time := 1.2) -> void:
	_power = 0.0
	var tw := create_tween()
	for i in 6:
		tw.tween_property(self, ^"_power", randf_range(0.3, 1.0), time / 12.0)
		tw.tween_property(self, ^"_power", randf_range(0.0, 0.15), time / 12.0)
	tw.tween_property(self, ^"_power", 1.0, 0.05)
