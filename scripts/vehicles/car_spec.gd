class_name CarSpec
extends Resource

## Data-driven vehicle specification so adding cars later (Rally2, Evo IX, Rally4, etc.)
## requires only creating a new CarSpec without changing physics code.

@export var display_name: String = "Mitsubishi Lancer Evolution VIII (N4)"
@export var short_name: String = "EVO VIII"
const CAR_COUNT := 3
@export_enum("FWD", "RWD", "AWD") var drivetrain: String = "AWD"
@export var car_number: int = 8

# Mass & chassis geometry (meters, kg)
@export var mass_kg: float = 1380.0
@export var center_of_mass: Vector3 = Vector3(0.0, 0.47, -0.19)
@export var wheel_radius: float = 0.316
@export var track_half_front: float = 0.77
@export var track_half_rear: float = 0.77
@export var wheelbase_front_z: float = -1.265   # Godot forward is -Z
@export var wheelbase_rear_z: float = 1.228
@export var wheel_attach_y: float = 0.56

# Suspension (bumpy Lebanese mountain tarmac rally setup)
@export var rest_length: float = 0.36
@export var max_compression: float = 0.24
@export var spring_stiffness_front: float = 42000.0
@export var spring_stiffness_rear: float = 38500.0
@export var damper_bump: float = 5200.0
@export var damper_rebound: float = 5850.0
@export var damper_knee_mps: float = 0.16
@export var fast_bump_ratio: float = 0.28
@export var fast_rebound_ratio: float = 0.26
@export var anti_roll_front: float = 11500.0
@export var anti_roll_rear: float = 9500.0
# Effective link geometry and vertical tire rates are setup estimates.
# Roll centers measured above the road, pitch fractions of CG height.
@export var roll_center_m := Vector2(0.065, 0.105)
@export var anti_dive := 0.18
@export var anti_squat := 0.13
@export var tire_vertical_rate := 230000.0 # N/m at cold pressure
# 2D locked contact-patch sidewall/bushing compliance for pitch and roll stop-rock.
@export var stop_stiffness_lon: float = 35000.0
@export var stop_stiffness_lat: float = 82000.0
@export var stop_damping_lon: float = 3400.0
@export var stop_damping_lat: float = 9300.0

# 4G63T Turbocharged Engine & 5-Speed Close-Ratio Rally Gearbox
@export var idle_rpm: float = 1050.0
@export var redline_rpm: float = 7500.0
@export var shift_up_rpm: float = 6900.0
@export var shift_down_rpm: float = 3800.0
@export var max_boost_bar: float = 1.45
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([2.785, 1.950, 1.444, 1.096, 0.825])
@export var reverse_ratio: float = 3.416
@export var final_drive: float = 4.529
@export var drivetrain_efficiency: float = 0.88
@export var front_torque_split: float = 0.48   # AWD centre split
@export var torque_scale: float = 1.0
@export var boost_gain: float = 0.62
# Net full-load torque in Nm at each RPM knot.
# Evo peaks anchored to 370 Nm at 3500 and 271 hp at 6500 (ROADMAP).
const RPM_KNOTS := [1000, 2000, 3000, 3500, 4000, 5000, 6000, 6500, 7000, 7500]
@export var full_load_nm := PackedFloat32Array([170, 232, 342, 370, 369, 358, 319, 297, 260, 215])
@export var wheel_inertia: float = 1.35  # kg m² for one wheel
# Effective crank + flywheel inertia, dry clutch torque limit and shift timing.
@export var engine_inertia := 0.135 # kg m²
@export var clutch_capacity_nm := 535.0
@export var clutch_engage_s := 0.105
@export var shift_open_s := 0.085
@export var overrun_nm := Vector2(9.0, 0.0037) # constant + per rpm
@export var turbo_spool_s := 0.135
@export var turbo_coast_s := 0.36
@export var centre_preload_nm := 90.0
@export var centre_drive := 0.18
@export var centre_coast := 0.06
# Plate differential trial. Values are per axle (front, rear) at the wheels.
# Ramp fractions bound torque transferred between shafts, not total axle torque.
@export var diff_preload_nm := Vector2(9.0, 20.0)
@export var diff_drive := Vector2(0.075, 0.14)
@export var diff_coast := Vector2(0.015, 0.055)
@export var diff_response := Vector2(11.0, 15.0)  # Nm per rad/s before saturation
@export var brake_force_front: float = 11600.0
@export var brake_force_rear: float = 4900.0
# Rear proportioning valve slope above the knee. Leave light pedal feel intact.
@export var rear_pressure_slope := 0.70
@export var handbrake_force: float = 11000.0

