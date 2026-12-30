class_name MainRace
extends Node3D
## Race controller for Pedal Africa.
## Connects PlayerBike, 4 AI RivalBikes, Lagos traffic, countdown gate,
## personal-best ConfigFile persistence, and RaceHUD telemetry/results.

enum RacePhase {
	PRE_RACE,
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
const HAZARD_WARN_DIST: float = 55.0
const DISTRICT_MILESTONES: Array[Dictionary] = [
	{"dist": 0.0, "name": "COSTAIN APPROACH", "sub": "START SECTOR • 0 M"},
	{"dist": 450.0, "name": "THIRD MAINLAND EXPRESSWAY", "sub": "SECTOR 1 • 450 M"},
	{"dist": 1050.0, "name": "IKOYI LINK", "sub": "SECTOR 2 • 1,050 M"},
	{"dist": 1500.0, "name": "VICTORIA ISLAND FINISH", "sub": "FINAL SECTOR • 1,500 M"},
]

@onready var player_bike: PlayerBike = $PlayerBike
@onready var route_path: Path3D = $RoutePath
@onready var race_hud: RaceHUD = $RaceHUD
@onready var finish_trigger: Area3D = $Track/FinishLine/FinishLineTrigger
@onready var adjacent_traffic: AdjacentTraffic = $Track/AdjacentTraffic
@onready var rivals_root: Node3D = $Rivals

var _rivals: Array[RivalBike] = []
var _hazards: Array[Node3D] = []
var _hazard_offsets: Array[float] = []
var _ambient_crowd: LagosAmbientCrowd = null
var _finish_world_pos: Vector3 = Vector3.ZERO
var _triggered_districts: Dictionary = {}
var _triggered_hazards: Dictionary = {}
var _was_drafting: bool = false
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
		player_bike.apply_colorway(SaveManager.get_selected_colorway())

	if rivals_root:
		for child in rivals_root.get_children():
			if child is RivalBike:
				var rival := child as RivalBike
				rival.process_mode = Node.PROCESS_MODE_PAUSABLE
				if route_path:
					rival.set_route_path(route_path)
				if adjacent_traffic:
					rival.set_traffic_manager(adjacent_traffic)
				rival.reset_rival()
				_rivals.append(rival)

	if finish_trigger:
		finish_trigger.body_entered.connect(_on_finish_line_body_entered)

	_setup_ambient_crowd()
	_cache_track_markers()
	_connect_hud_signals()
	if race_hud and route_path:
		race_hud.setup_minimap(route_path)
	_race_phase = RacePhase.PRE_RACE
	_set_racers_locked(true)
	_update_race_state()
	if race_hud:
		race_hud.show_pre_race_hint()


func _process(delta: float) -> void:
	if not get_tree().paused and (_race_phase == RacePhase.RACING or _race_phase == RacePhase.FINISHED):
		_elapsed_time += delta

	_update_race_state()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _race_phase == RacePhase.PRE_RACE and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER or event.keycode == KEY_SPACE):
			if race_hud:
				race_hud.hide_pre_race_hint()
			_on_pre_race_started()
			return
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
	race_hud.pre_race_started.connect(_on_pre_race_started)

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
	if is_racing and not get_tree().paused:
		if is_drafting and not _was_drafting:
			race_hud.show_toast("DRAFTING • STAMINA SAVED", RaceHUD.LAGOON_TEAL, 1.8)
		_was_drafting = is_drafting
		_check_district_and_hazard_cues(player_dist)
	else:
		_was_drafting = false

	# 2. Live Race Standings (1st..5th / 5)
	var player_rank: int = _compute_player_rank(player_dist)
	race_hud.update_position(player_rank, TOTAL_RACERS)

	# 3. Telemetry, Minimap, Route Progress & SPRINT READY Cue
	var traffic_pips: PackedVector3Array = adjacent_traffic.get_nearest_ahead_positions(player_dist, 12) if adjacent_traffic else PackedVector3Array()
	race_hud.update_minimap(
		player_bike.global_position,
		player_bike.rotation.y,
		_rivals,
		_hazards,
		_finish_world_pos,
		traffic_pips
	)
	race_hud.update_speed(player_bike.get_speed_kmh())
	race_hud.update_stamina(player_bike.stamina, player_bike.max_stamina)
	race_hud.set_sprint_ready(player_bike.stamina_ratio >= 0.20)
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
	if _race_phase == RacePhase.PRE_RACE or _race_phase == RacePhase.COUNTDOWN:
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
		var had_champion: bool = SaveManager.is_colorway_unlocked(SaveManager.CHAMPION_COLORWAY)
		var unlock_status: String = "WIN 1ST FOR CHAMPION GREEN"
		if _player_finish_rank == 1:
			SaveManager.unlock_colorway(SaveManager.CHAMPION_COLORWAY)
			unlock_status = "CHAMPION GREEN UNLOCKED!" if not had_champion else "CHAMPION GREEN OWNED"
		elif had_champion:
			unlock_status = "CHAMPION GREEN OWNED"

		if race_hud:
			if _player_finish_rank == 1 and not had_champion:
				race_hud.show_toast("CHAMPION GREEN UNLOCKED", RaceHUD.DANFO_YELLOW, 2.5)
			race_hud.update_position(_player_finish_rank, TOTAL_RACERS)
			race_hud.update_progress(100.0, 100.0)
			race_hud.update_timer(_player_finish_time)
			race_hud.set_drafting(false)
			race_hud.show_results(
				_player_finish_rank,
				_player_finish_time,
				_best_time_sec,
				_is_new_best,
				player_bike.get_top_speed_kmh(),
				_build_final_standings(),
				unlock_status
			)


