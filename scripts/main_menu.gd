class_name MainMenu
extends Control
## Top-tabbed street-racer Main Menu for Pedal Africa (1920x1080 landscape).
## Tabs: RACE | GARAGE | CONTROLS | SETTINGS with persistent SaveManager & AudioManager
## integration and fixed window-relative Android safe-area padding.

const MAIN_RACE_SCENE: String = "res://scenes/main_race.tscn"
const BASE_SAFE_MARGIN_PX: int = 36
const MAX_SAFE_INSET_RATIO: float = 0.15

const CHARCOAL_BG: Color = Color(0.0431373, 0.054902, 0.0705882, 0.82)
const CHARCOAL_DARK: Color = Color(0.0431373, 0.054902, 0.0705882, 1.0)
const EXPRESSWAY_WHITE: Color = Color(0.972549, 0.980392, 0.988235, 1.0)
const LAGOON_TEAL: Color = Color(0.0, 0.658824, 0.588235, 1.0)
const DANFO_YELLOW: Color = Color(1.0, 0.756863, 0.027451, 1.0)
const MUTED_SLATE_TEXT: Color = Color(0.68, 0.75, 0.80, 0.88)
const MUTED_SLATE_BORDER: Color = Color(0.35, 0.43, 0.49, 0.65)

@onready var safe_margin: MarginContainer = $SafeMargin
@onready var logo_wordmark: TextureRect = %LogoWordmark
@onready var tab_race_button: Button = %TabRaceButton
@onready var tab_garage_button: Button = %TabGarageButton
@onready var tab_controls_button: Button = %TabControlsButton
@onready var tab_settings_button: Button = %TabSettingsButton
@onready var race_tab_panel: VBoxContainer = %RaceTabPanel
@onready var garage_tab_panel: VBoxContainer = %GarageTabPanel
@onready var controls_tab_panel: VBoxContainer = %ControlsTabPanel
@onready var settings_tab_panel: VBoxContainer = %SettingsTabPanel
@onready var play_race_button: Button = %PlayRaceButton
@onready var cta_kit_summary: Label = %CtaKitSummary
@onready var sound_button: Button = %SoundButton
@onready var music_button: Button = %MusicButton
@onready var personal_best_value: Label = %PersonalBestValue
@onready var swatch_sunset_button: Button = %SwatchSunsetButton
@onready var swatch_teal_button: Button = %SwatchTealButton
@onready var swatch_champion_button: Button = %SwatchChampionButton
@onready var sunset_badge_label: Label = %SunsetBadgeLabel
@onready var teal_badge_label: Label = %TealBadgeLabel
@onready var champion_name_label: Label = %ChampionNameLabel
@onready var champion_lock_label: Label = %ChampionLockLabel

var _tab_active_style: StyleBoxFlat = null
var _tab_inactive_style: StyleBoxFlat = null
var _active_tab: String = "race"


func _audio() -> Node:
	return get_node_or_null("/root/AudioManager")


func _ready() -> void:
	_build_tab_styles()
	if logo_wordmark:
		logo_wordmark.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		logo_wordmark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

	if tab_race_button:
		tab_race_button.pressed.connect(func(): _switch_tab("race"))
	if tab_garage_button:
		tab_garage_button.pressed.connect(func(): _switch_tab("garage"))
	if tab_controls_button:
		tab_controls_button.pressed.connect(func(): _switch_tab("controls"))
	if tab_settings_button:
		tab_settings_button.pressed.connect(func(): _switch_tab("settings"))

	if play_race_button:
		play_race_button.pressed.connect(_on_play_race_pressed)
		play_race_button.grab_focus()

	if sound_button:
		sound_button.pressed.connect(_on_sound_button_pressed)
	if music_button:
		music_button.pressed.connect(_on_music_button_pressed)

	if swatch_sunset_button:
		swatch_sunset_button.pressed.connect(func(): _select_colorway("lagos_sunset"))
	if swatch_teal_button:
		swatch_teal_button.pressed.connect(func(): _select_colorway("lagoon_teal"))
	if swatch_champion_button:
		swatch_champion_button.pressed.connect(func(): _select_colorway("champion_green"))

	var am: Node = _audio()
	if am:
		if not am.mute_changed.is_connected(_update_sound_button_visual):
			am.mute_changed.connect(_update_sound_button_visual)
		if not am.music_mute_changed.is_connected(_update_music_button_visual):
			am.music_mute_changed.connect(_update_music_button_visual)
	_update_sound_button_visual(am.is_muted() if am else false)
	_update_music_button_visual(am.is_music_muted() if am else false)

	_switch_tab("race", false)
	_refresh_event_and_colorways()
	_update_safe_area_margins()
	if get_viewport() and not get_viewport().size_changed.is_connected(_update_safe_area_margins):
		get_viewport().size_changed.connect(_update_safe_area_margins)


