extends Node
## Autoload singleton synthesizing ultra-lightweight 11025 Hz 16-bit mono WAV SFX
## (<= 0.18 s per buffer, pre-baked once without blocking startup), throttled mixer updates,
## looping Afrobeats race music on a dedicated Music bus, and mute persistence.

signal mute_changed(is_muted: bool)
signal music_mute_changed(is_music_muted: bool)

const MIX_RATE: int = 11025
const SFX_POOL_SIZE: int = 6
const MIXER_UPDATE_EPSILON: float = 0.02
const DANFO_HORN_COOLDOWN: float = 4.0
const STAMINA_WARN_COOLDOWN: float = 0.35
const BUMP_COOLDOWN: float = 0.35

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

# Cached mixer parameters to avoid flooding Android's audio mixer every frame
var _last_pedal_db: float = SILENT_DB
var _last_pedal_pitch: float = 1.0
var _last_coast_db: float = SILENT_DB
var _last_coast_pitch: float = 1.0
var _last_draft_db: float = SILENT_DB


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
				if not _music_player.playing:
					_music_player.play()
				break


func _process(delta: float) -> void:
	if _danfo_horn_timer > 0.0:
		_danfo_horn_timer = maxf(0.0, _danfo_horn_timer - delta)
	if _stamina_warn_timer > 0.0:
		_stamina_warn_timer = maxf(0.0, _stamina_warn_timer - delta)
	if _bump_timer > 0.0:
		_bump_timer = maxf(0.0, _bump_timer - delta)

	var target_draft: float = 1.0 if _draft_active else 0.0
	if not is_equal_approx(_draft_fade, target_draft):
		var fade_rate: float = 5.5 if _draft_active else 3.8
		_draft_fade = move_toward(_draft_fade, target_draft, fade_rate * delta)

	if _draft_loop_player:
		if _draft_fade > 0.01:
			if not _draft_loop_player.playing:
				_draft_loop_player.play()
			var next_db: float = lerpf(-34.0, -10.5, _draft_fade)
			if absf(next_db - _last_draft_db) > MIXER_UPDATE_EPSILON:
				_draft_loop_player.volume_db = next_db
				_last_draft_db = next_db
		elif _draft_loop_player.playing:
			_draft_loop_player.stop()
			_last_draft_db = SILENT_DB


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


## Updates continuous chain/tire hum (pedaling) and freewheel clicking (coasting) with delta-throttled mixer writes.
func update_ride_audio(speed_ratio: float, is_pedaling: bool, is_sprinting: bool) -> void:
	var ratio: float = clampf(speed_ratio, 0.0, 1.35)
	if ratio <= 0.02:
		if _pedal_loop_player and _pedal_loop_player.playing:
			_pedal_loop_player.stop()
			_last_pedal_db = SILENT_DB
		if _coast_loop_player and _coast_loop_player.playing:
			_coast_loop_player.stop()
			_last_coast_db = SILENT_DB
		return

	var active_drive: bool = is_pedaling or is_sprinting
	var clamped_ratio: float = clampf(ratio, 0.0, 1.0)

	if _pedal_loop_player:
		if active_drive:
			if not _pedal_loop_player.playing:
				_pedal_loop_player.play()
			var target_db: float = lerpf(-26.0, -14.5 if is_sprinting else -18.0, clamped_ratio)
			var next_db: float = lerpf(_last_pedal_db, target_db, 0.22)
			if absf(next_db - _last_pedal_db) > MIXER_UPDATE_EPSILON:
				_pedal_loop_player.volume_db = next_db
				_last_pedal_db = next_db
			var target_pitch: float = lerpf(0.78, 1.26, clamped_ratio) * (1.10 if is_sprinting else 1.0)
			var next_pitch: float = lerpf(_last_pedal_pitch, target_pitch, 0.20)
			if absf(next_pitch - _last_pedal_pitch) > MIXER_UPDATE_EPSILON:
				_pedal_loop_player.pitch_scale = next_pitch
				_last_pedal_pitch = next_pitch
		elif _pedal_loop_player.playing:
			_pedal_loop_player.stop()
			_last_pedal_db = SILENT_DB

	if _coast_loop_player:
		if not active_drive:
			if not _coast_loop_player.playing:
				_coast_loop_player.play()
			var target_coast_db: float = lerpf(-28.0, -17.5, clamped_ratio)
			var next_coast_db: float = lerpf(_last_coast_db, target_coast_db, 0.25)
			if absf(next_coast_db - _last_coast_db) > MIXER_UPDATE_EPSILON:
				_coast_loop_player.volume_db = next_coast_db
				_last_coast_db = next_coast_db
			var target_coast_pitch: float = lerpf(0.75, 1.40, clamped_ratio)
			if absf(target_coast_pitch - _last_coast_pitch) > MIXER_UPDATE_EPSILON:
				_coast_loop_player.pitch_scale = target_coast_pitch
				_last_coast_pitch = target_coast_pitch
		elif _coast_loop_player.playing:
			_coast_loop_player.stop()
			_last_coast_db = SILENT_DB


## Fades the band-passed slipstream wind loop in or out.
func set_drafting_audio(active: bool) -> void:
	_draft_active = active


## Immediately stops all continuous ride and slipstream loops (used on pause, finish, reset).
func stop_ride_loops() -> void:
	_draft_active = false
	_draft_fade = 0.0
	_last_pedal_db = SILENT_DB
	_last_coast_db = SILENT_DB
	_last_draft_db = SILENT_DB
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
	if _music_player.stream and not _music_player.playing:
		_music_player.play()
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
	muted = SaveManager.get_sfx_muted()
	music_muted = SaveManager.get_music_muted()
	AudioServer.set_bus_mute(BUS_INDEX, muted)
	if _music_bus_index != -1:
		AudioServer.set_bus_mute(_music_bus_index, music_muted)
	mute_changed.emit(muted)
	music_mute_changed.emit(music_muted)


