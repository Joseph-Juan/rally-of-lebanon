extends SceneTree
## Reproducible comparison, not a certification of the AWD prototype.
## --headless --fixed-fps 120 --script res://tests/measure_evo.gd
const MPH60 := 26.8224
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
	box.size = Vector3(700, 1, 700)
	collision.shape = box
	pad.add_child(collision)
	pad.position.y = -0.5
	root.add_child(pad)
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	await _straight()
	for side in [-1, 1]:
		await _circle(side)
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


func _straight() -> void:
	await _settle()
	car.ext_throttle = 1
	for i in 120:
		await physics_frame
	car.ext_brake = 0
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
	if sprint < 2 or sprint > 10 or not is_finite(stop) or stop < 20 or stop > 60 or car.linear_velocity.length() >= 0.05:
		failed = true


func _circle(side: int) -> void:
	await _settle()
	# Progressive 60 m radius sweep. Average sustained acceleration over
	# three seconds, ignoring windows that depart more than 2 m from the ring.
	var center := Vector2(60.0 * side, 0)
	var window := PackedFloat32Array()
	var sum := 0.0
	var best := 0.0
	for i in 4500:
		await physics_frame
		var radial := Vector2(car.position.x, car.position.z) - center
		var ahead := center + radial.normalized().rotated(side * 0.23) * 60.0
		var aim := car.to_local(Vector3(ahead.x, 0, ahead.y))
		car.ext_steer = clampf(atan2(-5.0 * aim.x, aim.length_squared()) / car.steering_limit(car.speed_mps), -1, 1)
		var target := minf(27, 14 + i * DT * 0.47)
		car.ext_throttle = clampf(0.4 * (target - car.speed_mps), 0, 0.75)
		car.ext_brake = clampf((car.speed_mps - target) * 0.2, 0, 1)
		if absf(radial.length() - 60) > 2:
			break
		var sample := side * car.lateral_g
		window.append(sample)
		sum += sample
		if window.size() > 360:
			sum -= window[window.size() - 361]
		if window.size() >= 360:
			best = maxf(best, sum / 360)
	print("[Evo] 60 m radius, side %+d, best 3 s lateral %.3f g" % [side, best])
	if best < 0.65 or best > 1.2:
		failed = true
