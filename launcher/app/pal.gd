extends RefCounted
## The launcher's colours and fonts. These are the neutral defaults; a game's theme
## (Brand, from the store's feed) can recolour any of them and pick other bundled fonts.

static var BG := Color("0c0d10")
static var PANEL := Color("15171c")
static var PANEL_LIFT := Color("1e2128")
static var EDGE := Color("2a2e36")
static var LINE := Color("3a3f4a")
static var TEXT := Color("e8eaee")
static var TEXT_DIM := Color("a2a8b3")
static var TEXT_FAINT := Color("666c78")
static var INK := Color("15171c")
static var ACCENT := Color("4f8cff")
static var ACCENT_CORE := Color("dce8ff")
static var ACCENT2 := Color("39c5bb")
static var ACCENT2_CORE := Color("d8f7f4")
static var DANGER := Color("e5484d")
static var DANGER_DEEP := Color("8c1d22")
static var WARM := Color("c2703d")
static var TRIM := Color("8b93a3")
static var HIGHLIGHT := Color("f5c542")
static var GOOD := Color("46a758")
static var DEAL := Color("e5484d")
static var DEAL_DEEP := Color("8c1d22")
static var DEAL_TAG := Color("f5c542")
static var PAPER_TINT := Color("eef0f3")  ## the patch notes sheet

const FONTS := {
	"Oswald": "res://fonts/Oswald.ttf",
	"BebasNeue": "res://fonts/BebasNeue-Regular.ttf",
	"Barlow": "res://fonts/BarlowSemiCondensed-Medium.ttf",
	"BarlowBold": "res://fonts/BarlowSemiCondensed-SemiBold.ttf",
	"CourierPrime": "res://fonts/CourierPrime-Bold.ttf",
	"SpecialElite": "res://fonts/SpecialElite-Regular.ttf",
	"AlfaSlabOne": "res://fonts/AlfaSlabOne.ttf",
}
static var F_DISPLAY: Font = preload("res://fonts/Oswald.ttf")
static var F_BIG: Font = preload("res://fonts/BebasNeue-Regular.ttf")
static var F_BODY: Font = preload("res://fonts/BarlowSemiCondensed-Medium.ttf")
static var F_BODY_BOLD: Font = preload("res://fonts/BarlowSemiCondensed-SemiBold.ttf")
static var F_DATA: Font = preload("res://fonts/CourierPrime-Bold.ttf")
static var F_NOTE: Font = preload("res://fonts/BarlowSemiCondensed-Medium.ttf")  ## blurbs and asides
static var F_HEAD: Font = preload("res://fonts/Oswald.ttf")  ## page and card headings
const GLOW := preload("res://tex/glow.png")
const PAPER := preload("res://tex/paper.png")


## Lay a theme over the defaults: {"colors": {"ACCENT": "ff9a3c", ...},
## "fonts": {"F_HEAD": "AlfaSlabOne", ...}} (font names are FONTS keys).
static func apply(colors: Dictionary, fonts: Dictionary) -> void:
	var me: Script = load("res://app/pal.gd")
	for k in colors:
		var key := String(k)
		if key in ["BG", "PANEL", "PANEL_LIFT", "EDGE", "LINE", "TEXT", "TEXT_DIM", "TEXT_FAINT", "INK",
				"ACCENT", "ACCENT_CORE", "ACCENT2", "ACCENT2_CORE", "DANGER", "DANGER_DEEP", "WARM", "TRIM",
				"HIGHLIGHT", "GOOD", "DEAL", "DEAL_DEEP", "DEAL_TAG", "PAPER_TINT"] and Color.html_is_valid(String(colors[k])):
			me.set(key, Color(String(colors[k])))
	for k in fonts:
		var key := String(k)
		var name := String(fonts[k])
		if key in ["F_DISPLAY", "F_BIG", "F_BODY", "F_BODY_BOLD", "F_DATA", "F_NOTE", "F_HEAD"] and FONTS.has(name):
			me.set(key, load(FONTS[name]))
	_oswald.clear()


static var _oswald := {}


## Oswald at a weight (it's a variable font: 400 regular .. 700 bold).
static func oswald(weight := 500, spacing := 0) -> Font:
	var k := weight * 1000 + spacing
	if not _oswald.has(k):
		var v := FontVariation.new()
		v.base_font = F_DISPLAY
		v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		v.spacing_glyph = spacing
		_oswald[k] = v
	return _oswald[k]


static func money(c: int) -> String:
	return "$%d.%02d" % [c / 100, c % 100]


static func size_text(bytes: float) -> String:
	if bytes >= 1e9:
		return "%.2f GB" % (bytes / 1e9)
	if bytes >= 1e6:
		return "%.0f MB" % (bytes / 1e6)
	return "%.0f KB" % maxf(1.0, bytes / 1e3)


static func duration(secs: float) -> String:
	var s := int(maxf(0.0, secs))
	if s >= 3600:
		return "%dh %02dm" % [s / 3600, (s / 60) % 60]
	if s >= 60:
		return "%dm %02ds" % [s / 60, s % 60]
	return "%ds" % s


static func date(unix: int) -> String:
	var d := Time.get_datetime_dict_from_unix_time(unix)
	const M := ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
	return "%s %d, %d" % [M[int(d.month) - 1], int(d.day), int(d.year)]
