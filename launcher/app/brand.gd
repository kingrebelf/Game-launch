extends RefCounted
## Everything that names or dresses a game. The launcher itself is generic: the store's
## feed says which game it serves ("game") and how to dress it ("theme"), and the last
## ones seen are kept in user://brand.json so the next start looks right at once.
##
## Feed shape (every key optional):
##   "game":  {"name", "short", "user_dir", "folder", "log_prefix"}
##   "theme": {"text": {key: string}, "ticker": [..], "colors": {..}, "fonts": {..},
##             "title_dead": [i], "tagline_dead": [i], "flicker": bool, "paper": bool}
## Text may use {game} and {publisher}.

const Pal := preload("res://app/pal.gd")
const SAVED := "user://brand.json"

## This build's own settings (the publisher and the store it talks to).
const PUBLISHER := "Autbot Games"
const STORE_URL := "https://zombiestore.nghtmare.com"
const USER_AGENT := "AutbotLauncher"

const GAME := {
	"name": "",  # empty until the feed names it
	"short": "",
	"user_dir": "",  # the game's Godot user folder, to share the store sign-in with it
	"folder": "",  # default install folder name
	"log_prefix": "",  # the game's log file names, for bug reports
}

const TEXT := {
	"plaque": "{publisher}",
	"title": "{game}",
	"tagline": "",
	"pitch": "",
	"running": "PLAYING…",
	"running_detail": "{game} IS RUNNING",
	"report_tip": "Found a bug, or got an idea? Tell us.",
	"shop": "Shop",
	"deals_title": "DEALS",
	"deals_blurb": "Deals change every few hours. Buy them in the game's shop.",
	"deals_empty": "Deals show up here.",
	"deal_footer": "IN THE GAME'S SHOP · PRESS PLAY",
	"news_title": "NEWS",
	"news_sub": "THE LATEST FROM {publisher}",
	"notes_blurb": "What changed, build by build.",
	"notes_kicker": "RELEASE NOTES",
	"notes_quotes": "PLAYERS REPORT…",
	"boarding": "NOW AVAILABLE: {game} {version}",
}

const TICKER := []

static var game := GAME.duplicate()
static var text := TEXT.duplicate()
static var ticker: Array = TICKER.duplicate()
static var title_dead := PackedInt32Array()
static var tagline_dead := PackedInt32Array()
static var flicker := false
static var paper := false  ## aged-paper reading cards instead of flat ones
static var _raw := {}


## Load what the last feed said and dress the palette. Call before building any UI.
static func load_saved() -> void:
	var f := FileAccess.open(SAVED, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		_use(d)


## The feed came in. Returns true when the look or the names changed (rebuild the UI).
static func from_feed(feed: Dictionary) -> bool:
	var d := {"game": feed.get("game", {}), "theme": feed.get("theme", {})}
	if not d.game is Dictionary or not d.theme is Dictionary:
		return false
	if d.game.is_empty() and d.theme.is_empty():
		return false
	if JSON.stringify(d, "", true) == JSON.stringify(_raw, "", true):
		return false
	_use(d)
	var f := FileAccess.open(SAVED, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d, "\t", true))
	return true


static func _use(d: Dictionary) -> void:
	_raw = d
	game = GAME.duplicate()
	text = TEXT.duplicate()
	ticker = TICKER.duplicate()
	var g = d.get("game", {})
	if g is Dictionary:
		for k in g:
			game[String(k)] = String(g[k])
	var t = d.get("theme", {})
	if not t is Dictionary:
		return
	var tx = t.get("text", {})
	if tx is Dictionary:
		for k in tx:
			text[String(k)] = String(tx[k])
	if t.get("ticker") is Array:
		ticker = t.ticker.map(func(x): return String(x))
	title_dead = PackedInt32Array(t.get("title_dead", []))
	tagline_dead = PackedInt32Array(t.get("tagline_dead", []))
	flicker = bool(t.get("flicker", false))
	paper = bool(t.get("paper", false))
	Pal.apply(t.get("colors", {}) if t.get("colors") is Dictionary else {},
		t.get("fonts", {}) if t.get("fonts") is Dictionary else {})


## The game's name, or a stand-in until the feed has named it.
static func game_name() -> String:
	return String(game.name) if String(game.name) != "" else "the game"


## A piece of text with {game}, {publisher} and any extra fields filled in.
static func t(key: String, extra := {}) -> String:
	var s := String(text.get(key, TEXT.get(key, key)))
	var fields := {"game": game_name(), "publisher": PUBLISHER}
	fields.merge(extra, true)
	return s.format(fields)


## Same, in capitals (sign and button text).
static func up(key: String, extra := {}) -> String:
	return t(key, extra).to_upper()