# Aero & rolling resistance
@export var aero_drag_coeff: float = 0.46
@export var aero_downforce_coeff: float = 0.58
@export var rolling_resist_tarmac: float = 0.014  # fraction of normal load
@export var rolling_resist_dirt: float = 0.049

# Peak dry grip at reference load and working temperature. The two axes
# share one force ellipse. Loose surfaces retain their circular limit.
@export var mu_tarmac: float = 1.10
@export var mu_tarmac_longitudinal: float = 1.17
@export var mu_shoulder: float = 0.72
@export var mu_dirt: float = 0.56
@export var pacejka_b: float = 9.2
@export var pacejka_c: float = 1.45
@export var pacejka_e: float = -0.35

# Carcass & load sensitivity
@export var tire_load_sensitivity: float = 0.135
@export var tire_relaxation_lat_m: float = 0.44
@export var tire_relaxation_lon_m: float = 0.15
@export var pneumatic_trail_m: float = 0.020

# Four-wheel alignment (negative camber = top tilted inward; positive toe = toe-in)
@export var camber_front_deg: float = -1.5
@export var camber_rear_deg: float = -1.0
@export var camber_gain_deg_per_m: float = 6.5
@export var camber_stiffness_ratio: float = 0.09
@export var toe_front_deg: float = -0.06
@export var toe_rear_deg: float = 0.08

# Cold inflation pressures (gauge bar at 20.0 C)
@export var cold_pressure_front_bar: float = 2.05
@export var cold_pressure_rear_bar: float = 1.95

# Steering
@export var max_steer_low_deg: float = 33.0
@export var max_steer_high_deg: float = 7.5
@export var steer_speed_rate: float = 3.8

# Data-driven audio profile (swapping cars or adding new layouts needs no RallyAudio edits)
@export var audio: CarAudioSpec = CarAudioSpec.create_turbo_i4_rally()

# Sample 4G63T torque (Nm) including boost build-up
func sample_engine_torque(rpm: float, boost_01: float) -> float:
	var high := 1
	while high < RPM_KNOTS.size() - 1 and rpm > RPM_KNOTS[high]:
		high += 1
	var t := clampf(inverse_lerp(RPM_KNOTS[high - 1], RPM_KNOTS[high], rpm), 0.0, 1.0)
	var peak := lerpf(full_load_nm[high - 1], full_load_nm[high], t) * torque_scale
	if max_boost_bar <= 0.0:
		return peak
	# The torque table already includes steady boost. Scale the off-boost
	# curve by the fraction of boost available during the transient.
	var steady := smoothstep(1900.0, 3500.0, rpm)
	return peak * (1.0 + boost_gain * minf(steady, boost_01)) / (1.0 + boost_gain * steady)


func suspension_force(front: bool, stroke: float, rate: float) -> float:
	# Keep low shaft speed pitch/roll control. Open the damper bypass over
	# sharp ridges so the wheel can compress and follow the falling road.
	var spring := spring_stiffness_front if front else spring_stiffness_rear
	var damping := damper_bump if rate >= 0 else damper_rebound
	var fast := fast_bump_ratio if rate >= 0 else fast_rebound_ratio
	var slow := clampf(rate, -damper_knee_mps, damper_knee_mps)
	var damper := damping * (slow + (rate - slow) * fast)
	# Progressive stop over the last fifth of suspension travel.
	var end_stroke := maxf(stroke / max_compression - 0.8, 0.0)
	var stop := spring * max_compression * 16.0 * end_stroke * end_stroke
	return spring * stroke + damper + stop


func free_radius(front: bool) -> float:
	# wheel_radius is the rolling radius under the nominal static corner load.
	var front_weight := (wheelbase_rear_z - center_of_mass.z) / (wheelbase_rear_z - wheelbase_front_z)
	var fraction := front_weight if front else 1.0 - front_weight
	return wheel_radius + 0.5 * mass_kg * 9.81 * fraction / tire_vertical_rate


