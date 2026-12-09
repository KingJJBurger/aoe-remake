class_name AudioManager
extends Node

## Polyphonic RTS Sound & Music Manager powered by Higgsfield-generated audio assets.

var music_enabled: bool = true
var sfx_enabled: bool = true

var _music_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _last_play_ms: Dictionary = {}

const SFX_PATHS := {
	"UnitSelect": "res://assets/audio/sfx_select.mp3",
	"UnitMove": "res://assets/audio/sfx_move.mp3",
	"GatherChop": "res://assets/audio/sfx_chop.mp3",
	"BuildHammer": "res://assets/audio/sfx_build.mp3",
	"AttackHit": "res://assets/audio/sfx_sword.mp3",
	"BowShoot": "res://assets/audio/sfx_bow.mp3",
	"BuildingComplete": "res://assets/audio/sfx_complete.mp3",
	"UnitTrained": "res://assets/audio/sfx_complete.mp3",
	"AgeAdvance": "res://assets/audio/sfx_age_up.mp3",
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
	add_child(_music_player)

	for _i in range(10):
		var p := AudioStreamPlayer.new()
		p.volume_db = -6.0
		add_child(p)
		_sfx_players.append(p)

	_load_audio_assets()
	_start_music()


func _load_audio_assets() -> void:
	for key in SFX_PATHS:
		var stream := _load_mp3(SFX_PATHS[key])
		if stream != null:
			_streams[key] = stream


func _start_music() -> void:
	var bgm := _load_mp3("res://assets/audio/music_ambient.mp3")
	if bgm != null:
		bgm.loop = true
		_music_player.stream = bgm
		if music_enabled:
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


func _load_mp3(res_path: String) -> AudioStreamMP3:
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is AudioStreamMP3:
			return res
	var abs_path := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		return null
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return null
	var data := f.get_buffer(f.get_length())
	var mp3 := AudioStreamMP3.new()
	mp3.data = data
	return mp3
