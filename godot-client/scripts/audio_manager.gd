class_name AudioManager
extends Node

## Polyphonic RTS Sound, Music & Classic Taunt Manager supporting:
## - Original AoE (1997) BYOA extracted SFX (Wololo!, Homus, Swords), 25 Taunts & 13 CD Audio tracks
## - 0 A.D. CC-BY-SA OGG audio
## - Bundled MP3 fallback studio SFX

var music_enabled: bool = true
var sfx_enabled: bool = true
var audio_theme: String = "0ad_ancient"
var sfx_theme: String = "0ad_ancient"
var music_theme: String = "0ad_ancient"
var music_playlist_sources: Dictionary = {
	"original_1997": true,
	"pixel_classic": true,
	"0ad_ancient": true,
}
var music_shuffle: bool = false
var original_assets_root: String = ""
var music_volume_linear: float = 0.55
var sfx_volume_linear: float = 0.80

var _music_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _taunt_cache: Dictionary = {}
var _last_play_ms: Dictionary = {}
var _music_tracks: Array[AudioStream] = []
var _music_track_names: Array[String] = []
var _music_idx: int = 0

const SFX_ORIG_REL_PATHS := {
	"UiClick": "audio/sfx_ui_click.ogg",
	"UnitSelect": "audio/sfx_select.ogg",
	"UnitMove": "audio/sfx_move.ogg",
	"GatherChop": "audio/sfx_chop.ogg",
	"BuildHammer": "audio/sfx_build.ogg",
	"AttackHit": "audio/sfx_sword.ogg",
	"BowShoot": "audio/sfx_bow.ogg",
	"BuildingComplete": "audio/sfx_complete.ogg",
	"UnitTrained": "audio/sfx_complete.ogg",
	"AgeAdvance": "audio/sfx_age_up.ogg",
	"TechResearched": "audio/sfx_age_up.ogg",
	"Tribute": "audio/sfx_trade.ogg",
	"UnitDeath": "audio/sfx_death.ogg",
	"Victory": "audio/sfx_age_up.ogg",
	"CatapultHit": "audio/sfx_catapult.ogg",
	"PriestHeal": "audio/sfx_heal.ogg",
	"PriestConvert": "audio/sfx_convert.ogg",
	"FishSplash": "audio/sfx_fish.ogg",
	"MarketTrade": "audio/sfx_trade.ogg",
	"CheatActivated": "audio/sfx_cheat.ogg",
	"LionAttack": "audio/sfx_lion_roar.ogg",
	"LionDeath": "audio/sfx_lion_death.ogg",
}

const SFX_0AD_PATHS := {
	"UiClick": "res://assets/themes/0ad/audio/sfx_select.ogg",
	"UnitSelect": "res://assets/themes/0ad/audio/sfx_select.ogg",
	"UnitMove": "res://assets/themes/0ad/audio/sfx_move.ogg",
	"GatherChop": "res://assets/themes/0ad/audio/sfx_chop.ogg",
	"BuildHammer": "res://assets/themes/0ad/audio/sfx_build.ogg",
	"AttackHit": "res://assets/themes/0ad/audio/sfx_sword.ogg",
	"BowShoot": "res://assets/themes/0ad/audio/sfx_bow.ogg",
	"BuildingComplete": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"UnitTrained": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"AgeAdvance": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"TechResearched": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"Tribute": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"UnitDeath": "res://assets/themes/0ad/audio/sfx_sword.ogg",
	"Victory": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"CatapultHit": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"CheatActivated": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"LionAttack": "res://assets/themes/0ad/audio/sfx_lion_roar.ogg",
	"LionDeath": "res://assets/themes/0ad/audio/sfx_lion_death.ogg",
}

