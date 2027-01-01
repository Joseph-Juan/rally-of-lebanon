class_name LancerEvoVisual
extends RefCounted

## Loads and rigs the real 3D Mitsubishi Lancer Evolution GLB (assets/cars/lancer_evo.glb)
## with:
##  - Exact real-world scale (4.32m long), front facing Godot -Z
##  - 4 articulated WheelPivot_i -> WheelSpin_i rigs directly inside the wheel arches
##    (calipers steer & compress without spinning; rims, tires & rotors steer, spin & compress)
##  - Working headlight SpotLight3D beams + dynamic brake-light emission + anti-lag flame
## Falls back cleanly to Evo8MeshBuilder if the GLB is missing.

const MODEL_PATH := "res://assets/cars/lancer_evo.glb"


static func build(parent: Node3D) -> Dictionary:
	if not ResourceLoader.exists(MODEL_PATH):
		push_warning("LancerEvoVisual: %s not found, falling back to procedural Evo8MeshBuilder." % MODEL_PATH)
		return Evo8MeshBuilder.build_evo8(parent)

	var ps := load(MODEL_PATH) as PackedScene
	if ps == null:
		return Evo8MeshBuilder.build_evo8(parent)

	var root_holder := Node3D.new()
	root_holder.name = "LancerEvoVisual"
	parent.add_child(root_holder)

	var glb := ps.instantiate() as Node3D
	# Raw GLB has Sketchfab scale 0.01 (so * 100 = meters) and front facing +Z (so rotate Y 180 -> -Z forward).
	# Total raw AABB min.y = -0.000226 -> after *100 = -0.023m; lift +0.023m so tires rest cleanly on y = 0.
	glb.position = Vector3(0.0, 0.023, 0.0)
	glb.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	glb.scale = Vector3(100.0, 100.0, 100.0)
	root_holder.add_child(glb)

	var rn := glb.find_child("RootNode", true, false) as Node3D
	var brake_mats: Array[StandardMaterial3D] = []
	var head_mats: Array[StandardMaterial3D] = []

	# Tune body materials slightly so paint gleams richly under Mediterranean sun without harsh blowout
	_enhance_materials(glb, brake_mats, head_mats)

	# Build 4 articulated wheel pivots in car-local space: [FL, FR, RL, RR]
	# Note: in RootNode local coords (front = +Z), FL is x=+0.869, z=+1.265.
	# After rotating glb 180 deg around Y, those become car-local x=-0.869, z=-1.265, etc.
	var wheel_specs := [
		{
			"name": "FL",
			"hub_pos": Vector3(-0.869, 0.316, -1.265),
			"caliper": ["evo_6_LOD_A_BRAKE_CALIPER_FRONT_LEFT_mm_misc"],
			"spin": ["evo_6_LOD_A_ROTOR_mm_rotor", "evo_6_LOD_A_TYRE_mm_tyre", "evo_6_LOD_A_WHEEL_mm"],
		},
		{
			"name": "FR",
			"hub_pos": Vector3(0.869, 0.316, -1.265),
			"caliper": ["evo_6_LOD_A_BRAKE_CALIPER_FRONT_RIGHT_mm_misc"],
			"spin": ["LOD_A_ROTOR_mm_rotor", "LOD_A_TYRE_mm_tyre", "LOD_A_WHEEL_mm"],
		},
		{
			"name": "RL",
			"hub_pos": Vector3(-0.869, 0.316, 1.228),
			"caliper": ["evo_6_LOD_A_BRAKE_CALIPER_REAR_LEFT_mm_misc"],
			"spin": ["LOD_A_ROTOR_mm_rotor1", "LOD_A_TYRE_mm_tyre2", "LOD_A_WHEEL_mm1"],
		},
		{
			"name": "RR",
			"hub_pos": Vector3(0.869, 0.316, 1.228),
			"caliper": ["evo_6_LOD_A_BRAKE_CALIPER_REAR_RIGHT_mm_misc"],
			"spin": ["LOD_A_ROTOR_mm_rotor2", "LOD_A_TYRE_mm_tyre1", "LOD_A_WHEEL_mm2"],
		},
	]

	var wheel_pivots: Array[Node3D] = []
	var wheel_spinners: Array[Node3D] = []
	var wheel_rest_positions: Array[Vector3] = []

	for i in range(wheel_specs.size()):
		var ws: Dictionary = wheel_specs[i]
		var hub: Vector3 = ws["hub_pos"]
		var piv := Node3D.new()
		piv.name = "WheelPivot_%s" % ws["name"]
		piv.position = hub
		root_holder.add_child(piv)

		var spn := Node3D.new()
		spn.name = "WheelSpin_%s" % ws["name"]
		piv.add_child(spn)

		if rn != null:
			for cname in ws["caliper"]:
				var n := rn.get_node_or_null(NodePath(cname)) as Node3D
				if n:
					_reparent_into_hub(n, piv, rn)
			for sname in ws["spin"]:
				var n := rn.get_node_or_null(NodePath(sname)) as Node3D
				if n:
					_reparent_into_hub(n, spn, rn)

		wheel_pivots.append(piv)
		wheel_spinners.append(spn)
		wheel_rest_positions.append(hub)

	# The articulated parts have now left the static body hierarchy.
	_batch_body_shadow(glb)

	# Working Headlight SpotLight3D beams (front = -Z)
	var head_spots: Array[SpotLight3D] = []
	for sx in [-0.56, 0.56]:
		var spot := SpotLight3D.new()
		spot.position = Vector3(sx, 0.62, -2.02)
		spot.light_color = Color(1.0, 0.96, 0.86)
		spot.light_energy = 1.0
		spot.spot_range = 70.0
		spot.spot_angle = 34.0
		spot.spot_attenuation = 1.2
		root_holder.add_child(spot)
		head_spots.append(spot)

	# Subtle anti-lag exhaust flame flash at real rear muffler position
	# (raw exhaust center x=0.472, y=0.309, z=-1.829 -> after 180 deg Y: x=-0.472, z=+2.12)
	var flame := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.095
	sp.height = 0.24
	flame.mesh = sp
	var mat_flame := StandardMaterial3D.new()
	mat_flame.albedo_color = Color(1.0, 0.65, 0.2)
	mat_flame.emission_enabled = true
	mat_flame.emission = Color(1.0, 0.55, 0.1)
	mat_flame.emission_energy_multiplier = 5.5
	flame.material_override = mat_flame
	flame.position = Vector3(-0.472, 0.31, 2.22)
	flame.visible = false
	root_holder.add_child(flame)

	return {
		"body": root_holder,
		"wheel_pivots": wheel_pivots,
		"wheel_spinners": wheel_spinners,
		"wheel_rest_positions": wheel_rest_positions,
		"brake_mats": brake_mats,
		"head_mats": head_mats,
		"head_spots": head_spots,
		"exhaust_flame": flame,
		"is_glb_model": true,
	}


