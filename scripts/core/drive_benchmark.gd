extends RefCounted

## One fixed Evo drive per scene. Simulated time controls the route, wall
## time measures presentation intervals. No record, ghost or lap updates.
const HZ := 120
const WARM := 4 * HZ
const END := 30 * HZ
const NAMES := ["Zan SS1", "Cedar Field"]
const HISTORY := "user://drive_benchmarks.jsonl"

var saved: Dictionary
var sections := []
var leg := 0
var tick := 0
var index := 1
var path: Array[Vector3] = []
var frames := PackedFloat64Array()
var previous := 0
var worst := 0.0
var worst_at := 0.0
var hitches := []
var distance := 0.0
var last_pos: Vector3
var cpu := 0.0
var gpu := 0.0
var gpu_count := 0
var focused_frames := 0
var physics := 0.0
var memory := 0.0
var failure := ""
var size: Vector2i


static func stats(samples: PackedFloat64Array) -> Dictionary:
	if samples.is_empty():
		return {}
	var sorted := samples.duplicate()
	sorted.sort()
	var n := sorted.size()
	var slow := ceili(n * 0.01)
	var total := 0.0
	var tail := 0.0
	var count := 0
	for i in n:
		var ms := sorted[i]
		if ms <= 0 or not is_finite(ms):
			return {}
		total += ms
		if i >= n - slow:
			tail += ms
		if ms > 50.0:
			count += 1
	return {"frames": n, "avg_fps": 1000.0*n/total, "low_fps": 1000.0*slow/tail,
		"hitches": count, "elapsed_ms": total}


func begin(gm: GameManager) -> void:
	var v := gm.vehicle
	saved = {"car": gm.active_car_index, "auto": v.auto_transmission, "tc": v.traction_control,
		"wear": v.tire_wear_enabled,
		"mode": gm.mode, "camera": gm.cam.mode, "climate": gm.climate, "line": gm.line_enabled,
		"sky": gm.sky.preset_index, "bumps": gm.bump_test,
		"trial": gm.airfield.trial.kind if gm.airfield and gm.airfield.trial else DrivingTrial.Kind.NONE}
	size = gm.get_window().size
	gm.select_car(0)
	gm.climate = 0
	gm.line_enabled = true
	gm.cam.mode = 0
	gm.cam.orbit_input = Vector2.ZERO
	gm.cam.look_back = false
	gm.sky.apply_preset(0)
	v.auto_transmission = true
	v.traction_control = true
	v.tire_wear_enabled = true
	v.use_external_input = true
	gm.start_rally_stage(false)
	gm.stage_running = false
	path = gm.world.ss1_points
	last_pos = v.position
	RenderingServer.viewport_set_measure_render_time(gm.get_viewport().get_viewport_rid(), true)


func drive(v: RallyVehicle) -> void:
	tick += 1
	var p := v.position
	distance += p.distance_to(last_pos)
	last_pos = p
	if tick < HZ:
		v.ext_steer = 0
		v.ext_throttle = 0
		v.ext_brake = 1
		return
	if tick % 4 != 0:
		return
	while index < path.size()-2 and p.distance_squared_to(path[index+1]) < p.distance_squared_to(path[index]):
		index += 1
	var near := Geometry3D.get_closest_point_to_segment(p, path[index-1], path[index+1])
	if not p.is_finite() or v.basis.y.y < 0.75 or p.distance_to(near) > (9.0 if leg else 3.5):
		failure = "Off course at %.0f m" % distance
		return
	var aim := index+1
	while aim < path.size()-1 and p.distance_to(path[aim]) < 4.0 + v.speed_mps * 0.45:
		aim += 1
	var local := v.to_local(path[aim])
	var bend := (path[aim]-p).angle_to(path[mini(aim+4, path.size()-1)]-path[aim])
	var speed := 21.0 if leg else clampf(15.0 - 17.0*bend, 6.0, 15.0)
	v.ext_steer = clampf(atan2(-5.0*local.x, local.length_squared()) / v.steering_limit(v.speed_mps), -1, 1)
	v.ext_throttle = clampf((speed-v.speed_mps)*0.42, 0, 0.85)
	v.ext_brake = clampf((v.speed_mps-speed)*0.30, 0, 0.7)


