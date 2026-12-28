class_name ZanWorldBuilder
extends Node3D

## Builds the entire real-world Zan (Zane), Batroun, Lebanon tile from JSON + heightmap.bin:
##  - Carved 331x331 terrain mesh + collision (slope/elevation vertex colors)
##  - All 62 smoothed OSM roads with a shared asphalt surface and joined shoulders
##  - SS1 guardrails, Rally of Lebanon Start/Finish gantries, safety tape cones
##  - Mapped Lebanese limestone houses (terracotta pitched or flat stone roofs)
##  - 4 Zane village square hero landmarks (Church of St. John, Ancient Oak, 1860 House, Welcome Sign)
##  - GPU-instanced Mediterranean olive, oak, cypress trees & shrubs (quality-scaled)

var tile_meta: Dictionary = {}
var roads_data: Dictionary = {}
var ss1_points: Array[Vector3] = []
var ss1_cum_dist: Array[float] = []
var ss1_length_m: float = 0.0
var ss1_pacenotes: Array = []
var all_roads_xz: Array = []
var heightmap: PackedFloat32Array = PackedFloat32Array()
var grid_res: int = 221
var tile_size_m: float = 2200.0
var cell_size_m: float = 10.0

var terrain_mesh_inst: MeshInstance3D
var rally_props_root: Node3D
var multimeshes: Array[MultiMeshInstance3D] = []
var multimesh_base_counts: Array[int] = []


func load_and_build(tile_path: String = "res://data/tiles/zan_0_0") -> bool:
	tile_meta = _load_json(tile_path + "/tile_meta.json")
	roads_data = _load_json(tile_path + "/roads.json")
	var buildings_data := _load_json(tile_path + "/buildings.json")
	var landmarks_data := _load_json(tile_path + "/landmarks.json")
	var foliage_data := _load_json(tile_path + "/foliage.json")

	if tile_meta.is_empty() or roads_data.is_empty():
		push_error("Failed to load Zan tile data from " + tile_path)
		return false

	grid_res = int(tile_meta["grid_res"])
	tile_size_m = float(tile_meta["size_m"])
	cell_size_m = float(tile_meta["cell_size_m"])

	# Load raw float32 heightmap
	var f := FileAccess.open(tile_path + "/heightmap.bin", FileAccess.READ)
	if f == null:
		push_error("Missing heightmap.bin in " + tile_path)
		return false
	var bytes := f.get_buffer(grid_res * grid_res * 4)
	f.close()
	heightmap = bytes.to_float32_array()

	# Cache SS1 spline
	var ss1: Dictionary = roads_data["ss1"]
	ss1_length_m = float(ss1["length_m"])
	ss1_pacenotes = ss1.get("pacenotes", [])
	ss1_points.clear()
	ss1_cum_dist.clear()
	var d_acc := 0.0
	for p in ss1["points"]:
		var v := Vector3(float(p[0]), float(p[1]), float(p[2]))
		if ss1_points.size() > 0:
			var prev := ss1_points[ss1_points.size() - 1]
			d_acc += Vector2(v.x - prev.x, v.z - prev.z).length()
		ss1_points.append(v)
		ss1_cum_dist.append(d_acc)

	if not _build_roads(tile_path):
		return false
	_build_terrain(FileAccess.get_file_as_bytes(tile_path + "/cover.bin"))
	_build_rally_props()
	ZanHouses.build(self, buildings_data.get("buildings", []))
	var leaf_texture := ZanWoodland.create_leaf_texture()
	_build_landmarks(landmarks_data.get("landmarks", []), leaf_texture)
	_build_foliage(foliage_data)
	ZanWoodland.build(self, tile_path + "/woodland.bin", foliage_data, leaf_texture)
	return true


func set_rally_props_visible(vis: bool) -> void:
	if rally_props_root:
		rally_props_root.visible = vis


