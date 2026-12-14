extends Control
## The launcher's window: HOME (the sign, the big button, the deals on now, the latest
## news), PATCH NOTES, NEWS and DEALS, settings, and the game's install/update/play flow.
## Everything is built here in code, in the game's look (pal.gd).

const Pal := preload("res://app/pal.gd")
const Version := preload("res://app/version.gd")
const Boot := preload("res://boot.gd")
const StoreScript := preload("res://app/store.gd")
const InstallScript := preload("res://app/install.gd")
const ArtScript := preload("res://app/art.gd")
const Neon := preload("res://app/ui/neon.gd")
const ActionButton := preload("res://app/ui/action_button.gd")
const Rail := preload("res://app/ui/rail.gd")
const Backdrop := preload("res://app/ui/backdrop.gd")
const DealCard := preload("res://app/ui/deal_card.gd")
const FlapClock := preload("res://app/ui/clock.gd")
const Ticker := preload("res://app/ui/ticker.gd")
const Brand := preload("res://app/brand.gd")
const CFG := "user://launcher.cfg"
const BAR_H := 52.0
const TICKER_H := 30.0

var store: Node
var install: Node
var art: Node
var cfg := ConfigFile.new()

var _backdrop: Control
var _pages := {}
var _tabs := {}
var _page := "home"
var _action: Button
var _status: Label
var _detail: Label
var _rail: Control
var _pause_link: Button
var _cancel_link: Button
var _folder_link: Button
var _check_link: Button
var _checking := false
var _chip: Button
var _chip_menu: PopupMenu
var _boarding: VBoxContainer
var _deal_box: VBoxContainer
var _deal_clock: Control
var _deal_count: Label
var _news_card: PanelContainer
var _notes_list: VBoxContainer
var _notes_body: VBoxContainer
var _notes_sel := ""
var _news_grid: GridContainer
var _deals_grid: GridContainer
var _deals_clock: Control
var _ticker: Control
var _overlay: Control
var _toasts: VBoxContainer
var _deal_page := 0
var _deal_t := 0.0
var _game_pid := -1
var _tick := 0.0
var _auto_tried := ""
var _self_update_done := ""
const RETRIES := 3  ## fresh copies of one launcher version boot.gd may try after it gave up on it
var _launcher_fetching := ""  ## a newer launcher on its way down: the game waits for it
var _launcher_ready := ""  ## downloaded: restart into it as soon as nothing is running
var _touring := false
var _boot_t := 0.0
var _title_sign: Control


func _ready() -> void:
	Brand.load_saved()
	cfg.load(CFG)
	_fit_window()
	store = StoreScript.new()
	store.name = "Store"
	add_child(store)
	install = InstallScript.new()
	install.name = "Install"
	add_child(install)
	art = ArtScript.new()
	art.name = "Art"
	add_child(art)
	install.set_install_dir(String(cfg.get_value("launcher", "install_dir", default_dir())))
	_build()
	store.feed_changed.connect(_on_feed)
	store.account_changed.connect(_refresh_dock)
	store.account_changed.connect(_refresh_chip)
	store.sign_in_finished.connect(func(ok: bool, msg: String) -> void:
		toast(msg, ok)
		_refresh_dock())
	install.changed.connect(_refresh_dock)
	install.finished.connect(_on_install_finished)
	install.links_needed.connect(func() -> void:
		store.download_links(install.version, func(code: int, d: Dictionary) -> void:
			if code == 200:
				install.refresh_links(d)
			else:
				install.pause()
				toast(String(d.get("error", "Couldn't renew the download links. Press RESUME to try again.")), false)))
	art.loaded.connect(_on_art)
	art.use_cached()
	_on_art()
	_refresh_chip()
	_refresh_dock()
	_show_page("home", false)
	get_window().focus_entered.connect(func() -> void:
		if store.signed_in() and not store.owns:
			store.refresh_me())  # back from buying it in the browser
	get_tree().auto_accept_quit = false
	_title_sign.power_on(1.4)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tour="):
			_touring = true
			var tour: Node = load("res://app/tour.gd").new()
			tour.main = self
			add_child(tour)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_quit()


## A sensible size on any screen: the 1280x760 layout, scaled for the display's DPI and
## kept inside the work area.
func _fit_window() -> void:
	var w := get_window()
	var scr := DisplayServer.window_get_current_screen()
	var area := DisplayServer.screen_get_usable_rect(scr)
	var k := clampf(DisplayServer.screen_get_dpi(scr) / 96.0, 1.0, 2.0) if OS.get_name() == "Windows" else 1.0
	var want := Vector2(1280, 760) * k
	var fit := minf(1.0, minf(area.size.x * 0.92 / want.x, area.size.y * 0.92 / want.y))
	w.size = Vector2i(want * fit)
	w.position = area.position + (area.size - w.size) / 2
	w.min_size = Vector2i(960, 570)


## The game is free to play (the feed's "free"): never offer to buy it.
func _free() -> bool:
	return bool(store.feed.get("free", false))


## The game's name for the signs, or the publisher's until the feed names the game.
func _title_text() -> String:
	return Brand.up("title") if String(Brand.game.name) != "" else Brand.PUBLISHER.to_upper()


## Two or three letters for the badge in the corner.
func _monogram() -> String:
	if String(Brand.game.short) != "":
		return String(Brand.game.short).to_upper().left(3)
	var out := ""
	for w in _title_text().split(" ", false):
		out += w.left(1)
	return out.left(3)


## The folder the game goes in under a picked parent folder.
func _folder_name() -> String:
	var n := String(Brand.game.folder) if String(Brand.game.folder) != "" else Brand.game_name()
	n = n.validate_filename()
	return n if n != "" else "Game"


## The game's log files start with this (the bug report attaches the latest two).
func _log_prefix() -> String:
	var p := String(Brand.game.log_prefix)
	return p if p != "" else Brand.game_name().to_lower().replace(" ", "_")


static func default_dir() -> String:
	if OS.get_name() == "Windows":
		return OS.get_executable_path().get_base_dir().path_join("Game")
	return OS.get_user_data_dir().path_join("game")


func _save_cfg() -> void:
	cfg.save(CFG)


func _process(delta: float) -> void:
	_tick += delta
	_boot_t += delta
	if _boot_t > 1.5 and _boot_t - delta <= 1.5:
		_mark_booted()  # the main screen is up: a pack that got this far is a keeper
	if _tick > 1.0:
		_tick = 0.0
		store.game_running = _game_running()
		if _launcher_ready != "" and not _game_running() and not _touring:
			_restart()  # the new launcher picks the game's update up from here
			return
		if _game_pid > 0 and not OS.is_process_running(_game_pid):
			_game_pid = -1
			_refresh_dock()
			if get_window().mode == Window.MODE_MINIMIZED:
				get_window().mode = Window.MODE_WINDOWED
		if install.busy():
			_refresh_dock()
	_deal_t += delta
	if _deal_t > 6.0:
		_deal_t = 0.0
		_cycle_deals()

# ------------------------------------------------------------------ building

func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Pal.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_backdrop = Backdrop.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)
	var pages := Control.new()
	pages.name = "Pages"
	pages.set_anchors_preset(Control.PRESET_FULL_RECT)
	pages.offset_top = BAR_H
	pages.offset_bottom = -TICKER_H
	pages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pages)
	for p in ["home", "notes", "news", "deals"]:
		var c := Control.new()
		c.name = p
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pages.add_child(c)
		_pages[p] = c
	_build_home(_pages.home)
	_build_notes(_pages.notes)
	_build_news(_pages.news)
	_build_deals(_pages.deals)
	_build_bar()
	_ticker = Ticker.new()
	_ticker.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_ticker.offset_top = -TICKER_H
	add_child(_ticker)
	_ticker.set_items(PackedStringArray(Brand.ticker))
	_toasts = VBoxContainer.new()
	_toasts.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_toasts.offset_left = 420
	_toasts.offset_right = 820
	_toasts.offset_bottom = -TICKER_H - 14
	_toasts.offset_top = -TICKER_H - 214
	_toasts.alignment = BoxContainer.ALIGNMENT_END
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts.add_theme_constant_override(&"separation", 8)
	add_child(_toasts)


