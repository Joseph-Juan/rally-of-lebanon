extends SceneTree

var car: RallyVehicle


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var field := TestAirfield.new()
	root.add_child(field)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	var spawn := field.bump_spawn()
	var flat: Vector2 = await _drive(spawn.origin - Vector3.RIGHT * TestAirfield.BUMP_X)
	var bumps: Vector2 = await _drive(spawn.origin)
	print("Compression change / split (m) flat ", flat, " bumps ", bumps)
	var lane_ok := field.on_bumps(spawn.origin) and not field.on_bumps(TestAirfield.ORIGIN + TestAirfield.GRID)
	if not lane_ok or flat.x < 0 or bumps.x < flat.x + 0.004 or bumps.y < flat.y + 0.025:
		push_error("Suspension lane response missing")
		quit(1)
		return
	print("=== BUMP CHECKS PASSED ===")
	quit(0)


func _drive(start: Vector3) -> Vector2:
	car.reset_to_pose(start, 0.0)
	car.ext_throttle = 0
	for tick in 120:
		await physics_frame
	var response := Vector2.ZERO
	for tick in 3600:
		car.ext_throttle = clampf((11.1 + car.linear_velocity.z) * 0.5, 0, 1)
		await physics_frame
		var z := car.global_position.z
		if z < 155:
			response.x = maxf(response.x, absf(car.wheel_compression[0] - car.prev_compression[0]))
			response.y = maxf(response.y, absf(car.wheel_compression[0] - car.wheel_compression[1]))
		if z < -55:
			return response
	print(car.position, car.linear_velocity)
	return Vector2(-1, -1)
