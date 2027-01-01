class_name RallyAudio
extends Node

## Warm, deep 4G63T procedural audio synthesizer (NO shrill sine whine!).
##  - Inline-4 exhaust: warm sawtooth + sub-octave + subtle 2nd harmonic -> tanh overdrive
##    -> 2-pole State-Variable Low-Pass Filter (rolls off harsh high frequencies smoothly)
##  - Soft blow-off valve flutter ("stu-tu-tu") ONLY on throttle lift from > 0.45 bar boost
##  - Deep muffled backfire thumps (< 220 Hz)
##  - Soft band-passed tire scrub noise (NO pure-sine screech!) & warm gravel rumble
##  - Instant Mute toggle via V key or Esc menu

var vehicle: RallyVehicle
var muted: bool = false
var last_sample: float = 0.0  # exposed for automated finite/no-clip test verification

var _player: AudioStreamPlayer
var _gen: AudioStreamGenerator
var _pb: AudioStreamGeneratorPlayback

var _sample_rate: float = 44100.0
var _phase_eng: float = 0.0
var _phase_sub: float = 0.0
var _phase_h2: float = 0.0
var _bov_timer: float = 0.0
var _bov_phase: float = 0.0
var _prev_throttle: float = 0.0
var _prev_boost: float = 0.0

# 2-pole SVF low-pass state (engine exhaust)
var _svf_lp: float = 0.0
var _svf_bp: float = 0.0
# Soft one-pole filter states (BOV, backfire, tire scrub, gravel)
var _noise_lp: float = 0.0
var _tire_lp1: float = 0.0
var _tire_lp2: float = 0.0
var _bov_lp1 := 0.0
var _bov_lp2 := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_player = AudioStreamPlayer.new()
	_gen = AudioStreamGenerator.new()
	_gen.mix_rate = _sample_rate
	_gen.buffer_length = 0.08
	_player.stream = _gen
	_player.volume_db = -10.0
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func toggle_mute() -> bool:
	muted = not muted
	_player.volume_db = -80.0 if muted else -10.0
	return muted


func _process(delta: float) -> void:
	if _pb == null or vehicle == null:
		return
	var frames := _pb.get_frames_available()
	if frames <= 0:
		return

	var rpm := vehicle.engine_rpm
	var throttle := vehicle.throttle_in
	var boost_bar := vehicle.boost_bar
	var axles := vehicle.paved_scrub
	var scrub := maxf(axles.x, axles.y)
	# A brighter front scrub and lower rear growl distinguish the axles.
	var tire_filter := lerpf(0.075, 0.21, axles.x / maxf(axles.x + axles.y, 0.001))
	var is_dirt := vehicle.primary_surface == "dirt" or vehicle.primary_surface == "shoulder"
	var spd_01 := clampf(vehicle.speed_kmh / 140.0, 0.0, 1.0)
	var rpm_01 := clampf((rpm - 1000.0) / 6500.0, 0.0, 1.0)

	# Detect throttle lift off boost -> brief soft BOV flutter ("stu-tu-tu")
	if _prev_throttle >= 0.55 and throttle < 0.55 and _prev_boost > 0.45:
		_bov_timer = 0.26
		_bov_phase = 0.0
	_prev_throttle = throttle
	_prev_boost = boost_bar
	if _bov_timer > 0.0:
		_bov_timer = maxf(0.0, _bov_timer - delta)

	# Inline-4 firing frequency: 35 Hz idle -> 250 Hz redline
	var f0 := maxf(28.0, (rpm / 60.0) * 2.0)
	var inv_sr := 1.0 / _sample_rate

	# 2-pole SVF low-pass coefficient (smooth deep exhaust warmth, zero shrill whine!)
	var cutoff := clampf(lerpf(210.0, 580.0, rpm_01) + throttle * 140.0, 140.0, 950.0)
	var f_svf := clampf(2.0 * sin(PI * cutoff * inv_sr), 0.005, 0.35)
	var q_damp := 0.85  # ~Q=1.15 gentle warmth, never ringing

	var backfire_on := (vehicle.backfire_timer > 0.0)
	var bov_active := (_bov_timer > 0.0)
	var bov_env_base := clampf(_bov_timer / 0.26, 0.0, 1.0)

	for _i in range(frames):
		if muted:
			_pb.push_frame(Vector2.ZERO)
			continue

		_phase_eng = fmod(_phase_eng + f0 * inv_sr, 1.0)
		_phase_sub = fmod(_phase_sub + (f0 * 0.5) * inv_sr, 1.0)
		_phase_h2 = fmod(_phase_h2 + (f0 * 2.0) * inv_sr, 1.0)

		# Warm sawtooth fundamental + chesty sub-octave + modest 2nd harmonic
		var saw := (_phase_eng * 2.0 - 1.0) * 0.52
		var sub := sin(_phase_sub * TAU) * 0.34
		var h2 := sin(_phase_h2 * TAU) * 0.20
		var raw_eng := saw + sub + h2

		# Soft warm exhaust overdrive
		var driven := tanh(raw_eng * (1.25 + throttle * 1.05))

		# 2-pole State-Variable Low-Pass Filter removes harsh > 1 kHz fizz
		_svf_lp += f_svf * _svf_bp
		var hp := driven - _svf_lp - q_damp * _svf_bp
		_svf_bp += f_svf * hp
		var exh_gain := 0.24 + throttle * 0.20
		var sig := _svf_lp * exh_gain

		# Low-passed noise source reused for BOV flutter, muffled backfire & gravel
		var white := _rng.randf_range(-1.0, 1.0)
		_noise_lp += (white - _noise_lp) * 0.032  # ~220 Hz deep rumble

		# Deep muffled backfire pop (< 220 Hz)
		if backfire_on:
			sig += _noise_lp * 0.42

		# Soft BOV flutter ("stu-tu-tu" at 16 Hz, subtle & low-passed)
		if bov_active:
			_bov_phase = fmod(_bov_phase + 16.0 * inv_sr, 1.0)
			var flutter := pow(0.5 + 0.5 * sin(_bov_phase * TAU), 2.0)
			_bov_lp1 += (white - _bov_lp1) * 0.14
			_bov_lp2 += (_bov_lp1 - _bov_lp2) * 0.14
			sig += _bov_lp2 * flutter * bov_env_base * 0.095

		# Soft band-passed tire scrub noise from loaded tarmac contacts.
		if scrub > 0.001:
			_tire_lp1 += (white - _tire_lp1) * tire_filter
			_tire_lp2 += (_tire_lp1 - _tire_lp2) * tire_filter
			var bp_tire := _tire_lp1 - _tire_lp2
			sig += bp_tire * scrub * 0.24

		# Soft gravel/shoulder rumble (< 260 Hz)
		if is_dirt and spd_01 > 0.05:
			sig += _noise_lp * spd_01 * 0.36

		sig = clampf(sig, -0.72, 0.72)
		last_sample = sig
		_pb.push_frame(Vector2(sig, sig))
