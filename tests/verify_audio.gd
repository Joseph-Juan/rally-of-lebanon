extends SceneTree
## Spectral and behavioral verification for data-driven RallyAudio + CarAudioSpec.
## Run with: --headless --audio-driver Dummy --fixed-fps 120 --script res://tests/verify_audio.gd

var failed := false
var car: RallyVehicle
var cam: RallyCamera
var audio: RallyAudio
const SR := 44100.0
const DT := 1.0 / 120.0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failed = true
		push_error("AUDIO: " + msg)


func _reset_audio_state() -> void:
	car._settling = 0.0
	car.backfire_timer = 0.0
	car.launch_held = false
	car.torque_cut = 0.0
	car.current_gear = 3
	car.motor.cut_left = 0.0
	car.motor.clutch = 1.0
	car.motor.clutch_nm = 0.0
	car.motor.spool = 0.0
	car.motor.boost_bar = 0.0
	car.speed_mps = 0.0
	car.speed_kmh = 0.0
	car.throttle_in = 0.0
	for i in 4:
		var t: RallyTire = car.tires[i]
		t.surface = "tarmac"
		t.load_n = 3400.0
		t.limits = Vector2(3800.0, 3800.0)
		t.force = Vector2.ZERO
		t.scrub = 0.0
		t.slip_power_w = 0.0
		t.abs_relief = 0.0
		car.wheel_compression[i] = 0.08
	audio._prev_comp_tick = [0.08, 0.08, 0.08, 0.08]
	audio._prev_throttle = 0.0
	audio._prev_boost = 0.0
	audio._turbo_flow = 0.0
	audio._svf_turbo = Vector2.ZERO
	audio._svf_turbo_low = Vector2.ZERO
	audio._rec_lp1 = 0.0
	audio._rec_lp2 = 0.0
	audio._cut_gain = 1.0
	audio._pop_rise = 0.0
	audio._last_flame = false
	audio._front_slip = 0.0
	audio._rear_slip = 0.0
	audio._rng.seed = 94203
	audio._bov_timer = 0.0
	audio._burble_env = 0.0
	audio._backfire_env = 0.0
	audio._thump_env_l = 0.0
	audio._thump_env_r = 0.0
	audio._stone_env_l = 0.0
	audio._stone_env_r = 0.0
	audio._env_roll_hum = 0.0
	audio._env_scrub = 0.0
	audio._env_sq_f = 0.0
	audio._env_sq_r = 0.0
	audio._env_dirt_l = 0.0
	audio._env_dirt_r = 0.0
	audio._env_gravel = 0.0
	audio._env_whine = 0.0
	audio._env_pan_l = 0.5
	audio._env_pan_r = 0.5
	audio._smooth_load = 0.1
	audio._smooth_rpm = 3600.0


func _check_samples_sane(buf: PackedVector2Array, label: String) -> void:
	var dc_l: float = 0.0
	var dc_r: float = 0.0
	for s in buf:
		if not is_finite(s.x) or not is_finite(s.y) or absf(s.x) > 0.72 or absf(s.y) > 0.72:
			_check(false, "%s invalid or clipped sample %s" % [label, str(s)])
			return
		dc_l += s.x
		dc_r += s.y
	var n: float = maxf(float(buf.size()), 1.0)
	_check(absf(dc_l / n) < 0.012 and absf(dc_r / n) < 0.012, "%s DC offset too high (%.4f, %.4f)" % [label, dc_l / n, dc_r / n])


func _capture_settled(warmup_frames: int, cap_frames: int) -> PackedVector2Array:
	var step: int = 368
	var done: int = 0
	while done < warmup_frames:
		var chunk: int = mini(step, warmup_frames - done)
		audio.render_frames(chunk, DT, false)
		done += chunk
	var out := PackedVector2Array()
	out.resize(cap_frames)
	done = 0
	while done < cap_frames:
		var chunk: int = mini(step, cap_frames - done)
		var part: PackedVector2Array = audio.render_frames(chunk, DT, false)
		for i in chunk:
			out[done + i] = part[i]
		done += chunk
	return out


func _mono(buf: PackedVector2Array) -> PackedFloat32Array:
	var m := PackedFloat32Array()
	m.resize(buf.size())
	for i in buf.size():
		m[i] = 0.5 * (buf[i].x + buf[i].y)
	return m


