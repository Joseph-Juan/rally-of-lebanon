class_name AirfieldScenery
extends RefCounted

const METAL := Color("c8c9bf")
const STEEL := Color("465665")
const GLASS := Color("285269")
const ORANGE := Color("ef5021")


static func build(parent: Node3D) -> void:
	var buildings := SurfaceTool.new()
	buildings.begin(Mesh.PRIMITIVE_TRIANGLES)
	_hangar(buildings, Vector3(-105, 0, -470), 0.0, 1.2)
	_hangar(buildings, Vector3(-177, 0, -470), 0.0, 1.0)
	_hangar(buildings, Vector3(385, 0, 115), -PI / 2, 0.9)
	_hangar(buildings, Vector3(385, 0, 175), -PI / 2, 0.9)
	_hangar(buildings, Vector3(-205, 0, 475), PI, 1.1)
	_tower(buildings, Vector3(-44, 0, -465))
	for position in [Vector3(65, 0, -442), Vector3(-352, 0, 90), Vector3(352, 0, -270), Vector3(145, 0, 443)]:
		_windsock(buildings, position)
	_attach(parent, buildings, "AirfieldBuildings")

	var landscape := SurfaceTool.new()
	landscape.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7804
	_ridge(landscape, rng, 1240, 245, Color("788996"))
	_ridge(landscape, rng, 870, 113, Color("647869"))
	for cluster in 70:
		var angle := rng.randf_range(0, TAU)
		var center := Vector3(cos(angle), 0, sin(angle)) * rng.randf_range(625, 765)
		for tree in rng.randi_range(5, 14):
			var base := center + Vector3(rng.randf_range(-35, 35), 0, rng.randf_range(-15, 15))
			var height := rng.randf_range(8, 21)
			var foliage := Color("324e3c").lightened(rng.randf_range(0, 0.12))
			_block(landscape, base, Vector3(0.7, height * 0.4, 0.7), Color("584939"))
			_block(landscape, base + Vector3.UP * height * 0.27,
					Vector3(height * 0.42, height * 0.73, height * 0.42), foliage, 0.02)
	_attach(parent, landscape, "AirfieldHills")


static func _attach(parent: Node3D, surface: SurfaceTool, label: String) -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.88
	surface.set_material(material)
	surface.generate_normals()
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = surface.commit()
	# This single distant backdrop spans the entire field, so its bounds
	# would otherwise overlap every near shadow cascade.
	if label == "AirfieldHills":
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)


static func _hangar(surface: SurfaceTool, origin: Vector3, yaw: float, size: float) -> void:
	# Local front faces +Z. Rotate all door and roof details with the building.
	var frame := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), origin)
	_block(surface, frame.origin, Vector3(48, 12, 36) * size, METAL, 1, yaw)
	_block(surface, frame * Vector3(0, 12, 0), Vector3(50, 4, 38) * size, STEEL, 0.01, yaw)
	_block(surface, frame * Vector3(0, 0, 18), Vector3(39, 10, 0.5) * size, STEEL, 1, yaw)
	for panel in 8:
		var x := (panel - 3.5) * 4.8
		var paint := Color("879da5") if panel < 4 else Color("708891")
		_block(surface, frame * Vector3(x, 0, 18.3), Vector3(4.65, 9.8, 0.3) * size, paint, 1, yaw)
		_block(surface, frame * Vector3(x, 6.5, 18.5), Vector3(4.4, 1.6, 0.2) * size, GLASS, 1, yaw)
	_block(surface, frame * Vector3(0, 10.3, 18), Vector3(48, 0.85, 0.6) * size, ORANGE, 1, yaw)


static func _tower(surface: SurfaceTool, base: Vector3) -> void:
	_block(surface, base, Vector3(10, 23, 10), METAL, 0.76)
	_block(surface, base + Vector3.UP * 22, Vector3(15, 1, 15), STEEL)
	_block(surface, base + Vector3.UP * 23, Vector3(12, 4, 12), GLASS, 1.25)
	_block(surface, base + Vector3.UP * 27, Vector3(17, 1, 17), METAL)
	_block(surface, base + Vector3.UP * 28, Vector3(14, 0.6, 14), ORANGE)
	_block(surface, base + Vector3.UP * 28.6, Vector3(0.35, 8, 0.35), STEEL)
	for level in 4:
		_block(surface, base + Vector3(0, 4 + level * 5, 4.9 - level * 0.26),
				Vector3(4, 1.4, 0.4), GLASS)


static func _windsock(surface: SurfaceTool, base: Vector3) -> void:
	_block(surface, base, Vector3(0.22, 12, 0.22), METAL)
	for stripe in 5:
		var start := base + Vector3(stripe * 1.1, 12 - stripe * 0.28, 0)
		var radius := 0.72 - stripe * 0.09
		surface.set_color(ORANGE if stripe % 2 == 0 else Color.WHITE)
		for side in 8:
			var a := side * TAU / 8
			var b := (side + 1) * TAU / 8
			var u := Vector3(0, cos(a), sin(a))
			var v := Vector3(0, cos(b), sin(b))
			var end := start + Vector3(1.1, -0.28, 0)
			_quad(surface, start + u * radius, end + u * (radius - 0.09),
					end + v * (radius - 0.09), start + v * radius)


static func _ridge(surface: SurfaceTool, rng: RandomNumberGenerator, radius: float,
		height: float, tint: Color) -> void:
	var foot := PackedVector3Array()
	var crest := PackedVector3Array()
	for i in 128:
		var angle := i * TAU / 128
		var direction := Vector3(cos(angle), 0, sin(angle))
		var profile := 0.68 + 0.23 * sin(angle * 5 + radius) + rng.randf_range(-0.12, 0.12)
		foot.append(direction * (radius - 145) + Vector3.DOWN * 4)
		crest.append(direction * rng.randf_range(radius - 40, radius + 40) + Vector3.UP * height * profile)
	for i in 128:
		surface.set_color(tint.lightened(rng.randf_range(0, 0.07)))
		_quad(surface, foot[i - 1], crest[i - 1], crest[i], foot[i])


# Base-centred box with independently tapered roof width.
static func _block(surface: SurfaceTool, base: Vector3, size: Vector3, tint: Color,
		top_scale: float = 1.0, yaw: float = 0.0) -> void:
	surface.set_color(tint)
	var right := Vector3.RIGHT.rotated(Vector3.UP, yaw) * size.x * 0.5
	var front := Vector3.BACK.rotated(Vector3.UP, yaw) * size.z * 0.5
	var roof := base + Vector3.UP * size.y
	var corners := [right + front, right - front, -right - front, -right + front]
	for i in 4:
		var a: Vector3 = corners[i - 1]
		var b: Vector3 = corners[i]
		_quad(surface, base + a, roof + a * top_scale, roof + b * top_scale, base + b)
	_quad(surface, roof + (front - right) * top_scale, roof + (front + right) * top_scale,
			roof + (right - front) * top_scale, roof - (right + front) * top_scale)


static func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for vertex in [a, b, c, a, c, d]:
		surface.add_vertex(vertex)
