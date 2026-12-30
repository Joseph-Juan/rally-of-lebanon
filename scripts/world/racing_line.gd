class_name RacingLine
extends Node3D

## Local-space advisory only. All cached speeds are squared m/s at unit grip.
const GO := Color("34f6b3")
const LIFT := Color("ffce42")
const BRAKE := Color("ff3947")
const MAX_MARKERS := 96
const DECEL := 6.0
var target_kmh := 0.0
var cue := ""
var _loop := false
var _center: Array[Vector3] = []
var _path: Array[Vector3] = []
var _limits := PackedFloat32Array()
var _markers := MultiMesh.new()


func setup(route: PackedVector2Array) -> void:
	var points: Array[Vector3] = []
	for p in route:
		points.append(Vector3(p.x, 0, p.y))
	if points.size() > 1 and points[0].is_equal_approx(points[-1]):
		points.pop_back()
	_build(points, true)


func setup_stage(points: Array[Vector3]) -> void:
	_build(points, false)


func _at(i: int) -> int:
	return posmod(i, _path.size()) if _loop else clampi(i, 0, _path.size() - 1)


func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _build(points: Array[Vector3], loop: bool) -> void:
	_loop = loop
	_center = points.duplicate()
	_path = points.duplicate()
	_limits.clear()
	if get_child_count() == 0:
		_create_markers()
	_hide_line()
	var count := points.size()
	if count < 3:
		return

	# Pull the path toward chords across each apex, then soften the entry
	# and exit at progressively shorter scales. Preserve each cross-section.
	var margin := 5.0 if loop else 0.6
	var normals: Array[Vector3] = []
	for i in count:
		normals.append((points[_at(i+1)] - points[_at(i-1)]).cross(Vector3.UP).normalized())
	for span: int in [8, 4, 2, 1]:
		for iteration in 8:
			var previous: Array[Vector3] = _path.duplicate()
			for i in count:
				if not loop and (i < span or i + span >= count):
					continue
				var middle := (previous[_at(i-span)] + previous[_at(i+span)]) * 0.5
				var offset := clampf((middle - points[i]).dot(normals[i]), -margin, margin)
				_path[i] = previous[i].lerp(points[i] + normals[i] * offset, 0.5)

	# Circumcircle curvature gives the lateral speed limit v² = a * radius.
	var sample := 4 if loop else 2
	for i in count:
		var incoming := _flat(_path[i] - _path[_at(i-sample)])
		var outgoing := _flat(_path[_at(i+sample)] - _path[i])
		var chord := (incoming + outgoing).length()
		var curvature := 2.0 * absf(incoming.normalized().cross(outgoing.normalized())) / maxf(chord, 0.01)
		_limits.append((8.2 if loop else 5.5) / maxf(curvature, 0.001))
	# Propagate braking distances backwards, including across the start line.
	for lap in (2 if loop else 1):
		for i in range(count - 1, -1, -1):
			var next := _at(i + 1)
			var distance := _path[i].distance_to(_path[next])
			_limits[i] = minf(_limits[i], _limits[next] + 2.0 * DECEL * distance)


func _create_markers() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Forward chevron, with a dark lip to keep it legible over white paint.
	for outline in [true, false]:
		var width := 0.96 if outline else 0.88
		var y := 0.0 if outline else 0.008
		var depth := 0.87 if outline else 0.77
		st.set_color(Color("162332") if outline else Color.WHITE)
		for side in [-1, 1]:
			var tip := Vector3(0, y, -depth)
			var wing := Vector3(width * side, y, 0)
			var back := Vector3.BACK * (0.98 if outline else 0.80)
			for p: Vector3 in [tip, wing, wing + back, tip, wing + back, tip + back]:
				st.add_vertex(p)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	_markers.mesh = st.commit()
	_markers.transform_format = MultiMesh.TRANSFORM_3D
	_markers.use_colors = true
	_markers.instance_count = MAX_MARKERS
	var display := MultiMeshInstance3D.new()
	# Marker transforms are rebuilt on the render clock.
	display.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	display.multimesh = _markers
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)


func _hide_line() -> void:
	_markers.visible_instance_count = 0
	cue = ""
	target_kmh = 0.0


func guide(local_position: Vector3, local_forward: Vector3, speed_mps: float, grip: float) -> void:
	_hide_line()
	if not visible or _limits.is_empty():
		return
	var nearest := -1
	var best := 12.0 * 12.0 if _loop else 6.5 * 6.5
	for i in _center.size():
		var error := local_position.distance_squared_to(_center[i])
		if error < best:
			best = error
			nearest = i
	if nearest < 0:
		return
	var tangent := _path[_at(nearest+1)] - _path[_at(nearest-1)]
	if tangent.dot(local_forward) <= 0.0:
		return

	var speed := absf(speed_mps)
	var mu := clampf(grip, 0.4, 1.4)
	var distance := -tangent.normalized().dot(local_position - _path[nearest])
	var horizon := 40.0 + 3.2 * speed
	var drawn := 0
	for step in mini(_path.size(), MAX_MARKERS):
		var i := _at(nearest + step)
		var next := _at(i + 1)
		# Allow half a second for the player to react to the current cue.
		var limit := minf(sqrt(_limits[i] * mu), (220.0 if _loop else 110.0) / 3.6)
		var excess := speed - limit
		if distance <= speed * 0.5 or cue.is_empty():
			target_kmh = limit * 3.6
			cue = "BRAKE" if excess > 1.0 else ("LIFT" if excess > -1.7 else "GO")
		if next == i or distance > horizon:
			break
		var segment := _path[next] - _path[i]
		if distance >= 2.0:
			var basis := Basis.looking_at(segment, Vector3.UP).scaled_local(Vector3(1, 1, minf(segment.length() * 0.46, 2.2)))
			var origin := _path[i] + segment * 0.5 + Vector3.UP * 0.055
			var tint := GO.lerp(LIFT, smoothstep(-4.0, 0.0, excess)).lerp(BRAKE, smoothstep(0.0, 2.0, excess))
			_markers.set_instance_transform(drawn, Transform3D(basis, origin))
			_markers.set_instance_color(drawn, tint * lerpf(1.0, 0.45, smoothstep(horizon * 0.75, horizon, distance)))
			drawn += 1
		distance += segment.length()
	_markers.visible_instance_count = drawn
