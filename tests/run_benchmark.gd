extends SceneTree
## Use a real rendering window at normal speed for performance data.
## Headless --fixed-fps 120 exercises the route and cancellation only.
const Bench = preload("res://scripts/core/drive_benchmark.gd")


func _init() -> void:
	if DisplayServer.get_name() != "headless":
		root.unfocusable = true
	_run.call_deferred()


func _run() -> void:
	var samples := PackedFloat64Array()
	samples.resize(99)
	samples.fill(10)
	samples.append_array(PackedFloat64Array([60, 100]))
	var stats := Bench.stats(samples)
	if not is_equal_approx(stats.avg_fps, 101000.0/1150.0) or stats.low_fps != 12.5 or stats.hitches != 2 or Bench.stats([50]).hitches != 0 or not Bench.stats([]).is_empty() or not Bench.stats([0]).is_empty():
		push_error("Frame statistics failed")
		quit(1)
		return
	var gm: GameManager = load("res://scenes/main.tscn").instantiate()
	root.add_child(gm)
	gm._auto_calibration_shown = true
	for i in 12:
		await physics_frame
	gm.start_airfield(1, false, DrivingTrial.Kind.SLALOM)
	gm.vehicle.auto_transmission = false
	gm.vehicle.traction_control = false
	gm.vehicle.tire_wear_enabled = false
	gm.menu.toggle_pause()
	gm.menu.benchmark_button.pressed.emit()
	await process_frame
	if not gm.vehicle.tire_wear_enabled:
		push_error("Benchmark must run with standard tire wear")
		quit(1)
		return
	gm.benchmark.failure = "Cancelled"
	for i in 3:
		await process_frame
	if gm.benchmark or not gm.menu.is_open() or gm.active_car_index != 1 or not gm.airfield.trial or gm.vehicle.use_external_input or gm.vehicle.auto_transmission or gm.vehicle.traction_control or gm.vehicle.tire_wear_enabled:
		push_error("Failed to restore controller, setup or trial")
		quit(1)
		return
	gm.start_rally_stage(false)
	gm.menu.benchmark_button.pressed.emit()
	var run := gm.benchmark
	while gm.benchmark:
		await process_frame
	print(gm.menu.benchmark_result.text)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/benchmark_menu.png")
	for r: Dictionary in run.sections:
		var row := r.duplicate()
		row.erase("hitches_m_ms")
		print("[Benchmark] ", JSON.stringify(row))
	if run.sections.size() != 2 or not run.failure.is_empty() or not gm.menu.is_open() or gm.vehicle.use_external_input or gm.active_car_index != 1 or gm.vehicle.tire_wear_enabled or gm.menu._card.size.y > 720 or gm.menu._card.size.x > 1280:
		push_error("Incomplete benchmark or menu overflow")
		quit(1)
		return
	print("=== BENCHMARK CHECKS PASSED ===")
	quit(0)
