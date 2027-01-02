class_name MenuOverlay
extends CanvasLayer

## Clean pause/mode overlay (Esc or PS3 Start) navigable by mouse and PS3 D-pad + ×.
## Calibrates physical buttons and axes once for all four driving layouts.

const WIZARD_STEPS: Array[Dictionary] = [
	{"key": "r2", "prompt": "R2", "desc": "Gas"},
	{"key": "l2", "prompt": "L2", "desc": "Brake"},
	{"key": "square", "prompt": "□  Square", "desc": "Handbrake"},
	{"key": "cross", "prompt": "×  Cross", "desc": "Change view / Confirm in menus"},
	{"key": "circle", "prompt": "○  Circle", "desc": "Look back / Close menu"},
	{"key": "triangle", "prompt": "△  Triangle", "desc": "Reverse"},
	{"key": "l1", "prompt": "L1", "desc": "Shift down"},
	{"key": "r1", "prompt": "R1", "desc": "Shift up"},
	{"key": "select", "prompt": "Select", "desc": "Tap to change view, hold to reset car"},
	{"key": "start", "prompt": "Start", "desc": "Pause menu"},
	{"key": "steer_left", "prompt": "Left stick LEFT", "desc": "Steer left and right", "opposite": "steer_right"},
	{"key": "lstick_up", "prompt": "Left stick UP", "desc": "Navigate menus", "opposite": "lstick_down"},
	{"key": "rstick_left", "prompt": "Right stick LEFT", "desc": "Rotate camera left and right", "opposite": "rstick_right"},
	{"key": "rstick_up", "prompt": "Right stick UP", "desc": "Move camera up and down", "opposite": "rstick_down"},
	{"key": "dpad_left", "prompt": "D-pad LEFT", "desc": "Steer left"},
	{"key": "dpad_right", "prompt": "D-pad RIGHT", "desc": "Steer right"},
	{"key": "dpad_up", "prompt": "D-pad UP", "desc": "Change time of day"},
	{"key": "dpad_down", "prompt": "D-pad DOWN", "desc": "Mute / Unmute"},
	{"key": "r3", "prompt": "R3", "desc": "Click the right stick for high beams"},
	{"key": "l3", "prompt": "L3", "desc": "Click the left stick (used by GT6 presets)"},
]


# Track consecutive frames in one direction, even if the driver sends only one motion event.
class AxisHold:
	var rest: float
	var low: float
	var high: float
	var held: float = 0.0
	var direction: float = 0.0

	func _init(initial: float) -> void:
		rest = initial
		low = rest
		high = rest

	func sample(axis: int, value: float, delta: float, trigger: bool) -> Dictionary:
		low = minf(low, value)
		high = maxf(high, value)
		var full: bool = trigger and high - low > 1.4
		var threshold: float = 0.8 if full else 0.85
		if signf(value) != direction:
			direction = signf(value)
			held = 0.0
		if absf(value) <= threshold or absf(value - rest) < 0.4:
			held = 0.0
			return {}
		held += delta
		if full and held >= 0.25:
			return {"type": "axis_full", "axis": axis, "rest": -direction}
		if absf(rest) < 0.45 and held >= 0.3:
			return {"type": "axis", "axis": axis, "dir": direction}
		return {}

var gm: GameManager
var _panel: CenterContainer
var _card: PanelContainer
var _lbl_title: Label
var _lbl_info: Label
var _lbl_pad_live: Label
var _buttons: Array[Button] = []
var _btn_car: Button
var _btn_traction: Button
var _btn_wear: Button
var _btn_limit: Button
var _btn_fps: Button
var _btn_quality: Button
var _btn_line: Button
var _btn_air: Button
var _btn_half: Button
var _btn_bumps: Button
var _btn_slalom: Button
var benchmark_result: Label
var benchmark_button: Button
var _btn_lane: Button
var _split := 0
var _half_notice := 0.0
var _pending_car: int = 0
var _first_btn: Button
var _btn_update: Button
var _btn_layout: Button
var _btn_vib: Button
var _btn_audio: Button
var _is_open: bool = false

