class_name CarAudio
extends Node

## Realistic GT-R audio controller supporting real recorded .wav/.ogg loops
## (engine, drift screech, turbo blow-off valve) with an upgraded real-time
## VR38DETT V6 + turbo BOV + tire scrub/drift synthesizer fallback.

@export_group("Real Audio Samples (Optional - Drop .wav/.ogg Here)")
@export var engine_loop_stream: AudioStream
@export var drift_loop_stream: AudioStream
@export var turbo_bov_stream: AudioStream

@export_group("Mix Levels (dB)")
@export var engine_volume_db: float = -6.0
@export var drift_volume_db: float = -6.5
@export var bov_volume_db: float = -7.0

@export_group("Engine Tuning")
@export var idle_rpm: float = 900.0
@export var redline_rpm: float = 7800.0
@export var mix_rate: float = 22050.0

const GEAR_MAX_SPEEDS: Array = [0.0, 58.0, 102.0, 150.0, 202.0, 258.0, 325.0]

var _vehicle: VehicleBody3D
var _wheels: Array = []

var _engine_sample_player: AudioStreamPlayer
var _drift_sample_player: AudioStreamPlayer
var _bov_sample_player: AudioStreamPlayer

var _engine_gen_player: AudioStreamPlayer
var _engine_playback: AudioStreamGeneratorPlayback
var _tire_gen_player: AudioStreamPlayer
var _tire_playback: AudioStreamGeneratorPlayback

var _current_rpm: float = 900.0
var _throttle_load: float = 0.0
var _prev_throttle_load: float = 0.0
var _boost_pressure: float = 0.0
var _bov_timer: float = 0.0
var _burble_timer: float = 0.0
var _speed_kmh: float = 0.0
var _corner_scrub_level: float = 0.0
var _drift_screech_level: float = 0.0

var _phase_main: float = 0.0
var _phase_sub: float = 0.0
var _phase_v6_a: float = 0.0
var _phase_v6_b: float = 0.0
var _phase_turbo: float = 0.0
var _phase_bov: float = 0.0
var _eng_lp: float = 0.0

var _phase_sq1: float = 0.0
var _phase_sq2: float = 0.0
var _scrub_lp: float = 0.0
var _drift_lp: float = 0.0
var _wind_lp: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_vehicle = get_parent() as VehicleBody3D
	if _vehicle == null:
		return

	_rng.randomize()
	for child: Node in _vehicle.get_children():
		if child is VehicleWheel3D:
			_wheels.append(child)

	# Use real recorded streams if assigned, otherwise activate procedural synth
	if engine_loop_stream != null:
		_engine_sample_player = AudioStreamPlayer.new()
		_engine_sample_player.name = "EngineSample"
		_engine_sample_player.stream = engine_loop_stream
		_engine_sample_player.volume_db = engine_volume_db
		add_child(_engine_sample_player)
		_engine_sample_player.play()
	else:
		_engine_gen_player = _create_generator_player("EngineSynth", engine_volume_db)
		_engine_playback = _engine_gen_player.get_stream_playback() as AudioStreamGeneratorPlayback

	if drift_loop_stream != null:
		_drift_sample_player = AudioStreamPlayer.new()
		_drift_sample_player.name = "DriftSample"
		_drift_sample_player.stream = drift_loop_stream
		_drift_sample_player.volume_db = -60.0
		add_child(_drift_sample_player)
		_drift_sample_player.play()
	else:
		_tire_gen_player = _create_generator_player("TireSynth", drift_volume_db)
		_tire_playback = _tire_gen_player.get_stream_playback() as AudioStreamGeneratorPlayback

	if turbo_bov_stream != null:
		_bov_sample_player = AudioStreamPlayer.new()
		_bov_sample_player.name = "TurboBOVSample"
		_bov_sample_player.stream = turbo_bov_stream
		_bov_sample_player.volume_db = bov_volume_db
		add_child(_bov_sample_player)


