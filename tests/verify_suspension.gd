extends SceneTree
## Run at --fixed-fps 120. Compare identical inputs with and without link
## geometry so reducing body motion cannot hide a second load transfer.
var car: RallyVehicle
var failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(car.spec.drivetrain + " " + label)


func _run() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000, 1, 1000)
	shape.shape = box
	ground.add_child(shape)
	ground.position.y = -0.5
	ground.set_meta("surface_type", "tarmac")
	root.add_child(ground)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	for index in CarSpec.CAR_COUNT:
		car.set_car(CarSpec.create_for_index(index))
		_bench(car.spec)
		var linked := await _drive()
		car.spec.roll_center_m = Vector2.ZERO
		car.spec.anti_dive = 0.0
		car.spec.anti_squat = 0.0
		var plain := await _drive()
		print("[%s] links off/on roll %.2f/%.2f deg, outside transfer %.0f/%.0f N, dive %.2f/%.2f deg, squat %.2f/%.2f deg" % [
			car.spec.drivetrain, plain.x, linked.x, plain.y, linked.y, plain.z, linked.z, plain.w, linked.w])
		_check(linked.x > 0.25 and linked.x < plain.x, "roll response")
		_check(linked.y > 500 and absf(linked.y / plain.y - 1.0) < 0.06, "steady load transfer")
		_check(linked.z > 0.3 and linked.z < plain.z, "brake dive")
		_check(linked.w > 0.1 and linked.w < plain.w, "launch squat")
		car.reset_to_pose(Vector3.UP * 5, 0)
		_check(car.link_load_n == Vector4.ZERO and car.tire_deflection_m == Vector4.ZERO, "stale loads after reset")
		for tick in 6:
			await physics_frame
		_check(car.wheels_grounded == 0 and car.primary_surface == "none", "stale surface")
		for tire in car.tires:
			_check(tire.load_n == 0 and tire.surface == "none", "airborne load")
	car.set_car(CarSpec.create_for_index(0))
	await _check_stop_rock()
	await _check_tread_arc()
	if not failed:
		print("=== SUSPENSION CHECKS PASSED ===")
	quit(1 if failed else 0)


func _bench(spec: CarSpec) -> void:
	var dt := 1.0 / 120.0
	var corner := spec.link_transfer(-4500, -3500, 0, 0.50)
	_check(corner.y > 0 and corner.w > 0 and absf(corner.dot(Vector4.ONE)) < 0.01, "left turn")
	_check(absf(corner.y * 2 * spec.track_half_front - 4500 * spec.roll_center_m.x) < 0.01, "front roll moment")
	var brake := spec.link_transfer(0, 0, -8000, 0.50)
	_check(brake.x > 0 and brake.x == brake.y and brake.x == -brake.z and brake.z == brake.w, "braking transfer")
	for front in [true, false]:
		for rate in [-1.5, -0.16, -0.06, 0.0, 0.06, 0.16, 1.5]:
			for stroke in [0.11, 0.214]:
				var load := spec.suspension_force(front, stroke, rate) + 300.0
				var road: float = stroke + load / spec.tire_vertical_rate
				var result := spec.solve_stroke(front, stroke - dt * rate, road, spec.tire_vertical_rate, 300.0, dt)
				_check(absf(result - stroke) < 0.000002, "hub equilibrium at %.2f m/s" % rate)
	var free := spec.solve_stroke(true, 0.10, 0, 0, 0, dt)
	_check(free > 0 and free < 0.10 and absf(spec.suspension_force(true, free, (free - 0.10) / dt)) < 0.01, "free rebound")


func _drive() -> Vector4:
	car.ext_throttle = 0
	car.ext_steer = 0
	car.ext_brake = 0
	car.reset_to_pose(Vector3.UP * 0.15, 0.0)
	for tick in 180:
		await physics_frame
	var level := car.rotation.x
	var squat := 0.0
	car.ext_throttle = 1
	for tick in 1800:
		await physics_frame
		if tick < 150:
			squat = maxf(squat, car.rotation.x - level)
		if car.speed_kmh >= 100:
			break
	_check(car.speed_kmh >= 100, "100 km/h entry")
	car.ext_steer = 0.15
	for tick in 240:
		car.ext_throttle = clampf((101.0 - car.speed_kmh) * 0.15, 0, 1)
		await physics_frame
	var roll := -rad_to_deg(car.rotation.z)
	var outside := 0.5 * (car.tires[1].load_n + car.tires[3].load_n - car.tires[0].load_n - car.tires[2].load_n)
	car.ext_steer = 0
	car.ext_throttle = 0
	for tick in 180:
		await physics_frame
	_check(absf(car.rotation.z) < 0.003 and absf(car.angular_velocity.y) < 0.03, "unsettled after steering release")
	car.ext_brake = 1
	var dive := 0.0
	for tick in 120:
		await physics_frame
		dive = maxf(dive, level - car.rotation.x)
	return Vector4(roll, outside, rad_to_deg(dive), rad_to_deg(squat))


