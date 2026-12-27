class_name RallyAudio
extends Node

## Real-time procedural AudioStreamGenerator synthesizing:
##  - 4G63T inline-4 engine note & exhaust harmonics
##  - Turbocharger whistle + blow-off flutter on lift
##  - Tire squeal scaled by slip ratio on tarmac
##  - Shoulder/dirt gravel rumble

var vehicle: RallyVehicle
var _player: AudioStreamPlayer
var _gen: AudioStreamGenerator
var _pb: AudioStreamGeneratorPlayback

var _sample_rate: float = 22050.0
var _phase_eng: float = 0.0
var _phase_turbo: float = 0.0
var _phase_squeal: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_player = AudioStreamPlayer.new()
	_gen = AudioStreamGenerator.new()
	_gen.mix_rate = _sample_rate
	_gen.buffer_length = 0.08
	_player.stream = _gen
	_player.volume_db = -8.0
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func _process(_delta: float) -> void:
	if _pb == null or vehicle == null:
		return
	var frames := _pb.get_frames_available()
	if frames <= 0:
		return

	var rpm := vehicle.engine_rpm
	var throttle := vehicle.throttle_in
	var boost_01 := clampf(vehicle.boost_bar / 1.45, 0.0, 1.0)
	var slip := vehicle.avg_slip_ratio
	var is_dirt := (vehicle.primary_surface != "tarmac")
	var spd_01 := clampf(vehicle.speed_kmh / 120.0, 0.0, 1.0)

	# Inline-4 firing frequency = RPM / 60 * 2
	var eng_freq := maxf(28.0, (rpm / 60.0) * 2.0)
	var turbo_freq := 1400.0 + boost_01 * 2100.0
	var squeal_freq := 920.0 + slip * 260.0

	var inv_sr := 1.0 / _sample_rate
	var backfire_amp := 0.22 if vehicle.backfire_timer > 0.0 else 0.0

	for _i in range(frames):
		_phase_eng = fmod(_phase_eng + eng_freq * inv_sr, 1.0)
		_phase_turbo = fmod(_phase_turbo + turbo_freq * inv_sr, 1.0)
		_phase_squeal = fmod(_phase_squeal + squeal_freq * inv_sr, 1.0)

		# Gritty 4G63 exhaust tone (fundamental + 2nd/3rd harmonics + rasp)
		var e1 := sin(_phase_eng * TAU)
		var e2 := sin(_phase_eng * TAU * 2.0) * 0.55
		var e3 := sin(_phase_eng * TAU * 0.5) * 0.35
		var exhaust_gain := 0.14 + throttle * 0.18
		var sig := (e1 * 0.6 + e2 * 0.5 + e3 * 0.45) * exhaust_gain

		# Turbo whistle
		sig += sin(_phase_turbo * TAU) * boost_01 * 0.045

		# Tire squeal (tarmac)
		if not is_dirt and slip > 0.45 and spd_01 > 0.12:
			var sq := clampf((slip - 0.45) * 1.4, 0.0, 1.0) * spd_01
			sig += sin(_phase_squeal * TAU) * sq * 0.065

		# Gravel/shoulder noise + anti-lag pop
		var n := _rng.randf_range(-1.0, 1.0)
		if is_dirt and spd_01 > 0.05:
			sig += n * spd_01 * 0.14
		if backfire_amp > 0.0:
			sig += n * backfire_amp

		sig = clampf(sig, -0.75, 0.75)
		_pb.push_frame(Vector2(sig, sig))
