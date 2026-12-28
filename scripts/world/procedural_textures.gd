class_name ProceduralTextures
extends RefCounted

## The landscape uses CC0 ground scans. Small repeating details are generated locally.
static func _ground(texture: Texture2D, tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.albedo_color = tint
	mat.roughness = 0.92
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


static func create_tarmac_material() -> StandardMaterial3D:
	return _ground(load("res://assets/landscape/asphalt_02_diff_1k.jpg"), Color(0.69, 0.69, 0.68))


static func create_shoulder_material() -> StandardMaterial3D:
	return _ground(load("res://assets/landscape/gravelly_sand_diff_1k.jpg"), Color(0.55, 0.61, 0.65))


static func create_terrain_material() -> StandardMaterial3D:
	var mat := _ground(load("res://assets/landscape/aerial_grass_rock_diff_1k.jpg"), Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mat.uv1_scale = Vector3(72.0, 72.0, 1.0)
	return mat


static func create_limestone_wall_material(shade_idx: int = 0) -> StandardMaterial3D:
	var palettes := [
		Color(0.83, 0.78, 0.68),  # warm cream Batroun stone
		Color(0.76, 0.71, 0.61),  # aged tan limestone
		Color(0.88, 0.84, 0.76),  # pale sun-washed plaster/stone
		Color(0.72, 0.64, 0.54),  # ochre-beige village stone
	]
	var base: Color = palettes[shade_idx % palettes.size()]
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48200 + shade_idx * 17

	var course_h := 24
	for y in range(h):
		var row := int(y / course_h)
		var is_mortar_h := (y % course_h) < 2
		var offset := (row % 2) * 32
		for x in range(w):
			var is_mortar_v := ((x + offset) % 64) < 2
			var n := rng.randf_range(-0.04, 0.04)
			var col := base
			if is_mortar_h or is_mortar_v:
				col = base * 0.76
			else:
				var cell_seed := ((row * 31) + int((x + offset) / 64) * 13) % 7
				var cell_tint := (cell_seed - 3) * 0.018
				col = Color(base.r + cell_tint + n, base.g + cell_tint + n, base.b + cell_tint + n)

			# Subtle Lebanese dark-green/wood shuttered windows every tile repeat
			var wy := y % 128
			var wx := x % 128
			if wy >= 42 and wy <= 88 and wx >= 44 and wx <= 84:
				if wx >= 52 and wx <= 76 and wy >= 48 and wy <= 82:
					col = Color(0.11, 0.14, 0.18)  # window glass
				else:
					col = Color(0.24, 0.34, 0.28)  # traditional sage shutters
			img.set_pixel(x, y, col)

	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.albedo_color = Color(0.61, 0.60, 0.57)
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.18, 0.18, 0.18)
	mat.roughness = 0.88
	return mat


static func create_terracotta_material() -> StandardMaterial3D:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48301
	for y in range(h):
		for x in range(w):
			var ridge := sin(x * 0.45) * 0.06
			var seam := -0.09 if (y % 16 == 0) else 0.0
			var n := rng.randf_range(-0.03, 0.03)
			img.set_pixel(x, y, Color(
				clampf(0.68 + ridge + seam + n, 0.2, 0.9),
				clampf(0.32 + ridge * 0.6 + seam + n, 0.1, 0.8),
				clampf(0.20 + ridge * 0.4 + seam + n, 0.08, 0.7)
			))
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.roughness = 0.82
	return mat


static func create_rally_banner_material(text_top: String, text_sub: String, bg: Color = Color(0.82, 0.11, 0.13)) -> StandardMaterial3D:
	var w := 512
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(bg)
	# Crisp white top/bottom stripes + cedar-green center accent band
	for x in range(w):
		for t in range(8):
			img.set_pixel(x, t, Color(0.96, 0.96, 0.95))
			img.set_pixel(x, h - 1 - t, Color(0.96, 0.96, 0.95))
		for y in range(44, 84):
			img.set_pixel(x, y, Color(0.97, 0.97, 0.96))
	# Checkered motorsport ends
	for y in range(h):
		for x in range(48):
			var c := Color.WHITE if ((int(x / 12) + int(y / 16)) % 2 == 0) else Color(0.08, 0.08, 0.09)
			img.set_pixel(x, y, c)
			img.set_pixel(w - 1 - x, y, c)

	# Stylized Lebanese cedar emblem in middle band
	var green := Color(0.08, 0.48, 0.24)
	for y in range(48, 80):
		var half_w := int((y - 46) * 0.55)
		if y > 72:
			half_w = 4
		for x in range(256 - half_w, 256 + half_w):
			if x >= 0 and x < w:
				img.set_pixel(x, y, green)

	# Use unused params note in metadata
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.roughness = 0.45
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.set_meta("label", "%s | %s" % [text_top, text_sub])
	return mat


static func create_sign_material() -> StandardMaterial3D:
	var w := 256
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	# Classic Lebanese blue/white municipal highway sign
	img.fill(Color(0.09, 0.29, 0.58))
	for x in range(w):
		for t in range(6):
			img.set_pixel(x, t, Color.WHITE)
			img.set_pixel(x, h - 1 - t, Color.WHITE)
	for y in range(h):
		for t in range(6):
			img.set_pixel(t, y, Color.WHITE)
			img.set_pixel(w - 1 - t, y, Color.WHITE)
	# Green cedar diamond accent
	for y in range(36, 92):
		var hw := int(maxf(0.0, 26.0 - absf(y - 64.0)))
		for x in range(44 - hw, 44 + hw):
			if x >= 0 and x < w:
				img.set_pixel(x, y, Color(0.11, 0.56, 0.28))
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.roughness = 0.35
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat
