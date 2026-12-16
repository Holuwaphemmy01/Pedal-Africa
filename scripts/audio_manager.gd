extends Node
## Autoload singleton synthesizing mobile-friendly 22050 Hz 16-bit mono WAV SFX
## and managing pooled AudioStreamPlayer channels plus mute persistence.

signal mute_changed(is_muted: bool)
signal music_mute_changed(is_music_muted: bool)

const MIX_RATE: int = 22050
const SFX_POOL_SIZE: int = 6
const DANFO_HORN_COOLDOWN: float = 4.0
const STAMINA_WARN_COOLDOWN: float = 0.35
const BUMP_COOLDOWN: float = 0.14

const SAVE_PATH: String = "user://pedal_africa_save.cfg"
const SAVE_SECTION: String = "audio"
const SAVE_KEY_MUTED: String = "audio_muted"
const SAVE_KEY_MUSIC_MUTED: String = "music_muted"

const BUS_INDEX: int = 0
const MUSIC_BUS_NAME: String = "Music"
const MUSIC_BASE_DB: float = -6.0
const MUSIC_DUCK_DB: float = -10.0
const SILENT_DB: float = -52.0
const MUSIC_TRACK_PATHS: Array[String] = [
	"res://audio/music/afrobeat_race_loop.mp3",
	"res://audio/music/afrobeat_race_loop.ogg",
]

var muted: bool = false
var music_muted: bool = false

var _music_bus_index: int = -1
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_idx: int = 0

var _music_player: AudioStreamPlayer
var _music_duck_tween: Tween = null
var _pedal_loop_player: AudioStreamPlayer
var _coast_loop_player: AudioStreamPlayer
var _draft_loop_player: AudioStreamPlayer

var _buf_countdown_tick: AudioStream
var _buf_countdown_go: AudioStream
var _buf_pedal_hum: AudioStream
var _buf_freewheel_click: AudioStream
var _buf_draft_wind: AudioStream
var _buf_sprint_burst: AudioStream
var _buf_stamina_warn: AudioStream
var _buf_bump: AudioStream
var _buf_danfo_horn: AudioStream
var _buf_finish_podium: AudioStream
var _buf_finish_standard: AudioStream
var _buf_ui_click: AudioStream

var _draft_active: bool = false
var _draft_fade: float = 0.0
var _danfo_horn_timer: float = 0.0
var _stamina_warn_timer: float = 0.0
var _bump_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_music_bus()
	_build_streams()
	_build_players()
	_build_music_player()
	_load_mute_state()


func _exit_tree() -> void:
	if _music_duck_tween and _music_duck_tween.is_running():
		_music_duck_tween.kill()
	_music_duck_tween = null
	stop_ride_loops()
	if _music_player:
		_music_player.stop()
		_music_player.stream = null


func _ensure_music_bus() -> void:
	var idx: int = AudioServer.get_bus_index(MUSIC_BUS_NAME)
	if idx == -1:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, MUSIC_BUS_NAME)
		AudioServer.set_bus_send(idx, "Master")
	_music_bus_index = idx


func _build_music_player() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.bus = MUSIC_BUS_NAME
	_music_player.volume_db = MUSIC_BASE_DB
	add_child(_music_player)

	for path in MUSIC_TRACK_PATHS:
		if ResourceLoader.exists(path):
			var stream := ResourceLoader.load(path) as AudioStream
			if stream:
				if stream is AudioStreamMP3:
					(stream as AudioStreamMP3).loop = true
				elif stream is AudioStreamOggVorbis:
					(stream as AudioStreamOggVorbis).loop = true
				_music_player.stream = stream
				_music_player.play()
				break


func _process(delta: float) -> void:
	if _danfo_horn_timer > 0.0:
		_danfo_horn_timer = maxf(0.0, _danfo_horn_timer - delta)
	if _stamina_warn_timer > 0.0:
		_stamina_warn_timer = maxf(0.0, _stamina_warn_timer - delta)
	if _bump_timer > 0.0:
		_bump_timer = maxf(0.0, _bump_timer - delta)

	# Smooth fade for slipstream wind loop
	var target_draft: float = 1.0 if _draft_active else 0.0
	if not is_equal_approx(_draft_fade, target_draft):
		var fade_rate: float = 5.5 if _draft_active else 3.8
		_draft_fade = move_toward(_draft_fade, target_draft, fade_rate * delta)

	if _draft_loop_player:
		if _draft_fade > 0.01:
			if not _draft_loop_player.playing:
				_draft_loop_player.play()
			_draft_loop_player.volume_db = lerpf(-34.0, -10.5, _draft_fade)
		elif _draft_loop_player.playing:
			_draft_loop_player.stop()


