class_name MainMenu
extends Control
## Main Menu for Pedal Africa (1920x1080 landscape).
## Displays the wordmark, Lagos Expressway event card, gameplay tip, and launches main_race.tscn.

const MAIN_RACE_SCENE: String = "res://scenes/main_race.tscn"
const EXPRESSWAY_WHITE: Color = Color(0.972549, 0.980392, 0.988235, 1.0)
const LAGOON_TEAL: Color = Color(0.0, 0.658824, 0.588235, 1.0)
const DANFO_YELLOW: Color = Color(1.0, 0.756863, 0.027451, 1.0)
const MUTED_SLATE_TEXT: Color = Color(0.68, 0.75, 0.80, 0.88)
const MUTED_SLATE_BORDER: Color = Color(0.35, 0.43, 0.49, 0.65)
const ASPHALT_SLATE_BG: Color = Color(0.0862745, 0.129412, 0.156863, 0.8)

@onready var logo_wordmark: TextureRect = %LogoWordmark
@onready var play_race_button: Button = %PlayRaceButton
@onready var sound_button: Button = %SoundButton
@onready var music_button: Button = %MusicButton


func _audio() -> Node:
	return get_node_or_null("/root/AudioManager")


func _ready() -> void:
	if logo_wordmark:
		logo_wordmark.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		logo_wordmark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

	if play_race_button:
		play_race_button.pressed.connect(_on_play_race_pressed)
		play_race_button.grab_focus()

	if sound_button:
		sound_button.pressed.connect(_on_sound_button_pressed)
	if music_button:
		music_button.pressed.connect(_on_music_button_pressed)
	var am: Node = _audio()
	if am:
		if not am.mute_changed.is_connected(_update_sound_button_visual):
			am.mute_changed.connect(_update_sound_button_visual)
		if not am.music_mute_changed.is_connected(_update_music_button_visual):
			am.music_mute_changed.connect(_update_music_button_visual)
	_update_sound_button_visual(am.is_muted() if am else false)
	_update_music_button_visual(am.is_music_muted() if am else false)


func _exit_tree() -> void:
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
	style.content_margin_left = 16.0
	style.content_margin_top = 10.0
	style.content_margin_right = 16.0
	style.content_margin_bottom = 10.0
	style.bg_color = ASPHALT_SLATE_BG
	style.set_corner_radius_all(12)
	style.set_border_width_all(2)
	style.border_color = MUTED_SLATE_BORDER if is_off else active_border
	style.anti_aliasing = true
	btn.add_theme_stylebox_override("normal", style)
