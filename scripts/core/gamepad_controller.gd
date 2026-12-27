class_name GamepadController
extends Node

## Native PlayStation 3 (DualShock 3) & generic gamepad support:
##   - Supports both PS3 Triggers (R2/L2 analog gas/brake) and PS3 Classic (× / □ gas/brake)
##   - Progressive analog Left Stick steering curve with deadzone (precise on narrow Zan tarmac)
##   - D-pad steering fallback
##   - Rally force-feedback rumble (slip scrub, shoulder, gravel, impacts, anti-lag pops)
##   - Hot-plug detection with status signal for HUD toasts

signal controller_status_changed(connected: bool, dev_name: String)

enum Layout { PS3_TRIGGERS, PS3_CLASSIC }
const LAYOUT_NAMES := ["PS3 Triggers (R2/L2)", "PS3 Classic (× / □)"]

var layout: Layout = Layout.PS3_TRIGGERS
var vibration_enabled: bool = true
var steer_deadzone: float = 0.10

var active_device: int = -1
var device_name: String = ""
var using_gamepad: bool = false

var _is_vibrating: bool = false


func _ready() -> void:
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var connected := Input.get_connected_joypads()
	if not connected.is_empty():
		active_device = connected[0]
		device_name = Input.get_joy_name(active_device)
		using_gamepad = true


func _exit_tree() -> void:
	stop_vibration()


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		if active_device < 0:
			active_device = device
			device_name = Input.get_joy_name(device)
		using_gamepad = true
		controller_status_changed.emit(true, Input.get_joy_name(device))
	else:
		if device == active_device:
			stop_vibration()
			var remaining := Input.get_connected_joypads()
			if not remaining.is_empty():
				active_device = remaining[0]
				device_name = Input.get_joy_name(active_device)
			else:
				active_device = -1
				device_name = ""
				using_gamepad = false
		controller_status_changed.emit(false, device_name)


func cycle_layout() -> String:
	layout = ((int(layout) + 1) % LAYOUT_NAMES.size()) as Layout
	return LAYOUT_NAMES[layout]


func get_layout_name() -> String:
	return LAYOUT_NAMES[layout]


func toggle_vibration() -> bool:
	vibration_enabled = not vibration_enabled
	if not vibration_enabled:
		stop_vibration()
	return vibration_enabled


func is_connected_pad() -> bool:
	return active_device >= 0


## Smooth progressive steering curve for DualShock 3 Left Stick:
## returns 0 inside deadzone, rescales [deadzone..1] -> [0..1], applies ^1.4 for fine center control.
static func apply_analog_steer_curve(raw: float, deadzone: float = 0.10) -> float:
	var mag := absf(raw)
	if mag <= deadzone:
		return 0.0
	var scaled := clampf((mag - deadzone) / maxf(0.001, 1.0 - deadzone), 0.0, 1.0)
	return signf(raw) * pow(scaled, 1.4)


func read_drive_inputs() -> Dictionary:
	# Keyboard base inputs
	var kb_th := _key_pressed(KEY_W) or _key_pressed(KEY_UP)
	var kb_br := _key_pressed(KEY_S) or _key_pressed(KEY_DOWN)
	var kb_l := _key_pressed(KEY_A) or _key_pressed(KEY_LEFT)
	var kb_r := _key_pressed(KEY_D) or _key_pressed(KEY_RIGHT)
	var kb_hb := _key_pressed(KEY_SPACE)

	var throttle := 1.0 if kb_th else 0.0
	var brake := 1.0 if kb_br else 0.0
	var steer := (1.0 if kb_l else 0.0) - (1.0 if kb_r else 0.0)
	var handbrake := kb_hb
	var is_analog_steer := false
	var pad_active := false

	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var dev := active_device if (active_device >= 0 and pads.has(active_device)) else pads[0]
		active_device = dev

		# Analog Left Stick steering (Godot axis 0: -1 left, +1 right -> negate for +left/-right convention)
		var raw_axis := -Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
		var curved := apply_analog_steer_curve(raw_axis, steer_deadzone)
		if absf(curved) > 0.0:
			steer = curved
			is_analog_steer = true
			pad_active = true
		else:
			# D-pad Left/Right steering fallback
			var dp_l := Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_LEFT)
			var dp_r := Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_RIGHT)
			if dp_l or dp_r:
				steer = (1.0 if dp_l else 0.0) - (1.0 if dp_r else 0.0)
				pad_active = true

		# Analog R2 / L2 triggers (axis 5 / axis 4)
		var r2 := clampf(Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT), 0.0, 1.0)
		var l2 := clampf(Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT), 0.0, 1.0)
		if r2 > 0.08:
			throttle = maxf(throttle, r2)
			pad_active = true
		if l2 > 0.08:
			brake = maxf(brake, l2)
			pad_active = true

		# PS3 Classic layout (× gas / □ brake — Gran Turismo / Colin McRae style)
		if layout == Layout.PS3_CLASSIC:
			if Input.is_action_pressed("ps3_classic_throttle"):
				throttle = maxf(throttle, 1.0)
				pad_active = true
			if Input.is_action_pressed("ps3_classic_brake"):
				brake = maxf(brake, 1.0)
				pad_active = true

		# Handbrake on PS3 Circle (○ / JOY_BUTTON_B)
		if Input.is_joy_button_pressed(dev, JOY_BUTTON_B):
			handbrake = true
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
		"is_analog_steer": is_analog_steer,
	}


func update_vibration(vehicle: RallyVehicle, paused: bool) -> void:
	if paused or not vibration_enabled or active_device < 0 or Input.get_connected_joypads().is_empty():
		stop_vibration()
		return
	if vehicle == null or vehicle.frozen_for_countdown:
		stop_vibration()
		return

	var weak := 0.0
	var strong := 0.0

	# High-frequency tarmac slip scrub & shoulder texture
	if vehicle.speed_kmh > 10.0:
		if vehicle.primary_surface == "tarmac":
			if vehicle.avg_slip_ratio > 0.35:
				weak = maxf(weak, clampf((vehicle.avg_slip_ratio - 0.35) * 0.65, 0.0, 0.60))
		elif vehicle.primary_surface == "shoulder":
			weak = maxf(weak, 0.28)
		else:
			weak = maxf(weak, 0.24)
			strong = maxf(strong, 0.42)

	# Heavy impact / hard braking / barrier hit spike
	if absf(vehicle.longitudinal_g) > 1.8 or absf(vehicle.lateral_g) > 1.8:
		strong = maxf(strong, 0.75)

	# Subtle exhaust anti-lag pop kick
	if vehicle.backfire_timer > 0.0:
		strong = maxf(strong, 0.35)

	if weak > 0.04 or strong > 0.04:
		Input.start_joy_vibration(active_device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), 0.12)
		_is_vibrating = true
	else:
		stop_vibration()


func stop_vibration() -> void:
	if _is_vibrating and active_device >= 0:
		Input.stop_joy_vibration(active_device)
	_is_vibrating = false


func _key_pressed(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)
