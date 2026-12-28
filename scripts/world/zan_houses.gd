class_name ZanHouses
extends RefCounted
## One culled mesh per footprint. All joinery and ironwork share a vertex-colour surface.

const UP := Vector3.UP
const TRIM := Color("e6d6b8")
const IRON := Color("323635")
const SHUTTERS := [Color("355650"), Color("50666c"), Color("69453a"), Color("495440")]
const STONE := [Color("dbcaac"), Color("c6b394"), Color("ece1ca"), Color("c2a27d")]

var _walls := SurfaceTool.new()
var _details := SurfaceTool.new()
var _tiles := SurfaceTool.new()
var _solid := PackedVector3Array()


static func build(world: Node3D, buildings: Array) -> void:
	var root := Node3D.new()
	root.name = "ZanOSMBuildings"
	world.add_child(root)
	var stone := _stone_material()
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.albedo_color = Color(0.73, 0.73, 0.71)
	paint.roughness = 0.78
	var tiles := ProceduralTextures.create_terracotta_material()
	tiles.albedo_color = Color(0.77, 0.76, 0.75)
	for building in buildings:
		var house := ZanHouses.new()
		house._build_house(world, root, building, stone, paint, tiles)


static func _stone_material() -> StandardMaterial3D:
	# A repeating 4 m square of coursed limestone, free of baked openings.
	var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48219
	for row in 16:
		for block in 5:
			var tone := rng.randf_range(0.89, 1.0)
			for y in 16:
				for x in 51 + int(block == 4):
					var value := tone + rng.randf_range(-0.045, 0.045)
					if x == 0 or y == 0:
						value *= 0.71
					elif y == 1:
						value *= 0.86
					img.set_pixel((block * 51 + x + row % 2 * 25) % 256, row * 16 + y, Color(value, value, value))
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.albedo_color = Color(0.74, 0.73, 0.70)
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.94
	return mat


