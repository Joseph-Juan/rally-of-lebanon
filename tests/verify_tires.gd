extends SceneTree
## Isolated contact tests with known wheel loads, spin and a stationary chassis.
var failed := false


func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var spec := CarSpec.create_for_index(0)
	_combined_slip(spec)
	_surface_profiles(spec)
	_pressure_and_wear(spec)
	_optional_wear(spec)
	var airborne := RallyTire.new()
	airborne.step(spec, 1.0 / 120.0, Vector2.ZERO, 0, 0, 0, 0, 0, false, 22, 30, -1, "none")
	_check(airborne.surface == "none" and airborne.force == Vector2.ZERO, "stale road contact in air")
	await _camber_symmetry(spec)
	await _split_grip_braking()
	var dt := 1.0 / 120.0
	var tire := RallyTire.new()
	var other := RallyTire.new()
	tire.tread_c = 4
	tire.core_c = 4
	var cold := tire.grip_scale()
	# Spin the tread at 18 m/s under a known normal load for 22 s.
	for tick in 2640:
		tire.omega = 18.0 / spec.wheel_radius
		tire.step(spec, dt, Vector2.ZERO, 3500, 1, 0.014, 930, 0, false)
		other.step(spec, dt, Vector2.ZERO, 3500, 1, 0.014, 0, 0, false)
		if tick == 660:
			_check(tire.grip_scale() > cold + 0.08, "warming should help a cold tire")
	var hot := tire.tread_c
	var grip := tire.grip_scale()
	_check(hot > 95 and grip < 0.94 and other.tread_c < 24, "hot tire must lose grip independently")
	_check(tire.core_c < hot and tire.core_c > 4, "carcass temperature should lag the tread")
	for tick in 3000:
		tire.omega = 20.0 / spec.wheel_radius
		tire.step(spec, dt, Vector2(20, 0), 3500, 1, 0.014, 15, 0, false)
	_check(tire.tread_c < hot and tire.grip_scale() > grip, "rolling recovery")
	print("Loaded spin %.1f C, rolling recovery %.1f C, grip factors cold %.3f hot %.3f recovered %.3f" % [hot, tire.tread_c, cold, grip, tire.grip_scale()])
	var sensor := TriggerPressure.new()
	sensor.ingest(PackedByteArray([0, 0, 120, 90, 120, 90, 204, 110]))
	sensor.midpoint = sensor.pedals
	_check(sensor.level_count(0) == 3 and sensor.level_count(1) == 3, "count distinct pressure levels")
	_check(sensor.mapped(0) == 0.5 and sensor.mapped(1) == 0.5, "individual half travel")
	var prev := -1.0
	for i in 256:
		sensor.ingest(PackedByteArray([i, 255 - i]))
		_check(sensor.mapped(0) > prev, "non-monotonic L2")
		prev = sensor.mapped(0)
	_check(sensor.mapped(0) == 1 and sensor.mapped(1) == 0, "endpoints after calibration")
	sensor.stop()
	_check(sensor.level_count(0) == 0, "old levels after reconnect")
	await _donuts()
	if not failed:
		print("=== TIRE AND PEDAL CHECKS PASSED ===")
	quit(1 if failed else 0)


func _combined_slip(spec: CarSpec) -> void:
	var wheel := RallyTire.new()
	var dt := 1.0 / 120
	var previous := 0.0
	for tick in 180:
		var sliding := tick < 60
		wheel.omega = (8.0 if sliding else 18.0) / spec.wheel_radius
		wheel.step(spec, dt, Vector2(20, 5), 3400, spec.mu_tarmac, 0.014, 0, 600, false,
			22, 30, spec.mu_tarmac_longitudinal)
		_check(wheel.force.x < 0 and wheel.force.y < 0, "braking and cornering forces must oppose slip")
		_check((wheel.force / wheel.limits).length() <= 1.0001, "combined grip exceeded")
		_check(absf(wheel.slide_loss - previous) < 0.02, "discontinuous recovery")
		if tick == 59:
			_check(wheel.slide_loss > 0.09, "no breakaway")
		previous = wheel.slide_loss
	_check(wheel.slide_loss < 0.025, "tire failed to recover")


