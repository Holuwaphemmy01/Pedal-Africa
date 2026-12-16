class_name MainRace
extends Node3D
## Race controller for Pedal Africa.
## Connects PlayerBike, 4 AI RivalBikes, Lagos traffic, countdown gate,
## personal-best ConfigFile persistence, and RaceHUD telemetry/results.

enum RacePhase {
	COUNTDOWN,
	RACING,
	FINISHED,
}

const TOTAL_RACERS: int = 5
const DRAFT_MIN_DIST: float = 1.8
const DRAFT_MAX_DIST: float = 8.5
const DRAFT_MAX_LATERAL: float = 1.35
const DRAFT_MIN_SPEED: float = 6.0
const COUNTDOWN_BEAT_SEC: float = 0.85
const GO_FADE_DELAY_SEC: float = 0.60
const SAVE_PATH: String = "user://pedal_africa_save.cfg"
const SAVE_SECTION: String = "lagos_expressway"
const SAVE_KEY_BEST_TIME: String = "best_time_1800m"
const MAIN_MENU_SCENE: String = "res://scenes/main_menu.tscn"

@onready var player_bike: PlayerBike = $PlayerBike
@onready var route_path: Path3D = $RoutePath
@onready var race_hud: RaceHUD = $RaceHUD
@onready var finish_trigger: Area3D = $Track/FinishLine/FinishLineTrigger
@onready var adjacent_traffic: AdjacentTraffic = $Track/AdjacentTraffic
@onready var rivals_root: Node3D = $Rivals

var _rivals: Array[RivalBike] = []
var _spawn_transform: Transform3D
var _finish_distance: float = 1800.0
var _race_phase: RacePhase = RacePhase.COUNTDOWN
var _elapsed_time: float = 0.0
var _player_finish_time: float = 0.0
var _best_time_sec: float = -1.0
var _is_new_best: bool = false
var _max_progress_distance: float = 0.0
var _finish_order: Array[Node] = []
var _player_finish_rank: int = 1
var _countdown_token: int = 0


func _audio() -> Node:
	return get_node_or_null("/root/AudioManager")


func _ready() -> void:
	_load_best_time()

	if route_path and route_path.curve:
		_finish_distance = maxf(1.0, route_path.curve.get_baked_length())

	if player_bike:
		_spawn_transform = player_bike.global_transform
		player_bike.process_mode = Node.PROCESS_MODE_PAUSABLE
		if route_path:
			player_bike.set_route_path(route_path)

	if rivals_root:
		for child in rivals_root.get_children():
			if child is RivalBike:
				var rival := child as RivalBike
				rival.process_mode = Node.PROCESS_MODE_PAUSABLE
				if route_path:
					rival.set_route_path(route_path)
				rival.reset_rival()
				_rivals.append(rival)

	if finish_trigger:
		finish_trigger.body_entered.connect(_on_finish_line_body_entered)

	_connect_hud_signals()
	_update_race_state()
	_start_countdown()


func _process(delta: float) -> void:
	if not get_tree().paused and _race_phase != RacePhase.COUNTDOWN:
		_elapsed_time += delta

	_update_race_state()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_toggle_pause()
		elif event.keycode == KEY_R:
			_reset_race()


func _connect_hud_signals() -> void:
	if not race_hud:
		return

	race_hud.process_mode = Node.PROCESS_MODE_ALWAYS
	race_hud.pause_pressed.connect(_toggle_pause)
	race_hud.retry_requested.connect(_reset_race)
	race_hud.main_menu_requested.connect(_go_to_main_menu)

	if not player_bike:
		return

	race_hud.steer_axis_changed.connect(player_bike.set_touch_steer_axis)

	race_hud.pedal_down.connect(func(): player_bike.set_touch_pedal(true))
	race_hud.pedal_up.connect(func(): player_bike.set_touch_pedal(false))

	race_hud.brake_down.connect(func(): player_bike.set_touch_brake(true))
	race_hud.brake_up.connect(func(): player_bike.set_touch_brake(false))

	race_hud.sprint_down.connect(func(): player_bike.set_touch_sprint(true))
	race_hud.sprint_up.connect(func(): player_bike.set_touch_sprint(false))
	race_hud.sprint_pressed.connect(func(): player_bike.trigger_sprint_burst())


