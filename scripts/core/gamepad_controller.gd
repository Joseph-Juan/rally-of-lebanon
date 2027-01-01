class_name GamepadController
extends Node

## PS3 (DualShock 3) controller layer with universal Windows DirectInput support:
##   - Logical PS3 hardware abstraction (SDL/XInput, DirectInput 12-button PS USB, raw SIXAXIS 17-button)
##   - Custom remapping saved persistently to user://ps3_button_map.json via the in-game mapper wizard
##   - "Your Layout" (default): R2 Gas, L2 Brake, □ Handbrake, Left Stick Steer, Right Stick Camera
##   - Three Gran Turismo 6 presets selectable from the pause menu
##   - Tap Select = Change Camera View, Hold Select (0.5s) = Reset Car to Road
##   - Progressive analog steering curve + D-pad steering + DualShock 3 rumble

signal controller_status_changed(connected: bool, dev_name: String, profile_name: String)

enum Layout { YOUR_LAYOUT, GT6_DEFAULT, GT6_TRIGGERS, GT6_BUMPERS }
const LAYOUT_NAMES: Array[String] = [
	"Your Layout (L-Stick Steer / R-Stick Camera / R2 Gas / L2 Brake)",
	"GT6 Default (×/□ Gas/Brake)",
	"GT6 Triggers (R2/L2 + ×/□ Shift)",
	"GT6 Triggers (R2/L2 + L1/R1 Shift)",
]

const MAP_SAVE_PATH := "user://ps3_button_map.json"
const PREFS_SAVE_PATH := "user://controller_prefs.json"
const MAP_FORMAT_VERSION := 2
const PREFS_FORMAT_VERSION := 2
const GUO_HUA_MAPPING := "res://data/controllers/guo_hua_windows.txt"

const LOGICAL_KEYS: Array[String] = [
	"cross", "square", "circle", "triangle",
	"l1", "r1", "l2", "r2",
	"select", "start", "l3", "r3",
	"dpad_up", "dpad_down", "dpad_left", "dpad_right",
	"steer_left", "steer_right", "lstick_up", "lstick_down",
	"rstick_left", "rstick_right", "rstick_up", "rstick_down",
]

const LOGICAL_LABELS: Dictionary = {
	"cross": "× Cross",
	"square": "□ Square",
	"circle": "○ Circle",
	"triangle": "△ Triangle",
	"l1": "L1",
	"r1": "R1",
	"l2": "L2",
	"r2": "R2",
	"select": "Select",
	"start": "Start",
	"l3": "L3 (click)",
	"r3": "R3 (click)",
	"dpad_up": "D-Pad Up",
	"dpad_down": "D-Pad Down",
	"dpad_left": "D-Pad Left",
	"dpad_right": "D-Pad Right",
	"steer_left": "L-Stick Left",
	"steer_right": "L-Stick Right",
	"lstick_up": "L-Stick Up",
	"lstick_down": "L-Stick Down",
	"rstick_left": "R-Stick Left",
	"rstick_right": "R-Stick Right",
	"rstick_up": "R-Stick Up",
	"rstick_down": "R-Stick Down",
}

const ANALOG_KEYS: Array[String] = [
	"l2", "r2", "steer_left", "steer_right", "lstick_up", "lstick_down",
	"rstick_left", "rstick_right", "rstick_up", "rstick_down",
]

enum VibLevel { OFF = 0, LOW = 1, MEDIUM = 2, HIGH = 3 }
const VIB_NAMES: Array[String] = ["OFF", "LOW", "MEDIUM", "HIGH"]
const VIB_SCALES: Array[float] = [0.0, 0.38, 0.65, 1.0]

var layout: Layout = Layout.YOUR_LAYOUT
var vibration_enabled: bool = true
var vibration_level: int = VibLevel.MEDIUM
var _last_nonzero_vib: int = VibLevel.MEDIUM
var steer_deadzone: float = 0.10
var camera_deadzone: float = 0.15

var active_device: int = -1
var device_name: String = ""
var profile_name: String = "Auto (SDL)"
var has_custom_map: bool = false
var using_gamepad: bool = false
var menu_blocking_drive: bool = false
var last_detected_label: String = "None"
var pressure := TriggerPressure.new()