func _label(text: String, font: Font, fs: int, color: Color, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override(&"font", font)
	l.add_theme_font_size_override(&"font_size", fs)
	l.add_theme_color_override(&"font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _box(bg: Color, border := Color(0, 0, 0, 0), bw := 0, pad := 0, radius := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_content_margin_all(pad)
	s.set_corner_radius_all(radius)
	s.anti_aliasing = radius > 0
	return s


func _link(text: String, color := Pal.ACCENT, fs := 14) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override(&"font", Pal.oswald(500, 2))
	b.add_theme_font_size_override(&"font_size", fs)
	b.add_theme_color_override(&"font_color", color)
	b.add_theme_color_override(&"font_hover_color", Pal.ACCENT_CORE)
	b.add_theme_color_override(&"font_pressed_color", Pal.TEXT)
	b.add_theme_color_override(&"font_disabled_color", Pal.TEXT_FAINT)
	for st in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	return b


func _plate_button(text: String, danger := false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override(&"font", Pal.oswald(600, 2))
	b.add_theme_font_size_override(&"font_size", 14)
	var edge := Pal.DANGER if danger else Pal.TRIM
	b.add_theme_color_override(&"font_color", Pal.TEXT)
	b.add_theme_color_override(&"font_hover_color", Pal.INK)
	b.add_theme_color_override(&"font_disabled_color", Pal.TEXT_FAINT)
	b.add_theme_stylebox_override(&"normal", _box(Color(Pal.PANEL, 0.9), Color(edge, 0.7), 1, 9))
	b.add_theme_stylebox_override(&"hover", _box(edge.lerp(Pal.ACCENT, 0.3), edge, 1, 9))
	b.add_theme_stylebox_override(&"pressed", _box(edge.darkened(0.2), edge, 1, 9))
	b.add_theme_stylebox_override(&"disabled", _box(Color(Pal.PANEL, 0.6), Color(Pal.EDGE, 0.8), 1, 9))
	b.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
	return b


func _place(c: Control, parent: Control, pos: Vector2, sz := Vector2.ZERO) -> Control:
	parent.add_child(c)
	c.position = pos
	if sz != Vector2.ZERO:
		c.size = sz
	return c


func _build_bar() -> void:
	var bar := Panel.new()
	bar.name = "Bar"
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = BAR_H
	bar.add_theme_stylebox_override(&"panel", _box(Color(Pal.BG, 0.82)))
	add_child(bar)
	bar.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			if e.double_click:
				return
			DisplayServer.window_start_drag())
	var line := ColorRect.new()
	line.color = Color(Pal.TRIM, 0.3)
	line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	line.offset_top = -1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(line)
	# the badge and the name
	var mark := Control.new()
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.draw.connect(func() -> void:
		var c := Vector2(18, 26)
		var tile := _box(Pal.ACCENT, Color(Pal.ACCENT_CORE, 0.5), 1, 0, 8)
		mark.draw_style_box(tile, Rect2(c.x - 16, c.y - 16, 32, 32))
		var f := Pal.oswald(700, 1)
		var mono := _monogram()
		var w := f.get_string_size(mono, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		mark.draw_string(f, Vector2(c.x - w * 0.5, c.y + 4.5), mono, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Pal.TEXT))
	_place(mark, bar, Vector2(20, 0), Vector2(40, BAR_H))
	_place(_label(_title_text(), Pal.oswald(600, 4), 15, Pal.TEXT), bar, Vector2(70, 15))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override(&"separation", 2)
	_place(tabs, bar, Vector2(222, 0), Vector2(600, BAR_H))
	for t in [["home", "HOME"], ["notes", "PATCH NOTES"], ["news", "NEWS"], ["deals", "DEALS"]]:
		var b := _tab(String(t[1]), String(t[0]))
		tabs.add_child(b)
		_tabs[t[0]] = b
	# right: account, settings, window buttons
	var right := HBoxContainer.new()
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.offset_left = -620
	right.offset_right = -8
	right.offset_bottom = BAR_H
	right.alignment = BoxContainer.ALIGNMENT_END
	right.add_theme_constant_override(&"separation", 4)
	bar.add_child(right)
	var report := _link("REPORT A BUG", Pal.TEXT_DIM, 14)
	report.tooltip_text = Brand.t("report_tip")
	report.pressed.connect(_open_report)
	right.add_child(report)
	var sep0 := VSeparator.new()
	sep0.add_theme_stylebox_override(&"separator", _box(Color(Pal.TRIM, 0.25)))
	sep0.custom_minimum_size = Vector2(14, 0)
	right.add_child(sep0)
	_chip = _link("SIGN IN", Pal.TEXT, 14)
	_chip.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_chip.pressed.connect(_on_chip)
	_chip.draw.connect(func() -> void:
		if store.signed_in():  # a little caret: the account menu
			var c := Vector2(_chip.size.x - 8, _chip.size.y * 0.5 + 1)
			_chip.draw_colored_polygon(PackedVector2Array([c + Vector2(-4, -2), c + Vector2(4, -2), c + Vector2(0, 3)]), Pal.TEXT_DIM))
	right.add_child(_chip)
	_chip_menu = PopupMenu.new()
	_chip_menu.add_theme_font_override(&"font", Pal.oswald(500, 2))
	_chip_menu.add_theme_font_size_override(&"font_size", 14)
	_chip_menu.add_theme_stylebox_override(&"panel", _box(Color(Pal.PANEL, 0.98), Color(Pal.TRIM, 0.5), 1, 6))
	_chip_menu.add_theme_color_override(&"font_color", Pal.TEXT)
	_chip_menu.add_theme_color_override(&"font_hover_color", Pal.INK)
	_chip_menu.add_theme_stylebox_override(&"hover", _box(Pal.ACCENT))
	_chip_menu.add_item("MY ACCOUNT & PURCHASES", 0)
	_chip_menu.add_item("SUPPORT", 1)
	_chip_menu.add_separator()
	_chip_menu.add_item("SIGN OUT OF THIS PC", 2)
	_chip_menu.id_pressed.connect(_on_chip_menu)
	add_child(_chip_menu)
	var sep := VSeparator.new()
	sep.add_theme_stylebox_override(&"separator", _box(Color(Pal.TRIM, 0.25)))
	sep.custom_minimum_size = Vector2(14, 0)
	right.add_child(sep)
	right.add_child(_glyph_button("gear", _open_settings))
	right.add_child(_glyph_button("min", func(): get_window().mode = Window.MODE_MINIMIZED))
	right.add_child(_glyph_button("close", _quit))


func _tab(text: String, page: String) -> Button:
	var b := _link(text, Pal.TEXT_DIM, 15)
	b.add_theme_font_override(&"font", Pal.oswald(500, 3))
	b.custom_minimum_size = Vector2(0, BAR_H)
	for st in [&"normal", &"hover", &"pressed", &"focus"]:
		var e := StyleBoxEmpty.new()
		e.content_margin_left = 14
		e.content_margin_right = 14
		b.add_theme_stylebox_override(st, e)
	b.pressed.connect(func(): _show_page(page))
	b.draw.connect(func() -> void:
		if _page == page:
			b.draw_rect(Rect2(14, BAR_H - 4, b.size.x - 28, 3), Pal.ACCENT)
			b.draw_texture_rect(Pal.GLOW, Rect2(-10, BAR_H - 26, b.size.x + 20, 40), false, Color(Pal.ACCENT, 0.3)))
	return b


func _glyph_button(kind: String, cb: Callable) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(40, BAR_H)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for st in [&"normal", &"hover", &"pressed", &"focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.pressed.connect(cb)
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)
	b.draw.connect(_draw_glyph.bind(b, kind))
	return b


func _draw_glyph(b: Button, kind: String) -> void:
	var hov := b.get_global_rect().has_point(b.get_global_mouse_position())
	if hov:
		b.draw_rect(Rect2(Vector2(2, 8), b.size - Vector2(4, 16)), Pal.DANGER if kind == "close" else Color(1, 1, 1, 0.08))
	var col := Pal.TEXT if hov else Pal.TEXT_DIM
	var c := b.size * 0.5
	if kind == "close":
		b.draw_line(c + Vector2(-6, -6), c + Vector2(6, 6), col, 1.6, true)
		b.draw_line(c + Vector2(6, -6), c + Vector2(-6, 6), col, 1.6, true)
	elif kind == "min":
		b.draw_line(c + Vector2(-6, 4), c + Vector2(6, 4), col, 1.6)
	else:
		b.draw_arc(c, 6.5, 0, TAU, 24, col, 1.8, true)
		b.draw_circle(c, 2.4, col)
		for i in 8:
			var a := TAU * i / 8.0
			b.draw_line(c + Vector2(cos(a), sin(a)) * 7.0, c + Vector2(cos(a), sin(a)) * 10.0, col, 2.4)


func _build_home(page: Control) -> void:
	var plaque := PanelContainer.new()
	plaque.add_theme_stylebox_override(&"panel", _box(Color(Pal.BG, 0.78), Color(Pal.TEXT_DIM, 0.75), 1, 0))
	var inner := PanelContainer.new()
	var ist := _box(Color(0, 0, 0, 0), Color(Pal.TEXT_DIM, 0.4), 1, 6)
	ist.content_margin_left = 12
	ist.content_margin_right = 12
	inner.add_theme_stylebox_override(&"panel", ist)
	inner.add_child(_label(Brand.up("plaque"), Pal.oswald(500, 4), 13, Pal.TEXT))
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 3)
	m.add_child(inner)
	plaque.add_child(m)
	plaque.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(plaque, page, Vector2(64, 46))
	_title_sign = Neon.new().setup(_title_text(), 92 if _title_text().length() <= 14 else 64, Pal.ACCENT, Pal.ACCENT_CORE, Pal.oswald(600))
	_title_sign.dead = Brand.title_dead
	_title_sign.flicker = 1.0 if Brand.flicker else 0.0
	_place(_title_sign, page, Vector2(60, 88))
	if Brand.t("tagline") != "":
		var line_sign := Neon.new().setup(Brand.up("tagline"), 30, Pal.ACCENT2, Pal.ACCENT2_CORE, Pal.oswald(600))
		line_sign.spacing = 12
		line_sign.dead = Brand.tagline_dead
		line_sign.flicker = 1.6 if Brand.flicker else 0.0
		_place(line_sign, page, Vector2(64, 222))
	if Brand.t("pitch") != "":
		_place(_label(Brand.t("pitch"), Pal.F_NOTE, 17, Pal.TEXT_DIM), page, Vector2(64, 282))
	_boarding = VBoxContainer.new()
	_boarding.add_theme_constant_override(&"separation", 6)
	_place(_boarding, page, Vector2(64, 336), Vector2(560, 150))
	# the dock: the big button, and what it's doing
	_action = ActionButton.new()
	_action.pressed.connect(_on_action)
	_place(_action, page, Vector2(64, 520), Vector2(320, 78))
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 2)
	_place(col, page, Vector2(410, 514), Vector2(400, 96))
	_status = _label("", Pal.oswald(600, 2), 19, Pal.TEXT)
	col.add_child(_status)
	_rail = Rail.new()
	_rail.custom_minimum_size = Vector2(400, 30)
	col.add_child(_rail)
	_detail = _label("", Pal.F_DATA, 13, Pal.TEXT_DIM)
	_detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_detail.custom_minimum_size = Vector2(400, 0)
	col.add_child(_detail)
	var links := HBoxContainer.new()
	links.add_theme_constant_override(&"separation", 14)
	_place(links, page, Vector2(64, 610), Vector2(760, 26))
	_pause_link = _link("PAUSE", Pal.ACCENT, 13)
	_pause_link.pressed.connect(func(): install.pause() if install.phase == install.Phase.DOWNLOADING else _on_action())
	links.add_child(_pause_link)
	_cancel_link = _link("CANCEL", Pal.TEXT_DIM, 13)
	_cancel_link.pressed.connect(func(): _confirm("STOP THE DOWNLOAD?", "What's downloaded so far is kept: pick it up again any time.", "STOP", func(): install.cancel()))
	links.add_child(_cancel_link)
	_folder_link = _link("", Pal.TEXT_FAINT, 12)
	_folder_link.add_theme_font_override(&"font", Pal.F_DATA)
	_folder_link.pressed.connect(func(): _pick_folder())
	links.add_child(_folder_link)
	_check_link = _link("CHECK FOR UPDATES", Pal.ACCENT, 12)
	_check_link.pressed.connect(_check_for_updates)
	links.add_child(_check_link)
	# right: the deals on now
	var deals := PanelContainer.new()
	deals.add_theme_stylebox_override(&"panel", _box(Color(Pal.BG, 0.86), Color(Pal.DEAL, 0.45), 1, 14))
	_place(deals, page, Vector2(840, 22), Vector2(400, 470))
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override(&"separation", 8)
	deals.add_child(dv)
	var head := HBoxContainer.new()
	var burst := Control.new()
	burst.custom_minimum_size = Vector2(34, 30)
	burst.mouse_filter = Control.MOUSE_FILTER_IGNORE
	burst.draw.connect(func(): ArtScript.star(burst, Vector2(15, 15), 14, Pal.DEAL_TAG, Time.get_ticks_msec() / 4000.0, 12, 0.72))
	burst.set_process(true)
	head.add_child(burst)
	head.add_child(_label(Brand.up("deals_title"), Pal.F_HEAD, 21, Pal.DEAL_TAG))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	_deal_count = _label("", Pal.oswald(500, 2), 13, Pal.TEXT_DIM)
	head.add_child(_deal_count)
	dv.add_child(head)
	_deal_clock = FlapClock.new()
	_deal_clock.store = store
	_deal_clock.custom_minimum_size = Vector2(0, 58)
	dv.add_child(_deal_clock)
	_deal_box = VBoxContainer.new()
	_deal_box.add_theme_constant_override(&"separation", 8)
	_deal_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(_deal_box)
	var all := _link("SEE EVERY DEAL ›", Pal.ACCENT, 14)
	all.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	all.pressed.connect(func(): _show_page("deals"))
	dv.add_child(all)
	# under it: the latest story
	_news_card = PanelContainer.new()
	_place(_news_card, page, Vector2(840, 504), Vector2(400, 172))
	# a slow spin for the little burst
	var spin := Timer.new()
	spin.wait_time = 0.05
	spin.autostart = true
	spin.timeout.connect(burst.queue_redraw)
	page.add_child(spin)


func _build_notes(page: Control) -> void:
	_place(_label("PATCH NOTES", Pal.oswald(600, 4), 30, Pal.TEXT), page, Vector2(64, 22))
	_place(_label(Brand.t("notes_blurb"), Pal.F_NOTE, 15, Pal.TEXT_DIM, true), page, Vector2(64, 66), Vector2(290, 44))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_place(sc, page, Vector2(64, 126), Vector2(290, 544))
	_notes_list = VBoxContainer.new()
	_notes_list.add_theme_constant_override(&"separation", 8)
	_notes_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_notes_list)
	var board := PanelContainer.new()
	var st := _paper(Pal.PAPER_TINT)
	st.set_content_margin_all(34)
	board.add_theme_stylebox_override(&"panel", st)
	_place(board, page, Vector2(380, 22), Vector2(860, 648))
	var bsc := ScrollContainer.new()
	bsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	board.add_child(bsc)
	_notes_body = VBoxContainer.new()
	_notes_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notes_body.add_theme_constant_override(&"separation", 8)
	bsc.add_child(_notes_body)


