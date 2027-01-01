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