func apply_quality(quality_level: int) -> void:
	# 0 = Low (45% foliage), 1 = Med (75% foliage), 2 = High (100% foliage)
	var ratio := 0.45 if quality_level == 0 else (0.75 if quality_level == 1 else 1.0)
	for i in range(multimeshes.size()):
		multimeshes[i].multimesh.visible_instance_count = int(round(multimesh_base_counts[i] * ratio))


func sample_height(x: float, z: float) -> float:
	var half := tile_size_m * 0.5
	var gx := clampf((x + half) / cell_size_m, 0.0, float(grid_res) - 1.001)
	var gz := clampf((z + half) / cell_size_m, 0.0, float(grid_res) - 1.001)
	var ix := int(gx)
	var iz := int(gz)
	var tx := gx - ix
	var tz := gz - iz
	var h00 := heightmap[iz * grid_res + ix]
	var h10 := heightmap[iz * grid_res + ix + 1]
	var h01 := heightmap[(iz + 1) * grid_res + ix]
	var h11 := heightmap[(iz + 1) * grid_res + ix + 1]
	return (h00 * (1.0 - tx) + h10 * tx) * (1.0 - tz) + (h01 * (1.0 - tx) + h11 * tx) * tz


func get_ss1_start_pose() -> Dictionary:
	var p0 := ss1_points[1]
	var p1 := ss1_points[5]
	var dir := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z).normalized()
	# Godot forward is -Z -> yaw = atan2(-dir.x, -dir.z)
	var yaw := atan2(-dir.x, -dir.z)
	return {"pos": Vector3(p0.x, p0.y + 0.42, p0.z), "yaw": yaw}


func get_nearest_ss1_pose(pos: Vector3) -> Dictionary:
	var best_i := 0
	var best_d := 1e18
	for i in range(ss1_points.size()):
		var p := ss1_points[i]
		var d := (p.x - pos.x) * (p.x - pos.x) + (p.z - pos.z) * (p.z - pos.z)
		if d < best_d:
			best_d = d
			best_i = i
	var nxt := mini(best_i + 3, ss1_points.size() - 1)
	var prv := maxi(0, nxt - 3)
	var p_b := ss1_points[best_i]
	var dir := Vector3(ss1_points[nxt].x - ss1_points[prv].x, 0.0, ss1_points[nxt].z - ss1_points[prv].z)
	if dir.length_squared() < 0.001:
		dir = Vector3(0, 0, -1)
	else:
		dir = dir.normalized()
	return {
		"index": best_i,
		"dist_m": ss1_cum_dist[best_i],
		"pos": Vector3(p_b.x, p_b.y + 0.45, p_b.z),
		"yaw": atan2(-dir.x, -dir.z),
	}


func get_village_square_pose() -> Dictionary:
	var best_i := 0
	var best_d := 1e18
	for i in range(ss1_points.size()):
		var p := ss1_points[i]
		var d := p.x * p.x + p.z * p.z
		if d < best_d:
			best_d = d
			best_i = i
	var back_i := maxi(0, best_i - 5)
	var p0 := ss1_points[back_i]
	var p1 := ss1_points[mini(ss1_points.size() - 1, back_i + 4)]
	var dir := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z).normalized()
	return {"pos": Vector3(p0.x, p0.y + 0.42, p0.z), "yaw": atan2(-dir.x, -dir.z)}


