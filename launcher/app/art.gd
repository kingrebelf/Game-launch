extends Node
## The game's art pack (published with each build; the feed names it and its hash): every
## deal's picture and the key art behind the home page. Fetched once per version, cached
## in user://art/, read straight from the zip. art.json lists {"hero": [paths],
## "keys": {sku: {...}}}.
##
## Also the deal drawing helpers: the starburst, the struck price on its tag, the
## split-flap countdown.

signal loaded

const Pal := preload("res://app/pal.gd")
const C_TAPE := Color("e8dcb4")
const C_CHROME := Color("c9ccd0")

var keys := {}  ## sku -> {kind, id, name, accent, img | stickers}
var hero: Array[Texture2D] = []
var _zip: ZIPReader
var _tex := {}
var _sha := ""


func use(info: Dictionary) -> void:
	var sha := String(info.get("sha256", ""))
	if sha == "" or sha == _sha:
		return
	var path := "user://art/%s.zip" % sha
	if FileAccess.file_exists(path) and _open(path, sha):
		return
	DirAccess.make_dir_recursive_absolute("user://art")
	var req := HTTPRequest.new()
	req.use_threads = true
	req.download_file = path + ".part"
	req.timeout = 120.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h, _b) -> void:
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var got := FileAccess.get_sha256(path + ".part")
		if got != sha:
			DirAccess.remove_absolute(path + ".part")
			return
		DirAccess.rename_absolute(path + ".part", path)
		_open(path, sha)
		# older packs go
		var d := DirAccess.open("user://art")
		for f in d.get_files():
			if f != sha + ".zip":
				DirAccess.remove_absolute("user://art/" + f))
	req.request(String(info.url))


## The last pack we had, so a launch with no network still has its pictures.
func use_cached() -> void:
	var d := DirAccess.open("user://art")
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".zip"):
			_open("user://art/" + f, f.get_basename())
			return


func _open(path: String, sha: String) -> bool:
	var z := ZIPReader.new()
	if z.open(path) != OK:
		return false
	var j = JSON.parse_string(z.read_file("art.json").get_string_from_utf8())
	if not j is Dictionary:
		z.close()
		return false
	if _zip:
		_zip.close()
	_zip = z
	_sha = sha
	_tex.clear()
	keys = j.get("keys", {})
	hero.clear()
	for h in j.get("hero", []):
		var t := texture(String(h))
		if t:
			hero.append(t)
	loaded.emit()
	return true


func texture(file: String) -> Texture2D:
	if file == "" or _zip == null:
		return null
	if not _tex.has(file):
		var b := _zip.read_file(file)
		var img := Image.new()
		var ext := file.get_extension().to_lower()
		var err := img.load_webp_from_buffer(b) if ext == "webp" else (img.load_jpg_from_buffer(b) if ext in ["jpg", "jpeg"] else img.load_png_from_buffer(b))
		if err == OK:
			img.generate_mipmaps()
		_tex[file] = ImageTexture.create_from_image(img) if err == OK else null
	return _tex[file]


func info(sku: String) -> Dictionary:
	return keys.get(sku, {})

# ------------------------------------------------------------------ drawing (DealArt's)

static func star(ci: CanvasItem, c: Vector2, r: float, col: Color, spin := 0.0, pts := 16, inner := 0.8) -> void:
	var poly := PackedVector2Array()
	for i in pts * 2:
		var a := spin + PI * i / pts
		poly.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * inner))
	ci.draw_colored_polygon(poly, col)