const SFX_FALLBACK_PATHS := {
	"UiClick": "res://assets/audio/sfx_select.mp3",
	"UnitSelect": "res://assets/audio/sfx_select.mp3",
	"UnitMove": "res://assets/audio/sfx_move.mp3",
	"GatherChop": "res://assets/audio/sfx_chop.mp3",
	"BuildHammer": "res://assets/audio/sfx_build.mp3",
	"AttackHit": "res://assets/audio/sfx_sword.mp3",
	"BowShoot": "res://assets/audio/sfx_bow.mp3",
	"BuildingComplete": "res://assets/audio/sfx_complete.mp3",
	"UnitTrained": "res://assets/audio/sfx_complete.mp3",
	"AgeAdvance": "res://assets/audio/sfx_age_up.mp3",
	"TechResearched": "res://assets/audio/sfx_complete.mp3",
	"Tribute": "res://assets/audio/sfx_trade.mp3",
	"UnitDeath": "res://assets/audio/sfx_sword.mp3",
	"Victory": "res://assets/audio/sfx_age_up.mp3",
	"CatapultHit": "res://assets/audio/sfx_catapult.mp3",
	"PriestHeal": "res://assets/audio/sfx_heal.mp3",
	"PriestConvert": "res://assets/audio/sfx_convert.mp3",
	"FishSplash": "res://assets/audio/sfx_fish.mp3",
	"MarketTrade": "res://assets/audio/sfx_trade.mp3",
	"CheatActivated": "res://assets/audio/sfx_age_up.mp3",
}

const SFX_COOLDOWN_MS := {
	"UiClick": 65,
	"GatherChop": 360,
	"BuildHammer": 420,
	"FishSplash": 420,
	"AttackHit": 180,
	"BowShoot": 160,
	"CatapultHit": 280,
	"PriestHeal": 500,
	"PriestConvert": 800,
	"UnitMove": 220,
	"UnitSelect": 120,
	"LionAttack": 900,
	"LionDeath": 400,
}


func _ready() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.finished.connect(_on_music_finished)
	add_child(_music_player)

	for _i in range(12):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx_players.append(p)

	_apply_volumes()
	_load_audio_assets()
	_start_music()


func set_original_assets_root(root: String) -> void:
	var norm := root.rstrip("/") + "/" if not root.is_empty() else ""
	if original_assets_root == norm:
		return
	original_assets_root = norm
	_taunt_cache.clear()
	if sfx_theme == "original_1997":
		_streams.clear()
		_load_audio_assets()
	if music_theme in ["original_1997", "playlist", "all_mix", "1997_plus_pixel"]:
		_music_tracks.clear()
		_music_track_names.clear()
		_start_music()


func set_audio_theme(theme_key: String) -> void:
	audio_theme = theme_key
	set_sfx_theme(theme_key)
	set_music_theme(theme_key)


func set_sfx_theme(theme_key: String) -> void:
	if sfx_theme == theme_key:
		return
	sfx_theme = theme_key
	_streams.clear()
	_load_audio_assets()


func set_music_theme(theme_key: String) -> void:
	if music_theme == theme_key:
		return
	music_theme = theme_key
	_music_tracks.clear()
	_music_track_names.clear()
	_start_music()


func set_playlist_sources(sources: Dictionary, shuffle: bool = music_shuffle) -> void:
	for k in ["original_1997", "pixel_classic", "0ad_ancient"]:
		if sources.has(k):
			music_playlist_sources[k] = bool(sources[k])
	music_shuffle = shuffle
	if music_theme == "playlist":
		_music_tracks.clear()
		_music_track_names.clear()
		_start_music()


func set_music_shuffle(enabled: bool) -> void:
	music_shuffle = enabled


func get_music_track_count() -> int:
	return _music_tracks.size()


func get_music_track_names() -> Array[String]:
	return _music_track_names.duplicate()


func play_music_track_index(idx: int) -> String:
	if _music_tracks.is_empty() or _music_player == null:
		return "-"
	_music_idx = clampi(idx, 0, _music_tracks.size() - 1)
	_music_player.stream = _music_tracks[_music_idx]
	if music_enabled:
		_music_player.stream_paused = false
		_music_player.play()
	return current_track_label()


func next_music_track() -> String:
	if _music_tracks.is_empty() or _music_player == null:
		return "-"
	_music_idx = (_music_idx + 1) % _music_tracks.size()
	_music_player.stream = _music_tracks[_music_idx]
	if music_enabled:
		_music_player.stream_paused = false
		_music_player.play()
	return current_track_label()


