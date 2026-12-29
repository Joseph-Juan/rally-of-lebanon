extends SceneTree
## Run with --headless --fixed-fps 120. No player records or game manager.
var field: TestAirfield
var car: RallyVehicle
var failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failed = true
		push_error(reason)


func _run() -> void:
	field = TestAirfield.new()
	root.add_child(field)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	_meter()
	await _pressure()
	for index in CarSpec.CAR_COUNT:
		car.set_car(CarSpec.create_for_index(index))
		for tc in [true, false]:
			await _launch(tc)
		await _lap()
	if not failed:
		print("=== ALL AIRFIELD CHECKS PASSED ===")
	quit(1 if failed else 0)


func _meter() -> void:
	var meter := field.skid
	var radius := Vector2(60, 0)
	var along := Vector2(0, 20)
	for i in 359:
		meter.sample(radius, along, 0.85)
	_check(meter.best_g == 0, "incomplete window scored")
	meter.sample(Vector2(63, 0), along, 1.0)
	_check(meter.count == 0, "outside ring")
	for i in 360:
		meter.sample(radius, along, 0.75)
	_check(is_equal_approx(meter.best_g, 0.75), "incorrect sustained g")
	meter.sample(radius, Vector2.RIGHT * 20, 1.5)
	_check(meter.count == 0 and meter.best_g > 0.7, "lost best or accepted radial shortcut")
	field.reset_run(car)
	_check(field.skid.best_g == 0, "score survived reset")


func _pressure() -> void:
	var pad := GamepadController.new()
	root.add_child(pad)
	pad._button_map = GamepadController.build_sdl_default_map()
	pad.layout = GamepadController.Layout.YOUR_LAYOUT
	pad.pressure.midpoint = Vector2(0.5, 0.5)
	# Replay intermediate bytes captured from the physical GUO HUA controller.
	pad.pressure.ingest(PackedByteArray([0, 0, 110]))
	pad.pressure.ingest(PackedByteArray([196]))
	pad.active_device = 0
	for key in ["l2", "r2"]:
		pad._curr_logical[key] = pad._read_logical_raw(key, 0)
	var inputs := pad.read_drive_inputs()
	_check(absf(inputs.brake - 110.0 / 255) < 0.001 and absf(inputs.throttle - 196.0 / 255) < 0.001, "partial pedal pressure lost")
	pad.pressure.stop()
	_check(not pad.pressure.available(), "stale trigger values after disconnect")
	print("[Pad] pressure replay gas %.3f brake %.3f" % [inputs.throttle, inputs.brake])
	pad.queue_free()
	await physics_frame


func _reset() -> void:
	field.reset_run(car)
	car.ext_throttle = 0.0
	car.ext_brake = 0.0
	car.ext_steer = 0.0
	for i in 100:
		await physics_frame
		field.tick(car, 1.0 / 120.0)
	_check(car.wheels_grounded == 4 and car.primary_surface == "tarmac", "grid contact")


func _launch(tc: bool) -> void:
	car.traction_control = tc
	await _reset()
	var grid := car.position
	car.ext_brake = 1.0
	for i in 36:
		await physics_frame
	car.ext_throttle = 1.0
	for i in 120:
		await physics_frame
	_check(car.launch_held and car.engine_rpm > 4000 and grid.distance_to(car.position) < 0.1, "brake launch crept or failed to rev")
	car.ext_brake = 0.0
	var peak := 0.0
	var coast := 0.0
	for i in 1800:
		await physics_frame
		field.tick(car, 1.0 / 120.0)
		if i < 90:
			peak = maxf(peak, car.wheelspin_speed)
			if car.spec.drivetrain != "AWD":
				var other := 0 if car.spec.drivetrain == "RWD" else 2
				coast = maxf(coast, absf(car.tires[other].omega * car.spec.wheel_radius - car.forward_speed))
		if car.speed_kmh >= 100.0:
			break
		_check(field.sprint == 0, "unfinished 0-100 displayed as a result")
	print("[%s TC=%s] launch peak wheel overspeed %.1f km/h, free axle error %.2f m/s, 0-100 %.2f s" % [car.spec.drivetrain, tc, peak * 3.6, coast, field.sprint])
	_check(peak > 0.6 and coast < 0.5 and car.speed_kmh >= 100 and field.sprint > 2.0 and field.running, "unexpected launch or timing")
	_check(field.last == 0.0, "straight launch registered a lap")
	if not tc:
		_check(field._marks.visible_instance_count > 0, "wheelspin left no marks")


func _lap() -> void:
	car.traction_control = true
	await _reset()
	var path := field.route
	var index := 0
	var max_error := 0.0
	for i in 24000:
		await physics_frame
		field.tick(car, 1.0 / 120.0)
		if field.last > 0:
			break
		if i%4 != 0:
			continue
		var p := Vector2(car.position.x - field.position.x, car.position.z)
		while index < path.size() - 2 and p.distance_to(path[index+1]) < p.distance_to(path[index]):
			index += 1
		if index > 0:
			max_error = maxf(max_error, p.distance_to(path[index]))
		var aim := index + 1
		while aim < path.size() - 1 and p.distance_to(path[aim]) < 5.0 + car.speed_mps * 0.58:
			aim += 1
		var ahead := path[aim] if aim < path.size() - 1 else path[4]
		var local := car.to_local(field.position + Vector3(ahead.x, 0, ahead.y))
		car.ext_steer = clampf(atan2(-5.0 * local.x, local.length_squared()) / car.steering_limit(car.speed_mps), -1, 1)
		var speed := 16.0 if index < 120 else 13.0
		car.ext_throttle = clampf((speed - car.speed_mps) * 0.35, 0, 0.6)
		car.ext_brake = clampf((car.speed_mps - speed) * 0.28, 0, 0.6)
	print("[%s] lap %.2f s, worst waypoint distance %.2fm" % [car.spec.drivetrain, field.last, max_error])
	_check(field.last > 90.0 and field.best == field.last and max_error < 5, "no clean timed lap")
	field.reset_run(car)
	_check(not field.running and field.last == 0 and field.best > 0, "reset lost session best")