func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _build_terrain(cover: PackedByteArray) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := tile_size_m * 0.5
	var max_h := maxf(1.0, float(tile_meta["max_elev_m"]) - float(tile_meta["base_elev_m"]))

	# Add grid vertices with Mediterranean Batroun slope/elevation colors
	for iz in range(grid_res):
		var z := -half + iz * cell_size_m
		var v_uv := float(iz) / float(grid_res - 1)
		for ix in range(grid_res):
			var x := -half + ix * cell_size_m
			var y := heightmap[iz * grid_res + ix]
			var u_uv := float(ix) / float(grid_res - 1)

			# Estimate local slope magnitude
			var hl := heightmap[iz * grid_res + maxi(0, ix - 1)]
			var hr := heightmap[iz * grid_res + mini(grid_res - 1, ix + 1)]
			var hd := heightmap[maxi(0, iz - 1) * grid_res + ix]
			var hu := heightmap[mini(grid_res - 1, iz + 1) * grid_res + ix]
			var slope := Vector2((hr - hl) / (2.0 * cell_size_m), (hu - hd) / (2.0 * cell_size_m)).length()

			var h_norm := clampf(y / max_h, 0.0, 1.0)
			# Rich olive-terrace green & dry Mediterranean earth blended into limestone rock on steep slopes
			var grass := Color(0.41, 0.62, 0.36).lerp(Color(0.69, 0.74, 0.52), h_norm * 0.60)
			var limestone := Color(0.97, 0.93, 0.85)
			var rock_blend := clampf((slope - 0.22) / 0.38, 0.0, 1.0)
			var col := grass.lerp(limestone, rock_blend)
			var cover_idx := mini(int(v_uv * 220), 219) * 220 + mini(int(u_uv * 220), 219)
			if cover[cover_idx] == 10:
				col *= Color(0.66, 0.77, 0.68)

			st.set_color(col)
			st.set_uv(Vector2(u_uv, v_uv))
			st.add_vertex(Vector3(x, y, z))

	# Godot 4 clockwise winding viewed from +Y above gives upward +Y normals
	for iz in range(grid_res - 1):
		for ix in range(grid_res - 1):
			var i00 := iz * grid_res + ix
			var i10 := i00 + 1
			var i01 := (iz + 1) * grid_res + ix
			var i11 := i01 + 1
			st.add_index(i00)
			st.add_index(i10)
			st.add_index(i11)
			st.add_index(i00)
			st.add_index(i11)
			st.add_index(i01)

	st.generate_normals()
	var mesh := st.commit()

	terrain_mesh_inst = MeshInstance3D.new()
	terrain_mesh_inst.name = "ZanTerrainMesh"
	terrain_mesh_inst.mesh = mesh
	terrain_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain_mesh_inst.material_override = ProceduralTextures.create_terrain_material()
	add_child(terrain_mesh_inst)

	var body := StaticBody3D.new()
	body.name = "ZanTerrainBody"
	body.set_meta("surface_type", "dirt")
	var col_shape := CollisionShape3D.new()
	col_shape.shape = mesh.create_trimesh_shape()
	body.add_child(col_shape)
	add_child(body)


func _build_roads(tile_path: String) -> bool:
	# The same indexed deck drives visuals and tire raycasts at every junction.
	var file := FileAccess.open(tile_path + "/road_mesh.bin", FileAccess.READ)
	if file == null:
		push_error("Missing road_mesh.bin. Bake the tile with tools/bake_road_mesh.py.")
		return false
	var road_root := Node3D.new()
	road_root.name = "ZanRoads"
	add_child(road_root)
	for road in roads_data["roads"]:
		var points: Array[Vector2] = []
		for p in road["points"]:
			points.append(Vector2(float(p[0]), float(p[2])))
		all_roads_xz.append({"pts": points, "is_ss1": road["is_ss1"], "width": road["width"]})

	var tarmac := ProceduralTextures.create_tarmac_material()
	var gravel := ProceduralTextures.create_shoulder_material()
	var edge := StandardMaterial3D.new()
	edge.albedo_color = Color(0.58, 0.56, 0.49)
	edge.roughness = 0.95
	var dash := edge.duplicate() as StandardMaterial3D
	dash.albedo_color = Color(0.70, 0.57, 0.31)
	var materials := [tarmac, gravel, gravel, edge, dash]
	var names := ["Asphalt", "Shoulder", "Bank", "Edges", "CenterDashes"]
	for layer in names.size():
		var vertex_count := file.get_32()
		var index_count := file.get_32()
		var positions := file.get_buffer(12 * vertex_count).to_vector3_array()
		var indices := file.get_buffer(4 * index_count).to_int32_array()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var repeat := 5.5 if layer == 0 else 3.2
		for point in positions:
			st.set_uv(Vector2(point.x, point.z) / repeat)
			st.add_vertex(point)
		for idx in indices:
			st.add_index(idx)
		st.generate_normals()
		var instance := MeshInstance3D.new()
		instance.name = names[layer]
		instance.mesh = st.commit()
		instance.material_override = materials[layer]
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		road_root.add_child(instance)
		if layer < 3:
			var body := StaticBody3D.new()
			body.set_meta("surface_type", "tarmac" if layer == 0 else "shoulder")
			var collider := CollisionShape3D.new()
			collider.shape = instance.mesh.create_trimesh_shape()
			body.add_child(collider)
			road_root.add_child(body)

	var extras: Dictionary = JSON.parse_string(file.get_buffer(file.get_length() - file.get_position()).get_string_from_utf8())
	for change in extras["cut"]:
		heightmap[int(change[0])] = float(change[1])
	roads_data["ss1"]["guardrails"] = extras["guardrails"]
	_build_guardrails(road_root, extras["guardrails"])
	return true


