class_name CloudUpdater
extends Node

## Built-in 1-click Cloud Updater for Rally of Lebanon:
##   - Checks GitHub Contents API for the latest version.json (no stale CDN cache)
##   - Downloads main.zip directly from codeload.github.com (~4 MB)
##   - Extracts updated files cleanly over res:// using Godot 4.8's built-in ZIPReader
##   - Closes cleanly when run inside Godot Editor, or re-imports & auto-relaunches when run via Play_Rally_Of_Lebanon.bat

signal status_changed(state_text: String, update_available: bool)
signal toast_requested(msg: String)

const VERSION_API_URL := "https://api.github.com/repos/Joseph-Juan/rally-of-lebanon/contents/version.json?ref=main"
const ZIP_DOWNLOAD_URL := "https://codeload.github.com/Joseph-Juan/rally-of-lebanon/zip/refs/heads/main"
const TEMP_ZIP_PATH := "user://rally_cloud_update.zip"

var local_build: int = 0
var local_version: String = "v0.3"
var remote_build: int = 0
var remote_version: String = ""
var remote_title: String = ""
var update_available: bool = false
var is_busy: bool = false
var button_label: String = "Check for Cloud Updates"

var _ver_req: HTTPRequest
var _zip_req: HTTPRequest
var _silent_check: bool = true
var _auto_install_if_found: bool = false


func _ready() -> void:
	_load_local_version()

	_ver_req = HTTPRequest.new()
	_ver_req.name = "VersionRequest"
	_ver_req.timeout = 12.0
	add_child(_ver_req)
	_ver_req.request_completed.connect(_on_version_response)

	_zip_req = HTTPRequest.new()
	_zip_req.name = "ZipDownloadRequest"
	_zip_req.download_file = TEMP_ZIP_PATH
	_zip_req.timeout = 90.0
	add_child(_zip_req)
	_zip_req.request_completed.connect(_on_zip_response)

	# Skip live network call in headless CI/automated verification runs
	if DisplayServer.get_name() != "headless":
		check_for_updates(true)


func _load_local_version() -> void:
	if not FileAccess.file_exists("res://version.json"):
		return
	var f := FileAccess.open("res://version.json", FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		local_build = int(parsed.get("build", 0))
		local_version = str(parsed.get("version", "v0.3"))


func check_for_updates(silent: bool = false) -> void:
	if is_busy:
		return
	_silent_check = silent
	is_busy = true
	if not silent:
		button_label = "Checking for Updates..."
		status_changed.emit(button_label, update_available)
		toast_requested.emit("Checking cloud for updates...")

	var headers := PackedStringArray([
		"User-Agent: RallyOfLebanonGame/1.0",
		"Accept: application/vnd.github.raw+json",
		"Cache-Control: no-cache",
	])
	var err := _ver_req.request(VERSION_API_URL, headers)
	if err != OK:
		is_busy = false
		_auto_install_if_found = false
		button_label = "Check for Cloud Updates"
		status_changed.emit(button_label, update_available)
		if not silent:
			toast_requested.emit("Could not start update check (err %d)" % err)


func trigger_menu_action() -> void:
	if is_busy:
		return
	if update_available:
		download_and_install_update()
	else:
		_auto_install_if_found = true
		check_for_updates(false)


func download_and_install_update() -> void:
	if is_busy:
		return
	is_busy = true
	button_label = "Downloading Update..."
	status_changed.emit(button_label, update_available)
	toast_requested.emit("Downloading latest Rally of Lebanon update...")

	if FileAccess.file_exists(TEMP_ZIP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_ZIP_PATH))

	var headers := PackedStringArray([
		"User-Agent: RallyOfLebanonGame/1.0",
	])
	var err := _zip_req.request(ZIP_DOWNLOAD_URL, headers)
	if err != OK:
		is_busy = false
		button_label = "Retry Cloud Update (%s)" % (remote_version if remote_version != "" else "latest")
		status_changed.emit(button_label, update_available)
		toast_requested.emit("Update download failed to start (err %d)" % err)