func prev_music_track() -> String:
	if _music_tracks.is_empty() or _music_player == null:
		return "-"
	_music_idx = (_music_idx - 1 + _music_tracks.size()) % _music_tracks.size()
	_music_player.stream = _music_tracks[_music_idx]
	if music_enabled:
		_music_player.stream_paused = false
		_music_player.play()
	return current_track_label()


func current_track_label() -> String:
	if _music_track_names.is_empty() or _music_idx < 0 or _music_idx >= _music_track_names.size():
		return "Kein Titel"
	return _music_track_names[_music_idx]


func set_0ad_mode(enabled: bool) -> void:
	set_audio_theme("0ad_ancient" if enabled else "hq_generated")


func set_music_volume_linear(val: float) -> void:
	music_volume_linear = clampf(val, 0.0, 1.0)
	_apply_volumes()


func set_sfx_volume_linear(val: float) -> void:
	sfx_volume_linear = clampf(val, 0.0, 1.0)
	_apply_volumes()


func pause_music_temporarily(paused: bool) -> void:
	if _music_player == null:
		return
	if paused:
		_music_player.stream_paused = true
	else:
		_music_player.stream_paused = false
		if music_enabled and _music_player.stream != null and not _music_player.playing:
			_music_player.play()


func _apply_volumes() -> void:
	if _music_player != null:
		_music_player.volume_db = -80.0 if music_volume_linear <= 0.01 else linear_to_db(music_volume_linear) - 8.0
	var sdb := -80.0 if sfx_volume_linear <= 0.01 else linear_to_db(sfx_volume_linear) - 3.0
	for p in _sfx_players:
		p.volume_db = sdb


func _load_audio_assets() -> void:
	var all_keys: Dictionary = {}
	for k in SFX_FALLBACK_PATHS:
		all_keys[k] = true
	for k in SFX_0AD_PATHS:
		all_keys[k] = true
	for k in SFX_ORIG_REL_PATHS:
		all_keys[k] = true
	for key in all_keys:
		var stream: AudioStream = null
		if sfx_theme == "pixel_classic":
			if SFX_FALLBACK_PATHS.has(key):
				stream = _load_audio_file(SFX_FALLBACK_PATHS[key])
		elif sfx_theme == "original_1997" and not original_assets_root.is_empty() and SFX_ORIG_REL_PATHS.has(key):
			stream = _load_audio_file(original_assets_root + SFX_ORIG_REL_PATHS[key])
		if stream == null and (sfx_theme == "0ad_ancient" or sfx_theme == "original_1997") and SFX_0AD_PATHS.has(key):
			stream = _load_audio_file(SFX_0AD_PATHS[key])
		if stream == null and SFX_FALLBACK_PATHS.has(key):
			stream = _load_audio_file(SFX_FALLBACK_PATHS[key])
		if stream != null:
			_streams[key] = stream


func _append_1997_music_tracks() -> void:
	if original_assets_root.is_empty():
		return
	for tr in [5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 2, 3, 4]:
		var p := original_assets_root + ("audio/music_cd_%02d.ogg" % tr)
		var s := _load_audio_file(p)
		if s != null:
			_music_tracks.append(s)
			_music_track_names.append("AoE 1997 CD Track %02d" % tr)


func _append_0ad_music_tracks() -> void:
	for pair in [
		["res://assets/themes/0ad/audio/music_mediterranean.ogg", "0 A.D. — Mediterranean"],
		["res://assets/themes/0ad/audio/music_city_state.ogg", "0 A.D. — City State"],
	]:
		var s := _load_audio_file(str(pair[0]))
		if s != null:
			_music_tracks.append(s)
			_music_track_names.append(str(pair[1]))


func _append_pixel_music_tracks() -> void:
	var bgm := _load_audio_file("res://assets/audio/music_ambient.mp3")
	if bgm != null:
		if bgm is AudioStreamMP3:
			(bgm as AudioStreamMP3).loop = false
		_music_tracks.append(bgm)
		_music_track_names.append("Pixel-Klassik — Ambient")


