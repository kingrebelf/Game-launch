extends Node
## Installs and updates the game from a build's manifest (tools/store/launcher.py).
##
## A build is its files as runs of content-defined chunks, each named by the sha256 of its
## bytes. An update builds each changed file afresh in <install>/.zmlauncher/staging/:
## chunks the installed build already has are copied from the old file, only the rest are
## downloaded (zstd-packed, unpacked here: the exact exported bytes), and every chunk's
## hash is checked before it's written. Then each new file is hashed whole and swapped in.
## The game is never half-updated: until the swap, the old build is untouched and plays.
##
## Downloads resume where they stopped (staging/state.json), survive links running out
## (asks the server for fresh ones) and network drops (retries with a back-off).

signal changed  ## phase, progress or error moved
signal finished(ok: bool, message: String)
signal links_needed  ## the download links ran out: hand fresh ones to refresh_links()

enum Phase { IDLE, PREPARING, DOWNLOADING, PAUSED, VERIFYING, APPLYING, FAILED }

const Brand := preload("res://app/brand.gd")
const META := ".zmlauncher"  ## the launcher's own folder inside an install (name kept: existing installs use it)
const PARALLEL := 6
const RETRIES := 5
const STATE_EVERY := 2.0
const VERIFY_BLOCK := 8 << 20

var phase := Phase.IDLE
var install_dir := ""
var installed := {}  ## {version, manifest, at} of what's on disk
var error := ""
var version := ""  ## the build being installed
var repairing := false

var total_bytes := 0  ## raw bytes the staged files need
var done_bytes := 0
var fetch_bytes := 0  ## packed bytes to download
var fetched_bytes := 0
var speed := 0.0  ## bytes/s downloaded, smoothed
var verify_total := 0
var verify_done := 0

var _manifest := {}
var _urls := {}
var _jobs: Array = []  ## {file, path, h, o, n, z, c, src: {path, o} or null, tries}
var _queue: Array[int] = []
var _active := {}  ## job -> HTTPRequest (downloads) or true (copies and decodes)
var _done := {}  ## "path:o" -> true
var _files := {}  ## staged path -> FileAccess
var _staged: Array = []  ## manifest file dicts being rebuilt
var _remove: Array = []  ## old files the new build doesn't have
var _idle_http: Array[HTTPRequest] = []
var _state_t := 0.0
var _speed_t := 0.0
var _speed_mark := 0
var _waiting_links := false
var _retry_at := {}  ## job -> ticks_msec it may start again
var _verify_jobs: Array = []
var _verify_bad: Array = []


# ------------------------------------------------------------------ what's on disk

func set_install_dir(dir: String) -> void:
	install_dir = dir
	installed = {}
	var p := dir.path_join(META).path_join("installed.json")
	if FileAccess.file_exists(p):
		var d = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Dictionary and d.has("manifest"):
			installed = d


func installed_version() -> String:
	return String(installed.get("version", ""))


func is_installed() -> bool:
	return not installed.is_empty() and FileAccess.file_exists(exe_path())


func exe_path() -> String:
	var launch := String(installed.get("manifest", {}).get("launch", ""))
	if launch == "" or launch.contains("..") or launch.is_absolute_path():
		return ""
	return install_dir.path_join(launch)


func busy() -> bool:
	return phase in [Phase.PREPARING, Phase.DOWNLOADING, Phase.VERIFYING, Phase.APPLYING]


func has_partial(v: String) -> bool:
	var st = _read_state()
	return st is Dictionary and String(st.get("version", "")) == v and not (st.get("done", {}) as Dictionary).is_empty()


func _meta(p := "") -> String:
	return install_dir.path_join(META).path_join(p)


func _read_state():
	var p := _meta("staging/state.json")
	return JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null


static func space_left(dir: String) -> int:
	var probe := dir
	while probe != "" and not DirAccess.dir_exists_absolute(probe):
		var up := probe.get_base_dir()
		if up == probe:
			break
		probe = up
	var d := DirAccess.open(probe)
	return d.get_space_left() if d else -1

