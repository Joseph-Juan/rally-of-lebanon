extends SceneTree

const Line := preload("res://scripts/world/racing_line.gd")
var failed := false


func _check(ok: bool, reason: String) -> void:
	if not ok:
		push_error(reason)
		failed = true


func _init() -> void:
	var line := Line.new()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/test_airfield.json"))
	var route := PackedVector2Array()
	for row in data.route:
		route.append(Vector2(row[0], row[1]))
	line.setup(route)
	var grid := Vector3(0, 0.3, 212)
	line.guide(grid, Vector3.FORWARD, 20, 1)
	_check(line.cue == "GO" and line._markers.visible_instance_count > 10, "Preview wraps across start")
	_check(line._path.size() == route.size() - 1, "Single start sample")
	line.guide(grid, Vector3.FORWARD, 65, 1)
	_check(line.cue == "BRAKE" and is_equal_approx(line.target_kmh, 220), "Straight speed cap")
	var approach := Vector3(0, 0.3, -195)
	line.guide(approach, Vector3.FORWARD, 18, 1)
	var dry := line.target_kmh
	_check(line.cue == "GO", "Moderate speed on approach")
	line.guide(approach, Vector3.FORWARD, 45, 1)
	_check(line.cue == "BRAKE" and line.target_kmh < dry, "Earlier brake warning at speed")
	line.guide(approach, Vector3.FORWARD, 18, 0.8)
	_check(line.target_kmh < dry * 0.91, "Reduced grip lowers safe speed")
	var apex := route.find(Vector2(194, -245))
	_check(line._path[apex].x < 193.0, "Inside clipping point")
	line.guide(Vector3(-160, 0, 0), Vector3.FORWARD, 20, 1)
	_check(line.cue.is_empty() and line.target_kmh == 0 and line._markers.visible_instance_count == 0, "Hide on pad")
	line.guide(grid, Vector3.BACK, 20, 1)
	_check(line.cue.is_empty(), "Hide when facing backwards")
	var stage: Array[Vector3] = []
	var roads: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tiles/zan_0_0/roads.json"))
	for row in roads.ss1.points:
		stage.append(Vector3(row[0], row[1], row[2]))
	line.setup_stage(stage)
	for i in stage.size():
		_check(line._path[i].distance_to(stage[i]) <= 0.65 and line._path[i].y == stage[i].y, "Stage corridor")
	line.guide(stage[-3], (stage[-1] - stage[-3]).normalized(), 24, 1)
	_check(line._markers.visible_instance_count <= 2 and line.cue != "", "Preview ends at finish")
	_check(line._markers.visible_instance_count > 0, "Final marker visible")
	var straight: Array[Vector3] = [Vector3.ZERO, Vector3.FORWARD * 5, Vector3.FORWARD * 10]
	line.setup_stage(straight)
	line.guide(Vector3.ZERO, Vector3.FORWARD, 36, 1)
	_check(line.cue == "BRAKE" and is_equal_approx(line.target_kmh, 110), "Stage speed cap")
	line.free()
	if not failed:
		print("=== RACING LINE CHECKS PASSED ===")
	quit(1 if failed else 0)