func _build_news(page: Control) -> void:
	var mast := VBoxContainer.new()
	mast.alignment = BoxContainer.ALIGNMENT_CENTER
	_place(mast, page, Vector2(64, 14), Vector2(1152, 96))
	var t := _label(Brand.up("news_title"), Pal.F_HEAD, 44, Pal.TEXT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mast.add_child(t)
	var sub := _label(Brand.up("news_sub"), Pal.oswald(500, 3), 12, Pal.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mast.add_child(sub)
	var rule := ColorRect.new()
	rule.color = Color(Pal.TEXT_DIM, 0.6)
	_place(rule, page, Vector2(64, 112), Vector2(1152, 2))
	var rule2 := ColorRect.new()
	rule2.color = Color(Pal.TEXT_DIM, 0.6)
	_place(rule2, page, Vector2(64, 117), Vector2(1152, 1))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_place(sc, page, Vector2(64, 132), Vector2(1160, 540))
	_news_grid = GridContainer.new()
	_news_grid.columns = 2
	_news_grid.add_theme_constant_override(&"h_separation", 18)
	_news_grid.add_theme_constant_override(&"v_separation", 18)
	_news_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_news_grid)


func _build_deals(page: Control) -> void:
	_place(_label(Brand.up("deals_title"), Pal.F_HEAD, 34, Pal.DEAL_TAG), page, Vector2(64, 20))
	_place(_label(Brand.t("deals_blurb"), Pal.F_NOTE, 15, Pal.TEXT_DIM), page, Vector2(64, 70))
	_deals_clock = FlapClock.new()
	_deals_clock.store = store
	_place(_deals_clock, page, Vector2(900, 16), Vector2(320, 74))
	_deals_grid = GridContainer.new()
	_deals_grid.columns = 4
	_deals_grid.add_theme_constant_override(&"h_separation", 16)
	_deals_grid.add_theme_constant_override(&"v_separation", 16)
	_place(_deals_grid, page, Vector2(64, 110), Vector2(1160, 560))

# ------------------------------------------------------------------ pages

func _show_page(p: String, animate := true) -> void:
	_page = p
	for k in _pages:
		var c: Control = _pages[k]
		if k == p:
			c.visible = true
			if animate:
				c.modulate.a = 0.0
				c.position.y = 10
				var tw := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				tw.tween_property(c, ^"modulate:a", 1.0, 0.25)
				tw.tween_property(c, ^"position:y", 0.0, 0.3)
		else:
			c.visible = false
	for k in _tabs:
		(_tabs[k] as Button).add_theme_color_override(&"font_color", Pal.TEXT if k == p else Pal.TEXT_DIM)
		(_tabs[k] as Button).queue_redraw()
	# the key art sits further back behind the reading pages
	var tw2 := create_tween()
	tw2.tween_property(_backdrop, ^"modulate", Color(1, 1, 1) if p == "home" else Color(0.45, 0.45, 0.47), 0.35)


func _on_art() -> void:
	var stills: Array[Texture2D] = []
	stills.append_array(art.hero)
	_backdrop.set_stills(stills)
	_fill_deals()


func _on_feed() -> void:
	var f: Dictionary = store.feed
	if Brand.from_feed(f) and not install.busy() and not _game_running() and _launcher_fetching == "":
		get_tree().reload_current_scene.call_deferred()  # the game's name or look changed: build it afresh
		return
	if f.get("art") is Dictionary:
		art.use(f.art)
	_fill_boarding()
	_fill_deals()
	_fill_news()
	_fill_notes()
	var items := PackedStringArray()
	for n in f.get("news", []):
		items.append(String(n.title).to_upper())
	if f.get("latest") is Dictionary:
		items.insert(0, Brand.up("boarding", {"version": String(f.latest.version)}))
	for line in Brand.ticker:
		items.append(String(line))
	_ticker.set_items(items)
	_self_update()
	_auto_update()
	_refresh_dock()


func _fill_boarding() -> void:
	for c in _boarding.get_children():
		c.queue_free()
	var latest = store.feed.get("latest")
	if not latest is Dictionary:
		if store.feed_error != "":
			_boarding.add_child(_label(store.feed_error, Pal.F_BODY, 15, Pal.TEXT_DIM, true))
		return
	var notes: Dictionary = latest.notes
	var tag := HBoxContainer.new()
	tag.add_theme_constant_override(&"separation", 10)
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override(&"panel", _box(Pal.ACCENT, Color(0, 0, 0, 0), 0, 4))
	(chip.get_theme_stylebox(&"panel") as StyleBoxFlat).content_margin_left = 10
	(chip.get_theme_stylebox(&"panel") as StyleBoxFlat).content_margin_right = 10
	chip.add_child(_label("LATEST  ·  v%s" % String(latest.version), Pal.oswald(600, 3), 12, Pal.INK))
	tag.add_child(chip)
	tag.add_child(_label(Pal.date(int(latest.published)), Pal.F_DATA, 13, Pal.TEXT_DIM))
	_boarding.add_child(tag)
	_boarding.add_child(_label(String(notes.get("title", "")).to_upper() if String(notes.get("title", "")) != "" else "THE LATEST BUILD", Pal.oswald(600, 2), 26, Pal.TEXT))
	if String(notes.get("summary", "")) != "":
		var s := _label(String(notes.summary), Pal.F_BODY, 16, Pal.TEXT_DIM, true)
		s.max_lines_visible = 2
		s.custom_minimum_size = Vector2(540, 0)
		_boarding.add_child(s)
	var more := _link("READ THE PATCH NOTES  ›", Pal.ACCENT, 14)
	more.alignment = HORIZONTAL_ALIGNMENT_LEFT
	more.pressed.connect(func(): _show_page("notes"))
	_boarding.add_child(more)


func _deals() -> Array:
	var d = store.feed.get("deals", {})
	return d.get("items", []) if d is Dictionary else []


func _fill_deals() -> void:
	var items := _deals()
	var ends := int(store.feed.get("deals", {}).get("ends", 0)) if store.feed.get("deals") is Dictionary else 0
	_deal_clock.ends = ends
	_deals_clock.ends = ends
	_deal_count.text = "%d ON NOW" % items.size() if not items.is_empty() else ""
	for c in _deals_grid.get_children():
		c.queue_free()
	for d in items:
		var card := DealCard.new()
		card.deal = d
		card.art = art
		card.compact = false
		card.custom_minimum_size = Vector2(278, 268)
		_deals_grid.add_child(card)
	_deal_page = 0
	_show_deal_page(false)


func _cycle_deals() -> void:
	var n := _deals().size()
	if n <= 3 or _page != "home":
		return
	_deal_page = (_deal_page + 1) % int(ceil(n / 3.0))
	_show_deal_page(true)


func _show_deal_page(animate: bool) -> void:
	for c in _deal_box.get_children():
		c.queue_free()
	var items := _deals()
	if items.is_empty():
		var l := _label(Brand.t("deals_empty") if store.feed_error == "" else store.feed_error, Pal.F_BODY, 15, Pal.TEXT_DIM, true)
		_deal_box.add_child(l)
		return
	for i in 3:
		var k := _deal_page * 3 + i
		if k >= items.size():
			break
		var card := DealCard.new()
		card.deal = items[k]
		card.art = art
		card.custom_minimum_size = Vector2(0, 96)
		_deal_box.add_child(card)
		if animate:
			card.modulate.a = 0.0
			var tw := create_tween()
			tw.tween_interval(0.07 * i)
			tw.tween_property(card, ^"modulate:a", 1.0, 0.35)


func _newsprint() -> StyleBox:
	var st := _paper(Pal.PAPER_TINT)
	st.set_content_margin_all(18)
	return st


## A light reading card; themes with "paper" get aged paper instead (the paper texture
## as a nine-slice: dark worn edges, plain middle).
static func _paper(tint: Color) -> StyleBox:
	if not Brand.paper:
		var flat := _box(tint, Color(0, 0, 0, 0), 0, 0, 10)
		return flat
	var st := StyleBoxTexture.new()
	st.texture = Pal.PAPER
	st.modulate_color = tint
	st.set_texture_margin_all(44)
	return st


func _story(n: Dictionary, lines: int, width: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 4)
	var top := HBoxContainer.new()
	var tag := PanelContainer.new()
	var ts := _box(Pal.DANGER if String(n.tag) in ["EVENT", "SALE"] else Pal.INK, Color(0, 0, 0, 0), 0, 3)
	ts.content_margin_left = 7
	ts.content_margin_right = 7
	tag.add_theme_stylebox_override(&"panel", ts)
	tag.add_child(_label(String(n.tag), Pal.oswald(600, 3), 11, Pal.PAPER_TINT))
	top.add_child(tag)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(10, 0)
	top.add_child(gap)
	top.add_child(_label(Pal.date(int(n.at)), Pal.F_NOTE, 13, Color(Pal.INK, 0.7)))
	v.add_child(top)
	var h := _label(String(n.title), Pal.F_HEAD, 20 if lines < 8 else 24, Pal.INK, true)
	h.custom_minimum_size = Vector2(width, 0)
	v.add_child(h)
	var b := _label(String(n.body), Pal.F_NOTE, 14, Color(Pal.INK, 0.85), true)
	b.custom_minimum_size = Vector2(width, 0)
	b.max_lines_visible = lines
	v.add_child(b)
	return v


func _fill_news() -> void:
	var news: Array = store.feed.get("news", [])
	for c in _news_card.get_children():
		c.queue_free()
	_news_card.add_theme_stylebox_override(&"panel", _newsprint())
	if news.is_empty():
		var v := VBoxContainer.new()
		v.add_child(_label(Brand.up("news_title"), Pal.F_HEAD, 18, Pal.INK))
		v.add_child(_label("No news yet.", Pal.F_NOTE, 14, Color(Pal.INK, 0.8), true))
		_news_card.add_child(v)
	else:
		var v := _story(news[0], 2, 360)
		var more := _link("MORE NEWS  ›", Pal.DANGER, 13)
		more.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		more.add_theme_color_override(&"font_hover_color", Pal.INK)
		more.pressed.connect(func(): _show_page("news"))
		v.add_child(more)
		_news_card.add_child(v)
	for c in _news_grid.get_children():
		c.queue_free()
	if news.is_empty():
		_news_grid.add_child(_label("No news yet." if store.feed_error == "" else store.feed_error, Pal.F_NOTE, 16, Pal.TEXT_DIM))
	for n in news:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override(&"panel", _newsprint())
		p.custom_minimum_size = Vector2(566, 0)
		p.add_child(_story(n, 12, 530))
		_news_grid.add_child(p)


func _fill_notes() -> void:
	for c in _notes_list.get_children():
		c.queue_free()
	var builds: Array = store.feed.get("builds", [])
	if builds.is_empty():
		_notes_list.add_child(_label("No builds yet." if store.feed_error == "" else store.feed_error, Pal.F_BODY, 15, Pal.TEXT_DIM, true))
		_show_notes({})
		return
	if _notes_sel == "" or not builds.any(func(b): return String(b.version) == _notes_sel):
		_notes_sel = String(builds[0].version)
	for b in builds:
		var v := String(b.version)
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.custom_minimum_size = Vector2(280, 64)
		var sel := v == _notes_sel
		btn.add_theme_stylebox_override(&"normal", _box(Color(Pal.PANEL, 0.9) if not sel else Color(Pal.ACCENT, 0.16), Color(Pal.ACCENT, 0.8) if sel else Color(Pal.EDGE, 0.9), 1, 10))
		btn.add_theme_stylebox_override(&"hover", _box(Color(Pal.ACCENT, 0.12), Color(Pal.ACCENT, 0.6), 1, 10))
		btn.add_theme_stylebox_override(&"pressed", _box(Color(Pal.ACCENT, 0.2), Pal.ACCENT, 1, 10))
		btn.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
		var inner := VBoxContainer.new()
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 14
		inner.offset_top = 8
		inner.add_theme_constant_override(&"separation", 0)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(_label("v" + v, Pal.oswald(600, 2), 18, Pal.ACCENT_CORE if sel else Pal.TEXT))
		if store.feed.get("latest") is Dictionary and String(store.feed.latest.version) == v:
			var live := _label("  LIVE", Pal.oswald(600, 3), 11, Pal.GOOD)
			row.add_child(live)
		if install.installed_version() == v:
			row.add_child(_label("  INSTALLED", Pal.oswald(600, 3), 11, Pal.ACCENT2))
		inner.add_child(row)
		var t := _label("%s  ·  %s" % [Pal.date(int(b.published)), String(b.notes.get("title", ""))], Pal.F_BODY, 13, Pal.TEXT_DIM)
		t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		t.custom_minimum_size = Vector2(250, 0)
		inner.add_child(t)
		btn.add_child(inner)
		btn.pressed.connect(func():
			_notes_sel = v
			_fill_notes())
		_notes_list.add_child(btn)
		if sel:
			_show_notes(b)


func _show_notes(b: Dictionary) -> void:
	for c in _notes_body.get_children():
		c.queue_free()
	if b.is_empty():
		return
	var n: Dictionary = b.notes
	var head := HBoxContainer.new()
	head.add_child(_label(Brand.up("notes_kicker"), Pal.oswald(600, 5), 13, Pal.DANGER))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_label("VERSION %s  ·  %s" % [String(b.version), Pal.date(int(b.published))], Pal.F_NOTE, 13, Color(Pal.INK, 0.7)))
	_notes_body.add_child(head)
	var rule := ColorRect.new()
	rule.color = Color(Pal.INK, 0.6)
	rule.custom_minimum_size = Vector2(0, 2)
	_notes_body.add_child(rule)
	_notes_body.add_child(_label(String(n.get("title", Brand.game_name() + " " + String(b.version))), Pal.F_HEAD, 32, Pal.INK, true))
	if String(n.get("summary", "")) != "":
		_notes_body.add_child(_label(String(n.summary), Pal.F_NOTE, 16, Color(Pal.INK, 0.85), true))
	for sec in [["features", "NEW"], ["fixes", "FIXED"]]:
		var items: Array = n.get(sec[0], [])
		if items.is_empty():
			continue
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 8)
		_notes_body.add_child(gap)
		_notes_body.add_child(_label(String(sec[1]), Pal.oswald(650, 4), 16, Pal.DANGER.darkened(0.15)))
		for it in items:
			var row := HBoxContainer.new()
			row.add_theme_constant_override(&"separation", 10)
			var dot := Control.new()
			dot.custom_minimum_size = Vector2(12, 0)
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dot.draw.connect(func(): dot.draw_rect(Rect2(1, 8, 7, 7), Pal.DANGER.darkened(0.1)))
			row.add_child(dot)
			var l := _label(String(it), Pal.F_BODY, 16, Pal.INK, true)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			_notes_body.add_child(row)
	if String(n.get("teaser", "")) != "":
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 14)
		_notes_body.add_child(gap)
		var stamp := PanelContainer.new()
		stamp.add_theme_stylebox_override(&"panel", _box(Color(Pal.DANGER, 0.08), Color(Pal.DANGER, 0.8), 2, 12))
		var sv := VBoxContainer.new()
		sv.add_child(_label(Brand.up("notes_quotes"), Pal.oswald(650, 5), 13, Pal.DANGER))
		sv.add_child(_label(String(n.teaser), Pal.F_NOTE, 16, Pal.INK, true))
		stamp.add_child(sv)
		stamp.rotation = -0.012
		_notes_body.add_child(stamp)
	var size_l := _label("Download: %s  ·  On disk: %s" % [Pal.size_text(float(b.download)), Pal.size_text(float(b.size))], Pal.F_DATA, 12, Color(Pal.INK, 0.55))
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 10)
	_notes_body.add_child(gap2)
	_notes_body.add_child(size_l)

