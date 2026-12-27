extends SceneTree

## Automated OpenGL3 screenshot capture via Xvfb for visual QA:
##   01_ss1_start_evo8.png        — SS1 Start behind the Evo VIII with full HUD/minimap
##   02_zan_village_square.png    — Zane Village Square w/ Church of St. John, Ancient Oak & Evo VIII
##   03_batroun_sunset_overview.png — Golden Sunset wide shot of Batroun hills & winding road

var _gm: GameManager
var _step: int = 0
var _wait_frames: int = 0


func _init() -> void:
	print("=== Starting Visual Screenshot Capture ===")
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	var node := main_scene.instantiate()
	root.add_child(node)
	_gm = node as GameManager


func _process(_delta: float) -> bool:
	if _gm == null or _gm.vehicle == null or _gm.world == null:
		return false
	_wait_frames += 1

	if _step == 0:
		if _wait_frames == 5:
			# Ensure morning lighting & crisp SS1 start view
			_gm.sky.apply_preset(0)
			_gm.pacenotes.update_distance(190.0, 0.016)  # show an example pacenote banner
			_gm.cam.release_cinematic()
			_gm.cam.snap_to_target()
		if _wait_frames >= 22:
			_save_shot("screenshots/01_ss1_start_evo8.png")
			# Move Evo VIII to Zane Village Square for Shot 2
			var sq := _gm.world.get_village_square_pose()
			_gm.vehicle.reset_to_pose(sq["pos"], sq["yaw"])
			_gm.vehicle.frozen_for_countdown = true
			_gm.current_dist_m = 1020.0
			_gm.toast_timer = 0.0
			_gm.pacenotes.update_distance(990.0, 0.016)
			# Place cinematic camera showing Evo VIII + Church of St. John + Ancient Oak + Village Houses
			var car_p: Vector3 = sq["pos"]
			_gm.cam.set_cinematic_pose(
				car_p + Vector3(8.5, 4.4, 15.0),
				car_p + Vector3(-12.0, 4.2, -6.0),
				62.0
			)
			_step = 1
			_wait_frames = 0

	elif _step == 1:
		if _wait_frames >= 18:
			_save_shot("screenshots/02_zan_village_square.png")
			# Golden Sunset overview of Batroun hills + winding Zane road + Evo VIII headlights
			_gm.sky.apply_preset(1)
			_gm.toast_timer = 0.0
			var sq := _gm.world.get_village_square_pose()
			var car_p: Vector3 = sq["pos"]
			_gm.cam.set_cinematic_pose(
				car_p + Vector3(95.0, 62.0, 128.0),
				car_p + Vector3(-15.0, 1.0, -22.0),
				56.0
			)
			_step = 2
			_wait_frames = 0

	elif _step == 2:
		if _wait_frames >= 18:
			_save_shot("screenshots/03_batroun_sunset_overview.png")
			# Also take close-up front-3/4 shot of the Lancer Evo VIII to inspect car modeling!
			_gm.sky.apply_preset(0)
			var st := _gm.world.get_ss1_start_pose()
			_gm.vehicle.reset_to_pose(st["pos"], st["yaw"])
			_gm.vehicle.frozen_for_countdown = true
			var fwd := -_gm.vehicle.global_transform.basis.z
			var right := _gm.vehicle.global_transform.basis.x
			var cp: Vector3 = st["pos"]
			_gm.cam.set_cinematic_pose(
				cp + fwd * 4.4 + right * 2.9 + Vector3(0.0, 1.45, 0.0),
				cp + Vector3(0.0, 0.72, 0.0),
				46.0
			)
			_step = 3
			_wait_frames = 0

	elif _step == 3:
		if _wait_frames >= 16:
			_save_shot("screenshots/04_evo8_closeup.png")
			print("=== All 4 Screenshots Captured ===")
			quit(0)
			return true
	return false


func _save_shot(path: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	if err == OK:
		print("Saved screenshot: %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	else:
		push_error("Failed to save screenshot %s err=%d" % [path, err])