# ------------------------------------------------------------------ install / update

## Starts (or resumes) installing the build in `answer` (POST /launcher/download's).
func begin(answer: Dictionary) -> void:
	if busy():
		return
	error = ""
	_manifest = answer.get("manifest", {})
	_urls = answer.get("urls", {})
	version = String(answer.get("version", ""))
	phase = Phase.PREPARING
	changed.emit()
	if not DirAccess.dir_exists_absolute(install_dir) and DirAccess.make_dir_recursive_absolute(install_dir) != OK:
		return _fail("Can't make the folder %s. Pick another one in Settings." % install_dir)
	DirAccess.make_dir_recursive_absolute(_meta("staging"))
	# resume: what the last try already wrote for this same build
	var st = _read_state()
	_done = {}
	if st is Dictionary and String(st.get("version", "")) == version:
		_done = st.get("done", {})
	else:
		_wipe_staging()
	# chunks we already have on disk, in the installed build's files
	var have := {}
	var old_files := {}
	for f in installed.get("manifest", {}).get("files", []):
		old_files[String(f.path)] = f
		var p := install_dir.path_join(String(f.path))
		if FileAccess.file_exists(p) and _size_of(p) == int(f.size):
			for c in f.chunks:
				if not have.has(c.h):
					have[c.h] = {"path": p, "o": int(c.o)}
	_jobs = []
	_queue = []
	_staged = []
	_remove = []
	total_bytes = 0
	done_bytes = 0
	fetch_bytes = 0
	fetched_bytes = 0
	var new_paths := {}
	for f in _manifest.get("files", []):
		var path := String(f.path)
		new_paths[path] = true
		var old = old_files.get(path)
		var live := install_dir.path_join(path)
		if old != null and String(old.sha256) == String(f.sha256) and FileAccess.file_exists(live) and _size_of(live) == int(f.size):
			continue  # unchanged
		_staged.append(f)
		total_bytes += int(f.size)
		for c in f.chunks:
			var key := "%s:%d" % [path, int(c.o)]
			if _done.has(key):
				done_bytes += int(c.n)
				continue
			var job := {"path": path, "h": String(c.h), "o": int(c.o), "n": int(c.n), "z": int(c.get("z", c.n)),
				"c": String(c.get("c", "raw")), "src": have.get(c.h), "tries": 0}
			if job.src == null:
				fetch_bytes += job.z
			_queue.append(_jobs.size())
			_jobs.append(job)
	for path in old_files:
		if not new_paths.has(path):
			_remove.append(path)
	var need := total_bytes - done_bytes + (64 << 20)
	var left := space_left(install_dir)
	if left >= 0 and left < need:
		return _fail("Not enough room on that drive: %s needs %s more, there's %s free." % [Brand.game_name(),
			preload("res://app/pal.gd").size_text(need), preload("res://app/pal.gd").size_text(left)])
	for f in _staged:
		var sp := _meta("staging").path_join(String(f.path))
		DirAccess.make_dir_recursive_absolute(sp.get_base_dir())
		if not FileAccess.file_exists(sp) or _size_of(sp) != int(f.size):
			var w := FileAccess.open(sp, FileAccess.WRITE)
			if w == null:
				return _fail("Can't write to %s (%s)." % [install_dir, error_string(FileAccess.get_open_error())])
			if int(f.size) > 0:
				w.seek(int(f.size) - 1)  # claim the whole file now: a full disk shows up here, not at 99 %
				w.store_8(0)
			w.close()
		_files[String(f.path)] = FileAccess.open(sp, FileAccess.READ_WRITE)
		if _files[String(f.path)] == null:
			return _fail("Can't write to %s (%s)." % [install_dir, error_string(FileAccess.get_open_error())])
	_save_state()
	phase = Phase.DOWNLOADING
	_speed_mark = 0
	speed = 0.0
	changed.emit()