func _build_players() -> void:
	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "SfxPlayer_%d" % i
		p.bus = "Master"
		add_child(p)
		_sfx_pool.append(p)

	_pedal_loop_player = AudioStreamPlayer.new()
	_pedal_loop_player.name = "PedalLoopPlayer"
	_pedal_loop_player.stream = _buf_pedal_hum
	_pedal_loop_player.volume_db = SILENT_DB
	add_child(_pedal_loop_player)

	_coast_loop_player = AudioStreamPlayer.new()
	_coast_loop_player.name = "CoastLoopPlayer"
	_coast_loop_player.stream = _buf_freewheel_click
	_coast_loop_player.volume_db = SILENT_DB
	add_child(_coast_loop_player)

	_draft_loop_player = AudioStreamPlayer.new()
	_draft_loop_player.name = "DraftLoopPlayer"
	_draft_loop_player.stream = _buf_draft_wind
	_draft_loop_player.volume_db = SILENT_DB
	add_child(_draft_loop_player)


func _build_streams() -> void:
	_buf_countdown_tick = _load_or_synth("countdown_tick", _synth_countdown_tick)
	_buf_countdown_go = _load_or_synth("countdown_go", _synth_countdown_go)
	_buf_pedal_hum = _load_or_synth("pedal_hum", _synth_pedal_hum)
	_buf_freewheel_click = _load_or_synth("freewheel_click", _synth_freewheel_click)
	_buf_draft_wind = _load_or_synth("draft_wind", _synth_draft_wind)
	_buf_sprint_burst = _load_or_synth("sprint_burst", _synth_sprint_burst)
	_buf_stamina_warn = _load_or_synth("stamina_warn", _synth_stamina_warn)
	_buf_bump = _load_or_synth("bump", _synth_bump)
	_buf_danfo_horn = _load_or_synth("danfo_horn", _synth_danfo_horn)
	_buf_finish_podium = _load_or_synth("finish_podium", _synth_finish_podium)
	_buf_finish_standard = _load_or_synth("finish_standard", _synth_finish_standard)
	_buf_ui_click = _load_or_synth("ui_click", _synth_ui_click)


func _load_or_synth(base_name: String, synth_fn: Callable) -> AudioStream:
	for ext in [".ogg", ".wav"]:
		var res_path: String = "res://audio/%s%s" % [base_name, ext]
		if ResourceLoader.exists(res_path):
			var loaded := ResourceLoader.load(res_path) as AudioStream
			if loaded:
				return loaded
	return synth_fn.call()


func _play_one_shot(stream: AudioStream, volume_db: float = -6.0, pitch_scale: float = 1.0) -> void:
	if not stream or _sfx_pool.is_empty():
		return
	var player: AudioStreamPlayer = _sfx_pool[_sfx_pool_idx]
	_sfx_pool_idx = (_sfx_pool_idx + 1) % _sfx_pool.size()
	player.stop()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	player.play()


## Plays crisp 520 Hz countdown tone for 3/2/1, or bright dual-tone chord for GO! (step == 0).
func play_countdown(step: int) -> void:
	if step <= 0:
		_play_one_shot(_buf_countdown_go, -5.0, 1.0)
	else:
		_play_one_shot(_buf_countdown_tick, -7.0, 1.0)


## Updates continuous chain/tire hum (pedaling) and freewheel clicking (coasting) from speed_ratio.
func update_ride_audio(speed_ratio: float, is_pedaling: bool, is_sprinting: bool) -> void:
	var ratio: float = clampf(speed_ratio, 0.0, 1.35)
	if ratio <= 0.02:
		if _pedal_loop_player and _pedal_loop_player.playing:
			_pedal_loop_player.stop()
		if _coast_loop_player and _coast_loop_player.playing:
			_coast_loop_player.stop()
		return

	var active_drive: bool = is_pedaling or is_sprinting
	if _pedal_loop_player:
		if not _pedal_loop_player.playing:
			_pedal_loop_player.play()
		var target_pedal_db: float = lerpf(-28.0, -14.5 if is_sprinting else -18.0, clampf(ratio, 0.0, 1.0))
		if not active_drive:
			target_pedal_db -= 9.5
		_pedal_loop_player.volume_db = lerpf(_pedal_loop_player.volume_db, target_pedal_db, 0.22)
		var base_pitch: float = lerpf(0.75, 1.28, clampf(ratio, 0.0, 1.0))
		if is_sprinting:
			base_pitch *= 1.10
		_pedal_loop_player.pitch_scale = lerpf(_pedal_loop_player.pitch_scale, base_pitch, 0.20)

	if _coast_loop_player:
		if not _coast_loop_player.playing:
			_coast_loop_player.play()
		var target_coast_db: float = SILENT_DB
		if not active_drive:
			target_coast_db = lerpf(-30.0, -17.5, clampf(ratio, 0.0, 1.0))
		_coast_loop_player.volume_db = lerpf(_coast_loop_player.volume_db, target_coast_db, 0.25)
		_coast_loop_player.pitch_scale = lerpf(0.70, 1.45, clampf(ratio, 0.0, 1.0))


## Fades the band-passed slipstream wind loop in or out.
func set_drafting_audio(active: bool) -> void:
	_draft_active = active


## Immediately stops all continuous ride and slipstream loops (used on pause, finish, reset).
func stop_ride_loops() -> void:
	_draft_active = false
	_draft_fade = 0.0
	if _pedal_loop_player:
		_pedal_loop_player.stop()
		_pedal_loop_player.volume_db = SILENT_DB
	if _coast_loop_player:
		_coast_loop_player.stop()
		_coast_loop_player.volume_db = SILENT_DB
	if _draft_loop_player:
		_draft_loop_player.stop()
		_draft_loop_player.volume_db = SILENT_DB


## Plays energetic upward whoosh when triggering Sprint.
func play_sprint_burst() -> void:
	_play_one_shot(_buf_sprint_burst, -6.5, 1.0)


## Plays subtle muted double-pulse when Sprint is tapped below 20% stamina.
func play_stamina_warn() -> void:
	if _stamina_warn_timer > 0.0:
		return
	_stamina_warn_timer = STAMINA_WARN_COOLDOWN
	_play_one_shot(_buf_stamina_warn, -9.0, 1.0)


## Plays low impact thud when grazing a barrier, vehicle, or rival.
func play_bump() -> void:
	if _bump_timer > 0.0:
		return
	_bump_timer = BUMP_COOLDOWN
	_play_one_shot(_buf_bump, -5.5, randf_range(0.94, 1.06))


## Plays a two-tone Lagos Danfo horn pulse with a 4s cooldown.
func play_danfo_horn() -> void:
	if _danfo_horn_timer > 0.0:
		return
	_danfo_horn_timer = DANFO_HORN_COOLDOWN
	_play_one_shot(_buf_danfo_horn, -8.5, randf_range(0.97, 1.04))


## Plays ascending 3-note finish fanfare when crossing the finish line.
func play_finish(is_podium: bool) -> void:
	var stream: AudioStream = _buf_finish_podium if is_podium else _buf_finish_standard
	_play_one_shot(stream, -4.5, 1.0)


## Plays crisp tactile click for HUD and menu buttons.
func play_ui_click() -> void:
	_play_one_shot(_buf_ui_click, -9.0, 1.0)


## Smoothly ducks race music by ~4 dB during countdown and finish fanfare, or restores full level.
func set_music_ducked(ducked: bool, fade_duration: float = 0.28) -> void:
	if not _music_player:
		return
	var target_db: float = MUSIC_DUCK_DB if ducked else MUSIC_BASE_DB
	if _music_duck_tween and _music_duck_tween.is_running():
		_music_duck_tween.kill()
	_music_duck_tween = create_tween()
	_music_duck_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_music_duck_tween.tween_property(_music_player, "volume_db", target_db, maxf(0.05, fade_duration))


func is_muted() -> bool:
	return muted


func set_muted(value: bool) -> void:
	muted = value
	AudioServer.set_bus_mute(BUS_INDEX, muted)
	_save_mute_state()
	mute_changed.emit(muted)


func toggle_mute() -> bool:
	set_muted(not muted)
	if not muted:
		play_ui_click()
	return muted


func is_music_muted() -> bool:
	return music_muted


func set_music_muted(value: bool) -> void:
	music_muted = value
	if _music_bus_index != -1:
		AudioServer.set_bus_mute(_music_bus_index, music_muted)
	_save_mute_state()
	music_mute_changed.emit(music_muted)


func toggle_music_mute() -> bool:
	set_music_muted(not music_muted)
	play_ui_click()
	return music_muted