# ------------------------------------------------------------------ the big button

func _latest_version() -> String:
	var l = store.feed.get("latest")
	return String(l.version) if l is Dictionary else ""


func _update_ready() -> bool:
	var v := _latest_version()
	return v != "" and install.is_installed() and v != install.installed_version()


func _game_running() -> bool:
	return _game_pid > 0 and OS.is_process_running(_game_pid)


## What the big button says and does now: [label, sub, hot, enabled, action].
func _state() -> Array:
	var P = install.Phase
	match install.phase:
		P.PREPARING:
			return ["GETTING READY…", "", false, false, ""]
		P.DOWNLOADING:
			return ["PAUSE", "", false, true, "pause"]
		P.PAUSED:
			return ["RESUME", "", true, true, "resume"]
		P.VERIFYING:
			return ["CHECKING FILES…", "", false, false, ""]
		P.APPLYING:
			return ["FINISHING UP…", "", false, false, ""]
		P.FAILED:
			return ["RESUME", "TRY AGAIN", true, true, "download"]
	if _game_running():
		return [Brand.up("running"), Brand.up("running_detail"), false, false, ""]
	if _launcher_fetching != "" or _launcher_ready != "":
		return ["UPDATING…", "THE LAUNCHER COMES FIRST", false, false, ""]
	if store.banned != "":
		return ["BARRED", "", false, false, ""]
	if install.is_installed():
		if _update_ready() and (store.owns or not store.me_known):
			return ["UPDATE", "v%s  ·  %s" % [_latest_version(), Pal.size_text(_update_size())], true, true, "download"]
		return ["PLAY", "", true, true, "play"]
	if store.signing_in():
		return ["WAITING ON GOOGLE…", "FINISH SIGNING IN IN YOUR BROWSER", false, true, "reopen"]
	if not store.signed_in():
		return ["SIGN IN TO INSTALL", "WITH YOUR GOOGLE ACCOUNT", true, store.reached, "sign_in"]
	if not store.me_known:
		return ["CHECKING ACCOUNT…", "", false, false, ""]
	if not store.owns and _free():
		return ["CHECKING ACCOUNT…", "", false, false, ""]
	if not store.owns:
		return ["GET " + Brand.game_name().to_upper(), String(store.feed.get("price_text", "GET IT ON THE STORE")), true, true, "buy"]
	if _latest_version() == "":
		return ["INSTALL", "NO BUILD PUBLISHED YET", false, false, ""]
	return ["RESUME INSTALL" if install.has_partial(_latest_version()) else "INSTALL",
		Pal.size_text(float(store.feed.latest.download)), true, true, "download"]