func _build_guardrails(parent: Node3D, runs: Array) -> void:
	var mat_steel := StandardMaterial3D.new()
	mat_steel.albedo_color = Color(0.45, 0.48, 0.52)
	mat_steel.metallic = 0.72
	mat_steel.roughness = 0.42

	var mat_post := StandardMaterial3D.new()
	mat_post.albedo_color = Color(0.26, 0.28, 0.30)
	mat_post.metallic = 0.5
	mat_post.roughness = 0.58

	var mat_refl := StandardMaterial3D.new()
	mat_refl.albedo_color = Color(0.95, 0.16, 0.12)
	mat_refl.emission_enabled = true
	mat_refl.emission = Color(0.95, 0.16, 0.12)
	mat_refl.emission_energy_multiplier = 0.65

	var barrier_phys := PhysicsMaterial.new()
	barrier_phys.friction = 0.22
	barrier_phys.bounce = 0.06

	# Reuse one unit box for the entire network. Physics remains per segment.
	var beams: Array[Transform3D] = []
	var posts: Array[Transform3D] = []
	var reflectors: Array[Transform3D] = []
	for run in runs:
		for i in range(run.size() - 1):
			var a := Vector3(float(run[i][0]), float(run[i][1]), float(run[i][2]))
			var b := Vector3(float(run[i + 1][0]), float(run[i + 1][1]), float(run[i + 1][2]))
			var seg := b - a
			var len_m := seg.length()
			if len_m < 0.5:
				continue
			var mid := (a + b) * 0.5
			var facing := Basis.looking_at(seg.normalized(), Vector3.UP)
			var size := Vector3(0.15, 0.30, len_m + 0.14)
			beams.append(Transform3D(facing * Basis.from_scale(size), mid + Vector3.UP * 0.62))

			# Solid barrier collider (prevents car pass-through & scrapes/deflects cleanly!)
			var sb := StaticBody3D.new()
			sb.physics_material_override = barrier_phys
			sb.set_meta("surface_type", "barrier")
			sb.position = mid + Vector3(0.0, 0.68, 0.0)
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.55, 1.35, len_m + 0.28)
			cs.shape = box
			sb.add_child(cs)
			parent.add_child(sb)
			sb.look_at(b + Vector3(0.0, 0.68, 0.0), Vector3.UP)

			# Vertical post + red safety reflector every ~5m
			posts.append(Transform3D(Basis.from_scale(Vector3(0.12, 1.05, 0.12)), a + Vector3.UP * 0.33))
			reflectors.append(Transform3D(Basis.from_scale(Vector3(0.14, 0.10, 0.14)), a + Vector3.UP * 0.80))
	_batch_boxes(parent, beams, mat_steel)
	_batch_boxes(parent, posts, mat_post)
	_batch_boxes(parent, reflectors, mat_refl)


