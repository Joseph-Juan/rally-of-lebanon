class_name RallyVehicle
extends RigidBody3D

## Four independent contact patches and wheel speeds on a shared 120 Hz chassis.
## Wheel order is front left, front right, rear left, rear right.

@export var spec: CarSpec

# Live inputs (can also be driven directly by automated tests!)
var use_external_input: bool = false
var ext_throttle: float = 0.0
var ext_brake: float = 0.0
var ext_steer: float = 0.0
var ext_handbrake: float = false
var ext_reverse: bool = false
var frozen_for_countdown: bool = false

var auto_transmission: bool = true
var traction_control := true
var tire_wear_enabled := true:
	set(enabled):
		tire_wear_enabled = enabled
		# Keep each wheel's history so a mid-run toggle cannot renew tread.
		for tire in tires:
			tire.wear_enabled = enabled
var torque_cut := 0.0
var launch_held := false
var scrub_speed := 0.0
var axle_scrub := Vector2.ZERO # front, rear
var paved_scrub := Vector2.ZERO
var abs_pulse := 0.0
var wheelspin_speed := 0.0
var centre_transfer_nm := 0.0
var axle_transfer_nm := Vector2.ZERO
var _keyboard_brake_time := 0.0
var gamepad: GamepadController

# Telemetry state
var speed_mps: float = 0.0
var speed_kmh: float = 0.0
var forward_speed: float = 0.0
const Powertrain = preload("res://scripts/vehicles/powertrain.gd")
var motor := Powertrain.new()
var engine_rpm: float:
	get: return motor.rpm
var boost_bar: float:
	get: return motor.boost_bar
var current_gear: int = 1   # -1 = R, 0 = N, 1..5 = gears
var steer_angle_rad: float = 0.0
var throttle_in: float = 0.0
var brake_in: float = 0.0
var handbrake_on: bool = false
var reverse_in: bool = false
var high_beams_on: bool = false
var wheels_grounded: int = 0
var primary_surface: String = "tarmac"
var avg_slip_ratio: float = 0.0
var lateral_g: float = 0.0
var longitudinal_g: float = 0.0
var is_reversing: bool = false
var backfire_timer: float = 0.0

var tires: Array[RallyTire] = []
var air_c := 22.0
var road_c := 30.0
var vertical_g := 0.0
var peak_bump_g := 0.0
var peak_travel_mm := 0.0
var _settling := 0.0
var wheel_hits: Array[Dictionary] = []
var wheel_local_pos: Array[Vector3] = []
var wheel_compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var prev_compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var tire_deflection_m := Vector4.ZERO
var link_load_n := Vector4.ZERO
var _patch_right_n := Vector4.ZERO
var _patch_forward_n := Vector4.ZERO
var wheel_spin_angle: Array[float] = [0.0, 0.0, 0.0, 0.0]
var wheel_surfaces: Array[String] = ["tarmac", "tarmac", "tarmac", "tarmac"]
var wheel_dust: Array[CPUParticles3D] = []

var visual_refs: Dictionary = {}
var _prev_vel: Vector3 = Vector3.ZERO
var _hill_hold := true
var _shift_cooldown: float = 0.0
var _manual_override_timer: float = 0.0
var _prev_throttle: float = 0.0
var _headlights_night_boost: float = 1.0


func _ready() -> void:
	if spec == null:
		spec = CarSpec.create_evo8_spec()

	set_car(spec)
	_reset_wheels()
	# Drag and rolling resistance are modelled below. Avoid hidden speed loss
	# from the project's default linear damping.
	linear_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = DAMP_MODE_REPLACE
	angular_damp = 0.08
	continuous_cd = true
	can_sleep = false

	# Collision hull (elevated cleanly above wheel contact height)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.80, 1.05, 4.26)
	col.shape = box
	col.position = Vector3(0.0, 0.84, 0.0)
	add_child(col)

	visual_refs = LancerEvoVisual.build(self)

	# Subtle tire/dust particle emitters at each wheel
	var haze := GradientTexture2D.new()
	haze.fill = GradientTexture2D.FILL_RADIAL
	haze.fill_from = Vector2(0.5, 0.5)
	haze.fill_to = Vector2(1.0, 0.5)
	haze.gradient = Gradient.new()
	haze.gradient.colors = PackedColorArray([Color(1, 1, 1, 0.30), Color(1, 1, 1, 0)])
	var mist := StandardMaterial3D.new()
	mist.albedo_texture = haze
	mist.vertex_color_use_as_albedo = true
	mist.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mist.billboard_keep_scale = true
	mist.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var puff := QuadMesh.new()
	puff.size = Vector2(1.9, 1.9)
	puff.material = mist
	for i in range(4):
		var p := CPUParticles3D.new()
		p.emitting = false
		p.amount = 18
		p.lifetime = 0.45
		p.local_coords = false
		p.direction = Vector3(0, 1, 0)
		p.spread = 42.0
		p.initial_velocity_min = 1.2
		p.initial_velocity_max = 3.2
		p.gravity = Vector3(0, -3.5, 0)
		p.scale_amount_min = 0.16
		p.scale_amount_max = 0.48
		p.mesh = puff
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p)
		wheel_dust.append(p)

	wheel_hits.resize(4)
	for i in range(4):
		wheel_hits[i] = {"grounded": false, "surface": "none"}