func frame(gm: GameManager) -> bool:
	if size != gm.get_window().size:
		failure = "Window resized"
	if not failure.is_empty():
		return true
	gm.status_toast = "AUTO   %d/2    %s    •    %d s    •    Start / Esc to cancel" % [
		leg+1, NAMES[leg], ceili((END-tick)/float(HZ))]
	gm.toast_timer = 1.0
	if tick < WARM:
		return false
	var now := Time.get_ticks_usec()
	if previous > 0 and now > previous:
		var ms := (now-previous)/1000.0
		frames.append(ms)
		if gm.get_window().has_focus():
			focused_frames += 1
		if ms > worst:
			worst = ms
			worst_at = distance
		if ms > 50.0:
			hitches.append([snappedf(distance, 0.1), snappedf(ms, 0.01)])
		var rid := gm.get_viewport().get_viewport_rid()
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(rid)
		if gpu_ms > 0:
			gpu += gpu_ms
			gpu_count += 1
		physics += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		memory = maxf(memory, Performance.get_monitor(Performance.MEMORY_STATIC))
	previous = now
	if tick < END:
		return false
	var result := stats(frames)
	if result.is_empty() or distance < (450.0 if leg else 180.0):
		failure = "Incomplete drive"
		return true
	result.merge({"route": NAMES[leg], "distance_m": distance, "worst_ms": worst,
		"focused_fraction": float(focused_frames) / frames.size(),
		"worst_at_m": worst_at, "hitches_m_ms": hitches, "render_cpu_ms": cpu/frames.size() if cpu > 0 else null,
		"render_gpu_ms": gpu/gpu_count if gpu_count else null, "physics_ms": physics/frames.size(),
		"static_mib": memory/1048576.0 if memory > 0 else null})
	sections.append(result)
	if leg == 1:
		return true
	leg = 1
	gm.start_airfield(0)
	path = [TestAirfield.ORIGIN + TestAirfield.GRID]
	for point in gm.airfield.route:
		path.append(TestAirfield.ORIGIN + Vector3(point.x, 0, point.y))
	index = 1
	last_pos = gm.vehicle.position
	tick = 0
	previous = 0
	frames.clear()
	hitches = []
	distance = 0
	cpu = 0
	gpu = 0
	gpu_count = 0
	focused_frames = 0
	physics = 0
	memory = 0
	worst = 0
	return false


func finish(gm: GameManager) -> String:
	RenderingServer.viewport_set_measure_render_time(gm.get_viewport().get_viewport_rid(), false)
	var v := gm.vehicle
	v.use_external_input = false
	v.ext_steer = 0
	v.ext_throttle = 0
	v.ext_brake = 0
	v.auto_transmission = saved.auto
	v.traction_control = saved.tc
	v.tire_wear_enabled = saved.wear
	gm.select_car(saved.car)
	gm.climate = saved.climate
	gm.cam.mode = saved.camera
	gm.line_enabled = saved.line
	gm.sky.apply_preset(saved.sky)
	if saved.mode == GameManager.Mode.AIRFIELD:
		gm.start_airfield(saved.car, saved.bumps, saved.trial)
	else:
		gm.start_rally_stage(true)
		if saved.mode == GameManager.Mode.FREE_ROAM:
			gm.start_free_roam()
	gm.toast_timer = 0
	if not failure.is_empty():
		return "Benchmark stopped    •    " + failure
	if DisplayServer.get_name() == "headless" or "--fixed-fps" in OS.get_cmdline_args():
		return "Simulation check only    •    No score saved"
	var quality: String = GameManager.QUALITY_NAMES[gm.quality_level]
	var record := {"date": Time.get_datetime_string_from_system(true), "revision": 2,
		"release": JSON.parse_string(FileAccess.get_file_as_string("res://version.json")),
		"quality": quality, "width": size.x, "height": size.y,
		"adapter": RenderingServer.get_video_adapter_name(), "vsync": DisplayServer.window_get_vsync_mode(),
		"physics_hz": Engine.physics_ticks_per_second, "fps_cap": Engine.max_fps, "routes": sections}
	var file := FileAccess.open(HISTORY, FileAccess.READ_WRITE if FileAccess.file_exists(HISTORY) else FileAccess.WRITE)
	if file:
		file.seek_end()
		file.store_line(JSON.stringify(record))
		file.close()
	var lines := PackedStringArray()
	for r: Dictionary in sections:
		lines.append("%s   %.1f FPS   /   %.1f 1%% low   /   %d hitches" % [r.route, r.avg_fps, r.low_fps, r.hitches])
	return "%s   •   %s    |    %s" % [quality if file else "Unsaved", lines[0], lines[1]]
