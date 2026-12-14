extends Control
## Split-flap countdown to the end of the deals on now; red for the last 15 minutes.

const Pal := preload("res://app/pal.gd")
const ArtLib := preload("res://app/art.gd")

var store: Node
var ends := 0
var label := "THESE DEALS END IN"
var _t := 0.0
var _shown := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func secs_left() -> int:
	return maxi(0, ends - (store.now() if store else int(Time.get_unix_time_from_system())))


func _process(delta: float) -> void:
	_t += delta
	var s := ArtLib.clock(secs_left())
	if s != _shown or secs_left() < 900:
		_shown = s
		queue_redraw()


func _draw() -> void:
	var hot := secs_left() < 900
	var top := 0.0
	if label != "":
		var l := "LAST CHANCE! ENDS IN" if hot else label
		var f := Pal.oswald(500, 3)
		var ls := int(clampf(size.y * 0.22, 10, 15))
		var lw := f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x
		draw_string(f, Vector2((size.x - lw) * 0.5, ls), l, HORIZONTAL_ALIGNMENT_LEFT, -1, ls, Pal.DEAL if hot else Color("ffb347"))
		top = ls + 6
	ArtLib.flaps(self, Rect2(0, top, size.x, size.y - top), ArtLib.clock(secs_left()), hot, _t)