func set_car(new_spec: CarSpec) -> void:
	spec = new_spec
	mass = spec.mass_kg
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = spec.center_of_mass
	# Wheel anchor points: [FL, FR, RL, RR] (forward = -Z)
	wheel_local_pos = [
		Vector3(-spec.track_half_front, spec.wheel_attach_y, spec.wheelbase_front_z),
		Vector3( spec.track_half_front, spec.wheel_attach_y, spec.wheelbase_front_z),
		Vector3(-spec.track_half_rear,  spec.wheel_attach_y, spec.wheelbase_rear_z),
		Vector3( spec.track_half_rear,  spec.wheel_attach_y, spec.wheelbase_rear_z),
	]
	if tires.size() == 4:
		for i in 4:
			tires[i].cold_pressure_bar = spec.cold_pressure_front_bar if i < 2 else spec.cold_pressure_rear_bar
			tires[i].current_pressure_bar()


func _reset_wheels() -> void:
	tires.clear()
	wheels_grounded = 0
	primary_surface = "none"
	tire_deflection_m = Vector4.ZERO
	link_load_n = Vector4.ZERO
	_patch_right_n = Vector4.ZERO
	_patch_forward_n = Vector4.ZERO
	_settling = 0.65
	peak_bump_g = 0.0
	peak_travel_mm = 0.0
	for i in 4:
		var tire := RallyTire.new()
		tire.tread_c = air_c
		tire.core_c = air_c
		tire.cold_pressure_bar = spec.cold_pressure_front_bar if i < 2 else spec.cold_pressure_rear_bar
		tire.wear = 0.0
		tire.wear_enabled = tire_wear_enabled
		tire.surface = "none"
		wheel_surfaces[i] = "none"
		tire.current_pressure_bar()
		tires.append(tire)
		wheel_spin_angle[i] = 0.0
	_hill_hold = true
	torque_cut = 0.0
	launch_held = false
	axle_scrub = Vector2.ZERO
	paved_scrub = Vector2.ZERO
	abs_pulse = 0.0
	scrub_speed = 0.0
	wheelspin_speed = 0.0
	centre_transfer_nm = 0.0
	axle_transfer_nm = Vector2.ZERO
	_keyboard_brake_time = 0.0
	motor = Powertrain.new()
	motor.rpm = spec.idle_rpm
	_shift_cooldown = 0.0
	backfire_timer = 0.0
	_prev_throttle = 0.0
	throttle_in = 0.0
	brake_in = 0.0
	handbrake_on = false
	speed_mps = 0.0
	speed_kmh = 0.0
	forward_speed = 0.0
	avg_slip_ratio = 0.0


func reset_to_pose(pos: Vector3, yaw_rad: float) -> void:
	_reset_wheels()
	global_position = pos
	global_rotation = Vector3(0.0, yaw_rad, 0.0)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	current_gear = 1
	steer_angle_rad = 0.0
	is_reversing = false
	reverse_in = false
	_manual_override_timer = 0.0
	_prev_vel = Vector3.ZERO
	wheel_compression = [0.0, 0.0, 0.0, 0.0]
	prev_compression = [0.0, 0.0, 0.0, 0.0]
	# Seed the camera's interpolation history before its first reset and
	# discard the previous location on every teleport, including mode changes.
	get_global_transform_interpolated()
	reset_physics_interpolation()


func toggle_high_beams() -> bool:
	high_beams_on = not high_beams_on
	set_headlights_strength(_headlights_night_boost)
	return high_beams_on


func set_headlights_strength(strength: float) -> void:
	_headlights_night_boost = strength
	var eff_energy: float = maxf(strength * 2.2, 3.4) if high_beams_on else strength
	var eff_range: float = 95.0 if high_beams_on else 46.0
	var spots: Array = visual_refs.get("head_spots", [])
	for s in spots:
		var sp: SpotLight3D = s as SpotLight3D
		sp.light_energy = eff_energy
		sp.spot_range = eff_range
	var hmat: StandardMaterial3D = visual_refs.get("head_mat", null)
	if hmat:
		hmat.emission_energy_multiplier = 1.2 + eff_energy * 0.45
	var hmats: Array = visual_refs.get("head_mats", [])
	for hm in hmats:
		(hm as StandardMaterial3D).emission_energy_multiplier = 0.7 + eff_energy * 0.55


