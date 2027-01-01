class_name RallyTire
extends RefCounted

## Combined slip and wheel torque adapted from Dechode's Godot Advanced Vehicle.
## See licenses/Godot-Advanced-Vehicle-MIT.txt. Local convention is +X forward
## force, +Y right force. Wheel speed is signed in radians per second.
var omega := 0.0
var slip_ratio := 0.0
var slip_angle := 0.0
var force := Vector2.ZERO
var capacity := 0.0
var limits := Vector2.ZERO
var slide_loss := 0.0
var load_n := 0.0
var drive_nm := 0.0
var brake_nm := 0.0
var abs_relief := 0.0
var abs_dump := false
var slip_power_w := 0.0
var _pressure_nm := 0.0
var _hold_s := 0.0
var _modulating := false
var scrub := 0.0
var _lateral := 0.0
var _longitudinal := 0.0
var tread_c := 22.0
var core_c := 22.0
var surface: String = "tarmac"
var cold_pressure_bar: float = 2.00
var pressure_bar: float = 2.00
var wear: float = 0.0
var wear_enabled := true
var camber_rad: float = 0.0
var aligning_mz_nm: float = 0.0
var anchor_u := Vector2.ZERO


func current_pressure_bar() -> float:
	var internal_c: float = lerpf(core_c, tread_c, 0.25)
	var p_abs_cold: float = cold_pressure_bar + 1.01325
	var expansion: float = 1.0 + 0.65 * ((internal_c - 20.0) / 293.15)
	pressure_bar = clampf(p_abs_cold * expansion - 1.01325, 1.10, 3.60)
	return pressure_bar


func pressure_stiffness_factor() -> float:
	var dp: float = current_pressure_bar() - (cold_pressure_bar + 0.24)
	return clampf(1.0 + 0.14 * dp, 0.86, 1.16)


func pressure_grip_factor() -> float:
	var dp: float = current_pressure_bar() - (cold_pressure_bar + 0.24)
	var loss: float = (0.045 * dp * dp) if dp < 0.0 else (0.12 * pow(maxf(0.0, dp - 0.10), 2.0))
	return clampf(1.0 - loss, 0.88, 1.0)


func tread_health_pct() -> float:
	return (1.0 - wear) * 100.0


func wear_grip_factor(for_surface: String = surface) -> float:
	if not wear_enabled:
		return 1.0
	if for_surface == "shoulder" or for_surface == "dirt":
		return clampf(1.0 - 0.30 * wear, 0.65, 1.0)
	return clampf(1.0 - 0.22 * pow(wear, 1.35), 0.72, 1.0)


func grip_scale() -> float:
	# Dry performance tire trial. A broad working range avoids a grip cliff.
	var temp: float = lerpf(core_c, tread_c, 0.85)
	var thermal: float = 0.86 + 0.14 * smoothstep(-5.0, 42.0, temp) - 0.23 * smoothstep(80.0, 135.0, temp)
	return thermal * pressure_grip_factor() * wear_grip_factor(surface)


func exchange_heat(dt: float, slip_w: float, rolling_w: float, speed: float, air_c: float, road_c: float) -> void:
	# Two thermal masses in J/K. Slip heats the tread, flex heats the carcass.
	# Coefficients are estimates. Only a loaded tire exchanges heat with the road.
	if wear_enabled and load_n > 0.0 and slip_w > 0.0:
		var hot_mult: float = 1.0 + 1.4 * smoothstep(90.0, 140.0, tread_c)
		var abrasion: float = 1.15 if surface == "shoulder" else (0.85 if surface == "dirt" else 1.0)
		wear = clampf(wear + dt * slip_w * hot_mult * abrasion / 1.8e7, 0.0, 1.0)
	var tread_cap: float = 2900.0 * (1.0 - 0.22 * wear) if wear_enabled else 2900.0
	var transfer: float = (tread_c - core_c) * 53.0
	var air_loss: float = (tread_c - air_c) * (8.0 + 1.8 * absf(speed))
	var road_loss: float = (tread_c - road_c) * 24.0 * clampf(load_n / 2500.0, 0.0, 1.3)
	tread_c += dt * (0.52 * slip_w - transfer - air_loss - road_loss) / tread_cap
	core_c += dt * (0.65 * rolling_w + transfer - 9.0 * (core_c - air_c)) / 15500.0
	tread_c = clampf(tread_c, -30.0, 180.0)
	core_c = clampf(core_c, -30.0, 180.0)
	current_pressure_bar()


