extends Control
## The station's news ticker along the bottom (the game's main menu has the same one):
## headlines and notices crawl right to left.

const Pal := preload("res://app/pal.gd")

var items: PackedStringArray = []
var speed := 46.0
var _x := 0.0
var _w := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


const GAP := 64.0
const FS := 14


func set_items(list: PackedStringArray) -> void:
	items = list
	_w = 0.0
	for it in items:
		_w += Pal.F_DATA.get_string_size(it, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x + GAP
	_w = maxf(1.0, _w)


func _process(delta: float) -> void:
	_x = fmod(_x + delta * speed, _w)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Pal.BG, 0.92))
	draw_rect(Rect2(0, 0, size.x, 1), Color(Pal.TRIM, 0.35))
	if items.is_empty():
		return
	var x := -_x
	var y := size.y * 0.5
	while x < size.x:
		for it in items:
			var w := Pal.F_DATA.get_string_size(it, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x
			if x + w > 0 and x < size.x:
				draw_string(Pal.F_DATA, Vector2(x, y + 5), it, HORIZONTAL_ALIGNMENT_LEFT, -1, FS, Pal.TEXT_DIM)
			var c := Vector2(x + w + GAP * 0.5, y)
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -5), c + Vector2(1.6, -1.6), c + Vector2(5, 0), c + Vector2(1.6, 1.6),
				c + Vector2(0, 5), c + Vector2(-1.6, 1.6), c + Vector2(-5, 0), c + Vector2(-1.6, -1.6)]), Color(Pal.ACCENT, 0.8))
			x += w + GAP
