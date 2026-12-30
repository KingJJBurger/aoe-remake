extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")


var ui: UiContext
var session: GameSession


func _init(p_ui: UiContext, p_session: GameSession) -> void:
	ui = p_ui
	session = p_session


var _offline_playtime_accum: float = 0.0
const OFFLINE_ENC_PATH := "user://offline_profile.enc"


func _load_offline_profile() -> void:
	ui.dialogs.offline_profile = {"playtime_secs": 0, "matches_played": 0, "wins": 0, "losses": 0, "resources": 0, "kills": 0, "migrated_accounts": []}
	if not FileAccess.file_exists(OFFLINE_ENC_PATH):
		return
	var f := FileAccess.open_encrypted_with_pass(OFFLINE_ENC_PATH, FileAccess.READ, GameSession.ENC_KEY)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		for k in parsed:
			ui.dialogs.offline_profile[k] = parsed[k]


func _save_offline_profile() -> void:
	var f := FileAccess.open_encrypted_with_pass(OFFLINE_ENC_PATH, FileAccess.WRITE, GameSession.ENC_KEY)
	if f == null:
		return
	f.store_string(JSON.stringify(ui.dialogs.offline_profile))


func _record_offline_match(won: bool) -> void:
	ui.dialogs.offline_profile["matches_played"] = int(ui.dialogs.offline_profile.get("matches_played", 0)) + 1
	if won:
		ui.dialogs.offline_profile["wins"] = int(ui.dialogs.offline_profile.get("wins", 0)) + 1
	else:
		ui.dialogs.offline_profile["losses"] = int(ui.dialogs.offline_profile.get("losses", 0)) + 1
	var lp = session.local_player_dict()
	ui.dialogs.offline_profile["resources"] = int(ui.dialogs.offline_profile.get("resources", 0)) + int(lp.get("food_gathered", 0)) + int(lp.get("wood_gathered", 0)) + int(lp.get("gold_gathered", 0)) + int(lp.get("stone_gathered", 0))
	_save_offline_profile()


func _migrate_offline_stats_if_needed(username: String) -> void:
	var migrated: Array = ui.dialogs.offline_profile.get("migrated_accounts", [])
	if migrated.has(username):
		return
	var pt := int(ui.dialogs.offline_profile.get("playtime_secs", 0))
	var mp := int(ui.dialogs.offline_profile.get("matches_played", 0))
	if pt == 0 and mp == 0:
		return
	var payload := {
		"migration_id": "offline-%s-%d" % [username, mp + pt],
		"offline_playtime_secs": pt,
		"offline_matches": mp,
		"offline_wins": int(ui.dialogs.offline_profile.get("wins", 0)),
		"offline_resources": int(ui.dialogs.offline_profile.get("resources", 0)),
		"offline_kills": int(ui.dialogs.offline_profile.get("kills", 0)),
	}
	if session.bridge.sync_offline_stats_json(JSON.stringify(payload)):
		migrated.append(username)
		ui.dialogs.offline_profile["migrated_accounts"] = migrated
		_save_offline_profile()