func solve_stroke(front: bool, previous: float, road: float, tire_rate: float, bias_n: float, dt: float) -> float:
	# Massless hub. Road closure is shared between spring travel and tire
	# deflection. Solve the damper implicitly at 120 Hz, including its knee.
	# With tire_rate = 0 this also gives free droop during loss of contact.
	var spring := spring_stiffness_front if front else spring_stiffness_rear
	var residual := tire_rate * (road - previous) - spring * previous - bias_n
	var damping := damper_bump if residual >= 0.0 else damper_rebound
	var slope := (spring + tire_rate) * dt
	var speed := residual / (slope + damping)
	if absf(speed) > damper_knee_mps:
		var fast := fast_bump_ratio if speed > 0.0 else fast_rebound_ratio
		var knee := signf(speed) * damper_knee_mps
		speed = knee + (residual - knee * (slope + damping)) / (slope + damping * fast)
	var stroke := clampf(previous + dt * speed, 0.0, max_compression)
	var start := max_compression * 0.8
	if stroke <= start:
		return stroke
	# Only the progressive stop is nonlinear. Its positive slope bounds the
	# solution between the start of the stop and the linear estimate.
	var end := stroke
	for iteration in 16:
		stroke = (start + end) * 0.5
		if suspension_force(front, stroke, (stroke - previous) / dt) + bias_n > tire_rate * (road - stroke):
			end = stroke
		else:
			start = stroke
	return stroke


func link_transfer(front_right_n: float, rear_right_n: float, forward_n: float, height: float) -> Vector4:
	# +X tire force (right turn) loads the left wheels. Forward thrust
	# loads the rear. Only the geometric portion bypasses spring motion.
	var f := front_right_n * roll_center_m.x / (2.0 * track_half_front)
	var r := rear_right_n * roll_center_m.y / (2.0 * track_half_rear)
	var anti := anti_squat if forward_n > 0.0 else anti_dive
	var pitch := 0.5 * forward_n * height * anti / (wheelbase_rear_z - wheelbase_front_z)
	return Vector4(f - pitch, -f - pitch, r + pitch, -r + pitch)


func front_share() -> float:
	if drivetrain == "FWD":
		return 1.0
	if drivetrain == "RWD":
		return 0.0
	return clampf(front_torque_split, 0.0, 1.0)


func brake_request_nm(front: bool, pedal: float) -> float:
	var pressure := pedal
	if not front and pressure > 0.45:
		pressure = 0.45 + (pressure - 0.45) * rear_pressure_slope
	return pressure * (brake_force_front if front else brake_force_rear) * wheel_radius * 0.5


func ratio(gear: int) -> float:
	if gear == 0:
		return 0.0
	return final_drive * (-reverse_ratio if gear < 0 else gear_ratios[gear - 1])


func centre_lock_nm(input_nm: float, delta_omega: float, reverse: bool, dt: float) -> float:
	if drivetrain != "AWD":
		return 0.0
	var ramp := centre_drive if (input_nm < 0.0) == reverse else centre_coast
	var capacity := minf(650.0, centre_preload_nm + ramp * absf(input_nm))
	# Two wheels per side of the centre clutch, so the reduced inertia is Iw.
	var limit := minf(capacity, wheel_inertia * absf(delta_omega) / dt)
	return clampf(delta_omega * 50.0, -limit, limit)


func axle_lock_nm(axle: int, input_nm: float, delta_omega: float, reverse: bool, dt: float) -> float:
	# The drive and overrun faces of the ramp load the clutch differently.
	# Preload still resists slip when the gearbox is temporarily unloaded.
	var power := input_nm * (-1.0 if reverse else 1.0) >= 0.0
	var ramp := diff_drive[axle] if power else diff_coast[axle]
	var capacity := diff_preload_nm[axle] + ramp * absf(input_nm)
	# Regularize friction near zero relative speed. Equal and opposite
	# impulses on two identical wheels may equalize but never reverse slip.
	var impulse_limit := wheel_inertia * absf(delta_omega) / (2.0 * dt)
	var limit := minf(capacity, impulse_limit)
	# On lift the plates unload to preload plus the shallower coast ramp.
	# With two ramps, also reduce the small-slip response on coast.
	# A one-way diff has no coast ramp but still has mechanical preload.
	var response := diff_response[axle]
	if not power and diff_drive[axle] > 0.0 and diff_coast[axle] > 0.0:
		response *= lerpf(1.0, sqrt(diff_coast[axle] / diff_drive[axle]), smoothstep(0.0, 250.0, absf(input_nm)))
	return clampf(delta_omega * response, -limit, limit)