## One shadow-only draw for the rigid, opaque, double-sided body panels.
## Keep the original faces and visible materials. Glass, cutouts and
## moving wheels continue to use their own shadow passes.
static func _batch_body_shadow(glb: Node3D) -> void:
	var parts: Array[MeshInstance3D] = []
	var faces := PackedVector3Array()
	var to_body := glb.global_transform.affine_inverse()
	for node in glb.find_children("*", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		if not part.mesh or part.mesh.get_surface_count() != 1 or not part.is_visible_in_tree():
			continue
		var mat := part.get_active_material(0) as StandardMaterial3D
		if not mat or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.cull_mode != BaseMaterial3D.CULL_DISABLED:
			continue
		var triangles := part.mesh.get_faces()
		if triangles.is_empty():
			continue
		faces.append_array((to_body * part.global_transform) * triangles)
		parts.append(part)
	if parts.size() < 2:
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	var batch := ArrayMesh.new()
	batch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var caster := MeshInstance3D.new()
	caster.name = "BodyShadow"
	caster.mesh = batch
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	caster.material_override = shadow_mat
	glb.add_child(caster)
	for part in parts:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _reparent_into_hub(node: Node3D, new_parent: Node3D, _rn: Node3D) -> void:
	# Preserve the node's exact local orientation & scale from the GLB (accounting for 180 deg Y flip of glb!)
	var orig_rot := node.rotation
	var orig_scale := node.scale
	node.get_parent().remove_child(node)
	new_parent.add_child(node)
	node.position = Vector3.ZERO
	# Inside root_holder (car space), glb was rotated 180 deg around Y, so shift child yaw by PI
	node.rotation = Vector3(orig_rot.x, orig_rot.y + PI, orig_rot.z)
	node.scale = orig_scale


static func _enhance_materials(n: Node, brake_mats: Array[StandardMaterial3D], head_mats: Array[StandardMaterial3D]) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var low := String(mi.name).to_lower()
		var mesh := mi.mesh
		if mesh:
			for s in range(mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat == null:
					continue
				if mat is StandardMaterial3D:
					var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					if low.contains("brakes_"):
						sm.emission_enabled = true
						sm.emission = Color(1.0, 0.08, 0.06)
						sm.emission_energy_multiplier = 0.35
						brake_mats.append(sm)
						mi.set_surface_override_material(s, sm)
					elif low.contains("headlight_lens") and not low.contains("windows"):
						sm.emission_enabled = true
						sm.emission = Color(1.0, 0.96, 0.85)
						sm.emission_energy_multiplier = 0.9
						head_mats.append(sm)
						mi.set_surface_override_material(s, sm)
					elif sm.albedo_color.a < 0.95:
						sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						mi.set_surface_override_material(s, sm)
	for c in n.get_children():
		_enhance_materials(c, brake_mats, head_mats)