func _exit_tree() -> void:
	if get_viewport() and get_viewport().size_changed.is_connected(_update_safe_area_margins):
		get_viewport().size_changed.disconnect(_update_safe_area_margins)
	var am: Node = _audio()
	if am:
		if am.mute_changed.is_connected(_update_sound_button_visual):
			am.mute_changed.disconnect(_update_sound_button_visual)
		if am.music_mute_changed.is_connected(_update_music_button_visual):
			am.music_mute_changed.disconnect(_update_music_button_visual)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER or event.keycode == KEY_SPACE:
			_on_play_race_pressed()


func _build_tab_styles() -> void:
	_tab_active_style = StyleBoxFlat.new()
	_tab_active_style.content_margin_left = 26.0
	_tab_active_style.content_margin_top = 12.0
	_tab_active_style.content_margin_right = 26.0
	_tab_active_style.content_margin_bottom = 12.0
	_tab_active_style.bg_color = EXPRESSWAY_WHITE
	_tab_active_style.border_width_bottom = 3
	_tab_active_style.border_color = DANFO_YELLOW

	_tab_inactive_style = StyleBoxFlat.new()
	_tab_inactive_style.content_margin_left = 26.0
	_tab_inactive_style.content_margin_top = 12.0
	_tab_inactive_style.content_margin_right = 26.0
	_tab_inactive_style.content_margin_bottom = 12.0
	_tab_inactive_style.bg_color = CHARCOAL_BG
	_tab_inactive_style.set_border_width_all(1)
	_tab_inactive_style.border_color = Color(0.972549, 0.980392, 0.988235, 0.16)


func _switch_tab(tab_id: String, play_sfx: bool = true) -> void:
	_active_tab = tab_id
	if play_sfx:
		var am: Node = _audio()
		if am:
			am.play_ui_click()

	if race_tab_panel:
		race_tab_panel.visible = (tab_id == "race")
	if garage_tab_panel:
		garage_tab_panel.visible = (tab_id == "garage")
	if controls_tab_panel:
		controls_tab_panel.visible = (tab_id == "controls")
	if settings_tab_panel:
		settings_tab_panel.visible = (tab_id == "settings")

	_apply_tab_button_visual(tab_race_button, tab_id == "race")
	_apply_tab_button_visual(tab_garage_button, tab_id == "garage")
	_apply_tab_button_visual(tab_controls_button, tab_id == "controls")
	_apply_tab_button_visual(tab_settings_button, tab_id == "settings")


func _apply_tab_button_visual(btn: Button, is_active: bool) -> void:
	if not btn:
		return
	var style: StyleBoxFlat = _tab_active_style if is_active else _tab_inactive_style
	var col: Color = CHARCOAL_DARK if is_active else EXPRESSWAY_WHITE
	btn.add_theme_stylebox_override("normal", style)
	btn.add_theme_stylebox_override("hover", style)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_color_override("font_color", col)
	btn.add_theme_color_override("font_hover_color", col)
	btn.add_theme_color_override("font_pressed_color", col)


func _on_play_race_pressed() -> void:
	var am: Node = _audio()
	if am:
		am.play_ui_click()
	get_tree().change_scene_to_file(MAIN_RACE_SCENE)


func _on_sound_button_pressed() -> void:
	var am: Node = _audio()
	if am:
		am.toggle_mute()


func _on_music_button_pressed() -> void:
	var am: Node = _audio()
	if am:
		am.toggle_music_mute()


func _select_colorway(colorway_id: String) -> void:
	if not SaveManager.is_colorway_unlocked(colorway_id):
		return
	var am: Node = _audio()
	if am:
		am.play_ui_click()
	SaveManager.set_selected_colorway(colorway_id)
	_refresh_event_and_colorways()