func _update_size() -> float:
	# a fair guess before the download starts: the whole build's packed size, less what
	# the update can copy (the launcher learns the real number when it starts)
	var l = store.feed.get("latest")
	return float(l.download) if l is Dictionary else 0.0


func _on_action() -> void:
	match String(_state()[4]):
		"pause": install.pause()
		"resume": install.resume()
		"download": _download()
		"play": _play()
		"sign_in": store.sign_in()
		"reopen": store.open_page(store.sign_in_page())
		"buy": store.open_page(store.buy_url())


func _refresh_dock() -> void:
	if _action == null:
		return
	var s := _state()
	_action.set_state(String(s[0]), String(s[1]), bool(s[2]), bool(s[3]))
	var P = install.Phase
	var ph: int = install.phase
	var show_rail := ph in [P.DOWNLOADING, P.PAUSED, P.VERIFYING, P.APPLYING, P.PREPARING, P.FAILED]
	_rail.visible = show_rail
	_rail.moving = ph == P.DOWNLOADING
	_pause_link.visible = false
	_pause_link.text = "PAUSE" if ph == P.DOWNLOADING else "RESUME"
	_cancel_link.visible = ph in [P.DOWNLOADING, P.PAUSED, P.FAILED]
	_folder_link.visible = not install.busy()
	_check_link.visible = not install.busy() and not _game_running() and _launcher_fetching == "" and _launcher_ready == ""
	_check_link.text = "CHECKING…" if _checking else "CHECK FOR UPDATES"
	_check_link.disabled = _checking
	_folder_link.text = ("INSTALLED IN  " if install.is_installed() else "INSTALL TO  ") + install.install_dir + ("" if install.is_installed() else "   (CHANGE)")
	_folder_link.disabled = install.is_installed()
	_folder_link.tooltip_text = "" if install.is_installed() else "Change where the game goes"
	match ph:
		P.DOWNLOADING, P.PAUSED, P.FAILED:
			var k: float = 0.0 if install.total_bytes <= 0 else float(install.done_bytes) / install.total_bytes
			_rail.value = k
			_rail.tint = Pal.DANGER if ph == P.FAILED else Pal.ACCENT
			var verb := "UPDATING TO" if install.is_installed() else "INSTALLING"
			if ph == P.FAILED:
				_status.text = "STOPPED  ·  %d%%" % int(k * 100)
				_detail.text = install.error
			elif ph == P.PAUSED:
				_status.text = "PAUSED  ·  %d%%" % int(k * 100)
				_detail.text = "%s of %s fetched. Press RESUME to carry on." % [Pal.size_text(install.fetched_live()), Pal.size_text(install.fetch_bytes)]
			else:
				_status.text = "%s v%s  ·  %d%%" % [verb, install.version, int(k * 100)]
				var left: float = maxf(0.0, install.fetch_bytes - install.fetched_live())
				var eta := "" if install.speed < 1000.0 else "  ·  %s left" % Pal.duration(left / install.speed)
				_detail.text = "%s/s  ·  %s of %s%s" % [Pal.size_text(install.speed), Pal.size_text(install.fetched_live()), Pal.size_text(install.fetch_bytes), eta]
		P.VERIFYING:
			var k: float = 0.0 if install.verify_total <= 0 else float(install.verify_done) / install.verify_total
			_rail.value = k
			_rail.tint = Pal.ACCENT2
			_status.text = "CHECKING EVERY FILE  ·  %d%%" % int(k * 100)
			_detail.text = "Making sure every byte is the one we shipped."
		P.APPLYING:
			_rail.value = 1.0
			_status.text = "SWAPPING IN THE NEW BUILD"
			_detail.text = ""
		P.PREPARING:
			_rail.value = 0.0
			_status.text = "GETTING READY"
			_detail.text = "Working out what to download."
		_:
			_status.text = _idle_status()
			_detail.text = _idle_detail()


