class_name TestAirfield
extends Node3D

## Cedar Field. All dimensions are metres. The ground is isolated from Zane
## so switching modes needs no terrain rebuild or changes to SS1 collisions.
const ORIGIN := Vector3(4000, 0, 0)
const GRID := Vector3(0, 0.16, 212)
const PAD := Vector2(-160, 0)
const LINE := 195.0
const WHITE := Color("edeada")
const RED := Color("d83a2c")
const YELLOW := Color("ffbb30")
const DARK := Color("182634")
const RING := Color("3bffda")
var pad_radius := INF
var trial: DrivingTrial
var trial_best := 0.0
var _trial_records := {}
var _trial_tc := true
var _trial_props: Node3D
var skid := SkidMeter.new()


class SkidMeter:
	# Signed three-second mean, so weaving cannot accumulate a high result.
	const RADIUS := 60.0
	const TOLERANCE := 2.0
	var samples := PackedFloat32Array()
	var count := 0
	var best_g := 0.0
	var _sum := 0.0

	func _init() -> void:
		samples.resize(3 * Engine.physics_ticks_per_second)

	func sample(radial: Vector2, velocity: Vector2, lateral_g: float) -> void:
		var tangential := radial.normalized().cross(velocity)
		if absf(radial.length() - RADIUS) > TOLERANCE or absf(tangential) < maxf(5.0, velocity.length() * 0.9):
			count = 0
			_sum = 0.0
			return
		var index := count % samples.size()
		if count >= samples.size():
			_sum -= samples[index]
		samples[index] = lateral_g
		_sum += samples[index]
		count += 1
		if count >= samples.size():
			best_g = maxf(best_g, absf(_sum / samples.size()))


var route := PackedVector2Array()
var access := PackedVector2Array()
var length_m := 0.0
var lap := 0.0
var best := 0.0
var last := 0.0
var sprint := 0.0
var running := false
var _next := 0
var _prev := Vector2.ZERO
var _sprinting := false
var _elapsed := 0.0
var _armed := false
var _records := {}
var _paint := SurfaceTool.new()
var _cones: Array[Vector2] = []
var _marks := MultiMesh.new()
var _mark_index := 0
var _previous: Array[Vector3] = []


func _ready() -> void:
	position = ORIGIN
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/test_airfield.json"))
	route = _points(data.route)
	access = _points(data.access)
	length_m = float(data.length)
	_ground(data.triangles)
	_paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	for edge in data.edges:
		var pts := _points(edge)
		for i in range(1, pts.size()):
			_stripe(pts[i - 1], pts[i], 0.33, WHITE)
	_markings()
	_bump_lane()
	_build_cones()
	_setup_marks()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_paint.set_material(mat)
	# Flat runway surfaces receive shadows but never occlude the sun.
	_mesh(_paint.commit(), "Paint").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	AirfieldScenery.build(self)


