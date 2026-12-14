extends Node
## The launcher's line to the store server: the home page's feed (patch notes, news,
## deals, and the game's name and theme), the player's account and Google sign-in, and
## the download links.
##
## The account is the game's: once the feed names the game's user folder (game.user_dir),
## the token lives there (store_account.cfg, the same file the game keeps), so signing in
## here signs the game in too, and the other way round. Until then it lives in the
## launcher's own user folder.
## `--store=http://127.0.0.1:24652` points the launcher at a local server.

signal feed_changed
signal account_changed
signal sign_in_opened(url: String)
signal sign_in_finished(ok: bool, message: String)

const Brand := preload("res://app/brand.gd")
const POLL_SECONDS := 2.0
const SIGN_IN_GIVE_UP_SECONDS := 15 * 60.0
const FEED_EVERY := 30.0  ## the feed again this often while the launcher sits idle (new builds, deals, news)
const FEED_PLAYING := 300.0  ## ...and this often while the game runs (nothing gets installed then anyway)

var url := Brand.STORE_URL
var game_running := false  ## set by the main screen
var account_path := ""
var token := ""
var email := ""
var banned := ""
var owns := false
var admin := false
var me_known := false  ## the server has said who this is (owns/admin are real)
var google := false
var reached := false  ## the server answered (feed or config)
var feed := {}
var feed_error := ""
var clock_offset := 0  ## server time - our time, for the deal countdown
var _login := {}
var _feed_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--store="):
			url = a.substr(8)
	url = url.trim_suffix("/")
	account_path = game_user_dir().path_join("store_account.cfg")
	var own := OS.get_user_data_dir().path_join("store_account.cfg")
	if account_path != own and FileAccess.file_exists(own) and not FileAccess.file_exists(account_path):
		DirAccess.make_dir_recursive_absolute(account_path.get_base_dir())
		DirAccess.copy_absolute(own, account_path)  # signed in before the feed named the game
	_load_account()
	refresh()


func _process(delta: float) -> void:
	_feed_t += delta
	if _feed_t > (FEED_PLAYING if game_running else FEED_EVERY):
		_feed_t = 0.0
		refresh()


## The game's user folder (Godot's default for a project with that config/name), or the
## launcher's own while the feed hasn't named it.
static func game_user_dir() -> String:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--game-user-dir="):
			return a.substr(16)
	var dir := String(Brand.game.get("user_dir", ""))
	if dir == "" or dir.contains("/") or dir.contains("\\") or dir.contains(".."):
		return OS.get_user_data_dir()
	var base := OS.get_data_dir()
	return base.path_join("Godot" if OS.get_name() == "Windows" else "godot").path_join("app_userdata").path_join(dir)


func now() -> int:
	return int(Time.get_unix_time_from_system()) + clock_offset


func signed_in() -> bool:
	return email != ""


func _load_account() -> void:
	var c := ConfigFile.new()
	if c.load(account_path) == OK:
		token = String(c.get_value("store", "token", ""))
		email = String(c.get_value("store", "email", ""))
		banned = String(c.get_value("store", "banned", ""))


func _save(key: String, value: String) -> void:
	DirAccess.make_dir_recursive_absolute(account_path.get_base_dir())
	var c := ConfigFile.new()
	c.load(account_path)
	c.set_value("store", key, value)
	c.save(account_path)


## The feed, the store's settings and (with a token) who this is.
func refresh() -> void:
	_feed_t = 0.0
	_call("GET", "/store/config", {}, func(code: int, d: Dictionary) -> void:
		if code == 200:
			reached = true
			google = bool(d.get("google", false))
		account_changed.emit())
	refresh_feed()
	if token != "":
		refresh_me()


