class_name MenuOverlay
extends CanvasLayer

## Clean pause/mode overlay (Esc) to switch between Rally Mode, Free Roam,
## Time of Day, Graphics Quality, and Auto/Manual Gearbox.

var gm: GameManager
var _panel: CenterContainer
var _lbl_info: Label
var _is_open: bool = false


func bind(p_gm: GameManager) -> void:
	gm = p_gm
	_build_ui()


func toggle_pause() -> void:
	_is_open = not _is_open
	_panel.visible = _is_open
	if _is_open:
		_refresh_info()


func _build_ui() -> void:
	_panel = CenterContainer.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.visible = false
	add_child(_panel)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(440, 340)
	card.add_theme_stylebox_override("panel", HUDController._make_panel_style(Color(0.06, 0.08, 0.12, 0.94), Color(0.84, 0.14, 0.16, 0.95)))
	_panel.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)

	var title := Label.new()
	title.text = "RALLY OF LEBANON — ZANE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color.WHITE)
	vb.add_child(title)

	_lbl_info = Label.new()
	_lbl_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_info.add_theme_font_size_override("font_size", 13)
	_lbl_info.add_theme_color_override("font_color", Color(0.82, 0.85, 0.88))
	vb.add_child(_lbl_info)

	_add_btn(vb, "Resume Driving", func(): toggle_pause())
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
	_add_btn(vb, "Toggle Gearbox (Auto / Manual Q-E)", func():
		gm.vehicle.auto_transmission = not gm.vehicle.auto_transmission
		_refresh_info()
	)
	_add_btn(vb, "Toggle Audio Mute (V)", func():
		gm.audio_sys.toggle_mute()
		_refresh_info()
	)


func _add_btn(parent: Node, label: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(360, 34)
	b.pressed.connect(cb)
	parent.add_child(b)


func _refresh_info() -> void:
	if gm == null:
		return
	_lbl_info.text = "Lancer Evo  •  GFX: %s  •  Time: %s  •  Box: %s  •  Audio: %s" % [
		GameManager.QUALITY_NAMES[gm.quality_level],
		SkyAndLighting.PRESET_NAMES[gm.sky.preset_index],
		"AUTO" if gm.vehicle.auto_transmission else "MANUAL",
		"MUTED" if gm.audio_sys.muted else "ON",
	]