## Hash every installed file; the bad ones are fetched again by the next begin().
func repair() -> void:
	if busy() or installed.is_empty():
		return
	repairing = true
	error = ""
	phase = Phase.VERIFYING
	_verify_jobs = []
	_verify_bad = []
	verify_total = 0
	verify_done = 0
	for f in installed.manifest.files:
		var p := install_dir.path_join(String(f.path))
		if not FileAccess.file_exists(p) or _size_of(p) != int(f.size):
			_verify_bad.append(String(f.path))
			continue
		verify_total += int(f.size)
		_verify_jobs.append({"path": p, "rel": String(f.path), "sha": String(f.sha256)})
	changed.emit()
	_next_verify()


func pause() -> void:
	if phase != Phase.DOWNLOADING:
		return
	phase = Phase.PAUSED
	for j in _active.keys():
		if _active[j] is HTTPRequest:
			_drop(_active[j])
			_active.erase(j)
			_queue.push_front(j)
	_save_state()
	changed.emit()


func resume() -> void:
	if phase == Phase.PAUSED:
		phase = Phase.DOWNLOADING
		changed.emit()


## Fresh links (the old ones ran out): POST /launcher/download's answer for this build.
func refresh_links(answer: Dictionary) -> void:
	_waiting_links = false
	if String(answer.get("version", "")) == version:
		_urls = answer.get("urls", {})


func cancel() -> void:
	pause()
	_close_files()
	phase = Phase.IDLE
	changed.emit()


func _fail(why: String) -> void:
	error = why
	for j in _active.keys():
		if _active[j] is HTTPRequest:
			_drop(_active[j])
	_active.clear()
	_close_files()
	_save_state()
	phase = Phase.FAILED
	changed.emit()
	finished.emit(false, why)


func _process(delta: float) -> void:
	if phase != Phase.DOWNLOADING:
		return
	var now := Time.get_ticks_msec()
	while _active.size() < PARALLEL and not _queue.is_empty() and not _waiting_links:
		var pick := -1
		for i in _queue.size():
			if int(_retry_at.get(_queue[i], 0)) <= now:
				pick = i
				break
		if pick < 0:
			break
		var j: int = _queue.pop_at(pick)
		_start(j)
	_state_t += delta
	if _state_t > STATE_EVERY:
		_state_t = 0.0
		_save_state()
	_speed_t += delta
	if _speed_t >= 0.5:
		var live := fetched_bytes
		for j in _active:
			if _active[j] is HTTPRequest:
				live += (_active[j] as HTTPRequest).get_downloaded_bytes()
		var rate := float(live - _speed_mark) / _speed_t
		_speed_mark = live
		speed = rate if speed <= 0.0 else lerpf(speed, rate, 0.3)
		_speed_t = 0.0
		changed.emit()
	if _queue.is_empty() and _active.is_empty():
		_all_written()


## Bytes downloaded so far, counting the chunks still coming in.
func fetched_live() -> int:
	var live := fetched_bytes
	for j in _active:
		if _active[j] is HTTPRequest:
			live += (_active[j] as HTTPRequest).get_downloaded_bytes()
	return live


func _start(j: int) -> void:
	var job: Dictionary = _jobs[j]
	if job.src != null:
		_active[j] = true
		WorkerThreadPool.add_task(_copy_task.bind(j, String(job.src.path), int(job.src.o), int(job.n), String(job.h)))
		return
	var link := String(_urls.get(job.h, ""))
	if link == "":
		_queue.push_front(j)
		_need_links()
		return
	var req := _http()
	_active[j] = req
	if req.request(link, PackedStringArray(["User-Agent: " + Brand.USER_AGENT])) != OK:
		_active.erase(j)
		_release(req)
		_retry(j, "couldn't start a download")


func _http() -> HTTPRequest:
	if not _idle_http.is_empty():
		return _idle_http.pop_back()
	var req := HTTPRequest.new()
	req.use_threads = true
	req.download_chunk_size = 1 << 18
	req.timeout = 120.0
	add_child(req)
	req.request_completed.connect(_on_http.bind(req))
	return req


func _release(req: HTTPRequest) -> void:
	if not _idle_http.has(req):
		_idle_http.append(req)