# Per-frame polled edge/held actions
var just_shift_up: bool = false
var just_shift_down: bool = false
var look_back_held: bool = false
var just_camera_next: bool = false
var just_reset_car: bool = false
var just_toggle_headlights: bool = false
var just_toggle_mute: bool = false
var just_cycle_time: bool = false
var just_pause: bool = false
var menu_up: bool = false
var menu_down: bool = false
var menu_accept: bool = false
var menu_back: bool = false
## Camera orbit stick (x: +right, y: +up), deadzoned, only used by "Your Layout"
var camera_orbit: Vector2 = Vector2.ZERO

# Deterministic logical override hook for automated verification tests (e.g., {"r2": 1.0})
var test_logical_override: Dictionary = {}

var _button_map: Dictionary = {}
var _initialized_full_axes: Dictionary = {}
var _curr_logical: Dictionary = {}
var _prev_logical: Dictionary = {}
var _is_vibrating: bool = false
var _select_was_down: bool = false
var _select_hold_sec: float = 0.0
var _select_reset_fired: bool = false
var _menu_nav_cooldown: float = 0.0


## Older cloud updaters relaunch Godot directly, bypassing the updated Windows launcher.
## SDL reads the hardware map before GDScript runs. Relaunch once for this exact pad.
static func restart_for_controller_mapping() -> bool:
	if OS.get_name() != "Windows" or DisplayServer.get_name() == "headless" or EngineDebugger.is_active():
		return false
	if OS.has_environment("SDL_GAMECONTROLLERCONFIG") or OS.get_cmdline_args().has("--script") or OS.get_cmdline_user_args().has("--pad-restarted"):
		return false
	for dev in Input.get_connected_joypads():
		if Input.get_joy_info(dev).get("raw_name", "") != "GUO HUA PS3 GamePad":
			continue
		var mapping := FileAccess.get_file_as_string(GUO_HUA_MAPPING).strip_edges()
		if not mapping.begins_with(Input.get_joy_guid(dev) + ","):
			continue
		OS.set_environment("SDL_GAMECONTROLLERCONFIG", mapping)
		var args := ["--path", ProjectSettings.globalize_path("res://"), "--", "--pad-restarted"]
		return OS.create_process(OS.get_executable_path(), args) > 0
	return false


func _ready() -> void:
	_button_map = build_sdl_default_map()
	_reset_logical_state()
	_load_prefs()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var connected: PackedInt32Array = Input.get_connected_joypads()
	if not connected.is_empty():
		_activate(connected[0])


## The old untagged map was calibrated on the GUO HUA. Keep that file
## intact when a different SDL profile (including XInput) takes over.
static func map_path(guid: String) -> String:
	if guid == TriggerPressure.GUID:
		return MAP_SAVE_PATH
	return "user://ps3_button_map_%s.json" % guid.validate_filename()


func _activate(dev: int) -> void:
	active_device = dev
	using_gamepad = dev >= 0
	has_custom_map = false
	_initialized_full_axes.clear()
	_reset_logical_state()
	_select_was_down = false
	_select_hold_sec = 0.0
	_select_reset_fired = false
	_menu_nav_cooldown = 0.0
	last_detected_label = "None"
	device_name = ""
	if dev < 0:
		_button_map = build_sdl_default_map()
		profile_name = "Auto (SDL)"
		return
	device_name = Input.get_joy_name(dev)
	_apply_auto_profile_for_device(dev)
	load_custom_map()


func _exit_tree() -> void:
	pressure.stop()
	stop_vibration()


func _reset_logical_state() -> void:
	for k in LOGICAL_KEYS:
		_curr_logical[k] = 0.0
		_prev_logical[k] = 0.0


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	pressure.stop()
	if connected:
		if active_device < 0:
			_activate(device)
		using_gamepad = true
		var emit_name: String = Input.get_joy_name(device)
		controller_status_changed.emit(true, emit_name, profile_name)
	else:
		if device == active_device:
			stop_vibration()
			var remaining: PackedInt32Array = Input.get_connected_joypads()
			remaining.erase(device)
			_activate(-1 if remaining.is_empty() else remaining[0])
		controller_status_changed.emit(false, device_name, profile_name)


func _apply_auto_profile_for_device(dev: int) -> void:
	var lower_name: String = Input.get_joy_name(dev).to_lower()
	if Input.is_joy_known(dev):
		_button_map = build_sdl_default_map()
		profile_name = "Auto (SDL / XInput)"
	elif lower_name.contains("sixaxis") or lower_name.contains("playstation(r)3"):
		_button_map = build_sixaxis_raw_map()
		profile_name = "Auto (SIXAXIS HID)"
	else:
		_button_map = build_directinput_ps3_map()
		profile_name = "Auto (DirectInput PS3)"


