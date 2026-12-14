extends Button
## The big button: INSTALL, UPDATE, PLAY... A bevelled plate with a lit accent face, a slow
## glow pulse when it's the thing to press, a sheen across it on hover.

const Pal := preload("res://app/pal.gd")

var label := "PLAY"
var sub := ""
var hot := true  ## the lit accent face (else steel, for PAUSE and the like)
var _t := 0.0
var _hover := 0.0
var _press := 0.0


func _ready() -> void:
	flat = true
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(320, 78)
	mouse_entered.connect(func(): set_meta("hover", true))
	mouse_exited.connect(func(): set_meta("hover", false))
	button_down.connect(func(): _press = 1.0)


func set_state(l: String, s: String, is_hot: bool, enabled: bool) -> void:
	label = l
	sub = s
	hot = is_hot
	disabled = not enabled
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if enabled else Control.CURSOR_ARROW
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	_hover = move_toward(_hover, 1.0 if bool(get_meta("hover", false)) and not disabled else 0.0, delta * 6.0)
	_press = move_toward(_press, 0.0, delta * 5.0)
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var on := hot and not disabled
	var pulse := 0.5 + 0.5 * sin(_t * 2.2)
	# glow behind
	if on:
		var g := Rect2(r.position - Vector2(40, 34), r.size + Vector2(80, 68))
		draw_texture_rect(Pal.GLOW, g, false, Color(Pal.ACCENT, 0.20 + 0.14 * pulse + 0.2 * _hover))
	# bevelled plate
	draw_rect(r.grow(3), Color(0, 0, 0, 0.75))
	draw_rect(r.grow(1), Pal.TRIM.darkened(0.45) if on else Pal.EDGE.lightened(0.1))
	var face := r.grow(-3)
	var top := Pal.ACCENT.lerp(Pal.ACCENT_CORE, 0.25 + 0.15 * _hover) if on else Pal.PANEL_LIFT.lightened(0.06 * _hover)
	var bot := Pal.ACCENT.darkened(0.42) if on else Pal.PANEL
	if disabled:
		top = Pal.EDGE
		bot = Pal.PANEL
	var steps := 18
	for i in steps:
		var y0 := face.position.y + face.size.y * i / steps
		draw_rect(Rect2(face.position.x, y0, face.size.x, face.size.y / steps + 1), top.lerp(bot, float(i) / (steps - 1)))
	draw_rect(Rect2(face.position, Vector2(face.size.x, 2)), Color(1, 1, 1, 0.35 if on else 0.08))
	draw_rect(Rect2(face.position + Vector2(0, face.size.y - 2), Vector2(face.size.x, 2)), Color(0, 0, 0, 0.4))
	# sheen on hover
	if _hover > 0.01:
		var x := fmod(_t * 0.9, 1.6) * (size.x + 120) - 60
		var poly := PackedVector2Array([Vector2(x, 3), Vector2(x + 34, 3), Vector2(x + 8, size.y - 3), Vector2(x - 26, size.y - 3)])
		var clipped := Geometry2D.intersect_polygons(poly, PackedVector2Array([face.position, Vector2(face.end.x, face.position.y), face.end, Vector2(face.position.x, face.end.y)]))
		for c in clipped:
			draw_colored_polygon(c, Color(1, 1, 1, 0.16 * _hover))
	# lettering
	var ink := Pal.INK if on else (Pal.TEXT if not disabled else Pal.TEXT_FAINT)
	var f := Pal.oswald(650, 3)
	var fs := 34 if sub == "" else 30
	var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while w > size.x - 40 and fs > 16:
		fs -= 1
		w = f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var y := size.y * 0.5 + fs * 0.36 - (8 if sub != "" else 0) + _press * 1.5
	if on:
		draw_string(f, Vector2((size.x - w) * 0.5, y + 1), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.35))
	draw_string(f, Vector2((size.x - w) * 0.5, y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
	if sub != "":
		var sf := Pal.oswald(500, 2)
		var sw := sf.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(sf, Vector2((size.x - sw) * 0.5, y + 20), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(ink, 0.75))
	if has_focus() and not disabled:
		draw_rect(r.grow(5), Color(Pal.ACCENT_CORE, 0.5), false, 1.5)
