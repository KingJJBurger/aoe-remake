class_name AudioManager
extends Node

## Polyphonic RTS Sound, Music & Classic Taunt Manager supporting:
## - Original AoE (1997) BYOA extracted SFX (ALL 161 SOUNDS.DRS + INTERFAC.DRS WAVs with authentic multi-variation EMPIRES.DAT pools!), 25 Taunts & 13 CD Audio tracks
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
var _ambient_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _stream_pools: Dictionary = {} # String -> Array[AudioStream]
var _ambient_pools: Dictionary = {} # biome -> Array[AudioStream]
var _taunt_cache: Dictionary = {}
var _last_play_ms: Dictionary = {}
var _music_tracks: Array[AudioStream] = []
var _music_track_names: Array[String] = []
var _music_idx: int = 0

## Authentic EMPIRES.DAT + INTERFAC.DRS sound pools (exact 1997 resource IDs!).
const SFX_ORIG_POOLS := {
	# --- UI Navigation & Notifications (INTERFAC.DRS 50300..50321) ---
	"UiClick": ["audio/orig_50300.ogg", "audio/sfx_ui_click.ogg"],          # button1.wav
	"UiClick2": ["audio/orig_50301.ogg", "audio/sfx_ui_click2.ogg"],        # button2.wav
	"ChatReceived": ["audio/orig_50302.ogg", "audio/sfx_chat.ogg"],         # chatrcvd.wav
	"UiError": ["audio/orig_50303.ogg", "audio/sfx_cantdo.ogg"],            # cantdo.wav
	"Tribute": ["audio/orig_50304.ogg", "audio/sfx_tribute.ogg"],           # tribute.wav
	"AgeAdvance": ["audio/orig_50305.ogg", "audio/sfx_age_up.ogg"],         # resdone.wav (authentic Age Advance fanfare!)
	"PlayerDefeated": ["audio/orig_50306.ogg"],                             # pkilled.wav
	"WonderStart": ["audio/orig_50308.ogg"],                                # mstart.wav
	"WonderDone": ["audio/orig_50309.ogg"],                                 # mdone.wav
	"WonderKilled": ["audio/orig_50310.ogg"],                               # mkilled.wav
	"ArtifactHeld": ["audio/orig_50311.ogg"],                               # artheld.wav
	"ArtifactLost": ["audio/orig_50312.ogg"],                               # artlost.wav
	"ConvertWarn": ["audio/orig_50313.ogg"],                                # convwarn.wav
	"ConvertDone": ["audio/orig_50314.ogg"],                                # convdone.wav
	"Victory": ["audio/orig_50320.ogg", "audio/sfx_victory.ogg"],           # won.wav
	"Defeat": ["audio/orig_50321.ogg", "audio/sfx_defeat.ogg"],             # lost.wav

	# --- Contextual Unit Selection Voices (EMPIRES.DAT Sound 47, 126, 151, etc.) ---
	"UnitSelect": ["audio/orig_5171.ogg", "audio/orig_5037.ogg", "audio/orig_5053.ogg", "audio/orig_5158.ogg", "audio/orig_5206.ogg"], # Villager: Rogan?, Calara, Danay, Oklama, Uri
	"SelectVillager": ["audio/orig_5171.ogg", "audio/orig_5037.ogg", "audio/orig_5053.ogg", "audio/orig_5158.ogg", "audio/orig_5206.ogg"],
	"SelectMilitary": ["audio/orig_5162.ogg", "audio/orig_5173.ogg"],       # Sound 126: papa.wav, rudkin.wav
	"SelectCavalry": ["audio/orig_5122.ogg", "audio/orig_5123.ogg"],        # Sound 151: horwin.wav, hrsnort.wav
	"SelectElephant": ["audio/orig_5071.ogg"],                              # elephant.wav
	"SelectPriest": ["audio/orig_5165.ogg", "audio/orig_5171.ogg"],         # priest.wav, roggan.wav
	"SelectCatapult": ["audio/orig_5041.ogg"],                              # catapick.wav
	"SelectBallista": ["audio/orig_5017.ogg"],                              # balipick.wav
	"SelectShip": ["audio/orig_5208.ogg", "audio/orig_5027.ogg"],           # warboat.wav, boat.wav
	"SelectArtifact": ["audio/orig_5013.ogg"],                              # artmove.wav
	"SelectBigDaddy": ["audio/orig_5240.ogg", "audio/orig_5074.ogg"],       # zbirth.wav, engine.wav

	# --- Contextual Unit Move / Command Voices (EMPIRES.DAT Sound 48, 127, 156, etc.) ---
	"UnitMove": ["audio/orig_5118.ogg", "audio/orig_5217.ogg", "audio/orig_5005.ogg", "audio/orig_5006.ogg", "audio/orig_5054.ogg", "audio/orig_5075.ogg", "audio/orig_5143.ogg", "audio/orig_5167.ogg", "audio/orig_5180.ogg"], # Villager: Homus!, Zokanta!, Aissa, Alamas, Darwini, Epartada, Mayte, Redimat, Somas
	"MoveVillager": ["audio/orig_5118.ogg", "audio/orig_5217.ogg", "audio/orig_5005.ogg", "audio/orig_5006.ogg", "audio/orig_5054.ogg", "audio/orig_5075.ogg", "audio/orig_5143.ogg", "audio/orig_5167.ogg", "audio/orig_5180.ogg"],
	"MoveMilitary": ["audio/orig_5076.ogg", "audio/orig_5164.ogg", "audio/orig_5128.ogg", "audio/orig_5075.ogg", "audio/orig_5143.ogg", "audio/orig_5180.ogg"], # Sound 127: eretus, plurbis, jonez, epartada, mayte, somas
	"MoveCavalry": ["audio/orig_5092.ogg"],                                 # Sound 156: gallop.wav
	"MoveElephant": ["audio/orig_5071.ogg"],                                # elephant.wav
	"MoveSiege": ["audio/orig_5043.ogg"],                                   # catmove.wav
	"MoveShip": ["audio/orig_5182.ogg", "audio/orig_5183.ogg", "audio/orig_5184.ogg"], # splash1..3.wav
	"MoveArtifact": ["audio/orig_5013.ogg"],                                # artmove.wav
	"MoveBigDaddy": ["audio/orig_5241.ogg", "audio/orig_5074.ogg"],         # zgo.wav, engine.wav

	# --- Contextual Building Selection Sounds (all 17 authentic 1997 buildings!) ---
	"SelectBuilding_TownCenter": ["audio/orig_5044.ogg"],                   # center.wav
	"SelectBuilding_House": ["audio/orig_5126.ogg"],                        # hut.wav
	"SelectBuilding_Granary": ["audio/orig_5096.ogg"],                      # gran.wav
	"SelectBuilding_StoragePit": ["audio/orig_5186.ogg"],                   # storage.wav
	"SelectBuilding_Barracks": ["audio/orig_5022.ogg"],                     # barrack.wav
	"SelectBuilding_ArcheryRange": ["audio/orig_5008.ogg"],                 # archery.wav
	"SelectBuilding_Stable": ["audio/orig_5119.ogg"],                       # horse8.wav
	"SelectBuilding_Market": ["audio/orig_5142.ogg"],                       # market.wav
	"SelectBuilding_Dock": ["audio/orig_5030.ogg"],                         # boatport.wav
	"SelectBuilding_Academy": ["audio/orig_5002.ogg"],                      # academy.wav
	"SelectBuilding_Temple": ["audio/orig_5196.ogg"],                       # temple.wav
	"SelectBuilding_SiegeWorkshop": ["audio/orig_5041.ogg"],                # catapick.wav
	"SelectBuilding_GovernmentCenter": ["audio/orig_5129.ogg"],             # know.wav
	"SelectBuilding_WatchTower": ["audio/orig_5201.ogg"],                   # tower.wav
	"SelectBuilding_StoneWall": ["audio/orig_5207.ogg"],                    # wall.wav
	"SelectBuilding_Farm": ["audio/orig_5080.ogg"],                         # farm0.wav
	"SelectBuilding_Wonder": ["audio/orig_5148.ogg"],                       # monument.wav

	# --- Economy, Gathering, Building & Training ---
	"GatherChop": ["audio/orig_5048.ogg"],                                  # chops2.wav
	"GatherMine": ["audio/orig_5146.ogg", "audio/orig_5145.ogg"],           # mining.wav, mine.wav
	"GatherForage": ["audio/orig_5085.ogg"],                                # forage1.wav
	"GatherHunt": ["audio/orig_5125.ogg"],                                  # hunt.wav (spear throw during live hunting)
	"GatherButcher": ["audio/orig_5178.ogg"],                               # skin.wav (authentic carcass butchering, no spear throw)
	"BuildHammer": ["audio/orig_5107.ogg"],                                 # hammer.wav
	"Whale": ["audio/orig_5210.ogg", "audio/orig_5211.ogg"],
	"FishSplash": ["audio/orig_5182.ogg", "audio/orig_5183.ogg", "audio/orig_5184.ogg"], # splash1..3.wav
	"BuildingComplete": ["audio/orig_5032.ogg"],                            # build.wav
	"BuildingDestroyed": ["audio/orig_5042.ogg", "audio/orig_5077.ogg", "audio/orig_5078.ogg", "audio/orig_5079.ogg"], # catcrash.wav, exp1..3.wav
	"UnitTrained": ["audio/orig_5026.ogg"],                                 # birth.wav (Villager)
	"MilitaryTrained": ["audio/orig_5166.ogg"],                             # ready.wav (Military)
	"TechResearched": ["audio/orig_5169.ogg"],                              # research.wav
	"MarketTrade": ["audio/orig_5202.ogg"],                                 # trade.wav

	# --- Combat, Siege, Priests, Wildlife & Cheats ---
	"AttackHit": ["audio/orig_5191.ogg", "audio/orig_5192.ogg", "audio/orig_5193.ogg", "audio/orig_5194.ogg", "audio/orig_5190.ogg", "audio/orig_5049.ogg"],
	"BowShoot": ["audio/orig_5009.ogg", "audio/orig_5010.ogg", "audio/orig_5011.ogg", "audio/orig_5012.ogg"],
	"BallistaShoot": ["audio/orig_5018.ogg", "audio/orig_5019.ogg", "audio/orig_5020.ogg", "audio/orig_5021.ogg"],
	"CatapultFire": ["audio/orig_5038.ogg", "audio/orig_5039.ogg", "audio/orig_5040.ogg"],
	"CatapultHit": ["audio/orig_5042.ogg", "audio/orig_5077.ogg", "audio/orig_5078.ogg", "audio/orig_5079.ogg"],
	"UnitDeath": ["audio/orig_5055.ogg", "audio/orig_5056.ogg", "audio/orig_5057.ogg", "audio/orig_5058.ogg", "audio/orig_5059.ogg", "audio/orig_5060.ogg", "audio/orig_5061.ogg", "audio/orig_5062.ogg", "audio/orig_5063.ogg", "audio/orig_5064.ogg"],
	"CavalryDeath": ["audio/orig_5108.ogg"],                                # hdeath.wav
	"ScoutDeath": ["audio/orig_5122.ogg"],                                  # horwin.wav
	"ChariotDeath": ["audio/orig_5065.ogg"],                                # deadcha.wav
	"SiegeDeath": ["audio/orig_5016.ogg"],                                  # badeath.wav
	"ElephantDeath": ["audio/orig_5071.ogg", "audio/orig_5003.ogg"],        # elephant.wav, adeath.wav
	"PreyDeath": ["audio/orig_5239.ogg"],                                   # adeath1.wav (gazelle)
	"AlligatorDeath": ["audio/orig_5003.ogg"],                              # adeath.wav (crocodile)
	"ShipSink": ["audio/orig_5177.ogg", "audio/orig_5029.ogg"],             # sink.wav, boathit1.wav
	"PriestHeal": ["audio/orig_5109.ogg"],                                  # heal.wav
	"PriestConvert": ["audio/orig_5050.ogg", "audio/orig_5051.ogg"],        # convert1.wav, convert2.wav (Wololo!)
	"CheatActivated": ["audio/orig_5240.ogg"],                              # zbirth.wav
	"LionAttack": ["audio/orig_5132.ogg", "audio/orig_5133.ogg"],           # lion.wav, lion2.wav
	"LionDeath": ["audio/orig_5134.ogg", "audio/orig_5135.ogg"],            # lionw1.wav, lionw2.wav
	"UnderAttack": ["audio/orig_5014.ogg"],                                 # attack.wav
	"Flare": ["audio/orig_50302.ogg", "audio/sfx_chat.ogg"],                # chatrcvd.wav (Signal Flare!)
}

