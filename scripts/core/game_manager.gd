class_name GameManager
extends Node3D

## Root controller connecting ZanWorldBuilder, RallyVehicle (Evo VIII), RallyCamera,
## SkyAndLighting, PacenoteSystem, RallyAudio, HUDController, and MenuOverlay.
## Supports both:
##   - RALLY MODE (SS1 — Zane Village Sprint: countdown, timer, splits, pacenotes, ghost, best time)
##   - FREE ROAM MODE (Forza-style open Zan roads, time-of-day, cameras, graphics quality)

enum Mode { RALLY, FREE_ROAM, AIRFIELD }
const DriveBenchmark = preload("res://scripts/core/drive_benchmark.gd")
var benchmark: DriveBenchmark
var airfield: TestAirfield
var bump_test := false
var braking_m := 0.0
var _brake_active := false
var _last_speed := 0.0
var _last_ground_pos := Vector2.ZERO
var line_enabled := true
var circuit_line: RacingLine
var stage_line: RacingLine
var climate := 0
const AIR := [22.0, 4.0, 36.0]
const ROAD := [30.0, 6.0, 52.0]
enum Quality { LOW, MEDIUM, BALANCED, HIGH }
const QUALITY_NAMES := ["LOW", "MEDIUM", "BALANCED", "HIGH"]
const MSAA := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X]
const BEST_TIME_PATH := "user://zan_ss1_physics2_car%d_best.json"
var tire_wear_path := "user://tire_wear.cfg"
var active_car_index: int = 0

var mode: Mode = Mode.RALLY
var quality_level: int = Quality.BALANCED
var world: ZanWorldBuilder
var sky: SkyAndLighting
var vehicle: RallyVehicle
var cam: RallyCamera
var audio_sys: RallyAudio
var gamepad: GamepadController
var updater: CloudUpdater
var pacenotes: PacenoteSystem
var hud: HUDController
var menu: MenuOverlay
var _auto_calibration_shown: bool = false

# Stage state
var countdown_timer: float = 0.0
var stage_running: bool = false
var stage_finished: bool = false
var stage_time: float = 0.0
var best_time: float = 0.0
var current_dist_m: float = 0.0
var sector_times: Array[float] = [0.0, 0.0]
var sector_done: Array[bool] = [false, false]
var finish_banner_timer: float = 0.0
var status_toast: String = ""
var toast_timer: float = 0.0

# Ghost recording & playback
var ghost_samples: Array = []
var best_ghost_samples: Array = []
var ghost_mesh: Node3D
var _ghost_accum: float = 0.0


func _ready() -> void:
	# The menu, controller mapper and updater must stay responsive during pause.
	process_mode = Node.PROCESS_MODE_ALWAYS
	if GamepadController.restart_for_controller_mapping():
		set_process(false)
		get_tree().quit()
		return

	# 1. Sky & Mediterranean Lighting
	sky = SkyAndLighting.new()
	sky.name = "SkyAndLighting"
	add_child(sky)

	# 2. Real-World Zan Tile Builder
	world = ZanWorldBuilder.new()
	world.name = "ZanWorld"
	add_child(world)
	if not world.load_and_build("res://data/tiles/zan_0_0"):
		push_error("ZanWorld failed to load!")
		return

	# 3. Shared test chassis
	vehicle = RallyVehicle.new()
	vehicle.tire_wear_enabled = load_tire_wear()
	vehicle.process_mode = Node.PROCESS_MODE_PAUSABLE
	vehicle.name = "LancerEvo"
	vehicle.spec = CarSpec.create_for_index(active_car_index)
	add_child(vehicle)
	sky.set_headlight_callback(vehicle.set_headlights_strength)

	# 3b. Native PS3 (DualShock 3) & Gamepad Controller
	gamepad = GamepadController.new()
	gamepad.name = "GamepadController"
	add_child(gamepad)
	vehicle.gamepad = gamepad
	gamepad.controller_status_changed.connect(func(connected: bool, dev_name: String, _profile_name: String):
		if connected:
			var disp: String = dev_name if dev_name != "" else "PS3 Pad"
			_show_toast("Controller connected • %s" % disp)
			_maybe_auto_calibrate.call_deferred()
		else:
			_show_toast("Controller Disconnected — Keyboard Active")
	)

	# 3c. Built-in 1-Click Cloud Updater (checks GitHub version.json automatically)
	updater = CloudUpdater.new()
	updater.name = "CloudUpdater"
	add_child(updater)
	updater.toast_requested.connect(_show_toast)

	# 4. Multi-mode Camera
	cam = RallyCamera.new()
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	cam.name = "RallyCamera"
	cam.target = vehicle
	cam.current = true
	add_child(cam)

	# 5. Procedural 4G63T Audio
	audio_sys = RallyAudio.new()
	audio_sys.process_mode = Node.PROCESS_MODE_PAUSABLE
	audio_sys.name = "RallyAudio"
	audio_sys.vehicle = vehicle
	audio_sys.camera = cam
	add_child(audio_sys)

	# 6. Co-Driver Pacenotes
	pacenotes = PacenoteSystem.new()
	pacenotes.name = "PacenoteSystem"
	pacenotes.load_notes(world.ss1_pacenotes)
	add_child(pacenotes)

	# 7. Subtle Translucent Ghost Car Marker
	_build_ghost_marker()
	_load_best_data()

	# 8. HUD & Start/Pause Menu
	hud = HUDController.new()
	hud.name = "HUD"
	add_child(hud)
	hud.bind(self, vehicle, world, pacenotes)

	menu = MenuOverlay.new()
	menu.name = "MenuOverlay"
	add_child(menu)
	menu.bind(self)

	_apply_quality()
	start_rally_stage(false)
	_maybe_auto_calibrate.call_deferred()


