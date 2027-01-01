extends SceneTree

## Headless verification test suite for Rally of Lebanon — Zan (Evo VIII).
## Verifies:
##  1. Scene loads with zero errors & real Zan world data builds correctly.
##  2. Terrain & road normals point upward (+Y).
##  3. Evo VIII spawns grounded on tarmac at SS1 start.
##  4. Full-throttle launch hits > 55 km/h in 4 seconds and stays grounded on road.
##  5. Steering + handbrake rotates the car cleanly and keeps it upright.
##  6. Free Roam toggle, Time-of-Day presets, Graphics Quality presets, and Pacenotes work.

var _stage: int = 0
var _ticks: int = 0
var _gm: GameManager
var _yaw_before_steer: float = 0.0
var _max_speed_kmh: float = 0.0
var _failed: bool = false


func _init() -> void:
	print("=== Starting Headless Simulation Verification ===")
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	if main_scene == null:
		_fail("Failed to load res://scenes/main.tscn")
		quit(1)
		return
	var node := main_scene.instantiate()
	node.tire_wear_path = "user://verify_wear_%d.cfg" % Time.get_ticks_usec()
	root.add_child(node)
	_gm = node as GameManager


func _fail(msg: String) -> void:
	push_error("VERIFY FAIL: " + msg)
	print("FAIL: " + msg)
	_failed = true