const SFX_0AD_PATHS := {
	"UiClick": "res://assets/themes/0ad/audio/sfx_select.ogg",
	"UiClick2": "res://assets/themes/0ad/audio/sfx_select.ogg",
	"UiError": "res://assets/themes/0ad/audio/sfx_select.ogg",
	"ChatReceived": "res://assets/themes/0ad/audio/sfx_select.ogg",
	"UnitSelect": "res://assets/themes/0ad/audio/sfx_select.ogg",
	"UnitMove": "res://assets/themes/0ad/audio/sfx_move.ogg",
	"GatherChop": "res://assets/themes/0ad/audio/sfx_chop.ogg",
	"GatherMine": "res://assets/themes/0ad/audio/sfx_chop.ogg",
	"GatherForage": "res://assets/themes/0ad/audio/sfx_chop.ogg",
	"GatherHunt": "res://assets/themes/0ad/audio/sfx_bow.ogg",
	"GatherButcher": "res://assets/themes/0ad/audio/sfx_chop.ogg",
	"BuildHammer": "res://assets/themes/0ad/audio/sfx_build.ogg",
	"AttackHit": "res://assets/themes/0ad/audio/sfx_sword.ogg",
	"BowShoot": "res://assets/themes/0ad/audio/sfx_bow.ogg",
	"BallistaShoot": "res://assets/themes/0ad/audio/sfx_bow.ogg",
	"CatapultFire": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"CatapultHit": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"BuildingComplete": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"BuildingDestroyed": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"UnitTrained": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"MilitaryTrained": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"AgeAdvance": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"TechResearched": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"Tribute": "res://assets/themes/0ad/audio/sfx_complete.ogg",
	"UnitDeath": "res://assets/themes/0ad/audio/sfx_sword.ogg",
	"CavalryDeath": "res://assets/themes/0ad/audio/sfx_sword.ogg",
	"ScoutDeath": "res://assets/themes/0ad/audio/sfx_sword.ogg",
	"ChariotDeath": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"SiegeDeath": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"ElephantDeath": "res://assets/themes/0ad/audio/sfx_lion_death.ogg",
	"PreyDeath": "res://assets/themes/0ad/audio/sfx_lion_death.ogg",
	"AlligatorDeath": "res://assets/themes/0ad/audio/sfx_lion_death.ogg",
	"ShipSink": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"Victory": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"Defeat": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"ConvertDone": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"ArtifactHeld": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"ArtifactLost": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"WonderStart": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"WonderDone": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"WonderKilled": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"CheatActivated": "res://assets/themes/0ad/audio/sfx_age_up.ogg",
	"LionAttack": "res://assets/themes/0ad/audio/sfx_lion_roar.ogg",
	"LionDeath": "res://assets/themes/0ad/audio/sfx_lion_death.ogg",
	"UnderAttack": "res://assets/themes/0ad/audio/sfx_catapult.ogg",
	"Flare": "res://assets/themes/0ad/audio/sfx_select.ogg",
}

const SFX_FALLBACK_PATHS := {
	"UiClick": "res://assets/audio/sfx_select.mp3",
	"UiClick2": "res://assets/audio/sfx_select.mp3",
	"UiError": "res://assets/audio/sfx_select.mp3",
	"ChatReceived": "res://assets/audio/sfx_select.mp3",
	"UnitSelect": "res://assets/audio/sfx_select.mp3",
	"UnitMove": "res://assets/audio/sfx_move.mp3",
	"GatherChop": "res://assets/audio/sfx_chop.mp3",
	"GatherMine": "res://assets/audio/sfx_chop.mp3",
	"GatherForage": "res://assets/audio/sfx_chop.mp3",
	"GatherHunt": "res://assets/audio/sfx_bow.mp3",
	"GatherButcher": "res://assets/audio/sfx_chop.mp3",
	"BuildHammer": "res://assets/audio/sfx_build.mp3",
	"AttackHit": "res://assets/audio/sfx_sword.mp3",
	"BowShoot": "res://assets/audio/sfx_bow.mp3",
	"BallistaShoot": "res://assets/audio/sfx_bow.mp3",
	"CatapultFire": "res://assets/audio/sfx_catapult.mp3",
	"CatapultHit": "res://assets/audio/sfx_catapult.mp3",
	"BuildingComplete": "res://assets/audio/sfx_complete.mp3",
	"BuildingDestroyed": "res://assets/audio/sfx_catapult.mp3",
	"UnitTrained": "res://assets/audio/sfx_complete.mp3",
	"MilitaryTrained": "res://assets/audio/sfx_complete.mp3",
	"AgeAdvance": "res://assets/audio/sfx_age_up.mp3",
	"TechResearched": "res://assets/audio/sfx_complete.mp3",
	"Tribute": "res://assets/audio/sfx_trade.mp3",
	"UnitDeath": "res://assets/audio/sfx_sword.mp3",
	"CavalryDeath": "res://assets/audio/sfx_sword.mp3",
	"ScoutDeath": "res://assets/audio/sfx_sword.mp3",
	"ChariotDeath": "res://assets/audio/sfx_catapult.mp3",
	"SiegeDeath": "res://assets/audio/sfx_catapult.mp3",
	"ElephantDeath": "res://assets/audio/sfx_sword.mp3",
	"PreyDeath": "res://assets/audio/sfx_sword.mp3",
	"AlligatorDeath": "res://assets/audio/sfx_sword.mp3",
	"ShipSink": "res://assets/audio/sfx_catapult.mp3",
	"Victory": "res://assets/audio/sfx_age_up.mp3",
	"Defeat": "res://assets/audio/sfx_catapult.mp3",
	"PriestHeal": "res://assets/audio/sfx_heal.mp3",
	"PriestConvert": "res://assets/audio/sfx_convert.mp3",
	"ConvertDone": "res://assets/audio/sfx_convert.mp3",
	"FishSplash": "res://assets/audio/sfx_fish.mp3",
	"MarketTrade": "res://assets/audio/sfx_trade.mp3",
	"ArtifactHeld": "res://assets/audio/sfx_age_up.mp3",
	"ArtifactLost": "res://assets/audio/sfx_catapult.mp3",
	"WonderStart": "res://assets/audio/sfx_age_up.mp3",
	"WonderDone": "res://assets/audio/sfx_age_up.mp3",
	"WonderKilled": "res://assets/audio/sfx_catapult.mp3",
	"CheatActivated": "res://assets/audio/sfx_age_up.mp3",
	"UnderAttack": "res://assets/audio/sfx_sword.mp3",
	"Flare": "res://assets/audio/sfx_select.mp3",
}