func _maybe_auto_calibrate() -> void:
	if benchmark or _auto_calibration_shown or not gamepad.is_connected_pad() or gamepad.has_custom_map or gamepad.is_known_device():
		return
	_auto_calibration_shown = true
	if not menu.is_open():
		menu.toggle_pause()
	if not menu.is_calibrating():
		menu.start_calibration_wizard()


func _build_ghost_marker() -> void:
	ghost_mesh = Node3D.new()
	# The replay samples are already interpolated from the render clock.
	ghost_mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	ghost_mesh.name = "BestGhost"
	ghost_mesh.visible = false
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.78, 1.15, 4.15)
	mi.mesh = bm
	mi.position.y = 0.72
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.25, 0.85, 1.0, 0.28)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = gm
	ghost_mesh.add_child(mi)
	add_child(ghost_mesh)


func select_car(index: int) -> void:
	if index == active_car_index:
		return
	vehicle.set_car(CarSpec.create_for_index(index))
	active_car_index = index
	_load_best_data()


func _car_label() -> String:
	return vehicle.spec.short_name + " " + vehicle.spec.drivetrain


func start_rally_stage(with_countdown: bool = true) -> void:
	_leave_airfield()
	ghost_mesh.visible = false
	mode = Mode.RALLY
	world.set_rally_props_visible(true)
	var pose := world.get_ss1_start_pose()
	vehicle.reset_to_pose(pose["pos"], pose["yaw"])
	cam.snap_to_target()
	pacenotes.reset()

	stage_time = 0.0
	stage_finished = false
	current_dist_m = 0.0
	sector_times = [0.0, 0.0]
	sector_done = [false, false]
	finish_banner_timer = 0.0
	ghost_samples.clear()
	_ghost_accum = 0.0

	if with_countdown:
		countdown_timer = 3.0
		stage_running = false
		vehicle.frozen_for_countdown = true
		_show_toast("SS1 — Zane Village Sprint (2.16 km) • " + _car_label())
	else:
		countdown_timer = 0.0
		stage_running = true
		vehicle.frozen_for_countdown = false


func start_free_roam(car_index: int = active_car_index) -> void:
	_leave_airfield()
	if car_index != active_car_index or mode == Mode.AIRFIELD:
		select_car(car_index)
		var pose := world.get_ss1_start_pose()
		vehicle.reset_to_pose(pose["pos"], pose["yaw"])
		cam.snap_to_target()
	mode = Mode.FREE_ROAM
	world.set_rally_props_visible(false)
	ghost_mesh.visible = false
	vehicle.frozen_for_countdown = false
	stage_running = false
	stage_finished = false
	countdown_timer = 0.0
	_show_toast("Free Roam (M to switch) • " + _car_label())