func _physics_process(delta: float) -> void:
	if _vehicle == null:
		return

	var vel: Vector3 = _vehicle.linear_velocity
	_speed_kmh = vel.length() * 3.6
	var raw_load: float = clampf(absf(_vehicle.engine_force) / 2800.0, 0.0, 1.0)
	_prev_throttle_load = _throttle_load
	_throttle_load = lerpf(_throttle_load, raw_load, 1.0 - exp(-10.0 * delta))

	var target_rpm: float = _compute_target_rpm(_speed_kmh, _throttle_load)
	var rpm_rate: float = 12.0 if target_rpm > _current_rpm else 6.0
	_current_rpm = lerpf(_current_rpm, target_rpm, 1.0 - exp(-rpm_rate * delta))

	# Build twin-turbo boost under throttle and trigger BOV flutter on lift-off
	var rpm_norm: float = clampf((_current_rpm - idle_rpm) / (redline_rpm - idle_rpm), 0.0, 1.0)
	var target_boost: float = clampf((rpm_norm - 0.22) * 1.4, 0.0, 1.0) * _throttle_load
	_boost_pressure = lerpf(_boost_pressure, target_boost, 1.0 - exp(-5.5 * delta))

	if _prev_throttle_load > 0.45 and _throttle_load < 0.25 and _boost_pressure > 0.32 and _bov_timer <= 0.0:
		_bov_timer = 0.42
		_burble_timer = 0.55
		if _bov_sample_player != null:
			_bov_sample_player.pitch_scale = _rng.randf_range(0.94, 1.08)
			_bov_sample_player.play()

	_bov_timer = maxf(_bov_timer - delta, 0.0)
	_burble_timer = maxf(_burble_timer - delta, 0.0)

	# Detect tire cornering load (soft rubber scrub) vs real drift screech
	var local_vel: Vector3 = _vehicle.global_basis.inverse() * vel
	var lateral_speed: float = absf(local_vel.x)
	var max_skid: float = 0.0
	var grounded_any: bool = false

	for wheel_var: Variant in _wheels:
		var wheel: VehicleWheel3D = wheel_var as VehicleWheel3D
		if wheel != null and wheel.is_in_contact():
			grounded_any = true
			var s: float = 1.0 - clampf(wheel.get_skidinfo(), 0.0, 1.0)
			if s > max_skid:
				max_skid = s

	var target_scrub: float = 0.0
	var target_drift: float = 0.0
	if grounded_any and _speed_kmh > 14.0:
		# Subtle low-frequency tire bite/scrub when cornering briskly (zero harsh squeak)
		var turn_bite: float = absf(_vehicle.steering) * clampf((_speed_kmh - 38.0) / 110.0, 0.0, 1.0)
		target_scrub = clampf(turn_bite * 0.75 + clampf(lateral_speed / 8.0, 0.0, 0.6), 0.0, 1.0)

		# Real drift screech only during brake-drift, hard braking, or big sideways slides
		var slide_factor: float = clampf((lateral_speed - 3.6) / 6.0, 0.0, 1.0)
		var brake_factor: float = 0.75 if (_vehicle.brake > 15.0 and _speed_kmh > 24.0) else 0.0
		var slip_factor: float = clampf((max_skid - 0.34) / 0.45, 0.0, 1.0)
		var ctrl_drift: float = 0.0
		if _vehicle is CarController:
			var cc := _vehicle as CarController
			ctrl_drift = cc.drift_intensity if cc.is_drifting else 0.0
		target_drift = clampf(maxf(maxf(slide_factor, brake_factor), maxf(slip_factor, ctrl_drift)), 0.0, 1.0)

	_corner_scrub_level = lerpf(_corner_scrub_level, target_scrub, 1.0 - exp(-10.0 * delta))
	var drift_rate: float = 15.0 if target_drift > _drift_screech_level else 8.0
	_drift_screech_level = lerpf(_drift_screech_level, target_drift, 1.0 - exp(-drift_rate * delta))

	# Update sample-based players if real .wav/.ogg streams were assigned
	if _engine_sample_player != null:
		_engine_sample_player.pitch_scale = lerpf(0.58, 2.15, rpm_norm)
		_engine_sample_player.volume_db = engine_volume_db + lerpf(-4.0, 2.5, _throttle_load)

	if _drift_sample_player != null:
		if _drift_screech_level > 0.03:
			_drift_sample_player.volume_db = lerpf(-32.0, drift_volume_db, _drift_screech_level)
			_drift_sample_player.pitch_scale = lerpf(0.90, 1.15, clampf(_speed_kmh / 140.0, 0.0, 1.0))
		else:
			_drift_sample_player.volume_db = -60.0


