class_name RallyAudio
extends Node

## Data-driven procedural vehicle audio synthesizer.
## Reads CarAudioSpec from vehicle.spec.audio so adding new engine layouts
## (I3, I4, Boxer-4, I5, I6, V8) requires zero changes in this script.
##
## Architecture:
##  - Pre-baked 720 deg Otto-cycle excitation wavetables (O(1) runtime cost)
##    for dual Engine/Induction + Exhaust on-load/off-load layers
##  - Optional crank-synchronous recordings for the Evo
##  - Fixed-length 1D muffler waveguide ring buffer with damped reflection
##  - Trapezoidal SVF resonators (zero-delay feedback, coefficients computed
##    once per audio buffer outside the sample loop)
##  - Load-dependent tarmac rumble, tread scrub and axle-specific rubber resonances
##  - Loose-surface dirt/shoulder rumble, gravel crunch & stochastic stone pings
##  - Filtered compressor airflow, pressure release, clutch-coupled gearbox whine,
##    exhaust pressure transients, overrun burble, curb/shift thumps,
##    and camera-perspective mixing (Chase / Close Chase / Hood / Bumper)

const PREFS_PATH := "user://audio_prefs.cfg"
const VOL_GAINS := [0.0, 0.40, 0.70, 1.00]
const VOL_LABELS := ["MUTED", "40%", "70%", "100%"]
const MUFFLER_BUF_SIZE := 256
const MUFFLER_MASK := 255
const LUT_SIZE := 512
const BANK_CYCLES := 16
const CYCLE_SAMPLES := 1024
const BANK_SIZE := BANK_CYCLES * CYCLE_SAMPLES

enum VolLevel {
	MUTED = 0,
	LOW = 1,
	MEDIUM = 2,
	FULL = 3,
}

var vehicle: RallyVehicle
var camera: RallyCamera
var muted: bool = false
var last_sample: float = 0.0  # exposed for automated finite/no-clip test verification
var last_stereo := Vector2.ZERO
var persist_prefs: bool = true
var volume_level: int = VolLevel.FULL
var _last_nonzero_vol: int = VolLevel.FULL

var _player: AudioStreamPlayer
var _gen: AudioStreamGenerator
var _pb: AudioStreamGeneratorPlayback
var _control_elapsed := 0.0
var _playback_block := PackedVector2Array()

var _sample_rate: float = 44100.0
var _cached_spec: CarSpec = null
var _cached_audio_spec: CarAudioSpec = null
var _lut_ex_load := PackedFloat32Array()
var _lut_ex_coast := PackedFloat32Array()
var _lut_in_load := PackedFloat32Array()
var _bank := PackedVector4Array()
var _bank_cycle := 0
var _bank_gains := Vector4.ZERO

# Engine / drivetrain synthesis state
var _otto_phase: float = 0.0
var _svf_turbo := Vector2.ZERO
var _svf_turbo_low := Vector2.ZERO
var _turbo_flow := 0.0
var _rec_lp1: float = 0.0
var _rec_lp2: float = 0.0
var _last_flame := false
var _pop_rise := 0.0
var _cut_gain := 1.0
var _combustion := 1.0
var _combustion_target := 1.0
var _fire_index := -1
var _turbulence := 0.0
var _svf_mechanical := Vector2.ZERO
var _gear_phase: float = 0.0
var _lim_phase: float = 0.0
var _bov_phase: float = 0.0
var _bov_timer: float = 0.0
var _bov_peak_boost: float = 0.0
var _burble_env: float = 0.0
var _backfire_env: float = 0.0
var _prev_throttle: float = 0.0
var _prev_boost: float = 0.0
var _prev_cut_active: bool = false
var _smooth_load: float = 0.0
var _smooth_rpm: float = 1050.0
var _muffler_buf := PackedFloat32Array()
var _muffler_idx: int = 0
var _muffler_lp: float = 0.0

# Tire & surface synthesis state
var _front_slip := 0.0
var _rear_slip := 0.0
var _roughness: float = 0.0
var _scrub_lp: float = 0.0
var _squeal_lp_f: float = 0.0
var _squeal_lp_r: float = 0.0
var _pink_b0: float = 0.0
var _pink_b1: float = 0.0
var _pink_b2: float = 0.0
var _dirt_lp_l: float = 0.0
var _dirt_lp_r: float = 0.0
var _wind_lp_l: float = 0.0
var _wind_lp_r: float = 0.0
var _stone_env_l: float = 0.0
var _stone_env_r: float = 0.0
var _thump_env_l: float = 0.0
var _thump_env_r: float = 0.0
var _prev_comp_tick: Array[float] = [0.0, 0.0, 0.0, 0.0]

# Smoothed control envelopes
var _env_roll_hum: float = 0.0
var _env_scrub: float = 0.0
var _env_sq_f: float = 0.0
var _env_sq_r: float = 0.0
var _env_pan_l: float = 0.5
var _env_pan_r: float = 0.5
var _env_dirt_l: float = 0.0
var _env_dirt_r: float = 0.0
var _env_gravel: float = 0.0
var _env_whine: float = 0.0

# Trapezoidal SVF states (ic1eq, ic2eq) packed into Vector2 per filter
var _svf_ex := Vector2.ZERO
var _svf_boom := Vector2.ZERO
var _svf_in := Vector2.ZERO
var _svf_bov := Vector2.ZERO
var _svf_hum := Vector2.ZERO
var _svf_scrub := Vector2.ZERO
var _svf_sq_f1 := Vector2.ZERO
var _svf_sq_f2 := Vector2.ZERO
var _svf_sq_r1 := Vector2.ZERO
var _svf_sq_r2 := Vector2.ZERO
var _svf_gravel := Vector2.ZERO
var _svf_stone_l := Vector2.ZERO
var _svf_stone_r := Vector2.ZERO
var _svf_thump_l := Vector2.ZERO
var _svf_thump_r := Vector2.ZERO

# Stereo DC blocker (18 Hz)
var _dc_x_l: float = 0.0
var _dc_y_l: float = 0.0
var _dc_x_r: float = 0.0
var _dc_y_r: float = 0.0

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_muffler_buf.resize(MUFFLER_BUF_SIZE)
	_muffler_buf.fill(0.0)
	if persist_prefs:
		_load_prefs()
	_player = AudioStreamPlayer.new()
	_gen = AudioStreamGenerator.new()
	_gen.mix_rate = _sample_rate
	_gen.buffer_length = 0.08
	_player.stream = _gen
	_player.volume_db = -80.0 if muted else -9.0
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func toggle_mute() -> bool:
	if muted:
		volume_level = _last_nonzero_vol
		muted = false
	else:
		if volume_level > VolLevel.MUTED:
			_last_nonzero_vol = volume_level
		volume_level = VolLevel.MUTED
		muted = true
	if _player:
		_player.volume_db = -80.0 if muted else -9.0
	if persist_prefs:
		_save_prefs()
	return muted