func _physics_process(_delta: float) -> bool:
	_ticks += 1
	if _gm == null or _gm.vehicle == null or _gm.world == null:
		if _ticks > 60:
			_fail("GameManager / vehicle / world did not initialize!")
			quit(1)
			return true
		return false

	var v := _gm.vehicle
	var w := _gm.world

	if _stage == 0:
		# Let car settle on SS1 start tarmac for 1 second (120 ticks)
		if _ticks == 2:
			_check_mesh_normals(w.terrain_mesh_inst.mesh, "Terrain")
			_check_zan_tile(w)
			var zr := w.get_node_or_null("ZanRoads")
			if zr and zr.get_child_count() > 0:
				var first_road := zr.get_child(0) as MeshInstance3D
				if first_road:
					_check_mesh_normals(first_road.mesh, "FirstRoadTarmac")
			var is_glb := bool(v.visual_refs.get("is_glb_model", false))
			var piv_cnt: int = (v.visual_refs.get("wheel_pivots", []) as Array).size()
			print("[Vehicle] is_glb_model=%s wheel_pivots=%d" % [is_glb, piv_cnt])
			if not is_glb or piv_cnt != 4:
				_fail("Expected real Lancer Evo GLB with 4 wheel pivots!")
			var shadow := v.find_child("BodyShadow", true, false) as MeshInstance3D
			if not shadow or shadow.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or shadow.mesh.get_surface_count() != 1:
				_fail("Expected one opaque body shadow surface")
			for pivot: Node3D in v.visual_refs.wheel_pivots:
				for mesh: MeshInstance3D in pivot.find_children("*", "MeshInstance3D", true, false):
					if mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
						_fail("A moving wheel was merged into the body shadow")
			print("World loaded: SS1 len=%.1fm, pacenotes=%d, roads=%d" % [w.ss1_length_m, w.ss1_pacenotes.size(), w.all_roads_xz.size()])
			if w.ss1_length_m < 1800.0:
				_fail("SS1 length too short: %.1f" % w.ss1_length_m)
			if w.ss1_pacenotes.size() < 8:
				_fail("Too few pacenotes: %d" % w.ss1_pacenotes.size())
		if _ticks >= 120:
			var road_y: float = float(w.get_nearest_ss1_pose(v.global_position)["pos"].y) - 0.45
			print("[Settle] pos=%s road_y=%.2f grounded=%d/4 surf=%s spd=%.2f km/h" % [v.global_position, road_y, v.wheels_grounded, v.primary_surface, v.speed_kmh])
			if v.wheels_grounded < 3:
				_fail("Car not grounded after settle (%d/4)" % v.wheels_grounded)
			if v.primary_surface != "tarmac":
				_fail("Expected spawn on tarmac, got '%s'" % v.primary_surface)
			if absf(v.global_position.y - road_y) > 1.2:
				_fail("Spawn Y drift too large: car=%.2f road=%.2f" % [v.global_position.y, road_y])
			if v.speed_kmh > 3.0:
				_fail("Car crept unexpectedly at rest: %.2f km/h" % v.speed_kmh)

			# Start Stage 1: Full-throttle launch for 4.0s (480 ticks)
			v.use_external_input = true
			v.ext_throttle = 1.0
			v.ext_brake = 0.0
			v.ext_steer = 0.0
			v.ext_handbrake = false
			_stage = 1
			_ticks = 0

	elif _stage == 1:
		_max_speed_kmh = maxf(_max_speed_kmh, v.speed_kmh)
		if _ticks >= 480:
			var nearest := w.get_nearest_ss1_pose(v.global_position)
			var road_y := float(nearest["pos"].y) - 0.45
			print("[Launch 4s] spd=%.1f km/h (max %.1f) gear=%d rpm=%d boost=%.2f bar grounded=%d/4 surf=%s dist=%.1fm dy=%.2f" % [
				v.speed_kmh, _max_speed_kmh, v.current_gear, int(v.engine_rpm), v.boost_bar, v.wheels_grounded, v.primary_surface, nearest["dist_m"], v.global_position.y - road_y
			])
			if _max_speed_kmh < 55.0:
				_fail("Evo launch too slow! max_speed=%.1f km/h" % _max_speed_kmh)
			if absf(v.global_position.y - road_y) > 2.0:
				_fail("Evo left road vertically during launch (dy=%.2f)" % (v.global_position.y - road_y))
			if v.global_transform.basis.y.y < 0.7:
				_fail("Evo flipped during launch (up.y=%.2f)" % v.global_transform.basis.y.y)

			# Start Stage 2: Steer Left + Handbrake Hairpin Test (1.2s = 144 ticks)
			_yaw_before_steer = v.global_rotation.y
			v.ext_throttle = 0.35
			v.ext_steer = 1.0
			v.ext_handbrake = true
			_stage = 2
			_ticks = 0

	elif _stage == 2:
		if _ticks >= 144:
			var yaw_delta := absf(angle_difference(_yaw_before_steer, v.global_rotation.y))
			print("[Handbrake Turn] yaw_delta=%.1f deg up.y=%.2f slip=%.2f spd=%.1f km/h" % [
				rad_to_deg(yaw_delta), v.global_transform.basis.y.y, v.avg_slip_ratio, v.speed_kmh
			])
			if rad_to_deg(yaw_delta) < 10.0:
				_fail("Handbrake turn rotated too little: %.1f deg" % rad_to_deg(yaw_delta))
			if v.global_transform.basis.y.y < 0.7:
				_fail("Evo flipped during handbrake turn!")

			# Stage 3: Solid Guardrail Barrier Collision Test!
			var gr_runs: Array = w.roads_data["ss1"].get("guardrails", [])
			if gr_runs.is_empty():
				_fail("No guardrails available to test collision!")
				quit(1)
				return true
			var run0: Array = gr_runs[0]
			var mi := mini(2, run0.size() - 2)
			var ga := Vector3(float(run0[mi][0]), float(run0[mi][1]), float(run0[mi][2]))
			var gb := Vector3(float(run0[mi + 1][0]), float(run0[mi + 1][1]), float(run0[mi + 1][2]))
			var gmid := (ga + gb) * 0.5
			# Determine which side of the barrier faces the road (nearest SS1 point)
			var road_pt: Vector3 = w.get_nearest_ss1_pose(gmid)["pos"]
			var toward_road := Vector3(road_pt.x - gmid.x, 0.0, road_pt.z - gmid.z).normalized()
			var spawn_pos := gmid + toward_road * 3.8
			spawn_pos.y = road_pt.y + 0.05
			var into_wall := -toward_road
			var wall_yaw := atan2(-into_wall.x, -into_wall.z)
			set_meta("barrier_mid", gmid)
			set_meta("barrier_road_normal", toward_road)
			v.reset_to_pose(spawn_pos, wall_yaw)
			v.frozen_for_countdown = false
			v.ext_throttle = 1.0
			v.ext_steer = 0.0
			v.ext_handbrake = false
			_stage = 3
			_ticks = 0

	elif _stage == 3:
		if _ticks >= 180:
			var gmid: Vector3 = get_meta("barrier_mid")
			var road_n: Vector3 = get_meta("barrier_road_normal")
			var signed_dist := (v.global_position - gmid).dot(road_n)
			print("[Barrier Test] signed_dist_from_guardrail=%.2fm (>0 = stayed on road side!) spd=%.1f km/h" % [signed_dist, v.speed_kmh])
			if signed_dist < 0.15:
				_fail("Evo passed through the guardrail barrier! signed_dist=%.2fm" % signed_dist)

			# Check audio synth health
			var smp := _gm.audio_sys.last_sample
			print("[Audio] last_sample=%.4f muted=%s" % [smp, _gm.audio_sys.muted])
			if not is_finite(smp) or absf(smp) > 0.76:
				_fail("Audio sample out of range or non-finite: %s" % smp)

			# Check controller defaults, keyboard-only InputMap hygiene, and custom mapper helpers
			var pad := _gm.gamepad
			if pad.layout != GamepadController.Layout.YOUR_LAYOUT:
				_fail("Expected default layout YOUR_LAYOUT, got %d" % int(pad.layout))
			for act in ["look_back", "toggle_headlights", "camera_next", "reset_car"]:
				if not InputMap.has_action(act):
					_fail("Missing InputMap action '%s'!" % act)
			for act in InputMap.get_actions():
				for ev in InputMap.action_get_events(act):
					if str(act).begins_with("ui_"):
						continue
					if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
						_fail("Hardcoded joypad event found on '%s' in project.godot!" % str(act))

			var c_dead := GamepadController.apply_analog_steer_curve(0.05, 0.10)
			var c_mid := GamepadController.apply_analog_steer_curve(0.55, 0.10)
			var c_pos := GamepadController.apply_analog_steer_curve(1.0, 0.10)
			var c_neg := GamepadController.apply_analog_steer_curve(-1.0, 0.10)
			if c_dead != 0.0 or c_mid < 0.30 or c_mid > 0.50 or not is_equal_approx(c_pos, 1.0) or not is_equal_approx(c_neg, -1.0):
				_fail("Unexpected analog steer curve outputs: dead=%s mid=%s +1=%s -1=%s" % [c_dead, c_mid, c_pos, c_neg])

			var lay0 := pad.get_layout_name()
			var lay1 := _gm.cycle_controller_layout()
			var lay2 := _gm.cycle_controller_layout()
			var lay3 := _gm.cycle_controller_layout()
			var lay4 := _gm.cycle_controller_layout()
			if [lay0, lay1, lay2, lay3] != GamepadController.LAYOUT_NAMES or lay4 != lay0:
				_fail("Expected all four controller layouts and a return to Your Layout")
			var vib_off := _gm.toggle_vibration()
			var vib_on := _gm.toggle_vibration()
			if vib_off or not vib_on:
				_fail("Controller vibration toggle broken!")

			_check_your_layout(pad)
			_check_mapper(pad)
			pad.layout = GamepadController.Layout.GT6_DEFAULT
			# Test GT6 Default logical injection: Cross = Gas, Square = Brake
			pad.test_logical_override = {"cross": 1.0}
			var inp_th := pad.read_drive_inputs()
			if not is_equal_approx(float(inp_th["throttle"]), 1.0):
				_fail("GT6 Cross did not accelerate! throttle=%s" % inp_th["throttle"])

			# Test L1 Look Back camera placement (ahead of car looking backward)
			pad.test_logical_override = {"l1": 1.0}
			pad.poll_frame(0.016, false, false)
			_gm.cam.look_back = pad.look_back_held
			_gm.cam._update_follow(0.016)
			var car_fwd := -v.global_transform.basis.z
			var cam_rel := _gm.cam.global_position - v.global_position
			if not pad.look_back_held or cam_rel.dot(car_fwd) <= 0.0:
				_fail("GT6 L1 Look Back did not move camera ahead of car! dot=%.2f" % cam_rel.dot(car_fwd))
			_gm.cam.look_back = false
			_gm.cam._update_follow(0.016)

			# Test R1 High Beams toggle
			pad.test_logical_override = {}
			pad.poll_frame(0.016, false, false)
			pad.test_logical_override = {"r1": 1.0}
			pad.poll_frame(0.016, false, false)
			if not pad.just_toggle_headlights:
				_fail("GT6 R1 did not trigger high beam edge!")
			var hb_on := v.toggle_high_beams()
			var hb_off := v.toggle_high_beams()
			if not hb_on or hb_off:
				_fail("High beam toggle failed!")

			# Test Select short tap = Change View, long hold (0.55s) = Reset Car
			pad.test_logical_override = {}
			pad.poll_frame(0.016, false, false)
			pad.test_logical_override = {"select": 1.0}
			pad.poll_frame(0.10, false, false)
			pad.test_logical_override = {}
			pad.poll_frame(0.016, false, false)
			if not pad.just_camera_next or pad.just_reset_car:
				_fail("GT6 Select short tap failed! cam=%s reset=%s" % [pad.just_camera_next, pad.just_reset_car])
			pad.test_logical_override = {"select": 1.0}
			pad.poll_frame(0.55, false, false)
			if not pad.just_reset_car or pad.just_camera_next:
				_fail("GT6 Select hold failed! cam=%s reset=%s" % [pad.just_camera_next, pad.just_reset_car])
			pad.test_logical_override = {}
			pad.poll_frame(0.016, false, false)


			# Test custom button map save/load round-trip (uses temp path, never touches user map)
			var test_map_path := "user://test_ps3_map.json"
			var custom_map := pad.get_map_copy()
			custom_map["cross"] = [{"type": "button", "index": 14}]
			pad.apply_custom_map(custom_map, false)
			if not pad.save_custom_map(test_map_path):
				_fail("Failed to save custom PS3 button map!")
			pad.reset_to_auto_map("user://nonexistent_reset_guard.json")
			if not pad.load_custom_map(test_map_path):
				_fail("Failed to reload custom PS3 button map!")
			var reloaded := pad.get_map_copy()
			var reloaded_cross: Array = reloaded.get("cross", [])
			if reloaded_cross.is_empty() or int((reloaded_cross[0] as Dictionary).get("index", -1)) != 14:
				_fail("Reloaded custom PS3 map mismatch: %s" % str(reloaded_cross))
			pad.reset_to_auto_map(test_map_path)
			print("[GT6 PS3] layout='%s' curve=(%.2f, %.2f, %.2f, %.2f) look_back=ok high_beam=ok select_tap_hold=ok map_io=ok" % [lay1, c_dead, c_mid, c_pos, c_neg])

			# Stage 4: GT6 Square brake at rest must NOT auto-reverse on gamepad
			var start_pose := w.get_ss1_start_pose()
			v.use_external_input = false
			v.reset_to_pose(start_pose["pos"], start_pose["yaw"])
			v.frozen_for_countdown = false
			pad.test_logical_override = {"square": 1.0}
			pad.poll_frame(0.016, false, false)
			_stage = 4
			_ticks = 0

	elif _stage == 4:
		if _ticks >= 60:
			if v.is_reversing or v.current_gear < 0:
				_fail("GT6 Square brake wrongly triggered auto-reverse on gamepad! gear=%d rev=%s" % [v.current_gear, v.is_reversing])
			# Stage 5: GT6 Triangle dedicated reverse must engage R and back up
			_gm.gamepad.test_logical_override = {"triangle": 1.0}
			_gm.gamepad.poll_frame(0.016, false, false)
			_stage = 5
			_ticks = 0

	elif _stage == 5:
		if _ticks >= 180:
			print("[GT6 Reverse] gear=%d is_reversing=%s forward_speed=%.2f m/s" % [v.current_gear, v.is_reversing, v.forward_speed])
			if v.current_gear != -1 or not v.is_reversing or v.forward_speed > -0.3:
				_fail("GT6 Triangle dedicated reverse failed! gear=%d rev=%s fwd_spd=%.2f" % [v.current_gear, v.is_reversing, v.forward_speed])
			# Stage 6: Release Triangle & press Cross -> must immediately return to 1st gear
			_gm.gamepad.test_logical_override = {"cross": 1.0}
			_gm.gamepad.poll_frame(0.016, false, false)
			_stage = 6
			_ticks = 0

	elif _stage == 6:
		if _ticks >= 24:
			if v.is_reversing or v.current_gear < 1:
				_fail("Releasing GT6 Triangle did not return to forward gear! gear=%d rev=%s" % [v.current_gear, v.is_reversing])
			_gm.gamepad.test_logical_override = {}
			_gm.gamepad.poll_frame(0.016, false, false)

			# Check built-in CloudUpdater manifest & ZIP extraction
			if _gm.updater == null or _gm.updater.local_build != 24 or _gm.updater.local_version != "v0.19.1":
				_fail("CloudUpdater manifest mismatch! build=%s ver=%s" % [
					_gm.updater.local_build if _gm.updater else -1,
					_gm.updater.local_version if _gm.updater else "null"
				])
			var test_zip := "user://test_pkg.zip"
			var test_unpack := ProjectSettings.globalize_path("user://test_unpack")
			var zp := ZIPPacker.new()
			if zp.open(test_zip) != OK:
				_fail("ZIPPacker failed to open temp zip")
			else:
				zp.start_file("rally-of-lebanon-main/hello.txt")
				zp.write_file("rally-ok".to_utf8_buffer())
				zp.close_file()
				zp.start_file("rally-of-lebanon-main/sub/nested.txt")
				zp.write_file("lebanon-nested".to_utf8_buffer())
				zp.close_file()
				zp.start_file("rally-of-lebanon-main/.git/skip.txt")
				zp.write_file("skip".to_utf8_buffer())
				zp.close_file()
				zp.close()
				var ext_res := CloudUpdater.extract_zip_to_dir(ProjectSettings.globalize_path(test_zip), test_unpack)
				var hello_txt := FileAccess.get_file_as_string(test_unpack + "/hello.txt")
				var nested_txt := FileAccess.get_file_as_string(test_unpack + "/sub/nested.txt")
				var skipped_exists := FileAccess.file_exists(test_unpack + "/.git/skip.txt")
				if not bool(ext_res.get("ok", false)) or int(ext_res.get("files_written", 0)) != 2 or hello_txt != "rally-ok" or nested_txt != "lebanon-nested" or skipped_exists:
					_fail("CloudUpdater.extract_zip_to_dir failed: res=%s hello='%s' nested='%s' skipped=%s" % [ext_res, hello_txt, nested_txt, skipped_exists])
				print("[CloudUpdater] build=%d ver=%s zip_extract=ok (%d files)" % [_gm.updater.local_build, _gm.updater.local_version, int(ext_res.get("files_written", 0))])
				# Clean up temp test files
				DirAccess.remove_absolute(ProjectSettings.globalize_path(test_zip))
				DirAccess.remove_absolute(test_unpack + "/hello.txt")
				DirAccess.remove_absolute(test_unpack + "/sub/nested.txt")
				DirAccess.remove_absolute(test_unpack + "/sub")
				DirAccess.remove_absolute(test_unpack)

			# Check mode, time-of-day, quality & pacenotes
			_gm.start_free_roam()
			if _gm.mode != GameManager.Mode.FREE_ROAM:
				_fail("Failed to switch to Free Roam")
			var tod := _gm.cycle_time_of_day()
			_check_graphics()
			var q := _gm.cycle_quality()
			_gm.start_rally_stage(false)
			if _gm.mode != GameManager.Mode.RALLY:
				_fail("Failed to switch back to Rally Mode")
			_gm.pacenotes.update_distance(400.0, 0.016)
			if _gm.pacenotes.active_note.is_empty():
				_fail("Pacenotes did not trigger at 400m!")
			print("[Systems] ToD='%s' Quality='%s' ActiveNote='%s'" % [tod, q, _gm.pacenotes.active_note.get("text", "")])
			_check_car_menu()

			if _failed:
				print("=== VERIFICATION FAILED ===")
				quit(1)
			else:
				print("=== ALL SIMULATION CHECKS PASSED ===")
				quit(0)
			return true
	return false