static func build_sdl_default_map() -> Dictionary:
	return {
		"cross": [_btn(0)],
		"circle": [_btn(1)],
		"square": [_btn(2)],
		"triangle": [_btn(3)],
		"select": [_btn(4)],
		"start": [_btn(6)],
		"l3": [_btn(7)],
		"r3": [_btn(8)],
		"l1": [_btn(9)],
		"r1": [_btn(10)],
		"dpad_up": [_btn(11)],
		"dpad_down": [_btn(12)],
		"dpad_left": [_btn(13)],
		"dpad_right": [_btn(14)],
		"l2": [_ax(4, 1.0), _btn(15)],
		"r2": [_ax(5, 1.0), _btn(16)],
		"steer_left": [_ax(0, -1.0)],
		"steer_right": [_ax(0, 1.0)],
		"lstick_up": [_ax(1, -1.0)],
		"lstick_down": [_ax(1, 1.0)],
		"rstick_left": [_ax(2, -1.0)],
		"rstick_right": [_ax(2, 1.0)],
		"rstick_up": [_ax(3, -1.0)],
		"rstick_down": [_ax(3, 1.0)],
	}


static func build_directinput_ps3_map() -> Dictionary:
	return {
		"triangle": [_btn(0)],
		"circle": [_btn(1)],
		"cross": [_btn(2)],
		"square": [_btn(3)],
		"l2": [_btn(4)],
		"r2": [_btn(5)],
		"l1": [_btn(6)],
		"r1": [_btn(7)],
		"select": [_btn(8)],
		"start": [_btn(9)],
		"l3": [_btn(10)],
		"r3": [_btn(11)],
		"dpad_up": [_ax(7, -1.0)],
		"dpad_down": [_ax(7, 1.0), _btn(12)],
		"dpad_left": [_ax(6, -1.0), _btn(13)],
		"dpad_right": [_ax(6, 1.0), _btn(14)],
		"steer_left": [_ax(0, -1.0)],
		"steer_right": [_ax(0, 1.0)],
		"lstick_up": [_ax(1, -1.0)],
		"lstick_down": [_ax(1, 1.0)],
		"rstick_left": [_ax(2, -1.0)],
		"rstick_right": [_ax(2, 1.0)],
		"rstick_up": [_ax(3, -1.0)],
		"rstick_down": [_ax(3, 1.0)],
	}


static func build_sixaxis_raw_map() -> Dictionary:
	return {
		"select": [_btn(0)],
		"l3": [_btn(1)],
		"r3": [_btn(2)],
		"start": [_btn(3)],
		"dpad_up": [_btn(4)],
		"dpad_right": [_btn(5)],
		"dpad_down": [_btn(6)],
		"dpad_left": [_btn(7)],
		"l2": [_btn(8), _ax(4, 1.0)],
		"r2": [_btn(9), _ax(5, 1.0)],
		"l1": [_btn(10)],
		"r1": [_btn(11)],
		"triangle": [_btn(12)],
		"circle": [_btn(13)],
		"cross": [_btn(14)],
		"square": [_btn(15)],
		"steer_left": [_ax(0, -1.0)],
		"steer_right": [_ax(0, 1.0)],
		"lstick_up": [_ax(1, -1.0)],
		"lstick_down": [_ax(1, 1.0)],
		"rstick_left": [_ax(2, -1.0)],
		"rstick_right": [_ax(2, 1.0)],
		"rstick_up": [_ax(3, -1.0)],
		"rstick_down": [_ax(3, 1.0)],
	}


static func _btn(idx: int) -> Dictionary:
	return {"type": "button", "index": idx}


static func _ax(axis_idx: int, dir_sign: float) -> Dictionary:
	return {"type": "axis", "axis": axis_idx, "dir": dir_sign}


## True if two bindings refer to the same physical input (used to de-duplicate custom maps).
static func bindings_conflict(a: Dictionary, b: Dictionary) -> bool:
	var ta: String = str(a.get("type", ""))
	var tb: String = str(b.get("type", ""))
	if ta == "button" and tb == "button":
		return int(a.get("index", -1)) == int(b.get("index", -2))
	if ta == "button" or tb == "button":
		return false
	if int(a.get("axis", -1)) != int(b.get("axis", -2)):
		return false
	if ta == "axis_full" or tb == "axis_full":
		return true
	return signf(float(a.get("dir", 1.0))) == signf(float(b.get("dir", 1.0)))


func cycle_layout() -> String:
	layout = ((int(layout) + 1) % LAYOUT_NAMES.size()) as Layout
	_save_prefs()
	return LAYOUT_NAMES[layout]