# Calibration wizard UI & state
var _wiz_card: PanelContainer
var _lbl_wiz_step: Label
var _lbl_wiz_prompt: Label
var _lbl_wiz_desc: Label
var _lbl_wiz_status: Label
var _is_calibrating: bool = false
var _wiz_index: int = 0
var _draft_map: Dictionary = {}
var _axis_holds: Array[AxisHold] = []
var _already_down: Dictionary = {}
var _learned_buttons: Dictionary = {}
var _release_time: float = 0.0
var _pending_trigger: Dictionary = {}
var _trigger_wait: float = 0.0
var _waiting_release: bool = false
var _held_binding: Dictionary = {}
var _step_cooldown: float = 0.0
var _last_info_text: String = ""


func is_open() -> bool:
	return _is_open


func is_calibrating() -> bool:
	return _is_calibrating


func bind(p_gm: GameManager) -> void:
	gm = p_gm
	_build_ui()
	if gm and gm.updater:
		gm.updater.status_changed.connect(func(_txt: String, _avail: bool): _refresh_info())
	_refresh_info()


func toggle_pause() -> void:
	if _is_calibrating:
		_cancel_wizard()
	_is_open = not _is_open
	get_tree().paused = _is_open
	_panel.visible = _is_open
	if _is_open:
		_pending_car = gm.active_car_index
		_card.visible = true
		_wiz_card.visible = false
		_refresh_info()
		if _first_btn:
			_first_btn.grab_focus()
		if gm and gm.gamepad:
			gm.gamepad.stop_vibration()


func handle_pad_nav(up: bool, down: bool, accept: bool) -> void:
	if not _is_open or _is_calibrating or _buttons.is_empty():
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	var idx: int = -1
	for i in range(_buttons.size()):
		if _buttons[i] == focused:
			idx = i
			break
	if idx >= 0 and idx < _split and gm.gamepad.is_logical_just_pressed("dpad_right"):
		_buttons[mini(_split + idx, _buttons.size() - 1)].grab_focus()
	elif idx >= _split and gm.gamepad.is_logical_just_pressed("dpad_left"):
		_buttons[mini(idx - _split, _split - 1)].grab_focus()
	elif up:
		var next_i: int = (idx - 1 + _buttons.size()) % _buttons.size() if idx >= 0 else 0
		_buttons[next_i].grab_focus()
	elif down:
		var next_i2: int = (idx + 1) % _buttons.size() if idx >= 0 else 0
		_buttons[next_i2].grab_focus()
	elif accept:
		if idx >= 0:
			if not _buttons[idx].disabled:
				_buttons[idx].emit_signal("pressed")
		elif _first_btn:
			_first_btn.grab_focus()


func _process(delta: float) -> void:
	if not _is_open or gm == null:
		return

	if _is_calibrating:
		if _step_cooldown > 0.0:
			_step_cooldown = maxf(0.0, _step_cooldown - delta)
		var dev := gm.gamepad.get_active_pad()
		if dev < 0:
			_axis_holds.clear()
			_pending_trigger = {}
			_waiting_release = false
			_lbl_wiz_status.text = "Connect a controller or press Esc to cancel."
		elif _axis_holds.is_empty():
			_show_wizard_step()
		elif _waiting_release:
			_check_release(dev, delta)
		elif _step_cooldown <= 0.0:
			_poll_buttons(dev)
			if not _waiting_release:
				_poll_axes(dev, delta)
			if not _pending_trigger.is_empty():
				_trigger_wait -= delta
				if _trigger_wait <= 0.0:
					_capture(_pending_trigger)
		return

	if gm.gamepad and _lbl_pad_live:
		var pad_name: String = gm.gamepad.device_name if (gm.gamepad.is_connected_pad() and gm.gamepad.device_name != "") else ("PS3 Pad" if gm.gamepad.is_connected_pad() else "No Pad Detected")
		var mode_tag: String = "Custom Map" if gm.gamepad.has_custom_map else gm.gamepad.profile_name
		var live_line: String = "Pad: %s [%s]  •  Last Input: %s" % [pad_name, mode_tag, gm.gamepad.last_detected_label]
		if gm.gamepad.pressure.available():
			var sensor := gm.gamepad.pressure
			live_line = "RAW → ADJUSTED     L2   %d%% → %d%%   (%d levels seen)        R2   %d%% → %d%%   (%d levels seen)" % [
				roundi(sensor.pedals.x * 100), roundi(sensor.mapped(0) * 100), sensor.level_count(0),
				roundi(sensor.pedals.y * 100), roundi(sensor.mapped(1) * 100), sensor.level_count(1)]
		if _half_notice > 0:
			_half_notice -= delta
			if _half_notice <= 0:
				_btn_half.text = "Hold L2 or R2 halfway, then press here"
		if live_line != _last_info_text:
			_last_info_text = live_line
			_lbl_pad_live.text = live_line