func _toggle_pause() -> void:
	if _race_phase == RacePhase.FINISHED or _race_phase == RacePhase.PRE_RACE:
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
	_triggered_districts.clear()
	_triggered_hazards.clear()
	_was_drafting = false

	if player_bike:
		player_bike.reset_bike(_spawn_transform)
		player_bike.set_drafting(false)
		player_bike.apply_colorway(SaveManager.get_selected_colorway())
	for rival in _rivals:
		rival.reset_rival()
	if adjacent_traffic:
		adjacent_traffic.reset_traffic()
	if race_hud:
		race_hud.hide_pre_race_hint()
		race_hud.hide_results()
		race_hud.hide_countdown()
		race_hud.reset_thumbstick()
		race_hud.set_drafting(false)
	_update_race_state()
	_start_countdown()


func _on_pre_race_started() -> void:
	if _race_phase != RacePhase.PRE_RACE:
		return
	var am: Node = _audio()
	if am:
		am.play_ui_click()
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
	_best_time_sec = SaveManager.get_best_time_1800m()


func _record_and_save_best_time(finish_time: float) -> void:
	var rec: Dictionary = SaveManager.record_best_time_1800m(finish_time)
	_best_time_sec = float(rec.best_time)
	_is_new_best = bool(rec.is_new_best)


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


func _setup_ambient_crowd() -> void:
	var track_node: Node = get_node_or_null("Track")
	if not track_node or not route_path:
		return
	_ambient_crowd = LagosAmbientCrowd.new()
	_ambient_crowd.name = "LagosAmbientCrowd"
	_ambient_crowd.process_mode = Node.PROCESS_MODE_PAUSABLE
	track_node.add_child(_ambient_crowd)
	_ambient_crowd.setup(route_path, player_bike, get_node_or_null("Track/BusStops") as Node3D)


func _cache_track_markers() -> void:
	_hazards.clear()
	_hazard_offsets.clear()
	var hazards_root: Node = get_node_or_null("Track/RoadHazards")
	if hazards_root:
		for child in hazards_root.get_children():
			if child is Node3D:
				var h_node := child as Node3D
				_hazards.append(h_node)
				if route_path and route_path.curve:
					var local_pt: Vector3 = route_path.to_local(h_node.global_position)
					_hazard_offsets.append(route_path.curve.get_closest_offset(local_pt))
				else:
					_hazard_offsets.append(0.0)

	var finish_node: Node = get_node_or_null("Track/FinishLine")
	if finish_node is Node3D:
		_finish_world_pos = (finish_node as Node3D).global_position
	elif route_path and route_path.curve and route_path.curve.point_count > 0:
		_finish_world_pos = route_path.to_global(route_path.curve.sample_baked(_finish_distance))


func _check_district_and_hazard_cues(player_dist: float) -> void:
	if not race_hud:
		return
	for i in range(DISTRICT_MILESTONES.size()):
		if _triggered_districts.has(i):
			continue
		var m: Dictionary = DISTRICT_MILESTONES[i]
		if player_dist >= float(m.dist):
			_triggered_districts[i] = true
			race_hud.show_district_callout(str(m.name), str(m.sub))
			break

	for j in range(_hazard_offsets.size()):
		if _triggered_hazards.has(j):
			continue
		var dist_to_hazard: float = _hazard_offsets[j] - player_dist
		if dist_to_hazard > 8.0 and dist_to_hazard <= HAZARD_WARN_DIST:
			_triggered_hazards[j] = true
			race_hud.show_toast("HAZARD AHEAD", RaceHUD.DANFO_YELLOW, 1.8)
			break


func _build_final_standings() -> Array:
	var rows: Array = []
	var rank_idx: int = 1
	for finisher in _finish_order:
		if finisher == player_bike:
			rows.append({
				"rank": rank_idx,
				"name": "YOU",
				"time_text": _format_time(_player_finish_time),
				"is_player": true,
			})
		elif finisher is RivalBike:
			var r := finisher as RivalBike
			rows.append({
				"rank": rank_idx,
				"name": r.racer_name,
				"time_text": _format_time(r.finish_time),
				"is_player": false,
			})
		rank_idx += 1

	var remaining: Array[RivalBike] = []
	for rival in _rivals:
		if not _finish_order.has(rival):
			remaining.append(rival)
	remaining.sort_custom(func(a: RivalBike, b: RivalBike) -> bool:
		return a.current_distance > b.current_distance
	)
	for r in remaining:
		var gap_m: int = maxi(1, roundi(_finish_distance - r.current_distance))
		rows.append({
			"rank": rank_idx,
			"name": r.racer_name,
			"time_text": "+%d M" % gap_m,
			"is_player": false,
		})
		rank_idx += 1
	return rows
