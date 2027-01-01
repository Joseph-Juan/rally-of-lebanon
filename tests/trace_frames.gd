extends SceneTree
## Developer-only v0.13 benchmark trace. Append "-- cedar" to skip Zan.
## Measure wall intervals from one process_frame signal to the next.
## Draw includes driver waits. The physics block includes engine overhead.
## Viewport CPU/GPU monitors are asynchronous, not additive frame costs.
const OUTPUT := "res://.godot/frame_times.csv"
const PHASES := ["update", "draw", "gap", "physics"]
var gm: GameManager
var rows: Array = []
var prev := 0
var pre := 0
var post := 0
var first_tick := 0
var steps := 0
var previous_leg := -1
var previous_tick := 0
var options := OS.get_cmdline_user_args()


func _init() -> void:
	root.unfocusable = true
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless" or "--fixed-fps" in OS.get_cmdline_args():
		push_error("Frame tracing needs a rendered run at real speed")
		quit(1)
		return
	gm = load("res://scenes/main.tscn").instantiate()
	root.add_child(gm)
	gm._auto_calibration_shown = true
	for i in 12:
		await physics_frame
	gm.menu.toggle_pause()
	gm.start_benchmark()
	var run := gm.benchmark
	if not run:
		push_error("Could not start the driving benchmark")
		quit(1)
		return
	if "cedar" in options:
		gm.start_airfield(0)
		run.leg = 1
		run.path = [TestAirfield.ORIGIN + TestAirfield.GRID]
		for p in gm.airfield.route:
			run.path.append(TestAirfield.ORIGIN + Vector3(p.x, 0, p.y))
		run.last_pos = gm.vehicle.position
	print("Clock offset ", Time.get_unix_time_from_system() - Time.get_ticks_usec()/1000000.0)
	RenderingServer.frame_pre_draw.connect(_pre)
	RenderingServer.frame_post_draw.connect(_post)
	physics_frame.connect(_tick)
	while gm.benchmark:
		await process_frame
		var now := Time.get_ticks_usec()
		if previous_leg == run.leg and previous_tick >= run.WARM:
			var rid := root.get_viewport_rid()
			# With no physics tick the remaining delay belongs to the gap.
			var split := first_tick if steps else now
			if not (prev <= pre and pre <= post and post <= split and split <= now):
				push_error("Incomplete draw interval, check window visibility and render settings")
				quit(1)
				return
			rows.append([run.leg, run.tick, run.distance, now, now-prev, pre-prev,
				post-pre, split-post, now-split, steps,
				RenderingServer.viewport_get_measured_render_time_cpu(rid),
				RenderingServer.viewport_get_measured_render_time_gpu(rid),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		# Stop before the game would save a partial or experimental score.
		if run.leg == 1 and run.tick >= run.END:
			gm.set_process(false)
			break
		previous_leg = run.leg
		previous_tick = run.tick
		prev = now
		steps = 0
	if not run.failure.is_empty() or run.leg != 1 or run.tick < run.END or run.distance < 450:
		push_error("Incomplete trace: " + run.failure)
		quit(1)
		return
	for leg in range(1 if "cedar" in options else 0, 2):
		if not _summarize(leg):
			push_error("No measured frames for leg %d" % leg)
			quit(1)
			return
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if not file:
		push_error("Cannot open " + OUTPUT)
		quit(1)
		return
	file.store_line("leg,tick,m,elapsed_us,wall_us,update_us,draw_us,gap_us,physics_us,steps,cpu_ms,gpu_ms,calls")
	for row: Array in rows:
		file.store_csv_line(PackedStringArray(row))
	file.close()
	print("Probe ", options, " ", rows.size(), " samples in ", OUTPUT)
	quit(0)


func _summarize(leg: int) -> bool:
	var intervals := PackedFloat64Array()
	var counts := [0, 0, 0, 0]
	for row: Array in rows:
		if row[0] != leg:
			continue
		intervals.append(row[4] / 1000.0)
		if row[4] > 50000:
			var phases := row.slice(5, 9)
			counts[phases.find(phases.max())] += 1
	var result := GameManager.DriveBenchmark.stats(intervals)
	if result.is_empty():
		return false
	print("%s  %.1f FPS  %.1f low  %d hitches  longest phase %s = %s" % [
		GameManager.DriveBenchmark.NAMES[leg], result.avg_fps, result.low_fps,
		result.hitches, PHASES, counts])
	return true


func _tick() -> void:
	if steps == 0:
		first_tick = Time.get_ticks_usec()
	steps += 1


func _pre() -> void:
	pre = Time.get_ticks_usec()


func _post() -> void:
	post = Time.get_ticks_usec()
