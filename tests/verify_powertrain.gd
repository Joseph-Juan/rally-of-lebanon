extends SceneTree
## Isolated shaft tests plus a real 120 Hz manual shift on flat tarmac.
const Motor = preload("res://scripts/vehicles/powertrain.gd")
const DT := 1.0 / 120.0
var failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		push_error(reason)
		failed = true


func _run() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(30, 1, 600)
	shape.shape = box
	ground.add_child(shape)
	ground.position.y = -0.5
	ground.set_meta("surface_type", "tarmac")
	root.add_child(ground)
	var car := RallyVehicle.new()
	car.use_external_input = true
	car.auto_transmission = false
	root.add_child(car)
	for index in CarSpec.CAR_COUNT:
		var spec := CarSpec.create_for_index(index)
		_bench(spec)
		_energy(spec, 2)
		_energy(spec, -1)
		car.set_car(spec)
		await _road(car)
	if not failed:
		print("=== POWERTRAIN CHECKS PASSED ===")
	quit(1 if failed else 0)


func _bench(spec: CarSpec) -> void:
	var motor := Motor.new()
	var rpm := 4000.0
	var previous := 0.0
	for pedal in [0.0, 0.30, 0.50, 1.0]:
		var nm: float = pedal * spec.sample_engine_torque(rpm, pedal)
		_check(pedal == 0 or nm > previous, "non-monotonic part throttle")
		previous = nm
	for tick in 120:
		motor.rpm = rpm # fixed-speed dynamometer
		_check(motor.begin_step(spec, DT, 0, 0, 1, 0, false, false, false) == 0.0, "neutral torque")
		motor.finish_step(spec, DT, 0)
		if tick == 5:
			_check(motor.boost_bar < 0.3, "instant boost")
	var hot := motor.boost_bar
	for tick in 12:
		var before := motor.rpm
		motor.begin_step(spec, DT, 0, 0, 0, 0, false, false, false)
		motor.finish_step(spec, DT, 0)
		_check(motor.rpm < before and motor.engine_nm < 0, "free engine failed to slow")
	if spec.max_boost_bar > 0:
		_check(absf(hot - spec.max_boost_bar) < 0.02 and motor.boost_bar < 0.15 and motor.spool > 0.5, "rotor / bypass response")
		var cold := Motor.new()
		for tick in 10:
			cold.rpm = rpm
			motor.rpm = rpm
			for m: Motor in [motor, cold]:
				m.begin_step(spec, DT, 0, 0, 1, 0, false, false, false)
				m.finish_step(spec, DT, 0)
		_check(motor.boost_bar > cold.boost_bar + 0.2, "no residual spool after brief lift")
		print("[AWD] 83 ms roll-on after short lift %.2f bar vs cold %.2f bar" % [motor.boost_bar, cold.boost_bar])
	else:
		_check(hot == 0.0 and motor.spool == 0.0, "naturally aspirated engine built boost")
	var drive := spec.centre_lock_nm(800, 15, false, DT)
	var coast := spec.centre_lock_nm(-800, 15, false, DT)
	if spec.drivetrain == "AWD":
		_check(drive > coast and coast > 0 and drive == -spec.centre_lock_nm(-800, -15, true, DT), "centre ramp sign")
		_check(absf(spec.centre_lock_nm(5000, 0.01, false, DT)) <= spec.wheel_inertia * 0.01 / DT, "centre overshoot")
	else:
		_check(drive == 0 and coast == 0, "unexpected centre transfer")


func _energy(spec: CarSpec, gear: int) -> void:
	# Free wheels, closed throttle. Test the clutch in both directions
	# without tire losses masking a speed or efficiency sign mistake.
	var f := spec.front_share()
	var inertia := 2.0 * spec.wheel_inertia / (f * f + (1.0 - f) * (1.0 - f))
	for start in [3500.0, 5500.0]:
		var motor := Motor.new()
		motor.rpm = 4500.0
		var shaft: float = start / (spec.ratio(gear) * Motor.TO_RPM)
		var last := 0.5 * (inertia * shaft * shaft + spec.engine_inertia * pow(motor.rpm / Motor.TO_RPM, 2))
		for tick in 40:
			var output := motor.begin_step(spec, DT, gear, shaft, 0, 0, false, false, false)
			shaft += output * DT / inertia
			shaft += motor.finish_step(spec, DT, shaft) / inertia
			var energy := 0.5 * (inertia * shaft * shaft + spec.engine_inertia * pow(motor.rpm / Motor.TO_RPM, 2))
			_check(energy < last and motor.rpm > 1500, "coast created energy")
			_check(absf(motor.clutch_nm) <= spec.clutch_capacity_nm * motor.clutch + 0.01, "clutch capacity")
			if tick >= 18:
				_check(absf(motor.slip_rpm) < 0.1 and motor.clutch_nm < 0, "coast chatter")
			last = energy


func _road(car: RallyVehicle) -> void:
	car.ext_throttle = 0
	car.ext_brake = 1
	car.reset_to_pose(Vector3.UP * 0.16, 0)
	_check(car.motor.clutch == 0 and car.motor.spool == 0 and car.motor.cut_left == 0, "reset")
	for tick in 100:
		await physics_frame
	car.ext_brake = 0
	car.ext_throttle = 1
	for tick in 1200:
		await physics_frame
		if car.speed_kmh > 44:
			break
	_check(car.speed_kmh > 44 and car.current_gear == 1, "manual first")
	_check(car.request_shift(2) and not car.request_shift(3), "shift interlock")
	var open_ticks := 0
	var bite := false
	for tick in 70:
		await physics_frame
		if car.motor.clutch == 0:
			open_ticks += 1
			_check(car.motor.clutch_nm == 0.0, "cut still transmitted torque")
		elif car.motor.clutch < 1.0:
			bite = true
	_check(absf(open_ticks * DT - car.spec.shift_open_s) <= 2 * DT and bite and absf(car.motor.slip_rpm) < 2, "shift phases")
	for tick in 1000:
		await physics_frame
		if car.speed_kmh > 76:
			break
	_check(car.speed_kmh > 76 and not car.request_shift(1), "over-rev downshift accepted")
	var partial_nm := 0.0
	for pedal in [0.3, 0.5, 0.0]:
		car.ext_throttle = pedal
		for tick in 50:
			await physics_frame
		_check(absf(car.throttle_in - pedal) < 0.001, "partial pedal changed")
		if pedal > 0.0:
			_check(car.motor.clutch_nm > partial_nm, "partial torque failed to rise")
			partial_nm = car.motor.clutch_nm
	_check(car.motor.clutch_nm < 0 and car.longitudinal_g < 0.0, "no engine braking")
	var coast := car.motor.clutch_nm
	car.ext_brake = 0.4
	for tick in 360:
		await physics_frame
		if car.speed_kmh < 42:
			break
	car.ext_brake = 0.0
	var before := car.engine_rpm
	_check(car.request_shift(1), "safe downshift rejected")
	for tick in 8:
		await physics_frame
	_check(car.engine_rpm > before + 200 and car.motor.clutch_nm == 0.0, "missing blip")
	print("[%s] cut %d ticks, overrun %.1f Nm, downshift blip +%.0f rpm" % [car.spec.drivetrain, open_ticks, coast, car.engine_rpm - before])