const SFX_COOLDOWN_MS := {
	"UiClick": 65,
	"UiClick2": 65,
	"UiError": 180,
	"ChatReceived": 220,
	"GatherChop": 360,
	"GatherMine": 380,
	"GatherForage": 420,
	"GatherHunt": 380,
	"GatherButcher": 440,
	"BuildHammer": 420,
	"FishSplash": 420,
	"Whale": 3500,
	"AttackHit": 180,
	"BowShoot": 160,
	"BallistaShoot": 220,
	"CatapultFire": 320,
	"CatapultHit": 280,
	"PriestHeal": 500,
	"PriestConvert": 800,
	"UnitMove": 220,
	"UnitSelect": 140,
	"LionAttack": 900,
	"LionDeath": 400,
	"CavalryDeath": 250,
	"ScoutDeath": 250,
	"ChariotDeath": 250,
	"SiegeDeath": 250,
	"ElephantDeath": 350,
	"PreyDeath": 300,
	"AlligatorDeath": 300,
	"UnderAttack": 4000,
	"Flare": 600,
}

## Sounds that only receive subtle pitch randomization (repetitive combat/gathering impacts).
## Voices, UI clicks, building clicks, and fanfares always play at exact authentic 1.0x pitch!
const PITCH_VARY_KEYS := {
	"GatherChop": true,
	"GatherMine": true,
	"GatherForage": true,
	"GatherHunt": true,
	"GatherButcher": true,
	"BuildHammer": true,
	"FishSplash": true,
	"AttackHit": true,
	"BowShoot": true,
	"BallistaShoot": true,
	"CatapultFire": true,
	"CatapultHit": true,
}