func _start_music() -> void:
	_music_tracks.clear()
	_music_track_names.clear()
	match music_theme:
		"original_1997":
			_append_1997_music_tracks()
			if _music_tracks.is_empty():
				_append_0ad_music_tracks()
		"pixel_classic":
			_append_pixel_music_tracks()
		"0ad_ancient", "hq_generated":
			_append_0ad_music_tracks()
		"1997_plus_pixel":
			_append_1997_music_tracks()
			_append_pixel_music_tracks()
		"all_mix":
			_append_1997_music_tracks()
			_append_pixel_music_tracks()
			_append_0ad_music_tracks()
		"playlist":
			if bool(music_playlist_sources.get("original_1997", true)):
				_append_1997_music_tracks()
			if bool(music_playlist_sources.get("pixel_classic", true)):
				_append_pixel_music_tracks()
			if bool(music_playlist_sources.get("0ad_ancient", false)):
				_append_0ad_music_tracks()
		_:
			_append_0ad_music_tracks()

	if _music_tracks.is_empty():
		_append_pixel_music_tracks()

	# Disable stream-level infinite loop when multiple tracks exist so playlist advances cleanly!
	for s in _music_tracks:
		if s is AudioStreamMP3:
			(s as AudioStreamMP3).loop = false
		elif s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = false

	if not _music_tracks.is_empty():
		_music_idx = randi() % _music_tracks.size() if (music_shuffle and _music_tracks.size() > 1) else 0
		_music_player.stream = _music_tracks[_music_idx]
		if music_enabled and not _music_player.stream_paused:
			_music_player.play()


func _on_music_finished() -> void:
	if not music_enabled or _music_tracks.is_empty():
		return
	if music_shuffle and _music_tracks.size() > 1:
		var next_i := randi() % _music_tracks.size()
		if next_i == _music_idx:
			next_i = (_music_idx + 1) % _music_tracks.size()
		_music_idx = next_i
	else:
		_music_idx = (_music_idx + 1) % _music_tracks.size()
	_music_player.stream = _music_tracks[_music_idx]
	_music_player.play()


func toggle_music() -> bool:
	music_enabled = not music_enabled
	if music_enabled:
		if _music_player.stream != null and not _music_player.playing:
			_music_player.play()
	else:
		_music_player.stop()
	return music_enabled


func play_sfx(sound_name: String) -> void:
	if not sfx_enabled or not _streams.has(sound_name):
		return

	var now := Time.get_ticks_msec()
	var cooldown: int = int(SFX_COOLDOWN_MS.get(sound_name, 100))
	var prev: int = int(_last_play_ms.get(sound_name, 0))
	if now - prev < cooldown:
		return
	_last_play_ms[sound_name] = now

	for p in _sfx_players:
		if not p.playing:
			p.stream = _streams[sound_name]
			p.pitch_scale = randf_range(0.95, 1.05)
			p.play()
			return


func play_taunt(taunt_id: int) -> void:
	if not sfx_enabled or taunt_id < 1 or taunt_id > 25:
		return
	if not _taunt_cache.has(taunt_id) and not original_assets_root.is_empty():
		var path := original_assets_root + ("audio/taunt_%02d.ogg" % taunt_id)
		var st := _load_audio_file(path)
		if st != null:
			_taunt_cache[taunt_id] = st
	var stream: AudioStream = _taunt_cache.get(taunt_id, null)
	if stream == null:
		play_sfx("UnitSelect")
		return
	for p in _sfx_players:
		if not p.playing:
			p.stream = stream
			p.pitch_scale = 1.0
			p.play()
			return


func _load_audio_file(path: String) -> AudioStream:
	if path.is_empty():
		return null
	var is_res := path.begins_with("res://")
	if is_res:
		if ResourceLoader.exists(path):
			var res := ResourceLoader.load(path)
			if res is AudioStream:
				return res
	else:
		if not FileAccess.file_exists(path):
			return null
		if path.to_lower().ends_with(".ogg"):
			var ogg := AudioStreamOggVorbis.load_from_file(path)
			if ogg != null:
				return ogg
	var data := PackedByteArray()
	if FileAccess.file_exists(path):
		data = FileAccess.get_file_as_bytes(path)
	elif is_res and OS.has_feature("editor"):
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs_path):
			data = FileAccess.get_file_as_bytes(abs_path)
	if data.is_empty():
		return null
	if path.to_lower().ends_with(".ogg"):
		return AudioStreamOggVorbis.load_from_buffer(data)
	var mp3 := AudioStreamMP3.new()
	mp3.data = data
	return mp3