func _brake_pressure(request: float, locking: float, low: float, high: float, h: float) -> float:
	# Pressure expressed as equivalent wheel torque. The pedal can always
	# release pressure. A valve cannot restore it instantly after a dump.
	_hold_s = maxf(0.0, _hold_s - h)
	if locking > lerpf(low, high, 0.45):
		abs_dump = true
		if not _modulating:
			_pressure_nm = request
		_modulating = true
		_hold_s = 0.012
		var urgency := smoothstep(lerpf(low, high, 0.35), high, locking)
		_pressure_nm = maxf(0.0, minf(_pressure_nm, request) - request * h * (3.0 + 20.0 * urgency))
	elif _modulating and locking < lerpf(low, high, 0.20) and _hold_s <= 0.0:
		_pressure_nm += request * 4.0 * h
	if not _modulating or _pressure_nm >= request:
		_pressure_nm = request
		_modulating = false
	return _pressure_nm


func step(spec: CarSpec, dt: float, velocity: Vector2, load: float, mu: float,
		rolling: float, torque: float, brake: float, abs_active: bool,
		air_c: float = 22.0, road_c: float = 30.0, longitudinal_mu: float = -1.0,
		p_surface: String = "tarmac", p_camber_rad: float = 0.0) -> void:
	load_n = load
	scrub = 0.0
	drive_nm = torque
	brake_nm = brake
	abs_relief = 0.0
	abs_dump = false
	slip_power_w = 0.0
	var regulate := abs_active and brake > 0.0 and load > 0.0 and absf(velocity.x) > 2.0
	if not regulate:
		_modulating = false
		_hold_s = 0.0
		_pressure_nm = 0.0
	surface = p_surface
	camber_rad = p_camber_rad
	aligning_mz_nm = 0.0
	current_pressure_bar()
	var radius: float = spec.wheel_radius

	# Surface-specific Pacejka slip curves, relaxation, slide loss and ABS windows.
	var b: float = spec.pacejka_b
	var c: float = spec.pacejka_c
	var e: float = spec.pacejka_e
	var lon_stiff: float = 1.35
	var max_loss: float = 0.105
	var loss_lo: float = 0.18
	var loss_hi: float = 0.60
	var tau_in: float = 0.055
	var tau_out: float = 0.105
	var abs_lo: float = 0.09
	var abs_hi: float = 0.19
	var relax_mult: float = 1.0
	var camber_mult: float = 1.0
	var eff_long_mu: float = longitudinal_mu if longitudinal_mu > 0.0 else mu
	if surface == "shoulder":
		b = spec.pacejka_b * 0.76
		c = 1.24
		e = -0.55
		lon_stiff = 1.18
		max_loss = 0.045
		loss_lo = 0.24
		loss_hi = 0.72
		tau_in = 0.065
		tau_out = 0.085
		abs_lo = 0.12
		abs_hi = 0.24
		relax_mult = 1.12
		camber_mult = 0.55
		eff_long_mu = longitudinal_mu if longitudinal_mu > 0.0 else mu * 1.04
	elif surface == "dirt":
		b = spec.pacejka_b * 0.60
		c = 1.14
		e = -0.75
		lon_stiff = 1.08
		max_loss = 0.020
		loss_lo = 0.30
		loss_hi = 0.85
		tau_in = 0.075
		tau_out = 0.080
		abs_lo = 0.15
		abs_hi = 0.29
		relax_mult = 1.22
		camber_mult = 0.35
		eff_long_mu = longitudinal_mu if longitudinal_mu > 0.0 else mu * 1.06

	# Smooth saturating tire load sensitivity and camber footprint factor.
	# Two unequally loaded tires share less total grip than an evenly loaded pair.
	var relative_load: float = load / maxf(spec.mass_kg * 9.81 * 0.25, 1.0)
	var load_factor: float = 1.0 - spec.tire_load_sensitivity * tanh(0.82 * (relative_load - 1.0))
	var sin_cam: float = sin(clampf(camber_rad, -0.45, 0.45))
	var camber_footprint: float = 1.0 - (0.32 if surface == "tarmac" else 0.14) * sin_cam * sin_cam
	var effective_load: float = grip_scale() * load * load_factor * camber_footprint
	limits = Vector2(eff_long_mu, mu) * effective_load
	capacity = maxf(limits.x, limits.y)
	force = Vector2.ZERO
	if load <= 0.0:
		exchange_heat(dt, 0.0, 0.0, velocity.x, air_c, road_c)
		_lateral = 0.0
		_longitudinal = 0.0
		slide_loss = 0.0
		slip_ratio = 0.0
		slip_angle = 0.0
		aligning_mz_nm = 0.0
		anchor_u = Vector2.ZERO
		omega = move_toward(omega + dt * torque / spec.wheel_inertia, 0.0, dt * (brake + 0.4) / spec.wheel_inertia)
		return

	# Regularize slip near rest and across loose-surface slides. Integrate the stiff
	# wheel feedback at shorter intervals than the chassis and apply the mean force.
	var fwd_speed: float = maxf(absf(velocity.x), 3.5)
	var slip_speed: float = fwd_speed if surface == "tarmac" else maxf(Vector2(velocity.x, velocity.y * 0.45).length(), 3.0)
	slip_angle = atan2(velocity.y, fwd_speed)
	# Tire carcass deflection takes distance to build and unwind. At crawling
	# speeds shorten the delay to prevent a parked tire oscillating sideways.
	var p_stiff: float = pressure_stiffness_factor()
	var lat_len: float = maxf(spec.tire_relaxation_lat_m * relax_mult * clampf(0.75 + 0.25 * relative_load, 0.65, 1.35) / p_stiff, 0.12)
	var lat_resp: float = 1.0 - exp(-dt * maxf(slip_speed / lat_len, 21.0))
	_lateral = lerpf(_lateral, slip_angle, lat_resp)
	var camber_slip: float = -spec.camber_stiffness_ratio * camber_mult * clampf(camber_rad, -0.35, 0.35)
	var eff_lateral: float = _lateral + camber_slip

	var stiffness: float = lon_stiff * b * c * limits.x
	var steps: int = clampi(ceili(dt * stiffness * radius * radius / (slip_speed * spec.wheel_inertia)), 1, 32)
	var h: float = dt / steps
	var rolling_nm: float = rolling * load * radius
	var slip_w: float = 0.0
	var mz_accum: float = 0.0
	brake_nm = 0.0
	for sub in steps:
		slip_ratio = (omega * radius - velocity.x) / slip_speed
		# Both force components draw from the same resultant slip curve.
		var demand := Vector2(slip_ratio * lon_stiff, -eff_lateral)
		var magnitude: float = demand.length()
		var reaction: float = 0.0
		if magnitude > 0.000001:
			var bx: float = b * magnitude
			var grip: float = sin(c * atan(bx - e * (bx - atan(bx))))
			# A sliding contact patch takes time to regain adhesion. Keep the
			# loss continuous through lift-off, lock release and countersteer.
			var loss: float = max_loss * smoothstep(loss_lo, loss_hi, magnitude)
			slide_loss = lerpf(slide_loss, loss, 1.0 - exp(-h / (tau_in if loss > slide_loss else tau_out)))
			var patch := demand * limits * (grip * (1.0 - slide_loss) / magnitude)
			slip_w += maxf(0.0, patch.x * (omega * radius - velocity.x) - patch.y * velocity.y)
			force += patch
			reaction = patch.x * radius
			var trail: float = spec.pneumatic_trail_m * clampf(1.0 - magnitude / 0.20, -0.06, 1.0) * clampf(0.7 + 0.3 * relative_load, 0.5, 1.3)
			mz_accum += trail * patch.y
		else:
			slide_loss *= exp(-h / tau_out)

		# Service brake pressure relief near lock. The hydraulic handbrake
		# bypasses it at the rear. Brakes can stop a wheel but never reverse it.
		var pressure: float = brake
		if regulate:
			var locking: float = -slip_ratio * signf(velocity.x)
			pressure = _brake_pressure(brake, locking, abs_lo, abs_hi, h)
		brake_nm += pressure / steps
		omega += h * (torque - reaction) / spec.wheel_inertia
		omega = move_toward(omega, 0.0, h * (pressure + rolling_nm) / spec.wheel_inertia)
	force /= steps
	abs_relief = clampf(1.0 - brake_nm / brake, 0.0, 1.0) if regulate else 0.0
	aligning_mz_nm = mz_accum / steps
	slip_power_w = slip_w / steps
	exchange_heat(dt, slip_power_w, rolling_nm * absf(omega), velocity.x, air_c, road_c)


