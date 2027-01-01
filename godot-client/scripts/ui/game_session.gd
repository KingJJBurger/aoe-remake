extends RefCounted

## Shared client state and read-only views of the latest simulation snapshot.
## The bridge is injected once, before the first setup or network event.

enum AppScreen { INTRO_VIDEO, LOADING, MAIN_MENU, IN_GAME }
const MUSIC_MODES := [
	{"key": "original_1997", "label": "Original 1997 (CD)"},
	{"key": "0ad_ancient", "label": "Standard (Antike)"},
	{"key": "pixel_ambient", "label": "Retro-Ambient"},
	{"key": "1997_plus_pixel", "label": "1997 + Retro"},
	{"key": "all_mix", "label": "Alle gemischt"},
	{"key": "playlist", "label": "Eigene Playlist"},
]
const SFX_MODES := [
	{"key": "original_1997", "label": "Original 1997"},
	{"key": "0ad_ancient", "label": "Standard (Antike)"},
	{"key": "pixel_synth", "label": "Retro-Synth"},
]
const ENC_KEY := "aoe-remake-local-v050-keystore"
const CREDS_ENC_PATH := "user://credentials.enc"
const SAVES_DIR := "user://saves"
const APP_VERSION := "0.6.8"

var bridge: AoeGameBridge
var app_screen: int = AppScreen.MAIN_MENU
var last_seen_turn: int = -1
var latest_snapshot: Dictionary = {}
var last_fetched_tick: int = -1
var force_snapshot_refresh: bool = true
var perf_parse_ms: float = 0.0
var paused: bool = false
var paused_by_menu: bool = false
var speed_idx: int = 1  # 0=Slow(1.0x), 1=Normal(1.5x), 2=Fast(2.0x)
var _alert_tiles: Array[Vector2i] = []
var _alert_index := 0
var _attack_alert_tiles: Array[Vector2i] = []
var _attack_alert_index := 0
var last_attack_alert_ms: int = 0
var civ_catalog: Array = []
var screenshot_path: String = ""
var cli_show_loading: bool = false
var is_touch_ui: bool = false
var hud_zoom: float = 1.00
var current_setup: Dictionary = {
	"map_size": 1,
	"map_type": 1,
	"player_count": 4,
	"player_civ": 0,
	"player_color": 0,
	"ai_difficulty": 2,
	"starting_age": 0,
	"starting_resources": 0,
	"victory": 0,
	"reveal_map": 0,
	"game_speed": 1,
	"pop_limit": 75,
	"teams_mode": 0,
	"seed": 1997,
	"full_tech_tree": false,
	"cheats_enabled": true,
	"auto_reseed_allowed": true,
	"map_generator": 0,  # 0 = Original1997, 1 = ModernNoise
	"fixed_positions": false,
	"extended_techs": true,
	"ror_techs": true,
	"custom_techs": true,
}
var cached_cliffs: Array = []
var cached_decorations: Array = []
var cached_static_res_sig: int = -1
var cached_static_resources: Array = []
var _cached_static_by_id: Dictionary = {}
var perf_ui_ms: float = 0.0


func local_player_dict() -> Dictionary:
	var pid := bridge.get_local_player_id()
	for p in latest_snapshot.get("players", []):
		if int(p["player_id"]) == pid:
			return p
	return {}


func local_player_team() -> int:
	return player_team(bridge.get_local_player_id())


func player_team(pid: int) -> int:
	for p in latest_snapshot.get("players", []):
		if int(p["player_id"]) == pid:
			return int(p["team"])
	return -1


func is_match_ended() -> bool:
	if latest_snapshot.is_empty():
		return false
	if bool(latest_snapshot.get("finished", false)):
		return true
	var lp := local_player_dict()
	return not lp.is_empty() and bool(lp.get("defeated", false))


func record_alert(tile: Vector2i) -> void:
	if _alert_tiles.is_empty() or _alert_tiles.front() != tile:
		_alert_tiles.push_front(tile)
		if _alert_tiles.size() > 8:
			_alert_tiles.pop_back()
	_alert_index = 0


func record_attack_alert(tile: Vector2i) -> void:
	record_alert(tile)
	if _attack_alert_tiles.is_empty() or _attack_alert_tiles.front() != tile:
		_attack_alert_tiles.push_front(tile)
		if _attack_alert_tiles.size() > 8:
			_attack_alert_tiles.pop_back()
	_attack_alert_index = 0
	last_attack_alert_ms = Time.get_ticks_msec()


func attack_alert_location(cycle: bool) -> Vector2i:
	if _attack_alert_tiles.is_empty():
		return Vector2i(-1, -1)
	if not cycle:
		return _attack_alert_tiles[0]
	var tile := _attack_alert_tiles[_attack_alert_index]
	_attack_alert_index = (_attack_alert_index + 1) % _attack_alert_tiles.size()
	return tile


func has_attack_alerts() -> bool:
	return not _attack_alert_tiles.is_empty()


func alert_location(cycle: bool) -> Vector2i:
	if _alert_tiles.is_empty():
		return Vector2i(-1, -1)
	if not cycle:
		return _alert_tiles[0]
	var tile := _alert_tiles[_alert_index]
	_alert_index = (_alert_index + 1) % _alert_tiles.size()
	return tile


func reset_static_cache() -> void:
	_alert_tiles.clear()
	_alert_index = 0
	_attack_alert_tiles.clear()
	_attack_alert_index = 0
	last_attack_alert_ms = 0
	cached_static_res_sig = -1
	cached_static_resources = []
	_cached_static_by_id.clear()
	cached_cliffs = []
	cached_decorations = []


func fetch_snapshot() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var raw := bridge.get_dynamic_snapshot_json()
	if raw.is_empty():
		perf_parse_ms = 0.0
		return {}
	var parsed = JSON.parse_string(raw)
	if parsed is Dictionary:
		var ssig: int = bridge.get_static_world_signature()
		var static_delta: Variant = null
		if ssig != cached_static_res_sig:
			var need_full := (cached_static_res_sig < 0)
			cached_static_res_sig = ssig
			if bridge.has_method("get_static_world_delta_json"):
				var draw := bridge.get_static_world_delta_json(need_full)
				var dparsed = JSON.parse_string(draw) if not draw.is_empty() else {}
				if dparsed is Dictionary:
					if bool(dparsed.get("full", true)):
						cached_static_resources = dparsed.get("resources", [])
						cached_cliffs = dparsed.get("cliffs", [])
						cached_decorations = dparsed.get("decorations", [])
						_cached_static_by_id.clear()
						for sr in cached_static_resources:
							_cached_static_by_id[int(sr["id"])] = sr
					else:
						for rem_id in dparsed.get("removed", []):
							_cached_static_by_id.erase(int(rem_id))
						for ur in dparsed.get("upserted", []):
							_cached_static_by_id[int(ur["id"])] = ur
						cached_static_resources = _cached_static_by_id.values()
						if dparsed.has("decorations"):
							cached_decorations = dparsed.get("decorations", [])
					static_delta = dparsed
			else:
				var sraw := bridge.get_static_world_json()
				var sparsed = JSON.parse_string(sraw) if not sraw.is_empty() else {}
				if sparsed is Dictionary:
					cached_static_resources = sparsed.get("resources", [])
					cached_cliffs = sparsed.get("cliffs", [])
					cached_decorations = sparsed.get("decorations", [])
		parsed["static_resources"] = cached_static_resources
		parsed["static_res_sig"] = cached_static_res_sig
		if static_delta != null:
			parsed["static_res_delta"] = static_delta
		parsed["cliffs"] = cached_cliffs
		parsed["decorations"] = cached_decorations
		perf_parse_ms = float(Time.get_ticks_usec() - t0) / 1000.0
		latest_snapshot = parsed
		return parsed
	perf_parse_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return {}


func app_version() -> String:
	if bridge != null and bridge.has_method("get_app_version"):
		var v := str(bridge.get_app_version()).strip_edges()
		if not v.is_empty():
			return v
	return APP_VERSION
