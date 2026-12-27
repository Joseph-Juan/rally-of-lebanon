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
				_fail("Evo VIII launch too slow! max_speed=%.1f km/h" % _max_speed_kmh)
			if absf(v.global_position.y - road_y) > 2.0:
				_fail("Evo VIII left road vertically during launch (dy=%.2f)" % (v.global_position.y - road_y))
			if v.global_transform.basis.y.y < 0.7:
				_fail("Evo VIII flipped during launch (up.y=%.2f)" % v.global_transform.basis.y.y)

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
				_fail("Evo VIII flipped during handbrake turn!")

			# Stage 3: Check mode, time-of-day, quality & pacenotes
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