func _rms_lr(buf: PackedVector2Array) -> Vector2:
	var sl: float = 0.0
	var sr: float = 0.0
	for s in buf:
		sl += s.x * s.x
		sr += s.y * s.y
	var n: float = maxf(float(buf.size()), 1.0)
	return Vector2(sqrt(sl / n), sqrt(sr / n))


func _rms_mono(buf: PackedVector2Array) -> float:
	var lr: Vector2 = _rms_lr(buf)
	return 0.5 * (lr.x + lr.y)


func _crest_mono(buf: PackedVector2Array) -> float:
	var m: PackedFloat32Array = _mono(buf)
	var peak: float = 0.0
	var sum2: float = 0.0
	for v in m:
		peak = maxf(peak, absf(v))
		sum2 += v * v
	var rms: float = sqrt(sum2 / maxf(float(m.size()), 1.0))
	return peak / maxf(rms, 0.00001)


func _goertzel_power(x: PackedFloat32Array, freq_hz: float) -> float:
	var n: int = x.size()
	if n == 0:
		return 0.0
	var omega: float = TAU * freq_hz / SR
	var coeff: float = 2.0 * cos(omega)
	var q1: float = 0.0
	var q2: float = 0.0
	var norm_w: float = TAU / float(maxi(n - 1, 1))
	for i in n:
		var w: float = 0.5 - 0.5 * cos(norm_w * float(i))
		var q0: float = coeff * q1 - q2 + x[i] * w
		q2 = q1
		q1 = q0
	var p: float = q1 * q1 + q2 * q2 - q1 * q2 * coeff
	return maxf(p, 0.0) / float(n * n)


func _band_power(x: PackedFloat32Array, f_lo: float, f_hi: float, f_step: float) -> float:
	var total: float = 0.0
	var f: float = f_lo
	while f <= f_hi + 0.001:
		total += _goertzel_power(x, f)
		f += f_step
	return total


func _peak_freq(x: PackedFloat32Array, f_lo: float, f_hi: float, f_step: float) -> Vector2:
	var best_f: float = f_lo
	var best_p: float = -1.0
	var f: float = f_lo
	while f <= f_hi + 0.001:
		var p: float = _goertzel_power(x, f)
		if p > best_p:
			best_p = p
			best_f = f
		f += f_step
	return Vector2(best_f, best_p)


func _spectral_stats(x: PackedFloat32Array, f_lo: float, f_hi: float, f_step: float) -> Dictionary:
	var sum_p: float = 0.0
	var sum_fp: float = 0.0
	var peak_p: float = 0.0
	var peak_f: float = f_lo
	var bins: int = 0
	var f: float = f_lo
	while f <= f_hi + 0.001:
		var p: float = _goertzel_power(x, f)
		sum_p += p
		sum_fp += f * p
		if p > peak_p:
			peak_p = p
			peak_f = f
		bins += 1
		f += f_step
	var mean_p: float = sum_p / maxf(float(bins), 1.0)
	return {
		"peak_f": peak_f,
		"crest": peak_p / maxf(mean_p, 1e-12),
		"centroid": sum_fp / maxf(sum_p, 1e-12),
		"total": sum_p,
	}


func _silence_tires() -> void:
	for i in 4:
		var t: RallyTire = car.tires[i]
		t.load_n = 0.0
		t.force = Vector2.ZERO
		t.scrub = 0.0
		t.slip_power_w = 0.0


# Match the entire throttle trace, combustion sequence and filter history.
# Only the pressure release is disabled in the reference render.
func _lift_capture(enable_valve: bool) -> Dictionary:
	_reset_audio_state()
	_silence_tires()
	var synth := RallyAudio.new()
	synth.vehicle = car
	synth._rng.seed = 4242
	synth._smooth_rpm = 4800.0
	car.motor.rpm = 4800.0
	car.throttle_in = 1.0
	car.motor.boost_bar = 1.2 if car.spec.max_boost_bar > 0.0 else 0.0
	var gain := car.spec.audio.bov_flutter_gain
	if not enable_valve:
		car.spec.audio.bov_flutter_gain = 0.0
	for i in 12:
		synth.render_frames(368, DT, false)
	car.throttle_in = 0.0
	car.motor.boost_bar = 0.0
	var buf := PackedVector2Array()
	for i in 24:
		buf.append_array(synth.render_frames(368, DT, false))
	var active := synth._bov_timer > 0.0
	car.spec.audio.bov_flutter_gain = gain
	synth.free()
	return {"active": active, "power": _band_power(_mono(buf), 900.0, 2200.0, 30.0)}