func _surface_profiles(spec: CarSpec) -> void:
	var dt: float = 1.0 / 120.0
	var peak_angle := {"tarmac": 0.0, "shoulder": 0.0, "dirt": 0.0}
	var peak_loss := {"tarmac": 0.0, "shoulder": 0.0, "dirt": 0.0}
	for surf: String in ["tarmac", "shoulder", "dirt"]:
		var mu: float = spec.mu_tarmac if surf == "tarmac" else (spec.mu_shoulder if surf == "shoulder" else spec.mu_dirt)
		var long_mu: float = spec.mu_tarmac_longitudinal if surf == "tarmac" else -1.0
		var best_frac: float = -1.0
		var best_deg: float = 0.0
		var max_loss: float = 0.0
		for deg in range(2, 25):
			var wheel := RallyTire.new()
			var ang: float = deg_to_rad(float(deg))
			var vx: float = 20.0
			var vy: float = vx * tan(ang)
			wheel.omega = vx / spec.wheel_radius
			for tick in 80:
				wheel.step(spec, dt, Vector2(vx, vy), 3400.0, mu, 0.014, 0.0, 0.0, false, 22.0, 30.0, long_mu, surf, 0.0)
				_check((wheel.force / wheel.limits).length() <= 1.0001, surf + " exceeded force ellipse")
			var frac: float = absf(wheel.force.y) / maxf(wheel.limits.y, 1.0)
			if frac > best_frac:
				best_frac = frac
				best_deg = float(deg)
			max_loss = maxf(max_loss, wheel.slide_loss)
		peak_angle[surf] = best_deg
		peak_loss[surf] = max_loss
	print("Surface slip peaks: tarmac %.0f° (loss %.3f), shoulder %.0f° (loss %.3f), dirt %.0f° (loss %.3f)" % [
		peak_angle["tarmac"], peak_loss["tarmac"],
		peak_angle["shoulder"], peak_loss["shoulder"],
		peak_angle["dirt"], peak_loss["dirt"],
	])
	_check(float(peak_angle["dirt"]) > float(peak_angle["tarmac"]), "dirt must peak at a wider slip angle than tarmac")
	_check(float(peak_loss["dirt"]) < float(peak_loss["tarmac"]) * 0.4, "dirt slide loss should be much gentler than tarmac")
	_check(float(peak_loss["shoulder"]) < float(peak_loss["tarmac"]), "shoulder slide loss should sit below tarmac")


func _pressure_and_wear(spec: CarSpec) -> void:
	var dt: float = 1.0 / 120.0
	var tire := RallyTire.new()
	var idle := RallyTire.new()
	tire.cold_pressure_bar = spec.cold_pressure_front_bar
	idle.cold_pressure_bar = spec.cold_pressure_front_bar
	tire.tread_c = 4.0
	tire.core_c = 4.0
	var cold_bar: float = tire.current_pressure_bar()
	var prev_bar: float = cold_bar
	for tick in 2640:
		tire.omega = 18.0 / spec.wheel_radius
		tire.step(spec, dt, Vector2.ZERO, 3500.0, 1.0, 0.014, 930.0, 0.0, false)
		idle.step(spec, dt, Vector2.ZERO, 3500.0, 1.0, 0.014, 0.0, 0.0, false)
		if tick % 240 == 239:
			_check(tire.pressure_bar >= prev_bar - 0.0001, "hot pressure must rise monotonically while heating")
			prev_bar = tire.pressure_bar
	var hot_bar: float = tire.pressure_bar
	print("Pressure %.2f -> %.2f bar, tread health %.1f%% (idle %.1f%%)" % [
		cold_bar, hot_bar, tire.tread_health_pct(), idle.tread_health_pct()
	])
	_check(hot_bar > cold_bar + 0.20, "hot pressure rise too small")
	_check(tire.wear > 0.03 and tire.tread_health_pct() < 97.0, "spun loaded tire must accumulate wear")
	_check(idle.wear == 0.0 and idle.tread_health_pct() == 100.0, "unspun tire must stay unworn")


func _optional_wear(spec: CarSpec) -> void:
	var tire := RallyTire.new()
	tire.wear = 0.6
	tire.wear_enabled = false
	var cold := tire.current_pressure_bar()
	for surface in ["tarmac", "shoulder", "dirt"]:
		_check(tire.wear_grip_factor(surface) == 1.0, "disabled wear still reduced grip")
		for tick in 360:
			tire.omega = 18.0 / spec.wheel_radius
			tire.step(spec, 1.0 / 120.0, Vector2.ZERO, 3500, 1, 0.014, 930, 0, false, 22, 30, -1, surface)
	_check(tire.wear == 0.6 and tire.tread_c > 60 and tire.pressure_bar > cold, "wear toggle disturbed heat or pressure")
	var warm := tire.tread_c
	var grip := tire.grip_scale()
	tire.wear_enabled = true
	_check(tire.grip_scale() < grip and tire.tread_c == warm, "restoring wear must restore loss without cooling")
	tire.exchange_heat(1.0 / 120.0, 50000, 0, 0, 22, 30)
	_check(tire.wear > 0.6, "wear did not resume")
	print("[Tire Wear] OFF held wear constant through %.1f C and %.2f bar, ON resumed wear" % [warm, tire.pressure_bar])