## A request cut off mid-chunk: never reused, since its answer may still be on the way.
func _drop(req: HTTPRequest) -> void:
	for c in req.request_completed.get_connections():
		req.request_completed.disconnect(c.callable)
	req.cancel_request()
	req.queue_free()


func _on_http(result: int, code: int, _h: PackedStringArray, body: PackedByteArray, req: HTTPRequest) -> void:
	var j := -1
	for k in _active:
		if is_same(_active[k], req):
			j = k
			break
	if j < 0:
		return
	_release(req)
	if phase != Phase.DOWNLOADING:
		_active.erase(j)
		_queue.push_front(j)
		return
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var job: Dictionary = _jobs[j]
		fetched_bytes += body.size()
		_active[j] = true
		WorkerThreadPool.add_task(_decode_task.bind(j, body, String(job.c), int(job.n), String(job.h)))
		return
	_active.erase(j)
	if result == HTTPRequest.RESULT_SUCCESS and code in [400, 401, 403]:
		_queue.push_front(j)  # the link ran out
		_need_links()
		return
	_retry(j, "HTTP %d" % code if result == HTTPRequest.RESULT_SUCCESS else "network error %d" % result)


func _need_links() -> void:
	if not _waiting_links:
		_waiting_links = true
		links_needed.emit()


func _retry(j: int, why: String) -> void:
	var job: Dictionary = _jobs[j]
	job.tries += 1
	if job.tries > RETRIES:
		_fail("The download keeps dropping (%s). Check your connection and press RESUME." % why)
		return
	_retry_at[j] = Time.get_ticks_msec() + int(1000.0 * pow(2.0, job.tries))
	_queue.append(j)


# worker threads: no scene access, only hand results back
func _copy_task(j: int, path: String, o: int, n: int, h: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var data := PackedByteArray()
	if f:
		f.seek(o)
		data = f.get_buffer(n)
		f.close()
	_ready_bytes.call_deferred(j, data, data.size() == n and _sha(data) == h, true)


func _decode_task(j: int, body: PackedByteArray, comp: String, n: int, h: String) -> void:
	var data := body.decompress(n, FileAccess.COMPRESSION_ZSTD) if comp == "zstd" else body
	_ready_bytes.call_deferred(j, data, data.size() == n and _sha(data) == h, false)


static func _sha(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()


func _ready_bytes(j: int, data: PackedByteArray, ok: bool, copied: bool) -> void:
	_active.erase(j)
	var job: Dictionary = _jobs[j]
	if phase == Phase.FAILED or phase == Phase.IDLE:
		return
	if not ok:
		if copied:  # the old file wasn't what its manifest said: download this one instead
			job.src = null
			fetch_bytes += job.z
			_queue.push_front(j)
		else:
			_retry(j, "a damaged chunk")
		return
	var f: FileAccess = _files.get(job.path)
	if f == null:
		return
	f.seek(int(job.o))
	f.store_buffer(data)
	if f.get_error() != OK:
		_fail("Couldn't write the game files (%s). Is the drive full?" % error_string(f.get_error()))
		return
	_done["%s:%d" % [job.path, int(job.o)]] = true
	done_bytes += int(job.n)


func _save_state() -> void:
	if install_dir == "" or version == "":
		return
	var f := FileAccess.open(_meta("staging/state.json"), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"version": version, "done": _done}))
		f.close()


func _close_files() -> void:
	for k in _files:
		if _files[k]:
			(_files[k] as FileAccess).close()
	_files.clear()


func _wipe_staging() -> void:
	_close_files()
	_rm_tree(_meta("staging"))
	DirAccess.make_dir_recursive_absolute(_meta("staging"))