func _points(rows: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for row in rows:
		result.append(Vector2(row[0], row[1]))
	return result


func _mesh(mesh: Mesh, label: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.name = label
	add_child(instance)
	return instance


func _surface(mesh: Mesh, kind: String) -> void:
	var body := StaticBody3D.new()
	body.set_meta("surface_type", kind)
	var collider := CollisionShape3D.new()
	collider.shape = mesh.create_trimesh_shape()
	body.add_child(collider)
	add_child(body)


func _ground(triangles: Array) -> void:
	var grass := PlaneMesh.new()
	grass.size = Vector2(2800, 2800)
	grass.center_offset.y = -0.03
	var grass_mat := ProceduralTextures.create_terrain_material()
	grass_mat.albedo_color = Color("9aab70")
	grass_mat.vertex_color_use_as_albedo = false
	grass_mat.uv1_scale = Vector3(190, 190, 1)
	grass.material = grass_mat
	_mesh(grass, "Grass").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surface(grass, "dirt")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(ProceduralTextures.create_tarmac_material())
	var pts := _points(triangles)
	for i in range(0, pts.size(), 3):
		var a := pts[i]
		var b := pts[i + 1]
		var c := pts[i + 2]
		var flip := (b - a).cross(c - a) < 0
		for p: Vector2 in [a, c if flip else b, b if flip else c]:
			st.set_normal(Vector3.UP)
			st.set_uv(p / 6.0)
			st.add_vertex(Vector3(p.x, 0, p.y))
	var tarmac := st.commit()
	_mesh(tarmac, "Runway").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surface(tarmac, "tarmac")


func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, tint: Color) -> void:
	_paint.set_normal(Vector3.UP)
	_paint.set_color(tint)
	for p: Vector2 in [a, b, c, a, c, d]:
		_paint.add_vertex(Vector3(p.x, 0.014, p.y))


func _stripe(a: Vector2, b: Vector2, width: float, tint: Color) -> void:
	var half := (b - a).normalized().orthogonal() * width * 0.5
	_quad(a - half, a + half, b + half, b - half, tint)


func _markings() -> void:
	# Start stripe and grid boxes.
	for j in 3:
		for i in 32:
			var p := Vector2(-8 + 0.5 * i, LINE - 0.75 + j * 0.5)
			_stripe(p, p + Vector2(0.5, 0), 0.5, WHITE if (i+j)%2 == 0 else DARK)
	for x in [-1.65, 1.65]:
		_stripe(Vector2(x, 209), Vector2(x, 214), 0.16, WHITE)
	_stripe(Vector2(-1.7, 209), Vector2(1.7, 209), 0.18, WHITE)
	for z in range(-240, 191, 20):
		_stripe(Vector2(0, z), Vector2(0, z + 7), 0.23, WHITE)
		for side in [-1, 1]:
			_cone(Vector2(9.2 * side, z))
	for d in [150, 100, 50]:
		_sign(Vector3(-10, 1.1, -245 + d), str(d), 0.0, DARK, 2.4)
	_sign(Vector3(-10, 1.3, 117), "←  SKID PAD", 0.0, Color("196674"), 5.2)
	_sign(Vector3(10, 1.3, -237), "TURN 1  →", 0.0, RED, 5.0)
	for side in [-1, 1]:
		_sign(Vector3(side * 10.3, 1.4, LINE), "CEDAR FIELD", 0.0, DARK, 4.4)
	for radius: int in [30, 60, 82]:
		for j in 180:
			var a := PAD + Vector2.from_angle(TAU * j / 180) * radius
			var b := PAD + Vector2.from_angle(TAU * (j + 1) / 180) * radius
			if radius == 60:
				_stripe(a, b, 0.42, RING)
			elif radius == 82 or j % 3 != 0:
				_stripe(a, b, 0.28, WHITE if radius == 82 else YELLOW)
			if j % 15 == 0:
				_cone(PAD + (a - PAD) * 0.94)
	# Kerbs on the inside of bends, directional arrows near their approaches.
	for i in range(3, route.size() - 3):
		var p := route[i]
		var dir := (route[i+1] - route[i-1]).normalized()
		var curve := (p - route[i-3]).angle_to(route[i+3] - p)
		var side := -signf(curve) * dir.orthogonal()
		if absf(curve) > 0.045:
			_stripe(p + side * 7.7, route[i+1] + side * 7.7, 1.05, RED if i%2 else WHITE)
			if i % 5 == 0:
				_cone(p - side * 9.0)
		if i % 28 == 0 and p.x > 3:
			var tail := p - dir * 3.5
			_stripe(tail, p, 0.28, WHITE)
			for k in [-1, 1]:
				_stripe(p, p - 1.55 * dir + k * dir.orthogonal(), 0.3, WHITE)


func _cone(p: Vector2) -> void:
	_cones.append(p)


func _build_cones(points: Array[Vector2] = _cones, parent: Node3D = self, scored: bool = false) -> void:
	for j in 3:
		var cone := CylinderMesh.new()
		cone.radial_segments = 8
		cone.rings = 0
		cone.height = 0.22
		cone.bottom_radius = 0.22 - j * 0.06
		cone.top_radius = cone.bottom_radius - 0.06
		if scored:
			cone.bottom_radius = DrivingTrial.RADIUS - j * 0.04
			cone.top_radius = cone.bottom_radius - 0.04
		var mat := StandardMaterial3D.new()
		mat.albedo_color = WHITE if j == 1 else Color("ff5b10")
		cone.material = mat
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = cone
		batch.instance_count = points.size()
		for i in points.size():
			var p := points[i]
			batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(p.x, j * 0.22 + 0.11, p.y)))
		var stand := MultiMeshInstance3D.new()
		stand.multimesh = batch
		parent.add_child(stand)


func _setup_marks() -> void:
	var strip := PlaneMesh.new()
	strip.size = Vector2(0.205, 1)
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color("202124")
	rubber.roughness = 1
	strip.material = rubber
	_marks.transform_format = MultiMesh.TRANSFORM_3D
	_marks.mesh = strip
	_marks.instance_count = 2048
	_marks.visible_instance_count = 0
	var trails := MultiMeshInstance3D.new()
	trails.multimesh = _marks
	trails.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trails)
	_previous.resize(4)
	_previous.fill(Vector3.INF)