func _batch_boxes(parent: Node3D, transforms: Array[Transform3D], mat: Material) -> void:
	var boxes := MultiMesh.new()
	boxes.transform_format = MultiMesh.TRANSFORM_3D
	boxes.mesh = BoxMesh.new()
	boxes.instance_count = transforms.size()
	for i in transforms.size():
		boxes.set_instance_transform(i, transforms[i])
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = boxes
	batch.material_override = mat
	parent.add_child(batch)


func _build_rally_props() -> void:
	rally_props_root = Node3D.new()
	rally_props_root.name = "RallyStageProps"
	add_child(rally_props_root)

	if ss1_points.size() < 10:
		return

	# Start Gantry
	_build_gantry(ss1_points[2], ss1_points[5], "RALLY OF LEBANON", "SS1 ZANE START", Color(0.82, 0.11, 0.13))
	# Finish Gantry
	_build_gantry(ss1_points[ss1_points.size() - 3], ss1_points[ss1_points.size() - 6], "FLYING FINISH", "SS1 ZANE", Color(0.08, 0.45, 0.22))

	# Red/White marshal cones near tight village corners
	var mat_cone := StandardMaterial3D.new()
	mat_cone.albedo_color = Color(0.95, 0.28, 0.08)
	var mat_stripe := StandardMaterial3D.new()
	mat_stripe.albedo_color = Color(0.96, 0.96, 0.95)
	for note in ss1_pacenotes:
		var sev := int(note.get("severity", 6))
		if sev > 3:
			continue
		var nx := float(note["x"])
		var ny := float(note["y"])
		var nz := float(note["z"])
		for off_a in [-0.7, 0.0, 0.7]:
			var cone := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.05
			cm.bottom_radius = 0.18
			cm.height = 0.48
			cone.mesh = cm
			cone.material_override = mat_cone if absf(off_a) > 0.1 else mat_stripe
			cone.position = Vector3(nx + cos(off_a) * 3.8, ny + 0.44, nz + sin(off_a) * 3.8)
			rally_props_root.add_child(cone)


func _build_gantry(pos: Vector3, face_toward: Vector3, line1: String, line2: String, col: Color) -> void:
	var g := Node3D.new()
	g.position = pos
	var dir := Vector3(face_toward.x - pos.x, 0.0, face_toward.z - pos.z).normalized()
	g.rotation.y = atan2(-dir.x, -dir.z)
	rally_props_root.add_child(g)

	var mat_truss := StandardMaterial3D.new()
	mat_truss.albedo_color = Color(0.18, 0.19, 0.21)
	mat_truss.metallic = 0.7
	mat_truss.roughness = 0.4

	for sx in [-4.5, 4.5]:
		var pillar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.45, 5.6, 0.45)
		pillar.mesh = bm
		pillar.material_override = mat_truss
		pillar.position = Vector3(sx, 2.7, 0.0)
		g.add_child(pillar)

	var banner := MeshInstance3D.new()
	var ban_m := BoxMesh.new()
	ban_m.size = Vector3(9.4, 1.35, 0.25)
	banner.mesh = ban_m
	banner.material_override = ProceduralTextures.create_rally_banner_material(line1, line2, col)
	banner.position = Vector3(0.0, 5.15, 0.0)
	g.add_child(banner)

	# Crisp 3D vector text on both front and back faces
	for sz in [0.145, -0.145]:
		var lbl := Label3D.new()
		lbl.text = "%s\n%s" % [line1, line2]
		lbl.font_size = 42
		lbl.pixel_size = 0.0085
		lbl.outline_size = 8
		lbl.outline_modulate = Color(0.06, 0.06, 0.08)
		lbl.modulate = Color.WHITE
		lbl.position = Vector3(0.0, 5.15, sz)
		if sz < 0.0:
			lbl.rotation_degrees.y = 180.0
		g.add_child(lbl)