func _check_graphics() -> void:
	var menu := _gm.menu
	var hud := _gm.hud
	if not hud.fps_enabled or not hud._lbl_fps.text.ends_with(" FPS"):
		_fail("FPS readout missing")
	var car := _gm.vehicle
	var velocity := car.linear_velocity
	var pose := car.global_transform
	var cap := Engine.max_fps
	var sync := DisplayServer.window_get_vsync_mode()
	if _gm.quality_level != GameManager.Quality.BALANCED:
		_fail("Expected Balanced on startup")
	menu.toggle_pause()
	menu._btn_fps.pressed.emit()
	if hud.fps_enabled or Engine.max_fps != cap:
		_fail("Show FPS must only hide the counter")
	menu._btn_fps.pressed.emit()
	menu._btn_limit.grab_focus()
	menu.handle_pad_nav(false, false, true)
	var expected := cap if menu._btn_limit.disabled else (0 if cap == 60 else 60)
	if Engine.max_fps != expected:
		_fail("Frame limit button ignored or overrode an explicit limit")
	for level in [GameManager.Quality.HIGH, GameManager.Quality.LOW, GameManager.Quality.MEDIUM, GameManager.Quality.BALANCED]:
		menu._btn_quality.pressed.emit()
		if _gm.quality_level != level or root.msaa_3d != GameManager.MSAA[level]:
			_fail("Graphics preset did not apply")
		if _gm.sky.sun.shadow_enabled != (level != GameManager.Quality.LOW):
			_fail("Unexpected shadow state")
	if Engine.max_fps != expected or Engine.physics_ticks_per_second != 120 or not physics_interpolation:
		_fail("Display options disturbed timing")
	menu.handle_pad_nav(false, false, true)
	menu.toggle_pause()
	if Engine.max_fps != cap or DisplayServer.window_get_vsync_mode() != sync or car.linear_velocity != velocity or car.global_transform != pose:
		_fail("Display settings did not round trip independently of the vehicle")