func _ready() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.finished.connect(_on_music_finished)
	add_child(_music_player)

	_ambient_player = AudioStreamPlayer.new()
	add_child(_ambient_player)

	for _i in range(16):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx_players.append(p)

	_apply_volumes()
	_load_audio_assets()
	_start_music()


func _exit_tree() -> void:
	if _music_player == null:
		return
	if _music_player.finished.is_connected(_on_music_finished):
		_music_player.finished.disconnect(_on_music_finished)
	for player in [_music_player, _ambient_player] + _sfx_players:
		player.stop()
		player.stream = null
	_music_tracks.clear()
	_music_track_names.clear()
	_stream_pools.clear()
	_ambient_pools.clear()
	_taunt_cache.clear()

	# stop() queues playback removal for the mixer thread. On immediate quit
	# (including the headless driver) the last Ogg stream can otherwise outlive
	# the audio server. Wait for one mix, bounded in case the driver is paused.
	var stopped_at := Time.get_ticks_usec()
	var deadline := stopped_at + 150_000
	while Time.get_ticks_usec() < deadline:
		var elapsed := (Time.get_ticks_usec() - stopped_at) / 1_000_000.0
		if AudioServer.get_time_since_last_mix() < elapsed:
			break
		var next_mix := int(AudioServer.get_time_to_next_mix() * 1_000_000)
		OS.delay_usec(mini(maxi(1000, next_mix), maxi(0, deadline - Time.get_ticks_usec())))


