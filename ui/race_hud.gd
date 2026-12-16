class_name RaceHUD
extends CanvasLayer
## RaceHUD manages the in-race landscape HUD overlay (1920x1080).
## Dispatches button actions, virtual thumbstick steering axis, and telemetry updates.

const THUMBSTICK_DEADZONE: float = 0.08
const THUMBSTICK_RETURN_SPEED: float = 20.0
const THUMBSTICK_CAPTURE_PADDING: float = 24.0
const EXPRESSWAY_WHITE: Color = Color(0.972549, 0.980392, 0.988235, 1.0)
const LAGOON_TEAL: Color = Color(0.0, 0.658824, 0.588235, 1.0)
const DANFO_YELLOW: Color = Color(1.0, 0.756863, 0.027451, 1.0)
const MUTED_SLATE_TEXT: Color = Color(0.68, 0.75, 0.80, 0.88)
const MUTED_SLATE_BORDER: Color = Color(0.35, 0.43, 0.49, 0.65)
const ASPHALT_SLATE_BG: Color = Color(0.0862745, 0.129412, 0.156863, 0.8)

# Steering & button interaction signals
signal steer_axis_changed(axis: float)
signal pause_pressed
signal pedal_pressed
signal sprint_pressed
signal brake_pressed
signal retry_requested
signal main_menu_requested

# Continuous hold/release signals for driving controls
signal pedal_down
signal pedal_up
signal sprint_down
signal sprint_up
signal brake_down
signal brake_up

# Node references via unique names
@onready var pause_button: Button = %PauseButton
@onready var sound_button: Button = %SoundButton
@onready var music_button: Button = %MusicButton
@onready var position_label: Label = %PositionLabel
@onready var total_racers_label: Label = %TotalRacersLabel
@onready var route_progress_bar: ProgressBar = %RouteProgressBar
@onready var route_percent_label: Label = %RoutePercentLabel
@onready var speed_label: Label = %SpeedLabel
@onready var timer_label: Label = %TimerLabel
@onready var steer_thumbstick: Control = %SteerThumbstick
@onready var outer_ring: Panel = %OuterRing
@onready var thumb_nub: Panel = %ThumbNub
@onready var drafting_badge: PanelContainer = %DraftingBadge
@onready var drafting_label: Label = %DraftingLabel
@onready var stamina_bar: ProgressBar = %StaminaBar
@onready var stamina_value_label: Label = %StaminaValueLabel
@onready var brake_button: Button = %BrakeButton
@onready var sprint_button: Button = %SprintButton
@onready var pedal_button: Button = %PedalButton
@onready var countdown_banner: PanelContainer = %CountdownBanner
@onready var countdown_label: Label = %CountdownLabel
@onready var results_overlay: ColorRect = %ResultsOverlay
@onready var results_panel: PanelContainer = %ResultsPanel
@onready var results_header_label: Label = %ResultsHeaderLabel
@onready var finish_time_value: Label = %FinishTimeValue
@onready var best_time_value: Label = %BestTimeValue
@onready var new_best_badge: PanelContainer = %NewBestBadge
@onready var top_speed_value: Label = %TopSpeedValue
@onready var retry_button: Button = %RetryButton
@onready var main_menu_button: Button = %MainMenuButton

var _active_touch_index: int = -1
var _using_mouse_drag: bool = false
var _nub_offset: Vector2 = Vector2.ZERO
var _last_steer_axis: float = 0.0
var _countdown_tween: Tween = null


func _audio() -> Node:
	return get_node_or_null("/root/AudioManager")


func _ready() -> void:
	_connect_button_signals()
	_center_thumb_nub()
	hide_countdown()
	hide_results()
	_sync_sound_button()
	var am: Node = _audio()
	if am:
		if not am.mute_changed.is_connected(_update_sound_button_visual):
			am.mute_changed.connect(_update_sound_button_visual)
		if not am.music_mute_changed.is_connected(_update_music_button_visual):
			am.music_mute_changed.connect(_update_music_button_visual)
	# Initialize default visual state
	update_speed(0.0)
	update_stamina(100.0, 100.0)
	set_drafting(false)
	update_position(1, 5)
	update_progress(0.0, 100.0)
	update_timer(0.0)


func _exit_tree() -> void:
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


func _input(event: InputEvent) -> void:
	if results_overlay and results_overlay.visible:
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

	if sound_button:
		sound_button.pressed.connect(_on_sound_button_pressed)

	if music_button:
		music_button.pressed.connect(_on_music_button_pressed)

	if pedal_button:
		pedal_button.pressed.connect(func(): pedal_pressed.emit())
		pedal_button.button_down.connect(func(): pedal_down.emit())
		pedal_button.button_up.connect(func(): pedal_up.emit())

	if sprint_button:
		sprint_button.pressed.connect(func(): sprint_pressed.emit())
		sprint_button.button_down.connect(func(): sprint_down.emit())
		sprint_button.button_up.connect(func(): sprint_up.emit())

	if brake_button:
		brake_button.pressed.connect(func(): brake_pressed.emit())
		brake_button.button_down.connect(func(): brake_down.emit())
		brake_button.button_up.connect(func(): brake_up.emit())

	if retry_button:
		retry_button.pressed.connect(func(): retry_requested.emit())

	if main_menu_button:
		main_menu_button.pressed.connect(func(): main_menu_requested.emit())


func _is_point_in_thumbstick(point: Vector2) -> bool:
	var rect: Rect2 = steer_thumbstick.get_global_rect().grow(THUMBSTICK_CAPTURE_PADDING)
	return rect.has_point(point)


