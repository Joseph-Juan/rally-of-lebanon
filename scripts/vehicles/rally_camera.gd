class_name RallyCamera
extends Camera3D

## Smooth multi-mode rally camera:
##   0: Chase (balanced rally view)
##   1: Close Chase (aggressive speed feel)
##   2: Hood (onboard WRC/Rally of Lebanon view!)
##   3: Bumper (low road surface speed view)

const MODE_NAMES := ["Chase", "Close Chase", "Hood", "Bumper"]

var target: RallyVehicle
var mode: int = 0
var _smooth_pos: Vector3 = Vector3.ZERO
var _smooth_look: Vector3 = Vector3.ZERO
var _initialized: bool = false
var _manual_override: bool = false
var _shake: float = 0.0


func _ready() -> void:
	fov = 66.0
	near = 0.2
	far = 3600.0


func cycle_mode() -> String:
	_manual_override = false
	mode = (mode + 1) % MODE_NAMES.size()
	_initialized = false
	return MODE_NAMES[mode]


func set_cinematic_pose(pos: Vector3, look_at_pos: Vector3, cam_fov: float = 55.0) -> void:
	_manual_override = true
	global_position = pos
	look_at(look_at_pos, Vector3.UP)
	fov = cam_fov


func release_cinematic() -> void:
	_manual_override = false
	_initialized = false


func snap_to_target() -> void:
	_manual_override = false
	_initialized = false
	_update_follow(1.0)


func _process(delta: float) -> void:
	if _manual_override or target == null:
		return
	_update_follow(delta)


func _update_follow(delta: float) -> void:
	var car_pos := target.global_position
	var fwd := -target.global_transform.basis.z
	var flat_fwd := Vector3(fwd.x, 0.0, fwd.z)
	if flat_fwd.length_squared() < 0.001:
		flat_fwd = Vector3(0, 0, -1)
	else:
		flat_fwd = flat_fwd.normalized()

	var spd_t := clampf(target.speed_kmh / 180.0, 0.0, 1.0)
	# Subtle gravel/shoulder rumble shake
	var shake_target := 0.0
	if target.primary_surface != "tarmac" and target.speed_kmh > 25.0:
		shake_target = 0.045 * spd_t
	_shake = lerpf(_shake, shake_target, clampf(delta * 8.0, 0.0, 1.0))
	var jitter := Vector3(
		sin(Time.get_ticks_msec() * 0.061) * _shake,
		cos(Time.get_ticks_msec() * 0.073) * _shake,
		0.0
	)

	if mode == 2:
		# Hood / Onboard view
		global_position = target.global_transform * Vector3(0.0, 1.24, -0.58) + jitter * 0.35
		var look_pt := target.global_transform * Vector3(0.0, 1.05, -18.0)
		look_at(look_pt, Vector3.UP)
		fov = lerpf(fov, 72.0 + spd_t * 10.0, clampf(delta * 5.0, 0.0, 1.0))
		return
	elif mode == 3:
		# Bumper view
		global_position = target.global_transform * Vector3(0.0, 0.56, -2.18) + jitter * 0.45
		var look_pt := target.global_transform * Vector3(0.0, 0.52, -20.0)
		look_at(look_pt, Vector3.UP)
		fov = lerpf(fov, 78.0 + spd_t * 12.0, clampf(delta * 5.0, 0.0, 1.0))
		return

	var dist := 6.6 if mode == 0 else 4.9
	var height := 2.55 if mode == 0 else 1.88
	var desired_pos := car_pos - flat_fwd * dist + Vector3(0.0, height, 0.0)
	var desired_look := car_pos + flat_fwd * 4.2 + Vector3(0.0, 1.05, 0.0)

	if not _initialized:
		_smooth_pos = desired_pos
		_smooth_look = desired_look
		_initialized = true
	else:
		var pos_alpha := clampf(delta * 9.5, 0.0, 1.0)
		var look_alpha := clampf(delta * 13.0, 0.0, 1.0)
		_smooth_pos = _smooth_pos.lerp(desired_pos, pos_alpha)
		_smooth_look = _smooth_look.lerp(desired_look, look_alpha)

	global_position = _smooth_pos + jitter
	look_at(_smooth_look, Vector3.UP)
	var target_fov := (64.0 if mode == 0 else 68.0) + spd_t * 11.0
	fov = lerpf(fov, target_fov, clampf(delta * 4.5, 0.0, 1.0))