func _update_race_state() -> void:
	if not race_hud or not player_bike:
		return

	var player_track := player_bike.get_track_progress_and_lane()
	var player_dist: float = float(player_track.distance)
	var player_lat: float = float(player_track.lateral)
	var is_finished: bool = _race_phase == RacePhase.FINISHED
	var is_racing: bool = _race_phase == RacePhase.RACING

	# 1. Slipstream Drafting check
	var is_drafting: bool = false
	if is_racing and not get_tree().paused and player_bike.current_speed > DRAFT_MIN_SPEED:
		for rival in _rivals:
			var gap: float = rival.current_distance - player_dist
			var lat_diff: float = absf(rival.current_lane - player_lat)
			if gap >= DRAFT_MIN_DIST and gap <= DRAFT_MAX_DIST and lat_diff <= DRAFT_MAX_LATERAL:
				is_drafting = true
				break

	player_bike.set_drafting(is_drafting)
	var am: Node = _audio()
	if am:
		am.set_drafting_audio(is_drafting and is_racing and not get_tree().paused)
	if not get_tree().paused and not is_finished:
		race_hud.set_drafting(is_drafting, "DRAFTING")

	# 2. Live Race Standings (1st..5th / 5)
	var player_rank: int = _compute_player_rank(player_dist)
	race_hud.update_position(player_rank, TOTAL_RACERS)

	# 3. Telemetry & Route Progress
	race_hud.update_speed(player_bike.get_speed_kmh())
	race_hud.update_stamina(player_bike.stamina, player_bike.max_stamina)
	race_hud.update_timer(_player_finish_time if is_finished else _elapsed_time)

	var progress_pct: float = 100.0
	if not is_finished:
		_max_progress_distance = maxf(_max_progress_distance, player_dist)
		progress_pct = clampf((_max_progress_distance / _finish_distance) * 100.0, 0.0, 100.0)
	race_hud.update_progress(progress_pct, 100.0)


func _compute_player_rank(player_dist: float) -> int:
	if _race_phase == RacePhase.FINISHED:
		return _player_finish_rank

	var ahead_count: int = 0
	for rival in _rivals:
		if rival.has_finished or rival.current_distance > player_dist:
			ahead_count += 1
	return 1 + ahead_count


func _on_finish_line_body_entered(body: Node3D) -> void:
	if _race_phase == RacePhase.COUNTDOWN:
		return

	if body is RivalBike:
		var rival := body as RivalBike
		if not _finish_order.has(rival):
			rival.has_finished = true
			rival.finish_time = _elapsed_time
			_finish_order.append(rival)
		return

	if body == player_bike and _race_phase == RacePhase.RACING:
		_race_phase = RacePhase.FINISHED
		_player_finish_time = _elapsed_time
		if not _finish_order.has(player_bike):
			_finish_order.append(player_bike)
		_player_finish_rank = _finish_order.find(player_bike) + 1

		player_bike.set_drafting(false)
		player_bike.start_finish_coast()
		var am: Node = _audio()
		if am:
			am.stop_ride_loops()
			am.set_music_ducked(true, 0.20)
			am.play_finish(_player_finish_rank <= 3)
		_record_and_save_best_time(_player_finish_time)

		if race_hud:
			race_hud.update_position(_player_finish_rank, TOTAL_RACERS)
			race_hud.update_progress(100.0, 100.0)
			race_hud.update_timer(_player_finish_time)
			race_hud.set_drafting(false)
			race_hud.show_results(
				_player_finish_rank,
				_player_finish_time,
				_best_time_sec,
				_is_new_best,
				player_bike.get_top_speed_kmh()
			)


func _toggle_pause() -> void:
	if _race_phase == RacePhase.FINISHED:
		return

	var am: Node = _audio()
	if am:
		am.play_ui_click()
	var next_paused: bool = not get_tree().paused
	get_tree().paused = next_paused
	if next_paused and am:
		am.stop_ride_loops()
	if player_bike:
		player_bike.clear_touch_inputs()
	if race_hud:
		race_hud.reset_thumbstick()
		race_hud.set_drafting(next_paused, "PAUSED")