func _idle_status() -> String:
	if _game_running():
		return "HAVE FUN"
	if _launcher_ready != "":
		return "RESTARTING INTO LAUNCHER v%s" % _launcher_ready
	if _launcher_fetching != "":
		return "UPDATING THE LAUNCHER TO v%s" % _launcher_fetching
	if store.banned != "":
		return "THIS ACCOUNT IS BARRED"
	if install.is_installed():
		return "UPDATE READY: v%s" % _latest_version() if _update_ready() else "READY TO PLAY  ·  v%s" % install.installed_version()
	if not store.reached:
		return "CONNECTING…"
	if not store.signed_in():
		return "SIGN IN TO DOWNLOAD"
	if store.me_known and not store.owns and not _free():
		return "NOT ON THIS ACCOUNT YET"
	if _latest_version() == "":
		return "THE FIRST BUILD IS ON ITS WAY"
	return "READY TO INSTALL"


func _idle_detail() -> String:
	if _launcher_fetching != "" or _launcher_ready != "":
		return "It restarts itself, then brings the game up to date."
	if store.banned != "":
		return store.banned
	if install.is_installed():
		return "Signed in as %s" % store.email if store.signed_in() else "Not signed in: the game asks you to sign in when it starts."
	if not store.reached:
		return store.feed_error
	if not store.signed_in():
		return "%s is free to play. Sign in with Google to install it." % Brand.game_name() if _free() \
			else "Your copy follows your Google account to any PC."
	if store.me_known and not store.owns:
		if _free():
			return "%s is free: your account is still being set up. Give it a moment." % Brand.game_name()
		return "%s doesn't have %s yet. Just got it? Give it a moment, then come back here." % [store.email, Brand.game_name()]
	if _latest_version() == "":
		return "The build is being loaded on now. This page checks every 30 seconds."
	var need := float(store.feed.get("latest", {}).get("size", 0)) if store.feed.get("latest") is Dictionary else 0.0
	var free := InstallScript.space_left(install.install_dir)
	return "Needs %s  ·  %s free on that drive" % [Pal.size_text(need), Pal.size_text(free) if free >= 0 else "?"]


func _download() -> void:
	if _game_running():
		toast("Close %s first: it can't be updated while it runs." % Brand.game_name(), false)
		return
	if install.installed.is_empty() and not cfg.has_section_key("launcher", "install_dir"):
		_install_modal()
		return
	install.phase = install.Phase.PREPARING
	install.changed.emit()
	store.download_links("", func(code: int, d: Dictionary) -> void:
		install.phase = install.Phase.IDLE
		if code == 200:
			install.begin(d)
			return
		install.changed.emit()
		match String(d.get("why", "")):
			"not_owned":
				store.owns = false
				toast("Your account is still being set up. Try again in a moment." if _free()
					else "This account doesn't have %s yet." % Brand.game_name(), false)
			"sign_in":
				toast("Sign in with Google first.", false)
			_:
				toast(String(d.get("error", "Can't reach the download server. Check your connection.")), false)
		_refresh_dock())


func _on_install_finished(ok: bool, msg: String) -> void:
	if msg.begins_with("repair:"):
		toast("%s file%s needed fixing: fetching %s again." % [msg.substr(7), "" if msg.substr(7) == "1" else "s", "it" if msg.substr(7) == "1" else "them"], true)
		install.version = install.installed_version()
		_download()
		return
	toast(msg, ok)
	if ok:
		_fill_notes()
	_refresh_dock()


## The CHECK FOR UPDATES link: asks the store now instead of waiting for the next 30 s check.
func _check_for_updates() -> void:
	if _checking:
		return
	_checking = true
	_refresh_dock()
	store.feed_changed.connect(func() -> void:
		_checking = false
		_refresh_dock()
		if store.feed_error != "":
			toast(store.feed_error, false)
		elif _launcher_fetching != "" or _launcher_ready != "" or install.busy():
			pass  # the update says so itself
		elif _update_ready():
			toast("%s v%s is out." % [Brand.game_name(), _latest_version()], true)
		elif install.is_installed():
			toast("You're up to date: v%s, launcher v%s." % [install.installed_version(), Version.VERSION], true), CONNECT_ONE_SHOT)
	store.refresh()


func _auto_update() -> void:
	if not bool(cfg.get_value("launcher", "auto_update", true)) or install.busy() or _game_running() \
			or _launcher_fetching != "" or _launcher_ready != "":
		return  # a newer launcher goes first: it restarts, then updates the game
	if _update_ready() and store.owns and _auto_tried != _latest_version():
		_auto_tried = _latest_version()
		_download()


func _play() -> void:
	if not install.is_installed():
		return
	var args := PackedStringArray(["--from-launcher"])
	if store.url != Brand.STORE_URL:
		args.append("--store=" + store.url)
	_game_pid = OS.create_process(install.exe_path(), args)
	if _game_pid <= 0:
		toast("Couldn't start the game. Try Settings > Check game files.", false)
		return
	toast("All aboard.", true)
	_refresh_dock()
	match String(cfg.get_value("launcher", "after_play", "minimize")):
		"close":
			_mark_booted()
			get_tree().create_timer(1.5).timeout.connect(func(): get_tree().quit())
		"minimize":
			get_tree().create_timer(1.0).timeout.connect(func(): get_window().mode = Window.MODE_MINIMIZED)


func _pick_folder(then := Callable()) -> void:
	if install.is_installed() or install.busy():
		return
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		toast("Pick the folder in Settings on Windows; this system has no folder picker.", false)
		return
	var start: String = install.install_dir
	while start != "" and not DirAccess.dir_exists_absolute(start) and start.get_base_dir() != start:
		start = start.get_base_dir()
	DisplayServer.file_dialog_show("Where should %s go?" % Brand.game_name(), start, "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_DIR,
		PackedStringArray(), func(ok: bool, paths: PackedStringArray, _f: int) -> void:
			if not ok or paths.is_empty():
				return
			var dir := paths[0]
			var folder := _folder_name()
			if dir.get_file().to_lower() != folder.to_lower():
				dir = dir.path_join(folder)
			cfg.set_value("launcher", "install_dir", dir)
			_save_cfg()
			install.set_install_dir(dir)
			_refresh_dock()
			if then.is_valid():
				then.call())