func _save_mute_state() -> void:
	SaveManager.set_sfx_muted(muted)
	SaveManager.set_music_muted(music_muted)


# --- Ultra-Short 11025 Hz 16-bit Mono AudioStreamWAV Generators (<= 0.18s each) ---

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
	var n: int = int(0.14 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = minf(1.0, t / 0.008) * exp(-t * 14.0)
		buf[i] = (0.78 * sin(TAU * 520.0 * t) + 0.14 * sin(TAU * 1040.0 * t)) * env * 0.65
	return _make_wav(buf)


func _synth_countdown_go() -> AudioStreamWAV:
	var n: int = int(0.18 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = minf(1.0, t / 0.008) * exp(-t * 10.0)
		buf[i] = (0.52 * sin(TAU * 780.0 * t) + 0.48 * sin(TAU * 1040.0 * t)) * env * 0.70
	return _make_wav(buf)


func _synth_pedal_hum() -> AudioStreamWAV:
	# 0.15 s seamless loop (exact 60 Hz * 9 cycles = 9, 120 Hz * 18 cycles)
	var n: int = int(0.15 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4041
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var hum: float = 0.58 * sin(TAU * 60.0 * t) + 0.28 * sin(TAU * 120.0 * t)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.10)
		buf[i] = (hum * 0.45 + lp * 0.30) * 0.55
	_crossfade_loop(buf, 96)
	return _make_wav(buf, true)


func _synth_freewheel_click() -> AudioStreamWAV:
	# 0.16 s seamless loop with 3 soft ratchet ticks (~18.75 clicks/s)
	var n: int = int(0.16 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var step: int = maxi(1, n / 3)
	for i in range(n):
		var local_i: int = i % step
		var lt: float = float(local_i) / MIX_RATE
		var env: float = exp(-lt * 200.0) if local_i < 90 else 0.0
		buf[i] = sin(TAU * 2200.0 * lt) * env * 0.42
	return _make_wav(buf, true)


func _synth_draft_wind() -> AudioStreamWAV:
	# 0.18 s seamless band-passed slipstream wind loop
	var n: int = int(0.18 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7713
	var lp: float = 0.0
	var bp: float = 0.0
	for i in range(n):
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.14)
		bp = lerpf(bp, white - lp, 0.18)
		buf[i] = clampf(bp * 2.2, -0.82, 0.82)
	_crossfade_loop(buf, 128)
	return _make_wav(buf, true)


func _synth_sprint_burst() -> AudioStreamWAV:
	var n: int = int(0.18 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var p: float = float(i) / float(n)
		phase += TAU * lerpf(260.0, 740.0, p * p) / MIX_RATE
		var env: float = minf(1.0, p / 0.15) * (1.0 - p)
		buf[i] = sin(phase) * env * 0.65
	return _make_wav(buf)


func _synth_stamina_warn() -> AudioStreamWAV:
	var n: int = int(0.16 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var e1: float = exp(-t * 36.0) if t < 0.065 else 0.0
		var t2: float = t - 0.08
		var e2: float = exp(-t2 * 32.0) if t2 >= 0.0 else 0.0
		buf[i] = sin(TAU * 230.0 * t) * (e1 + e2) * 0.50
	return _make_wav(buf)


func _synth_bump() -> AudioStreamWAV:
	var n: int = int(0.14 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		phase += TAU * lerpf(118.0, 42.0, minf(1.0, t / 0.11)) / MIX_RATE
		var env: float = minf(1.0, t / 0.005) * exp(-t * 22.0)
		buf[i] = clampf(sin(phase) * env * 0.85, -0.92, 0.92)
	return _make_wav(buf)


func _synth_danfo_horn() -> AudioStreamWAV:
	var n: int = int(0.18 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = 0.0
		if t < 0.07:
			env = minf(1.0, t / 0.006)
		elif t >= 0.095:
			env = minf(1.0, (t - 0.095) / 0.006) * minf(1.0, (0.18 - t) / 0.015)
		var sig: float = 0.52 * sin(TAU * 365.0 * t) + 0.48 * sin(TAU * 455.0 * t)
		buf[i] = sig * env * 0.50
	return _make_wav(buf)


func _synth_finish_podium() -> AudioStreamWAV:
	return _synth_three_note_fanfare(523.25, 659.25, 783.99)


func _synth_finish_standard() -> AudioStreamWAV:
	return _synth_three_note_fanfare(440.00, 554.37, 659.25)


func _synth_three_note_fanfare(f1: float, f2: float, f3: float) -> AudioStreamWAV:
	var n: int = int(0.18 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var starts: Array[float] = [0.0, 0.055, 0.11]
	var freqs: Array[float] = [f1, f2, f3]
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var val: float = 0.0
		for k in range(3):
			var dt: float = t - starts[k]
			if dt >= 0.0:
				var env: float = minf(1.0, dt / 0.006) * exp(-dt * 18.0)
				val += (0.78 * sin(TAU * freqs[k] * dt) + 0.22 * sin(TAU * freqs[k] * 2.0 * dt)) * env
		buf[i] = clampf(val * 0.42, -0.92, 0.92)
	return _make_wav(buf)


func _synth_ui_click() -> AudioStreamWAV:
	var n: int = int(0.03 * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / MIX_RATE
		var env: float = minf(1.0, t / 0.002) * exp(-t * 95.0)
		buf[i] = (0.65 * sin(TAU * 1350.0 * t) + 0.35 * sin(TAU * 2200.0 * t)) * env * 0.60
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