func _check_hybrid() -> void:
	var evo := CarSpec.create_evo8_spec()
	var bank := RallyAudio._load_bank(evo.audio.recorded_bank)
	_check(bank.size() == RallyAudio.BANK_SIZE, "Evo recording bank missing")
	if bank.is_empty():
		return
	for layer in 4:
		var mean := 0.0
		var diff_power := 0.0
		for i in bank.size():
			mean += bank[i][layer]
			var d: float = bank[i][layer] - bank[i - 1][layer]
			diff_power += d * d
		var step := sqrt(diff_power / bank.size())
		var join := absf(bank[0][layer] - bank[-1][layer])
		_check(absf(mean / bank.size()) < 0.0001, "Recording DC offset")
		_check(step > 0.0 and join < 3.0 * step, "Silent or clicking loop %d" % layer)

	# Compare identical RPM and throttle traces. Only the Evo should load
	# recorded data. A missing file should give the normal procedural voice.
	var path := evo.audio.recorded_bank
	var clips: Array[PackedVector2Array] = []
	for source: String in [path, "", "res://missing_audio_bank.bin"]:
		evo.audio.recorded_bank = source
		car.set_car(evo)
		_reset_audio_state()
		_silence_tires()
		var synth := RallyAudio.new()
		synth.vehicle = car
		synth._rng.seed = 80
		var clip := PackedVector2Array()
		for i in 72:
			car.motor.rpm = lerpf(1000.0, 7300.0, i / 71.0)
			car.throttle_in = 1.0 if i < 58 else 0.0
			clip.append_array(synth.render_frames(368, DT, false))
		_check_samples_sane(clip, "Evo RPM sweep")
		_check(synth._bank.is_empty() == (source != path), "Incorrect recording fallback")
		clips.append(clip)
		synth.free()
	_check(clips[1] == clips[2], "Missing recording changed fallback sound")
	var sum_sq := 0.0
	var peak_step := 0.0
	for i in range(1, clips[0].size()):
		var d := clips[0][i].x - clips[1][i].x
		sum_sq += d * d
		peak_step = maxf(peak_step, absf(clips[0][i].x - clips[0][i - 1].x))
	var difference := sqrt(sum_sq / clips[0].size())
	print("[Hybrid] sweep difference RMS %.4f, peak step %.4f" % [difference, peak_step])
	_check(difference > 0.02 and peak_step < 0.25, "Missing hybrid texture or sweep discontinuity")
	for idx in [0, 1, 0, 2, 0]:
		car.set_car(CarSpec.create_for_index(idx))
		audio.render_frames(368, DT, false)
		_check(audio._bank.is_empty() == (idx != 0), "Evo recording leaked across car switch")
		if idx != 0:
			_check(audio._bank_gains == Vector4.ZERO, "Old sample gains survived car switch")