func get_layout_name() -> String:
	return LAYOUT_NAMES[layout]


func toggle_vibration() -> bool:
	if vibration_enabled:
		_last_nonzero_vib = maxi(vibration_level, VibLevel.LOW)
		vibration_level = VibLevel.OFF
		vibration_enabled = false
		stop_vibration()
	else:
		vibration_level = maxi(_last_nonzero_vib, VibLevel.LOW)
		vibration_enabled = true
	_save_prefs()
	return vibration_enabled


func cycle_vibration_level() -> String:
	vibration_level = (vibration_level + 1) % VIB_NAMES.size()
	vibration_enabled = vibration_level > VibLevel.OFF
	if vibration_enabled:
		_last_nonzero_vib = vibration_level
	else:
		stop_vibration()
	_save_prefs()
	return get_vibration_label()


func get_vibration_label() -> String:
	return VIB_NAMES[clampi(vibration_level, 0, VIB_NAMES.size() - 1)]


func is_connected_pad() -> bool:
	return active_device >= 0


func is_known_device() -> bool:
	if active_device < 0:
		return false
	return Input.is_joy_known(active_device)


func get_map_copy() -> Dictionary:
	return _button_map.duplicate(true)


func apply_custom_map(new_map: Dictionary, save_to_disk: bool = true) -> void:
	var merged: Dictionary = _button_map.duplicate(true)
	for k in new_map.keys():
		var key_s: String = str(k)
		if LOGICAL_KEYS.has(key_s) and new_map[k] is Array:
			merged[key_s] = (new_map[k] as Array).duplicate(true)
	_button_map = merged
	has_custom_map = true
	profile_name = "Custom Map"
	if save_to_disk:
		save_custom_map()


func save_custom_map(custom_path: String = "") -> bool:
	if custom_path.is_empty():
		if active_device < 0:
			return false
		custom_path = map_path(Input.get_joy_guid(active_device))
	var f: FileAccess = FileAccess.open(custom_path, FileAccess.WRITE)
	if f == null:
		return false
	var out: Dictionary = _button_map.duplicate(true)
	out["__version"] = MAP_FORMAT_VERSION
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	return true


func load_custom_map(custom_path: String = "") -> bool:
	if custom_path.is_empty():
		if active_device < 0:
			return false
		custom_path = map_path(Input.get_joy_guid(active_device))
	if not FileAccess.file_exists(custom_path):
		return false
	var f: FileAccess = FileAccess.open(custom_path, FileAccess.READ)
	if f == null:
		return false
	var raw_text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var parsed_dict: Dictionary = parsed as Dictionary
	# Maps saved by older versions (v0.4 mapper) are ignored so the improved mapper runs again
	if int(parsed_dict.get("__version", 0)) < MAP_FORMAT_VERSION:
		return false
	var cleaned: Dictionary = _button_map.duplicate(true)
	for k in LOGICAL_KEYS:
		if parsed_dict.has(k) and parsed_dict[k] is Array:
			var arr: Array = parsed_dict[k] as Array
			var valid_list: Array = []
			for item in arr:
				if item is Dictionary:
					var d: Dictionary = item as Dictionary
					var t: String = str(d.get("type", ""))
					if t == "button" or t == "axis" or t == "axis_full":
						valid_list.append(d.duplicate())
			cleaned[k] = valid_list
	_button_map = cleaned
	has_custom_map = true
	profile_name = "Custom Map"
	return true


func reset_to_auto_map(custom_path: String = "") -> void:
	has_custom_map = false
	if custom_path.is_empty() and active_device >= 0:
		custom_path = map_path(Input.get_joy_guid(active_device))
	if not custom_path.is_empty() and FileAccess.file_exists(custom_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(custom_path))
	if active_device >= 0:
		_apply_auto_profile_for_device(active_device)
	else:
		_button_map = build_sdl_default_map()
		profile_name = "Auto (SDL)"


func get_active_pad() -> int:
	var pads: PackedInt32Array = Input.get_connected_joypads()
	if pads.is_empty():
		return -1
	return active_device if (active_device >= 0 and pads.has(active_device)) else pads[0]


func sample_rest_axes() -> Dictionary:
	var rest: Dictionary = {}
	var dev: int = get_active_pad()
	if dev < 0:
		return rest
	for ax in range(JOY_AXIS_MAX):
		rest[ax] = Input.get_joy_axis(dev, ax as JoyAxis)
	return rest