func _build_landmarks(landmarks: Array, leaf_texture: Texture2D) -> void:
	var root := Node3D.new()
	root.name = "ZaneHeroLandmarks"
	add_child(root)

	var mat_stone := ProceduralTextures.create_limestone_wall_material(0)
	var mat_stone_dark := ProceduralTextures.create_limestone_wall_material(1)
	var mat_terra := ProceduralTextures.create_terracotta_material()
	var mat_wood := StandardMaterial3D.new()
	mat_wood.albedo_color = Color(0.30, 0.21, 0.14)
	mat_wood.roughness = 0.94
	var mat_brass := StandardMaterial3D.new()
	mat_brass.albedo_color = Color(0.84, 0.68, 0.28)
	mat_brass.metallic = 0.88
	mat_brass.roughness = 0.30
	var mat_oak_leaf := StandardMaterial3D.new()
	mat_oak_leaf.albedo_color = Color(0.35, 0.45, 0.25)
	mat_oak_leaf.albedo_texture = leaf_texture
	mat_oak_leaf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat_oak_leaf.alpha_scissor_threshold = 0.43
	mat_oak_leaf.roughness = 0.88

	for lm in landmarks:
		var t := str(lm.get("type", ""))
		var pos := Vector3(float(lm["x"]), float(lm["y"]), float(lm["z"]))
		var yaw := float(lm.get("yaw", 0.0))
		var holder := Node3D.new()
		holder.position = pos
		holder.rotation.y = yaw
		root.add_child(holder)

		if t == "church":
			# Church of Saint John the Baptist (Zane)
			_add_solid_box(holder, Vector3(11.0, 7.6, 17.0), Vector3(0, 3.8, 0), mat_stone)
			# Pitched terracotta nave roof
			var roof := _add_mesh_box(holder, Vector3(11.6, 0.6, 17.6), Vector3(0, 7.8, 0), mat_terra)
			roof.visible = true
			_add_mesh_prism(holder, Vector3(11.8, 2.8, 17.8), Vector3(0, 9.2, 0), mat_terra)
			# Arched front entry recess
			_add_mesh_box(holder, Vector3(2.8, 4.0, 0.5), Vector3(0, 2.0, 8.6), mat_wood)
			# Tall iconic Lebanese limestone belfry bell tower
			_add_solid_box(holder, Vector3(3.4, 15.0, 3.4), Vector3(0, 7.5, 6.8), mat_stone_dark)
			_add_mesh_box(holder, Vector3(3.8, 0.5, 3.8), Vector3(0, 15.0, 6.8), mat_stone)
			# Belfry pillars & brass bell
			for ox in [-1.1, 1.1]:
				for oz in [-1.1, 1.1]:
					_add_mesh_box(holder, Vector3(0.45, 2.8, 0.45), Vector3(ox, 16.6, 6.8 + oz), mat_stone)
			var bell := MeshInstance3D.new()
			var bcm := CylinderMesh.new()
			bcm.top_radius = 0.25; bcm.bottom_radius = 0.58; bcm.height = 0.95
			bell.mesh = bcm
			bell.material_override = mat_brass
			bell.position = Vector3(0, 16.5, 6.8)
			holder.add_child(bell)
			_add_mesh_box(holder, Vector3(3.6, 0.55, 3.6), Vector3(0, 18.2, 6.8), mat_terra)
			# Cross atop bell tower
			_add_mesh_box(holder, Vector3(0.22, 2.4, 0.22), Vector3(0, 19.6, 6.8), mat_brass)
			_add_mesh_box(holder, Vector3(1.3, 0.22, 0.22), Vector3(0, 20.1, 6.8), mat_brass)

		elif t == "ancient_oak":
			# Centuries-Old Zane Village Square Oak Tree
			var trunk := MeshInstance3D.new()
			var tm := CylinderMesh.new()
			tm.top_radius = 0.82; tm.bottom_radius = 1.45; tm.height = 4.6
			trunk.mesh = tm; trunk.material_override = mat_wood
			trunk.position = Vector3(0, 2.2, 0)
			holder.add_child(trunk)
			var sb := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 1.3; cyl.height = 4.8
			cs.shape = cyl; cs.position = Vector3(0, 2.4, 0)
			sb.add_child(cs); holder.add_child(sb)
			# Layered sprawling oak canopy
			var leaf_mesh := ZanWoodland.canopy_mesh()
			for puff in [
				[Vector3(0, 6.8, 0), 4.8],
				[Vector3(-3.0, 5.9, 1.8), 3.4],
				[Vector3(3.1, 6.0, -1.6), 3.6],
				[Vector3(1.8, 5.7, 2.8), 3.1],
				[Vector3(-2.4, 6.2, -2.5), 3.2],
				[Vector3(0.4, 8.6, 0.2), 3.1],
			]:
				var sp := MeshInstance3D.new()
				sp.mesh = leaf_mesh
				sp.material_override = mat_oak_leaf
				sp.rotation.y = float(puff[1]) * 3.7
				sp.scale = Vector3(2.5, 1.75, 2.5) * float(puff[1])
				sp.position = puff[0]
				holder.add_child(sp)
			# Stone circular seating wall around the oak
			var ring := MeshInstance3D.new()
			var rm := CylinderMesh.new()
			rm.top_radius = 3.2; rm.bottom_radius = 3.4; rm.height = 0.65
			ring.mesh = rm; ring.material_override = mat_stone_dark
			ring.position = Vector3(0, 0.3, 0)
			holder.add_child(ring)

		elif t == "heritage_house":
			# Traditional 1860 Lebanese triple-arch stone house
			_add_solid_box(holder, Vector3(13.0, 8.2, 10.0), Vector3(0, 4.1, 0), mat_stone_dark)
			_add_mesh_prism(holder, Vector3(13.8, 3.0, 10.8), Vector3(0, 9.7, 0), mat_terra)
			# Triple-arch dark recessed facade + white columns
			for ox in [-3.1, 0.0, 3.1]:
				_add_mesh_box(holder, Vector3(2.0, 3.2, 0.4), Vector3(ox, 5.6, 5.05), mat_wood)
			_add_mesh_box(holder, Vector3(9.6, 0.35, 1.3), Vector3(0, 3.9, 5.5), mat_stone)

		elif t == "village_sign":
			# Bilingual Lebanese village sign (Zane / زان — 580m)
			for sx in [-1.1, 1.1]:
				_add_mesh_box(holder, Vector3(0.14, 3.2, 0.14), Vector3(sx, 1.6, 0.0), mat_stone_dark)
			var board := _add_mesh_box(holder, Vector3(2.8, 1.4, 0.12), Vector3(0, 2.7, 0.0), ProceduralTextures.create_sign_material())
			board.visible = true
			for sz in [0.075, -0.075]:
				var slbl := Label3D.new()
				slbl.text = "ZANE  زان\n580m • BATROUN"
				slbl.font_size = 44
				slbl.pixel_size = 0.0052
				slbl.modulate = Color.WHITE
				slbl.position = Vector3(0.22, 2.7, sz)
				if sz < 0.0:
					slbl.rotation_degrees.y = 180.0
				holder.add_child(slbl)