func _input(event: InputEvent) -> void:
	# Navigation already uses the mapped buttons in handle_pad_nav. Block the
	# built-in joypad UI actions so one press cannot move focus twice.
	if _is_open and (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		get_viewport().set_input_as_handled()
	if not _is_calibrating or gm == null or gm.gamepad == null:
		return

	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.physical_keycode == KEY_ESCAPE:
				_cancel_wizard()
				get_viewport().set_input_as_handled()
			elif ke.physical_keycode == KEY_TAB:
				_waiting_release = false
				_held_binding = {}
				_step_cooldown = 0.16
				_advance_wizard_step()
				get_viewport().set_input_as_handled()
			elif ke.physical_keycode == KEY_BACKSPACE:
				gm.gamepad.reset_to_auto_map()
				_is_calibrating = false
				_wiz_card.visible = false
				_card.visible = true
				_refresh_info()
				gm._show_toast("Reset to automatic PS3 button mapping")
				if _first_btn:
					_first_btn.grab_focus()
				get_viewport().set_input_as_handled()
		return

	if event is InputEventJoypadButton and event.device == gm.gamepad.get_active_pad():
		if not event.pressed:
			_already_down.erase(int(event.button_index))
		elif not _waiting_release and _step_cooldown <= 0.0:
			_accept_button(int(event.button_index))


# Keep events for quick taps, but also read held buttons when the press event
# arrived during a transition. Never bind the button that opened the wizard.
func _reset_buttons(dev: int) -> void:
	_already_down.clear()
	if dev >= 0:
		for index in range(JOY_BUTTON_MAX):
			if Input.is_joy_button_pressed(dev, index as JoyButton):
				_already_down[index] = true


func _poll_buttons(dev: int) -> void:
	if WIZARD_STEPS[_wiz_index].has("opposite"):
		return
	for index in range(JOY_BUTTON_MAX):
		if not Input.is_joy_button_pressed(dev, index as JoyButton):
			_already_down.erase(index)
		elif not _already_down.has(index):
			_accept_button(index)
			return


func _accept_button(index: int) -> void:
	var step: Dictionary = WIZARD_STEPS[_wiz_index]
	if step.has("opposite") or _already_down.has(index) or not _pending_trigger.is_empty():
		return
	if _learned_buttons.has(index):
		_already_down[index] = true
		_lbl_wiz_status.text = "Already mapped to %s. Try %s." % [_learned_buttons[index], step["prompt"]]
		return
	var binding := {"type": "button", "index": index}
	# Drivers may report both a button and an axis for the same trigger.
	# Give the axis time to qualify so pressure stays proportional.
	if step["key"] in ["l2", "r2"]:
		_pending_trigger = binding
		_trigger_wait = 0.45
	else:
		_capture(binding)


func _poll_axes(dev: int, delta: float) -> void:
	var step: Dictionary = WIZARD_STEPS[_wiz_index]
	var key: String = str(step["key"])
	var trigger: bool = key in ["l2", "r2"]
	if not trigger and not step.has("opposite") and not key.begins_with("dpad_"):
		return
	for axis in range(_axis_holds.size()):
		var value: float = Input.get_joy_axis(dev, axis as JoyAxis)
		var captured := _axis_holds[axis].sample(axis, value, delta, trigger)
		if not captured.is_empty():
			_capture(captured)
			return


func _reset_axis_holds() -> void:
	_axis_holds.clear()
	var rest := gm.gamepad.sample_rest_axes()
	for axis in range(rest.size()):
		_axis_holds.append(AxisHold.new(float(rest[axis])))


func _capture(binding: Dictionary) -> void:
	_pending_trigger = {}
	_held_binding = binding
	_waiting_release = true
	_release_time = 0.0
	_lbl_wiz_status.text = "Captured %s — release to continue" % GamepadController.format_binding(binding)
	_lbl_wiz_status.add_theme_color_override("font_color", Color(0.42, 1.0, 0.56))


func _check_release(dev: int, delta: float) -> void:
	if _held_binding["type"] == "button":
		if Input.is_joy_button_pressed(dev, int(_held_binding["index"]) as JoyButton):
			return
	else:
		var axis: int = int(_held_binding["axis"])
		var value: float = Input.get_joy_axis(dev, axis as JoyAxis)
		if not _axis_released(value):
			_release_time = 0.0
			return
	_release_time += delta
	if _release_time < 0.12:
		return
	var step: Dictionary = WIZARD_STEPS[_wiz_index]
	if _held_binding["type"] == "button":
		_learned_buttons[int(_held_binding["index"])] = step["prompt"]
	_assign_step(step, _held_binding)
	_waiting_release = false
	_held_binding = {}
	_advance_wizard_step()


func _axis_released(value: float) -> bool:
	if _held_binding["type"] == "axis_full":
		return absf(value - float(_held_binding["rest"])) <= 0.35
	# Some triggers first report zero and reveal their true rest only on release.
	if WIZARD_STEPS[_wiz_index]["key"] in ["r2", "l2"] and value * float(_held_binding["dir"]) < -0.8:
		_held_binding = {"type": "axis_full", "axis": _held_binding["axis"], "rest": signf(value)}
		return true
	return absf(value) <= 0.35


func _assign_step(step: Dictionary, binding: Dictionary) -> void:
	_assign_binding(str(step["key"]), binding)
	if step.has("opposite"):
		var opposite := binding.duplicate()
		opposite["dir"] = -float(binding["dir"])
		_assign_binding(str(step["opposite"]), opposite)


func _assign_binding(key: String, binding: Dictionary) -> void:
	for other in _draft_map:
		var bindings: Array = _draft_map[other]
		for i in range(bindings.size() - 1, -1, -1):
			if GamepadController.bindings_conflict(binding, bindings[i]):
				bindings.remove_at(i)
	_draft_map[key] = [binding]


func start_calibration_wizard() -> void:
	if gm == null or gm.gamepad == null:
		return
	_is_calibrating = true
	_wiz_index = 0
	_learned_buttons.clear()
	_draft_map = gm.gamepad.get_map_copy()
	_waiting_release = false
	_held_binding = {}
	_step_cooldown = 0.25
	_card.visible = false
	_wiz_card.visible = true
	_show_wizard_step()


func _show_wizard_step() -> void:
	_pending_trigger = {}
	var step: Dictionary = WIZARD_STEPS[_wiz_index]
	_lbl_wiz_step.text = "PS3 CONTROLLER SETUP  —  STEP %d / %d" % [_wiz_index + 1, WIZARD_STEPS.size()]
	_reset_axis_holds()
	_reset_buttons(gm.gamepad.get_active_pad())
	_lbl_wiz_prompt.text = "Press and hold\n%s" % str(step["prompt"])
	_lbl_wiz_desc.text = "Your Layout • %s" % str(step["desc"])
	var pad_name := gm.gamepad.device_name
	_lbl_wiz_status.text = "Listening on %s" % (pad_name if pad_name != "" else "controller")
	_lbl_wiz_status.add_theme_color_override("font_color", Color(0.86, 0.90, 0.94))


func _advance_wizard_step() -> void:
	_wiz_index += 1
	if _wiz_index >= WIZARD_STEPS.size():
		gm.gamepad.apply_custom_map(_draft_map, true)
		_is_calibrating = false
		_wiz_card.visible = false
		_card.visible = true
		_refresh_info()
		gm._show_toast("PS3 buttons saved — " + gm.gamepad.get_layout_name())
		if _first_btn:
			_first_btn.grab_focus()
		return
	_show_wizard_step()


func _cancel_wizard() -> void:
	_is_calibrating = false
	_waiting_release = false
	_held_binding = {}
	if _wiz_card:
		_wiz_card.visible = false
	if _card:
		_card.visible = true
	_refresh_info()
	if _first_btn:
		_first_btn.grab_focus()


func _build_ui() -> void:
	_panel = CenterContainer.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.visible = false
	add_child(_panel)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(940, 504)
	_card.add_theme_stylebox_override("panel", HUDController._make_panel_style(Color(0.06, 0.08, 0.12, 0.95), Color(0.84, 0.14, 0.16, 0.95)))
	_panel.add_child(_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_card.add_child(vb)

	_lbl_title = Label.new()
	_lbl_title.text = "RALLY OF LEBANON — ZANE"
	_lbl_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_title.add_theme_font_size_override("font_size", 21)
	_lbl_title.add_theme_color_override("font_color", Color.WHITE)
	vb.add_child(_lbl_title)

	_lbl_info = Label.new()
	_lbl_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_info.add_theme_font_size_override("font_size", 12)
	_lbl_info.add_theme_color_override("font_color", Color(0.82, 0.85, 0.88))
	vb.add_child(_lbl_info)

	_lbl_pad_live = Label.new()
	_lbl_pad_live.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_pad_live.add_theme_font_size_override("font_size", 12)
	_lbl_pad_live.add_theme_color_override("font_color", Color(0.98, 0.88, 0.45))
	vb.add_child(_lbl_pad_live)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	vb.add_child(columns)
	vb = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(vb)
	_buttons.clear()
	_first_btn = _add_btn(vb, "Resume Driving", func(): toggle_pause())
	_btn_update = _add_btn(vb, "Check for Cloud Updates", func():
		if gm and gm.updater:
			gm.updater.trigger_menu_action()
	)
	var btn_map: Button = _add_btn(vb, "Map / Fix PS3 Controller Buttons (30s)", func():
		start_calibration_wizard()
	)
	btn_map.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
	_btn_layout = _add_btn(vb, "Controller Layout", func():
		gm.cycle_controller_layout()
		_refresh_info()
	)
	_btn_car = _add_btn(vb, "Test car", func():
		_pending_car = (_pending_car + 1) % CarSpec.CAR_COUNT
		_refresh_info()
	)
	_add_btn(vb, "Restart SS1 — Zane Village Sprint", func():
		gm.select_car(_pending_car)
		gm.start_rally_stage(true)
		toggle_pause()
	)
	_add_btn(vb, "Switch to Free Roam (All Zane Roads)", func():
		gm.start_free_roam(_pending_car)
		toggle_pause()
	)
	var circuit_btn := _add_btn(vb, "Test Circuit  •  Cedar Field", func():
		gm.start_airfield(_pending_car)
		toggle_pause()
	)
	circuit_btn.add_theme_color_override("font_color", Color(0.40, 0.90, 0.87))
	_btn_bumps = _add_btn(vb, "Bump Test  •  Cedar Field", func():
		gm.start_airfield(_pending_car, true)
		toggle_pause()
	)
	_btn_bumps.add_theme_color_override("font_color", Color(0.40, 0.90, 0.87))
	_btn_slalom = _add_btn(vb, "Slalom  •  600 ft", func():
		gm.start_airfield(_pending_car, false, DrivingTrial.Kind.SLALOM)
		toggle_pause()
	)
	_btn_lane = _add_btn(vb, "Double Lane Change", func():
		gm.start_airfield(_pending_car, false, DrivingTrial.Kind.LANE_CHANGE)
		toggle_pause()
	)
	for button in [_btn_slalom, _btn_lane]:
		button.add_theme_color_override("font_color", Color(0.40, 0.90, 0.87))
	benchmark_button = _add_btn(vb, "Auto Benchmark  •  60 s  •  Restarts run", gm.start_benchmark)
	benchmark_button.add_theme_color_override("font_color", Color("66e6de"))
	vb = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(vb)
	_split = _buttons.size()
	_btn_air = _add_btn(vb, "Test conditions", func():
		gm.climate = (gm.climate + 1) % GameManager.AIR.size()
		_refresh_info()
	)
	_btn_line = _add_btn(vb, "Adaptive racing line", func():
		gm.line_enabled = not gm.line_enabled
		_refresh_info()
	)
	_btn_half = _add_btn(vb, "Hold L2 or R2 halfway, then press here", func():
		_btn_half.text = gm.gamepad.set_pedal_midpoint()
		_half_notice = 3.0
	)
	_add_btn(vb, "Reset L2 and R2 to linear", func():
		_btn_half.text = gm.gamepad.set_pedal_midpoint(true)
		_half_notice = 3.0
	)
	_add_btn(vb, "Cycle Time of Day (Morning / Sunset / Night)", func():
		gm.cycle_time_of_day()
		_refresh_info()
	)
	_btn_quality = _add_btn(vb, "Graphics quality", func():
		gm.cycle_quality()
		_refresh_info()
	)
	_btn_limit = _add_btn(vb, "Frame limit", func():
		# Optional display limit only. Leave VSync and physics untouched.
		Engine.max_fps = 0 if Engine.max_fps == 60 else 60
		_refresh_info()
	)
	var args := OS.get_cmdline_args()
	_btn_limit.disabled = "--fixed-fps" in args or "--max-fps" in args or Engine.max_fps not in [0, 60]
	_btn_fps = _add_btn(vb, "Show FPS", func():
		gm.hud.fps_enabled = not gm.hud.fps_enabled
		_refresh_info()
	)
	_add_btn(vb, "Toggle Gearbox (Auto / Manual)", func():
		gm.vehicle.auto_transmission = not gm.vehicle.auto_transmission
		_refresh_info()
	)
	_btn_traction = _add_btn(vb, "Traction Control", func():
		gm.vehicle.traction_control = not gm.vehicle.traction_control
		_refresh_info()
	)
	_btn_wear = _add_btn(vb, "Tire Wear", func():
		gm.toggle_tire_wear()
		_refresh_info()
	)
	_btn_vib = _add_btn(vb, "Controller Vibration  •  MEDIUM  ›", func():
		gm.cycle_vibration_level()
		_refresh_info()
	)
	_btn_audio = _add_btn(vb, "Audio Volume  •  100%  (V Mute)  ›", func():
		gm.cycle_audio_volume()
		_refresh_info()
	)
	benchmark_result = Label.new()
	benchmark_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	benchmark_result.add_theme_font_size_override("font_size", 14)
	benchmark_result.add_theme_color_override("font_color", Color("66e6de"))
	benchmark_result.hide()
	columns.get_parent().add_child(benchmark_result)
	var help := Label.new()
	help.text = "D-pad   Navigate     •     ×   Choose     •     Start   Resume     •     Select a test to apply car and air temperature"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 13)
	help.add_theme_color_override("font_color", Color("9cb4cb"))
	columns.get_parent().add_child(help)

	# --- PS3 Button Mapper Wizard Card ---
	_wiz_card = PanelContainer.new()
	_wiz_card.custom_minimum_size = Vector2(520, 290)
	_wiz_card.visible = false
	_wiz_card.add_theme_stylebox_override("panel", HUDController._make_panel_style(Color(0.05, 0.08, 0.14, 0.97), Color(1.0, 0.80, 0.22, 0.95)))
	_panel.add_child(_wiz_card)

	var wvb := VBoxContainer.new()
	wvb.alignment = BoxContainer.ALIGNMENT_CENTER
	wvb.add_theme_constant_override("separation", 14)
	_wiz_card.add_child(wvb)

	_lbl_wiz_step = Label.new()
	_lbl_wiz_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_wiz_step.add_theme_font_size_override("font_size", 13)
	_lbl_wiz_step.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28))
	wvb.add_child(_lbl_wiz_step)

	_lbl_wiz_prompt = Label.new()
	_lbl_wiz_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_wiz_prompt.add_theme_font_size_override("font_size", 32)
	_lbl_wiz_prompt.add_theme_color_override("font_color", Color.WHITE)
	wvb.add_child(_lbl_wiz_prompt)

	_lbl_wiz_desc = Label.new()
	_lbl_wiz_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_wiz_desc.add_theme_font_size_override("font_size", 16)
	_lbl_wiz_desc.add_theme_color_override("font_color", Color(0.75, 0.92, 1.0))
	wvb.add_child(_lbl_wiz_desc)

	_lbl_wiz_status = Label.new()
	_lbl_wiz_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_wiz_status.add_theme_font_size_override("font_size", 14)
	_lbl_wiz_status.add_theme_color_override("font_color", Color(0.86, 0.90, 0.94))
	wvb.add_child(_lbl_wiz_status)

	var help_lbl := Label.new()
	help_lbl.text = "Tab: Skip Step   •   Backspace: Reset to Auto   •   Esc: Cancel"
	help_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_lbl.add_theme_font_size_override("font_size", 12)
	help_lbl.add_theme_color_override("font_color", Color(0.68, 0.72, 0.78))
	wvb.add_child(help_lbl)