func _camber_symmetry(spec: CarSpec) -> void:
	var dt: float = 1.0 / 120.0
	var fl := RallyTire.new()
	var fr := RallyTire.new()
	var cam_abs: float = deg_to_rad(absf(spec.camber_front_deg))
	var toe_abs: float = deg_to_rad(spec.toe_front_deg)
	var v_fl := Vector2(20.0 * cos(-toe_abs), 20.0 * sin(-toe_abs))
	var v_fr := Vector2(20.0 * cos(toe_abs), 20.0 * sin(toe_abs))
	fl.omega = v_fl.x / spec.wheel_radius
	fr.omega = v_fr.x / spec.wheel_radius
	for tick in 60:
		fl.step(spec, dt, v_fl, 3400.0, spec.mu_tarmac, 0.014, 0.0, 0.0, false, 22.0, 30.0, spec.mu_tarmac_longitudinal, "tarmac", cam_abs)
		fr.step(spec, dt, v_fr, 3400.0, spec.mu_tarmac, 0.014, 0.0, 0.0, false, 22.0, 30.0, spec.mu_tarmac_longitudinal, "tarmac", -cam_abs)
	_check(absf(fl.force.y + fr.force.y) < 1.0, "FL/FR static camber and toe must cancel symmetrically on straight")

	var neutral := RallyTire.new()
	var cambered := RallyTire.new()
	var turn_v := Vector2(22.0, 1.5)
	neutral.omega = turn_v.x / spec.wheel_radius
	cambered.omega = turn_v.x / spec.wheel_radius
	for tick in 80:
		neutral.step(spec, dt, turn_v, 4800.0, spec.mu_tarmac, 0.014, 0.0, 0.0, false, 22.0, 30.0, spec.mu_tarmac_longitudinal, "tarmac", deg_to_rad(1.0))
		cambered.step(spec, dt, turn_v, 4800.0, spec.mu_tarmac, 0.014, 0.0, 0.0, false, 22.0, 30.0, spec.mu_tarmac_longitudinal, "tarmac", deg_to_rad(-2.0))
	print("Camber symmetry net %.3f N; outer lean Fy %.0f vs %.0f N; Mz %.1f Nm" % [
		fl.force.y + fr.force.y, cambered.force.y, neutral.force.y, cambered.aligning_mz_nm
	])
	_check(cambered.force.y < neutral.force.y - 50.0, "leaning outer tire inward must increase left-turn cornering force")
	_check(cambered.aligning_mz_nm < -10.0, "self-aligning moment Mz must oppose left-turn slip")


