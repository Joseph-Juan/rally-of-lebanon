extends SceneTree
## Flat open-loop tests at 120 Hz, without path following or steering assists.
var car: RallyVehicle
var failed := false
var trace: FileAccess


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok and not failed:
		failed = true
		push_error(car.spec.drivetrain + " " + label)


func _run() -> void:
	var road := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600, 1, 900)
	shape.shape = box
	road.add_child(shape)
	road.position.y = -0.5
	road.set_meta("surface_type", "tarmac")
	root.add_child(road)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	if "--trace" in OS.get_cmdline_user_args():
		trace = FileAccess.open("res://.godot/braking.csv", FileAccess.WRITE)
		trace.store_line("car,turn,tick,kph,brake,yaw_rad_s,wheel,load_n,brake_nm,slip,angle_rad,relief,surface")
	for index in CarSpec.CAR_COUNT:
		car.set_car(CarSpec.create_for_index(index))
		_bench()
		road.set_meta("surface_type", "tarmac")
		await _stop()
		var left := await _trail(1)
		var right := await _trail(-1)
		_check(absf(left - right) < 0.5, "asymmetric trail braking")
		road.set_meta("surface_type", "dirt")
		await _stop(true)
	await _check_feedback()
	await _check_left_foot_braking()
	if not failed:
		print("=== BRAKING CHECKS PASSED ===")
	quit(1 if failed else 0)


func _bench() -> void:
	var spec := car.spec
	var dt := 1.0 / 120.0
	var wheel := RallyTire.new()
	for pedal in [0.3, 0.45, 0.8, 1.0]:
		var rear := spec.brake_request_nm(false, pedal)
		var linear: float = 0.5 * spec.wheel_radius * spec.brake_force_rear * pedal
		_check(is_equal_approx(rear, linear) if pedal <= 0.45 else rear < linear, "proportioning valve")
	for direction in [-1.0, 1.0]:
		var velocity := Vector2(20.0 * direction, 0)
		wheel.omega = velocity.x / spec.wheel_radius * 0.60
		wheel.step(spec, dt, velocity, 3000, 1, 0, 0, 900, true)
		# Compare valve pressure at the end of each tick, not the average
		# torque over several substeps on the way down.
		var relieved := wheel._pressure_nm
		_check(wheel.abs_dump and relieved < 900, "no pressure dump")
		for i in 2:
			wheel.omega = velocity.x / spec.wheel_radius
			wheel.step(spec, dt, velocity, 3000, 1, 0, 0, 900, true)
			if i == 0:
				_check(is_equal_approx(wheel._pressure_nm, relieved), "missing pressure hold")
		_check(wheel._pressure_nm > relieved and wheel._pressure_nm < 900, "reapply must be gradual")
		wheel.step(spec, dt, velocity, 3000, 1, 0, 0, 0, true)
		_check(wheel.brake_nm == 0 and wheel.abs_relief == 0, "pedal release")
		for service in [0.0, 250.0]:
			var request: float = spec.handbrake_force * spec.wheel_radius * 0.5 + service
			for tick in 24:
				wheel.step(spec, dt, velocity, 3000, 1, 0, 0, request, false)
			_check(is_zero_approx(wheel.omega) and is_equal_approx(wheel.brake_nm, request) and not wheel.abs_dump, "rear handbrake bypass")


func _check_feedback() -> void:
	car.reset_to_pose(Vector3.UP, 0.0)
	_check(GamepadController.vibration_levels(car) == Vector2.ZERO, "stale vibration")
	var wheel := car.tires[0]
	for lateral in [0.0, 1.0, 2.5]:
		for tick in 30:
			wheel.omega = 25.0 / car.spec.wheel_radius
			wheel.step(car.spec, 1.0 / 120, Vector2(25, lateral), 3500, 1, 0, 0, 0, true)
		if lateral <= 1.0:
			_check(wheel.scrub_intensity() < 0.01, "ordinary driving scrub cue at vy=%.1f" % lateral)
	var cue := wheel.scrub_intensity()
	_check(cue > 0.15, "no near-limit scrub warning")
	car.axle_scrub = Vector2(cue, 0)
	var front := GamepadController.vibration_levels(car)
	car.axle_scrub = Vector2(0, cue)
	var rear := GamepadController.vibration_levels(car)
	_check(front.x > front.y and rear.y > rear.x, "indistinguishable axle cues")
	wheel.step(car.spec, 1.0 / 120, Vector2.ZERO, 0, 0, 0, 0, 0, false)
	_check(wheel.scrub_intensity() == 0.0, "airborne scrub")
	var pad := GamepadController.new()
	pad.vibration_level = GamepadController.VibLevel.MEDIUM
	pad.vibration_enabled = true
	var seq: Array[String] = []
	for step_i in 4:
		seq.append(pad.cycle_vibration_level())
	_check(seq == ["HIGH", "OFF", "LOW", "MEDIUM"], "vibration cycle mismatch: %s" % str(seq))
	_check(pad.vibration_enabled and pad.vibration_level == GamepadController.VibLevel.MEDIUM, "vibration restored wrong level")
	pad.free()