func start_airfield(car_index: int = active_car_index, bumps: bool = false, test: DrivingTrial.Kind = DrivingTrial.Kind.NONE) -> void:
	select_car(car_index)
	if not airfield:
		airfield = TestAirfield.new()
		add_child(airfield)
		circuit_line = RacingLine.new()
		airfield.add_child(circuit_line)
		circuit_line.setup(airfield.route)
	airfield.set_trial(test)
	bump_test = bumps and not airfield.trial
	vehicle.air_c = AIR[climate]
	vehicle.road_c = ROAD[climate]
	world.visible = false
	airfield.visible = true
	mode = Mode.AIRFIELD
	stage_running = false
	stage_finished = false
	ghost_mesh.visible = false
	countdown_timer = 0.0
	finish_banner_timer = 0.0
	vehicle.frozen_for_countdown = false
	_reset_test()
	cam.snap_to_target()
	if airfield.trial:
		_show_toast("Try 60 km/h   •   Weave past seven cones" if test == DrivingTrial.Kind.SLALOM else "Try 60 km/h   •   Center  →  Left  →  Center")
	else:
		_show_toast("Bump test   •   Compare passes at 30 and 60 km/h" if bumps else "Straight for a lap   •   First left for the skid pad")


func _reset_test() -> void:
	braking_m = 0.0
	_last_speed = 0.0
	_brake_active = false
	airfield.reset_run(vehicle)
	if bump_test:
		var pose := airfield.bump_spawn()
		vehicle.reset_to_pose(pose.origin, pose.basis.get_euler().y)
	_update_line()


func _leave_airfield() -> void:
	bump_test = false
	vehicle.air_c = AIR[0]
	vehicle.road_c = ROAD[0]
	if airfield:
		airfield.set_trial(DrivingTrial.Kind.NONE)
		airfield.visible = false
	world.visible = true


func _physics_process(delta: float) -> void:
	if stage_line == null and world and vehicle:
		# The baked asphalt sits above the surveyed centerline. Sample actual
		# collision height once after the physics space becomes available.
		var points: Array[Vector3] = []
		var space := get_world_3d().direct_space_state
		for p in world.ss1_points:
			var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p - Vector3.UP, 1, [vehicle.get_rid()])
			var hit := space.intersect_ray(ray)
			points.append(hit.get("position", p + Vector3.UP * 0.2))
		stage_line = RacingLine.new()
		world.add_child(stage_line)
		stage_line.setup_stage(points)
	if benchmark:
		benchmark.drive(vehicle)
		return
	if mode == Mode.AIRFIELD and not get_tree().paused:
		var p := vehicle.position - TestAirfield.ORIGIN
		if absf(p.x) > 330.0 or absf(p.z) > 420.0 or p.y < -4.0:
			reset_car_to_road()
		else:
			airfield.tick(vehicle, delta)
			_measure_braking(p)


func _measure_braking(pos: Vector3) -> void:
	var ground_pos := Vector2(pos.x, pos.z)
	var speed := vehicle.linear_velocity.length() * 3.6
	var distance := ground_pos.distance_to(_last_ground_pos)
	if _last_speed >= 100 and speed < 100 and vehicle.brake_in > 0.1 and vehicle.forward_speed > 0:
		braking_m = distance * (100 - speed) / (_last_speed - speed)
		_brake_active = true
	elif _brake_active:
		braking_m += distance
		if speed < 0.2:
			_brake_active = false
		elif vehicle.brake_in < 0.05 or vehicle.throttle_in > 0.1:
			braking_m = 0.0
			_brake_active = false
	_last_speed = speed
	_last_ground_pos = ground_pos


func _update_line() -> void:
	if stage_line:
		stage_line.visible = line_enabled and mode == Mode.RALLY and not stage_finished
	if circuit_line:
		circuit_line.visible = line_enabled and mode == Mode.AIRFIELD and not airfield.trial and not bump_test and not airfield.on_bumps(vehicle.position)
	var guide := circuit_line if mode == Mode.AIRFIELD else stage_line
	if not guide or not guide.visible:
		return
	var grip := 1.0
	for tire in vehicle.tires:
		grip = minf(grip, tire.grip_scale())
	guide.guide(guide.to_local(vehicle.global_position), -vehicle.basis.z, vehicle.speed_mps, grip * vehicle.spec.mu_tarmac)


func toggle_mode() -> void:
	if mode == Mode.RALLY:
		start_free_roam()
	else:
		start_rally_stage(true)


func cycle_time_of_day() -> String:
	var n := sky.cycle_preset()
	_show_toast("Time of Day: " + n)
	return n


func _apply_quality() -> void:
	get_viewport().msaa_3d = MSAA[quality_level]
	sky.apply_quality(quality_level)
	world.apply_quality(quality_level)


