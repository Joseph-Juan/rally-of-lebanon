class_name CarSpec
extends Resource

## Data-driven vehicle specification so adding cars later (Rally2, Evo IX, Rally4, etc.)
## requires only creating a new CarSpec without changing physics code.

@export var display_name: String = "Mitsubishi Lancer Evolution VIII (N4)"
@export var short_name: String = "EVO VIII"
@export var drivetrain: String = "AWD"
@export var car_number: int = 8

# Mass & chassis geometry (meters, kg)
@export var mass_kg: float = 1380.0
@export var center_of_mass: Vector3 = Vector3(0.0, 0.36, 0.14)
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
@export var damper_bump: float = 4400.0
@export var damper_rebound: float = 5200.0
@export var anti_roll_front: float = 11500.0
@export var anti_roll_rear: float = 9500.0

# 4G63T Turbocharged Engine & 5-Speed Close-Ratio Rally Gearbox
@export var idle_rpm: float = 1050.0
@export var redline_rpm: float = 7500.0
@export var shift_up_rpm: float = 6900.0
@export var shift_down_rpm: float = 3800.0
@export var max_boost_bar: float = 1.45
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.15, 2.08, 1.50, 1.13, 0.88])
@export var reverse_ratio: float = 3.30
@export var final_drive: float = 4.53
@export var drivetrain_efficiency: float = 0.88
@export var front_torque_split: float = 0.44   # 44% F / 56% R playful tarmac balance
@export var brake_force_front: float = 8200.0
@export var brake_force_rear: float = 5600.0
@export var handbrake_force: float = 11000.0

# Aero & rolling resistance
@export var aero_drag_coeff: float = 0.46
@export var aero_downforce_coeff: float = 0.58
@export var rolling_resist_tarmac: float = 140.0
@export var rolling_resist_dirt: float = 460.0

# Tire grip (Pacejka-style parameters tuned for worn Lebanese limestone tarmac)
@export var mu_tarmac: float = 1.02
@export var mu_shoulder: float = 0.72
@export var mu_dirt: float = 0.56
@export var pacejka_b: float = 9.2
@export var pacejka_c: float = 1.45
@export var pacejka_e: float = -0.35

# Steering
@export var max_steer_low_deg: float = 33.0
@export var max_steer_high_deg: float = 10.5
@export var steer_speed_rate: float = 6.5

# Sample 4G63T torque (Nm) including boost build-up
func sample_engine_torque(rpm: float, boost_01: float) -> float:
	var n := clampf(rpm / redline_rpm, 0.0, 1.05)
	# Naturally aspirated base curve (low-end grunt -> taper at redline)
	var na := 185.0 + 95.0 * sin(clampf(n * 1.18, 0.0, 1.0) * PI)
	if n > 0.85:
		na *= lerpf(1.0, 0.76, (n - 0.85) / 0.2)
	# Turbocharger boost adds strong mid-range pull (3500-5600 RPM)
	var boost_mult := 1.0 + boost_01 * 0.62
	return na * boost_mult

static func create_evo8_spec() -> CarSpec:
	return CarSpec.new()
