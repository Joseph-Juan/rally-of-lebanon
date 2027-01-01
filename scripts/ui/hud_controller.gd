class_name HUDController
extends CanvasLayer

## Motorsport-grade Rally of Lebanon HUD:
##  - Bottom-right: crisp Speedometer, Gear, RPM arc bar, Turbo Boost bar (bar)
##  - Top-center: SS1 timer / Free Roam badge, 3-2-1 countdown, Co-driver Pacenote banner
##  - Top-left: Real-world OSM live minimap showing SS1 route, Zane Square, and Evo 8 heading
##  - F3 Telemetry overlay: Surface, Slip, G-force, Elevation ASL, FPS, Graphics quality

var gm: GameManager
var vehicle: RallyVehicle
var world: ZanWorldBuilder
var pacenotes: PacenoteSystem

var _show_telemetry: bool = false
var _hud_root: Control
var _lbl_speed: Label
var _unit_label: Label
var _lbl_gear: Label
var _lbl_rpm: Label
var _lbl_boost: Label
var _lbl_timer: Label
var _lbl_progress: Label
var _lbl_pacenote: Label
var _pacenote_panel: PanelContainer
var _lbl_countdown: Label
var _lbl_toast: Label
var _lbl_telemetry: Label
var _fps_panel: PanelContainer
var _lbl_fps: Label
var fps_enabled := true
var _last_fps := -1
var _lbl_hint: Label
var _rpm_bar: ColorRect
var _boost_bar: ColorRect
var _minimap: Control
var _test_panel: PanelContainer
var _test_readout: Label
var _wheel_table: WheelTable
var _guide_label: Label
var _top_box: VBoxContainer


func bind(p_gm: GameManager, p_veh: RallyVehicle, p_world: ZanWorldBuilder, p_notes: PacenoteSystem) -> void:
	gm = p_gm
	vehicle = p_veh
	world = p_world
	pacenotes = p_notes
	_build_ui()


func toggle_telemetry() -> void:
	_show_telemetry = not _show_telemetry
	if _lbl_telemetry:
		_lbl_telemetry.visible = _show_telemetry