func _check_launch_no_vacuum() -> void:
	# 1. High-boost anti-vacuum spectral balance (Evo at 5800 RPM, full boost)
	car.set_car(CarSpec.create_for_index(0))
	_reset_audio_state()
	_silence_tires()
	car.motor.rpm = 5800.0
	audio._smooth_rpm = 5800.0
	car.throttle_in = 1.0
	audio._smooth_load = 1.0
	car.motor.spool = 1.0
	car.motor.boost_bar = 1.45
	var boost_buf: PackedVector2Array = _capture_settled(6000, 8192)
	_check_samples_sane(boost_buf, "evo_full_boost")
	var boost_m: PackedFloat32Array = _mono(boost_buf)
	var core_e: float = _band_power(boost_m, 80.0, 900.0, 20.0)
	var vac_e: float = _band_power(boost_m, 1500.0, 4500.0, 40.0)
	var vac_ratio: float = vac_e / maxf(core_e, 1e-12)
	print("[Launch] 5800 rpm 1.45b vac/core ratio=%.4f (1500-4500 vs 80-900 Hz)" % vac_ratio)
	_check(vac_ratio < 0.020, "High-boost vacuum band too loud relative to core engine (%.4f >= 0.020)" % vac_ratio)

	# 2. Handbrake free-rev redline limiter chatter (no frozen monotone drone)
	_reset_audio_state()
	_silence_tires()
	car.motor.rpm = 7455.0
	audio._smooth_rpm = 7455.0
	car.throttle_in = 1.0
	audio._smooth_load = 0.90
	car.launch_held = false
	car.motor.cut_left = 0.0
	var lim_buf: PackedVector2Array = _capture_settled(6000, 16384)
	_check_samples_sane(lim_buf, "evo_redline_limiter")
	var lim_m: PackedFloat32Array = _mono(lim_buf)
	var min_win: float = INF
	var max_win: float = 0.0
	var win_size: int = 512
	var off: int = 0
	while off + win_size <= lim_m.size():
		var s2: float = 0.0
		for wi in win_size:
			var sample_v: float = lim_m[off + wi]
			s2 += sample_v * sample_v
		var w_rms: float = sqrt(s2 / float(win_size))
		min_win = minf(min_win, w_rms)
		max_win = maxf(max_win, w_rms)
		off += win_size
	var mod_ratio: float = max_win / maxf(min_win, 1e-5)
	print("[Limiter] 7455 rpm window RMS min=%.4f max=%.4f (%.2fx)" % [min_win, max_win, mod_ratio])
	_check(mod_ratio > 1.55, "Redline limiter did not pulsate (ratio=%.2f <= 1.55)" % mod_ratio)

	# 3. BOV fast cancellation on re-throttle
	_reset_audio_state()
	_silence_tires()
	car.motor.rpm = 4800.0
	audio._smooth_rpm = 4800.0
	car.throttle_in = 1.0
	car.motor.boost_bar = 1.2
	audio.render_frames(368, DT, false)
	car.throttle_in = 0.0
	car.motor.boost_bar = 0.0
	audio.render_frames(368, DT, false)
	var bov_after_lift: float = audio._bov_timer
	_check(bov_after_lift > 0.2, "BOV did not trigger on lift off 1.2 bar (timer=%.3f)" % bov_after_lift)
	car.throttle_in = 1.0
	for bi in 7:
		audio.render_frames(372, DT, false)
	print("[BOV] timer after lift=%.3fs, after ~60ms re-throttle=%.3fs" % [bov_after_lift, audio._bov_timer])
	_check(audio._bov_timer == 0.0, "BOV failed to snap shut on re-throttle (timer=%.3f)" % audio._bov_timer)

	# 4. Standing-launch longitudinal wheelspin vs high-speed lateral slide squeal gating
	var quiet_evo := CarSpec.create_for_index(0)
	quiet_evo.audio = CarAudioSpec.create_turbo_i4_rally()
	quiet_evo.audio.engine_gain = 0.0
	quiet_evo.audio.exhaust_gain = 0.0
	quiet_evo.audio.gearbox_whine_gain = 0.0
	quiet_evo.audio.turbo_whistle_gain = 0.0
	quiet_evo.audio.bov_flutter_gain = 0.0
	car.set_car(quiet_evo)

	_reset_audio_state()
	car.speed_mps = 3.33
	car.speed_kmh = 12.0
	var roll_ref: float = _band_power(_mono(_capture_settled(6000, 8192)), 250.0, 650.0, 25.0)
	for i in 4:
		car.tires[i].force = Vector2(3680.0, 0.0)
		car.tires[i].scrub = 4.5
		car.tires[i].slip_power_w = 16560.0
	var launch_m: PackedFloat32Array = _mono(_capture_settled(6000, 8192))
	var launch_mid: float = _band_power(launch_m, 250.0, 650.0, 25.0)
	var launch_hi: float = _band_power(launch_m, 900.0, 2400.0, 40.0)

	_reset_audio_state()
	car.speed_mps = 25.0
	car.speed_kmh = 90.0
	for i in 4:
		car.tires[i].force = Vector2(0.0, 3680.0)
		car.tires[i].scrub = 4.5
		car.tires[i].slip_power_w = 16560.0
	var lat_hi: float = _band_power(_mono(_capture_settled(6000, 8192)), 900.0, 2400.0, 40.0)
	var gate_ratio: float = launch_hi / maxf(lat_hi, 1e-12)
	print("[LaunchTire] 900-2400 Hz launch/lat=%.3f, launch mid/roll=%.2fx" % [gate_ratio, launch_mid / maxf(roll_ref, 1e-12)])
	_check(gate_ratio < 0.35, "Standing launch wheelspin squeal too loud vs lateral slide (%.3f >= 0.35)" % gate_ratio)
	_check(launch_mid > roll_ref * 2.5, "Standing launch rubber scrub lost 250-650 Hz bite")