func refresh_feed() -> void:
	_call("GET", "/launcher/feed", {}, func(code: int, d: Dictionary) -> void:
		if code == 200:
			reached = true
			feed = d
			feed_error = ""
			if d.has("now"):
				clock_offset = int(d.now) - int(Time.get_unix_time_from_system())
		else:
			feed_error = "Can't reach the server. Check your connection." if code == 0 else "The news feed is down for a moment."
		feed_changed.emit())


func refresh_me() -> void:
	if token == "":
		return
	_call("GET", "/launcher/me", {}, func(code: int, d: Dictionary) -> void:
		if code == 401:
			sign_out()  # the account was deleted
			return
		if code != 200:
			return
		me_known = true
		flush_reports.call_deferred()  # the store answers: reports held back go now
		owns = bool(d.get("owns", false))
		admin = bool(d.get("admin", false))
		if String(d.get("banned", "")) != banned:
			banned = String(d.get("banned", ""))
			_save("banned", banned)
		if String(d.get("email", "")) != email:
			email = String(d.get("email", ""))
			_save("email", email)
		account_changed.emit())


## Where to buy the game (the store's page; the website can name another in the feed).
func buy_url() -> String:
	return String(feed.get("buy_url", url + "/"))


func account_url() -> String:
	return url + "/account"


static func open_page(page: String) -> void:
	# only web pages: shell_open would run a program or open a file it was handed
	if page.begins_with("https://") or page.begins_with("http://127.0.0.1:") or page.begins_with("http://localhost:"):
		OS.shell_open(page)

# ------------------------------------------------------------------ sign-in

func signing_in() -> bool:
	return not _login.is_empty()


func sign_in() -> void:
	if signing_in():
		return
	if token == "":
		_call("POST", "/store/account", {}, func(code: int, d: Dictionary) -> void:
			if code != 200 or String(d.get("token", "")) == "":
				sign_in_finished.emit(false, String(d.get("error", "Can't reach the sign-in desk. Check your connection and try again.")))
				return
			token = String(d.token)
			_save("account", String(d.get("account", "")))
			_save("token", token)
			_start_sign_in(true))
	else:
		_start_sign_in(false)


func _start_sign_in(fresh: bool) -> void:
	_call("POST", "/auth/google/start", {}, func(code: int, d: Dictionary) -> void:
		if code == 401 and not fresh:
			_forget()
			sign_in()
			return
		if code != 200:
			sign_in_finished.emit(false, String(d.get("error", "Can't reach the sign-in desk. Check your connection and try again.")))
			return
		_login = {"login": String(d.login), "url": String(d.url), "started": Time.get_ticks_msec()}
		open_page(_login.url)
		sign_in_opened.emit(_login.url)
		account_changed.emit()
		_poll_login())


func _poll_login() -> void:
	if _login.is_empty():
		return
	var lid := String(_login.login)
	get_tree().create_timer(POLL_SECONDS).timeout.connect(func() -> void:
		if _login.get("login", "") != lid:
			return
		if (Time.get_ticks_msec() - int(_login.started)) / 1000.0 > SIGN_IN_GIVE_UP_SECONDS:
			cancel_sign_in()
			return
		_call("GET", "/auth/google/" + lid, {}, _login_answer.bind(lid)))


func _login_answer(code: int, d: Dictionary, lid: String) -> void:
	if _login.get("login", "") != lid:
		return
	var status := String(d.get("status", "")) if code == 200 else ""
	if status == "done":
		_login = {}
		email = String(d.get("email", ""))
		_save("email", email)
		refresh_me()
		account_changed.emit()
		sign_in_finished.emit(true, "Signed in as %s." % email)
	elif status == "cancelled":
		_login = {}
		account_changed.emit()
		sign_in_finished.emit(false, "Not signed in.")
	else:
		_poll_login()  # still waiting, or a network hiccup


## The sign-in page the browser is on, to open again.
func sign_in_page() -> String:
	return String(_login.get("url", ""))


func cancel_sign_in() -> void:
	if _login.is_empty():
		return
	_login = {}
	account_changed.emit()
	sign_in_finished.emit(false, "Not signed in.")


