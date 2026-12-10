class_name AudioManager
extends Node

## Polyphonic RTS Sound & Music Manager supporting both 0 A.D. CC-BY-SA OGG audio
## and bundled fallback MP3 studio SFX.

var music_enabled: bool = true
var sfx_enabled: bool = true
var use_0ad_audio: bool = true

var _music_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _last_play_ms: Dictionary = {}
var _music_tracks: Array[AudioStream] = []
var _music_idx: int = 0

const SFX_0AD_PATHS := {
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
}

const SFX_FALLBACK_PATHS := {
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
}

const SFX_COOLDOWN_MS := {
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
}


func _ready() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.volume_db = -14.0
	_music_player.finished.connect(_on_music_finished)
	add_child(_music_player)

	for _i in range(12):
		var p := AudioStreamPlayer.new()
		p.volume_db = -6.0
		add_child(p)
		_sfx_players.append(p)

	_load_audio_assets()
	_start_music()


func set_0ad_mode(enabled: bool) -> void:
	if use_0ad_audio == enabled:
		return
	use_0ad_audio = enabled
	_streams.clear()
	_music_tracks.clear()
	_load_audio_assets()
	_start_music()


func _load_audio_assets() -> void:
	for key in SFX_FALLBACK_PATHS:
		var stream: AudioStream = null
		if use_0ad_audio and SFX_0AD_PATHS.has(key):
			stream = _load_audio_file(SFX_0AD_PATHS[key])
		if stream == null:
			stream = _load_audio_file(SFX_FALLBACK_PATHS[key])
		if stream != null:
			_streams[key] = stream


func _start_music() -> void:
	_music_tracks.clear()
	if use_0ad_audio:
		for p in [
			"res://assets/themes/0ad/audio/music_mediterranean.ogg",
			"res://assets/themes/0ad/audio/music_city_state.ogg",
		]:
			var s := _load_audio_file(p)
			if s != null:
				_music_tracks.append(s)
	if _music_tracks.is_empty():
		var bgm := _load_audio_file("res://assets/audio/music_ambient.mp3")
		if bgm != null:
			_music_tracks.append(bgm)

	if not _music_tracks.is_empty():
		_music_idx = 0
		_music_player.stream = _music_tracks[0]
		if music_enabled:
			_music_player.play()


func _on_music_finished() -> void:
	if not music_enabled or _music_tracks.is_empty():
		return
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
			p.pitch_scale = randf_range(0.94, 1.06)
			p.play()
			return


func _load_audio_file(res_path: String) -> AudioStream:
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is AudioStream:
			return res
	var data := PackedByteArray()
	if FileAccess.file_exists(res_path):
		data = FileAccess.get_file_as_bytes(res_path)
	else:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			data = FileAccess.get_file_as_bytes(abs_path)
	if data.is_empty():
		return null
	if res_path.ends_with(".ogg"):
		return AudioStreamOggVorbis.load_from_buffer(data)
	var mp3 := AudioStreamMP3.new()
	mp3.data = data
	return mp3
