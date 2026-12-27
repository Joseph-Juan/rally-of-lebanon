class_name ZanWorldBuilder
extends Node3D

## Builds the entire real-world Zan (Zane), Batroun, Lebanon tile from JSON + heightmap.bin:
##  - Carved 221x221 terrain mesh + collision (slope/elevation vertex colors)
##  - All 62 smoothed OSM roads with tarmac ribbons, dusty shoulders, and curb skirts
##  - SS1 guardrails, Rally of Lebanon Start/Finish gantries, safety tape cones
##  - 53 real OSM Lebanese limestone houses (terracotta pitched or flat stone roofs)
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

	_build_terrain()
	_build_roads()
	_build_rally_props()
	_build_buildings(buildings_data.get("buildings", []))
	_build_landmarks(landmarks_data.get("landmarks", []))
	_build_foliage(foliage_data)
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


func _build_terrain() -> void:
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
			var grass := Color(0.18, 0.25, 0.11).lerp(Color(0.32, 0.30, 0.16), h_norm * 0.60)
			var limestone := Color(0.42, 0.38, 0.31)
			var rock_blend := clampf((slope - 0.22) / 0.38, 0.0, 1.0)
			var col := grass.lerp(limestone, rock_blend)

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
	terrain_mesh_inst.material_override = ProceduralTextures.create_terrain_material()
	add_child(terrain_mesh_inst)

	var body := StaticBody3D.new()
	body.name = "ZanTerrainBody"
	body.set_meta("surface_type", "dirt")
	var col_shape := CollisionShape3D.new()
	col_shape.shape = mesh.create_trimesh_shape()
	body.add_child(col_shape)
	add_child(body)


