class_name CloudUpdater
extends Node

## Built-in 1-click Cloud Updater for Rally of Lebanon:
##   - Checks GitHub Contents API for the latest version.json (no stale CDN cache)
##   - Checks the Git tree and downloads only changed files, with a full ZIP fallback
##   - Validates files before installation and writes version.json last
##   - Closes cleanly when run inside Godot Editor, or re-imports & auto-relaunches when run via Play_Rally_Of_Lebanon.bat

signal status_changed(state_text: String, update_available: bool)
signal toast_requested(msg: String)

const VERSION_API_URL := "https://api.github.com/repos/Joseph-Juan/rally-of-lebanon/contents/version.json?ref=main"
const TREE_URL := "https://api.github.com/repos/Joseph-Juan/rally-of-lebanon/git/trees/main?recursive=1"
const BLOB_URL := "https://api.github.com/repos/Joseph-Juan/rally-of-lebanon/git/blobs/"
const RAW_URL := "https://raw.githubusercontent.com/Joseph-Juan/rally-of-lebanon/"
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
var _download: HTTPRequest
var _retry_version := false
var _silent_check: bool = true
var _auto_install_if_found: bool = false


func _ready() -> void:
	_load_local_version()

	_ver_req = HTTPRequest.new()
	_ver_req.name = "VersionRequest"
	_ver_req.timeout = 30.0
	add_child(_ver_req)
	_ver_req.request_completed.connect(_on_version_response)

	_download = HTTPRequest.new()
	_download.name = "UpdateDownload"
	_download.use_threads = true
	add_child(_download)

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
	_retry_version = false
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
	_progress("Checking update files...")
	var dest := ProjectSettings.globalize_path("res://")
	var res := await _download_changes(dest)
	if res.has("error"):
		is_busy = false
		update_available = false # Retry checks the manifest again if main moved.
		button_label = "Retry • " + str(res.error).left(38)
		status_changed.emit(button_label, false)
		toast_requested.emit("Update failed: " + str(res.error))
		return
	_finish_install(dest, int(res.files_written))


func _progress(label: String) -> void:
	button_label = label
	status_changed.emit(label, true)


static func _failure(result: int, code: int) -> String:
	if code >= 400:
		return "GitHub HTTP %d" % code
	match result:
		HTTPRequest.RESULT_TIMEOUT: return "Connection timed out"
		HTTPRequest.RESULT_CANT_RESOLVE: return "Cannot find GitHub"
		HTTPRequest.RESULT_CANT_CONNECT: return "Cannot connect to GitHub"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: return "Secure connection failed"
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "Cannot save download"
	return "Transfer interrupted (result %d)" % result


func _fetch(url: String, archive := false) -> Dictionary:
	_download.download_file = TEMP_ZIP_PATH if archive else ""
	_download.timeout = 600.0 if archive else 60.0
	var headers := PackedStringArray(["User-Agent: RallyOfLebanonGame/1.0"])
	if url.begins_with(BLOB_URL):
		headers.append("Accept: application/vnd.github.raw+json")
	var err := _download.request(url, headers)
	if err != OK:
		return {"error": error_string(err)}
	var response: Array = await _download.request_completed
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		return {"error": _failure(response[0], response[1])}
	return {"body": response[3]}