static func format_binding(b: Dictionary) -> String:
	var t: String = str(b.get("type", ""))
	if t == "button":
		return "Btn %d" % int(b.get("index", 0))
	elif t == "axis_full":
		return "Trigger Axis %d" % int(b.get("axis", 0))
	elif t == "axis":
		var dir_s: String = "+" if float(b.get("dir", 1.0)) >= 0.0 else "-"
		return "Axis %d %s" % [int(b.get("axis", 0)), dir_s]
	return "?"


## Smooth progressive steering curve for DualShock 3 sticks:
## returns 0 inside deadzone, rescales [deadzone..1] -> [0..1], applies ^1.4 for fine center control.
static func apply_analog_steer_curve(raw: float, deadzone: float = 0.10) -> float:
	var mag: float = absf(raw)
	if mag <= deadzone:
		return 0.0
	var scaled: float = clampf((mag - deadzone) / maxf(0.001, 1.0 - deadzone), 0.0, 1.0)
	return signf(raw) * pow(scaled, 1.4)


static func _deadzone_linear(raw: float, dz: float) -> float:
	var mag: float = absf(raw)
	if mag <= dz:
		return 0.0
	return signf(raw) * clampf((mag - dz) / maxf(0.001, 1.0 - dz), 0.0, 1.0)


func _full_axis_strength(axis: int, value: float, rest: float) -> float:
	# Some Windows drivers report zero before the first sample. That is half
	# throttle on a -1..1 axis, so wait until the driver reports a real value.
	if not _initialized_full_axes.has(axis):
		if is_zero_approx(value):
			return 0.0
		_initialized_full_axes[axis] = true
	return clampf((1.0 - signf(rest) * value) * 0.5, 0.0, 1.0)


func _read_logical_raw(key: String, dev: int) -> float:
	if test_logical_override.has(key):
		return clampf(float(test_logical_override[key]), 0.0, 1.0)
	if dev < 0:
		return 0.0
	var bindings_var: Variant = _button_map.get(key, [])
	if not (bindings_var is Array):
		return 0.0
	var bindings: Array = bindings_var as Array
	var best: float = 0.0
	for item in bindings:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		var t: String = str(d.get("type", ""))
		if t == "button":
			var bidx: int = int(d.get("index", -1))
			if bidx >= 0 and Input.is_joy_button_pressed(dev, bidx as JoyButton):
				best = 1.0
		elif t == "axis":
			var aidx: int = int(d.get("axis", -1))
			if pressure.available() and aidx in [4, 5]:
				best = maxf(best, pressure.mapped(aidx - 4))
				continue
			var dir_sign: float = float(d.get("dir", 1.0))
			if aidx >= 0:
				var av: float = Input.get_joy_axis(dev, aidx as JoyAxis)
				var mag: float = clampf(av * dir_sign, 0.0, 1.0)
				if mag > best:
					best = mag
		elif t == "axis_full":
			var aidx2: int = int(d.get("axis", -1))
			if pressure.available() and aidx2 in [4, 5]:
				best = maxf(best, pressure.mapped(aidx2 - 4))
				continue
			var rest_val: float = float(d.get("rest", -1.0))
			if aidx2 >= 0:
				var av2: float = Input.get_joy_axis(dev, aidx2 as JoyAxis)
				best = maxf(best, _full_axis_strength(aidx2, av2, rest_val))
	return best