func _physics_process(delta: float) -> void:
	_read_inputs(delta)
	_update_drivetrain(delta)
	_apply_suspension_and_tires(delta)
	_apply_aero(delta)
	_update_visuals(delta)

	# Compute G-forces
	var accel := (linear_velocity - _prev_vel) / maxf(delta, 0.0001)
	_prev_vel = linear_velocity
	var local_accel := global_transform.basis.inverse() * accel
	lateral_g = clampf(local_accel.x / 9.81, -4.0, 4.0)
	longitudinal_g = clampf(-local_accel.z / 9.81, -4.0, 4.0)
	vertical_g = accel.y / 9.81
	_settling -= delta
	if _settling <= 0.0:
		peak_bump_g = maxf(peak_bump_g, absf(vertical_g))
		peak_travel_mm = maxf(peak_travel_mm, float(wheel_compression.max()) * 1000.0)


func _read_inputs(delta: float) -> void:
	if gamepad != null and gamepad.menu_blocking_drive:
		throttle_in = 0.0
		brake_in = 0.5 if linear_velocity.length() < 2.0 else 0.0
		handbrake_on = false
		reverse_in = false
		steer_angle_rad = move_toward(steer_angle_rad, 0.0, delta * 3.0)
		return

	var raw_th: float = 0.0
	var raw_br: float = 0.0
	var raw_st: float = 0.0
	var raw_hb: bool = false
	var raw_rev: bool = false
	var is_analog_steer: bool = false

	if use_external_input:
		raw_th = ext_throttle
		raw_br = ext_brake
		raw_st = ext_steer
		raw_hb = bool(ext_handbrake)
		raw_rev = ext_reverse
	else:
		if gamepad != null:
			var inp: Dictionary = gamepad.read_drive_inputs()
			raw_th = float(inp["throttle"])
			raw_br = float(inp["brake"])
			raw_st = float(inp["steer"])
			raw_hb = bool(inp["handbrake"])
			raw_rev = bool(inp["reverse"])
			is_analog_steer = bool(inp["is_analog_steer"])
		else:
			raw_th = Input.get_action_strength("throttle")
			raw_br = Input.get_action_strength("brake")
			raw_st = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
			raw_hb = Input.is_action_pressed("handbrake")

		if not frozen_for_countdown:
			var shift_up_pressed: bool = Input.is_action_just_pressed("shift_up")
			var shift_dn_pressed: bool = Input.is_action_just_pressed("shift_down")
			if gamepad != null:
				if gamepad.just_shift_up:
					shift_up_pressed = true
					gamepad.just_shift_up = false
				if gamepad.just_shift_down:
					shift_dn_pressed = true
					gamepad.just_shift_down = false
			if shift_up_pressed and request_shift(current_gear + 1):
				_manual_override_timer = 3.0
			elif shift_dn_pressed and request_shift(current_gear - 1):
				_manual_override_timer = 3.0

	if frozen_for_countdown:
		# Allow revving the Evo at the start line!
		throttle_in = raw_th
		brake_in = 1.0
		handbrake_on = true
		reverse_in = false
		steer_angle_rad = move_toward(steer_angle_rad, 0.0, delta * 4.0)
		return

	# Light filtering for real pressure, a slower ramp for buttons.
	var analog := gamepad != null and gamepad.pressure.available() and gamepad.using_gamepad and not use_external_input
	throttle_in = move_toward(throttle_in, raw_th, delta * (18.0 if analog else (4.5 if raw_th > throttle_in else 9.0)))
	brake_in = move_toward(brake_in, raw_br, delta * (20.0 if analog else (6.5 if raw_br > brake_in else 10.0)))
	handbrake_on = raw_hb
	reverse_in = raw_rev

	# Keep the usual high-speed sensitivity until the driver asks for
	# countersteer. No automatic steering input or corrective yaw torque.
	var local_vel := global_transform.basis.inverse() * linear_velocity
	var limit := steering_range(raw_st, -local_vel.z, local_vel.x)
	var target_steer := limit * clampf(raw_st, -1.0, 1.0)
	var rate := spec.steer_speed_rate * (1.35 if is_analog_steer else 1.0)
	var travel := limit
	if absf(target_steer) < absf(steer_angle_rad) or target_steer * steer_angle_rad < 0.0:
		rate *= 1.45
		# Releasing the stick removes the extra countersteer range. The rack
		# must still unwind the angle already applied at the wheels.
		travel = maxf(limit, absf(steer_angle_rad))
	steer_angle_rad = move_toward(steer_angle_rad, target_steer, rate * travel * delta)

	# Smart anti-lag pop on high-RPM throttle lift
	if _prev_throttle > 0.7 and raw_th < 0.15 and engine_rpm > 4700.0:
		backfire_timer = 0.12
	_prev_throttle = raw_th
	if backfire_timer > 0.0:
		backfire_timer -= delta