func cycle_volume_level() -> String:
	# Cycle downward cleanly: 100% -> 70% -> 40% -> MUTED -> 100%
	match volume_level:
		VolLevel.FULL:
			volume_level = VolLevel.MEDIUM
		VolLevel.MEDIUM:
			volume_level = VolLevel.LOW
		VolLevel.LOW:
			volume_level = VolLevel.MUTED
		_:
			volume_level = VolLevel.FULL
	muted = (volume_level == VolLevel.MUTED)
	if not muted:
		_last_nonzero_vol = volume_level
	if _player:
		_player.volume_db = -80.0 if muted else -9.0
	if persist_prefs:
		_save_prefs()
	return get_volume_label()


func get_volume_label() -> String:
	return str(VOL_LABELS[clampi(volume_level, 0, VOL_LABELS.size() - 1)])


func _save_prefs(path := PREFS_PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "volume_level", volume_level)
	cfg.set_value("audio", "last_nonzero", _last_nonzero_vol)
	cfg.save(path)


func _load_prefs(path := PREFS_PATH) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		volume_level = clampi(int(cfg.get_value("audio", "volume_level", VolLevel.FULL)), VolLevel.MUTED, VolLevel.FULL)
		muted = (volume_level == VolLevel.MUTED)
		_last_nonzero_vol = clampi(int(cfg.get_value("audio", "last_nonzero", VolLevel.FULL)), VolLevel.LOW, VolLevel.FULL) if muted else volume_level


# Four interleaved float32 layers. Missing or damaged data leaves the original
# procedural voice intact. See tools/bake_evo_audio.py for the offline bake.
static func _load_bank(path: String) -> PackedVector4Array:
	if path.is_empty() or not FileAccess.file_exists(path):
		return PackedVector4Array()
	var data := FileAccess.get_file_as_bytes(path)
	if data.size() != BANK_SIZE * 16:
		return PackedVector4Array()
	var bank := data.to_vector4_array()
	var energy := Vector4.ZERO
	for sample in bank:
		if not sample.is_finite() or sample.length_squared() > 4.0:
			return PackedVector4Array()
		energy += sample * sample
	if energy[energy.min_axis_index()] < 0.001 * BANK_SIZE:
		return PackedVector4Array()
	return bank


static func _recording_mix(rpm: float, load_amount: float, engine: float, exhaust: float) -> Vector4:
	# Match the offline layer order: idle, revs, racing exhaust, induction.
	# Taper the recorded induction layer at high RPM so 2.5x pitch-stretching
	# does not pull broadband intake noise into a 3-6 kHz vacuum whine.
	var low: float = smoothstep(1250.0, 2750.0, rpm)
	var high: float = smoothstep(3050.0, 4950.0, rpm)
	var pipe: float = exhaust * (0.28 + 1.12 * load_amount)
	var intake_band: float = low * (1.0 - 0.72 * smoothstep(3600.0, 6200.0, rpm))
	var intake: float = engine * intake_band * (0.08 + 0.40 * load_amount)
	return Vector4(pipe * sqrt(1.0 - low), pipe * sqrt(low * (1.0 - high)),
			pipe * sqrt(high), intake)


func _ensure_tables(spec: CarSpec) -> CarAudioSpec:
	var aspec: CarAudioSpec = spec.audio if (spec != null and spec.audio != null) else CarAudioSpec.new()
	if spec != _cached_spec or aspec != _cached_audio_spec or _lut_ex_load.size() != LUT_SIZE:
		# A car switch must not carry a release hiss or a pop to the next engine.
		_bov_timer = 0.0
		_turbo_flow = 0.0
		_svf_turbo = Vector2.ZERO
		_svf_turbo_low = Vector2.ZERO
		_rec_lp1 = 0.0
		_rec_lp2 = 0.0
		_prev_boost = 0.0
		_last_flame = false
		_backfire_env = 0.0
		_burble_env = 0.0
		_pop_rise = 0.0
		_cut_gain = 1.0
		_cached_spec = spec
		_cached_audio_spec = aspec
		_bank = _load_bank(aspec.recorded_bank) if aspec.cylinder_count == 4 else PackedVector4Array()
		_bank_cycle = 0
		_bank_gains = Vector4.ZERO
		var baked: Dictionary = aspec.bake_tables(LUT_SIZE)
		_lut_ex_load = baked["exhaust_load"] as PackedFloat32Array
		_lut_ex_coast = baked["exhaust_coast"] as PackedFloat32Array
		_lut_in_load = baked["intake_load"] as PackedFloat32Array
		if _muffler_buf.size() != MUFFLER_BUF_SIZE:
			_muffler_buf.resize(MUFFLER_BUF_SIZE)
		_muffler_buf.fill(0.0)
		_muffler_lp = 0.0
	return aspec


func _svf_coeffs(freq_hz: float, q: float) -> Vector3:
	var f_clamped: float = clampf(freq_hz, 25.0, 0.42 * _sample_rate)
	var q_clamped: float = clampf(q, 0.5, 16.0)
	var g: float = tan(PI * f_clamped / _sample_rate)
	var k: float = 1.0 / q_clamped
	var a1: float = 1.0 / (1.0 + g * (g + k))
	return Vector3(g, k, a1)


func _process(delta: float) -> void:
	if _pb == null or vehicle == null:
		return
	_control_elapsed += delta
	var frames: int = _pb.get_frames_available()
	if frames <= 0:
		return
	render_frames(frames, _control_elapsed, true)
	_control_elapsed = 0.0


