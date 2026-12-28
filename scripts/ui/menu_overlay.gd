class_name MenuOverlay
extends CanvasLayer

## Clean pause/mode overlay (Esc or PS3 Start) navigable by mouse and PS3 D-pad + ×.
## Includes a 15-second "Map / Fix PS3 Controller Buttons" wizard so any Windows PS3
## DirectInput/USB driver maps cleanly to Gran Turismo 6 controls.

const WIZARD_STEPS: Array[Dictionary] = [
	{"key": "cross", "prompt": "×  (Cross)", "desc": "GT6 Accelerate"},
	{"key": "square", "prompt": "□  (Square)", "desc": "GT6 Brake"},
	{"key": "circle", "prompt": "○  (Circle)", "desc": "GT6 Handbrake"},
	{"key": "triangle", "prompt": "△  (Triangle)", "desc": "GT6 Reverse"},
	{"key": "l1", "prompt": "L1", "desc": "GT6 Rear View (Look Back)"},
	{"key": "r1", "prompt": "R1", "desc": "GT6 High / Low Headlight Beams"},
	{"key": "l2", "prompt": "L2", "desc": "GT6 Shift Down (or Trigger Brake)"},
	{"key": "r2", "prompt": "R2", "desc": "GT6 Shift Up (or Trigger Gas)"},
	{"key": "select", "prompt": "SELECT", "desc": "GT6 Change View (Hold = Reset Car)"},
	{"key": "start", "prompt": "START", "desc": "Pause Menu"},
	{"key": "steer_left", "prompt": "LEFT STICK — Push LEFT", "desc": "Analog Steering (auto-maps Left & Right)"},
	{"key": "dpad_left", "prompt": "D-PAD LEFT", "desc": "Directional Steer Left"},
	{"key": "dpad_right", "prompt": "D-PAD RIGHT", "desc": "Directional Steer Right"},
]

var gm: GameManager
var _panel: CenterContainer
var _card: PanelContainer
var _lbl_title: Label
var _lbl_info: Label
var _lbl_pad_live: Label
var _buttons: Array[Button] = []
var _first_btn: Button
var _btn_update: Button
var _btn_layout: Button
var _btn_vib: Button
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
var _rest_axes: Dictionary = {}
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
	_panel.visible = _is_open
	if _is_open:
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
	if up:
		var next_i: int = (idx - 1 + _buttons.size()) % _buttons.size() if idx >= 0 else 0
		_buttons[next_i].grab_focus()
	elif down:
		var next_i2: int = (idx + 1) % _buttons.size() if idx >= 0 else 0
		_buttons[next_i2].grab_focus()
	elif accept:
		if idx >= 0:
			_buttons[idx].emit_signal("pressed")
		elif _first_btn:
			_first_btn.grab_focus()


func _process(delta: float) -> void:
	if not _is_open or gm == null:
		return

	if _is_calibrating:
		if _step_cooldown > 0.0:
			_step_cooldown = maxf(0.0, _step_cooldown - delta)
		if _waiting_release and not _is_binding_still_held(_held_binding) and _step_cooldown <= 0.0:
			_waiting_release = false
			_held_binding = {}
			_advance_wizard_step()
		return

	if gm.gamepad and _lbl_pad_live:
		var pad_name: String = gm.gamepad.device_name if (gm.gamepad.is_connected_pad() and gm.gamepad.device_name != "") else ("PS3 Pad" if gm.gamepad.is_connected_pad() else "No Pad Detected")
		var mode_tag: String = "Custom Map" if gm.gamepad.has_custom_map else gm.gamepad.profile_name
		var live_line: String = "Pad: %s [%s]  •  Last Input: %s" % [pad_name, mode_tag, gm.gamepad.last_detected_label]
		if live_line != _last_info_text:
			_last_info_text = live_line
			_lbl_pad_live.text = live_line


func _input(event: InputEvent) -> void:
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

	if _waiting_release or _step_cooldown > 0.0:
		return

	var captured: Dictionary = GamepadController.capture_binding_from_event(event, _rest_axes)
	if captured.is_empty():
		return

	var step: Dictionary = WIZARD_STEPS[_wiz_index]
	var logical_key: String = str(step["key"])
	_draft_map[logical_key] = [captured]

	# Auto-derive steer_right opposite to steer_left axis
	if logical_key == "steer_left" and str(captured.get("type", "")) == "axis":
		_draft_map["steer_right"] = [{
			"type": "axis",
			"axis": int(captured.get("axis", 0)),
			"dir": -float(captured.get("dir", -1.0)),
		}]

	_held_binding = captured
	_waiting_release = true
	_step_cooldown = 0.22
	_lbl_wiz_status.text = "Captured %s — release button to continue..." % GamepadController.format_binding(captured)
	_lbl_wiz_status.add_theme_color_override("font_color", Color(0.42, 1.0, 0.56))
	get_viewport().set_input_as_handled()