func steering_limit(speed: float) -> float:
	var travel := 1.0 / (1.0 + pow(speed / 9.0, 2.0))
	return deg_to_rad(lerpf(spec.max_steer_high_deg, spec.max_steer_low_deg, travel))


func steering_range(stick: float, forward: float, sideways: float) -> float:
	var base := steering_limit(absf(forward))
	if forward <= 2.0 or stick * sideways >= 0.0:
		return base
	# Allow the front wheels to point along the actual velocity in a slide.
	# Preserve precision near stick center and keep the physical rack stop.
	var drift := atan2(absf(sideways), forward)
	var reserve := maxf(0.0, drift - deg_to_rad(3.0)) * smoothstep(0.1, 0.8, absf(stick))
	return minf(base + reserve, deg_to_rad(spec.max_steer_low_deg))


func request_shift(gear: int) -> bool:
	if current_gear < 1 or gear < 1 or gear > spec.gear_ratios.size() or abs(gear - current_gear) != 1 or motor.cut_left > 0.0:
		return false
	var lower := gear < current_gear
	# Protect both manual and assisted shifts against a mechanical over-rev.
	if lower and absf(_shaft_speed()) * spec.ratio(gear) * Powertrain.TO_RPM > spec.redline_rpm:
		return false
	motor.shift(spec, lower)
	current_gear = gear
	_shift_cooldown = 0.30 if not lower else 0.26
	if not lower:
		backfire_timer = 0.08
	return true


func _update_drivetrain(delta: float) -> void:
	var local_vel := global_transform.basis.inverse() * linear_velocity
	forward_speed = -local_vel.z
	speed_mps = linear_velocity.length()
	speed_kmh = speed_mps * 3.6

	if _shift_cooldown > 0.0:
		_shift_cooldown -= delta
	if _manual_override_timer > 0.0:
		_manual_override_timer = maxf(0.0, _manual_override_timer - delta)

	# At rest the automatic clutch opens against a firm brake. The driver
	# can build revs and boost, then engage first by releasing the brake.
	launch_held = not frozen_for_countdown and not reverse_in and speed_mps < 0.65 and throttle_in > 0.08 and brake_in >= (0.30 if launch_held else 0.65)
	if launch_held:
		is_reversing = false
		current_gear = 1
		motor.cut_left = 0.0
		_keyboard_brake_time = 0.0
	# GT6 dedicated Reverse (△) vs Keyboard brake-to-reverse
	if not frozen_for_countdown:
		if reverse_in:
			if forward_speed > 2.2:
				brake_in = 1.0
				throttle_in = 0.0
				is_reversing = false
			else:
				is_reversing = true
				current_gear = -1
		elif (gamepad != null and gamepad.using_gamepad) or use_external_input:
			if is_reversing:
				is_reversing = false
				current_gear = maxi(1, current_gear)
		elif auto_transmission:
			# Ignore brake pressure remaining from a countdown or menu transition.
			if Input.is_action_pressed("brake") and brake_in > 0.45 and throttle_in < 0.08 and forward_speed < 0.3:
				_keyboard_brake_time += delta
			else:
				_keyboard_brake_time = 0.0
			if _keyboard_brake_time > 0.65:
				is_reversing = true
				current_gear = -1
			elif throttle_in > 0.25 and is_reversing and forward_speed > -1.0:
				is_reversing = false
				current_gear = 1

	# Avoid upshifting solely because the driven wheels have broken traction.
	if auto_transmission and _manual_override_timer <= 0.0 and not frozen_for_countdown and not is_reversing and not launch_held and _shift_cooldown <= 0.0:
		var wheel_omega := absf(_shaft_speed())
		if engine_rpm >= spec.shift_up_rpm and wheel_omega * spec.wheel_radius < absf(forward_speed) * 1.22 + 1.0:
			request_shift(current_gear + 1)
		elif engine_rpm <= spec.shift_down_rpm and current_gear > 1:
			request_shift(current_gear - 1)