static func _rm_tree(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	for sub in d.get_directories():
		_rm_tree(dir.path_join(sub))
	DirAccess.remove_absolute(dir)


static func _size_of(p: String) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return -1
	var n := f.get_length()
	f.close()
	return n

# ------------------------------------------------------------------ verify and swap in

func _all_written() -> void:
	_close_files()
	_save_state()
	phase = Phase.VERIFYING
	_verify_jobs = []
	_verify_bad = []
	verify_total = 0
	verify_done = 0
	for f in _staged:
		verify_total += int(f.size)
		_verify_jobs.append({"path": _meta("staging").path_join(String(f.path)), "rel": String(f.path), "sha": String(f.sha256)})
	changed.emit()
	_next_verify()


func _next_verify() -> void:
	if _verify_jobs.is_empty():
		_verified()
		return
	var v: Dictionary = _verify_jobs.pop_front()
	WorkerThreadPool.add_task(_hash_file_task.bind(v))


func _hash_file_task(v: Dictionary) -> void:
	var f := FileAccess.open(String(v.path), FileAccess.READ)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if f:
		while f.get_position() < f.get_length():
			var b := f.get_buffer(VERIFY_BLOCK)
			ctx.update(b)
			_verify_tick.call_deferred(b.size())
		f.close()
	_verify_one.call_deferred(v, ctx.finish().hex_encode())


func _verify_tick(n: int) -> void:
	verify_done += n
	changed.emit()


func _verify_one(v: Dictionary, sha: String) -> void:
	if sha != String(v.sha):
		_verify_bad.append(String(v.rel))
	_next_verify()


func _verified() -> void:
	if repairing:
		repairing = false
		phase = Phase.IDLE
		if _verify_bad.is_empty():
			changed.emit()
			finished.emit(true, "Every file checks out.")
			return
		# mark the bad files changed: the next begin() rebuilds them, copying the chunks of
		# them that still check out and downloading only the damaged ones
		for f in installed.manifest.files:
			if String(f.path) in _verify_bad:
				f.sha256 = "damaged"
		changed.emit()
		finished.emit(false, "repair:%d" % _verify_bad.size())
		return
	if not _verify_bad.is_empty():
		for rel in _verify_bad:  # start those files over
			DirAccess.remove_absolute(_meta("staging").path_join(rel))
			for k in _done.keys():
				if String(k).begins_with(rel + ":"):
					_done.erase(k)
		_save_state()
		_fail("%d file%s didn't check out. Press RESUME to fetch %s again." % [_verify_bad.size(),
			"" if _verify_bad.size() == 1 else "s", "it" if _verify_bad.size() == 1 else "them"])
		return
	phase = Phase.APPLYING
	changed.emit()
	for f in _staged:
		var rel := String(f.path)
		var live := install_dir.path_join(rel)
		var old := live + ".old"
		DirAccess.make_dir_recursive_absolute(live.get_base_dir())
		if FileAccess.file_exists(live):
			DirAccess.remove_absolute(old)
			if DirAccess.rename_absolute(live, old) != OK:
				_fail("Couldn't replace %s. Close %s if it's running and press RESUME." % [rel, Brand.game_name()])
				return
		if DirAccess.rename_absolute(_meta("staging").path_join(rel), live) != OK:
			DirAccess.rename_absolute(old, live)
			_fail("Couldn't put %s in place. Press RESUME to try again." % rel)
			return
		DirAccess.remove_absolute(old)
	for rel in _remove:
		DirAccess.remove_absolute(install_dir.path_join(rel))
	installed = {"version": version, "manifest": _manifest, "at": int(Time.get_unix_time_from_system())}
	var w := FileAccess.open(_meta("installed.json"), FileAccess.WRITE)
	w.store_string(JSON.stringify(installed))
	w.close()
	_wipe_staging()
	phase = Phase.IDLE
	changed.emit()
	finished.emit(true, "%s %s is ready." % [Brand.game_name(), version])


## Deletes the installed game (the launcher stays, so does the account and settings).
func uninstall() -> void:
	if busy():
		return
	for f in installed.get("manifest", {}).get("files", []):
		DirAccess.remove_absolute(install_dir.path_join(String(f.path)))
	_rm_tree(install_dir.path_join(META))
	installed = {}
	DirAccess.remove_absolute(install_dir)  # only if it's empty now
	phase = Phase.IDLE
	changed.emit()
