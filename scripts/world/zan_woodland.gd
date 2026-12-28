class_name ZanWoodland
extends RefCounted

## Crown cards keep distant hills affordable. Near the road the same crowns
## sit on tapered, forked 3D trunks. All instances in a stand share meshes.
const CELL := 220.0


static func build(world: Node3D, path: String, foliage: Dictionary, leaf_texture: Texture2D) -> void:
	var values := FileAccess.get_file_as_bytes(path).to_float32_array()
	for species in ["olive", "oak"]:
		for tree in foliage[species]:
			var size := float(tree[3]) * (5.0 if species == "olive" else 7.0)
			values.append_array(PackedFloat32Array([tree[0], tree[2], size, size * 1.1, tree[4], 0.0]))
	var groups: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7541
	for i in range(0, values.size(), 6):
		var x := values[i]
		var z := values[i+1]
		var pos := Vector3(x, float(world.call("sample_height", x, z)), z)
		var group := Vector2i(floori(x / CELL), floori(z / CELL))
		if not groups.has(group):
			groups[group] = []
		groups[group].append([pos, values[i+2], values[i+3], values[i+4], values[i+5]])
	var bark := StandardMaterial3D.new()
	bark.albedo_texture = load("res://assets/landscape/pine_tree_01_bark_diff_1k.jpg")
	bark.albedo_color = Color(0.65, 0.60, 0.53)
	bark.roughness = 0.97
	var trunk := _trunk()
	var leaves := canopy_mesh()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = leaf_texture
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.43
	mat.roughness = 1.0
	var root := Node3D.new()
	root.name = "ZanWoodland"
	world.add_child(root)
	for group in groups:
		var trees: Array = groups[group]
		var crowns := _batch(world, root, leaves, mat, trees.size(), true)
		var trunks := _batch(world, root, trunk, bark, trees.size(), false)
		for j in trees.size():
			var tree: Array = trees[j]
			var pos: Vector3 = tree[0]
			var height: float = tree[1]
			var width: float = tree[2]
			var rotation := Basis(Vector3.UP, float(tree[3]))
			var pine: bool = tree[4] > 0.5
			var crown_height := height * (0.47 if pine else 0.78)
			var crown_pos := pos + Vector3.UP * (height - crown_height * 0.5)
			crowns.set_instance_transform(j, Transform3D(rotation.scaled(Vector3(width, crown_height, width)), crown_pos))
			var tint := Color(0.31, 0.39, 0.23) if pine else Color(0.43, 0.48, 0.31)
			crowns.set_instance_color(j, tint * rng.randf_range(0.78, 1.15))
			var diameter := width * 0.05
			var scale := Vector3(diameter, height - crown_height * 0.43 + 0.5, diameter)
			trunks.set_instance_transform(j, Transform3D(rotation.scaled(scale), pos - Vector3.UP * 0.5))


static func _batch(world: Node3D, root: Node3D, mesh: Mesh, mat: Material, count: int, crown: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = crown
	mm.mesh = mesh
	mm.instance_count = count
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = mm
	instance.material_override = mat
	instance.visibility_range_end = 1300.0 if crown else 370.0
	instance.visibility_range_end_margin = 24.0
	root.add_child(instance)
	world.multimeshes.append(instance)
	world.multimesh_base_counts.append(count)
	return mm


static func _trunk() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Trunk and main scaffold limbs, shared between pine and broadleaf forms.
	for limb in 5:
		var angle := limb * 2.4
		var offset := Vector3(cos(angle), 0, sin(angle))
		var a := Vector3.ZERO if limb == 0 else Vector3.UP * (0.43 + 0.06 * limb)
		var b := Vector3.UP if limb == 0 else offset * 5.5 + Vector3.UP * 0.92
		var radius := 0.62 if limb == 0 else 0.27
		for k in 5:
			var v := Vector3(cos(k * TAU / 5), 0, sin(k * TAU / 5))
			var w := v.rotated(Vector3.UP, -TAU / 5)
			var points := [a + v * radius, a + w * radius, b + w * radius * 0.36, b + v * radius * 0.36]
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_uv(Vector2(float(k + int(idx == 1 or idx == 2)) / 5.0, 3.0 if idx > 1 else 0.0))
				st.set_normal(v if idx in [0, 3] else w)
				st.add_vertex(points[idx])
	return st.commit()


static func canopy_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 4:
		var x := Vector3.RIGHT.rotated(Vector3.UP, side * PI / 3) * 0.5
		var y := Vector3.UP * 0.5 + x.rotated(Vector3.UP, PI / 2) * 0.24
		if side == 3:
			y = Vector3(0, 0.21, 0.45)
		var corners := [-x - y, x - y, x + y, -x + y]
		var uv := [Vector2(0, 1), Vector2.ONE, Vector2(1, 0), Vector2.ZERO]
		# Both sides share the same outward normals for soft, continuous lighting.
		for k in [0, 1, 2, 0, 2, 3, 2, 1, 0, 3, 2, 0]:
			st.set_normal((Vector3.UP + corners[k] * 0.54).normalized())
			st.set_uv(uv[k])
			st.add_vertex(corners[k])
	return st.commit()


static func create_leaf_texture() -> ImageTexture:
	# FastNoiseLite breaks the crown into sprays of needles with holes for the sky.
	var noise := FastNoiseLite.new()
	noise.seed = 1329
	noise.frequency = 0.036
	noise.fractal_octaves = 5
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for y in 256:
		for x in 256:
			var p := Vector2(x - 128, y - 128) / 128.0
			var n := noise.get_noise_2d(x, y)
			var detail := rng.randf_range(-0.19, 0.19)
			var edge := 0.82 - p.length() + n * 0.41 + detail
			var tone := clampf(0.68 + 0.45 * n - p.y * 0.29 + detail, 0.23, 1.0)
			var opacity := 1.0 if edge > 0.0 and n + detail > -0.58 and p.length() < 0.995 else 0.0
			img.set_pixel(x, y, Color(tone, tone, tone, opacity))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