func _forget() -> void:
	DirAccess.remove_absolute(account_path)
	token = ""
	email = ""
	banned = ""
	owns = false
	admin = false
	me_known = false


## Signs this PC out (the game too: it's the same account file).
func sign_out() -> void:
	_forget()
	account_changed.emit()

# ------------------------------------------------------------------ downloads

## The manifest of `version` ("" for the live build) and a signed link for each chunk;
## done.call(code, answer). 403 answers carry `why`: sign_in, not_owned, banned.
func download_links(version: String, done: Callable) -> void:
	_call("POST", "/launcher/download", {"version": version} if version != "" else {}, done, 60.0)

# ------------------------------------------------------------------ bug reports

## A bug report or feedback (POST /reports, tools/store/reports.py); done.call(code, {id} or {error}).
func send_report(report: Dictionary, done: Callable) -> void:
	_call("POST", "/reports", report, done, 40.0)

## Unsent reports wait in the game's user folder (report_outbox/, the game's
## StripeStoreBackend keeps the same one), and go out once the store answers: whichever of
## the launcher and the game gets through first sends them (a file being sent is *.sending).
func outbox_dir() -> String:
	return game_user_dir().path_join("report_outbox")


func queue_report(report: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(outbox_dir())
	var r := report.duplicate(true)
	var ctx: Dictionary = r.get("context", {})
	ctx["held back"] = "written %s UTC, sent later" % Time.get_datetime_string_from_system(true, true)
	r["context"] = ctx
	var f := FileAccess.open(outbox_dir().path_join("%d-%04d.json" % [int(Time.get_unix_time_from_system()), randi() % 10000]), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(r))
		f.close()
	var files := _outbox_files()
	while files.size() > 20:
		DirAccess.remove_absolute(outbox_dir().path_join(files.pop_front()))


func _outbox_files() -> Array:
	if not DirAccess.dir_exists_absolute(outbox_dir()):
		return []
	var out := Array(DirAccess.get_files_at(outbox_dir())).filter(func(n: String): return n.ends_with(".json"))
	out.sort()
	return out


var _flushing := false

func flush_reports() -> void:
	if _flushing or token == "":
		return
	var files := _outbox_files()
	if files.is_empty():
		return
	var path := outbox_dir().path_join(files[0])
	var sending := path.get_basename() + ".sending"
	if DirAccess.rename_absolute(path, sending) != OK:
		return
	var r = JSON.parse_string(FileAccess.get_file_as_string(sending))
	if not r is Dictionary:
		DirAccess.remove_absolute(sending)
		flush_reports.call_deferred()
		return
	_flushing = true
	_call("POST", "/reports", r, func(code: int, _d: Dictionary) -> void:
		_flushing = false
		if code == 200 or code == 400 or code == 413:
			DirAccess.remove_absolute(sending)
			flush_reports.call_deferred()
		else:
			DirAccess.rename_absolute(sending, path), 40.0)

# ------------------------------------------------------------------ http

func _call(method: String, path: String, body: Dictionary, done: Callable, timeout := 20.0) -> void:
	var req := HTTPRequest.new()
	req.timeout = timeout
	req.use_threads = true
	add_child(req)
	req.request_completed.connect(func(result: int, status: int, _h: PackedStringArray, raw: PackedByteArray) -> void:
		req.queue_free()
		var d = JSON.parse_string(raw.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS else null
		done.call(status if result == HTTPRequest.RESULT_SUCCESS else 0, d if d is Dictionary else {}))
	var headers := PackedStringArray(["Content-Type: application/json", "User-Agent: " + Brand.USER_AGENT + "/" + preload("res://app/version.gd").VERSION])
	if token != "":
		headers.append("Authorization: Bearer " + token)
	var m := HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET
	if req.request(url + path, headers, m, JSON.stringify(body) if method == "POST" else "") != OK:
		req.queue_free()
		done.call(0, {})
