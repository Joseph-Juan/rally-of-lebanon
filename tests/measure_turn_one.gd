extends SceneTree
## Cedar Field, mild, TC on. Run with --headless --fixed-fps 120.
## Exercise the pad input path without needing a controller or writing lap times.
var field: TestAirfield
var car: RallyVehicle
var pad: GamepadController
var line: RacingLine
var failed := false

# Route samples from the end of the straight to the exit of the long right.
const TURN_IN := 147
const FIRST_APEX := 175
const EXIT := 297


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	field = TestAirfield.new()
	root.add_child(field)
	line = RacingLine.new()
	field.add_child(line)
	line.setup(field.route)
	pad = GamepadController.new()
	root.add_child(pad)
	pad.layout = GamepadController.Layout.YOUR_LAYOUT
	pad.steer_deadzone = 0.1
	pad.pressure.midpoint = Vector2(0.5, 0.5)
	car = RallyVehicle.new()
	car.gamepad = pad
	root.add_child(car)
	car.traction_control = true
	for speed in [90, 95, 100, 110, 120]:
		await _drive(speed, -1)
	await _drive(95, -1, true)
	for board in [150, 100, 50, 0]:
		await _drive(90, board)
	await _drive(0, -1)
	await _drive(0, -1, false, 48)
	for index in range(1, CarSpec.CAR_COUNT):
		car.set_car(CarSpec.create_for_index(index))
		for speed in [95, 110]:
			await _drive(speed, -1)
		await _drive(0, -1, false, 48)
	if not failed:
		print("=== TURN ONE MEASUREMENTS COMPLETE ===")
	quit(1 if failed else 0)


func _controls(steer: float, gas: float, brake: float) -> void:
	# Invert the pad curve to request the calculated steering fraction.
	var raw := signf(steer) * (0.1 + 0.9 * pow(absf(steer), 1.0 / 1.4))
	pad.pressure.ingest(PackedByteArray([0, 0, roundi(brake * 255), roundi(gas * 255)]))
	pad.test_logical_override = {
		"r2": pad.pressure.pedals.y, "l2": pad.pressure.pedals.x,
		"steer_left": maxf(raw, 0), "steer_right": maxf(-raw, 0),
		"square": 0.0, "triangle": 0.0, "dpad_left": 0.0, "dpad_right": 0.0
	}


func _drive(kmh: int, board: int, power: bool = false, reaction_ticks: int = 0) -> void:
	field.reset_run(car)
	_controls(0, 0, 1)
	for tick in 100:
		await physics_frame
	var path := line._path
	var index := 0
	var entry := 0.0
	var apex := 0.0
	var front := 0.0
	var rear := 0.0
	var rack := 0.0
	var error := 0.0
	var off := false
	var brake_at := INF
	var brake_speed := 0.0
	var min_advice := INF
	var first_warning := INF
	var brake_tick := -1
	var front_usage := 0.0
	for tick in 4800:
		await physics_frame
		var p := car.position - field.position
		p.y = 0
		while index < EXIT and p.distance_squared_to(path[index+1]) < p.distance_squared_to(path[index]):
			index += 1
		if index >= TURN_IN:
			if entry == 0:
				entry = car.speed_kmh
			if index >= FIRST_APEX and apex == 0:
				apex = car.speed_kmh
			var near := Geometry3D.get_closest_point_to_segment(p, path[index-1], path[index+1])
			error = maxf(error, p.distance_to(near))
			var f := rad_to_deg(absf(car.tires[0].slip_angle) + absf(car.tires[1].slip_angle)) * 0.5
			# Compare axles at the same instant, before any tire leaves tarmac.
			if car.wheel_surfaces.count("tarmac") != 4:
				off = true
				break
			if f > front:
				front = f
				var force := 0.0
				var capacity := 0.0
				for wheel in 2:
					force += absf(car.tires[wheel].force.y)
					capacity += car.tires[wheel].limits.y
				front_usage = force / maxf(capacity, 1.0)
				rear = rad_to_deg(absf(car.tires[2].slip_angle) + absf(car.tires[3].slip_angle)) * 0.5
				rack = rad_to_deg(absf(car.steer_angle_rad))
			if index == EXIT:
				break

		# Pure pursuit on the same line that the game draws.
		var aim := index + 1
		while aim < path.size() - 1 and p.distance_to(path[aim]) < maxf(9, car.speed_mps * 0.44):
			aim += 1
		var local := car.to_local(field.position + path[aim])
		var steer := clampf(atan2(-5.0 * local.x, local.length_squared()) / car.steering_limit(car.speed_mps), -1, 1)
		var target := kmh / 3.6
		var remaining := p.z + 245.0
		if kmh == 0:
			var grip := 1.0
			for tire in car.tires:
				grip = minf(grip, tire.grip_scale())
			line.guide(car.position - field.position, -car.basis.z, car.speed_mps, grip * car.spec.mu_tarmac)
			if line.cue.is_empty():
				push_error("Guide lost on the approach")
				failed = true
				return
			target = line.target_kmh / 3.6
			if line.cue == "BRAKE" and brake_tick < 0:
				first_warning = remaining
				brake_tick = tick
			# Delay only the first brake application. Lift immediately on amber.
			if reaction_ticks > 0 and (brake_tick < 0 or tick < brake_tick + reaction_ticks):
				_controls(steer, 1.0 if line.cue == "GO" else 0.0, 0)
				continue
			if index <= FIRST_APEX:
				min_advice = minf(min_advice, line.target_kmh)
		elif (board >= 0 and remaining > board) or (power and index >= TURN_IN):
			target = 60.0
		var gas := clampf((target - car.speed_mps) * 0.8 + 0.105, 0, 1)
		var brake := clampf((car.speed_mps - target) * 0.65, 0, 1)
		if brake > 0.05 and brake_at == INF:
			brake_at = remaining
			brake_speed = car.speed_kmh
		_controls(steer, gas, brake)

	var label := "hold %d km/h" % kmh if board < 0 else "brake at %d m to %d km/h" % [board, kmh]
	if power:
		label += " then full gas at turn-in"
	if kmh == 0:
		label = "follow target (min %.1f km/h)" % min_advice
		if reaction_ticks > 0:
			label += ", BRAKE at %.1f m + %d ticks" % [first_warning, reaction_ticks]
	label = car.spec.drivetrain + " " + label
	var braking := "" if brake_at == INF else "brake %.1f m at %.1f km/h, " % [brake_at, brake_speed]
	print("[%s] %sentry %.1f, apex %.1f, max error %.2f m, front/rear %.1f/%.1f deg, steer %.1f deg, front lateral %.1f%%, off %s, index %d" % [
		label, braking, entry, apex, error, front, rear, rack, front_usage * 100, off, index])
	if (not off and index < EXIT) or not is_finite(error) or not is_finite(entry) or entry <= 0:
		push_error("Incomplete Turn 1 measurement")
		failed = true
	if board < 0 and kmh > 0 and absf(entry - kmh) > 3:
		push_error("Entry speed outside target range")
		failed = true
	if reaction_ticks > 0 and (brake_tick < 0 or brake_at == INF):
		push_error("Did not exercise the brake cue")
		failed = true
	if (kmh == 0 or (kmh <= 95 and board != 0 and not power)) and (off or error > 5.0):
		push_error("Missed the intended line in the reference run")
		failed = true
