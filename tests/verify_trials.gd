extends SceneTree
## Geometry, timing and axle torque, --fixed-fps 120.
var failed := false


func _init() -> void:
	_test_contacts()
	_rules()
	_differentials()
	if not failed:
		print("=== TRIAL AND DIFFERENTIAL CHECKS PASSED ===")
	quit(1 if failed else 0)


func _check(ok: bool, reason: String) -> void:
	if not ok:
		push_error(reason)
		failed = true


func _rules() -> void:
	for side: int in [-1, 1]:
		var tr := DrivingTrial.new(DrivingTrial.Kind.SLALOM)
		for i in 385:
			var z := 212.0 - i
			var x := 1.8 * side * cos(PI * (DrivingTrial.START - z) / DrivingTrial.STEP)
			tr.sample(Vector2(x, z), 0, 0.04)
		_check(tr.complete and absf(tr.speed_kmh - 90.0) < 0.01, "timing, side or exit")
	var wrong := DrivingTrial.new(DrivingTrial.Kind.SLALOM)
	var outside := DrivingTrial.new(DrivingTrial.Kind.LANE_CHANGE)
	var tail := DrivingTrial.new(DrivingTrial.Kind.SLALOM)
	for i in 230:
		var z := 212.0 - i
		wrong.sample(Vector2(1.5, z), 0, 0.04)
		outside.sample(Vector2(minf(i, 3.0), z), 0, 0.04)
		tail.sample(Vector2(1.5 if z >= DrivingTrial.START else 0.8, z), 0, 0.04)
	_check(wrong.failure.begins_with("Wrong side") and not wrong.complete, "same side twice scored")
	_check(outside.failure.begins_with("Missed") and not outside.complete, "skipped gate scored")
	_check(tail.failure == "Cone contact" and tail.passed == 1, "rear contact after crossing")
	var skip := DrivingTrial.new(DrivingTrial.Kind.SLALOM)
	skip.sample(Vector2(2, -150), 0, 0.01)
	_check(skip.failure != "" and skip.speed_kmh == 0, "teleport scored")


func _differentials() -> void:
	for index in CarSpec.CAR_COUNT:
		var spec := CarSpec.create_for_index(index)
		for axle in 2:
			var drive := spec.axle_lock_nm(axle, 600, 20, false, 1.0/120)
			var coast := spec.axle_lock_nm(axle, -600, 20, false, 1.0/120)
			if spec.diff_drive[axle] == 0:
				_check(drive == 0 and coast == 0, "undriven axle transfer")
				continue
			_check(drive > coast and coast >= spec.diff_preload_nm[axle], "ramp direction")
			if spec.diff_coast[axle] == 0.0:
				_check(coast == spec.diff_preload_nm[axle], "one-way diff must retain preload only")
			else:
				var small_drive := spec.axle_lock_nm(axle, 600, 0.2, false, 1.0/120)
				var small_coast := spec.axle_lock_nm(axle, -600, 0.2, false, 1.0/120)
				_check(small_coast > 0.0 and small_coast < small_drive, "coast response below saturation")
			_check(drive == spec.axle_lock_nm(axle, -600, 20, true, 1.0/120), "reverse torque")
			_check(drive == -spec.axle_lock_nm(axle, 600, -20, false, 1.0/120), "asymmetry")
			for diff in [-12.0, -0.01, 0.0, 0.01, 12.0]:
				var lock := spec.axle_lock_nm(axle, 900, diff, false, 1.0/120)
				_check(lock * diff >= 0 and absf(lock) <= 60.0 * spec.wheel_inertia * absf(diff), "lock adds energy or reverses slip")