func _check_car_menu() -> void:
	var menu := _gm.menu
	var car := _gm.vehicle
	if not menu.is_open():
		menu.toggle_pause()
	if not paused or car.can_process() or not menu.can_process() or not _gm.updater.can_process():
		_fail("Pause must stop the chassis while keeping the menu and cloud updater active")
	if not car.tire_wear_enabled or not menu._btn_wear.text.ends_with("ON"):
		_fail("Wear must default on")
	menu._btn_wear.grab_focus()
	menu.handle_pad_nav(false, false, true)
	if _gm.load_tire_wear() or not menu._btn_wear.text.ends_with("OFF"):
		_fail("Pad failed to turn wear off and save it")
	for wheel in car.tires:
		if wheel.wear_enabled:
			_fail("Wear still active on current car")
	menu._btn_car.pressed.emit()
	menu.toggle_pause()
	if paused or car.spec.drivetrain != "AWD" or _gm.active_car_index != 0:
		_fail("Resume should keep the current car")
	menu.toggle_pause()
	menu._btn_car.grab_focus()
	menu.handle_pad_nav(false, false, true)
	menu.handle_pad_nav(false, true, false)
	menu.handle_pad_nav(false, false, true)
	if menu.is_open() or car.spec.drivetrain != "FWD" or not car.frozen_for_countdown or car.mass != car.spec.mass_kg:
		_fail("Pad selection did not restart in the FWD hatch")
	menu.toggle_pause()
	menu._btn_car.grab_focus()
	menu.handle_pad_nav(false, false, true)
	menu.handle_pad_nav(false, true, false)
	menu.handle_pad_nav(false, true, false)
	menu.handle_pad_nav(false, false, true)
	if menu.is_open() or car.spec.drivetrain != "RWD" or _gm.mode != GameManager.Mode.FREE_ROAM or car.frozen_for_countdown:
		_fail("Pad selection did not enter free roam in the RWD coupe")
	if car.tires[0].omega != 0.0 or car.current_gear != 1 or car.boost_bar != 0.0:
		_fail("Drivetrain state carried over on car switch")
	for wheel in car.tires:
		if wheel.wear_enabled:
			_fail("Car switch lost wear preference")
	menu._btn_wear.pressed.emit()
	if not _gm.load_tire_wear() or not car.tires[3].wear_enabled:
		_fail("Wear failed to switch back on")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_gm.tire_wear_path))
	print("[Tire Wear] Default, pad toggle, saved preference and car switch checked")
	menu._btn_traction.pressed.emit()
	if car.traction_control:
		_fail("Traction control did not switch off")
	menu._btn_traction.pressed.emit()
	menu.toggle_pause()
	menu._btn_car.grab_focus()
	for i in 3:
		menu.handle_pad_nav(false, true, false)
	menu.handle_pad_nav(false, false, true)
	if _gm.mode != GameManager.Mode.AIRFIELD or _gm.world.visible or car.position.x < 3900.0:
		_fail("Airfield entry failed")
	if _gm.circuit_line.cue != "GO":
		_fail("No circuit guidance at the grid")
	menu._btn_line.pressed.emit()
	_gm._update_line()
	if _gm.circuit_line.visible:
		_fail("Racing line did not turn off")
	menu._btn_line.pressed.emit()
	car.forward_speed = 27
	car.brake_in = 1
	car.linear_velocity = Vector3.FORWARD * (105.0 / 3.6)
	_gm._measure_braking(Vector3.ZERO)
	car.linear_velocity = Vector3.FORWARD * (95.0 / 3.6)
	_gm._measure_braking(Vector3.FORWARD * 10)
	car.linear_velocity = Vector3.ZERO
	_gm._measure_braking(Vector3.FORWARD * 45)
	if absf(_gm.braking_m - 40.0) > 0.01 or _gm._brake_active:
		_fail("100–0 threshold interpolation failed")
	_gm.reset_car_to_road()
	_gm.climate = 1
	menu.toggle_pause()
	menu._btn_bumps.pressed.emit()
	if not _gm.bump_test or not _gm.airfield.on_bumps(car.position) or car.tires[0].tread_c != 4.0 or _gm.circuit_line.visible:
		_fail("Cold bump test start or advisory visibility")
	_gm.reset_car_to_road()
	if not _gm.airfield.on_bumps(car.position):
		_fail("Bump test reset failed")
	menu.toggle_pause()
	menu._btn_slalom.pressed.emit()
	var site := _gm.airfield
	if _gm.bump_test or _gm.circuit_line.visible or site.trial == null or site.trial.cones.size() != 7:
		_fail("Slalom did not replace the bump run")
	site.trial.failure = "Cone contact"
	_gm.reset_car_to_road()
	if site.trial.failure != "" or site.trial.passed != 0 or car.position.distance_to(TestAirfield.ORIGIN + TestAirfield.GRID) > 0.1:
		_fail("Slalom reset failed")
	menu.toggle_pause()
	menu._btn_lane.pressed.emit()
	if site.trial.cones.size() != 18 or site.trial.kind != DrivingTrial.Kind.LANE_CHANGE or site.running:
		_fail("Double lane change or independent timing failed")
	_gm.start_airfield()
	if site.trial != null or not _gm.circuit_line.visible:
		_fail("Trial leaked into circuit")
	_gm.climate = 0
	_gm.start_free_roam()
	if car.air_c != 22 or car.tires[0].tread_c != 22:
		_fail("Test temperature leaked into Zane")
	if _gm.airfield.visible or not _gm.world.visible or car.position.x > 1100.0:
		_fail("Free Roam did not restore Zane")
	_gm.select_car(0)
	_gm.start_rally_stage(false)
	print("[Cars] Resume, pad selection, SS1/Free Roam and traction toggle checked")


