class_name TriggerPressure
extends RefCounted
## SDL receives b8/b9 for this Windows pad. Its native report also carries
## two 8-bit pressure channels. Keep SDL for every other input and as fallback.

const SOURCE := "res://tools/GuoHuaTriggers.cs"
const GUID := "0300c8b94c0500006802000000000000"
var pedals := Vector2.ZERO
var midpoint := Vector2(0.5, 0.5)
var _levels := [{}, {}]


func mapped(axis: int) -> float:
	var raw := pedals[axis]
	var mid := midpoint[axis]
	if raw <= mid:
		return raw * 0.5 / mid
	return 0.5 + 0.5 * (raw - mid) / (1.0 - mid)


func level_count(axis: int) -> int:
	return _levels[axis].size()
var _process: Dictionary = {}
var _device := -1
var _last_sample := -1
var _pending := PackedByteArray()
var _binary := ""


func update(device: int) -> void:
	if OS.get_name() != "Windows" or DisplayServer.get_name() == "headless":
		return
	if device != _device:
		stop()
		_device = device
		if device >= 0 and Input.get_joy_guid(device) == GUID and Input.get_joy_info(device).get("raw_name", "") == "GUO HUA PS3 GamePad" and _single_pad():
			_start()
	if _process.is_empty():
		return
	var pipe: FileAccess = _process["stdio"]
	ingest(pipe.get_buffer(4096))


func ingest(bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	_pending.append_array(bytes)
	var end := _pending.size() - _pending.size() % 2
	if end >= 2:
		# Count every USB reading, including intermediate samples between frames.
		for i in range(0, end, 2):
			_levels[0][_pending[i]] = true
			_levels[1][_pending[i + 1]] = true
		pedals = Vector2(_pending[end - 2], _pending[end - 1]) / 255.0
		_pending = _pending.slice(end)
		_last_sample = Time.get_ticks_msec()


func available() -> bool:
	return _last_sample >= 0 and Time.get_ticks_msec() - _last_sample < 180


func _single_pad() -> bool:
	var count := 0
	for dev in Input.get_connected_joypads():
		if Input.get_joy_guid(dev) == GUID:
			count += 1
	return count == 1


func _start() -> void:
	# Use the .NET Framework compiler included with Windows. The game ships
	# readable source only. No installed driver or system setting is changed.
	var compiler := OS.get_environment("WINDIR").path_join("Microsoft.NET/Framework64/v4.0.30319/csc.exe")
	if not FileAccess.file_exists(compiler) or not FileAccess.file_exists(SOURCE):
		return
	_binary = ProjectSettings.globalize_path("user://GuoHuaTriggers-%d.exe" % OS.get_process_id()).replace("/", "\\")
	var source := ProjectSettings.globalize_path(SOURCE).replace("/", "\\")
	if OS.execute(compiler, ["/nologo", "/out:" + _binary, source]) != 0:
		return
	_process = OS.execute_with_pipe(_binary, [str(OS.get_process_id())], false)


func stop() -> void:
	if not _process.is_empty():
		var pid := int(_process["pid"])
		if OS.is_process_running(pid):
			OS.kill(pid)
		_process.clear()
	if _binary != "" and FileAccess.file_exists(_binary):
		DirAccess.remove_absolute(_binary)
	_binary = ""
	_device = -1
	_last_sample = -1
	_pending.clear()
	pedals = Vector2.ZERO
	_levels = [{}, {}]