func _reset_race() -> void:
	get_tree().paused = false
	var am: Node = _audio()
	if am:
		am.stop_ride_loops()
		am.set_music_ducked(false, 0.35)
		am.play_ui_click()
	_race_phase = RacePhase.COUNTDOWN
	_elapsed_time = 0.0
	_player_finish_time = 0.0
	_is_new_best = false
	_max_progress_distance = 0.0
	_finish_order.clear()
	_player_finish_rank = 1

	if player_bike:
		player_bike.reset_bike(_spawn_transform)
		player_bike.set_drafting(false)
	for rival in _rivals:
		rival.reset_rival()
	if adjacent_traffic:
		adjacent_traffic.reset_traffic()
	if race_hud:
		race_hud.hide_results()
		race_hud.hide_countdown()
		race_hud.reset_thumbstick()
		race_hud.set_drafting(false)
	_update_race_state()
	_start_countdown()


func _start_countdown() -> void:
	_countdown_token += 1
	var token: int = _countdown_token
	_race_phase = RacePhase.COUNTDOWN
	_elapsed_time = 0.0
	_player_finish_time = 0.0

	_set_racers_locked(true)
	var am_start: Node = _audio()
	if am_start:
		am_start.set_music_ducked(true, 0.20)
	if race_hud:
		race_hud.update_timer(0.0)
		race_hud.update_progress(0.0, 100.0)

	for step_num: int in [3, 2, 1]:
		if _countdown_token != token or not is_inside_tree():
			return
		var am_step: Node = _audio()
		if am_step:
			am_step.play_countdown(step_num)
		if race_hud:
			race_hud.show_countdown(str(step_num), false)
		if not await _wait_unpaused(COUNTDOWN_BEAT_SEC, token):
			return

	if _countdown_token != token or not is_inside_tree():
		return

	_race_phase = RacePhase.RACING
	_elapsed_time = 0.0
	_set_racers_locked(false)
	var am_go: Node = _audio()
	if am_go:
		am_go.play_countdown(0)
		am_go.set_music_ducked(false, 0.35)
	if race_hud:
		race_hud.show_countdown("GO!", true)

	if not await _wait_unpaused(GO_FADE_DELAY_SEC, token):
		return

	if _countdown_token == token and race_hud:
		race_hud.fade_out_countdown(0.35)


func _wait_unpaused(seconds: float, token: int) -> bool:
	var remaining: float = seconds
	while remaining > 0.0:
		if not is_inside_tree() or _countdown_token != token:
			return false
		await get_tree().process_frame
		if not is_inside_tree() or _countdown_token != token:
			return false
		if not get_tree().paused:
			remaining -= get_process_delta_time()
	return true


func _set_racers_locked(locked: bool) -> void:
	if player_bike:
		player_bike.set_controls_locked(locked)
	for rival in _rivals:
		rival.set_race_locked(locked)


func _load_best_time() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		_best_time_sec = float(cfg.get_value(SAVE_SECTION, SAVE_KEY_BEST_TIME, -1.0))
	else:
		_best_time_sec = -1.0


func _record_and_save_best_time(finish_time: float) -> void:
	if finish_time <= 0.0:
		_is_new_best = false
		return

	if _best_time_sec <= 0.0 or finish_time < _best_time_sec:
		_best_time_sec = finish_time
		_is_new_best = true
		var cfg := ConfigFile.new()
		cfg.load(SAVE_PATH)
		cfg.set_value(SAVE_SECTION, SAVE_KEY_BEST_TIME, _best_time_sec)
		var err: Error = cfg.save(SAVE_PATH)
		if err != OK:
			push_warning("MainRace: Failed to save best time to %s (err=%d)" % [SAVE_PATH, err])
	else:
		_is_new_best = false


func _go_to_main_menu() -> void:
	get_tree().paused = false
	_countdown_token += 1
	var am: Node = _audio()
	if am:
		am.stop_ride_loops()
		am.set_music_ducked(false, 0.35)
		am.play_ui_click()
	if ResourceLoader.exists(MAIN_MENU_SCENE):
		get_tree().change_scene_to_file(MAIN_MENU_SCENE)
	else:
		push_warning("MainRace: %s not found; restarting race instead." % MAIN_MENU_SCENE)
		_reset_race()


func _format_time(time_seconds: float) -> String:
	var total_ms: int = roundi(maxf(0.0, time_seconds) * 1000.0)
	var minutes: int = total_ms / 60000
	var seconds: int = (total_ms / 1000) % 60
	var hundredths: int = (total_ms % 1000) / 10
	return "%02d:%02d.%02d" % [minutes, seconds, hundredths]


func _format_ordinal(n: int) -> String:
	match n:
		1: return "1ST"
		2: return "2ND"
		3: return "3RD"
		_: return "%dTH" % n