func _build_ui() -> void:
	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# --- Top-Left: Live Real OSM Minimap ---
	var map_panel := PanelContainer.new()
	map_panel.position = Vector2(18, 18)
	map_panel.custom_minimum_size = Vector2(190, 190)
	map_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.08, 0.11, 0.72), Color(0.84, 0.14, 0.16, 0.75)))
	_hud_root.add_child(map_panel)

	_minimap = MinimapCanvas.new()
	_minimap.clip_contents = true
	_minimap.custom_minimum_size = Vector2(180, 180)
	(_minimap as MinimapCanvas).world = world
	(_minimap as MinimapCanvas).vehicle = vehicle
	(_minimap as MinimapCanvas).gm = gm
	map_panel.add_child(_minimap)

	_test_panel = PanelContainer.new()
	_test_panel.position = Vector2(18, 224)
	_test_panel.custom_minimum_size.x = 276
	_test_panel.add_theme_stylebox_override("panel", _make_panel_style(Color("101a25dc"), Color("38cbbd")))
	_hud_root.add_child(_test_panel)
	_test_readout = Label.new()
	_test_readout.add_theme_font_size_override("font_size", 14)
	_test_readout.add_theme_color_override("font_color", Color("dbfffa"))
	var test_box := VBoxContainer.new()
	_test_panel.add_child(test_box)
	test_box.add_child(_test_readout)
	_wheel_table = WheelTable.new()
	_wheel_table.car = vehicle
	_wheel_table.custom_minimum_size = Vector2(272, 214)
	test_box.add_child(_wheel_table)
	_test_panel.hide()

	# --- Top-Center: Stage Header + Timer ---
	var top_box := VBoxContainer.new()
	_top_box = top_box
	top_box.anchor_left = 0.5
	top_box.anchor_right = 0.5
	top_box.offset_left = -220
	top_box.offset_right = 220
	top_box.offset_top = 16
	top_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_hud_root.add_child(top_box)

	var timer_panel := PanelContainer.new()
	timer_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.08, 0.11, 0.78), Color(0.92, 0.92, 0.90, 0.25)))
	top_box.add_child(timer_panel)

	var t_vbox := VBoxContainer.new()
	t_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	timer_panel.add_child(t_vbox)

	_lbl_timer = Label.new()
	_lbl_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_timer.add_theme_font_size_override("font_size", 24)
	_lbl_timer.add_theme_color_override("font_color", Color(0.98, 0.98, 0.96))
	t_vbox.add_child(_lbl_timer)

	_lbl_progress = Label.new()
	_lbl_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_progress.add_theme_font_size_override("font_size", 13)
	_lbl_progress.add_theme_color_override("font_color", Color(0.84, 0.87, 0.90))
	t_vbox.add_child(_lbl_progress)
	_guide_label = Label.new()
	_guide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guide_label.add_theme_font_size_override("font_size", 17)
	t_vbox.add_child(_guide_label)

	# Co-driver Pacenote Callout Banner
	_pacenote_panel = PanelContainer.new()
	_pacenote_panel.visible = false
	_pacenote_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.84, 0.12, 0.14, 0.90), Color(1, 1, 1, 0.85)))
	top_box.add_child(_pacenote_panel)

	_lbl_pacenote = Label.new()
	_lbl_pacenote.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_pacenote.add_theme_font_size_override("font_size", 20)
	_lbl_pacenote.add_theme_color_override("font_color", Color.WHITE)
	_pacenote_panel.add_child(_lbl_pacenote)

	# Center Big Countdown / Toast
	_lbl_countdown = Label.new()
	_lbl_countdown.anchor_left = 0.5; _lbl_countdown.anchor_right = 0.5
	_lbl_countdown.anchor_top = 0.36; _lbl_countdown.anchor_bottom = 0.36
	_lbl_countdown.offset_left = -160; _lbl_countdown.offset_right = 160
	_lbl_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_countdown.add_theme_font_size_override("font_size", 68)
	_lbl_countdown.add_theme_color_override("font_color", Color(1.0, 0.90, 0.25))
	_hud_root.add_child(_lbl_countdown)

	_lbl_toast = Label.new()
	_lbl_toast.anchor_left = 0.5; _lbl_toast.anchor_right = 0.5
	_lbl_toast.anchor_top = 0.24; _lbl_toast.anchor_bottom = 0.24
	_lbl_toast.offset_left = -300; _lbl_toast.offset_right = 300
	_lbl_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_toast.add_theme_font_size_override("font_size", 17)
	_lbl_toast.add_theme_color_override("font_color", Color(1.0, 0.95, 0.74))
	_lbl_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_lbl_toast.add_theme_constant_override("shadow_offset_x", 1)
	_lbl_toast.add_theme_constant_override("shadow_offset_y", 2)
	_hud_root.add_child(_lbl_toast)

	# --- Bottom-Left: Controls Hint & Optional F3 Telemetry ---
	var hint_panel := PanelContainer.new()
	hint_panel.anchor_top = 1.0; hint_panel.anchor_bottom = 1.0
	hint_panel.offset_left = 14; hint_panel.offset_top = -42
	hint_panel.offset_right = 990; hint_panel.offset_bottom = -10
	hint_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.07, 0.10, 0.72), Color(1, 1, 1, 0.16)))
	_hud_root.add_child(hint_panel)

	_lbl_hint = Label.new()
	_lbl_hint.add_theme_font_size_override("font_size", 12)
	_lbl_hint.add_theme_color_override("font_color", Color(0.95, 0.95, 0.93, 0.95))
	_lbl_hint.text = "WASD Drive  •  Space E-Brake  •  C Cam  •  B Look Back  •  H Lights  •  T Time  •  V Mute  •  M Mode  •  R Reset  •  Esc Menu"
	hint_panel.add_child(_lbl_hint)

	_fps_panel = PanelContainer.new()
	_fps_panel.anchor_left = 1.0
	_fps_panel.anchor_right = 1.0
	_fps_panel.offset_left = -126
	_fps_panel.offset_right = -18
	_fps_panel.offset_top = 18
	_fps_panel.add_theme_stylebox_override("panel", _make_panel_style(Color("101a25dc"), Color("38cbbd")))
	_hud_root.add_child(_fps_panel)
	_lbl_fps = Label.new()
	_lbl_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_fps.add_theme_font_size_override("font_size", 18)
	_lbl_fps.add_theme_color_override("font_color", Color("85f3df"))
	_fps_panel.add_child(_lbl_fps)

	_lbl_telemetry = Label.new()
	_lbl_telemetry.visible = false
	_lbl_telemetry.anchor_left = 1.0; _lbl_telemetry.anchor_right = 1.0
	_lbl_telemetry.offset_left = -355; _lbl_telemetry.offset_right = -18
	_lbl_telemetry.offset_top = 18; _lbl_telemetry.offset_bottom = 392
	_lbl_telemetry.add_theme_stylebox_override("normal", _make_panel_style(Color("101a25dc"), Color("38cbbd")))
	_lbl_telemetry.add_theme_font_size_override("font_size", 13)
	_lbl_telemetry.add_theme_color_override("font_color", Color(0.75, 0.96, 0.82))
	_hud_root.add_child(_lbl_telemetry)

	# --- Bottom-Right: Tachometer, Speed, Gear & Turbo Boost Cluster ---
	var cluster := PanelContainer.new()
	cluster.anchor_left = 1.0; cluster.anchor_right = 1.0
	cluster.anchor_top = 1.0; cluster.anchor_bottom = 1.0
	cluster.offset_left = -255; cluster.offset_right = -18
	cluster.offset_top = -169; cluster.offset_bottom = -18
	cluster.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.07, 0.10, 0.82), Color(0.84, 0.14, 0.16, 0.85)))
	_hud_root.add_child(cluster)

	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 4)
	cluster.add_child(cv)

	var top_row := HBoxContainer.new()
	cv.add_child(top_row)

	_lbl_gear = Label.new()
	_lbl_gear.custom_minimum_size = Vector2(56, 0)
	_lbl_gear.add_theme_font_size_override("font_size", 42)
	_lbl_gear.add_theme_color_override("font_color", Color(0.96, 0.22, 0.22))
	_lbl_gear.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_row.add_child(_lbl_gear)

	var spd_box := VBoxContainer.new()
	spd_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spd_box)

	_lbl_speed = Label.new()
	_lbl_speed.add_theme_font_size_override("font_size", 38)
	_lbl_speed.add_theme_color_override("font_color", Color.WHITE)
	_lbl_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	spd_box.add_child(_lbl_speed)

	_unit_label = Label.new()
	_unit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_unit_label.add_theme_font_size_override("font_size", 11)
	_unit_label.add_theme_color_override("font_color", Color(0.75, 0.78, 0.82))
	spd_box.add_child(_unit_label)

	# RPM bar
	var rpm_bg := ColorRect.new()
	rpm_bg.color = Color(0.18, 0.20, 0.24)
	rpm_bg.custom_minimum_size = Vector2(215, 11)
	cv.add_child(rpm_bg)
	_rpm_bar = ColorRect.new()
	_rpm_bar.color = Color(0.24, 0.88, 0.45)
	_rpm_bar.size = Vector2(80, 11)
	rpm_bg.add_child(_rpm_bar)

	_lbl_rpm = Label.new()
	_lbl_rpm.add_theme_font_size_override("font_size", 11)
	_lbl_rpm.add_theme_color_override("font_color", Color(0.84, 0.87, 0.90))
	cv.add_child(_lbl_rpm)

	# Boost bar
	var boost_bg := ColorRect.new()
	boost_bg.color = Color(0.18, 0.20, 0.24)
	boost_bg.custom_minimum_size = Vector2(215, 7)
	cv.add_child(boost_bg)
	_boost_bar = ColorRect.new()
	_boost_bar.color = Color(0.25, 0.74, 1.0)
	_boost_bar.size = Vector2(0, 7)
	boost_bg.add_child(_boost_bar)

	_lbl_boost = Label.new()
	_lbl_boost.add_theme_font_size_override("font_size", 11)
	_lbl_boost.add_theme_color_override("font_color", Color(0.60, 0.86, 1.0))
	cv.add_child(_lbl_boost)