func _build_roads() -> void:
	var mat_tarmac_main := ProceduralTextures.create_tarmac_material(true)
	var mat_tarmac_village := ProceduralTextures.create_tarmac_material(false)
	var mat_shoulder := ProceduralTextures.create_shoulder_material()

	var road_root := Node3D.new()
	road_root.name = "ZanRoads"
	add_child(road_root)

	var roads_list: Array = roads_data.get("roads", [])
	for r in roads_list:
		var pts_raw: Array = r.get("points", [])
		if pts_raw.size() < 2:
			continue
		var width := float(r.get("width", 5.6))
		var is_ss1 := bool(r.get("is_ss1", false))
		var hw := width * 0.5
		var road_y_off := 0.20 if is_ss1 else 0.16  # priority lift eliminates junction Z-fighting & terrain poke-through

		var pts: Array[Vector3] = []
		var pts2: Array[Vector2] = []
		for p in pts_raw:
			var v := Vector3(float(p[0]), float(p[1]) + road_y_off, float(p[2]))
			pts.append(v)
			pts2.append(Vector2(v.x, v.z))
		all_roads_xz.append({"pts": pts2, "is_ss1": is_ss1, "width": width})

		var st_tarmac := SurfaceTool.new()
		st_tarmac.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_sh := SurfaceTool.new()
		st_sh.begin(Mesh.PRIMITIVE_TRIANGLES)

		var v_acc := 0.0
		var sh_w := 1.65
		var skirt_drop := 1.65

		for i in range(pts.size()):
			var p := pts[i]
			var prv := pts[maxi(0, i - 1)]
			var nxt := pts[mini(pts.size() - 1, i + 1)]
			var tan_v := Vector3(nxt.x - prv.x, 0.0, nxt.z - prv.z)
			if tan_v.length_squared() < 0.001:
				tan_v = Vector3(1, 0, 0)
			else:
				tan_v = tan_v.normalized()
			var right := Vector3(-tan_v.z, 0.0, tan_v.x)  # right perpendicular in XZ
			if i > 0:
				v_acc += Vector2(p.x - prv.x, p.z - prv.z).length() / 10.0

			# Tarmac ribbon vertices (subtle crown +0.02m in center)
			st_tarmac.set_uv(Vector2(0.0, v_acc))
			st_tarmac.add_vertex(p - right * hw)
			st_tarmac.set_uv(Vector2(1.0, v_acc))
			st_tarmac.add_vertex(p + right * hw)

			# Dusty shoulder + embankment skirt on both sides
			var l_in := p - right * (hw - 0.05) - Vector3(0, 0.02, 0)
			var l_out := p - right * (hw + sh_w) - Vector3(0, 0.14, 0)
			var l_sk := p - right * (hw + sh_w + 0.65) - Vector3(0, skirt_drop, 0)
			var r_in := p + right * (hw - 0.05) - Vector3(0, 0.02, 0)
			var r_out := p + right * (hw + sh_w) - Vector3(0, 0.14, 0)
			var r_sk := p + right * (hw + sh_w + 0.65) - Vector3(0, skirt_drop, 0)

			st_sh.set_uv(Vector2(0.0, v_acc)); st_sh.add_vertex(l_sk)
			st_sh.set_uv(Vector2(0.3, v_acc)); st_sh.add_vertex(l_out)
			st_sh.set_uv(Vector2(1.0, v_acc)); st_sh.add_vertex(l_in)
			st_sh.set_uv(Vector2(1.0, v_acc)); st_sh.add_vertex(r_in)
			st_sh.set_uv(Vector2(0.3, v_acc)); st_sh.add_vertex(r_out)
			st_sh.set_uv(Vector2(0.0, v_acc)); st_sh.add_vertex(r_sk)

		# Connect triangle strips (CW viewed from above -> +Y upward normal)
		# Note: b->b+1 goes +right, b->b+2 goes +forward; CW from above is (b, b+2, b+3) and (b, b+3, b+1)
		for i in range(pts.size() - 1):
			var b := i * 2
			st_tarmac.add_index(b); st_tarmac.add_index(b + 2); st_tarmac.add_index(b + 3)
			st_tarmac.add_index(b); st_tarmac.add_index(b + 3); st_tarmac.add_index(b + 1)

			var s := i * 6
			# Left skirt + shoulder
			for k in [0, 1]:
				st_sh.add_index(s + k); st_sh.add_index(s + k + 6); st_sh.add_index(s + k + 7)
				st_sh.add_index(s + k); st_sh.add_index(s + k + 7); st_sh.add_index(s + k + 1)
			# Right shoulder + skirt
			for k in [3, 4]:
				st_sh.add_index(s + k); st_sh.add_index(s + k + 6); st_sh.add_index(s + k + 7)
				st_sh.add_index(s + k); st_sh.add_index(s + k + 7); st_sh.add_index(s + k + 1)

		st_tarmac.generate_normals()
		var t_mesh := st_tarmac.commit()
		var t_inst := MeshInstance3D.new()
		t_inst.mesh = t_mesh
		t_inst.material_override = mat_tarmac_main if (is_ss1 or r.get("highway") == "secondary") else mat_tarmac_village
		road_root.add_child(t_inst)

		var t_body := StaticBody3D.new()
		t_body.set_meta("surface_type", "tarmac")
		var t_col := CollisionShape3D.new()
		t_col.shape = t_mesh.create_trimesh_shape()
		t_body.add_child(t_col)
		road_root.add_child(t_body)

		st_sh.generate_normals()
		var sh_mesh := st_sh.commit()
		var sh_inst := MeshInstance3D.new()
		sh_inst.mesh = sh_mesh
		sh_inst.material_override = mat_shoulder
		road_root.add_child(sh_inst)

		var sh_body := StaticBody3D.new()
		sh_body.set_meta("surface_type", "shoulder")
		var sh_col := CollisionShape3D.new()
		sh_col.shape = sh_mesh.create_trimesh_shape()
		sh_body.add_child(sh_col)
		road_root.add_child(sh_body)

	# Build galvanized W-beam guardrails along steep SS1 mountain drop-offs
	_build_guardrails(road_root, roads_data["ss1"].get("guardrails", []))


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

	for run in runs:
		for i in range(run.size() - 1):
			var a := Vector3(float(run[i][0]), float(run[i][1]), float(run[i][2]))
			var b := Vector3(float(run[i + 1][0]), float(run[i + 1][1]), float(run[i + 1][2]))
			var seg := b - a
			var len_m := seg.length()
			if len_m < 0.5:
				continue
			var mid := (a + b) * 0.5
			var beam := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.18, 0.34, len_m + 0.14)
			beam.mesh = bm
			beam.material_override = mat_steel
			beam.position = mid + Vector3(0.0, 0.62, 0.0)
			parent.add_child(beam)
			beam.look_at(b + Vector3(0.0, 0.62, 0.0), Vector3.UP)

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
			var post := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.10, 0.90, 0.10)
			post.mesh = pm
			post.material_override = mat_post
			post.position = a + Vector3(0.0, 0.38, 0.0)
			parent.add_child(post)

			var refl := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(0.13, 0.12, 0.13)
			refl.mesh = rm
			refl.material_override = mat_refl
			refl.position = a + Vector3(0.0, 0.80, 0.0)
			parent.add_child(refl)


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
			cone.position = Vector3(nx + cos(off_a) * 3.8, ny + 0.34, nz + sin(off_a) * 3.8)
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