func render_frames(frames: int, delta: float, push_to_playback: bool = true) -> PackedVector2Array:
	var capture := PackedVector2Array()
	if frames <= 0 or vehicle == null:
		return capture
	if push_to_playback:
		_playback_block.resize(frames)
	else:
		capture.resize(frames)

	var spec: CarSpec = vehicle.spec if vehicle.spec != null else CarSpec.create_evo8_spec()
	var aspec: CarAudioSpec = _ensure_tables(spec)
	var inv_sr: float = 1.0 / _sample_rate
	var vol_gain: float = 0.0 if muted else float(VOL_GAINS[clampi(volume_level, 0, VOL_GAINS.size() - 1)])

	if vol_gain <= 0.0001:
		if push_to_playback:
			_playback_block.fill(Vector2.ZERO)
			_pb.push_buffer(_playback_block)
		last_stereo = Vector2.ZERO
		last_sample = 0.0
		return capture

	# The mixer may request several frames' worth of sound after a hitch.
	var dt_ctrl: float = frames * inv_sr
	var rpm: float = clampf(vehicle.engine_rpm, 600.0, 10500.0)
	var throttle: float = clampf(vehicle.throttle_in, 0.0, 1.0)
	var boost_bar: float = maxf(0.0, vehicle.boost_bar)
	var spd_mps: float = absf(vehicle.speed_mps)
	var spd_kmh: float = vehicle.speed_kmh
	var spd_01: float = clampf(spd_kmh / 160.0, 0.0, 1.0)
	var rpm_01: float = clampf((rpm - spec.idle_rpm) / maxf(spec.redline_rpm - spec.idle_rpm, 1000.0), 0.0, 1.0)

	# Smooth RPM & engine load across control updates
	var prev_rpm := _smooth_rpm
	var prev_load := _smooth_load
	var ctrl_a: float = 1.0 - exp(-dt_ctrl / 0.025)
	_smooth_rpm = lerpf(_smooth_rpm, rpm, ctrl_a)
	var load_raw: float = clampf(lerpf(aspec.min_load_mix, aspec.max_load_mix, throttle), 0.0, 1.0)
	if spec.max_boost_bar > 0.0:
		load_raw = clampf(load_raw + 0.14 * (boost_bar / spec.max_boost_bar), 0.0, 1.0)
	_smooth_load = lerpf(_smooth_load, load_raw, 1.0 - exp(-dt_ctrl / 0.03))

	# Blow-off valve flutter trigger on genuine throttle lift off boost;
	# snap shut when throttle re-opens so hiss never layers over launches.
	if aspec.bov_flutter_gain > 0.0 and spec.max_boost_bar > 0.0:
		if _prev_throttle >= 0.50 and throttle < 0.28 and _prev_boost > 0.35:
			_bov_timer = 0.36
			_bov_peak_boost = clampf(_prev_boost / spec.max_boost_bar, 0.35, 1.0)
			_bov_phase = 0.0
		elif throttle > 0.52 and _bov_timer > 0.0:
			_bov_timer = maxf(0.0, _bov_timer - dt_ctrl * 6.0)
	_prev_throttle = throttle
	_prev_boost = boost_bar

	# Shift / launch / TC ignition-cut tracking
	var cut_active: bool = vehicle.motor.cut_left > 0.0
	if cut_active and not _prev_cut_active:
		_thump_env_l = maxf(_thump_env_l, 0.28)
		_thump_env_r = maxf(_thump_env_r, 0.28)
		if aspec.afterfire_gain > 0.0 and rpm_01 > 0.45:
			_backfire_env = maxf(_backfire_env, 0.72 * aspec.afterfire_gain)
	_prev_cut_active = cut_active
	# The visual flame lasts several frames. Only its leading edge fires a pulse.
	var flame := vehicle.backfire_timer > 0.0
	if flame and not _last_flame:
		_backfire_env = maxf(_backfire_env, aspec.afterfire_gain * (0.45 + 0.65 * rpm_01))
	_last_flame = flame

	# Per-wheel extraction: tarmac cavity hum, rubber scrub, dual-axle squeal,
	# loose-surface dirt/shoulder rumble + gravel crunch + pebble pings, curb thumps
	var hum_target: float = 0.0
	var scrub_target: float = 0.0
	var sq_f_target: float = 0.0
	var sq_r_target: float = 0.0
	var f_slip_sum: float = 0.0
	var f_load_sum: float = 0.0
	var f_weight: float = 0.0
	var r_slip_sum: float = 0.0
	var r_load_sum: float = 0.0
	var r_weight: float = 0.0
	var work_l: float = 0.0
	var work_r: float = 0.0
	var dirt_l_target: float = 0.0
	var dirt_r_target: float = 0.0
	var gravel_target: float = 0.0
	var stone_rate_l: float = 0.0
	var stone_rate_r: float = 0.0

	var tire_count: int = mini(4, vehicle.tires.size())
	var speed_hum_gate: float = smoothstep(8.0, 110.0, spd_kmh)
	for i in tire_count:
		var tire: RallyTire = vehicle.tires[i]
		var load_n: float = tire.load_n
		var is_left: bool = (i % 2 == 0)
		var is_front: bool = (i < 2)
		var comp_now: float = vehicle.wheel_compression[i] if i < vehicle.wheel_compression.size() else 0.0
		# Suspension samples follow game time, independent of mixer block length.
		var comp_vel: float = (comp_now - _prev_comp_tick[i]) / maxf(delta, 0.001)
		_prev_comp_tick[i] = comp_now
		if load_n <= 10.0:
			continue
		if vehicle._settling <= 0.0 and comp_vel > 0.30:
			var imp: float = clampf((comp_vel - 0.30) * 0.85, 0.0, 1.0)
			if is_left:
				_thump_env_l = maxf(_thump_env_l, imp)
			else:
				_thump_env_r = maxf(_thump_env_r, imp)

		var surf: String = tire.surface
		var load_factor: float = smoothstep(140.0, 2600.0, load_n)
		var slip_mps: float = tire.scrub
		var demand: float = 0.0
		if tire.limits.x > 1.0 and tire.limits.y > 1.0:
			demand = Vector2(tire.force.x / tire.limits.x, tire.force.y / tire.limits.y).length()
		var abs_boost: float = 1.0 + 0.35 * clampf(tire.abs_relief, 0.0, 1.0)

		if surf == "tarmac":
			hum_target += 0.25 * load_factor * speed_hum_gate
			var f_len: float = tire.force.length()
			var lat_share: float = absf(tire.force.y) / maxf(f_len, 1.0) if f_len > 20.0 else 0.0
			var launch_gate: float = lerpf(0.30 + 0.70 * smoothstep(10.0, 38.0, spd_kmh), 1.0, lat_share)
			var rub: float = smoothstep(0.62, 0.90, demand) * smoothstep(0.30, 1.55, slip_mps) * load_factor * aspec.tire_scrub_gain * (1.0 + 0.28 * (1.0 - launch_gate))
			var sq: float = clampf(smoothstep(0.82, 0.97, demand) * smoothstep(1.05, 3.8, slip_mps) * load_factor * abs_boost * launch_gate, 0.0, 1.25)
			scrub_target = maxf(scrub_target, rub)
			var w_energy: float = maxf(tire.slip_power_w, 0.0) + sq * 500.0
			if is_left:
				work_l += w_energy
			else:
				work_r += w_energy
			if is_front:
				sq_f_target = maxf(sq_f_target, sq)
				if sq > 0.01:
					f_slip_sum += slip_mps * sq
					f_load_sum += (load_n / 3500.0) * sq
					f_weight += sq
			else:
				sq_r_target = maxf(sq_r_target, sq)
				if sq > 0.01:
					r_slip_sum += slip_mps * sq
					r_load_sum += (load_n / 3500.0) * sq
					r_weight += sq
		elif surf == "dirt" or surf == "shoulder":
			var loose_w: float = 1.0 if surf == "dirt" else 0.55
			var roll_d: float = loose_w * load_factor * smoothstep(4.0, 80.0, spd_kmh) * 0.5
			if is_left:
				dirt_l_target += roll_d
			else:
				dirt_r_target += roll_d
			gravel_target = maxf(gravel_target, loose_w * load_factor * smoothstep(0.8, 6.0, slip_mps))
			var p_rate := (8.0 * spd_01 + 6.0 * smoothstep(0.8, 6.0, slip_mps)) * loose_w * load_factor
			if is_left:
				stone_rate_l += p_rate
			else:
				stone_rate_r += p_rate

	# Smooth envelopes to prevent zippering or abrupt gating
	var env_a: float = 1.0 - exp(-dt_ctrl / 0.032)
	_env_roll_hum = lerpf(_env_roll_hum, hum_target, env_a)
	_env_scrub = lerpf(_env_scrub, scrub_target, env_a)
	_env_sq_f = lerpf(_env_sq_f, sq_f_target, env_a)
	_env_sq_r = lerpf(_env_sq_r, sq_r_target, env_a)
	_env_dirt_l = lerpf(_env_dirt_l, dirt_l_target, env_a)
	_env_dirt_r = lerpf(_env_dirt_r, dirt_r_target, env_a)
	_env_gravel = lerpf(_env_gravel, gravel_target, env_a)

	var total_work: float = work_l + work_r
	var pan: float = clampf(((work_r - work_l) / maxf(total_work, 1.0)) * 0.34, -0.34, 0.34) if total_work > 20.0 else 0.0
	_env_pan_l = lerpf(_env_pan_l, 0.5 - pan, env_a)
	_env_pan_r = lerpf(_env_pan_r, 0.5 + pan, env_a)

	var f_slip_mps: float = f_slip_sum / maxf(f_weight, 0.001) if f_weight > 0.001 else 0.0
	var f_load_norm: float = f_load_sum / maxf(f_weight, 0.001) if f_weight > 0.001 else 1.0
	var r_slip_mps: float = r_slip_sum / maxf(r_weight, 0.001) if r_weight > 0.001 else 0.0
	var r_load_norm: float = r_load_sum / maxf(r_weight, 0.001) if r_weight > 0.001 else 1.0

	# Gearbox whine coupled to clutch engagement, speed, and load
	var whine_target: float = 0.0
	if vehicle.current_gear != 0 and aspec.gearbox_whine_gain > 0.0:
		var gear_load: float = 0.35 + 0.65 * clampf(absf(vehicle.motor.clutch_nm) / 280.0, 0.0, 1.0)
		whine_target = aspec.gearbox_whine_gain * vehicle.motor.clutch * smoothstep(3.0, 42.0, spd_mps) * gear_load
	_env_whine = lerpf(_env_whine, whine_target, env_a)
	var gear_freq: float = clampf(spd_mps * aspec.gearbox_tooth_hz_per_mps * (1.25 if vehicle.current_gear < 0 else 1.0), 180.0, 2600.0)

	# Camera perspective mix (Chase / Close Chase / Hood / Bumper)
	var cam_mode: int = camera.mode if camera != null else 0
	var w_eng: float = aspec.engine_gain
	var w_exh: float = aspec.exhaust_gain
	var w_tire: float = 1.0
	var w_gb: float = 1.0
	var w_wind: float = 1.0
	if cam_mode == 2:
		# Hood view: richer induction/turbo/gearbox, softer tailpipe
		w_eng *= 1.32
		w_exh *= 0.80
		w_gb *= 1.45
		w_tire *= 0.90
		w_wind *= 1.15
	elif cam_mode == 3:
		# Bumper view: stronger road, tire, gravel and wind presence
		w_tire *= 1.25
		w_wind *= 1.30
		w_exh *= 0.92

	var hybrid := not _bank.is_empty()
	var gain_step := Vector4.ZERO
	if hybrid:
		var target := _recording_mix(_smooth_rpm, _smooth_load, w_eng, w_exh)
		gain_step = (target - _bank_gains) / float(frames)

	# Precompute trapezoidal SVF coefficients once per buffer
	var ex_cut: float = lerpf(aspec.exhaust_cutoff_hz.x, aspec.exhaust_cutoff_hz.y, clampf(0.18 + 0.56 * rpm_01 + 0.34 * _smooth_load, 0.0, 1.0))
	var c_ex: Vector3 = _svf_coeffs(ex_cut, aspec.exhaust_q)
	var c_boom: Vector3 = _svf_coeffs(aspec.body_boom_hz, 2.0)
	var in_freq: float = lerpf(aspec.intake_freq_hz.x, aspec.intake_freq_hz.y, rpm_01)
	var c_in: Vector3 = _svf_coeffs(in_freq, aspec.intake_q)
	var c_mechanical: Vector3 = _svf_coeffs(lerpf(1560.0, 2260.0, rpm_01), 2.2)
	var mechanical_gain: float = w_eng * (0.10 + 0.18 * rpm_01)
	var bov_prog: float = clampf(1.0 - (_bov_timer / 0.36), 0.0, 1.0) if _bov_timer > 0.0 else 0.0
	var c_bov: Vector3 = _svf_coeffs(lerpf(1860.0, 1180.0, bov_prog), 2.25)
	var c_hum: Vector3 = _svf_coeffs(215.0, 4.2)
	var c_scrub: Vector3 = _svf_coeffs(310.0 + 150.0 * clampf(_env_scrub, 0.0, 1.0), 3.2)

	# Keep the rubber resonances broad. Slip changes their brightness slowly
	# instead of sweeping an oscillator up and down with each contact sample.
	var follow := 1.0 - exp(-dt_ctrl / 0.105)
	_front_slip = lerpf(_front_slip, minf(f_slip_mps, 7.0), follow)
	_rear_slip = lerpf(_rear_slip, minf(r_slip_mps, 7.0), follow)
	var f_front := (835.0 + 25.0 * _front_slip - 32.0 * f_load_norm) * aspec.tire_squeal_pitch_scale
	var f_rear := (590.0 + 19.0 * _rear_slip - 25.0 * r_load_norm) * aspec.tire_squeal_pitch_scale
	var c_sq_f1 := _svf_coeffs(f_front, 7.1)
	var c_sq_f2 := _svf_coeffs(f_front * 1.73, 2.6)
	var c_sq_r1 := _svf_coeffs(f_rear, 7.1)
	var c_sq_r2 := _svf_coeffs(f_rear * 1.71, 2.6)
	var c_gravel: Vector3 = _svf_coeffs(680.0, 1.35)
	var c_stone: Vector3 = _svf_coeffs(1860.0, 2.2)
	var c_thump: Vector3 = _svf_coeffs(aspec.chassis_thump_hz, 2.2)

	# 1-pole LP coefficients
	var a_rough: float = 1.0 - exp(-TAU * 42.0 * inv_sr)
	var a_scrub_lp: float = 1.0 - exp(-TAU * 820.0 * inv_sr)
	var a_sq_lp: float = 1.0 - exp(-TAU * 3300.0 * inv_sr)
	var a_dirt_lp: float = 1.0 - exp(-TAU * 210.0 * inv_sr)
	var a_wind_lp: float = 1.0 - exp(-TAU * lerpf(280.0, 1180.0, spd_01) * inv_sr)
	var a_muf_lp: float = 1.0 - exp(-TAU * 1650.0 * inv_sr)
	var rec_cut_hz: float = clampf(lerpf(1150.0, 2150.0, _smooth_load) - 340.0 * smoothstep(0.62, 1.0, rpm_01), 850.0, 2400.0)
	var a_rec_lp: float = 1.0 - exp(-TAU * rec_cut_hz * inv_sr)
	var dc_r: float = exp(-TAU * 18.0 * inv_sr)

	# Waveguide delay in samples (clamped within 256-sample ring buffer)
	var muf_delay: int = clampi(int(round(aspec.muffler_delay_ms * 0.001 * _sample_rate)), 8, MUFFLER_BUF_SIZE - 2)
	var muf_fb: float = clampf(aspec.muffler_feedback, -0.55, 0.55)

	# Engine cycle frequency (720 deg Otto cycle = RPM / 120 Hz)
	var otto_inc := prev_rpm * inv_sr / 120.0
	var rpm_step := (_smooth_rpm - prev_rpm) * inv_sr / (120.0 * frames)
	var turbo_norm: float = clampf(vehicle.motor.spool, 0.0, 1.0)
	var turbo_freq: float = lerpf(aspec.turbo_freq_hz.x, aspec.turbo_freq_hz.y, turbo_norm)
	var c_turbo: Vector3 = _svf_coeffs(turbo_freq, 2.3 + turbo_norm * 1.0)
	var c_turbo_low: Vector3 = _svf_coeffs(lerpf(380.0, 740.0, turbo_norm), 1.15)
	var pressure: float = clampf(boost_bar / maxf(spec.max_boost_bar, 0.01), 0.0, 1.0)
	var air_target: float = turbo_norm * (0.2 * turbo_norm + 0.8 * pressure) * throttle
	var spool_surge: float = maxf(air_target - _turbo_flow, 0.0)
	_turbo_flow = lerpf(_turbo_flow, air_target, 1.0 - exp(-dt_ctrl / 0.075))
	var flow_shaped: float = clampf(_turbo_flow + spool_surge * 0.45, 0.0, 1.25)
	var air_gain: float = flow_shaped * aspec.turbo_whistle_gain * (2.85 if cam_mode == 2 else 2.45) if spec.max_boost_bar > 0.0 else 0.0
	var induction: float = _smooth_load * (0.18 + rpm_01 * 0.30)
	var turbulence_gain: float = 0.12 + 0.34 * _smooth_load
	var a_fire := 1.0 - exp(-inv_sr / 0.0006)
	var a_turbulence := 1.0 - exp(-TAU * 125.0 * inv_sr)
	var a_cut := 1.0 - exp(-inv_sr / 0.0018)
	var a_pop := 1.0 - exp(-inv_sr / 0.0025)
	var gear_inc: float = gear_freq * inv_sr
	var tc_or_launch_cut: bool = (vehicle.launch_held or vehicle.torque_cut > 0.25) and throttle > 0.25
	var redline_cut: bool = rpm >= (spec.redline_rpm - 115.0) and throttle > 0.35 and not cut_active
	var burble_eligible: bool = throttle < 0.08 and rpm > spec.idle_rpm + 900.0 and aspec.overrun_burble > 0.0

	var load_step := (_smooth_load - prev_load) / frames
	var stone_prob_l: float = stone_rate_l * inv_sr
	var stone_prob_r: float = stone_rate_r * inv_sr
	var decay_stone: float = exp(-inv_sr / 0.0085)
	var decay_thump: float = exp(-inv_sr / 0.048)
	var decay_bf: float = exp(-inv_sr / 0.028)
	var decay_burble: float = exp(-inv_sr / 0.022)

	var sq_f_on: bool = _env_sq_f > 0.002
	var sq_r_on: bool = _env_sq_r > 0.002
	var scrub_on: bool = _env_scrub > 0.002
	var hum_on: bool = _env_roll_hum > 0.002
	var dirt_on: bool = (_env_dirt_l + _env_dirt_r + _env_gravel) > 0.002 or _stone_env_l > 0.002 or _stone_env_r > 0.002
	var wind_gain: float = spd_01 * spd_01 * 0.085 * w_wind

	for fi in frames:
		# Shared turbulent excitation for intake, exhaust and contact patches.
		var white := _rng.randf_range(-1.0, 1.0)
		_pink_b0 = 0.99765 * _pink_b0 + white * 0.0990460
		_pink_b1 = 0.96300 * _pink_b1 + white * 0.2965164
		_pink_b2 = 0.57000 * _pink_b2 + white * 1.0526913
		var pink := (_pink_b0 + _pink_b1 + _pink_b2 + white * 0.1848) * 0.18
		_roughness += (white - _roughness) * a_rough

		# Interpolate revs across the block. Subtle cycle-to-cycle variation
		# leaves the firing order intact without smearing upper harmonics.
		otto_inc += rpm_step
		_turbulence += (white - _turbulence) * a_turbulence
		_otto_phase += otto_inc * (1.0 + _turbulence * 0.032)
		if _otto_phase >= 1.0:
			_otto_phase -= 1.0
			_bank_cycle = (_bank_cycle + 1) % BANK_CYCLES
		var firing := int(_otto_phase * aspec.cylinder_count)
		if firing != _fire_index:
			_fire_index = firing
			_combustion_target = _rng.randf_range(0.74, 1.18)
		_combustion += (_combustion_target - _combustion) * a_fire
		var idx := _otto_phase * LUT_SIZE
		var i0 := int(idx) & (LUT_SIZE - 1)
		var i1 := (i0 + 1) & (LUT_SIZE - 1)
		var frac := idx - i0
		var ex_on := lerpf(_lut_ex_load[i0], _lut_ex_load[i1], frac)
		var ex_off := lerpf(_lut_ex_coast[i0], _lut_ex_coast[i1], frac)
		var in_base: float = lerpf(_lut_in_load[i0], _lut_in_load[i1], frac)
		var in_sig: float = in_base + pink * induction * (0.75 + absf(in_base))

		prev_load += load_step
		var ex_mix := ex_off * aspec.off_load_gain * (1.0 - prev_load) + ex_on * aspec.on_load_gain * prev_load
		var cut_target: float = 0.22 if cut_active else 1.0
		if (tc_or_launch_cut or redline_cut) and not cut_active:
			var lim_hz: float = (27.0 if tc_or_launch_cut else 18.5) * (1.0 + 0.14 * _turbulence)
			_lim_phase += lim_hz * inv_sr
			if _lim_phase >= 1.0:
				_lim_phase -= 1.0
				if aspec.afterfire_gain > 0.0 and _rng.randf() < (0.34 if vehicle.launch_held else 0.24):
					_burble_env = maxf(_burble_env, _rng.randf_range(0.35, 0.78) * aspec.afterfire_gain)
			if _lim_phase > (0.54 if tc_or_launch_cut else 0.48):
				cut_target = 0.14
		_cut_gain += (cut_target - _cut_gain) * a_cut
		ex_mix *= _cut_gain * (_combustion + turbulence_gain * pink)
		ex_mix += _turbulence * (0.16 + prev_load * 0.28) * _cut_gain
		ex_mix += 0.14 * ex_mix * absf(ex_mix)

		# Pressure pulses travel through the same pipe and body as the engine.
		if burble_eligible and _rng.randf() < 6.0 * inv_sr * rpm_01:
			_burble_env = _rng.randf_range(0.3, 0.85) * aspec.overrun_burble
		if _backfire_env + _burble_env + _pop_rise > 0.0001:
			_backfire_env *= decay_bf
			_burble_env *= decay_burble
			_pop_rise += (_backfire_env + _burble_env - _pop_rise) * a_pop
			ex_mix += _pop_rise * (1.3 + 1.8 * pink + 0.5 * ex_on)
		var ex_driven := tanh(ex_mix * (aspec.exhaust_drive * (0.72 + 0.52 * _smooth_load)))


		# Fixed-length 1D muffler waveguide ring buffer with damped reflection
		var read_idx: int = (_muffler_idx - muf_delay) & MUFFLER_MASK
		var delayed: float = _muffler_buf[read_idx]
		_muffler_lp += (delayed - _muffler_lp) * a_muf_lp
		var wg_in: float = clampf(ex_driven + _muffler_lp * muf_fb, -4.0, 4.0)
		_muffler_buf[_muffler_idx] = wg_in
		_muffler_idx = (_muffler_idx + 1) & MUFFLER_MASK

		# Exhaust SVF low-pass
		var v3_ex: float = wg_in - _svf_ex.y
		var v1_ex: float = c_ex.z * (_svf_ex.x + c_ex.x * v3_ex)
		var v2_ex: float = _svf_ex.y + c_ex.x * v1_ex
		_svf_ex.x = 2.0 * v1_ex - _svf_ex.x
		_svf_ex.y = 2.0 * v2_ex - _svf_ex.y
		var exh_lp: float = v2_ex

		# Body-boom exhaust resonance band-pass
		var v3_bm: float = wg_in - _svf_boom.y
		var v1_bm: float = c_boom.z * (_svf_boom.x + c_boom.x * v3_bm)
		var v2_bm: float = _svf_boom.y + c_boom.x * v1_bm
		_svf_boom.x = 2.0 * v1_bm - _svf_boom.x
		_svf_boom.y = 2.0 * v2_bm - _svf_boom.y

		# Engine/Induction SVF band-pass
		var v3_in: float = in_sig - _svf_in.y
		var v1_in: float = c_in.z * (_svf_in.x + c_in.x * v3_in)
		var v2_in: float = _svf_in.y + c_in.x * v1_in
		_svf_in.x = 2.0 * v1_in - _svf_in.x
		_svf_in.y = 2.0 * v2_in - _svf_in.y

		# Short combustion and valve transients add mechanical texture under
		# load, gated tightly to firing pulses so no 2 kHz hiss lingers between them.
		var pulse_gate: float = maxf(ex_on, 0.0)
		var metal: float = (pink * 0.80 + white * 0.25) * (0.02 + 0.85 * pulse_gate * pulse_gate * (0.35 + 0.65 * prev_load)) * _cut_gain
		var v3_m := metal - _svf_mechanical.y
		var v1_m := c_mechanical.z * (_svf_mechanical.x + c_mechanical.x * v3_m)
		var v2_m := _svf_mechanical.y + c_mechanical.x * v1_m
		_svf_mechanical.x = 2.0 * v1_m - _svf_mechanical.x
		_svf_mechanical.y = 2.0 * v2_m - _svf_mechanical.y

		var mono_drv: float = v1_m * mechanical_gain + (exh_lp + v1_bm * 0.50) * w_exh + (v1_in * (0.48 + 0.52 * _smooth_load)) * w_eng
		if hybrid:
			# Address all four loops with the same crank as the cylinder model,
			# then pass through a dynamic 2-pole LP to tame high-RPM noise stretching.
			var pos: float = (_bank_cycle + _otto_phase) * CYCLE_SAMPLES
			var j: int = int(pos)
			var recorded: Vector4 = _bank[j].lerp(_bank[(j + 1) % BANK_SIZE], pos - float(j))
			_bank_gains += gain_step
			var rec_raw: float = recorded.dot(_bank_gains)
			_rec_lp1 += (rec_raw - _rec_lp1) * a_rec_lp
			_rec_lp2 += (_rec_lp1 - _rec_lp2) * a_rec_lp
			mono_drv = mono_drv * 0.94 + _rec_lp2 * _cut_gain

		# Two-band pressurized turbo induction: warm airbox draw (380-740 Hz)
		# plus subtle upper impeller sheen (2350-4200 Hz), pulsed by intake draw.
		if air_gain > 0.0001:
			var in_pulse: float = 0.78 + 0.34 * maxf(in_base, 0.0)
			var air_lo_in: float = pink * in_pulse
			var v3_tlo: float = air_lo_in - _svf_turbo_low.y
			var v1_tlo: float = c_turbo_low.z * (_svf_turbo_low.x + c_turbo_low.x * v3_tlo)
			var v2_tlo: float = _svf_turbo_low.y + c_turbo_low.x * v1_tlo
			_svf_turbo_low.x = 2.0 * v1_tlo - _svf_turbo_low.x
			_svf_turbo_low.y = 2.0 * v2_tlo - _svf_turbo_low.y
			var air_hi_in: float = (pink * 0.80 + white * 0.22) * in_pulse
			var v3_air: float = air_hi_in - _svf_turbo.y
			var v1_air: float = c_turbo.z * (_svf_turbo.x + c_turbo.x * v3_air)
			var v2_air: float = _svf_turbo.y + c_turbo.x * v1_air
			_svf_turbo.x = 2.0 * v1_air - _svf_turbo.x
			_svf_turbo.y = 2.0 * v2_air - _svf_turbo.y
			mono_drv += (v1_tlo * 1.15 + v1_air * 0.42) * air_gain


		if _bov_timer > 0.0:
			_bov_timer = maxf(0.0, _bov_timer - inv_sr)
			var bov_t: float = 1.0 - (_bov_timer / 0.36)
			var flut_hz: float = lerpf(aspec.bov_flutter_hz.x, aspec.bov_flutter_hz.y, bov_t)
			_bov_phase += flut_hz * inv_sr
			if _bov_phase >= 1.0:
				_bov_phase -= 1.0
			var vent: float = (1.0 - bov_t) * minf(1.0, bov_t * 24.0)
			var flut: float = (0.28 + 0.72 * pow(0.5 + 0.5 * sin(_bov_phase * TAU), 1.75)) * vent * _bov_peak_boost
			var v3_bv: float = (pink * 0.60 + white * 0.52) - _svf_bov.y
			var v1_bv: float = c_bov.z * (_svf_bov.x + c_bov.x * v3_bv)
			var v2_bv: float = _svf_bov.y + c_bov.x * v1_bv
			_svf_bov.x = 2.0 * v1_bv - _svf_bov.x
			_svf_bov.y = 2.0 * v2_bv - _svf_bov.y
			mono_drv += v1_bv * flut * aspec.bov_flutter_gain * 2.25

		# Clutch-coupled rally gearbox whine
		if _env_whine > 0.0005:
			_gear_phase += gear_inc
			if _gear_phase >= 1.0:
				_gear_phase -= 1.0
			var gb_wave: float = (sin(_gear_phase * TAU) * 0.36 + sin(_gear_phase * TAU * 2.0) * 0.11) * (0.82 + 0.26 * pink)
			mono_drv += gb_wave * _env_whine * w_gb

		var out_l: float = mono_drv
		var out_r: float = mono_drv



		# Tarmac rolling cavity hum (~215 Hz torus resonance)
		if hum_on:
			var v3_hm: float = pink - _svf_hum.y
			var v1_hm: float = c_hum.z * (_svf_hum.x + c_hum.x * v3_hm)
			var v2_hm: float = _svf_hum.y + c_hum.x * v1_hm
			_svf_hum.x = 2.0 * v1_hm - _svf_hum.x
			_svf_hum.y = 2.0 * v2_hm - _svf_hum.y
			var hum_out: float = v1_hm * _env_roll_hum * 0.095 * w_tire
			out_l += hum_out
			out_r += hum_out

		# Low-mid rubber tread-shear scrub (strictly LP < 820 Hz, zero hiss)
		if scrub_on:
			var sc_in := pink * (0.80 + 1.2 * _roughness)
			var v3_sc: float = sc_in - _svf_scrub.y
			var v1_sc: float = c_scrub.z * (_svf_scrub.x + c_scrub.x * v3_sc)
			var v2_sc: float = _svf_scrub.y + c_scrub.x * v1_sc
			_svf_scrub.x = 2.0 * v1_sc - _svf_scrub.x
			_svf_scrub.y = 2.0 * v2_sc - _svf_scrub.y
			_scrub_lp += (v1_sc - _scrub_lp) * a_scrub_lp
			var sc_out: float = _scrub_lp * _env_scrub * 0.34 * w_tire
			out_l += sc_out * (_env_pan_l * 2.0)
			out_r += sc_out * (_env_pan_r * 2.0)

		# Different tyre resonances share grained tread noise. No periodic oscillator.
		var sq_tot: float = 0.0
		var sq_grain: float = 1.0 + 0.42 * clampf(_roughness * 3.2, -0.65, 0.75)
		if sq_f_on:
			var ex_f: float = (white * 0.65 + pink * 0.55) * sq_grain
			var v3_sf1: float = ex_f - _svf_sq_f1.y
			var v1_sf1: float = c_sq_f1.z * (_svf_sq_f1.x + c_sq_f1.x * v3_sf1)
			var v2_sf1: float = _svf_sq_f1.y + c_sq_f1.x * v1_sf1
			_svf_sq_f1.x = 2.0 * v1_sf1 - _svf_sq_f1.x
			_svf_sq_f1.y = 2.0 * v2_sf1 - _svf_sq_f1.y
			var v3_sf2: float = ex_f - _svf_sq_f2.y
			var v1_sf2: float = c_sq_f2.z * (_svf_sq_f2.x + c_sq_f2.x * v3_sf2)
			var v2_sf2: float = _svf_sq_f2.y + c_sq_f2.x * v1_sf2
			_svf_sq_f2.x = 2.0 * v1_sf2 - _svf_sq_f2.x
			_svf_sq_f2.y = 2.0 * v2_sf2 - _svf_sq_f2.y
			_squeal_lp_f += ((v1_sf1 + v1_sf2 * 0.48) - _squeal_lp_f) * a_sq_lp
			sq_tot += _squeal_lp_f * _env_sq_f * 0.165

		if sq_r_on:
			var ex_r: float = (white * 0.57 + pink * 0.66) * sq_grain
			var v3_sr1: float = ex_r - _svf_sq_r1.y
			var v1_sr1: float = c_sq_r1.z * (_svf_sq_r1.x + c_sq_r1.x * v3_sr1)
			var v2_sr1: float = _svf_sq_r1.y + c_sq_r1.x * v1_sr1
			_svf_sq_r1.x = 2.0 * v1_sr1 - _svf_sq_r1.x
			_svf_sq_r1.y = 2.0 * v2_sr1 - _svf_sq_r1.y
			var v3_sr2: float = ex_r - _svf_sq_r2.y
			var v1_sr2: float = c_sq_r2.z * (_svf_sq_r2.x + c_sq_r2.x * v3_sr2)
			var v2_sr2: float = _svf_sq_r2.y + c_sq_r2.x * v1_sr2
			_svf_sq_r2.x = 2.0 * v1_sr2 - _svf_sq_r2.x
			_svf_sq_r2.y = 2.0 * v2_sr2 - _svf_sq_r2.y
			_squeal_lp_r += ((v1_sr1 + v1_sr2 * 0.48) - _squeal_lp_r) * a_sq_lp
			sq_tot += _squeal_lp_r * _env_sq_r * 0.165

		if sq_tot != 0.0:
			sq_tot = 0.45 * tanh(sq_tot * 2.40) * w_tire
			out_l += sq_tot * (_env_pan_l * 2.0)
			out_r += sq_tot * (_env_pan_r * 2.0)

		# Loose-surface dirt/shoulder rumble, gravel crunch & stochastic stone pings
		if dirt_on:
			var w_l: float = _rng.randf_range(-1.0, 1.0)
			var w_r: float = _rng.randf_range(-1.0, 1.0)
			_dirt_lp_l += (w_l - _dirt_lp_l) * a_dirt_lp
			_dirt_lp_r += (w_r - _dirt_lp_r) * a_dirt_lp
			out_l += _dirt_lp_l * _env_dirt_l * 0.24 * w_tire
			out_r += _dirt_lp_r * _env_dirt_r * 0.24 * w_tire

			if _env_gravel > 0.002:
				var v3_gr: float = (w_l + w_r) * 0.5 - _svf_gravel.y
				var v1_gr: float = c_gravel.z * (_svf_gravel.x + c_gravel.x * v3_gr)
				var v2_gr: float = _svf_gravel.y + c_gravel.x * v1_gr
				_svf_gravel.x = 2.0 * v1_gr - _svf_gravel.x
				_svf_gravel.y = 2.0 * v2_gr - _svf_gravel.y
				var gr_out: float = v1_gr * _env_gravel * 0.102 * w_tire
				out_l += gr_out
				out_r += gr_out

			if stone_prob_l > 0.0 and _rng.randf() < stone_prob_l:
				_stone_env_l = maxf(_stone_env_l, _rng.randf_range(0.45, 1.0))
			if stone_prob_r > 0.0 and _rng.randf() < stone_prob_r:
				_stone_env_r = maxf(_stone_env_r, _rng.randf_range(0.45, 1.0))
			if _stone_env_l > 0.002:
				_stone_env_l *= decay_stone
				var v3_stl: float = (w_l * _stone_env_l) - _svf_stone_l.y
				var v1_stl: float = c_stone.z * (_svf_stone_l.x + c_stone.x * v3_stl)
				var v2_stl: float = _svf_stone_l.y + c_stone.x * v1_stl
				_svf_stone_l.x = 2.0 * v1_stl - _svf_stone_l.x
				_svf_stone_l.y = 2.0 * v2_stl - _svf_stone_l.y
				out_l += v1_stl * 0.13 * w_tire
			if _stone_env_r > 0.002:
				_stone_env_r *= decay_stone
				var v3_str: float = (w_r * _stone_env_r) - _svf_stone_r.y
				var v1_str: float = c_stone.z * (_svf_stone_r.x + c_stone.x * v3_str)
				var v2_str: float = _svf_stone_r.y + c_stone.x * v1_str
				_svf_stone_r.x = 2.0 * v1_str - _svf_stone_r.x
				_svf_stone_r.y = 2.0 * v2_str - _svf_stone_r.y
				out_r += v1_str * 0.13 * w_tire

		# Curb / bump / shift chassis thump resonator (panned L/R)
		if _thump_env_l > 0.002:
			_thump_env_l *= decay_thump
			var v3_tl: float = _thump_env_l - _svf_thump_l.y
			var v1_tl: float = c_thump.z * (_svf_thump_l.x + c_thump.x * v3_tl)
			var v2_tl: float = _svf_thump_l.y + c_thump.x * v1_tl
			_svf_thump_l.x = 2.0 * v1_tl - _svf_thump_l.x
			_svf_thump_l.y = 2.0 * v2_tl - _svf_thump_l.y
			out_l += v1_tl * 0.52
		if _thump_env_r > 0.002:
			_thump_env_r *= decay_thump
			var v3_tr: float = _thump_env_r - _svf_thump_r.y
			var v1_tr: float = c_thump.z * (_svf_thump_r.x + c_thump.x * v3_tr)
			var v2_tr: float = _svf_thump_r.y + c_thump.x * v1_tr
			_svf_thump_r.x = 2.0 * v1_tr - _svf_thump_r.x
			_svf_thump_r.y = 2.0 * v2_tr - _svf_thump_r.y
			out_r += v1_tr * 0.52

		# High-speed stereo-decorrelated wind rush
		if wind_gain > 0.001:
			_wind_lp_l += (white - _wind_lp_l) * a_wind_lp
			_wind_lp_r += (_rng.randf_range(-1.0, 1.0) - _wind_lp_r) * a_wind_lp
			out_l += _wind_lp_l * wind_gain
			out_r += _wind_lp_r * wind_gain

		# Soft tanh limiter preserving headroom (<= 0.68), followed by 18 Hz
		# stereo DC blocker so asymmetric ignition limiting cannot leave DC offset.
		var sat_l: float = 0.68 * tanh(out_l * 1.15)
		var sat_r: float = 0.68 * tanh(out_r * 1.15)
		var dc_l: float = sat_l - _dc_x_l + dc_r * _dc_y_l
		_dc_x_l = sat_l
		_dc_y_l = dc_l
		var dc_r_out: float = sat_r - _dc_x_r + dc_r * _dc_y_r
		_dc_x_r = sat_r
		_dc_y_r = dc_r_out
		var final_l: float = clampf(dc_l, -0.70, 0.70) * vol_gain
		var final_r: float = clampf(dc_r_out, -0.70, 0.70) * vol_gain
		last_stereo = Vector2(final_l, final_r)
		last_sample = (final_l + final_r) * 0.5
		if push_to_playback:
			_playback_block[fi] = last_stereo
		else:
			capture[fi] = last_stereo

	if push_to_playback:
		_pb.push_buffer(_playback_block)
	return capture