func _check_stop_rock() -> void:
	# 1. Straight hard-brake to 0 km/h pitch rock-back past static level.
	car.ext_throttle = 0.0
	car.ext_steer = 0.0
	car.ext_brake = 0.0
	car.reset_to_pose(Vector3.UP * 0.15, 0.0)
	for tick in 180:
		await physics_frame
	var level_pitch: float = car.rotation.x
	var level_roll: float = car.rotation.z
	car.ext_throttle = 1.0
	for tick in 1200:
		await physics_frame
		if car.speed_kmh >= 75.0:
			break
	car.ext_throttle = 0.0
	car.ext_brake = 1.0
	var max_dive_deg: float = 0.0
	var stopped_tick: int = -1
	var pitch_overshoot_deg: float = -INF
	var settled_pitch_deg: float = 0.0
	for tick in 600:
		await physics_frame
		var dp_deg: float = rad_to_deg(car.rotation.x - level_pitch)
		max_dive_deg = maxf(max_dive_deg, -dp_deg)
		if stopped_tick < 0 and absf(car.forward_speed) < 0.15:
			stopped_tick = tick
		if stopped_tick >= 0:
			pitch_overshoot_deg = maxf(pitch_overshoot_deg, dp_deg)
			if tick >= stopped_tick + 150:
				settled_pitch_deg = absf(dp_deg)
				break
	print("[AWD] brake stop-rock: dive %.2f deg, nose-up overshoot %.2f deg, settled %.3f deg (%.2f km/h)" % [
		max_dive_deg, pitch_overshoot_deg, settled_pitch_deg, car.speed_kmh
	])
	_check(max_dive_deg > 1.2, "missing brake dive before stop-rock")
	_check(stopped_tick >= 0 and pitch_overshoot_deg > 0.15 and pitch_overshoot_deg < 1.2, "missing subtle brake pitch stop-rock (got %.2f deg)" % pitch_overshoot_deg)
	_check(settled_pitch_deg < 0.05 and car.speed_kmh < 0.05, "brake stop-rock failed to settle")

	# 2. Sideways broadside slide to a stop (both braked and unbraked) roll rock-back.
	for brake_val in [1.0, 0.0]:
		car.ext_throttle = 0.0
		car.ext_steer = 0.0
		car.ext_brake = 0.0
		car.reset_to_pose(Vector3.UP * 0.15, 0.0)
		for tick in 180:
			await physics_frame
		car.ext_brake = brake_val
		car.linear_velocity = car.global_transform.basis.x * 11.0
		var max_roll_deg: float = 0.0
		var slide_stop_tick: int = -1
		var roll_overshoot_deg: float = -INF
		var settled_roll_deg: float = 0.0
		for tick in 420:
			await physics_frame
			var dr_deg: float = rad_to_deg(car.rotation.z - level_roll)
			# Sliding toward +X rolls top toward +X, which is negative Z rotation.
			max_roll_deg = maxf(max_roll_deg, -dr_deg)
			var local_x: float = car.linear_velocity.dot(car.global_transform.basis.x)
			if tick > 10 and slide_stop_tick < 0 and absf(local_x) < 0.15:
				slide_stop_tick = tick
			if slide_stop_tick >= 0:
				roll_overshoot_deg = maxf(roll_overshoot_deg, dr_deg)
				if tick >= slide_stop_tick + 150:
					settled_roll_deg = absf(dr_deg)
					break
		var tag := "braked" if brake_val > 0.5 else "unbraked"
		print("[AWD] sideways %s stop-rock: peak roll %.2f deg, opposite overshoot %.2f deg, settled %.3f deg (%.2f km/h)" % [
			tag, max_roll_deg, roll_overshoot_deg, settled_roll_deg, car.speed_kmh
		])
		_check(max_roll_deg > 1.2, "missing sideways roll (%s)" % tag)
		_check(slide_stop_tick >= 0 and roll_overshoot_deg > 0.15 and roll_overshoot_deg < 1.3, "missing sideways %s roll stop-rock (got %.2f deg)" % [tag, roll_overshoot_deg])
		_check(settled_roll_deg < 0.05 and car.speed_kmh < 0.05, "sideways %s stop-rock failed to settle" % tag)


func _check_tread_arc() -> void:
	var curb := StaticBody3D.new()
	curb.set_meta("surface_type", "tarmac")
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 0.045, 2.0)
	col.shape = box
	curb.add_child(col)
	# Curb leading face sits at z = -2.33 m (so wheel hub at z = -1.265 m meets it early).
	curb.position = Vector3(0.0, 0.0225, -3.33)
	root.add_child(curb)
	car.ext_throttle = 0.0
	car.ext_brake = 0.0
	car.ext_steer = 0.0
	car.reset_to_pose(Vector3(0.0, 0.15, -0.99), 0.0)
	for tick in 90:
		await physics_frame
	var base_comp: float = car.wheel_compression[0]
	var base_def: float = car.tire_deflection_m[0]
	var base_closure: float = base_comp + base_def
	# Nudge slowly toward curb face (front wheel z ~ -2.255 -> 0.075 m before curb face at -2.33 m).
	car.linear_velocity = Vector3(0.0, 0.0, -0.6)
	var early_hit := false
	var early_gap_m := 0.0
	var rise_m := 0.0
	for tick in 40:
		await physics_frame
		var hub_z: float = (car.global_transform * car.wheel_local_pos[0]).z
		var gap_m: float = hub_z - (-2.33)
		var closure_now: float = car.wheel_compression[0] + car.tire_deflection_m[0]
		if gap_m > 0.02 and closure_now > base_closure + 0.015:
			early_hit = true
			early_gap_m = gap_m
			rise_m = closure_now - base_closure
			break
	print("[AWD] 3-ray tread arc curb climb: engaged %.3f m before curb face (+%.1f mm closure)" % [early_gap_m, rise_m * 1000.0])
	_check(early_hit and early_gap_m > 0.04, "leading tread arc failed to engage curb before bottom-dead-center")
	curb.queue_free()
	await physics_frame