# GitHub's tree records the Git object ID of each file, including its blob header.
static func _blob_id(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	var header := ("blob %d" % data.size()).to_ascii_buffer()
	header.append(0)
	ctx.update(header)
	if not data.is_empty():
		ctx.update(data)
	return ctx.finish().hex_encode()


static func _safe_path(path: String) -> bool:
	if path.contains("\\") or path.contains(":"):
		return false
	for part in path.split("/"):
		if part.is_empty() or part.ends_with(".") or part.ends_with(" ") or part.to_lower() in [".git", ".godot"]:
			return false
	return true


func _download_changes(dest: String) -> Dictionary:
	var index := await _fetch(TREE_URL)
	var tree = JSON.parse_string(index.body.get_string_from_utf8()) if index.has("body") else null
	if not tree is Dictionary or tree.get("truncated", true) or not tree.get("tree") is Array:
		return await _full_archive(dest)
	var revision := str(tree.get("sha", ""))
	if revision.length() != 40 or not revision.is_valid_hex_number():
		return {"error": "Invalid revision"}
	var changes := {}
	var has_project := false
	for entry in tree.tree:
		if entry.get("type") != "blob":
			continue
		var path := str(entry.get("path", ""))
		var sha := str(entry.get("sha", ""))
		if not _safe_path(path) or sha.length() != 40 or not sha.is_valid_hex_number():
			return {"error": "Invalid update file"}
		has_project = has_project or path == "project.godot"
		var local := dest.path_join(path)
		if FileAccess.file_exists(local) and _blob_id(FileAccess.get_file_as_bytes(local)) == sha:
			continue
		changes[path] = sha
	if not has_project or not changes.has("version.json"):
		return {"error": "Release changed. Check again."}

	var staged := {}
	for path: String in changes:
		var sha: String = changes[path]
		_progress("Downloading %d / %d files" % [staged.size() + 1, changes.size()])
		var file := await _fetch(RAW_URL + revision + "/" + path.uri_encode().replace("%2F", "/"))
		if file.has("error") or _blob_id(file.body) != sha:
			_progress("Retrying file %d / %d" % [staged.size() + 1, changes.size()])
			file = await _fetch(BLOB_URL + sha)
		if file.has("error"):
			return file
		if _blob_id(file.body) != sha:
			return {"error": "File verification failed"}
		staged[path] = file.body
	_progress("Installing " + remote_version)
	return _install_files(staged, dest, remote_build, remote_version)


func _full_archive(dest: String) -> Dictionary:
	_progress("Downloading full update...")
	var zip := ProjectSettings.globalize_path(TEMP_ZIP_PATH)
	var result := await _fetch(ZIP_DOWNLOAD_URL, true)
	if not result.has("error"):
		result = extract_zip_to_dir(zip, dest, remote_build, remote_version)
	if FileAccess.file_exists(zip):
		DirAccess.remove_absolute(zip)
	return result


func _on_version_response(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not _retry_version and (result != HTTPRequest.RESULT_SUCCESS or response_code != 200):
		_retry_version = true
		if _ver_req.request(RAW_URL + "main/version.json") == OK:
			return
	is_busy = false
	var should_auto_install := _auto_install_if_found
	_auto_install_if_found = false

	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		button_label = "Check for Cloud Updates" if _silent_check else "Retry • " + _failure(result, response_code)
		status_changed.emit(button_label, update_available)
		if not _silent_check:
			toast_requested.emit("Update check failed: " + _failure(result, response_code))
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


func _finish_install(dest_dir: String, files_n: int) -> void:
	var ver_lbl := remote_version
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
static func extract_zip_to_dir(zip_path: String, dest_dir: String, build := 0, version := "") -> Dictionary:
	var reader := ZIPReader.new()
	if reader.open(zip_path) != OK:
		return {"error": "Cannot open update ZIP"}
	var staged := {}
	const PREFIX := "rally-of-lebanon-main/"
	for entry in reader.get_files():
		if entry.ends_with("/") or not entry.begins_with(PREFIX):
			continue
		var rel := entry.trim_prefix(PREFIX)
		if _safe_path(rel):
			var data := reader.read_file(entry)
			if build > 0 and data.is_empty():
				reader.close()
				return {"error": "Empty file in update ZIP"}
			staged[rel] = data
	reader.close()
	if build > 0 and (not staged.has("project.godot") or staged["project.godot"].is_empty()):
		return {"error": "Incomplete update ZIP"}
	return _install_files(staged, dest_dir, build, version)


static func _install_files(files: Dictionary, dest: String, build: int, version: String) -> Dictionary:
	var paths := files.keys()
	if build > 0:
		var manifest: PackedByteArray = files.get("version.json", PackedByteArray())
		var info = JSON.parse_string(manifest.get_string_from_utf8())
		if not info is Dictionary or int(info.get("build", 0)) != build or info.get("version") != version:
			return {"error": "Release changed. Check again."}
		paths.erase("version.json")
		paths.append("version.json")

	# Prepare every file beside its target before replacing anything. Roll back
	# earlier renames if Windows holds a file open during the swap.
	var pending: Array[String] = []
	var suffix := ".update-%d" % OS.get_process_id()
	var failure := ""
	for rel: String in paths:
		var target := dest.path_join(rel)
		var parent := target.get_base_dir()
		if not DirAccess.dir_exists_absolute(parent) and DirAccess.make_dir_recursive_absolute(parent) != OK:
			failure = "Cannot create " + rel.get_base_dir()
			break
		var f := FileAccess.open(target + suffix, FileAccess.WRITE)
		if f == null:
			failure = "Cannot stage " + rel
			break
		pending.append(target)
		var saved := f.store_buffer(files[rel])
		f.close()
		if not saved or FileAccess.get_file_as_bytes(target + suffix) != files[rel]:
			failure = "Cannot save " + rel
			break

	var installed: Array[String] = []
	var backups: Array[String] = []
	if failure.is_empty():
		for target in pending:
			if FileAccess.file_exists(target):
				if DirAccess.rename_absolute(target, target + suffix + ".bak") != OK:
					failure = "File in use: " + target.get_file()
					break
				backups.append(target)
			if DirAccess.rename_absolute(target + suffix, target) != OK:
				failure = "Cannot replace " + target.get_file()
				break
			installed.append(target)

	if not failure.is_empty():
		for target in installed:
			DirAccess.remove_absolute(target)
		for target in backups:
			if DirAccess.rename_absolute(target + suffix + ".bak", target) != OK:
				push_error("Could not restore " + target)
		for target in pending:
			if FileAccess.file_exists(target + suffix):
				DirAccess.remove_absolute(target + suffix)
		return {"error": failure}
	for target in backups:
		DirAccess.remove_absolute(target + suffix + ".bak")
	return {"ok": true, "files_written": installed.size()}