func _build_buildings(buildings: Array) -> void:
	var root := Node3D.new()
	root.name = "ZanOSMBuildings"
	add_child(root)

	var stone_mats: Array[StandardMaterial3D] = []
	for s in range(4):
		stone_mats.append(ProceduralTextures.create_limestone_wall_material(s))
	var roof_terra := ProceduralTextures.create_terracotta_material()
	var roof_flat := StandardMaterial3D.new()
	roof_flat.albedo_color = Color(0.76, 0.73, 0.68)
	roof_flat.roughness = 0.9

	for b in buildings:
		var poly: Array = b.get("polygon", [])
		if poly.size() < 3:
			continue
		var gy := float(b["ground_y"])
		var h := float(b["height"])
		var shade := int(b.get("stone_shade", 0))
		var is_terra := (str(b.get("roof_type", "terracotta_hip")) == "terracotta_hip")

		var pts2: Array[Vector2] = []
		var cx := 0.0
		var cz := 0.0
		for p in poly:
			var v2 := Vector2(float(p[0]), float(p[1]))
			pts2.append(v2)
			cx += v2.x
			cz += v2.y
		cx /= pts2.size()
		cz /= pts2.size()

		# Extrude wall perimeter
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(pts2.size()):
			var a := pts2[i]
			var b2 := pts2[(i + 1) % pts2.size()]
			var p0 := Vector3(a.x, gy, a.y)
			var p1 := Vector3(b2.x, gy, b2.y)
			var p2 := Vector3(b2.x, gy + h, b2.y)
			var p3 := Vector3(a.x, gy + h, a.y)
			st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
			st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)
		st.generate_normals()
		var wall_mesh := st.commit()
		var wall_inst := MeshInstance3D.new()
		wall_inst.mesh = wall_mesh
		var wm := stone_mats[shade % stone_mats.size()].duplicate() as StandardMaterial3D
		wm.cull_mode = BaseMaterial3D.CULL_DISABLED
		wall_inst.material_override = wm
		root.add_child(wall_inst)

		# Simple collision body
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = wall_mesh.create_trimesh_shape()
		sb.add_child(cs)
		root.add_child(sb)

		# Roof (Lebanese pitched terracotta pyramid-hip OR flat concrete parapet)
		var st_r := SurfaceTool.new()
		st_r.begin(Mesh.PRIMITIVE_TRIANGLES)
		var peak_y := gy + h + (2.4 if is_terra else 0.15)
		var center_v := Vector3(cx, peak_y, cz)
		for i in range(pts2.size()):
			var a := pts2[i]
			var b2 := pts2[(i + 1) % pts2.size()]
			var ea := Vector3(a.x, gy + h, a.y)
			var eb := Vector3(b2.x, gy + h, b2.y)
			if is_terra:
				# Slight roof overhang
				ea = Vector3(cx + (a.x - cx) * 1.08, gy + h - 0.12, cz + (a.y - cz) * 1.08)
				eb = Vector3(cx + (b2.x - cx) * 1.08, gy + h - 0.12, cz + (b2.y - cz) * 1.08)
			st_r.set_uv(Vector2(0, 0)); st_r.add_vertex(ea)
			st_r.set_uv(Vector2(1, 0)); st_r.add_vertex(eb)
			st_r.set_uv(Vector2(0.5, 1)); st_r.add_vertex(center_v)
		st_r.generate_normals()
		var r_inst := MeshInstance3D.new()
		r_inst.mesh = st_r.commit()
		var rm := (roof_terra if is_terra else roof_flat).duplicate() as StandardMaterial3D
		rm.cull_mode = BaseMaterial3D.CULL_DISABLED
		r_inst.material_override = rm
		root.add_child(r_inst)


