class_name Evo8MeshBuilder
extends RefCounted

## Procedural sculpted Mitsubishi Lancer Evolution VIII (Group N4 Rally Spec)
## Oriented with front facing Godot -Z, up +Y, right +X.
## Features: widebody fenders, aggressive bumper w/ visible FMIC core,
## signature Evo 8 hood extractor vent, roof scoop, tall rear wing,
## Enkei-style multi-spoke wheels with red Brembo calipers, livery & #8 plate.

static func build_evo8(parent: Node3D) -> Dictionary:
	var body_root := Node3D.new()
	body_root.name = "Evo8Visual"
	parent.add_child(body_root)

	# Materials
	var mat_paint := StandardMaterial3D.new()
	mat_paint.albedo_color = Color(0.79, 0.80, 0.82)  # Rally Championship Pearl White (shaded cleanly!)
	mat_paint.metallic = 0.32
	mat_paint.roughness = 0.26
	mat_paint.clearcoat_enabled = true
	mat_paint.clearcoat = 0.55
	mat_paint.clearcoat_roughness = 0.18

	var mat_red := StandardMaterial3D.new()
	mat_red.albedo_color = Color(0.78, 0.09, 0.11)  # Iconic Mitsubishi Rally Red
	mat_red.metallic = 0.2
	mat_red.roughness = 0.28
	mat_red.clearcoat_enabled = true
	mat_red.clearcoat = 0.55

	var mat_dark := StandardMaterial3D.new()
	mat_dark.albedo_color = Color(0.08, 0.09, 0.11)
	mat_dark.metallic = 0.25
	mat_dark.roughness = 0.55

	var mat_carbon := StandardMaterial3D.new()
	mat_carbon.albedo_color = Color(0.11, 0.12, 0.14)
	mat_carbon.metallic = 0.35
	mat_carbon.roughness = 0.34

	var mat_glass := StandardMaterial3D.new()
	mat_glass.albedo_color = Color(0.05, 0.09, 0.14, 0.94)
	mat_glass.metallic = 0.78
	mat_glass.roughness = 0.12

	var mat_intercooler := StandardMaterial3D.new()
	mat_intercooler.albedo_color = Color(0.68, 0.73, 0.78)
	mat_intercooler.metallic = 0.88
	mat_intercooler.roughness = 0.30

	var mat_headlight := StandardMaterial3D.new()
	mat_headlight.albedo_color = Color(1.0, 0.97, 0.88)
	mat_headlight.emission_enabled = true
	mat_headlight.emission = Color(1.0, 0.95, 0.80)
	mat_headlight.emission_energy_multiplier = 1.4

	var mat_tail := StandardMaterial3D.new()
	mat_tail.albedo_color = Color(0.55, 0.04, 0.05)
	mat_tail.emission_enabled = true
	mat_tail.emission = Color(0.95, 0.08, 0.08)
	mat_tail.emission_energy_multiplier = 0.8

	var mat_exhaust := StandardMaterial3D.new()
	mat_exhaust.albedo_color = Color(0.58, 0.56, 0.54)
	mat_exhaust.metallic = 0.95
	mat_exhaust.roughness = 0.24

	var mat_plate := _create_door_plate_material(8)

	# --- Sculpted Lower Sedan Hull (wedge profile via ArrayMesh) ---
	_add_box(body_root, "ChassisFloor", Vector3(1.74, 0.20, 4.30), Vector3(0.0, 0.39, 0.0), mat_dark)
	_add_box(body_root, "MainBodyLower", Vector3(1.80, 0.44, 4.28), Vector3(0.0, 0.63, 0.0), mat_paint)

	# Sculpted sloped hood
	var hood := _add_box(body_root, "Hood", Vector3(1.66, 0.14, 1.40), Vector3(0.0, 0.86, -1.42), mat_paint)
	hood.rotation_degrees.x = 6.5

	# Signature Evo VIII hood heat extractor vent (dark recessed scoop + slats)
	var vent := _add_box(body_root, "HoodExtractorVent", Vector3(0.76, 0.06, 0.42), Vector3(0.0, 0.94, -1.36), mat_carbon)
	vent.rotation_degrees.x = 6.5
	_add_box(body_root, "HoodVentMesh", Vector3(0.66, 0.04, 0.34), Vector3(0.0, 0.945, -1.36), mat_dark).rotation_degrees.x = 6.5

	# Widebody fender flares (front & rear)
	for sx in [-1.0, 1.0]:
		_add_box(body_root, "FrontFender", Vector3(0.14, 0.38, 1.06), Vector3(sx * 0.89, 0.62, -1.32), mat_paint)
		_add_box(body_root, "RearFender", Vector3(0.14, 0.40, 1.12), Vector3(sx * 0.89, 0.65, 1.30), mat_paint)
		_add_box(body_root, "SideSkirt", Vector3(0.12, 0.13, 1.72), Vector3(sx * 0.89, 0.35, 0.0), mat_red)
		_add_box(body_root, "SideStripe", Vector3(0.018, 0.11, 3.62), Vector3(sx * 0.903, 0.49, 0.06), mat_red)
		_add_box(body_root, "SideStripeThin", Vector3(0.019, 0.032, 3.28), Vector3(sx * 0.904, 0.56, 0.16), mat_dark)
		# Door number plate (#8) mounted cleanly above lower stripe, proud of door skin
		var plate := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.52, 0.38)
		plate.mesh = qm
		plate.material_override = mat_plate
		plate.position = Vector3(sx * 0.922, 0.72, -0.02)
		plate.rotation_degrees.y = 90.0 * sx
		body_root.add_child(plate)

		# Side mirrors
		_add_box(body_root, "MirrorStalk", Vector3(0.14, 0.05, 0.06), Vector3(sx * 0.86, 0.98, -0.66), mat_dark)
		_add_box(body_root, "MirrorCap", Vector3(0.16, 0.10, 0.12), Vector3(sx * 0.95, 1.00, -0.64), mat_paint)

		# Mudflaps (iconic rally touch!)
		_add_box(body_root, "MudflapFront", Vector3(0.28, 0.24, 0.03), Vector3(sx * 0.78, 0.28, -0.84), mat_red)
		_add_box(body_root, "MudflapRear", Vector3(0.30, 0.26, 0.03), Vector3(sx * 0.78, 0.28, 1.76), mat_red)

	# Aggressive front bumper & recessed FMIC intercooler
	_add_box(body_root, "FrontBumper", Vector3(1.86, 0.34, 0.34), Vector3(0.0, 0.44, -2.07), mat_paint)
	_add_box(body_root, "FrontSplitter", Vector3(1.90, 0.06, 0.42), Vector3(0.0, 0.28, -2.11), mat_carbon)
	_add_box(body_root, "FrontGrilleRecess", Vector3(0.96, 0.24, 0.08), Vector3(0.0, 0.44, -2.23), mat_dark)
	_add_box(body_root, "FMICCore", Vector3(0.84, 0.19, 0.05), Vector3(0.0, 0.44, -2.255), mat_intercooler)
	# Upper Evo VIII nose triangle grille
	_add_box(body_root, "UpperGrille", Vector3(0.94, 0.13, 0.08), Vector3(0.0, 0.68, -2.16), mat_dark)
	_add_box(body_root, "MitsuCenterBar", Vector3(0.16, 0.14, 0.09), Vector3(0.0, 0.68, -2.165), mat_red)
	# Front rally fog light bezels
	for sx in [-1.0, 1.0]:
		_add_box(body_root, "BumperIntake", Vector3(0.26, 0.18, 0.08), Vector3(sx * 0.72, 0.44, -2.22), mat_dark)
		_add_box(body_root, "Headlight", Vector3(0.36, 0.11, 0.16), Vector3(sx * 0.67, 0.72, -2.10), mat_headlight)

	# --- Greenhouse / Cabin / Pillars ---
	_add_box(body_root, "CabinRoof", Vector3(1.38, 0.10, 1.48), Vector3(0.0, 1.38, 0.10), mat_paint)
	_add_box(body_root, "CabinSunstrip", Vector3(1.36, 0.04, 0.18), Vector3(0.0, 1.36, -0.60), mat_red)
	_add_box(body_root, "CabinGlassCore", Vector3(1.42, 0.44, 1.62), Vector3(0.0, 1.13, 0.12), mat_glass)

	# Sloped windshield & rear glass
	var ws := _add_box(body_root, "Windshield", Vector3(1.38, 0.56, 0.06), Vector3(0.0, 1.14, -0.78), mat_glass)
	ws.rotation_degrees.x = 50.0
	var rg := _add_box(body_root, "RearWindow", Vector3(1.36, 0.58, 0.06), Vector3(0.0, 1.14, 1.06), mat_glass)
	rg.rotation_degrees.x = -52.0

	# A/B/C pillars
	for sx in [-1.0, 1.0]:
		var pa := _add_box(body_root, "APillar", Vector3(0.08, 0.56, 0.08), Vector3(sx * 0.69, 1.14, -0.75), mat_paint)
		pa.rotation_degrees.x = 50.0
		_add_box(body_root, "BPillar", Vector3(0.06, 0.48, 0.10), Vector3(sx * 0.72, 1.14, 0.16), mat_dark)
		var pc := _add_box(body_root, "CPillar", Vector3(0.11, 0.58, 0.12), Vector3(sx * 0.68, 1.14, 1.05), mat_paint)
		pc.rotation_degrees.x = -52.0

	# Rally roof air scoop
	_add_box(body_root, "RoofScoop", Vector3(0.32, 0.11, 0.46), Vector3(0.0, 1.46, -0.22), mat_paint)
	_add_box(body_root, "RoofScoopIntake", Vector3(0.24, 0.07, 0.06), Vector3(0.0, 1.46, -0.44), mat_dark)

	# Trunk deck
	_add_box(body_root, "TrunkDeck", Vector3(1.64, 0.12, 0.90), Vector3(0.0, 0.89, 1.72), mat_paint)

	# Rear bumper, diffuser & cannon exhaust
	_add_box(body_root, "RearBumper", Vector3(1.86, 0.34, 0.34), Vector3(0.0, 0.44, 2.06), mat_paint)
	_add_box(body_root, "RearDiffuser", Vector3(1.36, 0.16, 0.14), Vector3(0.0, 0.32, 2.19), mat_carbon)
	var exhaust := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.065
	cyl.bottom_radius = 0.065
	cyl.height = 0.24
	exhaust.mesh = cyl
	exhaust.material_override = mat_exhaust
	exhaust.position = Vector3(0.54, 0.31, 2.24)
	exhaust.rotation_degrees.x = 90.0
	body_root.add_child(exhaust)

	# Rear exhaust anti-lag flame flash (hidden until triggered)
	var flame := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.11
	sp.height = 0.26
	flame.mesh = sp
	var mat_flame := StandardMaterial3D.new()
	mat_flame.albedo_color = Color(1.0, 0.65, 0.2)
	mat_flame.emission_enabled = true
	mat_flame.emission = Color(1.0, 0.55, 0.1)
	mat_flame.emission_energy_multiplier = 6.0
	flame.material_override = mat_flame
	flame.position = Vector3(0.54, 0.31, 2.38)
	flame.visible = false
	body_root.add_child(flame)

	# Tail / Brake lights
	var tail_lights: Array[MeshInstance3D] = []
	for sx in [-1.0, 1.0]:
		var tl := _add_box(body_root, "TailLight", Vector3(0.42, 0.13, 0.10), Vector3(sx * 0.64, 0.75, 2.15), mat_tail)
		tail_lights.append(tl)

	# --- Iconic Tall Evo VIII Carbon-Blade Rear Wing ---
	for sx in [-1.0, 1.0]:
		_add_box(body_root, "WingEndplate", Vector3(0.045, 0.44, 0.38), Vector3(sx * 0.72, 1.15, 1.97), mat_paint)
	_add_box(body_root, "WingBlade", Vector3(1.44, 0.045, 0.32), Vector3(0.0, 1.35, 1.98), mat_carbon)
	_add_box(body_root, "WingLip", Vector3(1.44, 0.04, 0.05), Vector3(0.0, 1.38, 2.12), mat_red)

	# --- Real Headlight SpotLights (toggled/boosted by time of day) ---
	var head_spots: Array[SpotLight3D] = []
	for sx in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.position = Vector3(sx * 0.65, 0.70, -2.20)
		spot.light_color = Color(1.0, 0.96, 0.86)
		spot.light_energy = 1.5
		spot.spot_range = 65.0
		spot.spot_angle = 32.0
		spot.spot_attenuation = 1.25
		body_root.add_child(spot)
		head_spots.append(spot)

	# --- 4 Articulated Wheel Meshes ---
	var wheels: Array[Node3D] = []
	var wheel_spinners: Array[Node3D] = []
	for i in range(4):
		var w_pivot := Node3D.new()
		w_pivot.name = "WheelPivot_%d" % i
		parent.add_child(w_pivot)

		# Fixed red Brembo caliper (doesn't spin!)
		var caliper := _add_box(w_pivot, "BremboCaliper", Vector3(0.08, 0.14, 0.10), Vector3(0.0, 0.08, 0.15), mat_red)
		caliper.position.x = -0.02 if (i % 2 == 0) else 0.02

		var w_spin := Node3D.new()
		w_spin.name = "WheelSpin_%d" % i
		w_pivot.add_child(w_spin)

		var mat_gunmetal := StandardMaterial3D.new()
		mat_gunmetal.albedo_color = Color(0.24, 0.26, 0.29)
		mat_gunmetal.metallic = 0.72
		mat_gunmetal.roughness = 0.28
		_build_single_wheel(w_spin, 0.325, 0.245, mat_dark, mat_gunmetal, mat_intercooler)
		wheels.append(w_pivot)
		wheel_spinners.append(w_spin)

	return {
		"body": body_root,
		"wheel_pivots": wheels,
		"wheel_spinners": wheel_spinners,
		"tail_mat": mat_tail,
		"head_mat": mat_headlight,
		"head_spots": head_spots,
		"exhaust_flame": flame,
	}