func set_original_assets_root(root: String) -> void:
	var norm := root.rstrip("/") + "/" if not root.is_empty() else ""
	if original_assets_root == norm:
		return
	original_assets_root = norm
	_taunt_cache.clear()
	if sfx_theme == "original_1997":
		_stream_pools.clear()
		_ambient_pools.clear()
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
	if theme_key == "original_1997_hd":
		theme_key = "original_1997"
	if sfx_theme == theme_key:
		return
	sfx_theme = theme_key
	_stream_pools.clear()
	_load_audio_assets()


func set_music_theme(theme_key: String) -> void:
	if theme_key == "original_1997_hd":
		theme_key = "original_1997"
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
	if _ambient_player != null:
		_ambient_player.volume_db = -80.0 if sfx_volume_linear <= 0.01 else linear_to_db(sfx_volume_linear) - 16.0


func _load_audio_assets() -> void:
	var all_keys: Dictionary = {}
	for k in SFX_FALLBACK_PATHS:
		all_keys[k] = true
	for k in SFX_0AD_PATHS:
		all_keys[k] = true
	for k in SFX_ORIG_POOLS:
		all_keys[k] = true

	var file_cache: Dictionary = {} # path -> AudioStream
	var _cached_load := func(path: String) -> AudioStream:
		if file_cache.has(path):
			return file_cache[path]
		var s := _load_audio_file(path)
		file_cache[path] = s
		return s

	for key in all_keys:
		var pool: Array[AudioStream] = []
		if sfx_theme == "original_1997" and not original_assets_root.is_empty() and SFX_ORIG_POOLS.has(key):
			for rel in SFX_ORIG_POOLS[key]:
				var s: AudioStream = _cached_load.call(original_assets_root + str(rel))
				if s != null and not pool.has(s):
					pool.append(s)

		if pool.is_empty():
			var fb_key: String = _fallback_key_for(str(key))
			# Default SFX for HQ, Pixel Classic, and fallback: authentic ancient 0 A.D. SFX!
			if sfx_theme != "pixel_synth" and SFX_0AD_PATHS.has(fb_key):
				var s: AudioStream = _cached_load.call(SFX_0AD_PATHS[fb_key])
				if s != null:
					pool.append(s)
			if pool.is_empty() and SFX_FALLBACK_PATHS.has(fb_key):
				var s: AudioStream = _cached_load.call(SFX_FALLBACK_PATHS[fb_key])
				if s != null:
					pool.append(s)
		if not pool.is_empty():
			_stream_pools[key] = pool

	# Load authentic 1997 GAME/SOUND/ nature ambient biome pools (21 WAVs -> OGG)
	_ambient_pools.clear()
	if not original_assets_root.is_empty():
		var biome_files := {
			"water": ["ambient_ocean1.ogg", "ambient_ocean2.ogg", "ambient_ocean3.ogg", "ambient_ocean4.ogg", "ambient_ocean5.ogg", "ambient_lake1.ogg", "ambient_stream2.ogg"],
			"sand": ["ambient_desert1.ogg", "ambient_desert2.ogg", "ambient_desert3.ogg", "ambient_desert4.ogg", "ambient_wind1.ogg", "ambient_wind2.ogg"],
			"forest": ["ambient_forest1.ogg", "ambient_forest2.ogg", "ambient_forest3.ogg", "ambient_forest4.ogg", "ambient_bird.ogg", "ambient_birds1.ogg"],
			"grass": ["ambient_grass2.ogg", "ambient_grass3.ogg", "ambient_bird.ogg", "ambient_birds1.ogg", "ambient_wind1.ogg"],
		}
		for bkey in biome_files:
			var apool: Array[AudioStream] = []
			for fname in biome_files[bkey]:
				var s: AudioStream = _cached_load.call(original_assets_root + "audio/" + str(fname))
				if s != null:
					if s is AudioStreamOggVorbis:
						(s as AudioStreamOggVorbis).loop = false
					apool.append(s)
			if not apool.is_empty():
				_ambient_pools[bkey] = apool


