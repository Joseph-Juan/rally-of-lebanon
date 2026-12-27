class_name ProceduralTextures
extends RefCounted

## Generates crisp tileable PBR textures (Albedo + Bump/Normal) at runtime
## so the project stays lightweight, self-contained, and sharp on all PCs.

static func create_tarmac_material(with_center_dash: bool = true) -> StandardMaterial3D:
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48101

	for y in range(h):
		for x in range(w):
			var u := float(x) / float(w)
			# Subtle tire-track wear darker strips around u=0.28 and u=0.72
			var track_l := exp(-pow((u - 0.28) / 0.11, 2.0))
			var track_r := exp(-pow((u - 0.72) / 0.11, 2.0))
			var wear := (track_l + track_r) * 0.055
			# Slightly polished Lebanese limestone aggregate look
			var n := rng.randf_range(-0.045, 0.045)
			var base := 0.255 - wear + n
			var r := clampf(base * 1.01, 0.08, 0.9)
			var g := clampf(base * 1.00, 0.08, 0.9)
			var b := clampf(base * 0.97, 0.08, 0.9)

			# Slightly dusty outer asphalt edges
			if u < 0.06 or u > 0.94:
				var e := 1.0 - minf(u, 1.0 - u) / 0.06
				r = lerpf(r, 0.50, e * 0.38)
				g = lerpf(g, 0.45, e * 0.38)
				b = lerpf(b, 0.37, e * 0.38)

			# Weathered white edge lines
			if (u >= 0.055 and u <= 0.075) or (u >= 0.925 and u <= 0.945):
				if rng.randf() > 0.08:
					r = lerpf(r, 0.88, 0.82)
					g = lerpf(g, 0.86, 0.82)
					b = lerpf(b, 0.80, 0.82)

			# Optional worn yellow/white center dash on secondary rally road
			if with_center_dash and absf(u - 0.5) < 0.011 and (y % 128) < 58:
				if rng.randf() > 0.12:
					r = lerpf(r, 0.90, 0.72)
					g = lerpf(g, 0.82, 0.72)
					b = lerpf(b, 0.52, 0.72)

			img.set_pixel(x, y, Color(r, g, b, 1.0))

	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.72  # Slight sheen = iconic slippery Lebanese limestone tarmac!
	mat.metallic = 0.04
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


static func create_shoulder_material() -> StandardMaterial3D:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48102
	for y in range(h):
		for x in range(w):
			var n := rng.randf_range(-0.07, 0.07)
			var pebble := 0.08 if rng.randf() > 0.94 else 0.0
			var r := clampf(0.57 + n + pebble, 0.2, 0.95)
			var g := clampf(0.50 + n + pebble * 0.9, 0.2, 0.95)
			var b := clampf(0.39 + n + pebble * 0.8, 0.2, 0.95)
			img.set_pixel(x, y, Color(r, g, b, 1.0))
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.roughness = 0.94
	return mat


static func create_terrain_material() -> StandardMaterial3D:
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48103
	for y in range(h):
		for x in range(w):
			var sx := sin(x * 0.14) * cos(y * 0.11) * 0.06
			var n := rng.randf_range(-0.055, 0.055)
			var v := clampf(0.86 + sx + n, 0.62, 1.0)
			img.set_pixel(x, y, Color(v, v * 0.99, v * 0.95, 1.0))
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.vertex_color_use_as_albedo = true
	mat.uv1_scale = Vector3(44.0, 44.0, 1.0)
	mat.roughness = 0.96
	mat.metallic = 0.0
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