func cycle_quality() -> String:
	quality_level = (quality_level + 1) % QUALITY_NAMES.size()
	_apply_quality()
	var label: String = QUALITY_NAMES[quality_level]
	_show_toast("Graphics Quality: " + label)
	return label


func reset_car_to_road() -> void:
	if mode == Mode.AIRFIELD:
		_reset_test()
		cam.snap_to_target()
		_show_toast("Back at the bump test" if bump_test else "Back on the launch grid")
		return
	var nearest := world.get_nearest_ss1_pose(vehicle.global_position)
	vehicle.reset_to_pose(nearest["pos"], nearest["yaw"])
	cam.snap_to_target()
	_show_toast("Reset to Road")


func cycle_controller_layout() -> String:
	var n := gamepad.cycle_layout()
	_show_toast("Controller Layout: " + n)
	return n


func load_tire_wear() -> bool:
	var prefs := ConfigFile.new()
	if prefs.load(tire_wear_path) != OK:
		return true
	var enabled: Variant = prefs.get_value("tires", "wear", true)
	return enabled if enabled is bool else true


func toggle_tire_wear() -> void:
	vehicle.tire_wear_enabled = not vehicle.tire_wear_enabled
	var prefs := ConfigFile.new()
	prefs.set_value("tires", "wear", vehicle.tire_wear_enabled)
	if prefs.save(tire_wear_path) != OK:
		_show_toast("Tire wear changed for this session only")


func toggle_vibration() -> bool:
	var on := gamepad.toggle_vibration()
	_show_toast("Controller Vibration: " + ("ON" if on else "OFF"))
	return on


func cycle_vibration_level() -> String:
	var label := gamepad.cycle_vibration_level()
	_show_toast("Controller Vibration: " + label)
	return label


func cycle_audio_volume() -> String:
	var label := audio_sys.cycle_volume_level()
	_show_toast("Audio Volume: " + label)
	return label


func _show_toast(msg: String) -> void:
	status_toast = msg
	toast_timer = 2.8


func start_benchmark() -> void:
	if benchmark or not menu.is_open() or menu.is_calibrating():
		return
	menu.toggle_pause()
	benchmark = DriveBenchmark.new()
	benchmark.begin(self)


func _process(delta: float) -> void:
	if toast_timer > 0.0:
		toast_timer -= delta
	if finish_banner_timer > 0.0:
		finish_banner_timer -= delta

	var menu_open: bool = (menu != null and menu.is_open())
	var wiz_open: bool = (menu != null and menu.is_calibrating())
	if gamepad:
		gamepad.poll_frame(delta, menu_open, wiz_open)

	# Let the PS3 button calibration wizard capture inputs exclusively
	if wiz_open:
		if cam:
			cam.look_back = false
			cam.orbit_input = Vector2.ZERO
		if gamepad:
			gamepad.stop_vibration()
		return

	var pad_pause: bool = (gamepad != null and gamepad.just_pause)
	if benchmark:
		if pad_pause or Input.is_action_just_pressed("pause"):
			benchmark.failure = "Cancelled"
		_update_line()
		if benchmark.frame(self):
			menu.benchmark_result.text = benchmark.finish(self)
			menu.benchmark_result.show()
			benchmark = null
			menu.toggle_pause()
		return
	var pad_back_close: bool = (menu_open and gamepad != null and gamepad.menu_back)
	if Input.is_action_just_pressed("pause") or pad_pause or pad_back_close:
		menu.toggle_pause()
		menu_open = menu.is_open()

	if menu_open:
		if cam:
			cam.look_back = false
			cam.orbit_input = Vector2.ZERO
		if gamepad:
			menu.handle_pad_nav(gamepad.menu_up, gamepad.menu_down, gamepad.menu_accept)
			gamepad.stop_vibration()
		return

	# Active driving hotkeys (keyboard + PS3 controls)
	if cam:
		cam.look_back = Input.is_action_pressed("look_back") or (gamepad != null and gamepad.look_back_held)
		cam.orbit_input = gamepad.camera_orbit if gamepad != null else Vector2.ZERO
	if Input.is_action_just_pressed("camera_next") or (gamepad != null and gamepad.just_camera_next):
		_show_toast("Camera: " + cam.cycle_mode())
	if Input.is_action_just_pressed("reset_car") or (gamepad != null and gamepad.just_reset_car):
		reset_car_to_road()
	if Input.is_action_just_pressed("toggle_headlights") or (gamepad != null and gamepad.just_toggle_headlights):
		_show_toast("Headlights: " + ("HIGH BEAM" if vehicle.toggle_high_beams() else "LOW BEAM"))
	if Input.is_action_just_pressed("toggle_mode"):
		toggle_mode()
	if Input.is_action_just_pressed("cycle_time") or (gamepad != null and gamepad.just_cycle_time):
		cycle_time_of_day()
	if Input.is_action_just_pressed("cycle_quality"):
		cycle_quality()
	if Input.is_action_just_pressed("toggle_telemetry"):
		hud.toggle_telemetry()
	if Input.is_action_just_pressed("toggle_mute") or (gamepad != null and gamepad.just_toggle_mute):
		_show_toast("Audio: " + ("MUTED" if audio_sys.toggle_mute() else audio_sys.get_volume_label()))

	if gamepad:
		gamepad.update_vibration(vehicle, false)

	if mode == Mode.RALLY:
		_update_rally_stage(delta)
	_update_line()