func _get_thumbstick_max_radius() -> float:
	if not steer_thumbstick or not thumb_nub:
		return 43.0
	var outer_w: float = maxf(steer_thumbstick.size.x, steer_thumbstick.custom_minimum_size.x)
	var nub_w: float = maxf(thumb_nub.size.x, thumb_nub.custom_minimum_size.x)
	if nub_w <= 0.0:
		nub_w = 62.0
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


## Updates the current vehicle speed readout (km/h)
func update_speed(speed: float) -> void:
	if speed_label:
		speed_label.text = str(maxi(0, roundi(speed)))


## Updates the stamina bar and numerical percentage
func update_stamina(current: float, maximum: float = 100.0) -> void:
	var safe_max: float = maxf(1.0, maximum)
	var clamped_val: float = clampf(current, 0.0, safe_max)
	if stamina_bar:
		stamina_bar.max_value = safe_max
		stamina_bar.value = clamped_val
	if stamina_value_label:
		var pct: int = roundi((clamped_val / safe_max) * 100.0)
		stamina_value_label.text = "%d%%" % pct


## Sets drafting badge visibility and optional badge text
func set_drafting(active: bool, text: String = "DRAFTING") -> void:
	update_drafting(active, text)


## Updates drafting badge visibility and optional badge text
func update_drafting(active: bool, text: String = "DRAFTING") -> void:
	if drafting_badge:
		drafting_badge.visible = active
	if drafting_label and not text.is_empty():
		drafting_label.text = text


## Updates the player race position rank and total racer count
func update_position(pos: int, total_racers: int = 5) -> void:
	if position_label:
		position_label.text = _format_ordinal(pos)
	if total_racers_label:
		total_racers_label.text = "/ %d" % maxi(1, total_racers)


## Updates route progress bar (accepts 0.0-1.0 or 0-max_val)
func update_progress(progress_val: float, max_val: float = 100.0) -> void:
	var safe_max: float = max_val if max_val > 0.0 else 1.0
	var clamped_val: float = clampf(progress_val, 0.0, safe_max)
	if route_progress_bar:
		route_progress_bar.max_value = safe_max
		route_progress_bar.value = clamped_val
	if route_percent_label:
		var pct: int = roundi((clamped_val / safe_max) * 100.0)
		route_percent_label.text = "%d%%" % pct


## Updates the race elapsed or lap timer (MM:SS.cs format)
func update_timer(time_seconds: float) -> void:
	if timer_label:
		timer_label.text = _format_time_string(time_seconds)


## Displays the centered Nigerian expressway countdown banner (3, 2, 1, or GO!).
func show_countdown(text: String, is_go: bool = false) -> void:
	if _countdown_tween and _countdown_tween.is_running():
		_countdown_tween.kill()
		_countdown_tween = null

	if countdown_label:
		countdown_label.text = text
		countdown_label.add_theme_color_override("font_color", LAGOON_TEAL if is_go else EXPRESSWAY_WHITE)

	if countdown_banner:
		countdown_banner.visible = true
		countdown_banner.modulate.a = 1.0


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


## Immediately hides the countdown banner and resets alpha.
func hide_countdown() -> void:
	if _countdown_tween and _countdown_tween.is_running():
		_countdown_tween.kill()
	_countdown_tween = null
	if countdown_banner:
		countdown_banner.visible = false
		countdown_banner.modulate.a = 1.0


## Reveals the post-race results overlay with finish rank, times, NEW BEST! flag, and top speed.
func show_results(finish_rank: int, finish_time: float, best_time: float, is_new_best: bool, top_speed_kmh: float) -> void:
	reset_thumbstick()
	hide_countdown()
	set_drafting(false)

	if results_header_label:
		results_header_label.text = "FINISH — %s PLACE" % _format_ordinal(finish_rank).to_upper()
	if finish_time_value:
		finish_time_value.text = _format_time_string(finish_time)
	if best_time_value:
		var display_best: float = finish_time if best_time <= 0.0 else best_time
		best_time_value.text = _format_time_string(display_best)
	if new_best_badge:
		new_best_badge.visible = is_new_best
	if top_speed_value:
		top_speed_value.text = "%d KM/H" % maxi(0, roundi(top_speed_kmh))

	if results_overlay:
		results_overlay.visible = true
	if retry_button and is_inside_tree():
		retry_button.grab_focus()


## Hides the post-race results overlay.
func hide_results() -> void:
	if new_best_badge:
		new_best_badge.visible = false
	if results_overlay:
		results_overlay.visible = false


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
	_apply_toggle_style(sound_button, "MUTE" if is_muted else "SOUND ON", is_muted, LAGOON_TEAL)


func _update_music_button_visual(is_music_muted: bool) -> void:
	_apply_toggle_style(music_button, "MUSIC OFF" if is_music_muted else "MUSIC ON", is_music_muted, DANFO_YELLOW)


func _apply_toggle_style(btn: Button, label_text: String, is_off: bool, active_border: Color) -> void:
	if not btn:
		return
	btn.text = label_text
	btn.add_theme_color_override("font_color", MUTED_SLATE_TEXT if is_off else EXPRESSWAY_WHITE)
	var style := StyleBoxFlat.new()
	style.content_margin_left = 14.0
	style.content_margin_top = 10.0
	style.content_margin_right = 14.0
	style.content_margin_bottom = 10.0
	style.bg_color = ASPHALT_SLATE_BG
	style.set_corner_radius_all(12)
	style.set_border_width_all(2)
	style.border_color = MUTED_SLATE_BORDER if is_off else active_border
	style.anti_aliasing = true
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
		return str(n) + "th"
	match abs_n % 10:
		1:
			return str(n) + "st"
		2:
			return str(n) + "nd"
		3:
			return str(n) + "rd"
		_:
			return str(n) + "th"