func _rubber(car: RallyVehicle) -> void:
	for i in 4:
		var tire := car.tires[i]
		if tire.load_n < 250 or car.wheel_surfaces[i] != "tarmac" or tire.scrub < 3.2:
			_previous[i] = Vector3.INF
			continue
		var p: Vector3 = car.wheel_hits[i].point - position
		var a := _previous[i]
		if not a.is_finite() or p.distance_to(a) > 2.0:
			_previous[i] = p
			continue
		var distance := p.distance_to(a)
		if distance < 0.23:
			continue
		var orientation := Basis.looking_at(p - a, Vector3.UP).scaled_local(Vector3(1, 1, distance + 0.035))
		_marks.set_instance_transform(_mark_index, Transform3D(orientation, (a + p) / 2.0 + Vector3.UP * 0.01))
		_mark_index = (_mark_index + 1) % _marks.instance_count
		if _marks.visible_instance_count < _marks.instance_count:
			_marks.visible_instance_count += 1
		_previous[i] = p


func _sign(pos: Vector3, caption: String, yaw: float, tint: Color, width: float) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = Vector3(width, pos.y * 2, 0.16)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	box.material = mat
	var board := _mesh(box, "Board")
	board.position = pos
	board.rotation.y = yaw
	var label := Label3D.new()
	label.text = caption
	label.pixel_size = 0.01
	label.font_size = 48 if width > 3.0 else 90
	label.outline_size = 0
	label.position.z = 0.10
	board.add_child(label)
	return board


func set_trial(test: DrivingTrial.Kind) -> void:
	if _trial_props:
		_trial_props.hide()
		_trial_props.queue_free()
		_trial_props = null
	trial = null
	if test == DrivingTrial.Kind.NONE:
		return
	trial = DrivingTrial.new(test)
	_trial_props = Node3D.new()
	add_child(_trial_props)
	_build_cones(trial.cones, _trial_props, true)
	_paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in trial.rows:
		var extent := 0.55 if test == DrivingTrial.Kind.SLALOM else DrivingTrial.GATE_HALF
		_stripe(row - Vector2.RIGHT * extent, row + Vector2.RIGHT * extent, 0.30, YELLOW)
		if test == DrivingTrial.Kind.LANE_CHANGE:
			_stripe(row + Vector2.DOWN * 2.5, row + Vector2.DOWN * 0.6, 0.15, RING)
	for i in 3:
		var z: float = [DrivingTrial.START, trial.rows[-1].y, trial.rows[-1].y - DrivingTrial.RUNOUT][i]
		var color: Color = [RING, YELLOW, RING][i]
		for side in [-1, 1]:
			_stripe(Vector2(side * 2.2, z), Vector2(side * 6.8, z), 0.35, color)
			var board := _sign(Vector3(side * 7.8, 1.1, z), ["START", "TIME", "EXIT"][i], 0, DARK, 2.9)
			board.reparent(_trial_props)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_paint.set_material(mat)
	var paint := _mesh(_paint.commit(), "TrialPaint")
	paint.position.y = 0.012
	paint.reparent(_trial_props)


func _trial_key(car: RallyVehicle) -> Array:
	return [trial.kind, car.spec.drivetrain, car.air_c, car.traction_control]


func reset_run(car: RallyVehicle) -> void:
	if trial:
		trial = DrivingTrial.new(trial.kind)
		_trial_tc = car.traction_control
		trial_best = _trial_records.get(_trial_key(car), 0.0)
	skid = SkidMeter.new()
	pad_radius = INF
	_previous.fill(Vector3.INF)
	car.reset_to_pose(ORIGIN + GRID, 0.0)
	_prev = Vector2(GRID.x, GRID.z)
	running = false
	_armed = false
	_sprinting = false
	sprint = 0.0
	lap = 0.0
	last = 0.0
	best = _records.get([car.spec.drivetrain, car.air_c], 0.0)


func tick(car: RallyVehicle, dt: float) -> void:
	_rubber(car)
	var p := Vector2(car.position.x - position.x, car.position.z - position.z)
	if trial:
		if not trial.complete and trial.failure.is_empty():
			if _trial_tc != car.traction_control:
				_trial_tc = car.traction_control
				trial_best = _trial_records.get(_trial_key(car), 0.0)
				if trial.passed:
					trial.failure = "TC changed"
					return
			trial.sample(p, car.rotation.y, dt)
			if trial.complete:
				var key := _trial_key(car)
				trial_best = maxf(trial.speed_kmh, _trial_records.get(key, 0.0))
				_trial_records[key] = trial_best
		return
	pad_radius = p.distance_to(PAD)
	if pad_radius < 90.0 or skid.count > 0:
		skid.sample(p - PAD, Vector2(car.linear_velocity.x, car.linear_velocity.z), car.lateral_g)
	# Score a launch only after crossing 100 km/h on the straight. A long
	# circle on the skid pad must never count as an acceleration test.
	if absf(p.x) > 9.0 or p.y < -240 or p.y > 300 or car.forward_speed < -0.2:
		_armed = false
		_sprinting = false
	elif car.speed_mps < 0.1 and car.wheels_grounded == 4:
		_armed = true
		_sprinting = false
	elif _armed and car.forward_speed > 0.2:
		_sprinting = true
		_armed = false
		_elapsed = 0.0
		sprint = 0.0
	if _sprinting:
		_elapsed += dt
		if car.speed_kmh >= 100.0:
			sprint = _elapsed
			_sprinting = false
	if running:
		lap += dt
		# Ordered, closely spaced gates keep shortcuts across grass off the board.
		if _next < route.size() and p.distance_to(route[_next]) < 10.0:
			_next += 8
		if car.primary_surface != "tarmac" or (_next < route.size() and p.distance_to(route[_next]) > 48.0):
			running = false
	if absf(p.x) < 8.5 and _prev.y > LINE and p.y <= LINE:
		if running and _next >= route.size() - 4:
			last = lap
			best = minf(best, lap) if best > 0.0 else lap
			_records[[car.spec.drivetrain, car.air_c]] = best
		lap = 0.0
		_next = 8
		running = true
	_prev = p