static func _build_single_wheel(parent: Node3D, radius: float, width: float, mat_tire: Material, mat_rim: Material, mat_rotor: Material) -> void:
	var tire := MeshInstance3D.new()
	var t_mesh := CylinderMesh.new()
	t_mesh.top_radius = radius
	t_mesh.bottom_radius = radius
	t_mesh.height = width
	t_mesh.radial_segments = 24
	tire.mesh = t_mesh
	tire.material_override = mat_tire
	tire.rotation_degrees.z = 90.0
	parent.add_child(tire)

	# White rally Enkei-style wheel face
	var rim := MeshInstance3D.new()
	var r_mesh := CylinderMesh.new()
	r_mesh.top_radius = radius * 0.67
	r_mesh.bottom_radius = radius * 0.67
	r_mesh.height = width + 0.012
	r_mesh.radial_segments = 16
	rim.mesh = r_mesh
	rim.material_override = mat_rim
	rim.rotation_degrees.z = 90.0
	parent.add_child(rim)

	# Inner brake rotor disc
	var rotor := MeshInstance3D.new()
	var d_mesh := CylinderMesh.new()
	d_mesh.top_radius = radius * 0.48
	d_mesh.bottom_radius = radius * 0.48
	d_mesh.height = width + 0.02
	d_mesh.radial_segments = 14
	rotor.mesh = d_mesh
	rotor.material_override = mat_rotor
	rotor.rotation_degrees.z = 90.0
	parent.add_child(rotor)

	# 5 crisp wheel spokes
	for s in range(5):
		var spoke := _add_box(parent, "Spoke", Vector3(width + 0.03, radius * 1.24, 0.048), Vector3.ZERO, mat_rim)
		spoke.rotation.x = s * PI / 5.0