func _check_your_layout(pad: GamepadController) -> void:
	pad.test_logical_override = {"r2": 0.75, "l2": 0.25, "square": 1.0, "steer_left": 1.0}
	pad.poll_frame(0.016, false, false)
	var drive := pad.read_drive_inputs()
	if drive["throttle"] != 0.75 or drive["brake"] != 0.25 or not drive["handbrake"]:
		_fail("R2/L2/Square inputs incorrect: %s" % drive)
	if drive["steer"] != 1.0 or not drive["is_analog_steer"] or pad.camera_orbit != Vector2.ZERO:
		_fail("Left stick should steer independently of camera")
	pad.test_logical_override = {"rstick_right": 0.575, "rstick_up": 1.0}
	_gm._process(0.016)
	var cam := _gm.cam
	if not cam.orbit_input.is_equal_approx(Vector2(0.5, 1.0)) or pad.read_drive_inputs()["steer"] != 0.0:
		_fail("Right stick should move only the camera")
	var neutral := pad.read_drive_inputs()
	if neutral["throttle"] != 0.0 or neutral["brake"] != 0.0:
		_fail("Camera movement must not operate the pedals")
	var orbit := cam.orbit_input
	for mode in range(4):
		cam.mode = mode
		cam.orbit_input = Vector2.ZERO
		cam.snap_to_target()
		var center := cam.global_transform
		cam.orbit_input = orbit
		cam._update_follow(0.2)
		if mode < 2 and cam.global_position.distance_to(center.origin) < 2.0:
			_fail("Chase camera did not orbit in mode %d" % mode)
		if mode >= 2 and (not cam.global_position.is_equal_approx(center.origin) or cam.global_basis.z.dot(center.basis.z) > 0.2):
			_fail("Onboard camera did not rotate in place in mode %d" % mode)
		cam.orbit_input = Vector2.ZERO
		for frame in range(120):
			cam._update_follow(1.0 / 60.0)
		if not cam.global_transform.is_equal_approx(center):
			_fail("Camera did not recenter in mode %d" % mode)
	cam.mode = 0
	cam.snap_to_target()
	pad.poll_frame(0.016, true, true)
	if pad.camera_orbit != Vector2.ZERO or not pad.menu_blocking_drive:
		_fail("Setup must block driving and orbit")
	pad.test_logical_override = {"rstick_left": 0.14, "rstick_down": 0.14, "steer_right": 1.0}
	pad.poll_frame(0.016, false, false)
	if pad.camera_orbit != Vector2.ZERO or pad.read_drive_inputs()["steer"] != -1.0:
		_fail("Camera deadzone or right steering failed")
	pad.test_logical_override = {}
	pad.poll_frame(0.016, false, false)
	print("[Your Layout] pedals, handbrake, steering, all four camera modes and recentering OK")