const BUMP_X := 40.0


func bump_spawn() -> Transform3D:
	return Transform3D(Basis.IDENTITY, ORIGIN + Vector3(BUMP_X, GRID.y, 175))


func on_bumps(global_pos: Vector3) -> bool:
	var p := global_pos - ORIGIN
	return absf(p.x - BUMP_X) <= 5 and p.z >= -145 and p.z <= 185


func _bump_lane() -> void:
	_sign(Vector3(13, 1.3, 191), "BUMPS  →", -0.45, DARK, 5.0)
	_sign(Vector3(BUMP_X - 7, 1.3, 158), "BUMPS   40 km/h", 0, DARK, 6.2)
	_sign(Vector3(BUMP_X + 7, 1.3, -60), "BRAKE", 0, RED, 4.0)
	for i in 6:
		var p := Vector2(13 + i * 4, 212 - i * 3.5)
		_stripe(p + Vector2(-2, 0), p, 0.3, YELLOW)
		_stripe(p, p + Vector2(0, 2), 0.3, YELLOW)
	for side in [-1, 1]:
		var x: float = BUMP_X + side * 4.5
		_stripe(Vector2(x, 185), Vector2(x, -145), 0.24, WHITE)
		for z in range(-140, 181, 20):
			_cone(Vector2(x + side * 0.5, z))
	# The same sampled tarmac surface drives the wheel rays and the visible road.
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	road.set_material(ProceduralTextures.create_tarmac_material())
	# Diagonal access from the right edge of the grid, tapering into the lane.
	var entry := PackedVector3Array([
		Vector3(7, -0.002, 209), Vector3(7, -0.002, 225),
		Vector3(45, 0.006, 195), Vector3(45, 0.006, 185), Vector3(35, 0.006, 185)
	])
	for index in [0, 1, 2, 0, 2, 4, 4, 2, 3]:
		var point := entry[index]
		road.set_uv(Vector2(point.x, point.z) / 6)
		road.add_vertex(point)
	_lane_panel(road, 185, -145, 0, 0)
	_lane_panel(road, -145, -146, 0, 0)
	for z in [150, 135, 120, 105]:
		_lane_panel(road, z, z - 3, 0.065, 0)
	for i in 8:
		_lane_panel(road, 85 - i * 9, 81 - i * 9, 0.085, 1 if i % 2 else -1)
	for z in range(0, -50, -5):
		_lane_panel(road, z, z - 2, 0.045, 0)
	road.generate_normals()
	var mesh := road.commit()
	_mesh(mesh, "SuspensionLane")
	_surface(mesh, "tarmac")


func _lane_panel(road: SurfaceTool, start: float, end: float, height: float, side: int) -> void:
	var steps := 1 if height == 0 else 24
	if height > 0:
		_stripe(Vector2(BUMP_X - 4, start + 0.6), Vector2(BUMP_X + 4, start + 0.6), 0.35, YELLOW)
	var previous := PackedVector3Array()
	for i in range(steps + 1):
		var t := float(i) / steps
		var z := lerpf(start, end, t)
		var lift := height * 0.5 * (1 - cos(TAU * t))
		var row := PackedVector3Array()
		for x: float in [-5, -4, -0.5, 0.5, 4, 5]:
			var y := 0.0 if absf(x) == 5 or x * side < 0 else lift
			# Sink each hump's ends slightly into the continuous base.
			if height > 0:
				y -= 0.001
			elif z == -146:
				y = -0.03
			row.append(Vector3(BUMP_X + x, 0.006 + y, z))
		if i > 0:
			for j in range(1, row.size()):
				for p: Vector3 in [previous[j-1], row[j], previous[j], previous[j-1], row[j-1], row[j]]:
					road.set_uv(Vector2(p.x, p.z) / 6)
					road.add_vertex(p)
		previous = row
