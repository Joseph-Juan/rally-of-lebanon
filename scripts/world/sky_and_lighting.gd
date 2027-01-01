class_name SkyAndLighting
extends Node3D

## Mediterranean Time-of-Day lighting presets:
##   0: Batroun Morning (crisp warm daylight)
##   1: Golden Sunset (iconic warm Rally of Lebanon evening vibe!)
##   2: Night Stage (cool moonlight + car headlights!)

const PRESET_NAMES := ["Batroun Morning", "Golden Sunset", "Night Stage"]

var preset_index: int = 0
var world_env: WorldEnvironment
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var _headlight_callback: Callable


func _ready() -> void:
	world_env = WorldEnvironment.new()
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 160.0
	add_child(sun)

	apply_preset(0)


func set_headlight_callback(cb: Callable) -> void:
	_headlight_callback = cb
	apply_preset(preset_index)


func cycle_preset() -> String:
	preset_index = (preset_index + 1) % PRESET_NAMES.size()
	apply_preset(preset_index)
	return PRESET_NAMES[preset_index]


func apply_quality(quality_level: int) -> void:
	if quality_level == GameManager.Quality.LOW:
		sun.shadow_enabled = false
		env.fog_density = 0.00055
	elif quality_level == GameManager.Quality.MEDIUM or quality_level == GameManager.Quality.BALANCED:
		sun.shadow_enabled = true
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 75.0 if quality_level == GameManager.Quality.MEDIUM else 110.0
		env.fog_density = 0.00065
	else:
		sun.shadow_enabled = true
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 180.0
		env.fog_density = 0.00072


func apply_preset(idx: int) -> void:
	preset_index = idx % PRESET_NAMES.size()
	var hl_strength := 0.8
	if preset_index == 0:
		# Crisp Mediterranean Morning (balanced contrast, non-blown-out!)
		sun.rotation_degrees = Vector3(-40.0, 36.0, 0.0)
		sun.light_color = Color(1.0, 0.94, 0.84)
		sun.light_energy = 0.61
		sky_mat.sky_top_color = Color(0.14, 0.36, 0.72)
		sky_mat.sky_horizon_color = Color(0.58, 0.74, 0.88)
		sky_mat.ground_bottom_color = Color(0.22, 0.21, 0.16)
		sky_mat.ground_horizon_color = Color(0.52, 0.58, 0.56)
		env.ambient_light_energy = 0.30
		env.fog_light_color = Color(0.64, 0.76, 0.86)
		env.fog_density = 0.00048
		env.tonemap_exposure = 0.78
		hl_strength = 0.5
	elif preset_index == 1:
		# Golden Sunset over the Mediterranean
		sun.rotation_degrees = Vector3(-16.0, -72.0, 0.0)
		sun.light_color = Color(1.0, 0.78, 0.56)
		sun.light_energy = 0.72
		sky_mat.sky_top_color = Color(0.12, 0.20, 0.44)
		sky_mat.sky_horizon_color = Color(0.83, 0.61, 0.46)
		sky_mat.ground_bottom_color = Color(0.14, 0.10, 0.08)
		sky_mat.ground_horizon_color = Color(0.58, 0.34, 0.20)
		env.ambient_light_energy = 0.26
		env.fog_light_color = Color(0.64, 0.56, 0.54)
		env.fog_density = 0.00105
		env.tonemap_exposure = 0.82
		hl_strength = 3.2
	else:
		# Night Stage (Rally of Lebanon night specials!)
		sun.rotation_degrees = Vector3(-48.0, 125.0, 0.0)
		sun.light_color = Color(0.45, 0.58, 0.86)
		sun.light_energy = 0.32
		sky_mat.sky_top_color = Color(0.02, 0.04, 0.09)
		sky_mat.sky_horizon_color = Color(0.08, 0.12, 0.20)
		sky_mat.ground_bottom_color = Color(0.02, 0.02, 0.03)
		sky_mat.ground_horizon_color = Color(0.05, 0.07, 0.12)
		env.ambient_light_energy = 0.24
		env.fog_light_color = Color(0.06, 0.09, 0.15)
		env.fog_density = 0.00095
		env.tonemap_exposure = 1.25
		hl_strength = 7.5

	if _headlight_callback.is_valid():
		_headlight_callback.call(hl_strength)