## Before the first install: where it goes and how much room it takes.
func _install_modal() -> void:
	var v := _modal("INSTALL " + Brand.game_name().to_upper(), 600)
	var latest: Dictionary = store.feed.get("latest", {})
	var need := float(latest.get("size", 0))
	var free := InstallScript.space_left(install.install_dir)
	v.add_child(_label("Version %s  ·  %s download  ·  %s on disk" % [String(latest.get("version", "?")),
		Pal.size_text(float(latest.get("download", 0))), Pal.size_text(need)], Pal.F_BODY, 16, Pal.TEXT_DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	var path := _label(install.install_dir, Pal.F_DATA, 14, Pal.TEXT, true)
	path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path.custom_minimum_size = Vector2(420, 0)
	row.add_child(path)
	var ch := _plate_button("CHANGE")
	ch.pressed.connect(func():
		_close_modal()
		_pick_folder(_install_modal))
	row.add_child(ch)
	v.add_child(row)
	var room := _label("%s free on that drive" % Pal.size_text(free) if free >= 0 else "", Pal.F_BODY, 14,
		Pal.GOOD if free < 0 or free > need * 1.1 else Pal.DANGER)
	v.add_child(room)
	var go := HBoxContainer.new()
	go.alignment = BoxContainer.ALIGNMENT_END
	go.add_theme_constant_override(&"separation", 10)
	var no := _plate_button("NOT NOW")
	no.pressed.connect(_close_modal)
	go.add_child(no)
	var yes := _plate_button("INSTALL")
	yes.pressed.connect(func():
		_close_modal()
		cfg.set_value("launcher", "install_dir", install.install_dir)
		_save_cfg()
		_download())
	go.add_child(yes)
	v.add_child(go)


# ------------------------------------------------------------------ account chip

func _refresh_chip() -> void:
	if store.signed_in():
		_chip.text = store.email + "    "
		_chip.add_theme_color_override(&"font_color", Pal.TEXT)
	elif store.signing_in():
		_chip.text = "SIGNING IN…"
		_chip.add_theme_color_override(&"font_color", Pal.ACCENT)
	else:
		_chip.text = "SIGN IN"
		_chip.add_theme_color_override(&"font_color", Pal.ACCENT)


func _on_chip_menu(id: int) -> void:
	if id == 0:
		store.open_page(store.account_url())
	elif id == 1:
		store.open_page(store.url + "/support")
	elif id == 2:
		_confirm("SIGN OUT?", "This PC forgets your account, in the launcher and in the game. What you own stays with your Google account.",
			"SIGN OUT", func(): store.sign_out())


func _on_chip() -> void:
	if store.signed_in():
		_chip_menu.position = Vector2i(_chip.get_screen_position() + Vector2(0, _chip.size.y))
		_chip_menu.popup()
	elif store.signing_in():
		store.open_page(store.sign_in_page())
	else:
		store.sign_in()

# ------------------------------------------------------------------ self-update

func _self_update() -> void:
	var l = store.feed.get("launcher")
	if not l is Dictionary or not Boot.newer(String(l.version), Version.VERSION) or _self_update_done == String(l.version):
		return
	var bc := ConfigFile.new()
	if bc.load(Boot.CFG) == OK and String(bc.get_value("boot", "version", "")) == String(l.version) \
			and String(bc.get_value("boot", "failed", "")) != String(bc.get_value("boot", "pck", "")):
		return  # already running it (a pack published with an older app/version.gd): don't loop
	var v := String(l.version)
	_self_update_done = v
	if int(bc.get_value("boot", "retries_" + v, 0)) >= RETRIES:
		return  # this one really won't start here: stay on this launcher, quietly, until a newer one
	if not install.busy():  # a game download already under way finishes first; the restart waits for it
		_launcher_fetching = v
		_refresh_dock()
	DirAccess.make_dir_recursive_absolute("user://update")
	var path := "user://update/launcher-%s.pck" % v
	var req := HTTPRequest.new()
	req.use_threads = true
	req.download_file = path + ".part"
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h, _b) -> void:
		req.queue_free()
		_launcher_fetching = ""
		if result != HTTPRequest.RESULT_SUCCESS or code != 200 or FileAccess.get_sha256(path + ".part") != String(l.sha256):
			DirAccess.remove_absolute(path + ".part")
			_refresh_dock()
			_auto_update()  # no new launcher this time: carry on with the game
			return
		DirAccess.remove_absolute(path)
		DirAccess.rename_absolute(path + ".part", path)
		var c := ConfigFile.new()
		c.load(Boot.CFG)
		var full := ProjectSettings.globalize_path(path)
		if String(c.get_value("boot", "failed", "")) == full:
			# boot.gd gave up on this pack once (most often the launcher was closed before it
			# said it started fine). A fresh verified copy earns another go, a few times at most;
			# without this the pack was skipped forever and this banner came back every start.
			c.set_value("boot", "failed", "")
			c.set_value("boot", "retries_" + v, int(c.get_value("boot", "retries_" + v, 0)) + 1)
		c.set_value("boot", "pck", full)
		c.set_value("boot", "version", v)
		c.set_value("boot", "trying", "")
		c.save(Boot.CFG)
		if _touring or install.busy():
			toast("A new launcher (%s) is ready: it starts next time." % v, true, "RESTART NOW", _restart)
		else:
			_launcher_ready = v  # _process restarts into it once the game isn't running
			_refresh_dock())
	req.request(String(l.url))


## The launcher started fine: tell boot.gd this pack is a keeper.
func _mark_booted() -> void:
	var c := ConfigFile.new()
	if c.load(Boot.CFG) == OK and String(c.get_value("boot", "trying", "")) != "":
		c.set_value("boot", "trying", "")
		c.save(Boot.CFG)


func _restart() -> void:
	_mark_booted()  # this launcher ran fine: the restart must not count against it
	if install.busy():
		install.pause()
	OS.create_process(OS.get_executable_path(), OS.get_cmdline_args())
	get_tree().quit()


func _quit() -> void:
	_mark_booted()  # closed on purpose, so it started fine
	if install.phase == install.Phase.DOWNLOADING:
		_confirm("QUIT THE LAUNCHER?", "The download stops here and picks up where it left off next time.", "QUIT", func():
			install.pause()
			get_tree().quit())
		return
	get_tree().quit()

# ------------------------------------------------------------------ overlays

func toast(msg: String, ok := true, action := "", cb := Callable()) -> void:
	if msg == "":
		return
	for old in _toasts.get_children():  # one at a time: the newest says what matters
		old.queue_free()
	var p := PanelContainer.new()
	p.add_theme_stylebox_override(&"panel", _box(Color(Pal.PANEL, 0.96), Pal.GOOD if ok else Pal.DANGER, 1, 12))
	var h := HBoxContainer.new()
	h.add_theme_constant_override(&"separation", 12)
	var bar := ColorRect.new()
	bar.color = Pal.GOOD if ok else Pal.DANGER
	bar.custom_minimum_size = Vector2(3, 0)
	h.add_child(bar)
	var l := _label(msg, Pal.F_BODY, 15, Pal.TEXT, true)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	if action != "":
		var b := _link(action, Pal.ACCENT, 13)
		b.pressed.connect(cb)
		h.add_child(b)
	p.add_child(h)
	p.modulate.a = 0.0
	_toasts.add_child(p)
	var tw := create_tween()
	tw.tween_property(p, ^"modulate:a", 1.0, 0.2)
	tw.tween_interval(6.0 if action == "" else 20.0)
	tw.tween_property(p, ^"modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)


func _modal(title: String, width := 560.0) -> VBoxContainer:
	_close_modal()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0, 0, 0, 0.62)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_close_modal())
	add_child(_overlay)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", _box(Color(Pal.PANEL, 0.99), Color(Pal.TRIM, 0.6), 1, 26))
	panel.custom_minimum_size = Vector2(width, 0)
	panel.gui_input.connect(func(e): accept_event())
	_overlay.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 12)
	panel.add_child(v)
	var t := _label(title, Pal.oswald(600, 4), 24, Pal.TEXT)
	v.add_child(t)
	var rule := ColorRect.new()
	rule.color = Color(Pal.TRIM, 0.4)
	rule.custom_minimum_size = Vector2(0, 1)
	v.add_child(rule)
	panel.resized.connect(func(): panel.position = (size - panel.size) * 0.5)
	panel.modulate.a = 0.0
	create_tween().tween_property(panel, ^"modulate:a", 1.0, 0.18)
	return v


func _close_modal() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null


func _confirm(title: String, body: String, ok_text: String, cb: Callable) -> void:
	var v := _modal(title, 520)
	var l := _label(body, Pal.F_BODY, 16, Pal.TEXT_DIM, true)
	l.custom_minimum_size = Vector2(468, 0)
	v.add_child(l)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override(&"separation", 10)
	var no := _plate_button("NEVER MIND")
	no.pressed.connect(_close_modal)
	row.add_child(no)
	var yes := _plate_button(ok_text, true)
	yes.pressed.connect(func():
		_close_modal()
		cb.call())
	row.add_child(yes)
	v.add_child(row)


# ------------------------------------------------------------------ bug reports

