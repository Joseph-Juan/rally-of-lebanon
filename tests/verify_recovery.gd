extends SceneTree
## --headless --fixed-fps 120. The scripted driver deliberately holds opposite
## lock after the car starts to straighten, then unwinds based on yaw rate.
var car: RallyVehicle
var pad: GamepadController
var failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _run() -> void:
	var ground := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1400, 1, 1400)
	col.shape = shape
	ground.add_child(col)
	ground.position.y = -0.5
	ground.set_meta("surface_type", "tarmac")
	root.add_child(ground)
	car = RallyVehicle.new()
	root.add_child(car)
	car.use_external_input = true
	for side in [-1, 1]:
		await _slide(side, 18, 0.65)
	await _slide(1, 0, 0.65)
	await _slide(1, 36, 0.65)
	# Also exercise the real stick curve and faster analog steering rate.
	pad = GamepadController.new()
	root.add_child(pad)
	pad.layout = GamepadController.Layout.YOUR_LAYOUT
	pad.pressure.midpoint = Vector2(0.5, 0.5)
	car.gamepad = pad
	car.use_external_input = false
	await _slide(1, 18, 0.65)
	await _slide(-1, 18, 1.0)
	await _slide(1, 36, 0.65)
	if not failed:
		print("=== HIGH SPEED RECOVERY CHECKS PASSED ===")
	quit(1 if failed else 0)


func _input_car(gas: float, steer: float, handbrake: bool = false) -> void:
	if car.use_external_input:
		car.ext_throttle = gas
		car.ext_steer = steer
		car.ext_handbrake = handbrake
		return
	# Invert the stick response to request the same steering after shaping.
	var raw := signf(steer) * (0.1 + 0.9 * pow(absf(steer), 1.0 / 1.4))
	# Keep the pressure reader live so R2 uses the faster analog pedal ramp.
	pad.pressure.ingest(PackedByteArray([0, 0, 0, roundi(gas * 255)]))
	pad.test_logical_override = {
		"r2": pad.pressure.pedals.y, "l2": 0.0,
		"steer_left": maxf(raw, 0), "steer_right": maxf(-raw, 0),
		"square": float(handbrake), "triangle": 0.0
	}


func _slide(side: int, delay: int, gas: float) -> void:
	car.reset_to_pose(Vector3.UP * 0.16, 0)
	_input_car(0, 0)
	for tick in 90:
		await physics_frame
	_input_car(1, 0)
	for tick in 1800:
		await physics_frame
		if car.speed_kmh >= 105:
			break
	_input_car(0.15, 0.39 * side)
	for tick in 42:
		await physics_frame
	_input_car(0.15, 0.39 * side, true)
	for tick in 24:
		await physics_frame
	var entry := car.speed_kmh
	var yaw_start := car.angular_velocity.y * side
	var opposite := 0.0
	var peak := 0.0
	var stable := 0
	var held := 0
	for tick in 420:
		var yaw := car.angular_velocity.y * side
		var beta := rad_to_deg(atan2(car.linear_velocity.dot(car.basis.x) * side, car.forward_speed))
		if held > 0 or yaw < yaw_start * 0.6:
			held += 1
		var steer := -0.85 * side if held <= delay else clampf(-car.angular_velocity.y, -1, 1)
		_input_car(gas, steer)
		peak = maxf(peak, beta)
		opposite = maxf(opposite, -beta)
		if absf(yaw) > 0.08 or absf(beta) > 2.3:
			stable = tick + 1
		await physics_frame
	print("[AWD] %s side %+d entry %.1f gas %.2f hold %d peak %.1f deg opposite %.1f deg unsettled ticks %d" % [
		"external" if car.use_external_input else "stick", side, entry, gas, delay, peak, opposite, stable])
	_check(entry > 95 and peak > 14 and peak < 27, "missing initial high-speed slide")
	if delay <= 18:
		var max_reversal := 7.0 if car.use_external_input else 4.0
		_check(opposite < max_reversal and stable < 220, "snap-back or slow recovery")
	else:
		_check(opposite > 8, "late correction no longer has consequences")
