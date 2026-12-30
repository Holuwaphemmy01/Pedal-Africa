class_name RaceHUD
extends CanvasLayer
## RaceHUD manages the in-race sharp-edged Lagos street-racer HUD overlay (1920x1080).
## Dispatches touch steering, pedal/sprint/brake/pause actions, live 2D GPS radar,
## locked stamina/sprint bars, non-blocking toasts, district callouts, and race results.

const THUMBSTICK_DEADZONE: float = 0.08
const THUMBSTICK_RETURN_SPEED: float = 20.0
const THUMBSTICK_CAPTURE_PADDING: float = 24.0
const BASE_SAFE_MARGIN_PX: int = 24
const MAX_SAFE_INSET_RATIO: float = 0.15

const CHARCOAL_BG: Color = Color(0.0431373, 0.054902, 0.0705882, 0.82)
const CHARCOAL_DARK: Color = Color(0.0431373, 0.054902, 0.0705882, 1.0)
const ASPHALT_SLATE_BG: Color = Color(0.0862745, 0.129412, 0.156863, 0.85)
const EXPRESSWAY_WHITE: Color = Color(0.972549, 0.980392, 0.988235, 1.0)
const LAGOON_TEAL: Color = Color(0.0, 0.658824, 0.588235, 1.0)
const DANFO_YELLOW: Color = Color(1.0, 0.756863, 0.027451, 1.0)
const ALERT_RED: Color = Color(0.901961, 0.223529, 0.27451, 1.0)
const MUTED_SLATE_TEXT: Color = Color(0.68, 0.75, 0.80, 0.88)
const MUTED_SLATE_BORDER: Color = Color(0.35, 0.43, 0.49, 0.65)
const MUTED_LOCKED_BG: Color = Color(0.164706, 0.211765, 0.247059, 0.92)

# Steering & button interaction signals
signal steer_axis_changed(axis: float)
signal pause_pressed
signal pedal_pressed
signal sprint_pressed
signal brake_pressed
signal retry_requested
signal main_menu_requested
signal pre_race_started

# Continuous hold/release signals for driving controls
signal pedal_down
signal pedal_up
signal sprint_down
signal sprint_up
signal brake_down
signal brake_up

# Node references via unique names
@onready var root_margin: MarginContainer = $RootMargin
@onready var minimap: GtaMinimap = %Minimap
@onready var stamina_bar: ProgressBar = %StaminaBar
@onready var stamina_value_label: Label = %StaminaValueLabel
@onready var sprint_charge_bar: ProgressBar = %SprintChargeBar
@onready var sprint_charge_label: Label = %SprintChargeLabel
@onready var drafting_badge: PanelContainer = %DraftingBadge
@onready var drafting_label: Label = %DraftingLabel
@onready var toast_banner: PanelContainer = %ToastBanner
@onready var toast_label: Label = %ToastLabel
@onready var route_progress_bar: ProgressBar = %RouteProgressBar
@onready var route_percent_label: Label = %RoutePercentLabel
@onready var pause_button: Button = %PauseButton
@onready var sound_button: Button = %SoundButton
@onready var music_button: Button = %MusicButton
@onready var position_label: Label = %PositionLabel
@onready var total_racers_label: Label = %TotalRacersLabel
@onready var speed_label: Label = %SpeedLabel
@onready var timer_label: Label = %TimerLabel
@onready var steer_thumbstick: Control = %SteerThumbstick
@onready var outer_ring: Panel = %OuterRing
@onready var thumb_nub: Panel = %ThumbNub
@onready var district_callout: VBoxContainer = %DistrictCallout
@onready var district_sub_label: Label = %DistrictSubLabel
@onready var district_title_label: Label = %DistrictTitleLabel
@onready var brake_button: Button = %BrakeButton
@onready var sprint_button: Button = %SprintButton
@onready var sprint_main_label: Label = %SprintMainLabel
@onready var sprint_sub_label: Label = %SprintSubLabel
@onready var pedal_button: Button = %PedalButton
@onready var countdown_banner: PanelContainer = %CountdownBanner
@onready var countdown_label: Label = %CountdownLabel
@onready var pre_race_overlay: ColorRect = %PreRaceOverlay
@onready var pre_race_panel: PanelContainer = %PreRacePanel
@onready var lets_race_button: Button = %LetsRaceButton
@onready var results_overlay: ColorRect = %ResultsOverlay
@onready var results_panel: PanelContainer = %ResultsPanel
@onready var results_header_label: Label = %ResultsHeaderLabel
@onready var finish_time_value: Label = %FinishTimeValue
@onready var best_time_value: Label = %BestTimeValue
@onready var new_best_badge: PanelContainer = %NewBestBadge
@onready var top_speed_value: Label = %TopSpeedValue
@onready var unlock_status_value: Label = %UnlockStatusValue
@onready var standings_list: VBoxContainer = %StandingsList
@onready var retry_button: Button = %RetryButton
@onready var main_menu_button: Button = %MainMenuButton