## Plays a subtle camera-biome-matched 1997 nature soundscape (water, sand, forest, grass).
func play_biome_ambient(biome: String) -> void:
	if not sfx_enabled or _ambient_player == null or _ambient_player.playing:
		return
	var pool: Array = _ambient_pools.get(biome, _ambient_pools.get("grass", []))
	if pool.is_empty():
		return
	_ambient_player.stream = pool[randi() % pool.size()]
	_ambient_player.pitch_scale = randf_range(0.95, 1.05)
	_ambient_player.play()


func _fallback_key_for(key: String) -> String:
	if key.begins_with("SelectBuilding_") or key.begins_with("Select"):
		return "UnitSelect"
	if key.begins_with("Move"):
		return "UnitMove"
	return key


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
		"pixel_classic", "0ad_ancient", "hq_generated":
			# Default music for BOTH Classic Pixel and Enhanced HQ: 0 A.D. ancient soundtrack!
			_append_0ad_music_tracks()
		"pixel_ambient":
			_append_pixel_music_tracks()
		"1997_plus_pixel":
			_append_1997_music_tracks()
			_append_pixel_music_tracks()
		"all_mix":
			_append_1997_music_tracks()
			_append_0ad_music_tracks()
			_append_pixel_music_tracks()
		"playlist":
			if bool(music_playlist_sources.get("original_1997", true)):
				_append_1997_music_tracks()
			if bool(music_playlist_sources.get("0ad_ancient", true)):
				_append_0ad_music_tracks()
			if bool(music_playlist_sources.get("pixel_classic", true)):
				_append_pixel_music_tracks()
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


