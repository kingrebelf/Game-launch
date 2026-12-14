extends Control
## The download's progress: a bar that fills in the accent colour, with a glowing head on
## the leading edge and light running along it while it moves.

const Pal := preload("res://app/pal.gd")

var value := 0.0  ## 0..1
var moving := false
var tint := Pal.ACCENT
var _shown := 0.0
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(200, 30)


func _process(delta: float) -> void:
	_t += delta
	_shown = lerpf(_shown, value, clampf(delta * 6.0, 0.0, 1.0))
	if absf(_shown - value) < 0.0005:
		_shown = value
	queue_redraw()


func _draw() -> void:
	var y := size.y - 9.0
	var w := size.x
	# the track
	draw_rect(Rect2(0, y - 1, w, 4), Color(Pal.EDGE, 0.9))
	var fill := w * _shown
	draw_rect(Rect2(0, y - 1, fill, 4), tint)
	if fill > 2:
		draw_texture_rect(Pal.GLOW, Rect2(-20, y - 16, fill + 40, 32), false, Color(tint, 0.18))
	# moving: light runs along the filled part
	if moving and fill > 8:
		var run := fmod(_t * 0.6, 1.0) * fill
		draw_texture_rect(Pal.GLOW, Rect2(run - 30, y - 10, 60, 22), false, Color(Pal.ACCENT_CORE, 0.35))
	# the head
	var hx := clampf(fill, 6.0, w - 6.0)
	var pulse := 0.5 + 0.5 * sin(_t * 5.0) if moving else 0.0
	draw_texture_rect(Pal.GLOW, Rect2(hx - 16, y - 15, 32, 32), false, Color(Pal.ACCENT_CORE, 0.35 + 0.3 * pulse))
	draw_circle(Vector2(hx, y + 1), 5.0, tint)
	draw_circle(Vector2(hx, y + 1), 2.5, Pal.ACCENT_CORE)