func _shaft_speed() -> float:
	var front := (tires[0].omega + tires[1].omega) * 0.5
	var rear := (tires[2].omega + tires[3].omega) * 0.5
	return lerpf(rear, front, spec.front_share())


func _drive_torque(delta: float) -> float:
	# Optional slip control for a digital accelerator. Cut engine torque only,
	# never correct yaw, change grip or apply a force to the body.
	var slip := 0.0
	if traction_control and not handbrake_on and not is_reversing and throttle_in > 0.05:
		for i in 4:
			if tires[i].load_n > 100.0 and tires[i].drive_nm > 0.0:
				slip = maxf(slip, tires[i].slip_ratio)
	var threshold := (0.11 if primary_surface == "tarmac" else 0.18) + 0.045 * _lfb_overlap()
	# At low speed the flywheel is still discharging through the clutch.
	# Reduce the initial ignition cut to avoid a stall as the tires hook up.
	var max_cut := lerpf(0.36, 0.75, smoothstep(0.0, 9.0, absf(forward_speed)))
	var reduction := max_cut * smoothstep(threshold, threshold + 0.24, slip)
	torque_cut = move_toward(torque_cut, reduction, delta * (8.0 if reduction > torque_cut else 4.0))
	if not traction_control:
		torque_cut = 0.0
	var pedal := (1.0 if reverse_in else brake_in) * 0.55 if is_reversing else throttle_in
	var open := frozen_for_countdown or (handbrake_on and spec.front_share() < 1.0)
	return motor.begin_step(spec, delta, current_gear, _shaft_speed(), pedal, torque_cut, launch_held, open, traction_control)


func _lfb_overlap() -> float:
	if is_reversing or launch_held or frozen_for_countdown:
		return 0.0
	return smoothstep(0.15, 0.55, throttle_in) * smoothstep(0.05, 0.25, brake_in) * (1.0 - smoothstep(0.45, 0.75, brake_in)) * smoothstep(3.5, 8.0, forward_speed)


func _wheel_steer(i: int) -> float:
	if i >= 2 or absf(steer_angle_rad) < 0.0001:
		return 0.0
	# Inner wheel follows a tighter circle than the outer wheel.
	var wheelbase := spec.wheelbase_rear_z - spec.wheelbase_front_z
	return atan(wheelbase / (wheelbase / tan(steer_angle_rad) + wheel_local_pos[i].x))


func _wheel_toe(i: int) -> float:
	var toe_deg: float = spec.toe_front_deg if i < 2 else spec.toe_rear_deg
	var side: float = -1.0 if (i % 2 == 0) else 1.0
	return side * deg_to_rad(toe_deg)


func _wheel_dynamic_camber_deg(i: int, comp: float) -> float:
	var base_deg: float = spec.camber_front_deg if i < 2 else spec.camber_rear_deg
	return base_deg - spec.camber_gain_deg_per_m * comp


func _wheel_camber_rad(i: int, right: Vector3, comp: float) -> float:
	var side: float = -1.0 if (i % 2 == 0) else 1.0
	var chassis_lean: float = asin(clampf(global_transform.basis.y.dot(right), -0.45, 0.45))
	return chassis_lean + side * deg_to_rad(_wheel_dynamic_camber_deg(i, comp))


const TREAD_ARC_ANGLES := [0.0, 0.2792527, -0.2792527] # 0 deg, +16 deg, -16 deg


