extends Node
## A scripted walk through the launcher for screenshots and an end-to-end check, against
## a test store that can sign in and serve builds:
##   godot --path launcher -- --store=http://127.0.0.1:24652 --tour=/tmp/shots [--tour-update]
## --tour-look: only the pages, signed out (works against tools/mock_store.py).
## It signs in, installs (pausing once on the way), visits every page and prints what it
## downloaded; --tour-update expects a newer build to be live and updates to it.
## --tour-report: signs in, fills in REPORT A BUG, sends it and waits for the thanks.

var main: Control
var out := ""
var update := false
var repair := false
var report := false
var look := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tour="):
			out = a.substr(7)
		update = update or a == "--tour-update"
		repair = repair or a == "--tour-repair"
		report = report or a == "--tour-report"
		look = look or a == "--tour-look"
	DirAccess.make_dir_recursive_absolute(out)
	_run()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("TOUR shot ", name)


func _until(cond: Callable, secs: float) -> bool:
	var t := 0.0
	while not cond.call() and t < secs:
		await _wait(0.1)
		t += 0.1
	return cond.call()


func _run() -> void:
	var store: Node = main.store
	var install: Node = main.install
	await _until(func(): return not store.feed.is_empty() and (look or not main.art.keys.is_empty()), 15)
	await _wait(2.0)
	if look:
		await _shot("01_home")
		for p in ["notes", "news", "deals"]:
			main._show_page(p)
			await _wait(0.8)
			await _shot("02_" + p)
		main._show_page("home")
		main._open_settings()
		await _wait(0.5)
		await _shot("03_settings")
		get_tree().quit()
		return
	if repair:  # a damaged install: check the files, fetch the bad one again
		install.repair()
		await _until(func(): return install.phase == install.Phase.DOWNLOADING, 60)
		await _until(func(): return install.phase == install.Phase.IDLE, 120)
		print("TOUR repaired fetched=", install.fetched_bytes, " version=", install.installed_version())
		get_tree().quit()
		return
	if report:
		main._on_action()  # SIGN IN
		await _until(func(): return store.signed_in() and store.me_known, 15)
		await _wait(1.0)
		main._open_report()
		await _wait(0.5)
		var text: TextEdit = main._overlay.find_children("*", "TextEdit", true, false)[0]
		text.text = "The download stopped at 37% and the PLAY button stayed grey until I restarted the launcher."
		await _shot("30_report")
		var send: Button = main._overlay.find_children("*", "Button", true, false).filter(func(b): return b.text == "SEND REPORT")[0]
		send.pressed.emit()
		var toasted := func(): return main._toasts.get_child_count() > 0 and "Report R-" in main._toasts.get_child(0).find_children("*", "Label", true, false)[0].text
		print("TOUR report sent=", await _until(toasted, 15))
		await _wait(0.4)
		await _shot("31_report_sent")
		get_tree().quit()
		return
	if update:
		await _shot("10_update_ready")
		print("TOUR installed=", install.installed_version(), " latest=", main._latest_version())
		main._on_action()
		await _until(func(): return install.phase == install.Phase.DOWNLOADING, 10)
		await _wait(0.4)
		await _shot("11_updating")
		await _until(func(): return install.phase == install.Phase.IDLE, 120)
		print("TOUR update fetched=", install.fetched_bytes, " of build=", install.total_bytes, " version=", install.installed_version())
		await _wait(1.0)
		await _shot("12_updated")
		install.repair()
		await _until(func(): return install.phase == install.Phase.IDLE, 60)
		print("TOUR repair ok")
		get_tree().quit()
		return
	await _shot("01_home_signed_out")
	main._on_action()  # SIGN IN
	await _wait(0.6)
	await _shot("02_waiting_on_sign_in")
	await _until(func(): return store.signed_in() and store.me_known, 15)
	await _wait(1.0)
	await _shot("03_ready_to_install")
	main._on_action()  # INSTALL: where it goes
	await _wait(0.5)
	await _shot("04_install_dialog")
	main._close_modal()
	main.cfg.set_value("launcher", "install_dir", install.install_dir)
	main._download()
	await _until(func(): return install.phase == install.Phase.DOWNLOADING, 10)
	install.pause()
	var real := [install.done_bytes, install.fetched_bytes, install.speed]
	install.done_bytes = int(install.total_bytes * 0.37)  # for the pictures: a download part way
	install.fetched_bytes = int(install.fetch_bytes * 0.37)
	main._refresh_dock()
	await _wait(0.3)
	await _shot("05_paused")
	install.set_process(false)
	install.phase = install.Phase.DOWNLOADING
	install.speed = 38.4e6
	main._refresh_dock()
	await _wait(0.6)
	await _shot("06_downloading")
	install.phase = install.Phase.PAUSED
	install.done_bytes = real[0]
	install.fetched_bytes = real[1]
	install.speed = real[2]
	install.set_process(true)
	install.resume()
	await _until(func(): return install.phase == install.Phase.IDLE and install.is_installed(), 120)
	print("TOUR installed ", install.installed_version(), " ok=", install.is_installed())
	await _wait(1.5)
	await _shot("07_ready_to_play")
	main._show_page("notes")
	await _wait(0.8)
	await _shot("20_patch_notes")
	main._show_page("news")
	await _wait(0.8)
	await _shot("21_news")
	main._show_page("deals")
	await _wait(0.8)
	await _shot("22_deals")
	main._show_page("home")
	main._open_settings()
	await _wait(0.5)
	await _shot("23_settings")
	main._close_modal()
	get_tree().quit()
