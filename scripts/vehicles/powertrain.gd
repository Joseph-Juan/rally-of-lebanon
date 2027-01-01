extends RefCounted

## One crankshaft, clutch and gearbox. Shaft speed is the same weighted mean
## of wheel speeds as the torque split, so that power balances at the diff.
const TO_RPM := 60.0 / TAU
var rpm := 1050.0
var boost_bar := 0.0
var spool := 0.0
var clutch := 0.0
var clutch_nm := 0.0
var slip_rpm := 0.0
var engine_nm := 0.0
var cut_left := 0.0
var downshift := false
var engaging_gear := false
var _launch_assist := false
var _road_accel := 0.0
var _start_speed := 0.0
var _ratio := 0.0
var _output_nm := 0.0
var _limit := 0.0
var _drive_limit := 0.0


func shift(spec: CarSpec, lower: bool) -> void:
	downshift = lower
	engaging_gear = true
	cut_left = spec.shift_open_s
	clutch = 0.0


func _boost(spec: CarSpec, throttle: float, dt: float) -> void:
	if spec.max_boost_bar <= 0.0:
		boost_bar = 0.0
		spool = 0.0
		return
	# Exhaust flow spins the rotor up. The bypass empties the intake faster
	# than the rotor slows, so a short lift differs from a cold roll-on.
	var flow := smoothstep(1900.0, 3500.0, rpm) * throttle
	var tau := spec.turbo_spool_s if flow > spool else spec.turbo_coast_s
	spool = lerpf(spool, flow, 1.0 - exp(-dt / tau))
	var target := spec.max_boost_bar * spool * smoothstep(0.08, 0.70, throttle)
	var fill := 0.055 if target > boost_bar else 0.035
	boost_bar = lerpf(boost_bar, target, 1.0 - exp(-dt / fill))


func _wheel_response(spec: CarSpec) -> float:
	var f := spec.front_share()
	# Each axle has two wheels sharing the axle torque equally.
	return 0.5 * (f * f + (1.0 - f) * (1.0 - f)) / spec.wheel_inertia


func _gain(spec: CarSpec, torque: float) -> float:
	# Back-driving the engine costs power too. Reverse changes rotation,
	# while the sign of clutch torque determines which side supplies power.
	var efficiency := spec.drivetrain_efficiency
	return _ratio * (efficiency if torque >= 0.0 else 1.0 / efficiency)


