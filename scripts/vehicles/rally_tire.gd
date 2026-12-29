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
var scrub := 0.0
var _lateral := 0.0
var tread_c := 22.0
var core_c := 22.0


func grip_scale() -> float:
	# Dry performance tire trial. A broad working range avoids a grip cliff.
	var temp := lerpf(core_c, tread_c, 0.85)
	return 0.86 + 0.14 * smoothstep(-5, 42, temp) - 0.23 * smoothstep(80, 135, temp)


func exchange_heat(dt: float, slip_w: float, rolling_w: float, speed: float, air_c: float, road_c: float) -> void:
	# Two thermal masses in J/K. Slip heats the tread, flex heats the carcass.
	# Coefficients are estimates. Only a loaded tire exchanges heat with the road.
	var transfer := (tread_c - core_c) * 53.0
	var air_loss := (tread_c - air_c) * (8.0 + 1.8 * absf(speed))
	var road_loss := (tread_c - road_c) * 24.0 * clampf(load_n / 2500.0, 0.0, 1.3)
	tread_c += dt * (0.52 * slip_w - transfer - air_loss - road_loss) / 2900.0
	core_c += dt * (0.65 * rolling_w + transfer - 9.0 * (core_c - air_c)) / 15500.0
	tread_c = clampf(tread_c, -30.0, 180.0)
	core_c = clampf(core_c, -30.0, 180.0)


func step(spec: CarSpec, dt: float, velocity: Vector2, load: float, mu: float,
		rolling: float, torque: float, brake: float, abs_active: bool,
		air_c: float = 22.0, road_c: float = 30.0, longitudinal_mu: float = -1.0) -> void:
	load_n = load
	scrub = 0.0
	drive_nm = torque
	var radius := spec.wheel_radius
	# Modest tire load sensitivity. Two unequally loaded tires have less total
	# grip than the same pair loaded evenly. Keep the curve bounded at droop.
	var relative_load := load / (spec.mass_kg * 9.81 * 0.25)
	var effective_load := grip_scale() * load * clampf(1.0 - 0.10 * (relative_load - 1.0), 0.76, 1.1)
	limits = Vector2(longitudinal_mu if longitudinal_mu > 0 else mu, mu) * effective_load
	capacity = maxf(limits.x, limits.y)
	force = Vector2.ZERO
	if load <= 0.0:
		exchange_heat(dt, 0.0, 0.0, velocity.x, air_c, road_c)
		_lateral = 0.0
		slide_loss = 0.0
		slip_ratio = 0.0
		slip_angle = 0.0
		omega = move_toward(omega + dt * torque / spec.wheel_inertia, 0.0, dt * (brake + 0.4) / spec.wheel_inertia)
		return

	# Regularize slip near rest. Integrate the stiff wheel feedback at shorter
	# intervals than the chassis and apply the mean force over the entire tick.
	var speed := maxf(absf(velocity.x), 3.5)
	slip_angle = atan2(velocity.y, speed)
	# Tire carcass deflection takes distance to build and unwind. At crawling
	# speeds shorten the delay to prevent a parked tire oscillating sideways.
	var response := 1.0 - exp(-dt * maxf(speed / 0.46, 21.0))
	_lateral = lerpf(_lateral, slip_angle, response)
	var stiffness := 1.35 * spec.pacejka_b * spec.pacejka_c * limits.x
	var steps := clampi(ceili(dt * stiffness * radius * radius / (speed * spec.wheel_inertia)), 1, 32)
	var h := dt / steps
	var rolling_nm := rolling * load * radius
	var slip_w := 0.0
	for sub in steps:
		slip_ratio = (omega * radius - velocity.x) / speed
		# Both force components draw from the same resultant slip curve.
		var demand := Vector2(slip_ratio * 1.35, -_lateral)
		var magnitude := demand.length()
		var reaction := 0.0
		if magnitude > 0.000001:
			var bx := spec.pacejka_b * magnitude
			var grip := sin(spec.pacejka_c * atan(bx - spec.pacejka_e * (bx - atan(bx))))
			# A sliding contact patch takes time to regain adhesion. Keep the
			# loss continuous through lift-off, lock release and countersteer.
			var loss := 0.105 * smoothstep(0.18, 0.60, magnitude)
			slide_loss = lerpf(slide_loss, loss, 1.0 - exp(-h / (0.055 if loss > slide_loss else 0.105)))
			var patch := demand * limits * (grip * (1.0 - slide_loss) / magnitude)
			slip_w += maxf(0.0, patch.x * (omega * radius - velocity.x) - patch.y * velocity.y)
			force += patch
			reaction = patch.x * radius
		else:
			slide_loss *= exp(-h / 0.105)

		# Service brake pressure relief near lock. The hydraulic handbrake
		# bypasses it at the rear. Brakes can stop a wheel but never reverse it.
		var pressure := brake
		if abs_active and absf(velocity.x) > 2.0:
			var locking := -slip_ratio * signf(velocity.x)
			pressure *= 1.0 - smoothstep(0.09, 0.19, locking)
		omega += h * (torque - reaction) / spec.wheel_inertia
		omega = move_toward(omega, 0.0, h * (pressure + rolling_nm) / spec.wheel_inertia)
	force /= steps
	exchange_heat(dt, slip_w / steps, rolling_nm * absf(omega), velocity.x, air_c, road_c)
