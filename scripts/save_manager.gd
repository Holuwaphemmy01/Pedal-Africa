class_name SaveManager
extends RefCounted
## Unified local save manager persisting settings, rider colorway unlocks,
## and Lagos Expressway records to user://pedal_africa_save.cfg.

const SAVE_PATH: String = "user://pedal_africa_save.cfg"

const SEC_SETTINGS: String = "settings"
const KEY_SFX_MUTED: String = "sfx_muted"
const KEY_MUSIC_MUTED: String = "music_muted"

const SEC_PROGRESSION: String = "progression"
const KEY_SELECTED_COLORWAY: String = "selected_colorway"
const KEY_UNLOCKED_COLORWAYS: String = "unlocked_colorways"

const SEC_RECORDS: String = "records"
const KEY_BEST_TIME_1800M: String = "best_time_1800m"

const DEFAULT_COLORWAY: String = "lagos_sunset"
const DEFAULT_UNLOCKED: Array[String] = ["lagos_sunset", "lagoon_teal"]
const CHAMPION_COLORWAY: String = "champion_green"


static func _load_cfg() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	return cfg


static func _save_cfg(cfg: ConfigFile) -> void:
	var err: Error = cfg.save(SAVE_PATH)
	if err != OK:
		push_warning("SaveManager: Failed to write %s (err=%d)" % [SAVE_PATH, err])


static func get_sfx_muted() -> bool:
	var cfg: ConfigFile = _load_cfg()
	if cfg.has_section_key(SEC_SETTINGS, KEY_SFX_MUTED):
		return bool(cfg.get_value(SEC_SETTINGS, KEY_SFX_MUTED, false))
	return bool(cfg.get_value("audio", "audio_muted", false))


static func set_sfx_muted(muted: bool) -> void:
	var cfg: ConfigFile = _load_cfg()
	cfg.set_value(SEC_SETTINGS, KEY_SFX_MUTED, muted)
	_save_cfg(cfg)


static func get_music_muted() -> bool:
	var cfg: ConfigFile = _load_cfg()
	if cfg.has_section_key(SEC_SETTINGS, KEY_MUSIC_MUTED):
		return bool(cfg.get_value(SEC_SETTINGS, KEY_MUSIC_MUTED, false))
	return bool(cfg.get_value("audio", "music_muted", false))


static func set_music_muted(muted: bool) -> void:
	var cfg: ConfigFile = _load_cfg()
	cfg.set_value(SEC_SETTINGS, KEY_MUSIC_MUTED, muted)
	_save_cfg(cfg)


static func get_unlocked_colorways() -> Array[String]:
	var cfg: ConfigFile = _load_cfg()
	var result: Array[String] = []
	for base_id in DEFAULT_UNLOCKED:
		result.append(base_id)

	var stored: Variant = cfg.get_value(SEC_PROGRESSION, KEY_UNLOCKED_COLORWAYS, DEFAULT_UNLOCKED)
	if stored is Array or stored is PackedStringArray:
		for item in stored:
			var cid: String = str(item)
			if not cid.is_empty() and not result.has(cid):
				result.append(cid)
	return result


static func is_colorway_unlocked(colorway_id: String) -> bool:
	return get_unlocked_colorways().has(colorway_id)


static func unlock_colorway(colorway_id: String) -> bool:
	if colorway_id.is_empty():
		return false
	var unlocked: Array[String] = get_unlocked_colorways()
	var newly_unlocked: bool = not unlocked.has(colorway_id)
	if newly_unlocked:
		unlocked.append(colorway_id)
	var cfg: ConfigFile = _load_cfg()
	cfg.set_value(SEC_PROGRESSION, KEY_UNLOCKED_COLORWAYS, unlocked)
	if not cfg.has_section_key(SEC_PROGRESSION, KEY_SELECTED_COLORWAY):
		cfg.set_value(SEC_PROGRESSION, KEY_SELECTED_COLORWAY, DEFAULT_COLORWAY)
	_save_cfg(cfg)
	return newly_unlocked


static func get_selected_colorway() -> String:
	var cfg: ConfigFile = _load_cfg()
	var selected: String = str(cfg.get_value(SEC_PROGRESSION, KEY_SELECTED_COLORWAY, DEFAULT_COLORWAY))
	if not is_colorway_unlocked(selected):
		return DEFAULT_COLORWAY
	return selected


static func set_selected_colorway(colorway_id: String) -> void:
	if not is_colorway_unlocked(colorway_id):
		return
	var cfg: ConfigFile = _load_cfg()
	cfg.set_value(SEC_PROGRESSION, KEY_SELECTED_COLORWAY, colorway_id)
	if not cfg.has_section_key(SEC_PROGRESSION, KEY_UNLOCKED_COLORWAYS):
		cfg.set_value(SEC_PROGRESSION, KEY_UNLOCKED_COLORWAYS, get_unlocked_colorways())
	_save_cfg(cfg)


static func get_best_time_1800m() -> float:
	var cfg: ConfigFile = _load_cfg()
	if cfg.has_section_key(SEC_RECORDS, KEY_BEST_TIME_1800M):
		return float(cfg.get_value(SEC_RECORDS, KEY_BEST_TIME_1800M, -1.0))
	return float(cfg.get_value("lagos_expressway", KEY_BEST_TIME_1800M, -1.0))


static func record_best_time_1800m(finish_time: float) -> Dictionary:
	var prev_best: float = get_best_time_1800m()
	if finish_time <= 0.0:
		return {"best_time": prev_best, "is_new_best": false}

	var is_new_best: bool = prev_best <= 0.0 or finish_time < prev_best
	var next_best: float = finish_time if is_new_best else prev_best
	if is_new_best:
		var cfg: ConfigFile = _load_cfg()
		cfg.set_value(SEC_RECORDS, KEY_BEST_TIME_1800M, next_best)
		_save_cfg(cfg)
	return {"best_time": next_best, "is_new_best": is_new_best}