func poll_frame(delta: float, menu_open: bool, wizard_capturing: bool) -> void:
	menu_blocking_drive = menu_open or wizard_capturing

	var pads: PackedInt32Array = Input.get_connected_joypads()
	var dev: int = -1
	if not pads.is_empty():
		dev = active_device if (active_device >= 0 and pads.has(active_device)) else pads[0]
		if active_device != dev:
			_activate(dev)

	pressure.update(dev)
	var any_override_active: bool = false
	for k in LOGICAL_KEYS:
		_prev_logical[k] = float(_curr_logical.get(k, 0.0))
		var v: float = _read_logical_raw(k, dev)
		_curr_logical[k] = v
		if test_logical_override.has(k) and v > 0.08:
			any_override_active = true
		if v > 0.35 and (v >= 0.85 or float(_prev_logical[k]) <= 0.35):
			var label: String = str(LOGICAL_LABELS.get(k, k))
			if ANALOG_KEYS.has(k):
				last_detected_label = "%s (%.2f)" % [label, v]
			else:
				last_detected_label = label

	if any_override_active:
		using_gamepad = true

	# Clear per-frame edge actions
	just_shift_up = false
	just_shift_down = false
	look_back_held = false
	just_camera_next = false
	just_reset_car = false
	just_toggle_headlights = false
	just_toggle_mute = false
	just_cycle_time = false
	just_pause = false
	menu_up = false
	menu_down = false
	menu_accept = false
	menu_back = false
	camera_orbit = Vector2.ZERO

	if wizard_capturing:
		_select_was_down = false
		_select_hold_sec = 0.0
		_select_reset_fired = false
		return

	just_pause = is_logical_just_pressed("start")

	if menu_open:
		_select_was_down = false
		_select_hold_sec = 0.0
		_select_reset_fired = false
		if _menu_nav_cooldown > 0.0:
			_menu_nav_cooldown -= delta
		var up_held: bool = is_logical_pressed("dpad_up") or get_logical_strength("lstick_up") > 0.65 or get_logical_strength("rstick_up") > 0.65
		var dn_held: bool = is_logical_pressed("dpad_down") or get_logical_strength("lstick_down") > 0.65 or get_logical_strength("rstick_down") > 0.65
		if is_logical_just_pressed("dpad_up") or (up_held and _menu_nav_cooldown <= 0.0):
			menu_up = true
			_menu_nav_cooldown = 0.22
		elif is_logical_just_pressed("dpad_down") or (dn_held and _menu_nav_cooldown <= 0.0):
			menu_down = true
			_menu_nav_cooldown = 0.22
		elif not up_held and not dn_held:
			_menu_nav_cooldown = 0.0
		menu_accept = is_logical_just_pressed("cross")
		menu_back = is_logical_just_pressed("circle")
		return

	# Select: release before 0.50s to change view, hold to reset the car
	var sel_down: bool = is_logical_pressed("select")
	if sel_down:
		_select_was_down = true
		_select_hold_sec += delta
		if _select_hold_sec >= 0.50 and not _select_reset_fired:
			just_reset_car = true
			_select_reset_fired = true
	else:
		if _select_was_down and not _select_reset_fired:
			just_camera_next = true
		_select_was_down = false
		_select_hold_sec = 0.0
		_select_reset_fired = false

	if layout == Layout.YOUR_LAYOUT:
		just_shift_up = is_logical_just_pressed("r1")
		just_shift_down = is_logical_just_pressed("l1")
		look_back_held = is_logical_pressed("circle")
		if is_logical_just_pressed("cross"):
			just_camera_next = true
		just_toggle_headlights = is_logical_just_pressed("r3")
		just_cycle_time = is_logical_just_pressed("dpad_up")
		just_toggle_mute = is_logical_just_pressed("dpad_down")
		var cam_x: float = get_logical_strength("rstick_right") - get_logical_strength("rstick_left")
		var cam_y: float = get_logical_strength("rstick_up") - get_logical_strength("rstick_down")
		camera_orbit = Vector2(_deadzone_linear(cam_x, camera_deadzone), _deadzone_linear(cam_y, camera_deadzone))
	elif layout == Layout.GT6_DEFAULT:
		just_shift_up = is_logical_just_pressed("r2")
		just_shift_down = is_logical_just_pressed("l2")
		look_back_held = is_logical_pressed("l1")
		just_toggle_headlights = is_logical_just_pressed("r1")
		just_toggle_mute = is_logical_just_pressed("l3")
		just_cycle_time = is_logical_just_pressed("r3")
	elif layout == Layout.GT6_TRIGGERS:
		just_shift_up = is_logical_just_pressed("cross")
		just_shift_down = is_logical_just_pressed("square")
		look_back_held = is_logical_pressed("l1")
		just_toggle_headlights = is_logical_just_pressed("r1")
		just_toggle_mute = is_logical_just_pressed("l3")
		just_cycle_time = is_logical_just_pressed("r3")
	elif layout == Layout.GT6_BUMPERS:
		just_shift_up = is_logical_just_pressed("r1")
		just_shift_down = is_logical_just_pressed("l1")
		look_back_held = is_logical_pressed("r3")
		just_toggle_headlights = is_logical_just_pressed("l3")
		just_toggle_mute = is_logical_just_pressed("dpad_down")
		just_cycle_time = is_logical_just_pressed("dpad_up")


func get_logical_strength(key: String) -> float:
	if test_logical_override.has(key):
		return clampf(float(test_logical_override[key]), 0.0, 1.0)
	return float(_curr_logical.get(key, 0.0))


func is_logical_pressed(key: String) -> bool:
	return get_logical_strength(key) >= 0.5