func _build_landmarks(landmarks: Array) -> void:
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
	mat_oak_leaf.albedo_color = Color(0.09, 0.21, 0.08)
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
			for puff in [
				[Vector3(0, 6.8, 0), 4.8],
				[Vector3(-3.0, 5.9, 1.8), 3.4],
				[Vector3(3.1, 6.0, -1.6), 3.6],
				[Vector3(1.8, 5.7, 2.8), 3.1],
				[Vector3(-2.4, 6.2, -2.5), 3.2],
				[Vector3(0.4, 8.6, 0.2), 3.1],
			]:
				var sp := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = puff[1]; sm.height = puff[1] * 1.45
				sp.mesh = sm; sp.material_override = mat_oak_leaf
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

	var mat_olive := StandardMaterial3D.new()
	mat_olive.albedo_color = Color(0.18, 0.27, 0.15)  # silvery Batroun olive foliage
	mat_olive.roughness = 0.88

	var mat_oak := StandardMaterial3D.new()
	mat_oak.albedo_color = Color(0.10, 0.22, 0.09)
	mat_oak.roughness = 0.88

	var mat_cypress := StandardMaterial3D.new()
	mat_cypress.albedo_color = Color(0.06, 0.16, 0.08)
	mat_cypress.roughness = 0.90

	var mat_bush := StandardMaterial3D.new()
	mat_bush.albedo_color = Color(0.18, 0.24, 0.11)
	mat_bush.roughness = 0.92

	_spawn_tree_multimesh(root, "OliveTrees", data.get("olive", []), 2.8, 0.26, 2.5, 2.2, mat_bark, mat_olive)
	_spawn_tree_multimesh(root, "OakTrees", data.get("oak", []), 3.4, 0.34, 3.0, 2.9, mat_bark, mat_oak)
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

	# Canopy MultiMesh — organic 3-lobe cluster for olive/oak, tapered spire for cypress
	var mm_c := MultiMesh.new()
	mm_c.transform_format = MultiMesh.TRANSFORM_3D
	mm_c.instance_count = count
	if canopy_h > canopy_r * 3.0:
		# Mediterranean Cypress spire
		var sp := SphereMesh.new()
		sp.radius = canopy_r
		sp.height = canopy_h
		sp.radial_segments = 8
		sp.rings = 5
		mm_c.mesh = sp
	else:
		var st_c := SurfaceTool.new()
		var lobes := [
			[Vector3(0.0, 0.0, 0.0), canopy_r * 0.92, canopy_h * 0.88],
			[Vector3(canopy_r * 0.45, -canopy_h * 0.10, canopy_r * 0.25), canopy_r * 0.72, canopy_h * 0.72],
			[Vector3(-canopy_r * 0.42, -canopy_h * 0.06, -canopy_r * 0.28), canopy_r * 0.76, canopy_h * 0.76],
		]
		var first_lobe := true
		for lobe in lobes:
			var lmesh := SphereMesh.new()
			lmesh.radius = lobe[1]
			lmesh.height = lobe[2]
			lmesh.radial_segments = 7
			lmesh.rings = 4
			var xf_l := Transform3D(Basis.IDENTITY, lobe[0])
			if first_lobe:
				st_c.create_from(lmesh, 0)
				first_lobe = false
			else:
				st_c.append_from(lmesh, 0, xf_l)
		st_c.generate_normals()
		mm_c.mesh = st_c.commit()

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