func _build_house(world: Node3D, root: Node3D, data: Dictionary, stone: Material, paint: Material, tiles: Material) -> void:
	var outline := PackedVector2Array()
	var center := Vector2.ZERO
	var low := float(data["ground_y"])
	for point in data["polygon"]:
		var pos := Vector2(float(point[0]), float(point[1]))
		if outline.has(pos):
			continue
		outline.append(pos)
		center += pos
		low = minf(low, float(world.call("sample_height", pos.x, pos.y)))
	if outline.size() < 3:
		return
	center /= outline.size()
	# Clockwise XZ keeps along.cross(UP) on the outside of the walls.
	if not Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	var faces := Geometry2D.triangulate_polygon(outline)
	if faces.is_empty():
		return
	# Keep the downhill foundation exposed instead of burying the upper facade.
	var base := maxf(low, float(world.call("sample_height", center.x, center.y)) - 0.35)
	var height := float(data["height"])
	var top := base + height
	var floors := maxi(1, roundi(height / 3.25))
	var shade := posmod(int(data.get("stone_shade", 0)), STONE.size())
	var seed_id := absi(str(data.get("id", 0)).hash())
	var shutter: Color = SHUTTERS[seed_id % SHUTTERS.size()]
	var pitched: bool = data.get("roof_type", "terracotta_hip") == "terracotta_hip"
	# A single hip fan only fits a convex plan.
	pitched = pitched and Geometry2D.convex_hull(outline).size() == outline.size() + 1
	var front := 0
	var longest := 0.0
	var radius := INF
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var run := a.distance_to(b)
		if run > longest:
			front = i
			longest = run
		radius = minf(radius, center.distance_to(Geometry2D.get_closest_point_to_segment(center, a, b)))
		var mid := (a + b) * 0.5
		low = minf(low, float(world.call("sample_height", mid.x, mid.y)))
	for surface in [_walls, _details, _tiles]:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_walls.set_material(stone)
	_details.set_material(paint)
	_tiles.set_material(tiles)
	var peak := Vector3(center.x, top + clampf(radius * 0.44, 0.8, 2.7), center.y)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var start := Vector3(a.x, top, a.y)
		var end := Vector3(b.x, top, b.y)
		var along := (end - start).normalized()
		var outward := along.cross(UP)
		var span := start.distance_to(end)
		var foot := UP * (top - low + 0.8)
		_quad(_walls, start - foot, end - foot, end, start, STONE[shade], true)
		_band(start, along, span, 0.18, 0.13, TRIM)
		for level in floors:
			var origin := start - UP * height * (1.0 - float(level) / floors)
			_facade(world, origin, along, span, level, i == front, shutter, seed_id)
		if pitched:
			var lip_a := peak + (start - peak) * 1.065
			var lip_b := peak + (end - peak) * 1.065
			_triangle(_tiles, lip_a, lip_b, peak, Color.WHITE)
			_quad(_details, lip_a - UP * 0.14, lip_b - UP * 0.14, lip_b, lip_a, Color("844837"))
			_quad(_details, start - UP * 0.14, end - UP * 0.14, lip_b - UP * 0.14, lip_a - UP * 0.14, TRIM)
			_solid.append_array([start, peak, end])
		else:
			_box(start + along * span * 0.5 + UP * 0.19, along, span, 0.4, 0.18, Color("cabda7"))
			_band(start + UP * 0.44, along, span, 0.08, 0.15, TRIM)
	if not pitched:
		for k in range(0, faces.size(), 3):
			var a := outline[faces[k]]
			var b := outline[faces[k + 1]]
			var c := outline[faces[k + 2]]
			_triangle(_walls, Vector3(a.x, top, a.y), Vector3(c.x, top, c.y), Vector3(b.x, top, b.y), Color("afa597"), true)
		if radius > 2.0 and seed_id % 3 != 0:
			var tank := Vector3(center.x, top + 0.65, center.y)
			_box(tank, Vector3.RIGHT, 1.3, 1.3, 1.3, Color("535759"))
			_box(tank + UP * 0.66, Vector3.RIGHT, 1.38, 0.09, 1.38, IRON)
	var mesh := _walls.commit()
	if pitched:
		_tiles.commit(mesh)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.visibility_range_end = 1050.0
	root.add_child(instance)
	var details := MeshInstance3D.new()
	details.mesh = _details.commit()
	details.visibility_range_end = 205.0
	details.visibility_range_end_margin = 14.0
	details.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(details)
	var body := StaticBody3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(_solid)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	root.add_child(body)