func _on_version_response(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	is_busy = false
	var should_auto_install := _auto_install_if_found
	_auto_install_if_found = false

	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		button_label = "Check for Cloud Updates"
		status_changed.emit(button_label, update_available)
		if not _silent_check:
			toast_requested.emit("Could not reach GitHub (HTTP %d)" % response_code)
		return

	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		button_label = "Check for Cloud Updates"
		status_changed.emit(button_label, update_available)
		if not _silent_check:
			toast_requested.emit("Invalid update manifest received")
		return

	remote_build = int(parsed.get("build", 0))
	remote_version = str(parsed.get("version", ""))
	remote_title = str(parsed.get("title", ""))

	if remote_build > local_build:
		update_available = true
		button_label = "Install Cloud Update (%s)!" % remote_version
		status_changed.emit(button_label, true)
		if should_auto_install:
			download_and_install_update()
		else:
			toast_requested.emit("New Update Ready (%s)! Press Esc / Start -> Install Update" % remote_version)
	else:
		update_available = false
		button_label = "Up to Date (%s) — Check Again" % local_version
		status_changed.emit(button_label, false)
		if not _silent_check:
			toast_requested.emit("Game is up to date (%s)" % local_version)


func _on_zip_response(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		is_busy = false
		button_label = "Retry Cloud Update (%s)" % (remote_version if remote_version != "" else "latest")
		status_changed.emit(button_label, update_available)
		toast_requested.emit("Update download failed (HTTP %d)" % response_code)
		return

	button_label = "Installing Update..."
	status_changed.emit(button_label, true)
	toast_requested.emit("Installing %s..." % (remote_version if remote_version != "" else "update"))

	var dest_dir := ProjectSettings.globalize_path("res://")
	var zip_abs := ProjectSettings.globalize_path(TEMP_ZIP_PATH)
	var res := extract_zip_to_dir(zip_abs, dest_dir)

	if FileAccess.file_exists(TEMP_ZIP_PATH):
		DirAccess.remove_absolute(zip_abs)

	if not bool(res.get("ok", false)):
		is_busy = false
		button_label = "Install Failed — Retry"
		status_changed.emit(button_label, true)
		toast_requested.emit("Update install failed: %s" % str(res.get("error", "unknown")))
		return

	var ver_lbl := remote_version if remote_version != "" else "latest"
	var files_n := int(res.get("files_written", 0))
	update_available = false
	local_build = maxi(local_build, remote_build)
	if remote_version != "":
		local_version = remote_version

	if _is_launched_from_editor():
		button_label = "Installed %s (%d files) — Click Play!" % [ver_lbl, files_n]
		status_changed.emit(button_label, false)
		toast_requested.emit("Update %s Installed! Click Play (▶) in Godot to launch!" % ver_lbl)
		await get_tree().create_timer(1.5).timeout
		get_tree().quit()
	else:
		button_label = "Installed %s — Restarting..." % ver_lbl
		status_changed.emit(button_label, false)
		toast_requested.emit("Update %s Installed! Restarting game..." % ver_lbl)
		await get_tree().create_timer(0.6).timeout
		var exe := OS.get_executable_path()
		var out := []
		OS.execute(exe, ["--headless", "--editor", "--quit", "--path", dest_dir], out, true)
		OS.create_process(exe, ["--path", dest_dir])
		get_tree().quit()


static func _is_launched_from_editor() -> bool:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--remote-debug") or arg.begins_with("--editor-pid"):
			return true
	return false


## Safely extract a GitHub archive ZIP (stripping top-level "<repo>-<branch>/" prefix)
## into dest_dir while ignoring unsafe paths, .git/, and .godot/.
static func extract_zip_to_dir(zip_path: String, dest_dir: String) -> Dictionary:
	var reader := ZIPReader.new()
	var err := reader.open(zip_path)
	if err != OK:
		return {"ok": false, "error": "ZIPReader open error %d" % err}

	var base := dest_dir.simplify_path()
	if not base.ends_with("/"):
		base += "/"

	var files := reader.get_files()
	var written := 0
	for entry in files:
		if entry.ends_with("/"):
			continue
		var slash := entry.find("/")
		if slash == -1:
			continue
		var rel := entry.substr(slash + 1)
		if rel == "" or rel.contains("..") or rel.begins_with("/") or rel.begins_with("\\"):
			continue
		if rel.begins_with(".git/") or rel.begins_with(".godot/"):
			continue

		var out_path := base + rel
		var parent_dir := out_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(parent_dir):
			var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
			if mk_err != OK and not DirAccess.dir_exists_absolute(parent_dir):
				reader.close()
				return {"ok": false, "error": "mkdir failed for %s (%d)" % [parent_dir, mk_err]}

		var data := reader.read_file(entry)
		var out_f := FileAccess.open(out_path, FileAccess.WRITE)
		if out_f == null:
			reader.close()
			return {"ok": false, "error": "write failed for %s" % out_path}
		out_f.store_buffer(data)
		out_f.close()
		written += 1

	reader.close()
	return {"ok": true, "files_written": written}
