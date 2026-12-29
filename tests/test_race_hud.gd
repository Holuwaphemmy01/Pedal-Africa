extends SceneTree

func _initialize() -> void:
	print("--- Starting RaceHUD Test Suite ---")
	# Ensure AudioManager exists at /root/AudioManager even when invoked via -s SceneTree
	var am: Node = root.get_node_or_null("AudioManager")
	if not am:
		var am_script: GDScript = load("res://scripts/audio_manager.gd")
		am = am_script.new()
		am.name = "AudioManager"
		root.add_child(am)
		await process_frame

	var hud_scene: PackedScene = load("res://ui/race_hud.tscn")
	assert(hud_scene != null, "Failed to load res://ui/race_hud.tscn")
	print("✔ Scene loaded successfully.")

	var hud: RaceHUD = hud_scene.instantiate() as RaceHUD
	assert(hud != null, "Scene root is not RaceHUD / CanvasLayer")
	root.add_child(hud)
	await process_frame
	print("✔ Instantiated and added to SceneTree.")

	# Verify MarginContainer and 24px padding
	var root_margin: MarginContainer = hud.get_node_or_null("RootMargin") as MarginContainer
	assert(root_margin != null, "RootMargin not found")
	assert(root_margin.anchor_right == 1.0 and root_margin.anchor_bottom == 1.0, "RootMargin is not full rect")
	assert(root_margin.get_theme_constant("margin_left") == 24, "margin_left is not 24")
	assert(root_margin.get_theme_constant("margin_top") == 24, "margin_top is not 24")
	assert(root_margin.get_theme_constant("margin_right") == 24, "margin_right is not 24")
	assert(root_margin.get_theme_constant("margin_bottom") == 24, "margin_bottom is not 24")
	print("✔ MarginContainer with 24px padding verified.")

	# Verify Top-Left Position, Pause, Sound & Music Toggles
	assert(hud.pause_button != null, "PauseButton not found")
	assert(hud.sound_button != null, "SoundButton not found")
	assert(hud.sound_button.custom_minimum_size.y >= 48.0, "SoundButton height < 48px")
	assert(hud.music_button != null, "MusicButton not found")
	assert(hud.music_button.custom_minimum_size.y >= 48.0, "MusicButton height < 48px")
	assert(hud.position_label != null, "PositionLabel not found")
	assert(hud.total_racers_label != null, "TotalRacersLabel not found")
	print("✔ Top-Left Position, Pause, SoundButton & MusicButton nodes verified.")

	# Verify Top-Center Route Progress
	assert(hud.route_progress_bar != null, "RouteProgressBar not found")
	assert(hud.route_percent_label != null, "RoutePercentLabel not found")
	print("✔ Top-Center Route Progress nodes verified.")

	# Verify Top-Right Speed & Timer
	assert(hud.speed_label != null, "SpeedLabel not found")
	assert(hud.timer_label != null, "TimerLabel not found")
	print("✔ Top-Right Speed & Timer nodes verified.")

	# Verify Bottom-Left Virtual Steering Thumbstick
	assert(hud.steer_thumbstick != null, "SteerThumbstick not found")
	assert(hud.outer_ring != null, "OuterRing not found")
	assert(hud.thumb_nub != null, "ThumbNub not found")
	assert(hud.steer_thumbstick.custom_minimum_size == Vector2(156, 156), "SteerThumbstick size != 156x156")
	print("✔ Bottom-Left virtual thumbstick nodes verified.")

	# Verify Bottom-Center Stamina & Drafting
	assert(hud.stamina_bar != null, "StaminaBar not found")
	assert(hud.stamina_value_label != null, "StaminaValueLabel not found")
	assert(hud.drafting_badge != null, "DraftingBadge not found")
	assert(hud.drafting_label != null, "DraftingLabel not found")
	assert(hud.drafting_badge.visible == false, "DraftingBadge must be hidden by default")
	print("✔ Bottom-Center Stamina & Drafting nodes verified (Drafting hidden by default).")

	# Verify Bottom-Right Pedal, Sprint, Brake
	assert(hud.pedal_button != null, "PedalButton not found")
	assert(hud.sprint_button != null, "SprintButton not found")
	assert(hud.brake_button != null, "BrakeButton not found")
	print("✔ Bottom-Right Pedal, Sprint, Brake buttons verified.")

	# Verify Countdown Banner, Pre-Race Hint & Results Overlay nodes (hidden by default)
	assert(hud.countdown_banner != null, "CountdownBanner not found")
	assert(hud.countdown_label != null, "CountdownLabel not found")
	assert(hud.countdown_banner.visible == false, "CountdownBanner must be hidden by default")
	assert(hud.pre_race_overlay != null, "PreRaceOverlay not found")
	assert(hud.lets_race_button != null, "LetsRaceButton not found")
	assert(hud.pre_race_overlay.visible == false, "PreRaceOverlay must be hidden by default")
	assert(hud.lets_race_button.custom_minimum_size.y >= 64.0, "LetsRaceButton height < 64px")
	assert(hud.results_overlay != null, "ResultsOverlay not found")
	assert(hud.results_panel != null, "ResultsPanel not found")
	assert(hud.results_header_label != null, "ResultsHeaderLabel not found")
	assert(hud.finish_time_value != null, "FinishTimeValue not found")
	assert(hud.best_time_value != null, "BestTimeValue not found")
	assert(hud.new_best_badge != null, "NewBestBadge not found")
	assert(hud.top_speed_value != null, "TopSpeedValue not found")
	assert(hud.retry_button != null, "RetryButton not found")
	assert(hud.main_menu_button != null, "MainMenuButton not found")
	assert(hud.results_overlay.visible == false, "ResultsOverlay must be hidden by default")
	assert(hud.retry_button.custom_minimum_size.y >= 64.0, "RetryButton height < 64px")
	assert(hud.main_menu_button.custom_minimum_size.y >= 64.0, "MainMenuButton height < 64px")
	print("✔ Countdown Banner & Results Overlay nodes verified.")

	# Test signals
	var signals_emitted: Dictionary = {
		"pause_pressed": false,
		"pedal_pressed": false,
		"sprint_pressed": false,
		"brake_pressed": false,
		"retry_requested": false,
		"main_menu_requested": false,
		"pre_race_started": false,
	}

	hud.pause_pressed.connect(func(): signals_emitted["pause_pressed"] = true)
	hud.pedal_pressed.connect(func(): signals_emitted["pedal_pressed"] = true)
	hud.sprint_pressed.connect(func(): signals_emitted["sprint_pressed"] = true)
	hud.brake_pressed.connect(func(): signals_emitted["brake_pressed"] = true)
	hud.retry_requested.connect(func(): signals_emitted["retry_requested"] = true)
	hud.main_menu_requested.connect(func(): signals_emitted["main_menu_requested"] = true)
	hud.pre_race_started.connect(func(): signals_emitted["pre_race_started"] = true)

	hud.pause_button.pressed.emit()
	hud.pedal_button.pressed.emit()
	hud.sprint_button.pressed.emit()
	hud.brake_button.pressed.emit()
	hud.retry_button.pressed.emit()
	hud.main_menu_button.pressed.emit()
	hud.show_pre_race_hint()
	assert(hud.pre_race_overlay.visible == true, "show_pre_race_hint failed")
	hud.lets_race_button.pressed.emit()
	assert(hud.pre_race_overlay.visible == false, "LetsRaceButton should hide PreRaceOverlay")

	for sig_name in signals_emitted:
		assert(signals_emitted[sig_name] == true, "Signal not emitted: " + sig_name)
	print("✔ All 6 button & results signals verified.")

	# Test thumbstick axis signal, deadzone, and release reset
	var axis_state: Dictionary = {"val": 999.0}
	hud.steer_axis_changed.connect(func(axis: float): axis_state["val"] = axis)
	var center: Vector2 = hud.steer_thumbstick.global_position + hud.steer_thumbstick.size * 0.5
	hud._update_thumbstick_from_point(center + Vector2(2.0, 0.0))
	assert(is_equal_approx(axis_state["val"], 0.0) or axis_state["val"] == 999.0, "Deadzone should hold axis at 0.0")
	hud._update_thumbstick_from_point(center + Vector2(-60.0, 0.0))
	assert(is_equal_approx(axis_state["val"], -1.0), "Full left drag should emit -1.0")
	hud._update_thumbstick_from_point(center + Vector2(60.0, 0.0))
	assert(is_equal_approx(axis_state["val"], 1.0), "Full right drag should emit 1.0")
	hud._release_thumbstick()
	assert(is_equal_approx(axis_state["val"], 0.0), "Release should reset axis to 0.0")
	print("✔ Thumbstick steer_axis_changed signal & deadzone verified.")

	# Test helper methods
	# 1. Speed
	hud.update_speed(42.8)
	assert(hud.speed_label.text == "43", "update_speed failed: expected '43', got " + hud.speed_label.text)
	hud.update_speed(0.0)
	assert(hud.speed_label.text == "0", "update_speed(0) failed")
	print("✔ update_speed helper verified.")

	# 2. Stamina
	hud.update_stamina(65.0, 100.0)
	assert(hud.stamina_bar.value == 65.0, "update_stamina value failed")
	assert(hud.stamina_value_label.text == "65%", "update_stamina label failed")
	print("✔ update_stamina helper verified.")

	# 3. Drafting
	hud.set_drafting(true, "DRAFTING BOOST")
	assert(hud.drafting_badge.visible == true, "DraftingBadge should be visible")
	assert(hud.drafting_label.text == "DRAFTING BOOST", "Drafting text update failed")
	hud.set_drafting(false)
	assert(hud.drafting_badge.visible == false, "DraftingBadge should be hidden")
	hud.update_drafting(true)
	assert(hud.drafting_badge.visible == true, "update_drafting alias should show DraftingBadge")
	hud.update_drafting(false)
	assert(hud.drafting_badge.visible == false, "update_drafting alias should hide DraftingBadge")
	print("✔ set_drafting / update_drafting helpers verified.")

	# 4. Position
	hud.update_position(1, 8)
	assert(hud.position_label.text == "1ST", "update_position 1 failed")
	assert(hud.total_racers_label.text == "/ 8", "total_racers failed")
	hud.update_position(2, 10)
	assert(hud.position_label.text == "2ND", "update_position 2 failed")
	hud.update_position(3, 10)
	assert(hud.position_label.text == "3RD", "update_position 3 failed")
	hud.update_position(4, 10)
	assert(hud.position_label.text == "4TH", "update_position 4 failed")
	hud.update_position(11, 12)
	assert(hud.position_label.text == "11TH", "update_position 11 failed")
	hud.update_position(21, 24)
	assert(hud.position_label.text == "21ST", "update_position 21 failed")
	print("✔ update_position helper verified with ordinal suffixes.")

	# 5. Progress
	hud.update_progress(75.0, 100.0)
	assert(hud.route_progress_bar.value == 75.0, "update_progress value failed")
	assert(hud.route_percent_label.text == "75%", "update_progress label failed")
	print("✔ update_progress helper verified.")

	# 6. Timer
	hud.update_timer(125.45) # 2 mins 5.45 secs
	assert(hud.timer_label.text == "02:05.45", "update_timer failed: got " + hud.timer_label.text)
	print("✔ update_timer helper verified.")

	# 7. Countdown Banner helpers & style
	var cd_style: StyleBoxFlat = hud.countdown_banner.get_theme_stylebox("panel") as StyleBoxFlat
	assert(cd_style != null, "CountdownBanner stylebox missing")
	assert(cd_style.border_width_left >= 2, "CountdownBanner border width < 2")
	assert(cd_style.border_color.is_equal_approx(Color(1, 0.756863, 0.027451, 1)), "CountdownBanner border is not Danfo Yellow")

	hud.show_countdown("3", false)
	assert(hud.countdown_banner.visible == true, "show_countdown failed to show banner")
	assert(hud.countdown_label.text == "3", "show_countdown text failed")
	assert(hud.countdown_label.label_settings != null and hud.countdown_label.label_settings.font_color.is_equal_approx(Color(0.972549, 0.980392, 0.988235, 1)), "Countdown 3 should be Expressway White")

	hud.show_countdown("GO!", true)
	assert(hud.countdown_label.text == "GO!", "show_countdown GO! text failed")
	assert(hud.countdown_label.label_settings != null and hud.countdown_label.label_settings.font_color.is_equal_approx(Color(0, 0.658824, 0.588235, 1)), "GO! should be Lagoon Teal")

	hud.hide_countdown()
	assert(hud.countdown_banner.visible == false, "hide_countdown failed")
	print("✔ Countdown banner helpers & style verified.")

	# 8. Results Overlay helpers (backward-compatible 5-arg & extended 7-arg)
	hud.show_results(2, 34.56, 32.10, false, 78.4)
	assert(hud.results_overlay.visible == true, "show_results failed to show overlay")
	assert(hud.results_header_label.text == "2ND PLACE — RACE COMPLETE", "Results header mismatch: " + hud.results_header_label.text)
	assert(hud.finish_time_value.text == "00:34.56", "FinishTimeValue mismatch: " + hud.finish_time_value.text)
	assert(hud.best_time_value.text == "00:32.10", "BestTimeValue mismatch: " + hud.best_time_value.text)
	assert(hud.new_best_badge.visible == false, "NewBestBadge should be hidden when not new best")
	assert(hud.top_speed_value.text == "78 KM/H", "TopSpeedValue mismatch: " + hud.top_speed_value.text)

	var sample_standings: Array = [
		{"rank": 1, "name": "YOU", "time_text": "00:31.25", "is_player": true},
		{"rank": 2, "name": "ADE", "time_text": "+14 M", "is_player": false},
	]
	hud.show_results(1, 31.25, 31.25, true, 84.6, sample_standings, "CHAMPION GREEN UNLOCKED!")
	assert(hud.results_header_label.text == "1ST PLACE — RACE COMPLETE", "Results header mismatch: " + hud.results_header_label.text)
	assert(hud.new_best_badge.visible == true, "NewBestBadge should be visible on new best")
	assert(hud.top_speed_value.text == "85 KM/H", "TopSpeedValue rounding mismatch: " + hud.top_speed_value.text)
	assert(hud.unlock_status_value.text == "CHAMPION GREEN UNLOCKED!", "UnlockStatusValue mismatch")
	assert(hud.standings_list.get_child_count() >= 2, "StandingsList should populate rows")

	hud.hide_results()
	assert(hud.results_overlay.visible == false, "hide_results failed")
	assert(hud.new_best_badge.visible == false, "hide_results should hide NewBestBadge")
	print("✔ Results overlay helpers verified.")

	# 8b. Minimap, Toast & District Callout helpers
	assert(hud.minimap != null, "Minimap node missing")
	assert(hud.minimap.clip_contents == true, "Minimap clip_contents must be true")
	assert(hud.minimap.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Minimap mouse_filter must be IGNORE")
	hud.update_minimap(Vector3(0, 0, -50), 0.1, [{"pos": Vector3(2, 0, -70), "color": Color.RED}], [Vector3(-2, 0, -120)], Vector3(0, 0, -1800))
	hud.show_toast("DRAFTING • STAMINA SAVED", RaceHUD.LAGOON_TEAL, 1.0)
	assert(hud.toast_banner.visible == true, "show_toast should display ToastBanner")
	assert(hud.toast_label.text == "DRAFTING • STAMINA SAVED", "ToastLabel text mismatch")
	hud.show_district_callout("THIRD MAINLAND EXPRESSWAY", "SECTOR 1 • 450 M")
	assert(hud.district_callout.visible == true, "show_district_callout should display DistrictCallout")
	assert(hud.district_title_label.text == "THIRD MAINLAND EXPRESSWAY", "DistrictTitleLabel mismatch")
	print("✔ Minimap, toast, and district callout helpers verified.")

	# 9. Sound & Music toggles + AudioManager Music bus & ducking integration
	var prev_muted: bool = am.is_muted()
	var prev_music_muted: bool = am.is_music_muted()
	am.set_muted(false)
	am.set_music_muted(false)

	assert(hud.sound_button.text == "SFX", "SoundButton should show SFX when unmuted")
	var sound_style: StyleBoxFlat = hud.sound_button.get_theme_stylebox("normal") as StyleBoxFlat
	assert(sound_style != null and sound_style.border_color.is_equal_approx(Color(0, 0.658824, 0.588235, 1)), "Active SoundButton border is not Lagoon Teal")
	hud.sound_button.pressed.emit()
	assert(am.is_muted() == true, "SoundButton press should mute AudioManager")
	assert(hud.sound_button.text == "SFX OFF", "SoundButton should show SFX OFF when muted")

	assert(hud.music_button.text == "BGM", "MusicButton should show BGM when unmuted")
	var music_style: StyleBoxFlat = hud.music_button.get_theme_stylebox("normal") as StyleBoxFlat
	assert(music_style != null and music_style.border_color.is_equal_approx(Color(1, 0.756863, 0.027451, 1)), "Active MusicButton border is not Danfo Yellow")
	hud.music_button.pressed.emit()
	assert(am.is_music_muted() == true, "MusicButton press should mute Music bus")
	assert(hud.music_button.text == "BGM OFF", "MusicButton should show BGM OFF when muted")

	assert(AudioServer.get_bus_index("Music") != -1, "Music audio bus missing")
	assert(am._music_player != null and am._music_player.stream != null, "Afrobeat music stream not loaded")
	am.set_music_ducked(true, 0.1)
	am.set_music_ducked(false, 0.1)
	am.set_muted(prev_muted)
	am.set_music_muted(prev_music_muted)

	am.play_countdown(3)
	am.play_countdown(0)
	am.update_ride_audio(0.75, true, false)
	am.update_ride_audio(0.60, false, false)
	am.set_drafting_audio(true)
	am.play_sprint_burst()
	am.play_stamina_warn()
	am.play_bump()
	am.play_danfo_horn()
	am.play_finish(true)
	am.play_ui_click()
	am.stop_ride_loops()
	print("✔ Sound toggle & AudioManager cues verified.")

	# 10. SPRINT READY & LOW STAMINA cue
	hud.set_sprint_ready(true)
	assert(hud.sprint_sub_label.text == "SPRINT READY", "Expected SPRINT READY sub-label")
	var s_ready_style: StyleBoxFlat = hud.sprint_button.get_theme_stylebox("normal") as StyleBoxFlat
	assert(s_ready_style.bg_color.is_equal_approx(Color(1, 0.756863, 0.027451, 1)), "Ready Sprint bg should be Danfo Yellow")

	hud.set_sprint_ready(false)
	assert(hud.sprint_sub_label.text == "LOW STAMINA", "Expected LOW STAMINA sub-label")
	var s_locked_style: StyleBoxFlat = hud.sprint_button.get_theme_stylebox("normal") as StyleBoxFlat
	assert(s_locked_style.bg_color.is_equal_approx(Color(0.164706, 0.211765, 0.247059, 0.92)), "Locked Sprint bg should be #2A363F")

	hud.set_sprint_ready(true)
	print("✔ SPRINT READY / LOW STAMINA cue verified.")

	# Verify Styles & Colors
	# Sprint button Danfo Yellow
	var sprint_style: StyleBoxFlat = hud.sprint_button.get_theme_stylebox("normal") as StyleBoxFlat
	assert(sprint_style != null, "Sprint button stylebox missing")
	assert(sprint_style.bg_color.is_equal_approx(Color(1, 0.756863, 0.027451, 1)), "Sprint button bg is not Danfo Yellow")

	# Brake button Red Border (#E63946)
	var brake_style: StyleBoxFlat = hud.brake_button.get_theme_stylebox("normal") as StyleBoxFlat
	assert(brake_style != null, "Brake button stylebox missing")
	assert(brake_style.border_width_left >= 2, "Brake button border width < 2")
	assert(brake_style.border_color.r > 0.85 and brake_style.border_color.g < 0.3, "Brake button border is not #E63946")

	# Expressway White text (#F8FAFC) via LabelSettings
	assert(hud.speed_label.label_settings != null and hud.speed_label.label_settings.font_color.is_equal_approx(Color(0.972549, 0.980392, 0.988235, 1)), "SpeedLabel is not Expressway White")

	# Bottom-Right layout: Sprint above Pedal, Brake to Pedal's left
	assert(hud.pedal_button.custom_minimum_size.x > hud.brake_button.custom_minimum_size.x, "PedalButton should be larger than BrakeButton")
	assert(hud.pedal_button.custom_minimum_size.y > hud.sprint_button.custom_minimum_size.y, "PedalButton should be taller than SprintButton")
	assert(hud.sprint_button.get_parent() == hud.pedal_button.get_parent(), "SprintButton and PedalButton should share vertical column")
	assert(hud.sprint_button.get_index() < hud.pedal_button.get_index(), "SprintButton should be above PedalButton")
	assert(hud.brake_button.get_index() < hud.pedal_button.get_parent().get_index(), "BrakeButton should be to the left of PedalSprintColumn")

	# Stamina fill Lagoon Teal
	var stamina_fill: StyleBoxFlat = hud.stamina_bar.get_theme_stylebox("fill") as StyleBoxFlat
	assert(stamina_fill != null, "Stamina bar fill stylebox missing")
	assert(stamina_fill.bg_color.is_equal_approx(Color(0, 0.658824, 0.588235, 1)), "Stamina fill is not Lagoon Teal")

	# Drafting badge Lagoon Teal accent border
	var drafting_style: StyleBoxFlat = hud.drafting_badge.get_theme_stylebox("panel") as StyleBoxFlat
	assert(drafting_style != null, "Drafting badge stylebox missing")
	assert(drafting_style.border_color.is_equal_approx(Color(0, 0.658824, 0.588235, 1)), "Drafting badge accent is not Lagoon Teal")

	print("✔ Colors & StyleBoxFlat configurations verified.")
	print("--- ALL TESTS PASSED SUCCESSFULLY! ---")
	quit(0)