func _apply_suspension_and_tires(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	var exclude := [get_rid()]

	var surf_counts := {"tarmac": 0, "shoulder": 0, "dirt": 0}
	var grounded_count := 0
	var slip_accum := 0.0
	var normal_loads: Array[float] = [0.0, 0.0, 0.0, 0.0]

	# Pass 1: measure road closure across a 3-ray circular tread arc in each
	# steered wheel's rolling plane so curbs and ridges climb smoothly.
	var closure := Vector4.ZERO
	var height := 0.0
	var hits := 0
	for i in range(4):
		var free_r := spec.free_radius(i < 2)
		var max_ray_len := spec.rest_length + free_r
		prev_compression[i] = wheel_compression[i]
		var wp_world := global_transform * wheel_local_pos[i]
		var wheel_up := global_transform.basis.y
		var ray_dir := -wheel_up
		var wheel_fwd := (-global_transform.basis.z).rotated(wheel_up, _wheel_steer(i) + _wheel_toe(i))
		var best_hit: Dictionary = {}
		var best_closure: float = -INF
		var best_alpha: float = 0.0
		var arc_count: int = 3 if speed_mps > 0.25 else 1
		for ai in arc_count:
			var alpha: float = TREAD_ARC_ANGLES[ai]
			var s_off: float = free_r * sin(alpha)
			var arc_rise: float = free_r * (1.0 - cos(alpha))
			var ray_len: float = max_ray_len - arc_rise
			var origin_a: Vector3 = wp_world + wheel_fwd * s_off
			var query := PhysicsRayQueryParameters3D.create(origin_a, origin_a + ray_dir * ray_len)
			query.exclude = exclude
			query.collide_with_areas = false
			var cand_hit := space.intersect_ray(query)
			if cand_hit.is_empty():
				continue
			var dist_a: float = origin_a.distance_to(cand_hit.position)
			var cand_closure: float = ray_len - dist_a
			if cand_closure > best_closure:
				best_closure = cand_closure
				best_hit = cand_hit
				best_alpha = alpha

		if best_hit.is_empty():
			wheel_hits[i] = {}
			_patch_right_n[i] = 0.0
			_patch_forward_n[i] = 0.0
			continue
		if best_alpha != 0.0:
			best_hit = best_hit.duplicate()
			best_hit["normal"] = (Vector3(best_hit["normal"]) - wheel_fwd * (sin(best_alpha) * 0.22)).normalized()
		wheel_hits[i] = best_hit
		closure[i] = maxf(0.0, best_closure)
		var eq_dist: float = max_ray_len - closure[i]
		height += eq_dist + center_of_mass.y - spec.wheel_attach_y
		hits += 1

	# Use last tick's actual road forces in chassis axes, including steering.
	# The contact patch still supplies the full external moment. Link loads
	# oppose part of the body roll/pitch, with no duplicate body torque.
	link_load_n = spec.link_transfer(_patch_right_n.x + _patch_right_n.y,
		_patch_right_n.z + _patch_right_n.w, _patch_forward_n.dot(Vector4.ONE),
		maxf(0.0, height / maxi(1, hits)))
	var bar_f := (prev_compression[0] - prev_compression[1]) * spec.anti_roll_front
	var bar_r := (prev_compression[2] - prev_compression[3]) * spec.anti_roll_rear
	var bias := link_load_n + Vector4(bar_f, -bar_f, bar_r, -bar_r)
	for i in 4:
		var hit := wheel_hits[i]
		var tire := tires[i]
		var rate := spec.tire_vertical_rate * tire.pressure_bar / tire.cold_pressure_bar
		var comp := 0.0
		if not hit.is_empty():
			comp = spec.solve_stroke(i < 2, prev_compression[i], closure[i], rate, bias[i], delta)
		_patch_right_n[i] = 0.0
		_patch_forward_n[i] = 0.0
		if hit.is_empty() or comp >= closure[i]:
			# A ray can reach the road before the rebounding wheel does.
			wheel_compression[i] = spec.solve_stroke(i < 2, prev_compression[i], 0.0, 0.0, bias[i], delta)
			tire_deflection_m[i] = 0.0
			wheel_hits[i] = {"grounded": false, "surface": "none"}
			wheel_surfaces[i] = "none"
			continue
		grounded_count += 1
		wheel_compression[i] = comp
		tire_deflection_m[i] = closure[i] - comp
		normal_loads[i] = tire_deflection_m[i] * rate

		var collider: Object = hit.collider
		var surf := "dirt"
		if collider and collider.has_meta("surface_type"):
			surf = str(collider.get_meta("surface_type"))
		wheel_surfaces[i] = surf
		if surf_counts.has(surf):
			surf_counts[surf] += 1

		wheel_hits[i] = {
			"grounded": true,
			"point": hit.position,
			"normal": hit.normal,
			"surface": surf,
		}

	wheels_grounded = grounded_count
	if grounded_count == 0:
		primary_surface = "none"
	elif surf_counts["tarmac"] >= surf_counts["shoulder"] and surf_counts["tarmac"] >= surf_counts["dirt"] and surf_counts["tarmac"] > 0:
		primary_surface = "tarmac"
	elif surf_counts["shoulder"] >= surf_counts["dirt"] and surf_counts["shoulder"] > 0:
		primary_surface = "shoulder"
	elif surf_counts["dirt"] > 0:
		primary_surface = "dirt"

	# Compute all transfers from the same wheel speeds before stepping tires.
	var torque := _drive_torque(delta)
	var drive: Array[float] = []
	# Couple the two axle shafts on AWD. Transfer torque away from the faster
	# axle without adding any net drive. Release the centre on handbrake use.
	centre_transfer_nm = 0.0
	if spec.drivetrain == "AWD" and not handbrake_on:
		var delta_omega := (tires[0].omega + tires[1].omega - tires[2].omega - tires[3].omega) * 0.5
		var coupling := maxf(1.0 - smoothstep(0.02, 0.24, brake_in), 0.35 * _lfb_overlap())
		centre_transfer_nm = spec.centre_lock_nm(torque, delta_omega, is_reversing, delta) * coupling
	for axle in 2:
		var share := spec.front_share() if axle == 0 else 1.0 - spec.front_share()
		var difference := tires[axle * 2].omega - tires[axle * 2 + 1].omega
		var axle_nm := torque * share + (-centre_transfer_nm if axle == 0 else centre_transfer_nm)
		var lock := spec.axle_lock_nm(axle, axle_nm, difference, is_reversing, delta) if share > 0.0 else 0.0
		axle_transfer_nm[axle] = lock
		var half := axle_nm * 0.5
		drive.append(half - lock)
		drive.append(half + lock)

	# Hold only at spawn/countdown or following a deliberate stop.
	if throttle_in > 0.01 or is_reversing or speed_mps > 1.2:
		_hill_hold = false
	elif (brake_in > 0.15 or handbrake_on) and speed_mps < 0.45:
		_hill_hold = true
	elif speed_mps < 0.12 and absf(global_transform.basis.z.y) < 0.03:
		_hill_hold = true
	var holding := launch_held or frozen_for_countdown or (_hill_hold and speed_mps < 0.85)
	var stopping_no_gas := not is_reversing and throttle_in <= 0.03 and not launch_held
	var scrub_target := Vector2.ZERO
	var paved_target := Vector2.ZERO
	abs_pulse = move_toward(abs_pulse, 0.0, 18.0 * delta) if brake_in > 0.0 and not holding else 0.0
	scrub_speed = 0.0
	wheelspin_speed = 0.0
	var com_offset := global_transform.basis * center_of_mass
	for i in 4:
		var tire := tires[i]
		var rear_lock := handbrake_on and i >= 2
		var brake := spec.brake_request_nm(i < 2, 0.0 if is_reversing else brake_in)
		if rear_lock:
			brake += spec.handbrake_force * spec.wheel_radius * 0.5
		var hit := wheel_hits[i]
		if not hit["grounded"]:
			tire.step(spec, delta, Vector2(speed_mps, 0.0), 0.0, 0.0, 0.0, drive[i], brake, false, air_c, road_c, -1.0, "none", 0.0)
			wheel_spin_angle[i] -= tire.omega * delta
			wheel_dust[i].emitting = false
			continue

		var normal: Vector3 = hit["normal"]
		var contact: Vector3 = hit["point"]
		var offset := contact - global_position
		var forward := (-global_transform.basis.z).slide(normal).normalized().rotated(normal, _wheel_steer(i) + _wheel_toe(i))
		var right := forward.cross(normal)
		# RigidBody3D forces use origin-relative points, velocities rotate about COM.
		var velocity := linear_velocity + angular_velocity.cross(offset - com_offset)
		var local := Vector2(velocity.dot(forward), velocity.dot(right))
		var surf := wheel_surfaces[i]
		var mu := spec.mu_tarmac
		var rolling := spec.rolling_resist_tarmac
		if surf == "shoulder":
			mu = spec.mu_shoulder
			rolling *= 1.9
		elif surf != "tarmac":
			mu = spec.mu_dirt
			rolling = spec.rolling_resist_dirt
		var load_n := normal_loads[i]
		var long_mu := spec.mu_tarmac_longitudinal if surf == "tarmac" else -1.0
		var camber := _wheel_camber_rad(i, right, wheel_compression[i])
		tire.step(spec, delta, local, load_n, mu, rolling, drive[i], brake, not rear_lock, air_c, road_c, long_mu, surf, camber)
		var slope := Vector2(forward.y, right.y) * load_n / maxf(normal.y, 0.5)
		var wheel_spinning: bool = absf(tire.omega * spec.wheel_radius - local.x) > 1.6 and throttle_in > 0.03
		var lock_lon: bool = holding or (stopping_no_gas and speed_mps < 0.70 and (brake_in > 0.12 or rear_lock))
		var lock_lat: bool = holding or (stopping_no_gas and not wheel_spinning and speed_mps < 0.58 and absf(local.y) < 0.52)
		tire.apply_stop_anchor(spec, delta, local, slope, lock_lon, lock_lat, _settling > 0.0)
		var patch := forward * tire.force.x + right * tire.force.y
		_patch_right_n[i] = patch.dot(global_transform.basis.x)
		_patch_forward_n[i] = -patch.dot(global_transform.basis.z)
		apply_force(normal * load_n + patch, offset)
		if not holding and absf(tire.aligning_mz_nm) > 0.01:
			apply_torque(normal * tire.aligning_mz_nm)
		wheel_spin_angle[i] -= tire.omega * delta
		var spin := tire.omega * spec.wheel_radius - local.x
		var scrub := Vector2(spin, local.y).length()
		tire.scrub = scrub
		if load_n > 120.0 and not holding:
			var axle := i >> 1
			var cue := tire.scrub_intensity()
			scrub_target[axle] = maxf(scrub_target[axle], cue)
			if surf == "tarmac":
				paved_target[axle] = maxf(paved_target[axle], cue)
			if tire.abs_dump:
				abs_pulse = 1.0
			scrub_speed = maxf(scrub_speed, scrub)
			if drive[i] > 0.0:
				wheelspin_speed = maxf(wheelspin_speed, spin)
		var slip := clampf(Vector2(tire.slip_ratio, tire.slip_angle / 0.45).length(), 0.0, 1.5)
		slip_accum += slip
		wheel_dust[i].global_position = contact + normal * 0.12
		wheel_dust[i].color = Color("d4dadf") if surf == "tarmac" else Color("c4a576")
		wheel_dust[i].emitting = not holding and load_n > 120.0 and (scrub > 4.0 or (surf != "tarmac" and absf(local.x) > 3.5))

	var impulse := motor.finish_step(spec, delta, _shaft_speed())
	if impulse != 0.0:
		for i in 4:
			var share := spec.front_share() if i < 2 else 1.0 - spec.front_share()
			var correction := impulse * share * 0.5
			tires[i].omega += correction / spec.wheel_inertia
			tires[i].drive_nm += correction / delta
	avg_slip_ratio = slip_accum * 0.25
	# Smooth only the effects, never the force or the controller input.
	var response := 1.0 - exp(-delta / 0.04)
	axle_scrub = axle_scrub.lerp(scrub_target, response)
	paved_scrub = paved_scrub.lerp(paved_target, response)


func grip_status() -> String:
	if launch_held:
		return "LAUNCH   •   Release brake"
	if wheelspin_speed > 2.0:
		return "WHEELSPIN   +%.0f km/h" % (wheelspin_speed * 3.6)
	var front := (absf(tires[0].slip_angle) + absf(tires[1].slip_angle)) * 0.5
	var rear := (absf(tires[2].slip_angle) + absf(tires[3].slip_angle)) * 0.5
	return "SLIP     F %.1f°     R %.1f°" % [rad_to_deg(front), rad_to_deg(rear)]


func _apply_aero(_delta: float) -> void:
	var spd := linear_velocity.length()
	if spd < 0.5:
		return
	var drag := -linear_velocity.normalized() * (spd * spd * spec.aero_drag_coeff)
	apply_central_force(drag)
	if wheels_grounded >= 2:
		apply_central_force(-global_transform.basis.y * (spd * spd * spec.aero_downforce_coeff))


func _update_visuals(_delta: float) -> void:
	var pivots: Array = visual_refs.get("wheel_pivots", [])
	var spinners: Array = visual_refs.get("wheel_spinners", [])
	var rests: Array = visual_refs.get("wheel_rest_positions", [])
	var is_glb := bool(visual_refs.get("is_glb_model", false))

	for i in range(mini(4, pivots.size())):
		var piv: Node3D = pivots[i]
		var spn: Node3D = spinners[i]
		if is_glb and rests.size() == 4:
			var rest: Vector3 = rests[i]
			var travel := clampf(wheel_compression[i] - 0.085, -0.09, 0.08)
			piv.position = Vector3(rest.x, rest.y + travel, rest.z)
		else:
			var wp := wheel_local_pos[i]
			var drop := spec.rest_length - wheel_compression[i]
			piv.position = Vector3(wp.x, wp.y - drop, wp.z)
		var side: float = -1.0 if (i % 2 == 0) else 1.0
		var vis_camber: float = -side * deg_to_rad(_wheel_dynamic_camber_deg(i, wheel_compression[i]))
		piv.rotation = Vector3(0.0, _wheel_steer(i) + _wheel_toe(i), vis_camber)
		spn.rotation.x = wheel_spin_angle[i]

	var braking := (brake_in > 0.15 or handbrake_on)
	var tmat: StandardMaterial3D = visual_refs.get("tail_mat", null)
	if tmat:
		tmat.emission_energy_multiplier = 4.2 if braking else 0.7
	var bmats: Array = visual_refs.get("brake_mats", [])
	for bm in bmats:
		(bm as StandardMaterial3D).emission_energy_multiplier = 4.2 if braking else 0.35

	var flame: MeshInstance3D = visual_refs.get("exhaust_flame", null)
	if flame:
		flame.visible = (backfire_timer > 0.0)