func _test_contacts() -> void:
	var t := Vector2(12.5, -7.25)
	var f := Vector2(-sin(PI * 0.25), -cos(PI * 0.25))
	var r := Vector2(-f.y, f.x)
	# Static yaw=0: half-width 0.90 + radius 0.15 = 1.05; half-length 2.13 + 0.15 = 2.28
	_check(DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(1.05, 0.0)), "right side touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(1.06, 0.0)), "right side near miss = false")
	_check(DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(-1.05, 0.0)), "left side symmetric touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(-1.06, 0.0)), "left side symmetric miss = false")
	_check(DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(0.0, -2.28)), "front touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(0.0, -2.29)), "front near miss = false")
	_check(DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(0.0, 2.28)), "rear touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(0.0, 2.29)), "rear near miss = false")
	# Exact corner clearance (0.09^2 + 0.12^2 = 0.15^2) vs rounded-corner miss inside AABB
	_check(DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(0.99, -2.25)), "front-right corner touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(0.99, -2.26)), "front-right corner near miss = false")
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(1.04, -2.27)), "outside rounded corner inside AABB = false")
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(-1.04, 2.27)), "rear-left corner symmetric miss = false")
	# Rotated 90 deg: forward is (-1, 0), so length is along X and width along Z
	_check(DrivingTrial.touches(Vector2.ZERO, PI * 0.5, Vector2(2.28, 0.0)), "yaw=90 rear X touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, PI * 0.5, Vector2(2.29, 0.0)), "yaw=90 rear X miss = false")
	_check(DrivingTrial.touches(Vector2.ZERO, PI * 0.5, Vector2(0.0, 1.05)), "yaw=90 side Z touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, PI * 0.5, Vector2(0.0, 1.06)), "yaw=90 side Z miss = false")
	# Rotated 45 deg: local-frame clearance (no projected-width AABB approximation)
	_check(DrivingTrial.touches(Vector2.ZERO, PI * 0.25, r * 1.05), "yaw=45 side touching = true")
	_check(not DrivingTrial.touches(Vector2.ZERO, PI * 0.25, r * 1.06), "yaw=45 side miss = false")
	_check(not DrivingTrial.touches(Vector2.ZERO, PI * 0.25, f * 2.27 + r * 1.04), "yaw=45 corner rounded miss = false")
	_check(DrivingTrial.touches(Vector2.ZERO, PI * 0.25, f * 2.25 + r * 0.99), "yaw=45 corner exact touch = true")
	# Translated invariance
	_check(DrivingTrial.touches(t, PI * 0.25, t + f * 2.25 + r * 0.99), "translated touch = true")
	_check(not DrivingTrial.touches(t, PI * 0.25, t + f * 2.27 + r * 1.04), "translated corner miss = false")
	# Swept translation: rapid pass, grazing touch, near miss
	_check(DrivingTrial.swept_hit(Vector2(0.0, 10.0), 0.0, Vector2(0.0, -10.0), 0.0, Vector2.ZERO), "rapid sweep hit = true")
	_check(DrivingTrial.swept_hit(Vector2(0.0, 10.0), 0.0, Vector2(0.0, -10.0), 0.0, Vector2(1.05, 0.0)), "rapid sweep graze = true")
	_check(not DrivingTrial.swept_hit(Vector2(0.0, 10.0), 0.0, Vector2(0.0, -10.0), 0.0, Vector2(1.06, 0.0)), "rapid sweep near miss = false")
	# Swept rotation: neither endpoint touches (1.5, 1.5), mid-turn rear centerline hits it
	_check(not DrivingTrial.touches(Vector2.ZERO, 0.0, Vector2(1.5, 1.5)), "sweep rot start miss = false")
	_check(not DrivingTrial.touches(Vector2.ZERO, PI * 0.5, Vector2(1.5, 1.5)), "sweep rot end miss = false")
	_check(DrivingTrial.swept_hit(Vector2.ZERO, 0.0, Vector2.ZERO, PI * 0.5, Vector2(1.5, 1.5)), "sweep rot mid hit = true")
	_check(DrivingTrial.touches(Vector2(1.212, 0), PI/6, Vector2.ZERO), "rotated contact")
	_check(not DrivingTrial.touches(Vector2(1.213, 0), PI/6, Vector2.ZERO), "rotated clearance")
	_check(not DrivingTrial.touches(Vector2(1.35, 0), PI/6, Vector2.ZERO), "projected width false positive")
