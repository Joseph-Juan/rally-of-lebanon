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
var load_n := 0.0
var drive_nm := 0.0
var scrub := 0.0
var _lateral := 0.0


func step(spec: CarSpec, dt: float, velocity: Vector2, load: float, mu: float,
		rolling: float, torque: float, brake: float, abs_active: bool) -> void:
	load_n = load
	scrub = 0.0
	drive_nm = torque
	var radius := spec.wheel_radius
	# Modest tire load sensitivity. Two unequally loaded tires have less total
	# grip than the same pair loaded evenly. Keep the curve bounded at droop.
	var relative_load := load / (spec.mass_kg * 9.81 * 0.25)
	capacity = load * mu * clampf(1.0 - 0.10 * (relative_load - 1.0), 0.76, 1.1)
	force = Vector2.ZERO
	if load <= 0.0:
		_lateral = 0.0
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
	var stiffness := 1.35 * spec.pacejka_b * spec.pacejka_c * capacity
	var steps := clampi(ceili(dt * stiffness * radius * radius / (speed * spec.wheel_inertia)), 1, 32)
	var h := dt / steps
	var rolling_nm := rolling * load * radius
	for sub in steps:
		slip_ratio = (omega * radius - velocity.x) / speed
		# Both force components draw from the same resultant slip curve.
		var demand := Vector2(slip_ratio * 1.35, -_lateral)
		var magnitude := demand.length()
		var reaction := 0.0
		if magnitude > 0.000001:
			var bx := spec.pacejka_b * magnitude
			var grip := sin(spec.pacejka_c * atan(bx - spec.pacejka_e * (bx - atan(bx))))
			# Ease beyond peak grip into sliding friction rather than remaining
			# almost fully stuck through large lateral slip angles.
			grip *= 1.0 - 0.085 * smoothstep(0.17, 0.48, magnitude)
			var patch := demand * (capacity * grip / magnitude)
			force += patch
			reaction = patch.x * radius

		# Service brake pressure relief near lock. The hydraulic handbrake
		# bypasses it at the rear. Brakes can stop a wheel but never reverse it.
		var pressure := brake
		if abs_active and absf(velocity.x) > 2.0:
			var locking := -slip_ratio * signf(velocity.x)
			pressure *= 1.0 - smoothstep(0.09, 0.19, locking)
		omega += h * (torque - reaction) / spec.wheel_inertia
		omega = move_toward(omega, 0.0, h * (pressure + rolling_nm) / spec.wheel_inertia)
	force /= steps