func _facade(world: Node3D, origin: Vector3, along: Vector3, span: float, level: int, front: bool, shutter: Color, variant: int) -> void:
	if span < 1.9:
		return
	if level > 0:
		_band(origin, along, span, 0.13, 0.08, Color("ceba9f"))
	var bays := clampi(roundi(span / 3.25), 1, 10)
	var spacing := span / bays
	var normal := along.cross(UP)
	var balcony := level > 0 and front and span > 5.0
	for bay in bays:
		var sill := origin + along * spacing * (bay + 0.5)
		var ground := float(world.call("sample_height", sill.x, sill.z))
		if ground > sill.y + 1.0:
			continue
		var entry := level == 0 and front and bay == bays / 2
		var french := balcony and bay == bays / 2
		if entry:
			sill.y = ground + 0.06
		var h := 2.22 if entry or french else 1.42
		var mid := sill + UP * (h * 0.5 if entry or french else 1.53)
		_panel(mid, along, 1.43, h + 0.28, 0.025, TRIM)
		_panel(mid, along, 1.19, h + 0.07, 0.045, IRON)
		# Keep the simple opening in the distant mesh when trim and shutters drop out.
		var face := mid + normal * 0.06
		var x := along * 0.53
		var y := UP * (h * 0.5)
		_quad(_walls, face - x - y, face + x - y, face + x + y, face - x + y, Color("654b38") if entry else Color("465e6b"))
		_box(mid - UP * (h * 0.5 + 0.05) + normal * 0.09, along, 1.55, 0.11, 0.3, TRIM)
		if entry:
			_panel(mid + UP * 0.75, along, 0.88, 0.4, 0.08, Color("27363a"))
			_box(mid + UP * 1.28 + normal * 0.31, along, 1.89, 0.13, 0.72, TRIM)
			continue
		_panel(mid, along, 0.055, h, 0.075, TRIM)
		_panel(mid + UP * 0.29, along, 1.06, 0.055, 0.08, TRIM)
		if spacing > 2.55 and variant % 4 != 2:
			for side in [-1.0, 1.0]:
				var leaf := mid + along * float(side) * 0.92
				_box(leaf + normal * 0.08, along, 0.49, h, 0.11, shutter)
				for slat in 3:
					_panel(leaf + UP * (slat - 1) * h * 0.32, along, 0.41, 0.08, 0.145, shutter.lightened(0.11))
	if balcony:
		var width := minf(span - 1.2, 7.4)
		var center := origin + along * span * 0.5
		_box(center + normal * 0.61, along, width, 0.19, 1.34, TRIM, true)
		var rail := center + normal * 1.2
		for y in [0.21, 0.99]:
			_box(rail + UP * float(y), along, width, 0.055, 0.065, IRON)
			for side in [-1.0, 1.0]:
				_box(center + along * float(side) * width * 0.5 + normal * 0.6 + UP * float(y), along, 0.055, 0.055, 1.2, IRON)
		var bars := ceili(width / 0.28)
		for k in bars + 1:
			_box(rail + along * width * (float(k) / bars - 0.5) + UP * 0.54, along, 0.036, 0.94, 0.04, IRON)


func _band(edge: Vector3, along: Vector3, width: float, height: float, depth: float, color: Color) -> void:
	_box(edge + along * width * 0.5 - UP * height * 0.5, along, width + 0.12, height, depth * 2, color)


func _panel(mid: Vector3, along: Vector3, width: float, height: float, offset: float, color: Color) -> void:
	var center := mid + along.cross(UP) * offset
	var x := along * width * 0.5
	var y := UP * height * 0.5
	_quad(_details, center - x - y, center + x - y, center + x + y, center - x + y, color)


func _box(mid: Vector3, along: Vector3, width: float, height: float, depth: float, color: Color, solid := false) -> void:
	var x := along * width * 0.5
	var y := UP * height * 0.5
	var z := along.cross(UP) * depth * 0.5
	for sign_value in [-1.0, 1.0]:
		var sign_float := float(sign_value)
		_face(mid + z * sign_float, x * sign_float, y, color, solid)
		_face(mid + x * sign_float, -z * sign_float, y, color, solid)
		_face(mid + y * sign_float, x * sign_float, -z, color, solid)


func _face(mid: Vector3, u: Vector3, v: Vector3, color: Color, solid: bool) -> void:
	_quad(_details, mid - u - v, mid + u - v, mid + u + v, mid - u + v, color, solid)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, solid := false) -> void:
	_triangle(st, a, b, c, color, solid)
	_triangle(st, a, c, d, color, solid)


func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color, solid := false) -> void:
	# Clockwise front faces in Godot. Project the tile rows along each roof slope.
	var normal := (b - a).cross(c - a).normalized()
	st.set_normal(normal)
	st.set_color(color)
	if st != _details:
		var u := Vector3.RIGHT if absf(normal.y) > 0.999 else normal.cross(UP).normalized()
		var v := normal.cross(u)
		var repeat := 2.25 if st == _tiles else 4.0
		for p: Vector3 in [a, c, b]:
			st.set_uv(Vector2(p.dot(u), p.dot(v)) / repeat)
			st.add_vertex(p)
	else:
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)
	if solid:
		_solid.append_array([a, c, b])