func _update_rally_stage(delta: float) -> void:
	if countdown_timer > 0.0:
		countdown_timer -= delta
		if countdown_timer <= 0.0:
			countdown_timer = 0.0
			stage_running = true
			vehicle.frozen_for_countdown = false
			_show_toast("GO! Flat Out Through Zane!")
		return

	if not stage_running or stage_finished:
		return

	stage_time += delta
	var nearest := world.get_nearest_ss1_pose(vehicle.global_position)
	current_dist_m = maxf(current_dist_m, float(nearest["dist_m"]))
	pacenotes.update_distance(current_dist_m, delta)

	# Sector splits at 33% and 66%
	var s1_d := world.ss1_length_m * 0.33
	var s2_d := world.ss1_length_m * 0.66
	if not sector_done[0] and current_dist_m >= s1_d:
		sector_done[0] = true
		sector_times[0] = stage_time
		_show_toast("Sector 1: %s" % format_time(stage_time))
	if not sector_done[1] and current_dist_m >= s2_d:
		sector_done[1] = true
		sector_times[1] = stage_time
		_show_toast("Sector 2: %s" % format_time(stage_time))

	# Record ghost sample every 0.1s
	_ghost_accum += delta
	if _ghost_accum >= 0.1:
		_ghost_accum -= 0.1
		var p := vehicle.global_position
		ghost_samples.append([p.x, p.y, p.z, vehicle.global_rotation.y])

	# Playback best ghost
	if best_ghost_samples.size() >= 2:
		var idx := int(floor(stage_time / 0.1))
		if idx >= 0 and idx < best_ghost_samples.size() - 1:
			var frac := (stage_time - idx * 0.1) / 0.1
			var a: Array = best_ghost_samples[idx]
			var b: Array = best_ghost_samples[idx + 1]
			ghost_mesh.visible = true
			ghost_mesh.global_position = Vector3(
				lerpf(float(a[0]), float(b[0]), frac),
				lerpf(float(a[1]), float(b[1]), frac),
				lerpf(float(a[2]), float(b[2]), frac)
			)
			ghost_mesh.global_rotation = Vector3(0.0, lerp_angle(float(a[3]), float(b[3]), frac), 0.0)
		else:
			ghost_mesh.visible = false

	# Check Flying Finish
	if current_dist_m >= world.ss1_length_m - 22.0:
		stage_finished = true
		stage_running = false
		finish_banner_timer = 10.0
		var is_new_best := (best_time <= 0.0 or stage_time < best_time)
		if is_new_best:
			best_time = stage_time
			best_ghost_samples = ghost_samples.duplicate(true)
			_save_best_data()
			_show_toast("NEW RECORD! %s — Press R or Menu to retry" % format_time(stage_time))
		else:
			_show_toast("STAGE COMPLETE: %s (Best %s)" % [format_time(stage_time), format_time(best_time)])


func _save_best_data() -> void:
	var f := FileAccess.open(BEST_TIME_PATH % active_car_index, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"best_time": best_time, "ghost": best_ghost_samples}))
	f.close()


func _load_best_data() -> void:
	best_time = 0.0
	best_ghost_samples.clear()
	var path := BEST_TIME_PATH % active_car_index
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		best_time = float(parsed.get("best_time", 0.0))
		best_ghost_samples = parsed.get("ghost", [])


static func format_time(sec: float) -> String:
	var mins := int(sec) / 60
	var rem := fmod(sec, 60.0)
	return "%02d:%05.2f" % [mins, rem]