func apply_stop_anchor(spec: CarSpec, dt: float, local_vel: Vector2, slope_n: Vector2, lock_lon: bool, lock_lat: bool, spawn_settling: bool = false) -> void:
	if load_n <= 0.0 or limits.x <= 0.0 or limits.y <= 0.0:
		anchor_u = Vector2.ZERO
		return
	if spawn_settling:
		anchor_u = Vector2.ZERO
		if not lock_lon and not lock_lat:
			return
		var hold := slope_n - local_vel * 6500.0
		var h_mag: float = Vector2(hold.x / limits.x, hold.y / limits.y).length()
		force = hold / h_mag if h_mag > 1.0 else hold
		if lock_lon:
			omega = 0.0
		return
	var p_stiff: float = pressure_stiffness_factor()
	var kx: float = spec.stop_stiffness_lon * p_stiff
	var ky: float = spec.stop_stiffness_lat * p_stiff
	var candidate := force
	if lock_lon:
		anchor_u.x += local_vel.x * dt
		candidate.x = slope_n.x - kx * anchor_u.x - spec.stop_damping_lon * local_vel.x
	else:
		var target_ux: float = (slope_n.x - force.x - spec.stop_damping_lon * local_vel.x) / kx
		if target_ux * (-force.x) < 0.0:
			target_ux = 0.0
		anchor_u.x = clampf(target_ux, -limits.x / kx, limits.x / kx)
	if lock_lat:
		anchor_u.y += local_vel.y * dt
		candidate.y = slope_n.y - ky * anchor_u.y - spec.stop_damping_lat * local_vel.y
	else:
		var target_uy: float = (slope_n.y - force.y - spec.stop_damping_lat * local_vel.y) / ky
		if target_uy * (-force.y) < 0.0:
			target_uy = 0.0
		anchor_u.y = clampf(target_uy, -limits.y / ky, limits.y / ky)
	if not lock_lon and not lock_lat:
		return
	var norm := Vector2(candidate.x / limits.x, candidate.y / limits.y)
	var mag: float = norm.length()
	if mag > 1.0:
		candidate /= mag
		if lock_lon:
			anchor_u.x = clampf((slope_n.x - candidate.x) / kx, -limits.x / kx, limits.x / kx)
		if lock_lat:
			anchor_u.y = clampf((slope_n.y - candidate.y) / ky, -limits.y / ky, limits.y / ky)
	force = candidate
	if lock_lon:
		omega = 0.0


func scrub_intensity() -> float:
	# Work per unit load has units of speed. Require both force demand and
	# real sliding so a lightly loaded, freely spinning tire stays quiet.
	if load_n < 120.0 or limits.x <= 0.0 or limits.y <= 0.0:
		return 0.0
	var slide := slip_power_w / load_n
	var demand := (force / limits).length()
	var onset := smoothstep(0.80, 0.97, demand) * smoothstep(0.95, 2.8, slide)
	return smoothstep(120.0, 1800.0, load_n) * maxf(0.50 * onset, smoothstep(2.4, 8.5, slide))
