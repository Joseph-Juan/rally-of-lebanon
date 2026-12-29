extends SceneTree
## Conservative centerline driver for checking stage continuity with real tire
## inputs. Runs without GameManager so it cannot write records or ghosts.
var world: ZanWorldBuilder
var car: RallyVehicle


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	world = ZanWorldBuilder.new()
	root.add_child(world)
	if not world.load_and_build():
		quit(1)
		return
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	for index in CarSpec.CAR_COUNT:
		car.set_car(CarSpec.create_for_index(index))
		if not await _drive():
			quit(1)
			return
	print("=== ALL STAGE DRIVES PASSED ===")
	quit(0)


func _drive() -> bool:
	var pose := world.get_ss1_start_pose()
	car.reset_to_pose(pose.pos, pose.yaw)
	car.ext_throttle = 0.0
	car.ext_brake = 0.0
	car.ext_steer = 0.0
	for i in 120:
		await physics_frame
	var path := world.ss1_points
	var index := 1
	var max_error := 0.0
	var peak := 0.0
	var peak_vertical := 0.0
	for tick in 36000:
		await physics_frame
		peak_vertical = maxf(peak_vertical, absf(car.vertical_g))
		if tick % 4 != 0:
			continue
		var pos := car.position
		while index < path.size() - 2 and pos.distance_squared_to(path[index + 1]) < pos.distance_squared_to(path[index]):
			index += 1
		var nearest := Geometry3D.get_closest_point_to_segment(pos, path[index - 1], path[index])
		var next := Geometry3D.get_closest_point_to_segment(pos, path[index], path[index + 1])
		var error := minf(pos.distance_to(nearest), pos.distance_to(next))
		max_error = maxf(max_error, error)
		peak = maxf(peak, car.speed_kmh)
		if error > 3.0 or car.basis.y.y < 0.75 or not pos.is_finite():
			push_error("Off course %s at %d, error %.2f, speed %.1f" % [car.spec.drivetrain, index, error, car.speed_kmh])
			return false
		if index >= path.size() - 2 and pos.distance_to(path[-1]) < 3.0:
			print("[%s] SS1 peak vertical acceleration %.3f g" % [car.spec.drivetrain, peak_vertical])
			if car.spec.drivetrain == "AWD" and peak_vertical > 0.60:
				push_error("Excessive vertical jolt on the conservative SS1 drive")
				return false
			print("[%s] SS1 complete in %.1fs, peak %.1f km/h, max centerline distance %.2fm" % [car.spec.drivetrain, tick / 120.0, peak, max_error])
			return true
		# Pure pursuit with a velocity-dependent lookahead and an early lift
		# for bends. No position, speed or orientation corrections.
		var aim := index + 1
		while aim < path.size() - 1 and pos.distance_to(path[aim]) < 4.0 + car.speed_mps * 0.45:
			aim += 1
		var local := car.to_local(path[aim])
		var steer := atan2(-2.0 * 2.5 * local.x, local.length_squared())
		var ahead := mini(aim + 4, path.size() - 1)
		var bend := (path[aim] - pos).angle_to(path[ahead] - path[aim])
		var target := clampf(15.0 - 17.0 * bend, 6.0, 15.0)
		car.ext_steer = clampf(steer / car.steering_limit(car.speed_mps), -1.0, 1.0)
		car.ext_throttle = clampf((target - car.speed_mps) * 0.42, 0.0, 0.85)
		car.ext_brake = clampf((car.speed_mps - target) * 0.30, 0.0, 0.7)
	push_error("Stage timeout at %d" % index)
	return false
