extends SceneTree
## Offline update test. No network, launcher, or changes to the installed game.

class FakeUpdater extends CloudUpdater:
	var package := {"project.godot": "unchanged", "car.gd": "new", "version.json": '{"version":"test","build":2}'}
	var requests: Array[String] = []
	var corrupt := true

	func _fetch(url: String, _archive := false) -> Dictionary:
		var revision := "a".repeat(40)
		if url == TREE_URL:
			var entries := []
			for path: String in package:
				entries.append({"type": "blob", "path": path, "sha": _blob_id(package[path].to_utf8_buffer())})
			return {"body": JSON.stringify({"tree": entries, "sha": revision, "truncated": false}).to_utf8_buffer()}
		requests.append(url)
		if url.begins_with(BLOB_URL):
			return {"body": ("bad" if corrupt else package["version.json"]).to_utf8_buffer()}
		if url.ends_with("/version.json"):
			return {"error": "Transfer interrupted"}
		return {"body": package[url.get_file()].to_utf8_buffer()}


var failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := FakeUpdater.new()
	var dest := ProjectSettings.globalize_path("user://test_update_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dest)
	for rel: String in u.package:
		var f := FileAccess.open(dest.path_join(rel), FileAccess.WRITE)
		f.store_string("unchanged" if rel == "project.godot" else "old")
		f.close()
	u.remote_version = "test"
	u.remote_build = 2
	var result := await u._download_changes(dest)
	_check(result.has("error") and FileAccess.get_file_as_string(dest.path_join("car.gd")) == "old", "Corrupt retry changed game files")
	u.corrupt = false
	u.remote_build = 3
	result = await u._download_changes(dest)
	_check(result.has("error") and FileAccess.get_file_as_string(dest.path_join("version.json")) == "old", "Wrong build accepted")
	u.remote_build = 2
	u.requests.clear()
	result = await u._download_changes(dest)
	_check(result.get("files_written") == 2 and u.requests.size() == 3, "Expected two changes and one retry")
	for rel: String in u.package:
		_check(FileAccess.get_file_as_string(dest.path_join(rel)) == u.package[rel], "Wrong contents in " + rel)
		DirAccess.remove_absolute(dest.path_join(rel))
	_check(DirAccess.remove_absolute(dest) == OK, "Install left temp files")
	for path in ["../bad", "a/../../bad", ".git/bad", "a/.godot/bad", "C:/bad", "/bad", "a\\bad"]:
		_check(not CloudUpdater._safe_path(path), "Unsafe path accepted " + path)
	_check("timed out" in CloudUpdater._failure(HTTPRequest.RESULT_TIMEOUT, 0), "Missing timeout reason")
	_check("HTTP 403" in CloudUpdater._failure(HTTPRequest.RESULT_SUCCESS, 403), "Missing HTTP status")
	u.free()
	if not failed:
		print("=== UPDATER CHECKS PASSED ===")
	quit(1 if failed else 0)