func _build_foliage(data: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "MediterraneanFoliage"
	add_child(root)

	var mat_bark := StandardMaterial3D.new()
	mat_bark.albedo_color = Color(0.24, 0.18, 0.13)
	mat_bark.roughness = 0.96

	var mat_cypress := StandardMaterial3D.new()
	mat_cypress.albedo_color = Color(0.06, 0.16, 0.08)
	mat_cypress.roughness = 0.90

	var mat_bush := StandardMaterial3D.new()
	mat_bush.albedo_color = Color(0.18, 0.24, 0.11)
	mat_bush.roughness = 0.92

	_spawn_tree_multimesh(root, "CypressTrees", data.get("cypress", []), 2.2, 0.22, 1.15, 7.6, mat_bark, mat_cypress)
	_spawn_bush_multimesh(root, "MediterraneanBushes", data.get("bush", []), mat_bush)


func _spawn_tree_multimesh(parent: Node3D, node_name: String, items: Array, trunk_h: float, trunk_r: float, canopy_r: float, canopy_h: float, mat_bark: Material, mat_leaf: Material) -> void:
	if items.is_empty():
		return
	var count := items.size()

	# Trunks MultiMesh
	var mm_t := MultiMesh.new()
	mm_t.transform_format = MultiMesh.TRANSFORM_3D
	mm_t.instance_count = count
	var cyl := CylinderMesh.new()
	cyl.top_radius = trunk_r * 0.72
	cyl.bottom_radius = trunk_r
	cyl.height = trunk_h
	cyl.radial_segments = 6
	mm_t.mesh = cyl

	# Cypress spires. Broadleaf and pine stands use ZanWoodland instead.
	var mm_c := MultiMesh.new()
	mm_c.transform_format = MultiMesh.TRANSFORM_3D
	mm_c.instance_count = count
	var sp := SphereMesh.new()
	sp.radius = canopy_r
	sp.height = canopy_h
	sp.radial_segments = 7
	sp.rings = 4
	mm_c.mesh = sp

	for i in range(count):
		var e: Array = items[i]
		var pos := Vector3(float(e[0]), float(e[1]), float(e[2]))
		var s := float(e[3])
		var yaw := float(e[4])
		var basis := Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s))
		mm_t.set_instance_transform(i, Transform3D(basis, pos + Vector3(0, trunk_h * 0.5 * s, 0)))
		mm_c.set_instance_transform(i, Transform3D(basis, pos + Vector3(0, (trunk_h + canopy_h * 0.36) * s, 0)))

	var mmi_t := MultiMeshInstance3D.new()
	mmi_t.name = node_name + "_Trunks"
	mmi_t.multimesh = mm_t
	mmi_t.material_override = mat_bark
	parent.add_child(mmi_t)

	var mmi_c := MultiMeshInstance3D.new()
	mmi_c.name = node_name + "_Canopies"
	mmi_c.multimesh = mm_c
	mmi_c.material_override = mat_leaf
	parent.add_child(mmi_c)

	multimeshes.append(mmi_t); multimesh_base_counts.append(count)
	multimeshes.append(mmi_c); multimesh_base_counts.append(count)


func _spawn_bush_multimesh(parent: Node3D, node_name: String, items: Array, mat_bush: Material) -> void:
	if items.is_empty():
		return
	var count := items.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = count
	var sp := SphereMesh.new()
	sp.radius = 1.05
	sp.height = 1.15
	sp.radial_segments = 6
	sp.rings = 4
	mm.mesh = sp
	for i in range(count):
		var e: Array = items[i]
		var pos := Vector3(float(e[0]), float(e[1]), float(e[2]))
		var s := float(e[3])
		var yaw := float(e[4])
		var basis := Basis(Vector3.UP, yaw).scaled(Vector3(s, s * 0.85, s))
		mm.set_instance_transform(i, Transform3D(basis, pos + Vector3(0, 0.38 * s, 0)))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat_bush
	parent.add_child(mmi)
	multimeshes.append(mmi); multimesh_base_counts.append(count)


func _add_mesh_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_solid_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	_add_mesh_box(parent, size, pos, mat)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = pos
	sb.add_child(cs)
	parent.add_child(sb)


func _add_mesh_prism(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