func _process(_delta: float) -> void:
	if gm == null or vehicle == null:
		return
	_top_box.visible = not gm.menu.is_open()
	_lbl_telemetry.visible = _show_telemetry and not gm.menu.is_open()
	# F3 includes the same reading. Avoid duplicate counters or a paused value.
	_fps_panel.visible = fps_enabled and not _show_telemetry and not gm.menu.is_open()
	if _fps_panel.visible:
		var fps := Engine.get_frames_per_second()
		if fps != _last_fps:
			_last_fps = fps
			_lbl_fps.text = "%d FPS" % fps

	_lbl_speed.text = "%03d" % int(round(vehicle.speed_kmh))
	_lbl_gear.text = "R" if vehicle.current_gear < 0 else ("N" if vehicle.current_gear == 0 else str(vehicle.current_gear))
	_unit_label.text = "KM/H  •  %s %s" % [vehicle.spec.short_name, vehicle.spec.drivetrain]
	var rpm_frac := clampf(vehicle.engine_rpm / vehicle.spec.redline_rpm, 0.0, 1.0)
	_rpm_bar.size.x = 215.0 * rpm_frac
	_rpm_bar.color = Color(0.95, 0.20, 0.18) if rpm_frac > 0.86 else (Color(0.96, 0.78, 0.18) if rpm_frac > 0.72 else Color(0.24, 0.88, 0.45))
	_lbl_rpm.text = "RPM: %d  (%s)" % [int(vehicle.engine_rpm), "AUTO" if vehicle.auto_transmission else "MAN"]
	for tire in vehicle.tires:
		if tire.abs_relief > 0.005:
			_lbl_rpm.text += "     •     ABS"
			break

	var boost_frac := clampf(vehicle.boost_bar / maxf(vehicle.spec.max_boost_bar, 0.01), 0.0, 1.0)
	_boost_bar.size.x = 215.0 * boost_frac
	_lbl_boost.text = "BOOST: %.2f bar   SURF: %s" % [vehicle.boost_bar, vehicle.primary_surface.to_upper()]

	if vehicle.spec.max_boost_bar == 0.0:
		_lbl_boost.text = "NATURALLY ASPIRATED    %s" % vehicle.primary_surface.to_upper()

	_test_panel.visible = not gm.menu.is_open() and (gm.mode == GameManager.Mode.AIRFIELD or _show_telemetry)
	_test_readout.visible = gm.mode == GameManager.Mode.AIRFIELD
	if _test_panel.visible:
		_wheel_table.queue_redraw()
	var guide := gm.circuit_line if gm.mode == GameManager.Mode.AIRFIELD else gm.stage_line
	_guide_label.visible = guide != null and guide.is_visible_in_tree() and not guide.cue.is_empty()
	if _guide_label.visible:
		_guide_label.text = "%s    •    %d km/h" % [guide.cue, roundi(guide.target_kmh)]
		_guide_label.add_theme_color_override("font_color", Color("ff6066") if guide.cue == "BRAKE" else (Color("ffcf59") if guide.cue == "LIFT" else Color("69e8b6")))
	if gm.mode == GameManager.Mode.AIRFIELD:
		var site := gm.airfield
		_lbl_timer.text = "CEDAR FIELD    %s" % (GameManager.format_time(site.lap) if site.running else "TEST CIRCUIT")
		_lbl_progress.text = "1.74 KM   •   LAST %s   •   BEST %s" % [
			GameManager.format_time(site.last) if site.last else "—",
			GameManager.format_time(site.best) if site.best else "—"]
		var status := "TC ON" if vehicle.traction_control else "TC OFF"
		if site.trial:
			var tr := site.trial
			var pos := vehicle.position - site.position
			var title := "SLALOM" if tr.kind == DrivingTrial.Kind.SLALOM else "LANE CHANGE"
			_lbl_timer.text = "%s    %d / %d" % [title, tr.passed, tr.rows.size()]
			var best_kmh := "%.1f" % site.trial_best if site.trial_best > 0 else "—"
			var entry := "%.1f" % tr.entry_kmh if tr.passed else "—"
			_lbl_progress.text = "ENTRY  %s km/h     •     BEST AVG  %s km/h" % [entry, best_kmh]
			_guide_label.visible = true
			_guide_label.text = tr.instruction(Vector2(pos.x, pos.z))
			_guide_label.add_theme_color_override("font_color", Color("68efda") if tr.failure.is_empty() else Color("ff867d"))
		elif gm.bump_test or site.on_bumps(vehicle.position):
			_lbl_timer.text = "CEDAR FIELD    BUMP TEST"
			_lbl_progress.text = "PEAK   %.2f g vertical     •     %d mm compression" % [vehicle.peak_bump_g, roundi(vehicle.peak_travel_mm)]
		elif site.pad_radius < 90:
			var meter := site.skid
			var best := "%.2f g" % meter.best_g if meter.best_g > 0 else "—"
			_lbl_timer.text = "SKID PAD    •    BEST  %s" % best
			var held := minf(3.0, float(meter.count) / Engine.physics_ticks_per_second)
			_lbl_progress.text = "HOLD THE TEAL RING    •    %.1f / 3 s    •    RADIUS  %.1f m" % [held, site.pad_radius]
		if vehicle.torque_cut > 0.08:
			status = "TC ACTIVE"
		var pressure := gm.gamepad.pressure.available()
		var pedals := gm.gamepad.read_drive_inputs()
		if vehicle.use_external_input:
			pedals = {"throttle": vehicle.ext_throttle, "brake": vehicle.ext_brake}
		_test_readout.text = "0–100    %s    %s\n%s\nGAS   %3d%%     BRAKE   %3d%%\n%s" % [
			"%.2fs" % site.sprint if site.sprint > 0 else "—", status,
			"ANALOG   L2 / R2" if pressure and gm.gamepad.layout != GamepadController.Layout.GT6_DEFAULT else "PEDAL INPUT",
			roundi(pedals.throttle * 100), roundi(pedals.brake * 100), vehicle.grip_status()]
		_test_readout.text += "\n100–0     %s" % ("%.1f m" % gm.braking_m if gm.braking_m > 0 else "—")
		if site.trial:
			_test_readout.text = "%s    •    %+.1f°/s YAW\nGAS   %3d%%     BRAKE   %3d%%\n%s" % [
				status, rad_to_deg(vehicle.angular_velocity.y), roundi(pedals.throttle * 100), roundi(pedals.brake * 100), vehicle.grip_status()]
	elif gm.mode == GameManager.Mode.RALLY:
		_lbl_timer.text = "SS1  %s" % GameManager.format_time(gm.stage_time)
		var pct := clampf(gm.current_dist_m / maxf(1.0, world.ss1_length_m) * 100.0, 0.0, 100.0)
		var best_str := GameManager.format_time(gm.best_time) if gm.best_time > 0.0 else "--:--.--"
		_lbl_progress.text = "ZANE SPRINT  •  %.0f / %.0f m (%d%%)  •  BEST %s" % [gm.current_dist_m, world.ss1_length_m, int(pct), best_str]
	else:
		_lbl_timer.text = "FREE ROAM — ZANE"
		var asl := float(world.tile_meta.get("base_elev_m", 370.0)) + vehicle.global_position.y
		_lbl_progress.text = "BATROUN, LEBANON  •  ALT %.0f m ASL" % asl

	# Co-driver pacenote banner
	if gm.mode == GameManager.Mode.RALLY and not pacenotes.active_note.is_empty():
		_pacenote_panel.visible = true
		_lbl_pacenote.text = "  %s  " % str(pacenotes.active_note.get("text", ""))
		var sev := int(pacenotes.active_note.get("severity", 5))
		var bg := Color(0.86, 0.14, 0.14, 0.92) if sev <= 2 else (Color(0.92, 0.48, 0.10, 0.92) if sev <= 4 else Color(0.10, 0.48, 0.28, 0.90))
		_pacenote_panel.add_theme_stylebox_override("panel", _make_panel_style(bg, Color.WHITE))
	else:
		_pacenote_panel.visible = false

	# Countdown
	if gm.countdown_timer > 0.0:
		_lbl_countdown.visible = true
		_lbl_countdown.text = str(int(ceil(gm.countdown_timer)))
	else:
		_lbl_countdown.visible = false

	# Toast
	if gm.toast_timer > 0.0:
		_lbl_toast.visible = true
		_lbl_toast.text = gm.status_toast
	else:
		_lbl_toast.visible = false

	# Telemetry (F3)
	if _show_telemetry:
		var asl2 := float(world.tile_meta.get("base_elev_m", 370.0)) + vehicle.global_position.y
		var wheel_lines := ""
		var mz_total: float = 0.0
		var wheel_names: Array[String] = ["FL", "FR", "RL", "RR"]
		for wi in 4:
			var wt := vehicle.tires[wi]
			var s_code := "T" if wt.surface == "tarmac" else ("S" if wt.surface == "shoulder" else ("D" if wt.surface == "dirt" else "-"))
			# Convert the patch angle to wheel-relative camber (inward negative).
			var side := -1.0 if wi % 2 == 0 else 1.0
			var cam := "%+.1f°" % (side * rad_to_deg(wt.camber_rad)) if wt.load_n > 0.0 else "AIR"
			mz_total += wt.aligning_mz_nm
			var tread := "%d%%" % roundi(wt.tread_health_pct()) if wt.wear_enabled else "OFF"
			wheel_lines += "%s [%s] %+.1f°  cam %s  %.2fb  %s\n" % [
				wheel_names[wi], s_code, rad_to_deg(wt.slip_angle), cam, wt.pressure_bar, tread
			]
		var flex := vehicle.tire_deflection_m * 1000.0
		var w := vehicle.tires
		var motor := vehicle.motor
		var shift := "SHIFT" if motor.cut_left > 0.0 else ("LAUNCH" if vehicle.launch_held else "")
		_lbl_telemetry.text = (
			"TELEMETRY (F3)\n"
			+ "FPS: %d  |  GFX: %s\n" % [Engine.get_frames_per_second(), GameManager.QUALITY_NAMES[gm.quality_level]]
			+ "Pos: (%.1f, %.1f, %.1f)\n" % [vehicle.global_position.x, vehicle.global_position.y, vehicle.global_position.z]
			+ ("Cedar Field\n" if gm.mode == GameManager.Mode.AIRFIELD else "Elev: %.1f m ASL\n" % asl2)
			+ "Grounded: %d/4  Surf: %s  Mz: %+.0f Nm\n" % [vehicle.wheels_grounded, vehicle.primary_surface, mz_total]
			+ "Slip: %.2f  LatG: %.2f  LonG: %.2f\n" % [vehicle.avg_slip_ratio, vehicle.lateral_g, vehicle.longitudinal_g]
			+ "Engine %+.0f Nm   Turbo %d%%   %s\n" % [motor.engine_nm, roundi(motor.spool * 100), shift]
			+ "Clutch %d%%   %+.0f Nm   Slip %+.0f rpm\n" % [roundi(motor.clutch * 100), motor.clutch_nm, motor.slip_rpm]
			+ "Diff transfer (Nm)  F %+.0f   C %+.0f   R %+.0f\n" % [vehicle.axle_transfer_nm.x, vehicle.centre_transfer_nm, vehicle.axle_transfer_nm.y]
			+ wheel_lines
			+ "Tire flex (mm)  F %.1f / %.1f   R %.1f / %.1f\n" % [flex.x, flex.y, flex.z, flex.w]
			+ "Brake Nm   F %.0f / %.0f   R %.0f / %.0f\n" % [w[0].brake_nm, w[1].brake_nm, w[2].brake_nm, w[3].brake_nm]
			+ "ABS cut %%   F %.0f / %.0f   R %.0f / %.0f\n" % [100*w[0].abs_relief, 100*w[1].abs_relief, 100*w[2].abs_relief, 100*w[3].abs_relief]
			+ "Time: %s" % SkyAndLighting.PRESET_NAMES[gm.sky.preset_index]
		)

	# Dynamic keyboard / PS3 button prompt bar
	if gm.gamepad and (gm.gamepad.using_gamepad or gm.gamepad.is_connected_pad()):
		if gm.gamepad.layout == GamepadController.Layout.YOUR_LAYOUT:
			_lbl_hint.text = "L-Stick Steer • R-Stick Camera • R2 Gas • L2 Brake • □ Handbrake • △ Reverse • ○ Look Back • × View • Hold Select Reset • Start Menu"
		elif gm.gamepad.layout == GamepadController.Layout.GT6_DEFAULT:
			_lbl_hint.text = "GT6: L-Stick/D-Pad Steer • × Gas • □ Brake • ○ E-Brake • △ Rev • L2/R2 Shift • L1 Look Back • R1 Lights • Select View (Hold Reset)"
		elif gm.gamepad.layout == GamepadController.Layout.GT6_TRIGGERS:
			_lbl_hint.text = "GT6 Triggers: L-Stick Steer • R2 Gas • L2 Brake • ×/□ Shift • ○ E-Brake • △ Rev • L1 Look Back • Select View (Hold Reset)"
		else:
			_lbl_hint.text = "GT6 Bumpers: L-Stick Steer • R2 Gas • L2 Brake • L1/R1 Shift • ○ E-Brake • △ Rev • R3 Look Back • Select View (Hold Reset)"
	else:
		_lbl_hint.text = "WASD Drive  •  Space E-Brake  •  C Cam  •  B Look Back  •  H Lights  •  T Time  •  V Mute  •  M Mode  •  R Reset  •  Esc Menu"

	if gm.mode == GameManager.Mode.AIRFIELD:
		_lbl_hint.text = "Left to skid pad   •   Hold Select / R to reset   •   Start / Esc for cars, test conditions and racing line"
		if gm.airfield.trial:
			var hint := "Alternate sides at each cone" if gm.airfield.trial.kind == DrivingTrial.Kind.SLALOM else "Pass between each pair of cones"
			_lbl_hint.text = "%s   •   Finish straight through EXIT   •   Hold Select / R to retry   •   Start / Esc for tests" % hint
		elif gm.bump_test:
			_lbl_hint.text = "Drive straight over the bumps   •   Compare 30 and 60 km/h   •   Hold Select / R to repeat   •   Start / Esc for other tests"
		elif gm.airfield.pad_radius < 90:
			_lbl_hint.text = "Drive around the teal ring at 58–62 m radius   •   Build speed gradually   •   Best sustained cornering over 3 seconds"
	_minimap.queue_redraw()