func _check_mapper(pad: GamepadController) -> void:
	var wizard := _gm.menu
	var old_map := GamepadController.map_path(TriggerPressure.GUID)
	var sony_map := GamepadController.map_path("0300afd34c0500006802000000000000")
	if old_map != GamepadController.MAP_SAVE_PATH or old_map == sony_map or sony_map == GamepadController.map_path("xinput"):
		_fail("Controller profiles must remain separate")
	# Physical Windows button numbers confirmed on the GUO HUA PS3 pad.
	var profile := FileAccess.get_file_as_string(GamepadController.GUO_HUA_MAPPING).strip_edges().split(",")
	for entry in ["a:b14", "x:b15", "b:b13", "y:b12", "righttrigger:b9", "lefttrigger:b8"]:
		if not profile.has(entry):
			_fail("Missing GUO HUA binding %s" % entry)
	if pad._full_axis_strength(5, 0.0, -1.0) != 0.0 or pad._full_axis_strength(5, -1.0, -1.0) != 0.0:
		_fail("Uninitialized or resting trigger generated throttle")
	if pad._full_axis_strength(5, 0.0, -1.0) != 0.5 or pad._full_axis_strength(4, -1.0, 1.0) != 1.0:
		_fail("Full-range pedal pressure incorrect after initialization")
	pad.active_device = 0
	pad.has_custom_map = true
	_gm._maybe_auto_calibrate()
	if wizard.is_open():
		_fail("Saved maps should suppress automatic setup")
	pad.has_custom_map = false
	_gm._maybe_auto_calibrate()
	if not wizard.is_open() or not wizard.is_calibrating() or MenuOverlay.WIZARD_STEPS.size() != 20:
		_fail("Missing first-connect setup")
	var trigger := MenuOverlay.AxisHold.new(-1.0)
	if not trigger.sample(4, -1.0, 0.5, true).is_empty() or not trigger.sample(4, 0.95, 0.2, true).is_empty():
		_fail("Captured resting or briefly pressed trigger")
	var full := trigger.sample(4, 0.95, 0.06, true)
	if full.get("type") != "axis_full" or full.get("rest") != -1.0:
		_fail("Full-range trigger capture failed")
	var centered := MenuOverlay.AxisHold.new(0.0)
	var half := centered.sample(5, 0.95, 0.31, true)
	wizard._capture(half)
	if half.get("type") != "axis" or not wizard._axis_released(-1.0) or wizard._held_binding != {"type":"axis_full", "axis":5, "rest":-1.0}:
		_fail("Failed to detect trigger with delayed rest reading")
	var stick := MenuOverlay.AxisHold.new(0.0)
	stick.sample(4, 1.0, 0.15, false)
	if not stick.sample(4, -1.0, 0.2, false).is_empty():
		_fail("Opposite stick directions should not share hold time")
	var left := stick.sample(4, -1.0, 0.11, false)
	var right := {"type": "axis", "axis": 4, "dir": 1.0}
	if not GamepadController.bindings_conflict(left, full) or GamepadController.bindings_conflict(left, right):
		_fail("Axis conflict detection failed")
	wizard._draft_map = GamepadController.build_sdl_default_map()
	wizard._assign_step(MenuOverlay.WIZARD_STEPS[10], left)
	var mapped := wizard._draft_map
	if mapped["steer_right"] != [right] or mapped["l2"] != [{"type":"button", "index":15}]:
		_fail("Opposite stick binding or conflict cleanup failed")
	wizard._assign_binding("square", {"type":"button", "index":0})
	if not mapped["cross"].is_empty():
		_fail("Button remap left a duplicate binding")
	# Simulate a driver whose button events never reach the wizard's _input.
	wizard._cancel_wizard()
	wizard.start_calibration_wizard()
	wizard.set_process_input(false)
	wizard._wiz_index = 2
	wizard._step_cooldown = 0.0
	for button_index: int in [2, 0]:
		var step_index: int = wizard._wiz_index
		_send_test_button(button_index, true)
		wizard._reset_buttons(0)
		wizard._poll_buttons(0)
		if wizard._waiting_release:
			_fail("Previously held button captured at step start")
		_send_test_button(button_index, false)
		wizard._poll_buttons(0)
		_send_test_button(button_index, true)
		wizard._poll_buttons(0)
		if not wizard._waiting_release or wizard._held_binding != {"type": "button", "index": button_index}:
			_fail("Polled button was not captured")
			_send_test_button(button_index, false)
			break
		wizard._check_release(0, 0.13)
		if wizard._wiz_index != step_index:
			_fail("Held button advanced the wizard")
		_send_test_button(button_index, false)
		wizard._check_release(0, 0.13)
		var key: String = str(MenuOverlay.WIZARD_STEPS[step_index]["key"])
		if wizard._wiz_index != step_index + 1 or wizard._draft_map[key] != [{"type": "button", "index": button_index}]:
			_fail("Polled button did not bind and advance once")
		_send_test_button(button_index, true)
		wizard._poll_buttons(0)
		if wizard._waiting_release:
			_fail("Second tap stole the previous step's button")
		_send_test_button(button_index, false)
		wizard._poll_buttons(0)
	wizard.set_process_input(true)
	wizard._cancel_wizard()
	wizard.toggle_pause()
	_gm._maybe_auto_calibrate()
	if wizard.is_open():
		_fail("Auto setup reopened in the same session")
	pad.active_device = -1
	print("[Mapper] first connect, Square/Cross polling, holds, trigger ranges, opposite axes and deduplication OK")


