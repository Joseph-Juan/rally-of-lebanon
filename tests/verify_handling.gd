extends SceneTree
## Repeatable handling checks on a level 700 m pad, independent of stage gradients.
## Run with --headless --fixed-fps 120 --script res://tests/verify_handling.gd

var car: RallyVehicle
var ground: StaticBody3D
var failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(car.spec.drivetrain + " " + message)


func _run() -> void:
	ground = StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(700, 1, 700)
	shape.shape = box
	ground.add_child(shape)
	ground.set_meta("surface_type", "tarmac")
	root.add_child(ground)
	ground.position.y = -0.5
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	for index in CarSpec.CAR_COUNT:
		car.set_car(CarSpec.create_for_index(index))
		await _straight()
		await _turn()
		await _power()
		await _loose()
		if car.spec.drivetrain == "RWD":
			car.traction_control = false
			await _power()
			_check(car.torque_cut == 0.0, "traction control remained active when disabled")
			for side in [-1, 1]:
				await _recovery(side, 1.0)
			await _recovery(1, 0.30)
			car.traction_control = true
	if not failed:
		print("=== ALL HANDLING CHECKS PASSED ===")
	quit(1 if failed else 0)


func _reset(surface: String = "tarmac") -> void:
	ground.set_meta("surface_type", surface)
	car.reset_to_pose(Vector3.UP * 0.15, 0.0)
	car.ext_throttle = 0.0
	car.ext_brake = 0.0
	car.ext_steer = 0.0
	car.ext_handbrake = false
	for tick in 120:
		await physics_frame
	_check(car.wheels_grounded == 4 and car.speed_kmh < 0.15, "unsound static contact")
	_check(absf(car.tires[0].omega) < 0.01, "wheel still spinning after reset")


func _launch(target: float) -> void:
	car.ext_throttle = 1.0
	for tick in 1500:
		await physics_frame
		_check_budget()
		if car.speed_kmh >= target:
			return
	_check(false, "failed to reach %.0f km/h" % target)


func _check_budget() -> void:
	for tire in car.tires:
		if not tire.force.is_finite() or tire.force.length() > tire.capacity + 0.01:
			_check(false, "contact force exceeds available grip")
			return
		if tire.load_n > 1 and (tire.force / tire.limits).length() > 1.0001:
			_check(false, "combined braking and turning exceeded force ellipse")
			return


func _front_load() -> float:
	return car.tires[0].load_n + car.tires[1].load_n


func _straight() -> void:
	await _reset()
	var standing := _front_load()
	var predicted := (car.spec.wheelbase_rear_z - car.spec.center_of_mass.z) / (car.spec.wheelbase_rear_z - car.spec.wheelbase_front_z)
	_check(absf(standing / (car.mass * 9.81) - predicted) < 0.025, "static axle weights")
	car.ext_throttle = 1.0
	for tick in 480:
		await physics_frame
		_check_budget()
		if tick == 70:
			_check(_front_load() < standing - 150.0, "launch did not unload front")
			var front := car.tires[0].drive_nm + car.tires[1].drive_nm
			var rear := car.tires[2].drive_nm + car.tires[3].drive_nm
			var expected: float = {"FWD": 1.0, "RWD": 0.0, "AWD": 0.48}[car.spec.drivetrain]
			# The nominal split is upstream of the centre differential.
			var transfer := car.centre_transfer_nm
			_check(front + rear > 10.0 and absf((front + transfer) / (front + rear) - expected) < 0.001, "wrong axle received torque")
			if car.spec.drivetrain == "AWD":
				_check(front > 0 and rear > 0 and absf(transfer) <= 650, "invalid centre coupling")
			else:
				_check(transfer == 0.0, "centre coupling on two-wheel drive")
	var launch := car.speed_kmh
	_check(absf(car.position.x) < 0.15 and launch > 45.0, "straight-line stability or launch")
	await _reset()
	await _launch(80.0)
	car.ext_throttle = 0.0
	for tick in 120:
		await physics_frame
	var coast := car.speed_kmh
	_check(coast > 73.0 and coast < 80.5, "unexpected lift-off speed")
	await _launch(80.0)
	var start := car.position
	car.ext_throttle = 0.0
	car.ext_brake = 1.0
	for tick in 600:
		await physics_frame
		_check_budget()
		if tick == 60:
			_check(_front_load() > standing + 350.0, "braking did not load front")
		if car.speed_kmh < 1.0:
			break
	var distance := car.position.distance_to(start)
	_check(distance > 22.0 and distance < 37.0 and car.speed_kmh < 1.0, "braking distance")
	for tick in 60:
		await physics_frame
	_check(car.speed_kmh < 0.5 and not car.is_reversing, "brake reversed car")
	print("[%s] 4s %.1f km/h, coast %.1f km/h, 80-1 %.1f m" % [car.spec.drivetrain, launch, coast, distance])


