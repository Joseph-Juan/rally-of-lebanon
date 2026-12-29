extends SceneTree
## Reproducible comparison, not a certification of the AWD prototype.
## --headless --fixed-fps 120 --script res://tests/measure_evo.gd
const MPH60 := 26.8224
const QUARTER_MILE_M := 402.336
const DT := 1.0 / 120.0
var car: RallyVehicle
var failed := false


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var pad := StaticBody3D.new()
	pad.set_meta("surface_type", "tarmac")
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(700, 1, 1100)
	collision.shape = box
	pad.add_child(collision)
	pad.position.y = -0.5
	root.add_child(pad)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	await _straight()
	for lookahead in [0.23, 0.145]:
		var left := await _circle(-1, lookahead)
		var right := await _circle(1, lookahead)
		if absf(left - right) > 0.02:
			push_error("Asymmetric grip on a level pad")
			failed = true
	for tc in [true, false]:
		await _quarter_mile(tc)
	if not failed:
		print("=== EVO MEASUREMENTS COMPLETE ===")
	quit(1 if failed else 0)


func _settle() -> void:
	car.ext_throttle = 0
	car.ext_steer = 0
	car.ext_brake = 1
	car.reset_to_pose(Vector3.UP * 0.16, 0)
	for i in 120:
		await physics_frame


func _launch() -> void:
	await _settle()
	car.ext_throttle = 1
	for i in 120:
		await physics_frame
	car.ext_brake = 0


func _quarter_mile(tc: bool) -> void:
	car.traction_control = tc
	await _launch()
	var origin_z := car.position.z
	for i in 2400:
		var before := origin_z - car.position.z
		var speed := -car.linear_velocity.z
		await physics_frame
		var after := origin_z - car.position.z
		if after < QUARTER_MILE_M:
			continue
		# Clock from brake release. Report instantaneous speed at the line.
		var fraction := inverse_lerp(before, after, QUARTER_MILE_M)
		var elapsed := (i + fraction) * DT
		var mph := lerpf(speed, -car.linear_velocity.z, fraction) / 0.44704
		print("[Evo TC=%s] quarter mile %.3f s at %.2f mph" % [tc, elapsed, mph])
		if not is_finite(elapsed) or not is_finite(mph) or mph <= 0:
			failed = true
		return
	push_error("Evo failed to reach the quarter mile within 20 seconds")
	failed = true


func _straight() -> void:
	await _launch()
	var sprint := 0.0
	for i in 1800:
		var before := car.linear_velocity.length()
		await physics_frame
		var after := car.linear_velocity.length()
		if before < MPH60 and after >= MPH60:
			sprint = (i + inverse_lerp(before, after, MPH60)) * DT
		if after > 30.0:
			break
	car.ext_throttle = 0
	car.ext_brake = 1
	var start := Vector3.INF
	for i in 1000:
		var before := car.linear_velocity.length()
		var pos := car.position
		await physics_frame
		var after := car.linear_velocity.length()
		if before > MPH60 and after <= MPH60:
			start = pos.lerp(car.position, inverse_lerp(before, after, MPH60))
		if after < 0.05:
			break
	var stop := car.position.distance_to(start)
	print("[Evo] 0–60 mph %.2f s from brake release, 60–0 %.2f m with brakes already applied" % [sprint, stop])
	if sprint < 4.0 or sprint > 5.3 or not is_finite(stop) or stop < 29 or stop > 36 or car.linear_velocity.length() >= 0.05:
		failed = true


func _circle(side: int, lookahead: float) -> float:
	await _settle()
	# Progressive 60 m radius sweep. Average sustained acceleration over
	# three seconds, ignoring windows that depart more than 2 m from the ring.
	var center := Vector2(60.0 * side, 0)
	var meter := TestAirfield.SkidMeter.new()
	for i in 4500:
		await physics_frame
		var radial := Vector2(car.position.x, car.position.z) - center
		var ahead := center + radial.normalized().rotated(side * lookahead) * 60.0
		var aim := car.to_local(Vector3(ahead.x, 0, ahead.y))
		car.ext_steer = clampf(atan2(-5.0 * aim.x, aim.length_squared()) / car.steering_limit(car.speed_mps), -1, 1)
		var target := minf(27, 14 + i * DT * 0.47)
		car.ext_throttle = clampf(0.4 * (target - car.speed_mps), 0, 0.75)
		car.ext_brake = clampf((car.speed_mps - target) * 0.2, 0, 1)
		if absf(radial.length() - 60) > 2:
			break
		meter.sample(radial, Vector2(car.linear_velocity.x, car.linear_velocity.z), car.lateral_g)
	var best := meter.best_g
	print("[Evo] 60 m radius, %.1f m lookahead, side %+d, best 3 s lateral %.3f g" % [60 * lookahead, side, best])
	if best < 0.85 or best > 1.08:
		failed = true
	return best