class WheelTable extends Control:
	var car: RallyVehicle
	const LABEL := Color("a0b9ca")
	const VALUE := Color("ecf5fa")

	func _cell(x: float, y: float, value: String, tint: Color = VALUE) -> void:
		draw_string(ThemeDB.fallback_font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, tint)

	func _draw() -> void:
		if car == null or car.tires.size() != 4:
			return
		draw_line(Vector2(0, 3), Vector2(272, 3), Color("395162"))
		_cell(0, 22, "AIR  %d°C     ROAD  %d°C" % [car.air_c, car.road_c], LABEL)
		_cell(28, 44, "RPM", LABEL)
		_cell(74, 44, "TEMP", LABEL)
		_cell(120, 44, "BAR", LABEL)
		_cell(168, 44, "TREAD", LABEL)
		_cell(220, 44, "SPRING", LABEL)
		for i in 4:
			var wheel := car.tires[i]
			var y := 64 + 22 * i
			var temp: float = wheel.tread_c
			var temp_tint := Color("84caff") if temp < 32.0 else (Color("ff8261") if temp > 90.0 else Color("71eabb"))
			var surf_tint := Color("e5a958") if wheel.surface == "shoulder" else (Color("d4a46a") if wheel.surface == "dirt" else LABEL)
			var opt_bar: float = wheel.cold_pressure_bar + 0.24
			var p_tint := Color("84caff") if wheel.pressure_bar < opt_bar - 0.14 else (Color("ff9e5e") if wheel.pressure_bar > opt_bar + 0.22 else Color("71eabb"))
			var tread_pct: int = roundi(wheel.tread_health_pct())
			var wear_tint := Color("71eabb") if tread_pct >= 90 else (Color("ffd166") if tread_pct >= 70 else Color("ff6b6b"))
			_cell(0, y, ["FL", "FR", "RL", "RR"][i], surf_tint)
			_cell(28, y, str(roundi(wheel.omega * 60.0 / TAU)))
			_cell(74, y, "%d°C" % roundi(temp), temp_tint)
			_cell(120, y, "%.2fb" % wheel.pressure_bar, p_tint)
			_cell(168, y, "%d%%" % tread_pct if wheel.wear_enabled else "OFF", wear_tint if wheel.wear_enabled else LABEL)
			_cell(220, y, "%dmm" % roundi(car.wheel_compression[i] * 1000.0) if wheel.load_n > 0.0 else "AIR")
			draw_rect(Rect2(220, y + 2, 50.0 * car.wheel_compression[i] / car.spec.max_compression, 2), Color("65dfc8"))
		var front_load: float = car.tires[0].load_n + car.tires[1].load_n
		var rear_load: float = car.tires[2].load_n + car.tires[3].load_n
		var total_load: float = front_load + rear_load
		var split := "AIR"
		if total_load > 1.0:
			var f_pct := roundi(100.0 * front_load / total_load)
			split = "F/R %d/%d%%" % [f_pct, 100 - f_pct]
		_cell(0, 158, "SIDE %.2fg  UP %+.2fg  %s" % [absf(car.lateral_g), car.vertical_g, split], LABEL)
		var left: float = car.tires[0].load_n + car.tires[2].load_n
		var right: float = car.tires[1].load_n + car.tires[3].load_n
		if left + right > 1.0:
			var share: float = left / (left + right)
			var pct: int = roundi(100.0 * share)
			_cell(0, 182, "L  %d%%           TIRE LOAD           %d%%  R" % [pct, 100 - pct], VALUE)
			draw_rect(Rect2(0, 188, 270, 6), Color("ffa45b"))
			draw_rect(Rect2(0, 188, 270.0 * share, 6), Color("50daca"))
			draw_line(Vector2(135, 186), Vector2(135, 196), Color.WHITE, 2)