func _check_left_foot_braking() -> void:
	car.set_car(CarSpec.create_for_index(0))
	car.traction_control = true
	var results := {}
	for th in [0.0, 0.55]:
		await _entry(85.0)
		car.ext_brake = 0.28
		car.ext_throttle = th
		for tick in 36:
			await physics_frame
		results[th] = {"boost": car.boost_bar, "centre": absf(car.centre_transfer_nm)}
	print("[AWD] LFB boost/centre: brake-only %.2f bar / %.1f Nm vs LFB %.2f bar / %.1f Nm" % [
		results[0.0]["boost"], results[0.0]["centre"], results[0.55]["boost"], results[0.55]["centre"]
	])
	_check(float(results[0.55]["boost"]) > float(results[0.0]["boost"]) + 0.15, "LFB failed to retain turbo boost")
	_check(float(results[0.55]["centre"]) > 0.5, "LFB lost AWD center coupling")


func _entry(target: float) -> void:
	car.reset_to_pose(Vector3.UP * 0.16, 0)
	car.ext_throttle = 0
	car.ext_brake = 0
	car.ext_steer = 0
	for i in 120:
		await physics_frame
	car.ext_throttle = 1
	for i in 3000:
		await physics_frame
		if car.speed_kmh >= target:
			break
	_check(car.speed_kmh >= target, "failed to reach entry speed")
	car.ext_throttle = 0


func _sample(side: int, tick: int) -> void:
	for i in 4:
		var t := car.tires[i]
		if t.load_n > 100:
			_check((t.force / t.limits).length() < 1.0001, "combined grip exceeded")
			if car.speed_kmh > 25:
				_check(t.omega * car.spec.wheel_radius > car.forward_speed * 0.50, "wheel lock at speed")
		if trace:
			trace.store_line("%s,%d,%d,%.2f,%.3f,%.4f,%d,%.1f,%.1f,%.4f,%.4f,%.3f,%s" % [
				car.spec.drivetrain, side, tick, car.speed_kmh, car.brake_in, car.angular_velocity.y,
				i, t.load_n, t.brake_nm, t.slip_ratio, t.slip_angle, t.abs_relief, t.surface])


func _stop(loose := false) -> void:
	await _entry(110.0)
	var pulse := 0.0
	car.ext_brake = 1
	var line := INF
	var load := Vector2.ZERO
	var slip := Vector2.ZERO
	var relief := Vector2.ZERO
	var count := 0
	# At roughly 0.5 g a dirt stop from 110 km/h takes over six seconds.
	for tick in 960:
		var before := -car.linear_velocity.z * 3.6
		var z := car.position.z
		await physics_frame
		var after := -car.linear_velocity.z * 3.6
		_sample(0, tick)
		pulse = maxf(pulse, car.abs_pulse)
		if before > 100 and after <= 100:
			line = lerpf(z, car.position.z, inverse_lerp(before, after, 100.0))
		if after > 50 and after < 90:
			count += 2
			for i in 4:
				var t := car.tires[i]
				var axle := i >> 1
				load[axle] += t.load_n
				slip[axle] -= t.slip_ratio
				relief[axle] += t.abs_relief
		if car.speed_kmh < 0.2:
			break
	var distance := line - car.position.z
	_check(distance > (54 if loose else 32) and distance < (85 if loose else 38) and car.speed_kmh < 0.2 and count > 0, "100-0 distance")
	_check(pulse > 0.5, "no ABS feedback")
	_check(absf(car.position.x) < 0.2, "braking drift")
	slip /= maxf(count, 1)
	relief /= maxf(count, 1)
	print("[%s] %s 100-0 %.2f m, front load %.1f%%, F/R slip %.3f/%.3f, relief %.1f/%.1f%%" % [
		car.spec.drivetrain, car.primary_surface, distance, 100 * load.x / (load.x + load.y), slip.x, slip.y, 100 * relief.x, 100 * relief.y])


func _trail(side: int) -> float:
	await _entry(95.0)
	var peak := 0.0
	var yaw := 0.0
	for tick in 360:
		car.ext_brake = 0.64 * (1.0 - smoothstep(30, 165, tick))
		car.ext_steer = side * 0.23 * smoothstep(18, 105, tick) * (1.0 - smoothstep(175, 240, tick))
		await physics_frame
		_sample(side, tick)
		peak = maxf(peak, side * car.angular_velocity.y)
		yaw = maxf(yaw, side * rad_to_deg(car.rotation.y))
		if tick > 170:
			for t in car.tires:
				_check(t.brake_nm < 0.01, "residual brake after release")
	_check(peak > 0.15 and peak < 0.9 and absf(car.angular_velocity.y) < 0.05 and yaw < 60, "unstable trail braking")
	print("[%s] trail %+d peak %.3f rad/s, heading %.2f deg, exit %.1f km/h" % [car.spec.drivetrain, side, peak, yaw, car.speed_kmh])
	return yaw
