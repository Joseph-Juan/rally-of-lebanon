extends SceneTree
## Run with --fixed-fps 55. Keep the body at constant velocity between physics
## samples to separate camera timing from tire forces and suspension travel.
var car: RallyVehicle
var cam: RallyCamera
var failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		push_error(reason)
		failed = true


func _run() -> void:
	car = RallyVehicle.new()
	root.add_child(car)
	car.gravity_scale = 0.0
	car.set_physics_process(false)
	cam = RallyCamera.new()
	cam.target = car
	root.add_child(cam)
	cam.set_process(false)
	car.reset_to_pose(Vector3.ZERO, 0.0)
	car.speed_kmh = 90
	cam.snap_to_target()
	car.linear_velocity = Vector3.FORWARD * 25.0
	for mode in 4:
		cam.mode = mode
		cam.snap_to_target()
		var low := INF
		var high := -INF
		var worst := 0.0
		var previous := cam.global_position.z
		var raw_error := 0.0
		var previous_raw := car.position.z
		for frame in 210:
			await process_frame
			var dt := cam.get_process_delta_time()
			cam._update_follow(dt)
			if frame >= 140:
				var gap := cam.global_position.z - car.get_global_transform_interpolated().origin.z
				low = minf(low, gap)
				high = maxf(high, gap)
				worst = maxf(worst, absf(previous - cam.global_position.z - dt * 25.0))
				raw_error = maxf(raw_error, absf(previous_raw - car.position.z - dt * 25.0))
			previous = cam.global_position.z
			previous_raw = car.position.z
		print("[Camera %d] raw step error %.4fm, camera %.4fm, gap spread %.4fm" % [mode, raw_error, worst, high - low])
		_check(worst < 0.005 and high - low < 0.005, "uneven camera motion")
	for mode in 4:
		car.reset_to_pose(Vector3(4000 if mode % 2 == 0 else 0, 0, 212), 0)
		cam.mode = mode
		cam.snap_to_target()
		for frame in 5:
			cam._update_follow(cam.get_process_delta_time())
			_check(cam.global_position.distance_to(car.position) < 9, "camera streak on reset")
			await process_frame
	if not failed:
		print("=== CAMERA CHECKS PASSED ===")
	quit(1 if failed else 0)