static func _make_panel_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_top = 2
	s.border_width_bottom = 2
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	s.corner_radius_bottom_left = 6
	s.corner_radius_bottom_right = 6
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


class MinimapCanvas extends Control:
	var world: ZanWorldBuilder
	var vehicle: RallyVehicle
	var gm: GameManager
	const MAP_SCALE := 0.088
	var _roads: Array[PackedVector2Array] = []
	var _stage := PackedVector2Array()

	func _cache_roads() -> void:
		# The tile is immutable for the lifetime of this HUD. Only its
		# translation changes as the car moves.
		for road in world.all_roads_xz:
			if road.is_ss1 or road.pts.size() < 2:
				continue
			var points := PackedVector2Array()
			for point: Vector2 in road.pts:
				points.append(point * MAP_SCALE)
			_roads.append(points)
		for p in world.ss1_points:
			_stage.append(Vector2(p.x, p.z) * MAP_SCALE)

	func _draw_trial(tr: DrivingTrial, p: Vector3) -> void:
		# Magnify lateral clearance while previewing the next 90 m.
		var origin := Vector2(size.x * 0.5, size.y - 24)
		var scale_xy := Vector2(9, 1.6)
		for side in [-1, 1]:
			var x: float = origin.x + 7 * side * scale_xy.x
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color("758791"), 2)
		for i in tr.rows.size():
			var row := tr.rows[i]
			var pt := origin + (row - Vector2(0, p.z)) * scale_xy
			var tint := Color("ffc568") if i == tr.passed else Color("f66c38")
			if tr.kind == DrivingTrial.Kind.SLALOM:
				draw_circle(pt, 4, tint)
				if tr.side != 0 and i >= tr.passed:
					var side := tr.side if (i - tr.passed) % 2 == 0 else -tr.side
					draw_circle(pt + Vector2(side * 19, 0), 3, Color("5deacb"))
			else:
				var width := Vector2(DrivingTrial.GATE_HALF * scale_xy.x, 0)
				draw_line(pt - width, pt + width, Color("429e9a"), 2)
				draw_circle(pt - width, 3, tint)
				draw_circle(pt + width, 3, tint)
		var exit_y := origin.y + (tr.rows[-1].y - DrivingTrial.RUNOUT - p.z) * scale_xy.y
		draw_line(Vector2(origin.x - 27, exit_y), Vector2(origin.x + 27, exit_y), Color("5deacb"), 3)
		var car_pt := origin + Vector2(p.x * scale_xy.x, 0)
		draw_circle(car_pt, 5, Color.WHITE)
		draw_line(car_pt, car_pt + Vector2.UP.rotated(-vehicle.rotation.y) * 13, Color.WHITE, 3)
		if p.z - DrivingTrial.START > 90:
			draw_string(ThemeDB.fallback_font, Vector2(47, 28), "RUN-UP", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("5deacb"))

	func _draw() -> void:
		if world == null or vehicle == null:
			return
		var sz := size
		var center := sz * 0.5
		# Draw faint background grid
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.08, 0.11, 0.14, 0.55))

		var car_pos := Vector2(vehicle.global_position.x, vehicle.global_position.z)
		if gm.mode == GameManager.Mode.AIRFIELD:
			if gm.airfield.trial:
				_draw_trial(gm.airfield.trial, vehicle.position - gm.airfield.position)
				return
			var zoom := minf(sz.x / 690.0, sz.y / 760.0)
			var transform2 := Transform2D(Vector2.RIGHT * zoom, Vector2.DOWN * zoom, center)
			var track := transform2 * gm.airfield.route
			var pad := transform2 * TestAirfield.PAD
			draw_polyline(transform2 * gm.airfield.access, Color("57c6bc"), 2.5, true)
			draw_polyline(transform2 * PackedVector2Array([Vector2(7, 216), Vector2(TestAirfield.BUMP_X, 185), Vector2(TestAirfield.BUMP_X, -145)]), Color("ffbe4d"), 2.5, true)
			draw_circle(pad, 90 * zoom, Color("255b63"))
			for radius in [30, 60, 82]:
				draw_arc(pad, radius * zoom, 0, TAU, 60, TestAirfield.RING if radius == 60 else Color("73dbcf"), 1.3, true)
			draw_polyline(track, Color("f25042"), 3.5, true)
			draw_line(track[0] - Vector2(6,0), track[0] + Vector2(6,0), Color.WHITE, 2.5)
			var pt := transform2 * (car_pos - Vector2(TestAirfield.ORIGIN.x, TestAirfield.ORIGIN.z))
			var heading := Vector2(-vehicle.basis.z.x, -vehicle.basis.z.z).normalized()
			draw_circle(pt, 4, Color.WHITE)
			draw_line(pt, pt + heading * 10, Color.WHITE, 2.5, true)
			return
		if _stage.is_empty():
			_cache_roads()
		draw_set_transform(center - car_pos * MAP_SCALE)
		for road in _roads:
			draw_polyline(road, Color(0.55, 0.60, 0.66, 0.55), 1.4)

		# Highlight SS1 Zane Village Sprint in rally red-white
		if _stage.size() >= 2:
			draw_polyline(_stage, Color(0.95, 0.25, 0.22, 0.95), 3.0)

		# Zane village square golden pin (0, 0)
		draw_circle(Vector2.ZERO, 4.0, Color(1.0, 0.85, 0.22))
		draw_set_transform(Vector2.ZERO)

		# Player Evo 8 heading chevron at center
		var fwd := -vehicle.global_transform.basis.z
		var f2 := Vector2(fwd.x, fwd.z).normalized()
		var r2 := Vector2(-f2.y, f2.x)
		var tri := PackedVector2Array([
			center + f2 * 7.5,
			center - f2 * 5.0 + r2 * 4.8,
			center - f2 * 5.0 - r2 * 4.8,
		])
		draw_colored_polygon(tri, Color.WHITE)
		draw_line(center, center + f2 * 10.0, Color(0.95, 0.20, 0.18), 2.0)
