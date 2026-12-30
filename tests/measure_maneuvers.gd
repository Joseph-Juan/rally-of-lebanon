extends SceneTree
## Fixed preview driver, dry pad. Higher-speed misses are measurements.
## Compare both steering directions with --fixed-fps 120.
## Append -- --slalom-ab for a paired Evo steering experiment.
var field: TestAirfield
var car: RallyVehicle
var failed := false
var adaptive := false

func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	field = TestAirfield.new()
	root.add_child(field)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	if "--adaptive" in OS.get_cmdline_user_args():
		adaptive = true
		car.set_car(CarSpec.create_for_index(0))
		car.traction_control = false
		var sweep := _open_trace("adaptive")
		var results := {}
		for kind in [DrivingTrial.Kind.SLALOM, DrivingTrial.Kind.LANE_CHANGE]:
			var best := 0.0
			var runs := []
			# Passing is not monotonic in speed. Test the entire grid.
			for target in [60, 70, 75, 80, 82, 84, 85, 86, 88, 90, 91, 92, 93, 94, 96, 100, 110, 115]:
				var left := await _drive(kind, -1, target, sweep)
				var right := await _drive(kind, 1, target, sweep)
				runs.append({"target": target, "left": left, "right": right})
				best = maxf(best, minf(left, right))
			var label := "slalom" if kind == DrivingTrial.Kind.SLALOM else "lane_change"
			print("[Adaptive] %s fastest clean both ways %.2f km/h" % [label, best])
			results[label] = {"best_both_kmh": best, "runs": runs}
			if best < 75.0:
				failed = true
		sweep.close()
		var report := FileAccess.open("res://.godot/adaptive.json", FileAccess.WRITE)
		report.store_string(JSON.stringify(results, "  "))
		report.close()
		quit(1 if failed else 0)
		return
	if "--slalom-ab" in OS.get_cmdline_user_args():
		car.set_car(CarSpec.create_for_index(0))
		car.traction_control = false
		for early in [false, true]:
			var profile := "early" if early else "baseline"
			print("Evo slalom driver: ", profile)
			var paired := _open_trace("slalom_" + profile)
			for side in [-1, 1]:
				for target in [80, 85, 90, 92, 94, 115]:
					await _drive(DrivingTrial.Kind.SLALOM, side, target, paired, early)
			paired.close()
		quit(1 if failed else 0)
		return
	var trace := _open_trace("trial_trace")
	for index in CarSpec.CAR_COUNT:
		car.set_car(CarSpec.create_for_index(index))
		for kind in [DrivingTrial.Kind.SLALOM, DrivingTrial.Kind.LANE_CHANGE]:
			for side in [-1, 1]:
				car.traction_control = true
				await _drive(kind, side, 60, trace)
				if index == 0:
					car.traction_control = false
					for target in [80, 85, 115]:
						await _drive(kind, side, target, trace)
	trace.close()
	if not failed:
		print("=== MANEUVER CHECKS PASSED ===")
	quit(1 if failed else 0)


func _open_trace(label: String) -> FileAccess:
	var trace := FileAccess.open("res://.godot/%s.csv" % label, FileAccess.WRITE)
	trace.store_line("car,tc,kind,side,target,tick,distance_m,speed_kmh,steer_deg,yaw_rad_s,beta_deg,g,left_load_n,right_load_n")
	return trace


func _path(d: float, kind: DrivingTrial.Kind) -> float:
	if kind == DrivingTrial.Kind.LANE_CHANGE:
		return -3.15 * (smoothstep(8.0, 40.0, d) - smoothstep(44.0, 78.0, d))
	var fade := smoothstep(-40, -8, d) * (1.0 - smoothstep(184, 201, d))
	return 1.25 * cos(PI * clampf(d, 0.0, 6.0 * DrivingTrial.STEP) / DrivingTrial.STEP) * fade


func _drive(kind: DrivingTrial.Kind, side: int, kmh: int, trace: FileAccess, early := false) -> float:
	var trial := DrivingTrial.new(kind, side)
	field.reset_run(car)
	car.ext_throttle = 0
	car.ext_steer = 0
	car.ext_brake = 1
	for tick in 100:
		await physics_frame
	var peak := 0.0
	var yaw := 0.0
	var beta := 0.0
	var transfer := 0.0
	var last_unsettled := 0
	var finish := -1
	for tick in 4800:
		await physics_frame
		var p := car.position - field.position
		var d := DrivingTrial.START - p.z
		trial.sample(Vector2(p.x,p.z),car.rotation.y,1.0/120)
		if trial.passed > 0:
			peak = maxf(peak, absf(car.lateral_g))
			yaw = maxf(yaw, absf(car.angular_velocity.y))
			beta = maxf(beta, absf(rad_to_deg(atan2(car.linear_velocity.dot(car.basis.x),car.forward_speed))))
			var slip := rad_to_deg(atan2(car.linear_velocity.dot(car.basis.x),car.forward_speed))
			if trial.passed == trial.rows.size():
				if finish < 0:
					finish = tick
				if absf(slip) > 2 or absf(car.angular_velocity.y) > 0.08:
					last_unsettled = tick - finish + 1
			var left := car.tires[0].load_n + car.tires[2].load_n
			var right := car.tires[1].load_n + car.tires[3].load_n
			transfer = maxf(transfer, maxf(left,right) / maxf(1,left+right))
			trace.store_line("%s,%s,%d,%d,%d,%d,%.3f,%.2f,%.3f,%.4f,%.3f,%.3f,%.1f,%.1f" % [
				car.spec.drivetrain, car.traction_control, kind, side, kmh, tick, d, car.speed_kmh,
				rad_to_deg(car.steer_angle_rad), car.angular_velocity.y, slip, car.lateral_g, left, right])
		if not trial.failure.is_empty() or (trial.complete and tick - finish > 240):
			break
		# Fixed preview driver. Only steer and operate the pedals.
		var blend := 1.0 if early else 0.0
		if adaptive and kind == DrivingTrial.Kind.SLALOM:
			blend = smoothstep(78.0, 90.0, car.speed_kmh)
		var look := maxf(6, car.speed_mps * lerpf(0.52, 0.49, blend))
		# Lead the lateral target so steering reverses sooner. The aim
		# point is a steering input cue, not the actual path of the car.
		var aim := lerpf(1.0, 0.8, blend) * _path(d+look+5.0*blend,kind)
		var ahead := Vector3(side * aim,0,p.z-look)
		var local := car.to_local(field.position+ahead)
		car.ext_steer = clampf(atan2(-5*local.x,local.length_squared()) / car.steering_limit(car.speed_mps),-1,1)
		var error := kmh/3.6 - car.speed_mps
		car.ext_throttle = clampf(0.15 + error*0.65,0,1)
		car.ext_brake = clampf(-error*0.4,0,1)
	print("%s %d %+d target %d entry %.1f avg %.1f rows %d %s g %.2f yaw %.2f slip %.2f load %.0f%% unsettled %.2f s" % [car.spec.drivetrain,kind,side,kmh,trial.entry_kmh,trial.speed_kmh,trial.passed,trial.failure,peak,yaw,beta,100*transfer,last_unsettled/120.0])
	if kmh == 60 and (not trial.complete or trial.speed_kmh < 55 or transfer < 0.55 or last_unsettled > 210):
		push_error("Failed clean reference pass or recovery")
		failed = true
	if not trial.complete and trial.failure.is_empty():
		push_error("Maneuver timed out")
		failed = true
	return trial.speed_kmh if trial.complete else 0.0