func _add_btn(parent: Node, label: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(440, 32)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(cb)
	parent.add_child(b)
	_buttons.append(b)
	return b


func _refresh_info() -> void:
	if gm == null:
		return
	var ver: String = gm.updater.local_version if gm.updater else "v0.20.1"
	if _lbl_title:
		var location := "CEDAR FIELD" if gm.mode == GameManager.Mode.AIRFIELD else "ZANE"
		_lbl_title.text = "RALLY OF LEBANON — %s (%s)" % [location, ver]
	var car := CarSpec.create_for_index(_pending_car)
	_btn_line.text = "Adaptive racing line  •  " + ("ON" if gm.line_enabled else "OFF")
	_btn_air.text = "Next test  •  Air %d°C   /   Road %d°C  ›" % [GameManager.AIR[gm.climate], GameManager.ROAD[gm.climate]]
	_btn_traction.text = "Traction Control  •  " + ("ON" if gm.vehicle.traction_control else "OFF")
	_btn_wear.text = "Tire Wear  •  " + ("ON" if gm.vehicle.tire_wear_enabled else "OFF")
	_btn_quality.text = "Graphics quality  •  %s  ›" % GameManager.QUALITY_NAMES[gm.quality_level]
	_btn_limit.text = "60 FPS limit  •  " + ("ON" if Engine.max_fps == 60 else "OFF")
	_btn_fps.text = "Show FPS  •  " + ("ON" if gm.hud.fps_enabled else "OFF")
	if _btn_limit.disabled:
		_btn_limit.text = "Frame limit  •  Managed by test"
	_btn_car.text = "Test car: %s • %s  ›" % [car.short_name, car.drivetrain]
	if _pending_car != gm.active_car_index:
		_btn_car.text += "  (Choose a mode below)"
	_lbl_info.text = "GFX: %s  •  Time: %s  •  Box: %s  •  Audio: %s" % [
		GameManager.QUALITY_NAMES[gm.quality_level],
		SkyAndLighting.PRESET_NAMES[gm.sky.preset_index],
		"AUTO" if gm.vehicle.auto_transmission else "MANUAL",
		gm.audio_sys.get_volume_label() if gm.audio_sys else "100%",
	]
	if _lbl_pad_live and gm.gamepad:
		var pad_name: String = gm.gamepad.device_name if (gm.gamepad.is_connected_pad() and gm.gamepad.device_name != "") else ("PS3 Pad" if gm.gamepad.is_connected_pad() else "No Pad Detected")
		var mode_tag: String = "Custom Map" if gm.gamepad.has_custom_map else gm.gamepad.profile_name
		_last_info_text = "Pad: %s [%s]  •  Last Input: %s" % [pad_name, mode_tag, gm.gamepad.last_detected_label]
		_lbl_pad_live.text = _last_info_text
	if _btn_update and gm.updater:
		_btn_update.text = gm.updater.button_label
		if gm.updater.update_available:
			_btn_update.add_theme_color_override("font_color", Color(0.42, 1.0, 0.56))
		else:
			_btn_update.remove_theme_color_override("font_color")
	if _btn_layout and gm.gamepad:
		_btn_layout.text = "Layout  •  %s" % gm.gamepad.get_layout_name().replace("Your Layout (L-Stick Steer / R-Stick Camera / R2 Gas / L2 Brake)", "Left steer / Right camera / R2 gas / L2 brake")
	if _btn_vib and gm.gamepad:
		_btn_vib.text = "Controller Vibration  •  %s  ›" % gm.gamepad.get_vibration_label()
	if _btn_audio and gm.audio_sys:
		_btn_audio.text = "Audio Volume  •  %s  (V Mute)  ›" % gm.audio_sys.get_volume_label()