func _turn() -> void:
	await _reset()
	await _launch(60.0)
	car.ext_throttle = 0.0
	car.ext_steer = 0.25
	for tick in 120:
		await physics_frame
		_check_budget()
	var yaw := rad_to_deg(car.rotation.y)
	_check(yaw > 8.0 and yaw < 27.0 and car.lateral_g < -0.2, "left steering direction/authority")
	_check(car.tires[1].load_n > car.tires[0].load_n, "left turn did not load right front")
	print("[%s] quarter steer at 60, 1s yaw %.1f deg, lateral %.2f g" % [car.spec.drivetrain, yaw, car.lateral_g])
	car.ext_steer = 0.0
	for tick in 120:
		await physics_frame
	_check(absf(car.angular_velocity.y) < 0.08, "did not straighten after release")
	car.ext_handbrake = true
	for tick in 35:
		await physics_frame
	_check(absf(car.tires[2].omega) < 1.0 and car.tires[0].omega > 5.0, "handbrake should lock only rear wheels")


func _power() -> void:
	await _reset()
	await _launch(50.0)
	car.ext_steer = 0.35
	car.ext_throttle = 0.2
	for tick in 80:
		await physics_frame
	car.ext_throttle = 1.0
	for tick in 96:
		await physics_frame
		_check_budget()
	var front := (absf(car.tires[0].slip_ratio) + absf(car.tires[1].slip_ratio)) * 0.5
	var rear := (absf(car.tires[2].slip_ratio) + absf(car.tires[3].slip_ratio)) * 0.5
	var front_angle := (absf(car.tires[0].slip_angle) + absf(car.tires[1].slip_angle)) * 0.5
	var rear_angle := (absf(car.tires[2].slip_angle) + absf(car.tires[3].slip_angle)) * 0.5
	print("Lateral slip front/rear: %.1f / %.1f deg" % [rad_to_deg(front_angle), rad_to_deg(rear_angle)])
	print("[%s TC=%s] power exit front/rear slip %.3f/%.3f, yaw rate %.2f" % [car.spec.drivetrain, car.traction_control, front, rear, car.angular_velocity.y])
	_check(car.basis.y.y > 0.95 and car.angular_velocity.y > 0.0, "lost control in power turn")
	if car.spec.drivetrain == "FWD":
		_check(front > rear + 0.01, "missing front slip under power")
		_check(front_angle > rear_angle, "expected power understeer")
	if car.spec.drivetrain == "RWD":
		_check(rear > front + 0.01, "missing rear slip under power")
		_check(rear_angle > front_angle, "expected power oversteer")


func _recovery(side: int, correction: float) -> void:
	await _reset()
	await _launch(50)
	car.ext_steer = side * 0.35
	car.ext_throttle = 0.2
	for tick in 80:
		await physics_frame
	car.ext_throttle = 1.0
	for tick in 132:
		await physics_frame
		_check_budget()
	var peak := car.angular_velocity.y * side
	var slip := rad_to_deg(absf(car.tires[2].slip_angle + car.tires[3].slip_angle) * 0.5)
	var stabilized := 0
	var opposite := 0.0
	var largest_slip := slip
	car.ext_throttle = 0.08
	for tick in 300:
		# Simulated driver unwinds the correction as yaw drops. Compare a
		# decisive correction with an insufficient one on the same slide.
		car.ext_steer = clampf(-car.angular_velocity.y * correction, -1.0, 1.0)
		await physics_frame
		_check_budget()
		var yaw := car.angular_velocity.y * side
		largest_slip = maxf(largest_slip, rad_to_deg(absf(car.tires[2].slip_angle)))
		opposite = minf(yaw, opposite)
		peak = maxf(yaw, peak)
		if absf(yaw) > 0.08 or absf(car.tires[2].slip_angle) > 0.04:
			stabilized = tick + 1
	if correction < 1.0:
		print("[RWD] weak correction, peak rear slip %.1f deg" % largest_slip)
		_check(largest_slip > 30, "weak steering automatically corrected a major slide")
		return
	print("[RWD] side %+d rear slip %.1f deg, peak yaw %.2f, reversal %.2f, recovery %.2fs" % [side, slip, peak, opposite, stabilized / 120.0])
	_check(slip > 8 and peak > 0.6 and peak < 2.5, "expected a controllable slide")
	_check(stabilized < 240 and opposite > -0.5, "slide failed to settle or snapped the other way")


func _loose() -> void:
	var previous := INF
	for surface in ["tarmac", "shoulder", "dirt"]:
		await _reset(surface)
		car.ext_throttle = 1.0
		for tick in 180:
			await physics_frame
			_check_budget()
		print("[%s] %s launch %.1f km/h" % [car.spec.drivetrain, surface, car.speed_kmh])
		_check(car.primary_surface == surface, "surface mismatch")
		_check(car.speed_kmh > 5.0 and car.speed_kmh < previous - 1.0, "expected less launch grip on " + surface)
		previous = car.speed_kmh