func is_logical_just_pressed(key: String) -> bool:
	var curr: float = float(_curr_logical.get(key, 0.0))
	var prev: float = float(_prev_logical.get(key, 0.0))
	return curr >= 0.5 and prev < 0.5


func read_drive_inputs() -> Dictionary:
	# Keyboard base inputs
	var kb_th: bool = _key_pressed(KEY_W) or _key_pressed(KEY_UP)
	var kb_br: bool = _key_pressed(KEY_S) or _key_pressed(KEY_DOWN)
	var kb_l: bool = _key_pressed(KEY_A) or _key_pressed(KEY_LEFT)
	var kb_r: bool = _key_pressed(KEY_D) or _key_pressed(KEY_RIGHT)
	var kb_hb: bool = _key_pressed(KEY_SPACE)

	var throttle: float = 1.0 if kb_th else 0.0
	var brake: float = 1.0 if kb_br else 0.0
	var steer: float = (1.0 if kb_l else 0.0) - (1.0 if kb_r else 0.0)
	var handbrake: bool = kb_hb
	var reverse: bool = false
	var is_analog_steer: bool = false
	var pad_active: bool = false

	if not menu_blocking_drive:
		var has_pad_or_override: bool = (active_device >= 0 or not Input.get_connected_joypads().is_empty() or not test_logical_override.is_empty())
		if has_pad_or_override:
			# All layouts use the left stick for steering (+left / -right).
			var raw_axis: float = get_logical_strength("steer_left") - get_logical_strength("steer_right")
			var curved: float = apply_analog_steer_curve(raw_axis, steer_deadzone)
			if absf(curved) > 0.0:
				steer = curved
				is_analog_steer = true
				pad_active = true
			else:
				var dp_l: bool = is_logical_pressed("dpad_left")
				var dp_r: bool = is_logical_pressed("dpad_right")
				if dp_l or dp_r:
					steer = (1.0 if dp_l else 0.0) - (1.0 if dp_r else 0.0)
					pad_active = true

			var p_th: float = 0.0
			var p_br: float = 0.0
			var hb_key: String = "circle"
			if layout == Layout.YOUR_LAYOUT:
				p_th = get_logical_strength("r2")
				p_br = get_logical_strength("l2")
				hb_key = "square"
			elif layout == Layout.GT6_DEFAULT:
				p_th = maxf(get_logical_strength("cross"), get_logical_strength("rstick_up"))
				p_br = maxf(get_logical_strength("square"), get_logical_strength("rstick_down"))
			else:
				p_th = maxf(get_logical_strength("r2"), get_logical_strength("rstick_up"))
				p_br = maxf(get_logical_strength("l2"), get_logical_strength("rstick_down"))
			if p_th > (0.015 if pressure.available() else 0.08):
				throttle = maxf(throttle, p_th)
				pad_active = true
			if p_br > (0.015 if pressure.available() else 0.08):
				brake = maxf(brake, p_br)
				pad_active = true

			if is_logical_pressed(hb_key):
				handbrake = true
				pad_active = true

			# Dedicated Reverse on △ (Triangle) in every layout
			if is_logical_pressed("triangle"):
				reverse = true
				pad_active = true

	if pad_active:
		using_gamepad = true
	elif kb_th or kb_br or kb_l or kb_r or kb_hb:
		using_gamepad = false

	return {
		"throttle": clampf(throttle, 0.0, 1.0),
		"brake": clampf(brake, 0.0, 1.0),
		"steer": clampf(steer, -1.0, 1.0),
		"handbrake": handbrake,
		"reverse": reverse,
		"is_analog_steer": is_analog_steer,
		"using_gamepad": using_gamepad,
	}


func update_vibration(vehicle: RallyVehicle, paused: bool) -> void:
	var level_scale: float = VIB_SCALES[clampi(vibration_level, 0, VIB_SCALES.size() - 1)]
	if paused or not vibration_enabled or level_scale <= 0.0 or active_device < 0 or Input.get_connected_joypads().is_empty():
		stop_vibration()
		return
	if vehicle == null or vehicle.frozen_for_countdown:
		stop_vibration()
		return

	var cue := vibration_levels(vehicle) * level_scale
	var weak_cmd: float = cue.x
	var strong_cmd: float = cue.y
	# DualShock 3 small motor is binary ON/OFF; use 14 Hz PWM duty gating for soft cues.
	if weak_cmd >= 0.075 and weak_cmd < 0.55:
		var duty: float = clampf((weak_cmd - 0.06) / 0.52, 0.18, 0.85)
		if fmod(float(Time.get_ticks_msec()) / 72.0, 1.0) >= duty:
			weak_cmd = 0.0
	if weak_cmd > 0.075 or strong_cmd > 0.075:
		Input.start_joy_vibration(active_device, weak_cmd if weak_cmd > 0.075 else 0.0, strong_cmd if strong_cmd > 0.075 else 0.0, 0.12)
		_is_vibrating = true
	else:
		stop_vibration()