func begin_step(spec: CarSpec, dt: float, gear: int, shaft: float, pedal: float,
		cut: float, launch: bool, disconnected: bool, tc: bool) -> float:
	_ratio = spec.ratio(gear)
	_start_speed = shaft
	var input_rpm := shaft * _ratio * TO_RPM
	if launch:
		_launch_assist = tc
	elif gear != 1 or not tc or pedal < 0.5 or disconnected or input_rpm >= rpm - 80.0:
		_launch_assist = false
	var shifting := cut_left > 0.0
	cut_left = maxf(0.0, cut_left - dt)
	var throttle := pedal * (1.0 - cut)
	if shifting:
		# The assisted downshift blips the throttle. A missed match has to
		# be absorbed by the clutch, never by assigning a target crank speed.
		throttle = 0.85 * smoothstep(0.0, 500.0, input_rpm - rpm) if downshift else 0.0
	elif engaging_gear:
		throttle *= smoothstep(0.0, 0.75, clutch)
		if clutch >= 0.75 or input_rpm < spec.idle_rpm * 1.55:
			engaging_gear = false
	var ceiling := spec.redline_rpm * 0.65 if launch else spec.redline_rpm
	throttle *= 1.0 - smoothstep(ceiling - 180.0, ceiling, rpm)
	# On the launch limiter ignition is retarded with the throttle open.
	# Some exhaust flow persists even when very little crank torque remains.
	_boost(spec, maxf(throttle, 0.55 * pedal) if launch else throttle, dt)
	var boost := boost_bar / maxf(0.01, spec.max_boost_bar)
	var drag := (spec.overrun_nm.x + spec.overrun_nm.y * rpm) * smoothstep(spec.idle_rpm, spec.idle_rpm + 350.0, rpm)
	engine_nm = spec.sample_engine_torque(rpm, boost) * throttle - drag * (1.0 - throttle)
	# The idle governor operates on the engine side of an opening clutch.
	engine_nm += clampf((spec.idle_rpm - rpm) * 0.25, 0.0, 75.0)
	var free_omega := rpm / TO_RPM + engine_nm * dt / spec.engine_inertia
	if launch or disconnected or shifting or gear == 0:
		clutch = 0.0
	else:
		# Bite progressively as revs rise. Open near idle on the overrun.
		var bite := smoothstep(spec.idle_rpm, spec.idle_rpm + 1400.0 + 1400.0 * pedal, rpm)
		var moving := smoothstep(spec.idle_rpm, spec.idle_rpm * 1.55, input_rpm)
		# Allow controlled slip during launch. Spinning wheels cannot signal
		# a successful launch to the automatic clutch on their own.
		var engagement := maxf(bite, moving * smoothstep(-650.0, 0.0, input_rpm - rpm))
		if _launch_assist:
			# Feed in the clutch to keep the engine in its torque band while
			# TC cuts combustion. With TC off the driver gets the full dump.
			var match_nm := engine_nm + (rpm - 3400.0) * spec.engine_inertia / (TO_RPM * 0.18)
			engagement = minf(engagement, maxf(0.0, match_nm) / spec.clutch_capacity_nm)
		clutch = move_toward(clutch, engagement, dt / spec.clutch_engage_s)
		if pedal < 0.01 and input_rpm < spec.idle_rpm:
			clutch = 0.0
	_limit = spec.clutch_capacity_nm * clutch
	# Anti-stall releases the plate before a locked/reversing axle can
	# drag the crank through zero. Only limit positive output torque.
	var available := free_omega - 0.75 * spec.idle_rpm / TO_RPM
	_drive_limit = clampf(spec.engine_inertia * available / dt, 0.0, _limit)
	# Predict the road reaction from the last tire step. The effective
	# inertia includes the signed gear reduction reflected at the crank.
	var gap := free_omega - _ratio * (shaft + dt * _road_accel)
	var gain := _gain(spec, gap)
	var inv_mass := 1.0 / spec.engine_inertia + _ratio * gain * _wheel_response(spec)
	clutch_nm = clampf(gap / (dt * inv_mass), -_limit, _drive_limit)
	_output_nm = clutch_nm * gain
	rpm = (free_omega - clutch_nm * dt / spec.engine_inertia) * TO_RPM
	return _output_nm


func finish_step(spec: CarSpec, dt: float, shaft: float) -> float:
	# Correct once with the measured tire and brake reactions, respecting
	# remaining clutch capacity. Return a wheel-side angular impulse (N m s).
	var response := _wheel_response(spec)
	_road_accel = (shaft - _start_speed) / dt - _output_nm * response
	# Recompute the total transmitted torque before applying losses. Using
	# the sign of the correction alone would charge efficiency losses twice.
	var free_omega := rpm / TO_RPM + clutch_nm * dt / spec.engine_inertia
	var gap := free_omega - (shaft - _output_nm * response * dt) * _ratio
	var gain := _gain(spec, gap)
	var inv_mass := 1.0 / spec.engine_inertia + _ratio * gain * response
	clutch_nm = clampf(gap / (dt * inv_mass), -_limit, _drive_limit)
	rpm = (free_omega - clutch_nm * dt / spec.engine_inertia) * TO_RPM
	var impulse := (clutch_nm * gain - _output_nm) * dt
	slip_rpm = rpm - (shaft + impulse * response) * _ratio * TO_RPM
	return impulse
