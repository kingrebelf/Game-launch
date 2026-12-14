extends Control
## One store deal from the feed: the
## art, the breathing % off starburst, the name in slab capitals, the struck price on its
## yellow tag. `compact` is the home page's row; otherwise the tall DEALS-page card.

const Pal := preload("res://app/pal.gd")
const ArtLib := preload("res://app/art.gd")
const Brand := preload("res://app/brand.gd")

var deal := {}  ## the feed's {key, title, kind, pct, cents, sale}
var art: Node  ## the art pack (app/art.gd)
var compact := true
var _t := 0.0
var _hover := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_t = randf() * 10.0
	mouse_entered.connect(func(): set_meta("hover", true))
	mouse_exited.connect(func(): set_meta("hover", false))


func _process(delta: float) -> void:
	_t += delta
	_hover = move_toward(_hover, 1.0 if bool(get_meta("hover", false)) else 0.0, delta * 6.0)
	queue_redraw()


func _title() -> String:
	var a: Dictionary = art.info(String(deal.key)) if art else {}
	var t := String(a.get("name", ""))
	if t == "":
		t = String(deal.get("title", deal.key)).split(":")[0]
		t = t.replace(" finish pack", "").replace(" finish", "")
	return t.to_upper()


func _draw() -> void:
	if deal.is_empty():
		return
	var r := Rect2(Vector2.ZERO, size)
	var pct := int(deal.pct)
	draw_rect(r, Color(Pal.PANEL, 0.94))
	var pic := Rect2(8, 8, size.y * 1.55, size.y - 16) if compact else Rect2(10, 10, size.x - 20, size.y * 0.5)
	if art:
		art.draw_deal(self, pic, String(deal.key))
	draw_rect(pic, Color(0, 0, 0, 0.7), false, 1.5)
	var g := fmod(_t * 0.35, 3.0)
	if g < 1.0:
		var gx := pic.position.x - 60 + (pic.size.x + 120) * g
		var poly := PackedVector2Array([Vector2(gx, pic.position.y), Vector2(gx + 26, pic.position.y),
			Vector2(gx - 14, pic.end.y), Vector2(gx - 40, pic.end.y)])
		for c in Geometry2D.intersect_polygons(poly, PackedVector2Array([pic.position, Vector2(pic.end.x, pic.position.y), pic.end, Vector2(pic.position.x, pic.end.y)])):
			draw_colored_polygon(c, Color(1, 1, 1, 0.13))
	var sign := Pal.oswald(500, 3)
	var kl := ArtLib.kind_label(String(deal.kind))
	var title := _title()
	var f := Pal.F_HEAD
	if compact:
		var x := pic.end.x + 14
		var kw := sign.get_string_size(kl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12
		draw_rect(Rect2(x, 12, kw, 18), Color(ArtLib.C_TAPE, 0.92))
		draw_string(sign, Vector2(x + 6, 25), kl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Pal.INK)
		var fs := 19
		var room := size.x - x - 12
		while fs > 11 and f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs -= 1
		draw_string(f, Vector2(x, 54), title, HORIZONTAL_ALIGNMENT_LEFT, room, fs, Pal.TEXT)
		ArtLib.price_pair(self, Vector2(x, size.y - 14), Pal.money(int(deal.cents)), Pal.money(int(deal.sale)), 18)
		# the burst sits on the art's corner, like a sticker slapped on the shop window
		var br := 23.0 * (1.0 + 0.04 * sin(_t * 3.0)) * (1.1 if pct >= 40 else 1.0)
		ArtLib.burst(self, Vector2(pic.end.x - 22, pic.position.y + 20), br, pct, _t * 0.25)
	else:
		var kw := sign.get_string_size(kl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 12
		draw_rect(Rect2(pic.position + Vector2(6, 6), Vector2(kw, 20)), Color(ArtLib.C_TAPE, 0.92))
		draw_string(sign, pic.position + Vector2(12, 21), kl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Pal.INK)
		var br := minf(size.x * 0.17, 46.0) * (1.0 + 0.04 * sin(_t * 3.0)) * (1.12 if pct >= 40 else 1.0)
		ArtLib.burst(self, Vector2(pic.end.x - br * 0.62, pic.position.y + br * 0.5), br, pct, _t * 0.25)
		var fs := 22
		while fs > 12 and f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x - 20:
			fs -= 1
		var y := pic.end.y + 34
		draw_string(f, Vector2(10, y), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, fs, Pal.TEXT)
		ArtLib.price_pair(self, Vector2(10, y + 38), Pal.money(int(deal.cents)), Pal.money(int(deal.sale)), 24)
		var by := size.y - 12
		draw_rect(Rect2(0, by - 18, size.x, 26), Color(Pal.DEAL_DEEP, 0.55))
		draw_string(sign, Vector2(10, by), Brand.up("deal_footer"), HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 12, Color("ffb347"))
		if pct >= 40:
			var on := fmod(_t, 1.0) < 0.6
			var hr := Rect2(pic.end.x - 50, pic.end.y - 24, 44, 18)
			draw_rect(hr, Pal.DEAL if on else Pal.DEAL_DEEP)
			draw_string(sign, hr.position + Vector2(8, 14), "HOT", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE if on else Color("ffb347"))
	var edge := Color(ArtLib.C_TAPE, 0.4 + 0.5 * _hover) if _hover > 0.01 else (Color(Pal.DEAL, 0.8) if pct >= 40 else Color(ArtLib.C_CHROME, 0.22))
	draw_rect(r.grow(-1), edge, false, 1.5 + _hover)
