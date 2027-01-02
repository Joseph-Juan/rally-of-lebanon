class_name CarAudioSpec
extends Resource

## Data-driven vehicle audio configuration.
## Adding a new car (I3, I4, Boxer-4, I5, I6, V8) requires only assigning or
## customizing a CarAudioSpec without changing RallyAudio synthesis code.
##
## Engine excitation concepts adapted in original GDScript from Baldan et al.
## (2015) and DasEtwas/enginesound (MIT; see licenses/enginesound-MIT.txt).
## Dual Engine/Induction + Exhaust load-mixing follows BeamNG SoundConfig docs.

# Engine & manifold topology (crank_offsets normalized 0..1 across 720 deg Otto cycle)
@export var cylinder_count: int = 4
@export var crank_offsets: PackedFloat32Array = PackedFloat32Array([0.0, 0.25, 0.50, 0.75])
@export var runner_delays_ms: PackedFloat32Array = PackedFloat32Array([0.85, 0.52, 0.58, 0.90])
@export var cyl_gains: PackedFloat32Array = PackedFloat32Array([1.0, 0.90, 0.96, 0.87])
@export var ignition_width: float = 0.082
@export var piston_factor: float = 0.42
@export var ignition_factor: float = 1.0
@export var valve_shift_intake: float = 0.02
@export var valve_shift_exhaust: float = -0.03

# Dual continuous layers (Engine/Induction + Exhaust) & load mixing
@export_file("*.bin") var recorded_bank: String = ""
@export var engine_gain: float = 0.24
@export var exhaust_gain: float = 0.42
@export var on_load_gain: float = 1.00
@export var off_load_gain: float = 0.36
@export var min_load_mix: float = 0.10
@export var max_load_mix: float = 0.90
@export var intake_freq_hz: Vector2 = Vector2(540.0, 1480.0)
@export var intake_q: float = 2.1
@export var exhaust_cutoff_hz: Vector2 = Vector2(225.0, 1380.0)
@export var exhaust_q: float = 1.25
@export var exhaust_drive: float = 1.55
@export var muffler_delay_ms: float = 2.85
@export var muffler_feedback: float = -0.28
@export var body_boom_hz: float = 126.0

# Forced induction, afterfire, gearbox, tires & chassis
@export var turbo_whistle_gain: float = 0.024
@export var turbo_freq_hz: Vector2 = Vector2(2350.0, 4200.0)
@export var bov_flutter_gain: float = 0.115
@export var bov_flutter_hz: Vector2 = Vector2(14.0, 7.0)
@export var afterfire_gain: float = 0.40
@export var overrun_burble: float = 0.28
@export var gearbox_whine_gain: float = 0.025
@export var gearbox_tooth_hz_per_mps: float = 15.5
@export var tire_squeal_pitch_scale: float = 1.00
@export var tire_scrub_gain: float = 1.00
@export var chassis_thump_hz: float = 74.0


func bake_tables(lut_size: int = 512) -> Dictionary:
	## Pre-bake one 720 deg Otto cycle excitation table per layer so runtime
	## playback is O(1) regardless of cylinder count with zero allocations.
	var n: int = maxi(lut_size, 64)
	var count: int = maxi(cylinder_count, 1)
	var ex_load := PackedFloat32Array()
	var ex_coast := PackedFloat32Array()
	var in_load := PackedFloat32Array()
	ex_load.resize(n)
	ex_coast.resize(n)
	in_load.resize(n)

	var ig_w: float = maxf(ignition_width, 0.02)
	for i in n:
		var theta: float = float(i) / float(n)
		var sum_ex_load: float = 0.0
		var sum_ex_coast: float = 0.0
		var sum_in_load: float = 0.0
		for c in count:
			var base_off: float = crank_offsets[c] if c < crank_offsets.size() else float(c) / float(count)
			var delay_ms: float = runner_delays_ms[c] if c < runner_delays_ms.size() else 0.70
			var c_gain: float = cyl_gains[c] if c < cyl_gains.size() else 1.0
			# Reference manifold transit at 3500 RPM (1 Otto cycle = 34.2857 ms).
			var c_pos: float = fposmod(theta + base_off - (delay_ms / 34.2857), 1.0)
			var piston: float = cos(c_pos * 4.0 * PI) * piston_factor
			var ign: float = 0.0
			if c_pos > 0.5 and c_pos < 0.5 + ig_w:
				var u: float = (c_pos - 0.5) / ig_w
				ign = sin(PI * u) * exp(-1.8 * u) * ignition_factor
			var ex_phase: float = fposmod(c_pos + valve_shift_exhaust, 1.0)
			var ex_v: float = 0.0
			if ex_phase > 0.72 and ex_phase < 1.0:
				ex_v = sin(PI * ((ex_phase - 0.72) / 0.28))
			var in_phase: float = fposmod(c_pos + valve_shift_intake, 1.0)
			var in_v: float = 0.0
			if in_phase > 0.0 and in_phase < 0.28:
				in_v = sin(PI * (in_phase / 0.28))
			var cyl_ex_on: float = ign * 1.45 + ex_v * (0.16 + 0.24 * piston) + piston * 0.20
			var cyl_ex_off: float = piston * 0.55 + ex_v * 0.16 + ign * 0.18
			var cyl_in_on: float = in_v * (0.75 + 0.45 * absf(piston)) + piston * 0.18
			sum_ex_load += cyl_ex_on * c_gain
			sum_ex_coast += cyl_ex_off * c_gain
			sum_in_load += cyl_in_on * c_gain
		ex_load[i] = sum_ex_load
		ex_coast[i] = sum_ex_coast
		in_load[i] = sum_in_load

	return {
		"exhaust_load": _normalize_dc_peak(ex_load),
		"exhaust_coast": _normalize_dc_peak(ex_coast),
		"intake_load": _normalize_dc_peak(in_load),
	}