static func vibration_levels(vehicle: RallyVehicle) -> Vector2:
	# The small motor buzzes for front scrub, the large one rumbles for
	# rear slip. Valve releases give a short extra pulse on both motors.
	var weak: float = 0.24 * pow(vehicle.axle_scrub.x, 1.3) + 0.18 * vehicle.abs_pulse
	var strong: float = 0.25 * pow(vehicle.axle_scrub.y, 1.3) + 0.10 * vehicle.abs_pulse
	if vehicle.speed_kmh > 22.0 and vehicle.wheels_grounded > 0:
		var surf_t: float = smoothstep(22.0, 110.0, vehicle.speed_kmh)
		if vehicle.primary_surface == "shoulder":
			weak = maxf(weak, 0.08 * surf_t)
		elif vehicle.primary_surface == "dirt":
			weak = maxf(weak, 0.07 * surf_t)
			strong = maxf(strong, 0.14 * surf_t)

	if absf(vehicle.vertical_g) > 0.85:
		strong = maxf(strong, 0.32 * smoothstep(0.85, 1.80, absf(vehicle.vertical_g)))

	if absf(vehicle.longitudinal_g) > 2.1 or absf(vehicle.lateral_g) > 2.1:
		strong = maxf(strong, 0.55)

	if vehicle.backfire_timer > 0.0:
		strong = maxf(strong, 0.09)

	return Vector2(weak, strong).clamp(Vector2.ZERO, Vector2.ONE)


func stop_vibration() -> void:
	if _is_vibrating and active_device >= 0:
		Input.stop_joy_vibration(active_device)
	_is_vibrating = false


func set_pedal_midpoint(reset: bool = false) -> String:
	if reset:
		pressure.midpoint = Vector2(0.5, 0.5)
		_save_prefs()
		return "Linear response restored"
	if not pressure.available():
		return "Connect the GUO HUA analog pad"
	var saved := PackedStringArray()
	for axis in 2:
		var value := pressure.pedals[axis]
		if value >= 0.08 and value <= 0.92:
			pressure.midpoint[axis] = value
			saved.append("L2" if axis == 0 else "R2")
	if saved.is_empty():
		return "Hold one trigger halfway, then select again"
	_save_prefs()
	return "Set %s to 50%%" % " + ".join(saved)


func _save_prefs() -> void:
	var f: FileAccess = FileAccess.open(PREFS_SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"v": PREFS_FORMAT_VERSION,
		"layout": int(layout),
		"vibration_enabled": vibration_enabled,
		"vibration_level": vibration_level,
		"guo_hua_l2_half": pressure.midpoint.x,
		"guo_hua_r2_half": pressure.midpoint.y,
	}))
	f.close()


func _load_prefs() -> void:
	if not FileAccess.file_exists(PREFS_SAVE_PATH):
		return
	var f: FileAccess = FileAccess.open(PREFS_SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		var d: Dictionary = parsed as Dictionary
		vibration_enabled = bool(d.get("vibration_enabled", true))
		if d.has("vibration_level"):
			vibration_level = clampi(int(d.get("vibration_level", VibLevel.MEDIUM)), VibLevel.OFF, VibLevel.HIGH)
			vibration_enabled = vibration_level > VibLevel.OFF
		else:
			vibration_level = VibLevel.MEDIUM if vibration_enabled else VibLevel.OFF
		if vibration_enabled:
			_last_nonzero_vib = vibration_level
		pressure.midpoint.x = clampf(float(d.get("guo_hua_l2_half", 0.5)), 0.08, 0.92)
		pressure.midpoint.y = clampf(float(d.get("guo_hua_r2_half", 0.5)), 0.08, 0.92)
		# Layout prefs from older versions are ignored so "Your Layout" becomes the default
		if int(d.get("v", 0)) >= PREFS_FORMAT_VERSION:
			var lay_i: int = int(d.get("layout", int(Layout.YOUR_LAYOUT)))
			if lay_i >= 0 and lay_i < LAYOUT_NAMES.size():
				layout = lay_i as Layout


func _key_pressed(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)
