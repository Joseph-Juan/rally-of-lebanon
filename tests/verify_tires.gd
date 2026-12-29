extends SceneTree
## Isolated contact tests with known wheel loads, spin and a stationary chassis.
var failed := false


func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var spec := CarSpec.create_for_index(0)
	_combined_slip(spec)
	var dt := 1.0 / 120.0
	var tire := RallyTire.new()
	var other := RallyTire.new()
	tire.tread_c = 4
	tire.core_c = 4
	var cold := tire.grip_scale()
	# Spin the tread at 18 m/s under a known normal load for 22 s.
	for tick in 2640:
		tire.omega = 18.0 / spec.wheel_radius
		tire.step(spec, dt, Vector2.ZERO, 3500, 1, 0.014, 930, 0, false)
		other.step(spec, dt, Vector2.ZERO, 3500, 1, 0.014, 0, 0, false)
		if tick == 660:
			_check(tire.grip_scale() > cold + 0.08, "warming should help a cold tire")
	var hot := tire.tread_c
	var grip := tire.grip_scale()
	_check(hot > 95 and grip < 0.94 and other.tread_c < 24, "hot tire must lose grip independently")
	_check(tire.core_c < hot and tire.core_c > 4, "carcass temperature should lag the tread")
	for tick in 3000:
		tire.omega = 20.0 / spec.wheel_radius
		tire.step(spec, dt, Vector2(20, 0), 3500, 1, 0.014, 15, 0, false)
	_check(tire.tread_c < hot and tire.grip_scale() > grip, "rolling recovery")
	print("Loaded spin %.1f C, rolling recovery %.1f C, grip factors cold %.3f hot %.3f recovered %.3f" % [hot, tire.tread_c, cold, grip, tire.grip_scale()])
	var sensor := TriggerPressure.new()
	sensor.ingest(PackedByteArray([0, 0, 120, 90, 120, 90, 204, 110]))
	sensor.midpoint = sensor.pedals
	_check(sensor.level_count(0) == 3 and sensor.level_count(1) == 3, "count distinct pressure levels")
	_check(sensor.mapped(0) == 0.5 and sensor.mapped(1) == 0.5, "individual half travel")
	var prev := -1.0
	for i in 256:
		sensor.ingest(PackedByteArray([i, 255 - i]))
		_check(sensor.mapped(0) > prev, "non-monotonic L2")
		prev = sensor.mapped(0)
	_check(sensor.mapped(0) == 1 and sensor.mapped(1) == 0, "endpoints after calibration")
	sensor.stop()
	_check(sensor.level_count(0) == 0, "old levels after reconnect")
	await _donuts()
	if not failed:
		print("=== TIRE AND PEDAL CHECKS PASSED ===")
	quit(1 if failed else 0)


func _combined_slip(spec: CarSpec) -> void:
	var wheel := RallyTire.new()
	var dt := 1.0 / 120
	var previous := 0.0
	for tick in 180:
		var sliding := tick < 60
		wheel.omega = (8.0 if sliding else 18.0) / spec.wheel_radius
		wheel.step(spec, dt, Vector2(20, 5), 3400, spec.mu_tarmac, 0.014, 0, 600, false,
			22, 30, spec.mu_tarmac_longitudinal)
		_check(wheel.force.x < 0 and wheel.force.y < 0, "braking and cornering forces must oppose slip")
		_check((wheel.force / wheel.limits).length() <= 1.0001, "combined grip exceeded")
		_check(absf(wheel.slide_loss - previous) < 0.02, "discontinuous recovery")
		if tick == 59:
			_check(wheel.slide_loss > 0.09, "no breakaway")
		previous = wheel.slide_loss
	_check(wheel.slide_loss < 0.025, "tire failed to recover")


func _donuts() -> void:
	var field := TestAirfield.new()
	root.add_child(field)
	var car := RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	car.set_car(CarSpec.create_for_index(2))
	car.traction_control = false
	car.reset_to_pose(TestAirfield.ORIGIN + Vector3(TestAirfield.PAD.x, 0.16, TestAirfield.PAD.y), 0)
	car.ext_brake = 1
	for i in 120:
		await physics_frame
	car.ext_throttle = 1
	for i in 120:
		await physics_frame
	car.ext_steer = 0.9
	car.ext_brake = 0
	for i in 2400:
		await physics_frame
	var front := car.tires[0]
	var rear := car.tires[2]
	print("RWD 20 s donuts FL %.1f C RL %.1f C RL grip %.3f" % [front.tread_c, rear.tread_c, rear.grip_scale()])
	_check(car.primary_surface == "tarmac" and absf(car.angular_velocity.y) > 0.7, "lost skid pad or rotation")
	_check(rear.tread_c > front.tread_c + 50 and rear.grip_scale() < front.grip_scale(), "driven wheel failed to overheat")
	field.reset_run(car)
	_check(car.tires[2].tread_c == car.air_c, "reset left hot tires")