func _refresh_event_and_colorways() -> void:
	var best_sec: float = SaveManager.get_best_time_1800m()
	if personal_best_value:
		personal_best_value.text = _format_time_string(best_sec) if best_sec > 0.0 else "--:--.--"

	var selected: String = SaveManager.get_selected_colorway()
	var champ_unlocked: bool = SaveManager.is_colorway_unlocked(SaveManager.CHAMPION_COLORWAY)

	if cta_kit_summary:
		var kit_label: String = "LAGOS SUNSET"
		match selected:
			"lagoon_teal":
				kit_label = "LAGOON TEAL"
			"champion_green":
				kit_label = "CHAMPION GREEN"
		cta_kit_summary.text = "KIT: %s" % kit_label

	if sunset_badge_label:
		sunset_badge_label.text = "SELECTED" if selected == "lagos_sunset" else "OWNED"
		sunset_badge_label.add_theme_color_override("font_color", DANFO_YELLOW if selected == "lagos_sunset" else LAGOON_TEAL)

	if teal_badge_label:
		teal_badge_label.text = "SELECTED" if selected == "lagoon_teal" else "OWNED"
		teal_badge_label.add_theme_color_override("font_color", DANFO_YELLOW if selected == "lagoon_teal" else LAGOON_TEAL)

	if swatch_champion_button:
		swatch_champion_button.disabled = not champ_unlocked
	if champion_name_label:
		champion_name_label.add_theme_color_override("font_color", EXPRESSWAY_WHITE if champ_unlocked else MUTED_SLATE_TEXT)
	if champion_lock_label:
		if not champ_unlocked:
			champion_lock_label.text = "WIN 1ST TO UNLOCK"
			champion_lock_label.add_theme_color_override("font_color", Color(1.0, 0.756863, 0.027451, 0.9))
		elif selected == "champion_green":
			champion_lock_label.text = "SELECTED"
			champion_lock_label.add_theme_color_override("font_color", DANFO_YELLOW)
		else:
			champion_lock_label.text = "UNLOCKED"
			champion_lock_label.add_theme_color_override("font_color", LAGOON_TEAL)

	_apply_swatch_style(swatch_sunset_button, selected == "lagos_sunset", true)
	_apply_swatch_style(swatch_teal_button, selected == "lagoon_teal", true)
	_apply_swatch_style(swatch_champion_button, selected == "champion_green", champ_unlocked)


func _apply_swatch_style(btn: Button, is_selected: bool, is_unlocked: bool) -> void:
	if not btn:
		return
	var style := StyleBoxFlat.new()
	style.content_margin_left = 14.0
	style.content_margin_top = 14.0
	style.content_margin_right = 14.0
	style.content_margin_bottom = 14.0
	style.bg_color = Color(0.095, 0.145, 0.18, 0.96) if is_selected else Color(0.0431373, 0.054902, 0.0705882, 0.88 if is_unlocked else 0.55)
	style.set_corner_radius_all(2)
	style.set_border_width_all(3 if is_selected else 1)
	if not is_unlocked:
		style.border_color = Color(0.28, 0.34, 0.38, 0.5)
	elif is_selected:
		style.border_color = DANFO_YELLOW
	else:
		style.border_color = Color(0.25, 0.34, 0.40, 0.75)
	btn.add_theme_stylebox_override("normal", style)
	btn.add_theme_stylebox_override("hover", style)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_stylebox_override("disabled", style)


func _update_sound_button_visual(is_muted: bool) -> void:
	_apply_toggle_style(sound_button, "SFX OFF" if is_muted else "SFX ON", is_muted, LAGOON_TEAL)


func _update_music_button_visual(is_music_muted: bool) -> void:
	_apply_toggle_style(music_button, "MUSIC OFF" if is_music_muted else "MUSIC ON", is_music_muted, DANFO_YELLOW)


func _apply_toggle_style(btn: Button, label_text: String, is_off: bool, active_border: Color) -> void:
	if not btn:
		return
	btn.text = label_text
	btn.add_theme_color_override("font_color", MUTED_SLATE_TEXT if is_off else EXPRESSWAY_WHITE)
	var style := StyleBoxFlat.new()
	style.content_margin_left = 20.0
	style.content_margin_top = 14.0
	style.content_margin_right = 20.0
	style.content_margin_bottom = 14.0
	style.bg_color = CHARCOAL_BG
	style.set_corner_radius_all(2)
	style.set_border_width_all(2)
	style.border_color = MUTED_SLATE_BORDER if is_off else active_border
	btn.add_theme_stylebox_override("normal", style)
	btn.add_theme_stylebox_override("hover", style)
	btn.add_theme_stylebox_override("pressed", style)


func _update_safe_area_margins() -> void:
	if not safe_margin:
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

	safe_margin.add_theme_constant_override("margin_left", pad_l)
	safe_margin.add_theme_constant_override("margin_top", pad_t)
	safe_margin.add_theme_constant_override("margin_right", pad_r)
	safe_margin.add_theme_constant_override("margin_bottom", pad_b)


func _format_time_string(time_seconds: float) -> String:
	var total_ms: int = roundi(maxf(0.0, time_seconds) * 1000.0)
	var minutes: int = total_ms / 60000
	var seconds: int = (total_ms / 1000) % 60
	var hundredths: int = (total_ms % 1000) / 10
	return "%02d:%02d.%02d" % [minutes, seconds, hundredths]