func _split_grip_braking() -> void:
	var arena := Node3D.new()
	root.add_child(arena)
	for side in [-1.0, 1.0]:
		var body := StaticBody3D.new()
		body.set_meta("surface_type", "tarmac" if side < 0.0 else "dirt")
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(80.0, 1.0, 500.0)
		col.shape = box
		body.add_child(col)
		body.position = Vector3(side * 40.0, -0.5, -180.0)
		arena.add_child(body)
	var car := RallyVehicle.new()
	car.use_external_input = true
	arena.add_child(car)
	car.set_car(CarSpec.create_for_index(0))
	car.traction_control = true
	car.reset_to_pose(Vector3(0.0, 0.16, 0.0), 0.0)
	car.ext_brake = 0.0
	for i in 120:
		await physics_frame
	_check(car.wheel_surfaces == ["tarmac", "dirt", "tarmac", "dirt"], "split-grip spawn expected FL/RL tarmac and FR/RR dirt")
	car.ext_throttle = 1.0
	for i in 1200:
		# Keep car centered over the x=0 tarmac/dirt seam while accelerating.
		car.ext_steer = clampf(-car.angular_velocity.y * 1.1 - car.rotation.y * 2.5 + car.position.x * 0.3, -0.8, 0.8)
		await physics_frame
		if car.speed_kmh >= 90.0:
			break
	car.ext_throttle = 0.0
	car.ext_brake = 1.0
	var sampled := false
	var fl_fx := 0.0
	var fr_fx := 0.0
	var fl_locked := false
	var fr_locked := false
	var max_yaw_deg := 0.0
	var sample_surf: Array[String] = []
	for i in 900:
		# Driver countersteers against the tarmac-side braking pull using yaw rate and heading.
		car.ext_steer = clampf(-car.angular_velocity.y * 1.4 - car.rotation.y * 3.0, -1.0, 1.0)
		await physics_frame
		max_yaw_deg = maxf(max_yaw_deg, rad_to_deg(absf(car.rotation.y)))
		for ti in 4:
			var t := car.tires[ti]
			if t.load_n > 1.0:
				_check((t.force / t.limits).length() <= 1.0001, "split-grip exceeded force ellipse")
		if i == 25:
			sampled = true
			sample_surf = car.wheel_surfaces.duplicate()
			fl_fx = -car.tires[0].force.x
			fr_fx = -car.tires[1].force.x
			fl_locked = car.tires[0].omega * car.spec.wheel_radius < car.forward_speed * 0.25
			fr_locked = car.tires[1].omega * car.spec.wheel_radius < car.forward_speed * 0.25
		if car.speed_kmh < 1.0:
			break
	print("Split-grip 90-0: FL %.0f N vs FR %.0f N, max yaw %.1f°, end %.2f km/h, surf@25 %s, end_surf %s" % [
		fl_fx, fr_fx, max_yaw_deg, car.speed_kmh, str(sample_surf), str(car.wheel_surfaces)
	])
	_check(sampled and sample_surf == ["tarmac", "dirt", "tarmac", "dirt"], "car drifted off split-grip seam before braking sample")
	_check(fl_fx > fr_fx * 1.35, "tarmac side must brake substantially harder than dirt side")
	_check(not fl_locked and not fr_locked, "ABS should keep both tarmac and dirt wheels turning at speed")
	_check(car.speed_kmh < 1.0 and max_yaw_deg < 20.0, "split-grip braking failed to stop cleanly")
	arena.queue_free()
	await physics_frame


func _donuts() -> void:
	var field := TestAirfield.new()
	root.add_child(field)
	var car := RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	car.set_car(CarSpec.create_for_index(2))
	car.traction_control = false
	car.reset_to_pose(TestAirfield.ORIGIN + Vector3(TestAirfield.PAD.x, 0.16, TestAirfield.PAD.y), 0)
	car.ext_brake = 1
	for i in 120:
		await physics_frame
	var start_bar_r: float = car.tires[2].pressure_bar
	var start_bar_f: float = car.tires[0].pressure_bar
	car.ext_throttle = 1
	for i in 120:
		await physics_frame
	car.ext_steer = 0.9
	car.ext_brake = 0
	for i in 2400:
		await physics_frame
	var front := car.tires[0]
	var rear := car.tires[2]
	print("RWD 20 s donuts FL %.1f C %.2fb %.1f%% | RL %.1f C %.2fb %.1f%% RL grip %.3f" % [
		front.tread_c, front.pressure_bar, front.tread_health_pct(),
		rear.tread_c, rear.pressure_bar, rear.tread_health_pct(), rear.grip_scale()
	])
	_check(car.primary_surface == "tarmac" and absf(car.angular_velocity.y) > 0.7, "lost skid pad or rotation")
	_check(rear.tread_c > front.tread_c + 50 and rear.grip_scale() < front.grip_scale(), "driven wheel failed to overheat")
	_check((rear.pressure_bar - start_bar_r) > (front.pressure_bar - start_bar_f) + 0.10, "driven rear tire failed to build hot pressure")
	_check(rear.wear > front.wear + 0.01, "driven rear tire failed to wear faster than front")
	field.reset_run(car)
	for i in 4:
		var t := car.tires[i]
		var cold_bar: float = car.spec.cold_pressure_front_bar if i < 2 else car.spec.cold_pressure_rear_bar
		var expected_t := RallyTire.new()
		expected_t.cold_pressure_bar = cold_bar
		expected_t.tread_c = car.air_c
		expected_t.core_c = car.air_c
		_check(t.tread_c == car.air_c, "reset left hot tires")
		_check(t.wear == 0.0, "reset left worn tires")
		_check(absf(t.pressure_bar - expected_t.current_pressure_bar()) < 0.001, "reset left hot pressure")