# Handling prototypes share a body and wheelbase until the driving feel is signed off.
static func create_for_index(index: int) -> CarSpec:
	var car := create_evo8_spec()
	if index == 1:
		car.display_name = "Rally Hatch 1.6"
		car.short_name = "HATCH 1.6"
		car.drivetrain = "FWD"
		car.mass_kg = 1070.0
		car.roll_center_m = Vector2(0.055, 0.115)
		car.anti_dive = 0.15
		car.anti_squat = 0.08
		car.tire_vertical_rate = 198000.0
		car.center_of_mass = Vector3(0, 0.48, -0.32)
		car.full_load_nm = PackedFloat32Array([125, 148, 168, 175, 179, 183, 175, 165, 148, 117])
		car.reverse_ratio = 3.30
		car.max_boost_bar = 0.0
		car.wheel_inertia = 1.05
		car.engine_inertia = 0.095
		car.clutch_capacity_nm = 250.0
		car.shift_open_s = 0.12
		car.clutch_engage_s = 0.125
		car.overrun_nm = Vector2(7.0, 0.0029)
		car.diff_preload_nm = Vector2(10, 0)
		car.diff_drive = Vector2(0.08, 0)
		car.diff_coast = Vector2.ZERO
		car.diff_response = Vector2(7, 0)
		car.gear_ratios = PackedFloat32Array([3.32, 2.12, 1.57, 1.23, 1.0])
		car.final_drive = 4.86
		car.spring_stiffness_front = 38000.0
		car.spring_stiffness_rear = 27500.0
		car.damper_bump = 4100.0
		car.damper_rebound = 5000.0
		car.anti_roll_front = 8000.0
		car.anti_roll_rear = 10000.0
		car.brake_force_front = 9700.0
		car.brake_force_rear = 3300.0
		car.rear_pressure_slope = 0.55
		car.camber_front_deg = -1.6
		car.camber_rear_deg = -0.8
		car.toe_front_deg = -0.08
		car.toe_rear_deg = 0.06
		car.cold_pressure_front_bar = 2.05
		car.cold_pressure_rear_bar = 1.88
		car.audio = CarAudioSpec.create_na_i4_screamer()
	elif index == 2:
		car.display_name = "Rally Coupe 2.4"
		car.short_name = "COUPE 2.4"
		car.drivetrain = "RWD"
		car.mass_kg = 1210.0
		car.roll_center_m = Vector2(0.055, 0.090)
		car.anti_dive = 0.16
		car.anti_squat = 0.20
		car.tire_vertical_rate = 215000.0
		car.center_of_mass = Vector3(0, 0.44, -0.035)
		car.full_load_nm = PackedFloat32Array([173, 206, 229, 245, 249, 249, 240, 230, 210, 182])
		car.reverse_ratio = 3.30
		car.max_boost_bar = 0.0
		car.wheel_inertia = 1.22
		car.engine_inertia = 0.115
		car.clutch_capacity_nm = 370.0
		car.shift_open_s = 0.10
		car.overrun_nm = Vector2(10.0, 0.0041)
		car.diff_preload_nm = Vector2(0, 25)
		car.diff_drive = Vector2(0, 0.12)
		car.diff_coast = Vector2(0, 0.07)
		car.diff_response = Vector2(0, 16)
		car.gear_ratios = PackedFloat32Array([3.16, 2.15, 1.59, 1.24, 0.98])
		car.final_drive = 4.30
		car.spring_stiffness_front = 36500.0
		car.spring_stiffness_rear = 35000.0
		car.damper_bump = 5050.0
		car.damper_rebound = 5550.0
		car.anti_roll_rear = 11000.0
		car.brake_force_front = 9400.0
		car.brake_force_rear = 4700.0
		car.rear_pressure_slope = 0.90
		car.camber_front_deg = -1.5
		car.camber_rear_deg = -0.7
		car.toe_front_deg = -0.06
		car.toe_rear_deg = 0.0
		car.cold_pressure_front_bar = 1.95
		car.cold_pressure_rear_bar = 2.00
		car.audio = CarAudioSpec.create_na_sport_coupe()
	return car

static func create_evo8_spec() -> CarSpec:
	return CarSpec.new()