func _is_binding_still_held(b: Dictionary) -> bool:
	if b.is_empty():
		return false
	var pads: PackedInt32Array = Input.get_connected_joypads()
	if pads.is_empty():
		return false
	var dev: int = gm.gamepad.active_device if (gm.gamepad.active_device >= 0 and pads.has(gm.gamepad.active_device)) else pads[0]
	var t: String = str(b.get("type", ""))
	if t == "button":
		var bidx: int = int(b.get("index", -1))
		return bidx >= 0 and Input.is_joy_button_pressed(dev, bidx as JoyButton)
	elif t == "axis" or t == "axis_full":
		var ax_id: int = int(b.get("axis", -1))
		if ax_id < 0:
			return false
		var rest: float = float(_rest_axes.get(ax_id, 0.0))
		var curr: float = Input.get_joy_axis(dev, ax_id as JoyAxis)
		return absf(curr - rest) > 0.35
	return false


func start_calibration_wizard() -> void:
	if gm == null or gm.gamepad == null:
		return
	_is_calibrating = true
	_wiz_index = 0
	_draft_map = gm.gamepad.get_map_copy()
	_rest_axes = gm.gamepad.sample_rest_axes()
	_waiting_release = false
	_held_binding = {}
	_step_cooldown = 0.25
	_card.visible = false
	_wiz_card.visible = true
	_show_wizard_step()


func _show_wizard_step() -> void:
	var step: Dictionary = WIZARD_STEPS[_wiz_index]
	_lbl_wiz_step.text = "PS3 CONTROLLER SETUP  —  STEP %d / %d" % [_wiz_index + 1, WIZARD_STEPS.size()]
	_lbl_wiz_prompt.text = "Press  %s" % str(step["prompt"])
	_lbl_wiz_desc.text = str(step["desc"])
	_lbl_wiz_status.text = "Waiting for controller input..."
	_lbl_wiz_status.add_theme_color_override("font_color", Color(0.86, 0.90, 0.94))


func _advance_wizard_step() -> void:
	_wiz_index += 1
	if _wiz_index >= WIZARD_STEPS.size():
		gm.gamepad.apply_custom_map(_draft_map, true)
		_is_calibrating = false
		_wiz_card.visible = false
		_card.visible = true
		_refresh_info()
		gm._show_toast("PS3 Buttons Saved! Gran Turismo 6 Controls Active")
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
	_card.custom_minimum_size = Vector2(510, 520)
	_card.add_theme_stylebox_override("panel", HUDController._make_panel_style(Color(0.06, 0.08, 0.12, 0.95), Color(0.84, 0.14, 0.16, 0.95)))
	_panel.add_child(_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 7)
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

	_buttons.clear()
	_first_btn = _add_btn(vb, "Resume Driving", func(): toggle_pause())
	_btn_update = _add_btn(vb, "Check for Cloud Updates", func():
		if gm and gm.updater:
			gm.updater.trigger_menu_action()
	)
	var btn_map: Button = _add_btn(vb, "Map / Fix PS3 Controller Buttons (15s)", func():
		start_calibration_wizard()
	)
	btn_map.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
	_btn_layout = _add_btn(vb, "GT6 Preset: Default (×/□ Gas/Brake)", func():
		gm.cycle_controller_layout()
		_refresh_info()
	)
	_add_btn(vb, "Restart SS1 — Zane Village Sprint", func():
		gm.start_rally_stage(true)
		toggle_pause()
	)
	_add_btn(vb, "Switch to Free Roam (All Zane Roads)", func():
		gm.start_free_roam()
		toggle_pause()
	)
	_add_btn(vb, "Cycle Time of Day (Morning / Sunset / Night)", func():
		gm.cycle_time_of_day()
		_refresh_info()
	)
	_add_btn(vb, "Cycle Graphics Quality (Low / Med / High)", func():
		gm.cycle_quality()
		_refresh_info()
	)
	_add_btn(vb, "Toggle Gearbox (Auto / Manual)", func():
		gm.vehicle.auto_transmission = not gm.vehicle.auto_transmission
		_refresh_info()
	)
	_btn_vib = _add_btn(vb, "Controller Vibration: ON", func():
		gm.toggle_vibration()
		_refresh_info()
	)
	_add_btn(vb, "Toggle Audio Mute (V / L3)", func():
		gm.audio_sys.toggle_mute()
		_refresh_info()
	)

	# --- 15-Second PS3 Button Mapper Wizard Card ---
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
	var ver: String = gm.updater.local_version if gm.updater else "v0.4"
	if _lbl_title:
		_lbl_title.text = "RALLY OF LEBANON — ZANE (%s)" % ver
	_lbl_info.text = "GFX: %s  •  Time: %s  •  Box: %s  •  Audio: %s" % [
		GameManager.QUALITY_NAMES[gm.quality_level],
		SkyAndLighting.PRESET_NAMES[gm.sky.preset_index],
		"AUTO" if gm.vehicle.auto_transmission else "MANUAL",
		"MUTED" if gm.audio_sys.muted else "ON",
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
		_btn_layout.text = "GT6 Preset: %s" % gm.gamepad.get_layout_name()
	if _btn_vib and gm.gamepad:
		_btn_vib.text = "Controller Vibration: %s" % ("ON" if gm.gamepad.vibration_enabled else "OFF")