## REPORT A BUG: what went wrong (or an idea), sent with the game's and the launcher's
## versions and the ends of their logs (POST /reports; docs/bug_reports.md).
func _open_report() -> void:
	var v := _modal("REPORT A BUG", 640)
	var lead := _label("Tell us what happened, or what you'd like to see. Every report is read.",
		Pal.F_BODY, 16, Pal.TEXT_DIM, true)
	lead.custom_minimum_size = Vector2(588, 0)
	v.add_child(lead)
	var kinds := HBoxContainer.new()
	kinds.add_theme_constant_override(&"separation", 8)
	var group := ButtonGroup.new()
	for k in [["bug", "A BUG"], ["idea", "FEEDBACK"]]:
		var b := _plate_button(String(k[1]))
		b.toggle_mode = true
		b.button_group = group
		b.set_meta(&"kind", k[0])
		b.button_pressed = k[0] == "bug"
		b.add_theme_stylebox_override(&"pressed", _box(Pal.ACCENT.darkened(0.15), Pal.ACCENT, 1, 9))
		b.add_theme_color_override(&"font_pressed_color", Pal.INK)
		kinds.add_child(b)
	v.add_child(kinds)
	var text := TextEdit.new()
	text.custom_minimum_size = Vector2(588, 200)
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text.placeholder_text = "What happened, and what were you doing just before? Downloading, starting the game, in a station?"
	text.add_theme_font_override(&"font", Pal.F_BODY)
	text.add_theme_font_size_override(&"font_size", 16)
	text.add_theme_color_override(&"font_color", Pal.TEXT)
	text.add_theme_color_override(&"font_placeholder_color", Pal.TEXT_FAINT)
	text.add_theme_color_override(&"caret_color", Pal.ACCENT)
	text.add_theme_stylebox_override(&"normal", _box(Pal.PANEL_LIFT, Color(Pal.TRIM, 0.5), 1, 10))
	text.add_theme_stylebox_override(&"focus", _box(Pal.PANEL_LIFT, Pal.ACCENT, 1, 10))
	text.text_changed.connect(func():
		if text.text.length() > 4000:
			text.text = text.text.substr(0, 4000))
	v.add_child(text)
	var logs := CheckBox.new()
	logs.text = "Send the game's and the launcher's logs (they say what they were doing, no chat)"
	logs.button_pressed = true
	logs.add_theme_font_override(&"font", Pal.F_BODY)
	logs.add_theme_font_size_override(&"font_size", 15)
	logs.add_theme_color_override(&"font_color", Pal.TEXT)
	v.add_child(logs)
	var status := _label("" if store.token != "" else "Sign in first (top right), so we know who to thank.", Pal.F_BODY, 15, Pal.TEXT_DIM, true)
	status.custom_minimum_size = Vector2(588, 0)
	v.add_child(status)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override(&"separation", 10)
	var no := _plate_button("NEVER MIND")
	no.pressed.connect(_close_modal)
	row.add_child(no)
	var send := _plate_button("SEND REPORT", true)
	row.add_child(send)
	v.add_child(row)
	send.pressed.connect(func():
		var msg := text.text.strip_edges()
		if msg.length() < 4:
			status.text = "Tell us a little more first."
			status.add_theme_color_override(&"font_color", Pal.DANGER.lightened(0.3))
			return
		if store.token == "":
			status.text = "Sign in first (top right), so we know who to thank."
			status.add_theme_color_override(&"font_color", Pal.DANGER.lightened(0.3))
			return
		var kind := "bug"
		for b in kinds.get_children():
			if (b as Button).button_pressed:
				kind = String(b.get_meta(&"kind"))
		var r := {"kind": kind, "message": msg, "source": "launcher", "launcher": Version.VERSION,
			"version": install.installed_version() if install.is_installed() else "not installed",
			"os": "%s %s" % [OS.get_name(), OS.get_version()],
			"context": {"install folder": install.install_dir, "busy": str(install.busy()), "game running": str(_game_running()),
				"gpu": RenderingServer.get_video_adapter_name()}}
		if logs.button_pressed:
			r["log"] = _report_logs()
		send.disabled = true
		status.text = "Sending..."
		status.add_theme_color_override(&"font_color", Pal.TEXT_DIM)
		store.send_report(r, func(code: int, d: Dictionary) -> void:
			if not is_instance_valid(send):
				return
			send.disabled = false
			if code == 200:
				_close_modal()
				toast("Thank you! Report %s is in." % String(d.get("id", "")), true)
				store.flush_reports()
			elif code in [400, 403, 429]:  # the server's own words: too short, barred, too many today
				status.text = String(d.get("error", "That report didn't go."))
				status.add_theme_color_override(&"font_color", Pal.DANGER.lightened(0.3))
			else:  # no line to the server (or it can't take reports yet): kept, sent later
				store.queue_report(r)
				_close_modal()
				toast("Thank you! The line is busy, so your report is saved and goes out on its own as soon as it gets through.", true)))
	text.grab_focus.call_deferred()


## The ends of the game's last two logs and the launcher's own (the server keeps 192 KB).
func _report_logs() -> String:
	var game_logs: String = StoreScript.game_user_dir().path_join("logs")
	var files := []
	for f in (DirAccess.get_files_at(game_logs) if DirAccess.dir_exists_absolute(game_logs) else PackedStringArray()):
		if f.begins_with(_log_prefix()) and f.ends_with(".log"):
			files.append(game_logs.path_join(f))
	files.sort_custom(func(a, b): return FileAccess.get_modified_time(a) > FileAccess.get_modified_time(b))
	var out := ""
	if files.size() > 1:
		out += "=== game, the session before: %s ===\n%s\n" % [String(files[1]).get_file(), _tail(files[1], 40 * 1024)]
	if files.size() > 0:
		out += "=== game, latest: %s ===\n%s\n" % [String(files[0]).get_file(), _tail(files[0], 100 * 1024)]
	out += "=== launcher ===\n" + _tail("user://logs/godot.log", 40 * 1024)
	return out


static func _tail(path: String, n: int) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return "(no log at %s)" % path
	var size := f.get_length()
	f.seek(maxi(0, size - n))
	return f.get_buffer(mini(n, size)).get_string_from_utf8()


func _open_settings() -> void:
	var v := _modal("SETTINGS", 620)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 14)
	v.add_child(grid)
	var key := func(t: String) -> Label:
		var l := _label(t, Pal.oswald(500, 3), 13, Pal.TEXT_DIM)
		l.custom_minimum_size = Vector2(170, 0)
		return l
	grid.add_child(key.call("GAME FOLDER"))
	var fv := VBoxContainer.new()
	var path := _label(install.install_dir, Pal.F_DATA, 13, Pal.TEXT, true)
	path.custom_minimum_size = Vector2(380, 0)
	fv.add_child(path)
	if install.is_installed():
		var note := _label("To move it, uninstall below, pick the new folder, then install.", Pal.F_BODY, 13, Pal.TEXT_FAINT, true)
		note.custom_minimum_size = Vector2(380, 0)
		fv.add_child(note)
	else:
		var ch := _plate_button("CHANGE FOLDER")
		ch.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		ch.disabled = install.busy()
		ch.pressed.connect(func():
			_close_modal()
			_pick_folder(_open_settings))
		fv.add_child(ch)
	grid.add_child(fv)
	grid.add_child(key.call("UPDATES"))
	var au := CheckBox.new()
	au.text = "Download new builds as soon as they're out"
	au.button_pressed = bool(cfg.get_value("launcher", "auto_update", true))
	au.add_theme_font_override(&"font", Pal.F_BODY)
	au.add_theme_font_size_override(&"font_size", 15)
	au.add_theme_color_override(&"font_color", Pal.TEXT)
	au.toggled.connect(func(on: bool):
		cfg.set_value("launcher", "auto_update", on)
		_save_cfg())
	grid.add_child(au)
	grid.add_child(key.call("WHEN I PRESS PLAY"))
	var ap := OptionButton.new()
	ap.add_theme_font_override(&"font", Pal.F_BODY)
	ap.add_theme_font_size_override(&"font_size", 15)
	ap.add_theme_stylebox_override(&"normal", _box(Pal.PANEL_LIFT, Color(Pal.TRIM, 0.5), 1, 8))
	for o in [["minimize", "Tuck the launcher away"], ["close", "Close the launcher"], ["stay", "Keep the launcher open"]]:
		ap.add_item(String(o[1]))
		ap.set_item_metadata(ap.item_count - 1, o[0])
		if String(cfg.get_value("launcher", "after_play", "minimize")) == o[0]:
			ap.select(ap.item_count - 1)
	ap.item_selected.connect(func(i: int):
		cfg.set_value("launcher", "after_play", ap.get_item_metadata(i))
		_save_cfg())
	ap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	grid.add_child(ap)
	grid.add_child(key.call("GAME FILES"))
	var gb := HBoxContainer.new()
	gb.add_theme_constant_override(&"separation", 10)
	var verify := _plate_button("CHECK GAME FILES")
	verify.disabled = not install.is_installed() or install.busy() or _game_running()
	verify.pressed.connect(func():
		_close_modal()
		install.repair())
	gb.add_child(verify)
	var un := _plate_button("UNINSTALL GAME", true)
	un.disabled = not install.is_installed() or install.busy() or _game_running()
	un.pressed.connect(func():
		_confirm("UNINSTALL %s?" % Brand.game_name().to_upper(), "The game's files go from %s. Your account, what you own and your settings stay." % install.install_dir,
			"UNINSTALL", func():
				install.uninstall()
				cfg.erase_section_key("launcher", "install_dir") if cfg.has_section_key("launcher", "install_dir") else null
				_save_cfg()
				_refresh_dock()
				toast("%s is uninstalled." % Brand.game_name(), true)))
	gb.add_child(un)
	grid.add_child(gb)
	var foot := _label("Launcher %s  ·  Game %s  ·  %s" % [Version.VERSION,
		install.installed_version() if install.is_installed() else "not installed",
		store.url.replace("https://", "")], Pal.F_DATA, 12, Pal.TEXT_FAINT)
	v.add_child(foot)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	var done := _plate_button("DONE")
	done.pressed.connect(_close_modal)
	row.add_child(done)
	v.add_child(row)