## The % off badge: yellow rim, red burst, "-35%" and OFF.
static func burst(ci: CanvasItem, c: Vector2, r: float, pct: int, spin := 0.0) -> void:
	star(ci, c + Vector2(3, 4), r, Color(0, 0, 0, 0.45), spin)
	star(ci, c, r, Pal.DEAL_TAG, spin)
	star(ci, c, r * 0.88, Pal.DEAL, spin + 0.1)
	ci.draw_circle(c, r * 0.6, Pal.DEAL_DEEP.lerp(Pal.DEAL, 0.4))
	var f := Pal.F_HEAD
	var t := "-%d%%" % pct
	var fs := int(r * 0.62)
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while w > r * 1.5 and fs > 8:
		fs -= 1
		w = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string(f, c + Vector2(-w * 0.5 + 1, fs * 0.22 + 2), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.5))
	ci.draw_string(f, c + Vector2(-w * 0.5, fs * 0.22), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	var sign := Pal.oswald(500, 3)
	var os := int(r * 0.3)
	var ow := sign.get_string_size("OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, os).x
	ci.draw_string(sign, c + Vector2(-ow * 0.5, fs * 0.22 + os + 1), "OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, os, Pal.DEAL_TAG)


## Old price struck through, then the new one on a yellow tag; returns the width.
static func price_pair(ci: CanvasItem, pos: Vector2, was: String, now: String, fs: int) -> float:
	var x := pos.x
	if was != "" and was != now:
		var ws := int(fs * 0.7)
		var ww := Pal.F_DATA.get_string_size(was, HORIZONTAL_ALIGNMENT_LEFT, -1, ws).x
		ci.draw_string(Pal.F_DATA, Vector2(x, pos.y), was, HORIZONTAL_ALIGNMENT_LEFT, -1, ws, Pal.TEXT_DIM)
		ci.draw_line(Vector2(x - 2, pos.y - ws * 0.3), Vector2(x + ww + 2, pos.y - ws * 0.38), Pal.DEAL, maxf(2.0, ws * 0.12))
		x += ww + 10
	var nw := Pal.F_DATA.get_string_size(now, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var tag := Rect2(x, pos.y - fs * 0.92, nw + 14, fs * 1.18)
	ci.draw_rect(tag, Pal.DEAL_TAG)
	ci.draw_string(Pal.F_DATA, Vector2(x + 7, pos.y), now, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Pal.INK)
	return tag.end.x - pos.x


## What a deal is, on its card: the theme's text "kind_<kind>", else its "kind_default",
## else the kind itself.
static func kind_label(kind: String) -> String:
	var Brand := preload("res://app/brand.gd")
	for key in ["kind_" + kind, "kind_default"]:
		if Brand.text.has(key):
			return Brand.up(key)
	return kind.replace("_", " ").to_upper()


## The deal's picture in r: the finish on the showcase gun, the sticker on black vinyl, or
## a fan of a pack's stickers. Without the art pack: the finish's colour and its name.
func draw_deal(ci: CanvasItem, r: Rect2, sku: String) -> void:
	var a := info(sku)
	var kind := String(a.get("kind", sku.split(":")[0]))
	match kind:
		"skin", "pack" when sku.begins_with("pack:"):
			var acc := Color(String(a.get("accent", "#b89650")))
			ci.draw_rect(r, Color(acc.darkened(0.82), 1.0))
			ci.draw_circle(r.get_center() + Vector2(0, r.size.y * 0.1), r.size.y * 0.55, Color(acc, 0.12))
			var th := texture(String(a.get("img", "")))
			if th:
				var ar := float(th.get_width()) / th.get_height()
				var w := minf(r.size.x * 0.96, r.size.y * 0.96 * ar)
				var h := w / ar
				ci.draw_texture_rect(th, Rect2(r.get_center() - Vector2(w, h) * 0.5, Vector2(w, h)), false)
			else:
				for i in 7:  # brushed stripes in the finish's colour
					var y := r.position.y + r.size.y * (0.2 + i * 0.1)
					ci.draw_line(Vector2(r.position.x + r.size.x * 0.12, y), Vector2(r.end.x - r.size.x * 0.12, y + r.size.y * 0.08), Color(acc, 0.25 + 0.08 * (i % 3)), r.size.y * 0.05)
		"sticker":
			ci.draw_rect(r, Color("1d1e20"))
			var th := texture(String(a.get("img", "")))
			if th:
				var sq := minf(r.size.x, r.size.y) * 0.92
				ci.draw_texture_rect(th, Rect2(r.get_center() - Vector2(sq, sq) * 0.5, Vector2(sq, sq)), false)
		_:
			ci.draw_rect(r, Color("1d1e20"))
			var ids: Array = a.get("stickers", [])
			var n := mini(ids.size(), 5)
			var sq := minf(r.size.x * 0.42, r.size.y * 0.78)
			for i in n:
				var th := texture(String(info("sticker:" + String(ids[i])).get("img", "")))
				if th == null:
					continue
				var k := float(i) - (n - 1) * 0.5
				var c := r.get_center() + Vector2(k * sq * 0.42, absf(k) * sq * 0.08)
				ci.draw_set_transform(c, k * 0.16, Vector2.ONE)
				ci.draw_texture_rect(th, Rect2(-Vector2(sq, sq) * 0.5, Vector2(sq, sq)), false)
			ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Split-flap digits: "02:41:13" in tiles; `hot` turns them red (the last 15 minutes).
static func flaps(ci: CanvasItem, r: Rect2, text: String, hot: bool, t := 0.0) -> void:
	var n := text.length()
	var colons := text.count(":")
	var cw := r.size.y * 0.66
	var gap := r.size.y * 0.08
	var sep := r.size.y * 0.28
	var total := (n - colons) * (cw + gap) + colons * sep
	var x := r.position.x + (r.size.x - total) * 0.5
	var fs := int(r.size.y * 0.78)
	var face := Color("1a1716") if not hot else Color("3a0d0a")
	var ink := Color("f3e6d0") if not hot else Color("ffcf6a").lerp(Color.WHITE, 0.5 + 0.5 * sin(t * 6.0))
	for ch in text:
		if ch == ":":
			for k in 2:
				ci.draw_circle(Vector2(x + sep * 0.5, r.position.y + r.size.y * (0.34 + 0.32 * k)), r.size.y * 0.055, ink)
			x += sep
			continue
		var tile := Rect2(x, r.position.y, cw, r.size.y)
		ci.draw_rect(tile.grow(1.5), Color(0, 0, 0, 0.8))
		ci.draw_rect(tile, face)
		ci.draw_rect(Rect2(tile.position, Vector2(cw, r.size.y * 0.5)), Color(1, 1, 1, 0.05))
		var gw := Pal.F_BIG.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		ci.draw_string(Pal.F_BIG, Vector2(x + (cw - gw) * 0.5, r.position.y + r.size.y * 0.5 + fs * 0.36), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
		ci.draw_line(Vector2(x, r.position.y + r.size.y * 0.5), Vector2(x + cw, r.position.y + r.size.y * 0.5), Color(0, 0, 0, 0.85), 2.0)
		for k in 2:
			ci.draw_rect(Rect2(x + (cw - 4) * k, r.position.y + r.size.y * 0.5 - 4, 4, 8), Color("6b6560"))
		x += cw + gap


static func clock(secs: int) -> String:
	secs = maxi(0, secs)
	return "%02d:%02d:%02d" % [secs / 3600, (secs / 60) % 60, secs % 60]