func _run() -> void:
	car = RallyVehicle.new()
	car.use_external_input = true
	root.add_child(car)
	cam = RallyCamera.new()
	cam.target = car
	root.add_child(cam)
	audio = RallyAudio.new()
	audio.persist_prefs = false
	audio.vehicle = car
	audio.camera = cam
	root.add_child(audio)
	await process_frame
	audio.volume_level = RallyAudio.VolLevel.FULL
	audio.muted = false
	audio.set_process(false)

	# 1. Data-driven engine order extensibility at 3600 RPM (60 Hz crank)
	var i4_box_ratios := {}
	for entry in [
		{"name": "I4_Evo", "spec": CarAudioSpec.create_turbo_i4_rally(), "target_hz": 120.0},
		{"name": "I3_Rally4", "spec": CarAudioSpec.create_inline3_turbo_rally4(), "target_hz": 90.0},
		{"name": "I6_Sport", "spec": CarAudioSpec.create_inline6_sport(), "target_hz": 180.0},
		{"name": "Boxer4_UEL", "spec": CarAudioSpec.create_boxer4_turbo_rally(), "target_hz": 120.0},
	]:
		var cs := CarSpec.create_evo8_spec()
		cs.audio = entry["spec"] as CarAudioSpec
		car.set_car(cs)
		_reset_audio_state()
		_silence_tires()
		car.motor.rpm = 3600.0
		car.throttle_in = 1.0
		car.motor.boost_bar = 0.6 if cs.max_boost_bar > 0.0 else 0.0
		audio._smooth_rpm = 3600.0
		audio._smooth_load = 0.9
		var cap: PackedVector2Array = _capture_settled(4000, 8192)
		_check_samples_sane(cap, str(entry["name"]))
		var m: PackedFloat32Array = _mono(cap)
		var pk: Vector2 = _peak_freq(m, 60.0, 240.0, 3.0)
		var p60: float = _goertzel_power(m, 60.0)
		var p120: float = _goertzel_power(m, 120.0)
		var ratio_60_120: float = p60 / maxf(p120, 1e-12)
		i4_box_ratios[str(entry["name"])] = ratio_60_120
		print("[Order] %-10s peak=%.1f Hz (target %.0f) 60/120 ratio=%.3f" % [str(entry["name"]), pk.x, float(entry["target_hz"]), ratio_60_120])
		if str(entry["name"]) != "Boxer4_UEL":
			_check(absf(pk.x - float(entry["target_hz"])) <= 8.0, "%s firing order peak %.1f Hz != %.0f Hz" % [str(entry["name"]), pk.x, float(entry["target_hz"])])
	_check(float(i4_box_ratios["Boxer4_UEL"]) > float(i4_box_ratios["I4_Evo"]) * 1.4, "Boxer-4 unequal headers did not boost 1x crank rumble")

	# 2. Fleet load mixing & turbo/BOV isolation
	for idx in CarSpec.CAR_COUNT:
		car.set_car(CarSpec.create_for_index(idx))
		_reset_audio_state()
		_silence_tires()
		car.motor.rpm = 4500.0
		audio._smooth_rpm = 4500.0
		car.throttle_in = 0.0
		audio._smooth_load = 0.10
		var coast_buf: PackedVector2Array = _capture_settled(3600, 8192)
		var coast_rms: float = _rms_mono(coast_buf)
		var coast_mid: float = _band_power(_mono(coast_buf), 300.0, 1600.0, 40.0)

		car.throttle_in = 1.0
		audio._smooth_load = 0.92
		car.motor.spool = 0.85 if car.spec.max_boost_bar > 0.0 else 0.0
		car.motor.boost_bar = 1.15 if car.spec.max_boost_bar > 0.0 else 0.0
		var load_buf: PackedVector2Array = _capture_settled(3600, 8192)
		_check_samples_sane(load_buf, car.spec.drivetrain + "_wot")
		var load_rms: float = _rms_mono(load_buf)
		var load_mid: float = _band_power(_mono(load_buf), 300.0, 1600.0, 40.0)
		print("[%s] 4500 rpm coast/WOT rms %.4f/%.4f (%.2fx), mid power %.2fx" % [
			car.spec.drivetrain, coast_rms, load_rms, load_rms / maxf(coast_rms, 1e-6), load_mid / maxf(coast_mid, 1e-12)
		])
		_check(load_rms > coast_rms * 1.5, car.spec.drivetrain + " WOT RMS <= 1.5x coast")
		_check(load_mid > coast_mid * 1.5, car.spec.drivetrain + " WOT mid power <= 1.5x coast")

		var no_bov: float = _lift_capture(false).power
		var lift := _lift_capture(true)
		var with_bov: float = lift.power
		var bov_active_after_lift: bool = lift.active
		if car.spec.max_boost_bar > 0.0:
			print("[AWD] BOV lift 900-2200 Hz ratio %.2fx" % (with_bov / maxf(no_bov, 1e-12)))
			_check(bov_active_after_lift and with_bov > no_bov * 2.0, "Evo BOV flutter did not raise 900-2200 Hz power")
		else:
			_check(not bov_active_after_lift and absf(with_bov - no_bov) / maxf(no_bov, 1e-12) < 0.08, car.spec.drivetrain + " NA car produced fake BOV noise (ratio=%.3f)" % (with_bov / maxf(no_bov, 1e-12)))

	# A single visual exhaust flame should produce one decaying pressure pulse.
	car.set_car(CarSpec.create_for_index(0))
	_reset_audio_state()
	_silence_tires()
	car.motor.rpm = 5300.0
	car.throttle_in = 0.4
	audio.render_frames(368, DT, false)
	car.backfire_timer = 0.12
	audio.render_frames(368, DT, false)
	var pop_start := audio._backfire_env
	for i in 11:
		car.backfire_timer -= DT
		audio.render_frames(368, DT, false)
	_check(pop_start > 0.1 and audio._backfire_env < 0.08 * pop_start, "Visual flame repeatedly retriggered exhaust pop")

	# 3. Tarmac, tire slip and isolated compressor airflow.
	var evo_quiet := CarSpec.create_for_index(0)
	evo_quiet.audio = CarAudioSpec.create_turbo_i4_rally()
	evo_quiet.audio.engine_gain = 0.0
	evo_quiet.audio.exhaust_gain = 0.0
	evo_quiet.audio.gearbox_whine_gain = 0.0
	car.set_car(evo_quiet)
	_reset_audio_state()
	_silence_tires()
	car.throttle_in = 1.0
	car.motor.spool = 1.0
	car.motor.boost_bar = 1.2
	var air := _capture_settled(14000, 8192)
	var air_rms := _rms_mono(air)
	var tone := _goertzel_power(_mono(air), evo_quiet.audio.turbo_freq_hz.y)
	var tone_ratio := tone / maxf(air_rms * air_rms, 1e-12)
	print("[Compressor] rms %.4f, centre tone ratio %.5f" % [air_rms, tone_ratio])
	_check(air_rms > 0.004 and tone_ratio < 0.015, "Compressor silent or dominated by a pure tone")
	evo_quiet.audio.turbo_whistle_gain = 0.0
	evo_quiet.audio.bov_flutter_gain = 0.0

	# 3a. Straight rolling 90 km/h
	_reset_audio_state()
	car.speed_mps = 25.0
	car.speed_kmh = 90.0
	var roll_buf: PackedVector2Array = _capture_settled(6000, 8192)
	var roll_m: PackedFloat32Array = _mono(roll_buf)
	var roll_hi_rms: float = sqrt(_band_power(roll_m, 650.0, 4000.0, 80.0))
	var roll_mid: float = _band_power(roll_m, 250.0, 650.0, 25.0)
	_check(roll_hi_rms < 0.020, "Straight tarmac roll too noisy above 650 Hz (%.4f)" % roll_hi_rms)

	# 3b. Progressive cornering scrub (~78% demand, 1.0 m/s slip)
	for i in 4:
		car.tires[i].force = Vector2(0.0, 2964.0) # 0.78 * 3800
		car.tires[i].scrub = 1.0
		car.tires[i].slip_power_w = 2964.0
	var scrub_buf: PackedVector2Array = _capture_settled(6000, 8192)
	var scrub_m: PackedFloat32Array = _mono(scrub_buf)
	var scrub_mid: float = _band_power(scrub_m, 250.0, 650.0, 25.0)
	var scrub_tot: float = _band_power(scrub_m, 150.0, 4000.0, 50.0)
	var scrub_hiss: float = _band_power(scrub_m, 2200.0, 4000.0, 50.0)
	_check(scrub_mid > roll_mid * 2.5, "Tire scrub groan did not rise > 2.5x in 250-650 Hz")
	_check(scrub_hiss / maxf(scrub_tot, 1e-12) < 0.15, "Tire scrub has too much > 2.2 kHz hiss (%.3f)" % (scrub_hiss / maxf(scrub_tot, 1e-12)))

	# 3c. The slide should resonate without collapsing into a narrow whistle.
	for i in 4:
		car.tires[i].force = Vector2(0.0, 3680.0)
		car.tires[i].scrub = 4.5
		car.tires[i].slip_power_w = 16560.0
	var slide_buf: PackedVector2Array = _capture_settled(6000, 8192)
	_check_samples_sane(slide_buf, "tarmac_slide")
	var st_slide: Dictionary = _spectral_stats(_mono(slide_buf), 550.0, 2600.0, 18.0)
	print("[AWD] tire squeal peak=%.1f Hz spectral_crest=%.2f centroid=%.0f Hz (scrub_hiss=%.1f%%)" % [
		float(st_slide["peak_f"]), float(st_slide["crest"]), float(st_slide["centroid"]),
		100.0 * scrub_hiss / maxf(scrub_tot, 1e-12)
	])
	_check(float(st_slide["crest"]) > 8.0, "Heavy tire slide lacks resonant squeal crest (got %.2f <= 8.0)" % float(st_slide["crest"]))

	_check(float(st_slide["crest"]) < 25.0, "Tire squeal has become too tonal")

	# 3d. Front-only vs rear-only squeal pitch separation
	_reset_audio_state()
	car.speed_mps = 25.0
	car.speed_kmh = 90.0
	for i in 4:
		if i < 2:
			car.tires[i].force = Vector2(0.0, 3680.0)
			car.tires[i].scrub = 4.5
			car.tires[i].slip_power_w = 16560.0
	var front_st: Dictionary = _spectral_stats(_mono(_capture_settled(6000, 8192)), 450.0, 3000.0, 20.0)
	_reset_audio_state()
	car.speed_mps = 25.0
	car.speed_kmh = 90.0
	for i in 4:
		if i >= 2:
			car.tires[i].force = Vector2(0.0, 3680.0)
			car.tires[i].scrub = 4.5
			car.tires[i].slip_power_w = 16560.0
	var rear_st: Dictionary = _spectral_stats(_mono(_capture_settled(6000, 8192)), 450.0, 3000.0, 20.0)
	print("[AWD] axle squeal peak/centroid: front %.0f/%.0f Hz vs rear %.0f/%.0f Hz" % [
		float(front_st["peak_f"]), float(front_st["centroid"]), float(rear_st["peak_f"]), float(rear_st["centroid"])
	])
	_check(float(front_st["peak_f"]) > float(rear_st["peak_f"]) + 120.0, "Front squeal peak not higher than rear")
	_check(float(front_st["centroid"]) > float(rear_st["centroid"]) + 80.0, "Front squeal centroid not higher than rear")

	# 4. Stereo panning, dirt pebble pings & curb thump
	_reset_audio_state()
	car.speed_mps = 25.0
	car.speed_kmh = 90.0
	for i in [0, 2]:
		car.tires[i].force = Vector2(0.0, 3680.0)
		car.tires[i].scrub = 4.5
		car.tires[i].slip_power_w = 16560.0
	var pan_l: Vector2 = _rms_lr(_capture_settled(6000, 8192))
	_reset_audio_state()
	car.speed_mps = 25.0
	car.speed_kmh = 90.0
	for i in [1, 3]:
		car.tires[i].force = Vector2(0.0, 3680.0)
		car.tires[i].scrub = 4.5
		car.tires[i].slip_power_w = 16560.0
	var pan_r: Vector2 = _rms_lr(_capture_settled(6000, 8192))
	print("[Stereo] left slide L/R %.4f/%.4f | right slide L/R %.4f/%.4f" % [pan_l.x, pan_l.y, pan_r.x, pan_r.y])
	_check(pan_l.x > pan_l.y * 1.15, "Outside-left slide did not pan left")
	_check(pan_r.y > pan_r.x * 1.15, "Outside-right slide did not pan right")

	_reset_audio_state()
	car.speed_mps = 23.6
	car.speed_kmh = 85.0
	for i in 4:
		car.tires[i].surface = "dirt"
		car.tires[i].force = Vector2(1800.0, 1200.0)
		car.tires[i].scrub = 5.5
		car.tires[i].slip_power_w = 9000.0
	var dirt_buf: PackedVector2Array = _capture_settled(6000, 16384)
	_check_samples_sane(dirt_buf, "dirt_stones")
	var dirt_m: PackedFloat32Array = _mono(dirt_buf)
	var dirt_hi: float = _band_power(dirt_m, 1800.0, 3600.0, 120.0)
	var roll_hi: float = _band_power(roll_m, 1800.0, 3600.0, 120.0)
	var dirt_crest: float = _crest_mono(dirt_buf)
	print("[Dirt] 1.8-3.6 kHz vs tarmac %.1fx, temporal crest %.2f" % [dirt_hi / maxf(roll_hi, 1e-12), dirt_crest])
	_check(dirt_hi > roll_hi * 2.0, "Dirt high-band debris energy did not exceed tarmac rolling")
	_check(dirt_crest > 3.6, "Dirt pebble-ping temporal crest too flat (%.2f <= 3.6)" % dirt_crest)

	# Curb / bump thump
	_reset_audio_state()
	car.speed_mps = 20.0
	car.speed_kmh = 72.0
	var base_low: float = _band_power(_mono(_capture_settled(4000, 4096)), 40.0, 130.0, 10.0)
	car.wheel_compression[0] = 0.115
	car.wheel_compression[1] = 0.115
	var thump_buf: PackedVector2Array = audio.render_frames(4096, DT, false)
	var thump_low: float = _band_power(_mono(thump_buf), 40.0, 130.0, 10.0)
	print("[Curb] <130 Hz thump ratio %.2fx" % (thump_low / maxf(base_low, 1e-12)))
	_check(thump_low > base_low * 2.5, "Suspension curb spike failed to produce <130 Hz thump")

	# 5. Volume cycling & mute restore
	car.set_car(CarSpec.create_for_index(0))
	_reset_audio_state()
	car.motor.rpm = 3600.0
	audio._smooth_rpm = 3600.0
	car.throttle_in = 0.8
	audio._smooth_load = 0.8
	audio.volume_level = RallyAudio.VolLevel.FULL
	audio.muted = false
	var r100: float = _rms_mono(_capture_settled(1000, 2048))
	var lbls: Array[String] = []
	var rms_list: Array[float] = []
	for step_i in 4:
		lbls.append(audio.cycle_volume_level())
		rms_list.append(_rms_mono(_capture_settled(400, 2048)))
	_check(lbls == ["70%", "40%", "MUTED", "100%"], "Volume cycle mismatch: %s" % str(lbls))
	_check(r100 > rms_list[0] and rms_list[0] > rms_list[1] and rms_list[1] > rms_list[2] and rms_list[2] == 0.0 and rms_list[3] > rms_list[0],
		"Volume RMS not monotonic: 100%%=%.4f seq=%s" % [r100, str(rms_list)])
	audio.cycle_volume_level() # 70%
	var muted_now: bool = audio.toggle_mute()
	_check(muted_now and audio.get_volume_label() == "MUTED", "toggle_mute did not mute")
	var unmuted_now: bool = audio.toggle_mute()
	_check(not unmuted_now and audio.get_volume_label() == "70%", "toggle_mute did not restore 70%")
	audio.cycle_volume_level() # 40%
	audio.toggle_mute()
	var prefs := "user://test_muted_%d.cfg" % OS.get_process_id()
	audio._save_prefs(prefs)
	var restarted := RallyAudio.new()
	restarted.persist_prefs = false
	restarted._load_prefs(prefs)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(prefs))
	_check(restarted.muted and not restarted.toggle_mute() and restarted.get_volume_label() == "40%", "Muted restart lost 40% volume")
	restarted.free()
	audio.muted = false
	audio.volume_level = RallyAudio.VolLevel.FULL
	_check_hybrid()
	_check_launch_no_vacuum()

	if not failed:
		print("=== AUDIO CHECKS PASSED ===")
	quit(1 if failed else 0)