func _process(_delta: float) -> void:
	if _engine_playback != null:
		_fill_engine_buffer()
	if _tire_playback != null:
		_fill_tire_buffer()


func _create_generator_player(node_name: String, vol_db: float) -> AudioStreamPlayer:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = mix_rate
	gen.buffer_length = 0.08

	var player := AudioStreamPlayer.new()
	player.name = node_name
	player.stream = gen
	player.volume_db = vol_db
	add_child(player)
	player.play()
	return player


func _compute_target_rpm(speed_kmh: float, load: float) -> float:
	if speed_kmh < 2.0:
		return idle_rpm + load * 2800.0

	var gear: int = 1
	for g: int in range(1, GEAR_MAX_SPEEDS.size()):
		if speed_kmh <= float(GEAR_MAX_SPEEDS[g]):
			gear = g
			break
		gear = g

	var prev_max: float = float(GEAR_MAX_SPEEDS[gear - 1]) * 0.65
	var curr_max: float = float(GEAR_MAX_SPEEDS[gear])
	var gear_t: float = clampf((speed_kmh - prev_max) / maxf(curr_max - prev_max, 1.0), 0.0, 1.0)
	var base_rpm: float = lerpf(idle_rpm + 1200.0, redline_rpm, gear_t)
	return clampf(base_rpm + load * 450.0, idle_rpm, redline_rpm)


