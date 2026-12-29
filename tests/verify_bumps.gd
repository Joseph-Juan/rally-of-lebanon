extends SceneTree

var car: RallyVehicle


class Response:
	var entry_kph := 0.0
	var change := 0.0
	var split := 0.0
	var peak_g := 0.0
	var unloaded := 0
	var recovery_ticks := -1


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var field := TestAirfield.new()
	root.add_child(field)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	var start := field.bump_spawn().origin
	var passed := field.on_bumps(start) and not field.on_bumps(TestAirfield.ORIGIN + TestAirfield.GRID)
	for speed in [30, 60]:
		var flat: Response = await _drive(start - Vector3.RIGHT * TestAirfield.BUMP_X, speed)
		var bumps: Response = await _drive(start, speed)
		if bumps.change < flat.change + 0.004 or bumps.split < flat.split + 0.025:
			push_error("Suspension lane response missing at %d km/h" % speed)
			passed = false
		if bumps.peak_g < flat.peak_g + 0.1 or flat.unloaded > 0:
			push_error("Unexpected vertical acceleration or flat wheel unloading")
			passed = false
		if bumps.peak_g > (0.55 if speed == 30 else 0.70) or bumps.unloaded > (165 if speed == 30 else 385):
			push_error("Excess impact or wheel unloading at %d km/h" % speed)
			passed = false
		for run: Response in [flat, bumps]:
			if absf(run.entry_kph - speed) > 4 or run.recovery_ticks < 0:
				push_error("Missed target speed or suspension failed to settle")
				passed = false
	if passed:
		print("=== BUMP CHECKS PASSED ===")
	quit(0 if passed else 1)


func _drive(start: Vector3, speed: int) -> Response:
	car.reset_to_pose(start, 0.0)
	car.ext_throttle = 0
	for tick in 120:
		await physics_frame
	var result := Response.new()
	var elapsed := 0
	var stable := 0
	for tick in 4200:
		car.ext_throttle = clampf((speed / 3.6 + car.linear_velocity.z) * 0.5, 0, 1)
		await physics_frame
		var z := car.global_position.z
		if z >= 155:
			continue
		if z < 152 and result.entry_kph == 0:
			result.entry_kph = -car.linear_velocity.z * 3.6
		result.change = maxf(result.change, absf(car.wheel_compression[0] - car.prev_compression[0]))
		result.split = maxf(result.split, absf(car.wheel_compression[0] - car.wheel_compression[1]))
		result.peak_g = maxf(result.peak_g, absf(car.vertical_g))
		for tire in car.tires:
			if tire.load_n < 100:
				result.unloaded += 1
		# Rear axle clear of the last bump. Require 0.2 s of quiet travel at 120 Hz.
		if z < -49:
			elapsed += 1
			stable += 1
			for i in 4:
				if absf(car.wheel_compression[i] - car.prev_compression[i]) > 0.0001 or car.tires[i].load_n < 100:
					stable = 0
			if stable >= 24:
				result.recovery_ticks = elapsed - stable
				break
			if elapsed >= 144:
				break
	print("%s %.1f km/h change/split %.2f/%.2f mm peak %.3f g unloaded %d wheel ticks recovery %d ticks" % [
		"flat" if start.x == TestAirfield.ORIGIN.x else "bumps", result.entry_kph,
		result.change * 1000, result.split * 1000, result.peak_g, result.unloaded, result.recovery_ticks])
	return result