static func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _create_door_plate_material(num: int) -> StandardMaterial3D:
	var w := 128
	var h := 96
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.96, 0.96, 0.94))
	# Red rally top banner
	for y in range(22):
		for x in range(w):
			img.set_pixel(x, y, Color(0.84, 0.11, 0.13))
	# Black border
	for x in range(w):
		for t in range(3):
			img.set_pixel(x, t, Color(0.1, 0.1, 0.1))
			img.set_pixel(x, h - 1 - t, Color(0.1, 0.1, 0.1))
	for y in range(h):
		for t in range(3):
			img.set_pixel(t, y, Color(0.1, 0.1, 0.1))
			img.set_pixel(w - 1 - t, y, Color(0.1, 0.1, 0.1))
	# Crisp thick digit "8"
	if num == 8:
		var blk := Color(0.08, 0.08, 0.09)
		_draw_ring(img, 64, 46, 17, 11, blk)
		_draw_ring(img, 64, 70, 19, 12, blk)
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.35
	return mat


static func _draw_ring(img: Image, cx: int, cy: int, r_out: float, r_in: float, col: Color) -> void:
	for y in range(max(0, cy - int(r_out) - 1), min(img.get_height(), cy + int(r_out) + 2)):
		for x in range(max(0, cx - int(r_out) - 1), min(img.get_width(), cx + int(r_out) + 2)):
			var d := Vector2(x - cx, y - cy).length()
			if d >= r_in and d <= r_out:
				img.set_pixel(x, y, col)