func _send_test_button(index: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = index as JoyButton
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _check_zan_tile(world: ZanWorldBuilder) -> void:
	var houses := world.get_node("ZanOSMBuildings").find_children("*", "StaticBody3D", false, false)
	if houses.size() != 362:
		_fail("Expected 362 mapped structures, got %d" % houses.size())
	var stands := world.get_node("ZanWoodland")
	var trees := 0
	for stand in stands.get_children():
		if stand.multimesh.use_colors:
			trees += stand.multimesh.instance_count
	if trees < 20000:
		_fail("Missing WorldCover tree stands")
	var space := world.get_world_3d().direct_space_state
	var samples := 0
	for center in [Vector3(6.41, 219, 46.76), Vector3(-176.8, 209, 6.04), Vector3(24.65, 224, 143.34)]:
		for z in range(-2, 3):
			for x in range(-2, 3):
				var pos: Vector3 = center + Vector3(x, 0, z)
				var ray := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 2, pos - Vector3.UP * 2)
				var hit := space.intersect_ray(ray)
				if hit.is_empty() or hit.collider.get_meta("surface_type", "") != "tarmac" or hit.normal.y < 0.9:
					_fail("Junction blocked, missing or too steep near %s" % pos)
					return
				samples += 1
	print("[Zane] %d houses, %d trees, %d junction raycasts OK" % [houses.size(), trees, samples])


func _check_mesh_normals(mesh: Mesh, label: String) -> void:
	if mesh == null or mesh.get_surface_count() == 0:
		_fail(label + " mesh missing")
		return
	var arr := mesh.surface_get_arrays(0)
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var sum_y := 0.0
	var count := mini(norms.size(), 500)
	for i in range(count):
		sum_y += norms[i].y
	var avg_y := sum_y / maxf(1.0, float(count))
	print("[Normals] %s avg normal.y = %.3f" % [label, avg_y])
	if avg_y < 0.5:
		_fail(label + " normals appear inverted! avg normal.y = %.3f" % avg_y)
