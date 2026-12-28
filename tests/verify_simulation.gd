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

			# Check PS3 controller bindings, analog curve, layout switching & vibration toggle
			var required_joy_actions := ["pause", "throttle", "brake", "steer_left", "steer_right", "handbrake", "ps3_classic_throttle", "ps3_classic_brake"]
			for act in required_joy_actions:
				var has_joy := false
				for ev in InputMap.action_get_events(act):
					if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
						has_joy = true
						break
				if not has_joy:
					_fail("Action '%s' missing joypad binding!" % act)
			var c_dead := GamepadController.apply_analog_steer_curve(0.05, 0.10)
			var c_mid := GamepadController.apply_analog_steer_curve(0.55, 0.10)
			var c_pos := GamepadController.apply_analog_steer_curve(1.0, 0.10)
			var c_neg := GamepadController.apply_analog_steer_curve(-1.0, 0.10)
			if c_dead != 0.0 or c_mid < 0.30 or c_mid > 0.50 or not is_equal_approx(c_pos, 1.0) or not is_equal_approx(c_neg, -1.0):
				_fail("Unexpected analog steer curve outputs: dead=%s mid=%s +1=%s -1=%s" % [c_dead, c_mid, c_pos, c_neg])
			var lay0 := _gm.gamepad.get_layout_name()
			var lay1 := _gm.cycle_controller_layout()
			var lay2 := _gm.cycle_controller_layout()
			if lay0 == lay1 or lay2 != lay0:
				_fail("PS3 layout cycling broken: %s -> %s -> %s" % [lay0, lay1, lay2])
			var vib_off := _gm.toggle_vibration()
			var vib_on := _gm.toggle_vibration()
			if vib_off or not vib_on:
				_fail("Controller vibration toggle broken!")
			print("[PS3 Gamepad] bindings=ok curve=(%.2f, %.2f, %.2f, %.2f) layouts='%s'/'%s' vib_toggle=ok" % [c_dead, c_mid, c_pos, c_neg, lay0, lay1])

			# Check built-in CloudUpdater manifest & ZIP extraction
			if _gm.updater == null or _gm.updater.local_build != 3 or _gm.updater.local_version != "v0.3":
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

			# Stage 4: Check mode, time-of-day, quality & pacenotes
			_gm.start_free_roam()
			if _gm.mode != GameManager.Mode.FREE_ROAM:
				_fail("Failed to switch to Free Roam")
			var tod := _gm.cycle_time_of_day()
			var q := _gm.cycle_quality()
			_gm.start_rally_stage(false)
			if _gm.mode != GameManager.Mode.RALLY:
				_fail("Failed to switch back to Rally Mode")
			_gm.pacenotes.update_distance(400.0, 0.016)
			if _gm.pacenotes.active_note.is_empty():
				_fail("Pacenotes did not trigger at 400m!")
			print("[Systems] ToD='%s' Quality='%s' ActiveNote='%s'" % [tod, q, _gm.pacenotes.active_note.get("text", "")])

			if _failed:
				print("=== VERIFICATION FAILED ===")
				quit(1)
			else:
				print("=== ALL SIMULATION CHECKS PASSED ===")
				quit(0)
			return true
	return false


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