var _active_touch_index: int = -1
var _using_mouse_drag: bool = false
var _nub_offset: Vector2 = Vector2.ZERO
var _last_steer_axis: float = 0.0
var _countdown_tween: Tween = null
var _toast_tween: Tween = null
var _district_tween: Tween = null

var _stamina_ratio: float = 1.0
var _sprint_ready: bool = true
var _sprint_pulse_time: float = 0.0
var _low_stamina_pulse_time: float = 0.0
var _is_low_stamina_red: bool = false
var _hud_anim_accum: float = 0.0
var _sprint_pressed_down: bool = false

# Cached telemetry values to avoid per-frame Label text/layout dirtying
var _last_speed_int: int = -1
var _last_stamina_pct: int = -1
var _last_pos_val: int = -1
var _last_total_racers: int = -1
var _last_progress_pct: int = -1
var _last_timer_cs: int = -1
var _last_drafting_active: bool = false
var _last_drafting_text: String = ""

var _sprint_ready_style: StyleBoxFlat = null
var _sprint_locked_style: StyleBoxFlat = null
var _stamina_fill_style: StyleBoxFlat = null
var _sprint_charge_fill_style: StyleBoxFlat = null
var _toast_style: StyleBoxFlat = null
var _countdown_white_settings: LabelSettings = null
var _countdown_go_settings: LabelSettings = null
var _sprint_label_ready_settings: LabelSettings = null
var _sprint_label_locked_settings: LabelSettings = null
var _standings_normal_settings: LabelSettings = null
var _standings_player_settings: LabelSettings = null


func _audio() -> Node:
	return get_node_or_null("/root/AudioManager")


func _ready() -> void:
	_build_dynamic_styles()
	_connect_button_signals()
	_center_thumb_nub()
	hide_countdown()
	hide_results()
	hide_pre_race_hint()
	if toast_banner:
		toast_banner.visible = false
	if district_callout:
		district_callout.visible = false
	_sync_sound_button()
	_update_safe_area_margins()
	if get_viewport() and not get_viewport().size_changed.is_connected(_update_safe_area_margins):
		get_viewport().size_changed.connect(_update_safe_area_margins)
	var am: Node = _audio()
	if am:
		if not am.mute_changed.is_connected(_update_sound_button_visual):
			am.mute_changed.connect(_update_sound_button_visual)
		if not am.music_mute_changed.is_connected(_update_music_button_visual):
			am.music_mute_changed.connect(_update_music_button_visual)

	update_speed(0.0)
	update_stamina(100.0, 100.0)
	set_sprint_ready(true)
	set_drafting(false)
	update_position(1, 5)
	update_progress(0.0, 100.0)
	update_timer(0.0)


func _exit_tree() -> void:
	if get_viewport() and get_viewport().size_changed.is_connected(_update_safe_area_margins):
		get_viewport().size_changed.disconnect(_update_safe_area_margins)
	var am: Node = _audio()
	if am:
		if am.mute_changed.is_connected(_update_sound_button_visual):
			am.mute_changed.disconnect(_update_sound_button_visual)
		if am.music_mute_changed.is_connected(_update_music_button_visual):
			am.music_mute_changed.disconnect(_update_music_button_visual)


func _process(delta: float) -> void:
	if _active_touch_index == -1 and not _using_mouse_drag and _nub_offset.length_squared() > 0.05:
		_nub_offset = _nub_offset.lerp(Vector2.ZERO, minf(1.0, THUMBSTICK_RETURN_SPEED * delta))
		if _nub_offset.length() < 0.5:
			_nub_offset = Vector2.ZERO
		_apply_nub_position()

	# Throttle decorative HUD pulses to ~15 Hz to keep mobile CanvasItem redraws lean
	_hud_anim_accum += delta
	if _hud_anim_accum >= 0.066:
		var step_dt: float = _hud_anim_accum
		_hud_anim_accum = 0.0

		if _stamina_fill_style:
			if _stamina_ratio < 0.20:
				_is_low_stamina_red = true
				_low_stamina_pulse_time += step_dt * 7.5
				var red_pulse: float = 0.5 + 0.5 * sin(_low_stamina_pulse_time)
				_stamina_fill_style.bg_color = ALERT_RED.lerp(Color(1.0, 0.42, 0.46, 1.0), red_pulse * 0.55)
			elif _is_low_stamina_red:
				_is_low_stamina_red = false
				_low_stamina_pulse_time = 0.0
				_stamina_fill_style.bg_color = LAGOON_TEAL

		if sprint_button and _sprint_ready and not _sprint_pressed_down:
			_sprint_pulse_time += step_dt * 5.2
			var pulse: float = 0.5 + 0.5 * sin(_sprint_pulse_time)
			sprint_button.pivot_offset = sprint_button.size * 0.5
			var s: float = lerpf(1.0, 1.024, pulse)
			sprint_button.scale = Vector2(s, s)