## Plays contextual authentic 1997 selection voice/SFX for a given UnitKind (or "Artifact").
func play_unit_select(unit_kind: String) -> void:
	match unit_kind:
		"Villager": play_sfx("SelectVillager")
		"Scout", "Cavalry", "CamelRider", "Chariot", "ChariotArcher", "HorseArcher": play_sfx("SelectCavalry")
		"WarElephant", "ElephantArcher": play_sfx("SelectElephant")
		"Priest", "SaintFrancis": play_sfx("SelectPriest")
		"Catapult": play_sfx("SelectCatapult")
		"Ballista": play_sfx("SelectBallista")
		"FishingBoat", "TradeBoat", "WarGalley", "Trireme", "TransportShip", "CatapultTrireme": play_sfx("SelectShip")
		"Artifact": play_sfx("SelectArtifact")
		"BigDaddy", "BigMomma": play_sfx("SelectBigDaddy")
		_: play_sfx("SelectMilitary")


## Plays contextual authentic 1997 move/command acknowledgement for a given UnitKind (or "Artifact").
func play_unit_move(unit_kind: String) -> void:
	match unit_kind:
		"Villager": play_sfx("MoveVillager")
		"Scout", "Cavalry", "CamelRider", "Chariot", "ChariotArcher", "HorseArcher": play_sfx("MoveCavalry")
		"WarElephant", "ElephantArcher": play_sfx("MoveElephant")
		"Catapult", "Ballista": play_sfx("MoveSiege")
		"FishingBoat", "TradeBoat", "WarGalley", "Trireme", "TransportShip", "CatapultTrireme": play_sfx("MoveShip")
		"Artifact": play_sfx("MoveArtifact")
		"BigDaddy", "BigMomma": play_sfx("MoveBigDaddy")
		"Priest", "SaintFrancis": play_sfx("MoveVillager")
		_: play_sfx("MoveMilitary")


## Plays authentic 1997 selection sound for each of the 17 buildings!
func play_building_select(building_kind: String) -> void:
	var key := "SelectBuilding_" + building_kind
	if _stream_pools.has(key):
		play_sfx(key)
	else:
		play_sfx("UiClick")


func play_sfx(sound_name: String) -> void:
	if not sfx_enabled or not _stream_pools.has(sound_name):
		return

	var cd_key := sound_name
	if sound_name.begins_with("Select"):
		cd_key = "UnitSelect"
	elif sound_name.begins_with("Move"):
		cd_key = "UnitMove"
	var now := Time.get_ticks_msec()
	var cooldown: int = int(SFX_COOLDOWN_MS.get(cd_key, 100))
	var prev: int = int(_last_play_ms.get(cd_key, 0))
	if now - prev < cooldown:
		return
	_last_play_ms[cd_key] = now

	var pool: Array = _stream_pools[sound_name]
	if pool.is_empty():
		return
	var chosen: AudioStream = pool[randi() % pool.size()] if pool.size() > 1 else pool[0]

	for p in _sfx_players:
		if not p.playing:
			p.stream = chosen
			p.pitch_scale = randf_range(0.96, 1.04) if PITCH_VARY_KEYS.has(sound_name) else 1.0
			p.play()
			return


func play_taunt(taunt_id: int) -> void:
	if not sfx_enabled or taunt_id < 1 or taunt_id > 25:
		return
	var stream: AudioStream = _taunt_cache.get(taunt_id, null)
	if stream == null and not original_assets_root.is_empty():
		var p := original_assets_root + ("audio/taunt_%02d.ogg" % taunt_id)
		stream = _load_audio_file(p)
		if stream != null:
			_taunt_cache[taunt_id] = stream
	if stream == null:
		play_sfx("ChatReceived")
		return
	for player in _sfx_players:
		if not player.playing:
			player.stream = stream
			player.pitch_scale = 1.0
			player.play()
			return


func _load_audio_file(path: String) -> AudioStream:
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			return load(path) as AudioStream
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs_path):
			return _load_external_audio(abs_path)
		return null
	if FileAccess.file_exists(path):
		return _load_external_audio(path)
	return null


func _load_external_audio(abs_path: String) -> AudioStream:
	var lower := abs_path.to_lower()
	if lower.ends_with(".ogg"):
		return AudioStreamOggVorbis.load_from_file(abs_path)
	if lower.ends_with(".mp3"):
		var f := FileAccess.open(abs_path, FileAccess.READ)
		if f == null:
			return null
		var mp3 := AudioStreamMP3.new()
		mp3.data = f.get_buffer(f.get_length())
		return mp3
	return null