func _load_mute_state() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		muted = bool(cfg.get_value(SAVE_SECTION, SAVE_KEY_MUTED, false))
		music_muted = bool(cfg.get_value(SAVE_SECTION, SAVE_KEY_MUSIC_MUTED, false))
	else:
		muted = false
		music_muted = false
	AudioServer.set_bus_mute(BUS_INDEX, muted)
	if _music_bus_index != -1:
		AudioServer.set_bus_mute(_music_bus_index, music_muted)
	mute_changed.emit(muted)
	music_mute_changed.emit(music_muted)


func _save_mute_state() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value(SAVE_SECTION, SAVE_KEY_MUTED, muted)
	cfg.set_value(SAVE_SECTION, SAVE_KEY_MUSIC_MUTED, music_muted)
	cfg.save(SAVE_PATH)


# --- Procedural 22050 Hz 16-bit Mono AudioStreamWAV Generators ---

func _make_wav(samples: PackedFloat32Array, loop_forward: bool = false) -> AudioStreamWAV:
	var n: int = samples.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var s: int = clampi(roundi(samples[i] * 32767.0), -32768, 32767)
		bytes.encode_s16(i * 2, s)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = bytes
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if loop_forward else AudioStreamWAV.LOOP_DISABLED
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


func _synth_countdown_tick() -> AudioStreamWAV:
	var dur: float = 0.14
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = minf(1.0, t / 0.008) * exp(-t * 14.0)
		var sig: float = 0.78 * sin(TAU * 520.0 * t) + 0.14 * sin(TAU * 1040.0 * t)
		buf[i] = sig * env * 0.65
	return _make_wav(buf)


func _synth_countdown_go() -> AudioStreamWAV:
	var dur: float = 0.32
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = minf(1.0, t / 0.010) * exp(-t * 7.5)
		var sig: float = 0.52 * sin(TAU * 780.0 * t) + 0.48 * sin(TAU * 1040.0 * t)
		buf[i] = sig * env * 0.70
	return _make_wav(buf)


func _synth_pedal_hum() -> AudioStreamWAV:
	# 0.80 s seamless loop: warm road tire hum + subtle chain cadence overtone
	var dur: float = 0.80
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4041
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		# Exact integer cycles over 0.80s (60 Hz = 48 cycles, 120 Hz = 96 cycles, 5 Hz cadence = 4 cycles)
		var hum: float = 0.55 * sin(TAU * 60.0 * t) + 0.25 * sin(TAU * 120.0 * t) + 0.12 * sin(TAU * 180.0 * t)
		var mod: float = 0.82 + 0.18 * sin(TAU * 5.0 * t)
		var n_raw: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, n_raw, 0.07)
		buf[i] = (hum * 0.45 + lp * 0.35) * mod * 0.55
	# Crossfade tail 256 samples for click-free loop wrap
	_crossfade_loop(buf, 256)
	return _make_wav(buf, true)


func _synth_freewheel_click() -> AudioStreamWAV:
	# 0.80 s seamless loop with 16 soft crisp ratchet clicks (20 clicks/sec base)
	var dur: float = 0.80
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5052
	var clicks: int = 16
	var step: int = n / clicks
	var hp_prev: float = 0.0
	for i in range(n):
		var local_i: int = i % step
		var lt: float = float(local_i) / MIX_RATE
		var tick_env: float = exp(-lt * 220.0) if local_i < 160 else 0.0
		var click_sig: float = (sin(TAU * 2400.0 * lt) * 0.65 + rng.randf_range(-0.35, 0.35)) * tick_env
		var air: float = rng.randf_range(-1.0, 1.0)
		var hp: float = air - hp_prev
		hp_prev = lerpf(hp_prev, air, 0.25)
		buf[i] = (click_sig * 0.55 + hp * 0.04) * 0.70
	return _make_wav(buf, true)


func _synth_draft_wind() -> AudioStreamWAV:
	# 1.0 s band-passed air slipstream loop
	var dur: float = 1.0
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7713
	var lp: float = 0.0
	var bp: float = 0.0
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.12)
		bp = lerpf(bp, white - lp, 0.16)
		var flutter: float = 0.88 + 0.12 * sin(TAU * 4.0 * t)
		buf[i] = clampf(bp * 2.4 * flutter, -0.85, 0.85)
	_crossfade_loop(buf, 512)
	return _make_wav(buf, true)