func _input(event: InputEvent) -> void:
	if (results_overlay and results_overlay.visible) or (pre_race_overlay and pre_race_overlay.visible):
		if _active_touch_index != -1 or _using_mouse_drag:
			_release_thumbstick()
		return

	if not steer_thumbstick or not steer_thumbstick.is_visible_in_tree():
		return

	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _active_touch_index == -1 and _is_point_in_thumbstick(touch.position):
				_active_touch_index = touch.index
				_using_mouse_drag = false
				_update_thumbstick_from_point(touch.position)
		elif touch.index == _active_touch_index:
			_release_thumbstick()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _active_touch_index:
			_update_thumbstick_from_point(drag.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION or mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _active_touch_index == -1 and _is_point_in_thumbstick(mb.position):
				_using_mouse_drag = true
				_update_thumbstick_from_point(mb.position)
		elif _using_mouse_drag:
			_release_thumbstick()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if _using_mouse_drag:
			_update_thumbstick_from_point(mm.position)


func _connect_button_signals() -> void:
	if pause_button:
		pause_button.pressed.connect(func(): pause_pressed.emit())
		_wire_press_scale(pause_button)

	if sound_button:
		sound_button.pressed.connect(_on_sound_button_pressed)
		_wire_press_scale(sound_button)

	if music_button:
		music_button.pressed.connect(_on_music_button_pressed)
		_wire_press_scale(music_button)

	if pedal_button:
		pedal_button.pressed.connect(func(): pedal_pressed.emit())
		pedal_button.button_down.connect(func(): pedal_down.emit())
		pedal_button.button_up.connect(func(): pedal_up.emit())
		_wire_press_scale(pedal_button)

	if sprint_button:
		sprint_button.pressed.connect(func(): sprint_pressed.emit())
		sprint_button.button_down.connect(func():
			_sprint_pressed_down = true
			sprint_button.pivot_offset = sprint_button.size * 0.5
			sprint_button.scale = Vector2(0.95, 0.95)
			sprint_down.emit()
		)
		sprint_button.button_up.connect(func():
			_sprint_pressed_down = false
			sprint_button.scale = Vector2.ONE
			sprint_up.emit()
		)

	if brake_button:
		brake_button.pressed.connect(func(): brake_pressed.emit())
		brake_button.button_down.connect(func(): brake_down.emit())
		brake_button.button_up.connect(func(): brake_up.emit())
		_wire_press_scale(brake_button)

	if retry_button:
		retry_button.pressed.connect(func(): retry_requested.emit())
		_wire_press_scale(retry_button)

	if main_menu_button:
		main_menu_button.pressed.connect(func(): main_menu_requested.emit())
		_wire_press_scale(main_menu_button)

	if lets_race_button:
		lets_race_button.pressed.connect(_on_lets_race_pressed)
		_wire_press_scale(lets_race_button)


func _wire_press_scale(btn: Button) -> void:
	btn.button_down.connect(func():
		btn.pivot_offset = btn.size * 0.5
		btn.scale = Vector2(0.95, 0.95)
	)
	btn.button_up.connect(func():
		btn.scale = Vector2.ONE
	)


func _is_point_in_thumbstick(point: Vector2) -> bool:
	var rect: Rect2 = steer_thumbstick.get_global_rect().grow(THUMBSTICK_CAPTURE_PADDING)
	return rect.has_point(point)


func _get_thumbstick_max_radius() -> float:
	if not steer_thumbstick or not thumb_nub:
		return 43.0
	var outer_w: float = maxf(steer_thumbstick.size.x, steer_thumbstick.custom_minimum_size.x)
	var nub_w: float = maxf(thumb_nub.size.x, thumb_nub.custom_minimum_size.x)
	if nub_w <= 0.0:
		nub_w = 60.0
	return maxf(10.0, (outer_w - nub_w) * 0.5 - 4.0)


func _update_thumbstick_from_point(global_point: Vector2) -> void:
	var center: Vector2 = steer_thumbstick.global_position + steer_thumbstick.size * 0.5
	var max_radius: float = _get_thumbstick_max_radius()
	var delta_vec: Vector2 = global_point - center
	if delta_vec.length() > max_radius:
		delta_vec = delta_vec.normalized() * max_radius

	_nub_offset = delta_vec
	_apply_nub_position()

	var raw_x: float = clampf(delta_vec.x / max_radius, -1.0, 1.0)
	var axis: float = 0.0
	if absf(raw_x) >= THUMBSTICK_DEADZONE:
		axis = signf(raw_x) * ((absf(raw_x) - THUMBSTICK_DEADZONE) / (1.0 - THUMBSTICK_DEADZONE))
	_emit_steer_axis(axis)


func _release_thumbstick() -> void:
	_active_touch_index = -1
	_using_mouse_drag = false
	_emit_steer_axis(0.0)


func reset_thumbstick() -> void:
	_active_touch_index = -1
	_using_mouse_drag = false
	_nub_offset = Vector2.ZERO
	_apply_nub_position()
	_emit_steer_axis(0.0)


func _center_thumb_nub() -> void:
	_nub_offset = Vector2.ZERO
	_apply_nub_position()


func _apply_nub_position() -> void:
	if not steer_thumbstick or not thumb_nub:
		return
	var rest_pos: Vector2 = (steer_thumbstick.size - thumb_nub.size) * 0.5
	thumb_nub.position = rest_pos + _nub_offset


func _emit_steer_axis(axis: float) -> void:
	var clamped: float = clampf(axis, -1.0, 1.0)
	if not is_equal_approx(clamped, _last_steer_axis):
		_last_steer_axis = clamped
		steer_axis_changed.emit(clamped)


## Caches RoutePath geometry once inside the 2D vector GPS minimap.
func setup_minimap(path: Path3D) -> void:
	if minimap:
		minimap.set_route_path(path)


## Updates the 2D vector GPS minimap with player, rivals, hazards, finish marker, and optional traffic pips.
func update_minimap(
	player_pos: Vector3,
	player_yaw: float,
	rivals: Array,
	hazards: Array,
	finish_pos: Vector3,
	traffic_positions: PackedVector3Array = PackedVector3Array()
) -> void:
	if minimap:
		minimap.update_radar(player_pos, player_yaw, rivals, hazards, finish_pos, traffic_positions)


## Shows a brief non-blocking notification toast directly beneath the status bars.
func show_toast(message: String, accent_color: Color = DANFO_YELLOW, hold_sec: float = 1.9) -> void:
	if not toast_banner or not toast_label:
		return
	if _toast_tween and _toast_tween.is_running():
		_toast_tween.kill()
		_toast_tween = null

	toast_label.text = message.to_upper()
	if _toast_style:
		_toast_style.border_color = accent_color
	toast_banner.visible = true
	toast_banner.modulate.a = 0.0

	if not is_inside_tree():
		toast_banner.modulate.a = 1.0
		return

	_toast_tween = create_tween()
	_toast_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_toast_tween.tween_property(toast_banner, "modulate:a", 1.0, 0.18)
	_toast_tween.tween_interval(maxf(0.4, hold_sec))
	_toast_tween.tween_property(toast_banner, "modulate:a", 0.0, 0.32)
	_toast_tween.tween_callback(func():
		if toast_banner:
			toast_banner.visible = false
	)


## Displays a fading Lagos district callout above the bottom-right touch controls.
func show_district_callout(district_name: String, subtitle: String = "LAGOS SECTOR") -> void:
	if not district_callout or not district_title_label:
		return
	if _district_tween and _district_tween.is_running():
		_district_tween.kill()
		_district_tween = null

	district_title_label.text = district_name.to_upper()
	if district_sub_label:
		district_sub_label.text = subtitle.to_upper()
	district_callout.visible = true
	district_callout.modulate.a = 0.0

	if not is_inside_tree():
		district_callout.modulate.a = 1.0
		return

	_district_tween = create_tween()
	_district_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_district_tween.tween_property(district_callout, "modulate:a", 1.0, 0.30)
	_district_tween.tween_interval(2.40)
	_district_tween.tween_property(district_callout, "modulate:a", 0.0, 0.50)
	_district_tween.tween_callback(func():
		if district_callout:
			district_callout.visible = false
	)


## Updates the current vehicle speed readout (km/h)
func update_speed(speed: float) -> void:
	var spd_int: int = maxi(0, roundi(speed))
	if spd_int == _last_speed_int:
		return
	_last_speed_int = spd_int
	if speed_label:
		speed_label.text = str(spd_int)


## Updates the locked STAMINA and SPRINT CHARGE bars and numerical percentage
func update_stamina(current: float, maximum: float = 100.0) -> void:
	var safe_max: float = maxf(1.0, maximum)
	var clamped_val: float = clampf(current, 0.0, safe_max)
	var prev_ready: bool = _stamina_ratio >= 0.20
	_stamina_ratio = clamped_val / safe_max
	var now_ready: bool = _stamina_ratio >= 0.20
	if stamina_bar:
		if not is_equal_approx(stamina_bar.max_value, safe_max):
			stamina_bar.max_value = safe_max
		if absf(stamina_bar.value - clamped_val) > 0.15:
			stamina_bar.value = clamped_val
	var pct: int = roundi(_stamina_ratio * 100.0)
	if pct != _last_stamina_pct:
		_last_stamina_pct = pct
		if stamina_value_label:
			stamina_value_label.text = "%d%%" % pct
	if sprint_charge_bar:
		var target_charge: float = 100.0 if now_ready else clampf((_stamina_ratio / 0.20) * 100.0, 0.0, 100.0)
		if absf(sprint_charge_bar.value - target_charge) > 0.5:
			sprint_charge_bar.value = target_charge
	if now_ready != prev_ready or _last_stamina_pct == -1:
		if _sprint_charge_fill_style:
			_sprint_charge_fill_style.bg_color = DANFO_YELLOW if now_ready else MUTED_LOCKED_BG
		if sprint_charge_label:
			sprint_charge_label.text = "SPRINT" if now_ready else "LOW"
			sprint_charge_label.label_settings = _sprint_label_ready_settings if now_ready else _sprint_label_locked_settings


## Sets drafting badge visibility and optional badge text
func set_drafting(active: bool, text: String = "DRAFTING") -> void:
	update_drafting(active, text)


## Updates drafting badge visibility and optional badge text
func update_drafting(active: bool, text: String = "DRAFTING") -> void:
	var upper: String = text.to_upper()
	if active == _last_drafting_active and upper == _last_drafting_text:
		return
	_last_drafting_active = active
	_last_drafting_text = upper
	if drafting_badge:
		drafting_badge.visible = active
	if drafting_label and not upper.is_empty():
		drafting_label.text = upper


## Updates the player race position rank and total racer count
func update_position(pos: int, total_racers: int = 5) -> void:
	var safe_total: int = maxi(1, total_racers)
	if pos == _last_pos_val and safe_total == _last_total_racers:
		return
	_last_pos_val = pos
	_last_total_racers = safe_total
	if position_label:
		position_label.text = _format_ordinal(pos)
	if total_racers_label:
		total_racers_label.text = "/ %d" % safe_total


## Updates route progress bar (accepts 0.0-1.0 or 0-max_val)
func update_progress(progress_val: float, max_val: float = 100.0) -> void:
	var safe_max: float = max_val if max_val > 0.0 else 1.0
	var clamped_val: float = clampf(progress_val, 0.0, safe_max)
	if route_progress_bar:
		if not is_equal_approx(route_progress_bar.max_value, safe_max):
			route_progress_bar.max_value = safe_max
		if absf(route_progress_bar.value - clamped_val) > 0.1:
			route_progress_bar.value = clamped_val
	var pct: int = roundi((clamped_val / safe_max) * 100.0)
	if pct != _last_progress_pct:
		_last_progress_pct = pct
		if route_percent_label:
			route_percent_label.text = "%d%%" % pct


## Updates the race elapsed or lap timer (MM:SS.cs format)
func update_timer(time_seconds: float) -> void:
	var cs: int = roundi(maxf(0.0, time_seconds) * 100.0)
	if cs == _last_timer_cs:
		return
	_last_timer_cs = cs
	if timer_label:
		timer_label.text = _format_time_string(time_seconds)


## Displays the centered countdown banner (3, 2, 1, or GO!) with scale punch.
func show_countdown(text: String, is_go: bool = false) -> void:
	if _countdown_tween and _countdown_tween.is_running():
		_countdown_tween.kill()
		_countdown_tween = null

	if countdown_label:
		countdown_label.text = text
		countdown_label.label_settings = _countdown_go_settings if is_go else _countdown_white_settings

	if countdown_banner:
		countdown_banner.visible = true
		countdown_banner.modulate.a = 1.0
		countdown_banner.pivot_offset = countdown_banner.size * 0.5
		if is_inside_tree():
			countdown_banner.scale = Vector2(1.22, 1.22)
			_countdown_tween = create_tween()
			_countdown_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_countdown_tween.tween_property(countdown_banner, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			countdown_banner.scale = Vector2.ONE


## Smoothly fades out and hides the countdown banner.
func fade_out_countdown(duration: float = 0.35) -> void:
	if not countdown_banner or not countdown_banner.visible:
		return
	if _countdown_tween and _countdown_tween.is_running():
		_countdown_tween.kill()
	_countdown_tween = create_tween()
	_countdown_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_countdown_tween.tween_property(countdown_banner, "modulate:a", 0.0, maxf(0.05, duration))
	_countdown_tween.tween_callback(hide_countdown)


## Immediately hides the countdown banner and resets alpha/scale.
func hide_countdown() -> void:
	if _countdown_tween and _countdown_tween.is_running():
		_countdown_tween.kill()
	_countdown_tween = null
	if countdown_banner:
		countdown_banner.visible = false
		countdown_banner.modulate.a = 1.0
		countdown_banner.scale = Vector2.ONE


## Reveals the full-width RACE COMPLETE results band with stats, unlock status, and 1ST-5TH standings.
func show_results(
	finish_rank: int,
	finish_time: float,
	best_time: float,
	is_new_best: bool,
	top_speed_kmh: float,
	standings: Array = [],
	unlock_status: String = ""
) -> void:
	reset_thumbstick()
	hide_countdown()
	set_drafting(false)

	if results_header_label:
		results_header_label.text = "%s PLACE — RACE COMPLETE" % _format_ordinal(finish_rank)
	if finish_time_value:
		finish_time_value.text = _format_time_string(finish_time)
	if best_time_value:
		var display_best: float = finish_time if best_time <= 0.0 else best_time
		best_time_value.text = _format_time_string(display_best)
	if new_best_badge:
		new_best_badge.visible = is_new_best
	if top_speed_value:
		top_speed_value.text = "%d KM/H" % maxi(0, roundi(top_speed_kmh))
	if unlock_status_value:
		if not unlock_status.is_empty():
			unlock_status_value.text = unlock_status.to_upper()
		elif finish_rank == 1:
			unlock_status_value.text = "CHAMPION GREEN UNLOCKED!"
		else:
			unlock_status_value.text = "WIN 1ST FOR CHAMPION GREEN"

	_populate_standings_list(standings, finish_rank, finish_time)

	if results_overlay:
		results_overlay.visible = true
	if retry_button and is_inside_tree():
		retry_button.grab_focus()


func _populate_standings_list(standings: Array, finish_rank: int, finish_time: float) -> void:
	if not standings_list:
		return
	for child in standings_list.get_children():
		child.queue_free()

	var rows: Array = standings
	if rows.is_empty():
		rows = [{
			"rank": finish_rank,
			"name": "YOU",
			"time_text": _format_time_string(finish_time),
			"is_player": true,
		}]

	for entry in rows:
		var is_player: bool = bool(entry.get("is_player", false))
		var row_panel := PanelContainer.new()
		var row_style := StyleBoxFlat.new()
		row_style.content_margin_left = 14.0
		row_style.content_margin_top = 5.0
		row_style.content_margin_right = 14.0
		row_style.content_margin_bottom = 5.0
		row_style.bg_color = Color(1.0, 0.756863, 0.027451, 0.16) if is_player else Color(0.0862745, 0.129412, 0.156863, 0.45)
		row_style.border_width_left = 3 if is_player else 1
		row_style.border_color = DANFO_YELLOW if is_player else Color(0.972549, 0.980392, 0.988235, 0.18)
		row_panel.add_theme_stylebox_override("panel", row_style)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 16)
		row_panel.add_child(hbox)

		var lbl_settings: LabelSettings = _standings_player_settings if is_player else _standings_normal_settings

		var rank_lbl := Label.new()
		rank_lbl.custom_minimum_size = Vector2(68, 0)
		rank_lbl.text = _format_ordinal(int(entry.get("rank", 1)))
		rank_lbl.label_settings = lbl_settings
		hbox.add_child(rank_lbl)

		var name_lbl := Label.new()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text = str(entry.get("name", "RIDER")).to_upper()
		name_lbl.label_settings = lbl_settings
		hbox.add_child(name_lbl)

		var time_lbl := Label.new()
		time_lbl.text = str(entry.get("time_text", "--:--.--"))
		time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		time_lbl.label_settings = lbl_settings
		hbox.add_child(time_lbl)

		standings_list.add_child(row_panel)


## Hides the post-race results overlay.
func hide_results() -> void:
	if new_best_badge:
		new_best_badge.visible = false
	if results_overlay:
		results_overlay.visible = false


## Displays the translucent pre-race Race Briefing hint card before starting countdown.
func show_pre_race_hint() -> void:
	reset_thumbstick()
	hide_countdown()
	hide_results()
	if pre_race_overlay:
		pre_race_overlay.visible = true
	if lets_race_button and is_inside_tree():
		lets_race_button.grab_focus()


## Hides the pre-race briefing hint card.
func hide_pre_race_hint() -> void:
	if pre_race_overlay:
		pre_race_overlay.visible = false


## Updates SprintButton visual cue (Danfo Yellow pulse vs muted slate LOW STAMINA).
func set_sprint_ready(is_ready: bool) -> void:
	if not sprint_button:
		_sprint_ready = is_ready
		return
	var target_style: StyleBoxFlat = _sprint_ready_style if is_ready else _sprint_locked_style
	if _sprint_ready == is_ready and sprint_button.get_theme_stylebox("normal") == target_style:
		return
	_sprint_ready = is_ready
	if is_ready:
		if _sprint_ready_style:
			sprint_button.add_theme_stylebox_override("normal", _sprint_ready_style)
		if sprint_main_label:
			sprint_main_label.text = "SPRINT"
			sprint_main_label.add_theme_color_override("font_color", CHARCOAL_DARK)
		if sprint_sub_label:
			sprint_sub_label.text = "SPRINT READY"
			sprint_sub_label.add_theme_color_override("font_color", Color(0.043, 0.055, 0.071, 0.92))
	else:
		_sprint_pulse_time = 0.0
		if not _sprint_pressed_down:
			sprint_button.scale = Vector2.ONE
		if _sprint_locked_style:
			sprint_button.add_theme_stylebox_override("normal", _sprint_locked_style)
		if sprint_main_label:
			sprint_main_label.text = "SPRINT"
			sprint_main_label.add_theme_color_override("font_color", MUTED_SLATE_TEXT)
		if sprint_sub_label:
			sprint_sub_label.text = "LOW STAMINA"
			sprint_sub_label.add_theme_color_override("font_color", Color(0.95, 0.65, 0.35, 0.95))


func _on_lets_race_pressed() -> void:
	hide_pre_race_hint()
	pre_race_started.emit()


func _build_dynamic_styles() -> void:
	_sprint_ready_style = StyleBoxFlat.new()
	_sprint_ready_style.content_margin_left = 12.0
	_sprint_ready_style.content_margin_top = 8.0
	_sprint_ready_style.content_margin_right = 12.0
	_sprint_ready_style.content_margin_bottom = 8.0
	_sprint_ready_style.bg_color = DANFO_YELLOW
	_sprint_ready_style.set_corner_radius_all(2)
	_sprint_ready_style.set_border_width_all(2)
	_sprint_ready_style.border_color = EXPRESSWAY_WHITE

	_sprint_locked_style = StyleBoxFlat.new()
	_sprint_locked_style.content_margin_left = 12.0
	_sprint_locked_style.content_margin_top = 8.0
	_sprint_locked_style.content_margin_right = 12.0
	_sprint_locked_style.content_margin_bottom = 8.0
	_sprint_locked_style.bg_color = MUTED_LOCKED_BG
	_sprint_locked_style.set_corner_radius_all(2)
	_sprint_locked_style.set_border_width_all(2)
	_sprint_locked_style.border_color = MUTED_SLATE_BORDER

	_stamina_fill_style = StyleBoxFlat.new()
	_stamina_fill_style.bg_color = LAGOON_TEAL
	if stamina_bar:
		stamina_bar.add_theme_stylebox_override("fill", _stamina_fill_style)

	_sprint_charge_fill_style = StyleBoxFlat.new()
	_sprint_charge_fill_style.bg_color = DANFO_YELLOW
	if sprint_charge_bar:
		sprint_charge_bar.add_theme_stylebox_override("fill", _sprint_charge_fill_style)

	_toast_style = StyleBoxFlat.new()
	_toast_style.content_margin_left = 10.0
	_toast_style.content_margin_top = 6.0
	_toast_style.content_margin_right = 10.0
	_toast_style.content_margin_bottom = 6.0
	_toast_style.bg_color = Color(0.0431373, 0.054902, 0.0705882, 0.88)
	_toast_style.border_width_left = 4
	_toast_style.border_width_top = 1
	_toast_style.border_width_right = 1
	_toast_style.border_width_bottom = 1
	_toast_style.border_color = DANFO_YELLOW
	if toast_banner:
		toast_banner.add_theme_stylebox_override("panel", _toast_style)

	_countdown_white_settings = LabelSettings.new()
	_countdown_white_settings.font_size = 112
	_countdown_white_settings.font_color = EXPRESSWAY_WHITE
	_countdown_white_settings.outline_size = 8
	_countdown_white_settings.outline_color = Color(0.03, 0.04, 0.06, 0.98)
	_countdown_white_settings.shadow_size = 4
	_countdown_white_settings.shadow_color = Color(0, 0, 0, 0.75)
	_countdown_white_settings.shadow_offset = Vector2(3, 4)

	_countdown_go_settings = _countdown_white_settings.duplicate() as LabelSettings
	_countdown_go_settings.font_color = LAGOON_TEAL

	_sprint_label_ready_settings = LabelSettings.new()
	_sprint_label_ready_settings.font_size = 12
	_sprint_label_ready_settings.font_color = DANFO_YELLOW
	_sprint_label_ready_settings.outline_size = 3
	_sprint_label_ready_settings.outline_color = Color(0.03, 0.04, 0.06, 0.95)

	_sprint_label_locked_settings = _sprint_label_ready_settings.duplicate() as LabelSettings
	_sprint_label_locked_settings.font_color = MUTED_SLATE_TEXT

	_standings_normal_settings = LabelSettings.new()
	_standings_normal_settings.font_size = 18
	_standings_normal_settings.font_color = EXPRESSWAY_WHITE
	_standings_normal_settings.outline_size = 3
	_standings_normal_settings.outline_color = Color(0.03, 0.04, 0.06, 0.95)

	_standings_player_settings = _standings_normal_settings.duplicate() as LabelSettings
	_standings_player_settings.font_color = DANFO_YELLOW


func _update_safe_area_margins() -> void:
	if not root_margin:
		return
	var win_size: Vector2i = DisplayServer.window_get_size()
	var safe_area: Rect2i = DisplayServer.get_display_safe_area()
	var vp_size: Vector2 = get_viewport().get_visible_rect().size if get_viewport() else Vector2(1920.0, 1080.0)
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = Vector2(1920.0, 1080.0)

	var pad_l: int = BASE_SAFE_MARGIN_PX
	var pad_t: int = BASE_SAFE_MARGIN_PX
	var pad_r: int = BASE_SAFE_MARGIN_PX
	var pad_b: int = BASE_SAFE_MARGIN_PX

	if win_size.x > 0 and win_size.y > 0 and safe_area.size.x > 0 and safe_area.size.y > 0:
		var sx: float = vp_size.x / float(win_size.x)
		var sy: float = vp_size.y / float(win_size.y)
		var max_x: int = roundi(vp_size.x * MAX_SAFE_INSET_RATIO)
		var max_y: int = roundi(vp_size.y * MAX_SAFE_INSET_RATIO)

		var raw_l: int = maxi(0, safe_area.position.x)
		var raw_t: int = maxi(0, safe_area.position.y)
		var raw_r: int = maxi(0, win_size.x - safe_area.end.x)
		var raw_b: int = maxi(0, win_size.y - safe_area.end.y)

		pad_l = maxi(BASE_SAFE_MARGIN_PX, mini(max_x, roundi(float(raw_l) * sx)))
		pad_t = maxi(BASE_SAFE_MARGIN_PX, mini(max_y, roundi(float(raw_t) * sy)))
		pad_r = maxi(BASE_SAFE_MARGIN_PX, mini(max_x, roundi(float(raw_r) * sx)))
		pad_b = maxi(BASE_SAFE_MARGIN_PX, mini(max_y, roundi(float(raw_b) * sy)))

	root_margin.add_theme_constant_override("margin_left", pad_l)
	root_margin.add_theme_constant_override("margin_top", pad_t)
	root_margin.add_theme_constant_override("margin_right", pad_r)
	root_margin.add_theme_constant_override("margin_bottom", pad_b)


## Sets raw text for the timer (e.g. for custom formats or splits)
func set_timer_text(text: String) -> void:
	if timer_label:
		timer_label.text = text


func _on_sound_button_pressed() -> void:
	var am: Node = _audio()
	if am:
		am.toggle_mute()


func _on_music_button_pressed() -> void:
	var am: Node = _audio()
	if am:
		am.toggle_music_mute()


func _sync_sound_button() -> void:
	var am: Node = _audio()
	_update_sound_button_visual(am.is_muted() if am else false)
	_update_music_button_visual(am.is_music_muted() if am else false)


func _update_sound_button_visual(is_muted: bool) -> void:
	_apply_toggle_style(sound_button, "SFX OFF" if is_muted else "SFX", is_muted, LAGOON_TEAL)


func _update_music_button_visual(is_music_muted: bool) -> void:
	_apply_toggle_style(music_button, "BGM OFF" if is_music_muted else "BGM", is_music_muted, DANFO_YELLOW)


func _apply_toggle_style(btn: Button, label_text: String, is_off: bool, active_border: Color) -> void:
	if not btn:
		return
	btn.text = label_text
	btn.add_theme_color_override("font_color", MUTED_SLATE_TEXT if is_off else EXPRESSWAY_WHITE)
	var style := StyleBoxFlat.new()
	style.content_margin_left = 10.0
	style.content_margin_top = 8.0
	style.content_margin_right = 10.0
	style.content_margin_bottom = 8.0
	style.bg_color = CHARCOAL_BG
	style.set_corner_radius_all(2)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 2
	style.border_color = MUTED_SLATE_BORDER if is_off else active_border
	btn.add_theme_stylebox_override("normal", style)


func _format_time_string(time_seconds: float) -> String:
	var total_ms: int = roundi(maxf(0.0, time_seconds) * 1000.0)
	var minutes: int = total_ms / 60000
	var seconds: int = (total_ms / 1000) % 60
	var hundredths: int = (total_ms % 1000) / 10
	return "%02d:%02d.%02d" % [minutes, seconds, hundredths]


func _format_ordinal(n: int) -> String:
	var abs_n: int = absi(n)
	var mod100: int = abs_n % 100
	if mod100 in [11, 12, 13]:
		return "%dTH" % n
	match abs_n % 10:
		1:
			return "%dST" % n
		2:
			return "%dND" % n
		3:
			return "%dRD" % n
		_:
			return "%dTH" % n
