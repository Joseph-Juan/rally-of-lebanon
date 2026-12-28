class_name MenuOverlay
extends CanvasLayer

## Clean pause/mode overlay (Esc or PS3 Start) navigable by both mouse and PS3 D-pad / Left Stick + ×.

var gm: GameManager
var _panel: CenterContainer
var _lbl_title: Label
var _lbl_info: Label
var _first_btn: Button
var _btn_update: Button
var _btn_layout: Button
var _btn_vib: Button
var _is_open: bool = false


func is_open() -> bool:
	return _is_open


func bind(p_gm: GameManager) -> void:
	gm = p_gm
	_build_ui()
	if gm and gm.updater:
		gm.updater.status_changed.connect(func(_txt: String, _avail: bool): _refresh_info())
	_refresh_info()


func toggle_pause() -> void:
	_is_open = not _is_open
	_panel.visible = _is_open
	if _is_open:
		_refresh_info()
		if _first_btn:
			_first_btn.grab_focus()
		if gm and gm.gamepad:
			gm.gamepad.stop_vibration()


func _build_ui() -> void:
	_panel = CenterContainer.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.visible = false
	add_child(_panel)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(460, 462)
	card.add_theme_stylebox_override("panel", HUDController._make_panel_style(Color(0.06, 0.08, 0.12, 0.94), Color(0.84, 0.14, 0.16, 0.95)))
	_panel.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	card.add_child(vb)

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

	_first_btn = _add_btn(vb, "Resume Driving", func(): toggle_pause())
	_btn_update = _add_btn(vb, "Check for Cloud Updates", func():
		if gm and gm.updater:
			gm.updater.trigger_menu_action()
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
	_add_btn(vb, "Toggle Gearbox (Auto / Manual Q-E / L1-R1)", func():
		gm.vehicle.auto_transmission = not gm.vehicle.auto_transmission
		_refresh_info()
	)
	_btn_layout = _add_btn(vb, "PS3 Layout: Triggers (R2/L2)", func():
		gm.cycle_controller_layout()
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


func _add_btn(parent: Node, label: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(390, 32)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _refresh_info() -> void:
	if gm == null:
		return
	var ver := gm.updater.local_version if gm.updater else "v0.3"
	if _lbl_title:
		_lbl_title.text = "RALLY OF LEBANON — ZANE (%s)" % ver
	var pad_str := "No Pad"
	if gm.gamepad and gm.gamepad.is_connected_pad():
		pad_str = gm.gamepad.device_name if gm.gamepad.device_name != "" else "PS3 Pad"
	_lbl_info.text = "GFX: %s  •  Time: %s  •  Box: %s  •  Audio: %s  •  %s" % [
		GameManager.QUALITY_NAMES[gm.quality_level],
		SkyAndLighting.PRESET_NAMES[gm.sky.preset_index],
		"AUTO" if gm.vehicle.auto_transmission else "MANUAL",
		"MUTED" if gm.audio_sys.muted else "ON",
		pad_str,
	]
	if _btn_update and gm.updater:
		_btn_update.text = gm.updater.button_label
		if gm.updater.update_available:
			_btn_update.add_theme_color_override("font_color", Color(0.42, 1.0, 0.56))
		else:
			_btn_update.remove_theme_color_override("font_color")
	if _btn_layout and gm.gamepad:
		_btn_layout.text = "PS3 Layout: %s" % gm.gamepad.get_layout_name()
	if _btn_vib and gm.gamepad:
		_btn_vib.text = "Controller Vibration: %s" % ("ON" if gm.gamepad.vibration_enabled else "OFF")