func _synth_sprint_burst() -> AudioStreamWAV:
	var dur: float = 0.36
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8824
	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var p: float = t / dur
		var freq: float = lerpf(240.0, 760.0, p * p)
		phase += TAU * freq / MIX_RATE
		var env: float = minf(1.0, p / 0.12) * pow(maxf(0.0, 1.0 - p), 0.75)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), lerpf(0.06, 0.28, p))
		buf[i] = (0.55 * sin(phase) + 0.55 * lp) * env * 0.72
	return _make_wav(buf)


func _synth_stamina_warn() -> AudioStreamWAV:
	# Subtle muted double-pulse (0.24 s)
	var dur: float = 0.24
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env1: float = minf(1.0, t / 0.008) * exp(-t * 34.0) if t < 0.09 else 0.0
		var t2: float = t - 0.11
		var env2: float = (minf(1.0, t2 / 0.008) * exp(-t2 * 30.0)) if t2 >= 0.0 else 0.0
		var env: float = env1 + env2
		var sig: float = 0.75 * sin(TAU * 230.0 * t) + 0.25 * sin(TAU * 345.0 * t)
		buf[i] = sig * env * 0.55
	return _make_wav(buf)


func _synth_bump() -> AudioStreamWAV:
	# Low impact thud (0.20 s)
	var dur: float = 0.20
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9103
	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var freq: float = lerpf(118.0, 42.0, minf(1.0, t / 0.14))
		phase += TAU * freq / MIX_RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.14)
		var env: float = minf(1.0, t / 0.005) * exp(-t * 19.0)
		buf[i] = clampf((0.82 * sin(phase) + 0.45 * lp) * env * 0.90, -0.95, 0.95)
	return _make_wav(buf)


func _synth_danfo_horn() -> AudioStreamWAV:
	# Iconic double-beep two-tone Lagos Danfo horn (0.36 s)
	var dur: float = 0.36
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = 0.0
		if t < 0.11:
			env = minf(1.0, t / 0.008) * minf(1.0, (0.11 - t) / 0.015)
		elif t >= 0.16 and t <= 0.34:
			var t2: float = t - 0.16
			env = minf(1.0, t2 / 0.008) * minf(1.0, (0.34 - t) / 0.025)
		# Dual brassy frequencies (~365 Hz + ~455 Hz) with soft odd harmonics
		var w1: float = sin(TAU * 365.0 * t) + 0.32 * sin(TAU * 730.0 * t) + 0.16 * sin(TAU * 1095.0 * t)
		var w2: float = sin(TAU * 455.0 * t) + 0.28 * sin(TAU * 910.0 * t) + 0.14 * sin(TAU * 1365.0 * t)
		buf[i] = clampf((0.52 * w1 + 0.48 * w2) * env * 0.45, -0.92, 0.92)
	return _make_wav(buf)


func _synth_finish_podium() -> AudioStreamWAV:
	return _synth_three_note_fanfare(523.25, 659.25, 783.99)


func _synth_finish_standard() -> AudioStreamWAV:
	return _synth_three_note_fanfare(440.00, 554.37, 659.25)


func _synth_three_note_fanfare(f1: float, f2: float, f3: float) -> AudioStreamWAV:
	var dur: float = 0.65
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var starts: Array[float] = [0.0, 0.13, 0.26]
	var freqs: Array[float] = [f1, f2, f3]
	var decays: Array[float] = [11.0, 11.0, 5.5]
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var val: float = 0.0
		for k in range(3):
			var dt: float = t - starts[k]
			if dt >= 0.0:
				var env: float = minf(1.0, dt / 0.010) * exp(-dt * decays[k])
				var tone: float = 0.78 * sin(TAU * freqs[k] * dt) + 0.22 * sin(TAU * freqs[k] * 2.0 * dt)
				val += tone * env
		buf[i] = clampf(val * 0.42, -0.92, 0.92)
	return _make_wav(buf)


func _synth_ui_click() -> AudioStreamWAV:
	var dur: float = 0.036
	var n: int = int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = minf(1.0, t / 0.002) * exp(-t * 95.0)
		var sig: float = 0.65 * sin(TAU * 1350.0 * t) + 0.35 * sin(TAU * 2200.0 * t)
		buf[i] = sig * env * 0.60
	return _make_wav(buf)


func _crossfade_loop(buf: PackedFloat32Array, fade_samples: int) -> void:
	var n: int = buf.size()
	var f: int = mini(fade_samples, n / 4)
	for i in range(f):
		var w: float = float(i) / float(f)
		var head_idx: int = i
		var tail_idx: int = n - f + i
		var blended: float = lerpf(buf[tail_idx], buf[head_idx], w)
		buf[head_idx] = blended
		buf[tail_idx] = blended