func _fill_engine_buffer() -> void:
	var frames: int = _engine_playback.get_frames_available()
	if frames <= 0:
		return

	# VR38DETT 3.8L Twin-Turbo V6 exhaust harmonic profile
	var base_freq: float = (_current_rpm / 60.0) * 1.95
	var inv_rate: float = 1.0 / mix_rate
	var inc_sub: float = (base_freq * 0.5) * inv_rate
	var inc_main: float = base_freq * inv_rate
	var inc_v6_a: float = (base_freq * 1.5) * inv_rate
	var inc_v6_b: float = (base_freq * 2.5) * inv_rate

	var rpm_norm: float = clampf((_current_rpm - idle_rpm) / (redline_rpm - idle_rpm), 0.0, 1.0)
	var inc_turbo: float = lerpf(1500.0, 3600.0, rpm_norm) * inv_rate
	var turbo_gain: float = _boost_pressure * 0.075
	var wind_gain: float = clampf((_speed_kmh - 65.0) / 170.0, 0.0, 1.0) * 0.13
	var drive: float = lerpf(1.4, 2.75, _throttle_load)
	var master_gain: float = lerpf(0.26, 0.46, _throttle_load * 0.65 + rpm_norm * 0.35)
	var lp_alpha: float = lerpf(0.18, 0.52, _throttle_load * 0.6 + rpm_norm * 0.4)

	var bov_active: bool = _bov_timer > 0.0 and _bov_sample_player == null
	var inc_bov: float = 18.0 * inv_rate

	for _i: int in range(frames):
		var pulse_sub: float = sin(_phase_sub * TAU) * 0.48
		var pulse_main: float = sin(_phase_main * TAU) * 0.50
		var pulse_a: float = sin(_phase_v6_a * TAU) * (0.26 + _throttle_load * 0.22)
		var pulse_b: float = sin(_phase_v6_b * TAU) * (0.10 + rpm_norm * 0.16)

		var raw_eng: float = (pulse_sub + pulse_main + pulse_a + pulse_b) * drive
		var sat_eng: float = raw_eng / (1.0 + absf(raw_eng))
		_eng_lp = lerpf(_eng_lp, sat_eng, lp_alpha)

		var white: float = _rng.randf_range(-1.0, 1.0)
		_wind_lp = lerpf(_wind_lp, white, 0.09)

		# Turbo blow-off valve flutter ("psshh-tutu") on throttle lift
		var bov_sig: float = 0.0
		if bov_active:
			var flutter: float = 0.5 + 0.5 * sin(_phase_bov * TAU)
			bov_sig = white * flutter * (_bov_timer / 0.42) * 0.18

		# Subtle exhaust overrun burble on decel
		var burble_sig: float = 0.0
		if _burble_timer > 0.0 and _throttle_load < 0.15 and _rng.randf() < 0.004:
			burble_sig = _rng.randf_range(-0.35, 0.35) * (_burble_timer / 0.55)

		var turbo: float = sin(_phase_turbo * TAU) * turbo_gain
		var sample: float = clampf(
			_eng_lp * master_gain + turbo + bov_sig + burble_sig + _wind_lp * wind_gain,
			-0.95,
			0.95
		)
		_engine_playback.push_frame(Vector2(sample, sample))

		_phase_sub = fposmod(_phase_sub + inc_sub, 1.0)
		_phase_main = fposmod(_phase_main + inc_main, 1.0)
		_phase_v6_a = fposmod(_phase_v6_a + inc_v6_a, 1.0)
		_phase_v6_b = fposmod(_phase_v6_b + inc_v6_b, 1.0)
		_phase_turbo = fposmod(_phase_turbo + inc_turbo, 1.0)
		_phase_bov = fposmod(_phase_bov + inc_bov, 1.0)


func _fill_tire_buffer() -> void:
	var frames: int = _tire_playback.get_frames_available()
	if frames <= 0:
		return

	if _drift_screech_level < 0.02 and _corner_scrub_level < 0.02:
		for _i: int in range(frames):
			_tire_playback.push_frame(Vector2.ZERO)
		return

	var inv_rate: float = 1.0 / mix_rate
	var pitch_shift: float = lerpf(0.90, 1.18, clampf(_speed_kmh / 140.0, 0.0, 1.0))
	var inc_1: float = 610.0 * pitch_shift * inv_rate
	var inc_2: float = 945.0 * pitch_shift * inv_rate
	var scrub_gain: float = _corner_scrub_level * 0.14
	var drift_gain: float = _drift_screech_level * 0.38

	for _i: int in range(frames):
		var white: float = _rng.randf_range(-1.0, 1.0)
		# Low-pass asphalt tire-bite scrub during fast turns (smooth, no beeping)
		_scrub_lp = lerpf(_scrub_lp, white, 0.07)
		# Gritty rubber-on-tarmac drift friction + subtle dual-band squeal
		_drift_lp = lerpf(_drift_lp, white, 0.24)
		var squeal: float = sin(_phase_sq1 * TAU) * 0.45 + sin(_phase_sq2 * TAU) * 0.28
		var drift_raw: float = (_drift_lp * 0.72 + squeal * 0.38) * 1.3
		var drift_shaped: float = drift_raw / (1.0 + absf(drift_raw))

		var sample: float = clampf(_scrub_lp * scrub_gain + drift_shaped * drift_gain, -0.9, 0.9)
		_tire_playback.push_frame(Vector2(sample, sample))

		_phase_sq1 = fposmod(_phase_sq1 + inc_1, 1.0)
		_phase_sq2 = fposmod(_phase_sq2 + inc_2, 1.0)
