extends RefCounted

## Plays sound, pings and visual effects once per simulation turn.
const L10n := preload("res://scripts/ui/l10n.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")

signal alert_requested(message: String)
signal attack_alert_requested(message: String, tile: Vector2i)

var session: GameSession
var views: SceneViews
var _last_seen_taunt_turn: int = -1


func _init(p_session: GameSession, p_views: SceneViews) -> void:
	session = p_session
	views = p_views


func reset_taunts() -> void:
	_last_seen_taunt_turn = -1


const GLOBAL_SFX_KEYS := {
	"UnderAttack": true,
	"Flare": true,
	"Victory": true,
	"Defeat": true,
	"AgeAdvance": true,
	"TechResearched": true,
	"BuildingComplete": true,
	"UnitTrained": true,
	"MilitaryTrained": true,
	"WonderStart": true,
	"WonderDone": true,
	"WonderKilled": true,
	"ArtifactHeld": true,
	"ArtifactLost": true,
	"ConvertDone": true,
	"Tribute": true,
	"CheatActivated": true,
	"ChatReceived": true,
	"PlayerDefeated": true,
	"UiClick": true,
	"UiClick2": true,
	"UiError": true,
}


func _is_tile_in_camera_view(tile: Vector2i, pad_tiles: float = 3.0) -> bool:
	if views.camera == null or views.renderer == null or tile.x < 0:
		return true
	var world_p := views.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var vp_size := views.renderer.get_viewport_rect().size / maxf(views.camera.zoom.x, 0.1)
	var half := vp_size * 0.5 + Vector2(pad_tiles * 64.0, pad_tiles * 32.0)
	return absf(world_p.x - views.camera.position.x) <= half.x and absf(world_p.y - views.camera.position.y) <= half.y


func play(snap: Dictionary, colorblind_mode: bool) -> void:
	var cur_turn := int(snap.get("turn", 0))
	if cur_turn == session.last_seen_turn:
		return
	session.last_seen_turn = cur_turn
	if views.theme_loader.is_original():
		for r in snap.get("resources", []):
			if r.sprite != "ResourceWhale":
				continue
			var tile := Vector2i(int(r.tile.x), int(r.tile.y))
			if views.renderer.whale_sound_due(int(r.id)) and views.renderer.fog_at(tile.x, tile.y) == 2 and _is_tile_in_camera_view(tile, 0.0):
				views.audio_mgr.play_sfx("Whale")
	var local_pid := session.bridge.get_local_player_id()
	var in_replay := session.bridge.is_replay_active()
	for ev in snap.get("events", []):
		var sname := str(ev.get("sound", ""))
		var ev_owner = ev.get("owner", null)
		var ev_tile_raw = ev.get("tile", null)
		var ev_tile := Vector2i(int(ev_tile_raw["x"]), int(ev_tile_raw["y"])) if (ev_tile_raw is Dictionary) else Vector2i(-1, -1)
		if sname == "CatapultHit" and ev_tile.x >= 0:
			views.renderer.add_explosion(ev_tile)
		# Record alert coordinates & Minimap pings for Space and Home.
		if ev_tile.x >= 0 and not in_replay:
			if sname == "UnderAttack" and (ev_owner == null or int(ev_owner) == local_pid):
				session.record_attack_alert(ev_tile)
				var alarm_col := Color(0.98, 0.54, 0.08) if colorblind_mode else Color(1.0, 0.22, 0.18)
				views.minimap.add_ping(ev_tile, alarm_col, 6.0)
				if session.is_touch_ui:
					attack_alert_requested.emit(L10n.t("hud.attack_alert_touch"), ev_tile)
				else:
					alert_requested.emit(L10n.t("hud.attack_alert_pc"))
			elif sname == "Flare":
				session.record_alert(ev_tile)
				views.minimap.add_ping(ev_tile, Color(1.0, 0.88, 0.20), 6.0)
			elif sname in ["BuildingComplete", "UnitTrained", "MilitaryTrained", "AgeAdvance", "WonderStart", "ArtifactHeld"] and (ev_owner == null or int(ev_owner) == local_pid):
				session.record_alert(ev_tile)
		# Contextual unit move voices are played immediately on local command; avoid generic duplicate.
		if sname == "UnitMove":
			continue
		if sname == "Victory":
			var lp := session.local_player_dict()
			var won := not lp.is_empty() and (int(snap.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
			views.audio_mgr.play_sfx("Victory" if won else "Defeat")
			continue
		# Authentic AoE 1 spatial audio: local world sounds (chopping, mining, combat, splashes, deaths)
		# ONLY play when the event tile is inside the visible camera viewport! Global alerts/fanfares always play.
		if not GLOBAL_SFX_KEYS.has(sname):
			if ev_tile.x >= 0 and not _is_tile_in_camera_view(ev_tile, 3.0):
				continue
		elif in_replay and sname == "UnderAttack":
			continue
		views.audio_mgr.play_sfx(sname)
	if cur_turn != _last_seen_taunt_turn:
		_last_seen_taunt_turn = cur_turn
		for pair in snap.get("recent_taunts", []):
			if pair is Array and pair.size() >= 2:
				views.audio_mgr.play_taunt(int(pair[1]))