static func _normalize_dc_peak(buf: PackedFloat32Array) -> PackedFloat32Array:
	var n: int = buf.size()
	if n == 0:
		return buf
	var mean: float = 0.0
	for i in n:
		mean += buf[i]
	mean /= float(n)
	var peak: float = 0.0
	for i in n:
		var v: float = buf[i] - mean
		buf[i] = v
		peak = maxf(peak, absf(v))
	if peak > 0.00001:
		var inv: float = 1.0 / peak
		for i in n:
			buf[i] *= inv
	return buf


static func create_turbo_i4_rally() -> CarAudioSpec:
	# Evo VIII 2.0T Group N rally inline-4
	var a := CarAudioSpec.new()
	a.recorded_bank = "res://assets/audio/evo_i4.bin"
	return a


static func create_na_i4_screamer() -> CarAudioSpec:
	# Hatch 1.6 16v naturally aspirated high-revving inline-4
	var a := CarAudioSpec.new()
	a.engine_gain = 0.31
	a.exhaust_gain = 0.39
	a.ignition_width = 0.064
	a.intake_freq_hz = Vector2(640.0, 1820.0)
	a.intake_q = 2.5
	a.exhaust_cutoff_hz = Vector2(265.0, 1780.0)
	a.muffler_delay_ms = 2.05
	a.muffler_feedback = -0.33
	a.turbo_whistle_gain = 0.0
	a.bov_flutter_gain = 0.0
	a.afterfire_gain = 0.26
	a.gearbox_whine_gain = 0.029
	a.tire_squeal_pitch_scale = 1.05
	return a


static func create_na_sport_coupe() -> CarAudioSpec:
	# Coupe 2.4 naturally aspirated RWD sport coupe
	var a := CarAudioSpec.new()
	a.engine_gain = 0.26
	a.exhaust_gain = 0.44
	a.ignition_width = 0.092
	a.piston_factor = 0.50
	a.runner_delays_ms = PackedFloat32Array([1.05, 0.55, 0.65, 1.12])
	a.exhaust_cutoff_hz = Vector2(205.0, 1520.0)
	a.muffler_delay_ms = 3.25
	a.body_boom_hz = 112.0
	a.turbo_whistle_gain = 0.0
	a.bov_flutter_gain = 0.0
	a.afterfire_gain = 0.30
	a.overrun_burble = 0.32
	a.tire_squeal_pitch_scale = 0.96
	return a


static func create_boxer4_turbo_rally() -> CarAudioSpec:
	# Unequal-length header flat-4 (classic STI rumble: bank 1 long, bank 2 short)
	var a := CarAudioSpec.new()
	a.cylinder_count = 4
	a.crank_offsets = PackedFloat32Array([0.0, 0.25, 0.50, 0.75])
	a.runner_delays_ms = PackedFloat32Array([1.85, 0.42, 1.70, 0.48])
	a.cyl_gains = PackedFloat32Array([1.08, 0.86, 0.92, 0.84])
	a.ignition_width = 0.095
	a.exhaust_cutoff_hz = Vector2(200.0, 1260.0)
	a.muffler_delay_ms = 3.45
	a.body_boom_hz = 108.0
	a.turbo_whistle_gain = 0.025
	a.bov_flutter_gain = 0.12
	return a


static func create_inline3_turbo_rally4() -> CarAudioSpec:
	# Modern Rally4 / GR Yaris style 3-cylinder turbo
	var a := CarAudioSpec.new()
	a.cylinder_count = 3
	a.crank_offsets = PackedFloat32Array([0.0, 0.3333333, 0.6666667])
	a.runner_delays_ms = PackedFloat32Array([0.75, 0.52, 0.88])
	a.cyl_gains = PackedFloat32Array([1.0, 0.92, 0.95])
	a.ignition_width = 0.088
	a.exhaust_cutoff_hz = Vector2(220.0, 1460.0)
	a.muffler_delay_ms = 2.65
	a.turbo_whistle_gain = 0.026
	a.bov_flutter_gain = 0.105
	return a


static func create_inline6_sport() -> CarAudioSpec:
	# Naturally aspirated 6-cylinder sport touring car
	var a := CarAudioSpec.new()
	a.cylinder_count = 6
	a.crank_offsets = PackedFloat32Array([0.0, 0.1666667, 0.3333333, 0.5, 0.6666667, 0.8333333])
	a.runner_delays_ms = PackedFloat32Array([0.90, 0.72, 0.55, 0.55, 0.72, 0.90])
	a.cyl_gains = PackedFloat32Array([1.0, 0.94, 0.97, 0.93, 0.96, 0.91])
	a.ignition_width = 0.072
	a.piston_factor = 0.34
	a.intake_freq_hz = Vector2(680.0, 1900.0)
	a.exhaust_cutoff_hz = Vector2(255.0, 1850.0)
	a.muffler_delay_ms = 2.40
	a.turbo_whistle_gain = 0.0
	a.bov_flutter_gain = 0.0
	a.afterfire_gain = 0.28
	return a
