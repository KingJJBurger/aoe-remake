extends Node2D

## Thin Godot 4 RTS Client Coordinator (Zero Game Logic).
## Wires AoeGameBridge (Rust GDExtension) -> IsoRenderer, Minimap, AudioManager, CameraController,
## Context-Sensitive Build/Train/Age Command Panel, and Multiplayer Lobby UI.

@onready var bridge: AoeGameBridge = $AoeGameBridge
@onready var camera: CameraController = $Camera2D
@onready var renderer: IsoRenderer = $IsoRenderer
@onready var audio_mgr: AudioManager = $AudioManager

@onready var hud_label: Label = $CanvasLayer/TopBar/HudLabel
@onready var theme_btn: Button = $CanvasLayer/TopBar/ThemeBtn
@onready var music_btn: Button = $CanvasLayer/TopBar/MusicBtn
@onready var selection_label: Label = $CanvasLayer/BottomBar/HBox/LeftInfo/SelectionLabel
@onready var hint_label: Label = $CanvasLayer/BottomBar/HBox/LeftInfo/HintLabel
@onready var action_grid: GridContainer = $CanvasLayer/BottomBar/HBox/ActionGrid
@onready var minimap: Minimap = $CanvasLayer/BottomBar/HBox/Minimap

@onready var status_label: Label = $CanvasLayer/MpPanel/VBox/StatusLabel
@onready var server_input: LineEdit = $CanvasLayer/MpPanel/VBox/ServerUrl
@onready var user_input: LineEdit = $CanvasLayer/MpPanel/VBox/Username
@onready var pass_input: LineEdit = $CanvasLayer/MpPanel/VBox/Password
@onready var lobby_list: ItemList = $CanvasLayer/MpPanel/VBox/LobbyList
@onready var mp_panel: PanelContainer = $CanvasLayer/MpPanel
@onready var banner_label: Label = $CanvasLayer/BannerLabel

var theme_loader := ThemeLoader.new()
var _sandbox_accum: float = 0.0
var _latest_snapshot: Dictionary = {}
var _drag_start_world: Vector2 = Vector2.ZERO
var _dragging_select: bool = false
var _known_lobbies: Array = []
var _last_action_context: String = ""
var _last_seen_turn: int = -1
var _screenshot_path: String = ""
var _screenshot_frames: int = 0

# Building catalog for UI buttons (costs/ages enforced authoritatively by Rust aoe-sim)
const BUILD_MENU := [
	{"idx": 1, "fp": 2, "label": "Haus\n30W [Q]", "key": KEY_Q},
	{"idx": 4, "fp": 3, "label": "Kaserne\n125W [B]", "key": KEY_B},
	{"idx": 5, "fp": 3, "label": "Schießanl.\n150W Tool [R]", "key": KEY_R},
	{"idx": 6, "fp": 3, "label": "Stall\n150W Tool [T]", "key": KEY_T},
	{"idx": 2, "fp": 3, "label": "Kornspeicher\n120W [G]", "key": KEY_G},
	{"idx": 3, "fp": 3, "label": "Lagergrube\n120W [E]", "key": KEY_E},
	{"idx": 7, "fp": 2, "label": "Wachturm\n150S Tool [W]", "key": KEY_W},
]


func _ready() -> void:
	renderer.bridge = bridge
	renderer.theme_loader = theme_loader
	renderer.camera = camera
	minimap.camera = camera

	# Boot directly into a Singleplayer Skirmish (Player vs 3 AI Empires, Fog of War ON!)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.substr("--screenshot=".length())
	_start_skirmish()


func _start_skirmish() -> void:
	banner_label.visible = false
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_cancel_build_ghost()
	bridge.start_local_sandbox(1, 4, 1997) # Small 96x96 map, 4 empires -> faster exploration & battles!
	_sync_map_from_bridge()
	_center_camera_on_player_base()
	_rebuild_action_panel(true)


func _sync_map_from_bridge() -> void:
	var w := bridge.get_map_width()
	var h := bridge.get_map_height()
	var tiles := bridge.get_map_tiles()
	renderer.set_map_data(w, h, tiles)
	minimap.set_map(w, h, tiles)


func _center_camera_on_player_base() -> void:
	var snap := _fetch_snapshot()
	var local_pid := bridge.get_local_player_id()
	for b in snap.get("buildings", []):
		if int(b["owner"]) == local_pid:
			var t: Dictionary = b["tile"]
			camera.position = IsoRenderer.tile_to_iso(float(t["x"]) + 1.5, float(t["y"]) + 1.5)
			return


func _process(delta: float) -> void:
	# 1. Poll Rust network client (non-blocking)
	var net_events := bridge.poll_network()
	for raw in net_events:
		_handle_net_event_json(raw)

	# 2. Step offline singleplayer skirmish at 10 turns/sec when not in multiplayer
	_sandbox_accum += delta
	if _sandbox_accum >= 0.1:
		_sandbox_accum = 0.0
		bridge.step_local_sandbox()

	# 3. Refresh read-only Fog-of-War-filtered render snapshot + audio events
	if bridge.has_active_world():
		var snap := _fetch_snapshot()
		var fog := bridge.get_fog_of_war()
		if not snap.is_empty():
			renderer.update_state(snap, fog)
			minimap.update_minimap(snap, fog, delta)
			_update_hud(snap)
			_play_sim_events(snap)
			_update_build_ghost_hover()
			_rebuild_action_panel(false)

	if not _screenshot_path.is_empty():
		_screenshot_frames += 1
		if _screenshot_frames == 10:
			# Select own villagers so the Build Command Bar is visible in QA screenshot too
			var vils: Array[int] = []
			for u in _latest_snapshot.get("units", []):
				if int(u["owner"]) == bridge.get_local_player_id():
					vils.append(int(u["id"]))
			renderer.selected_unit_ids = vils
			_rebuild_action_panel(true)
		elif _screenshot_frames >= 16:
			var img := get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(_screenshot_path)
			get_tree().quit()


func _fetch_snapshot() -> Dictionary:
	var raw := bridge.get_render_snapshot_json()
	if raw.is_empty():
		return {}
	var parsed = JSON.parse_string(raw)
	if parsed is Dictionary:
		_latest_snapshot = parsed
		return parsed
	return {}


func _play_sim_events(snap: Dictionary) -> void:
	var cur_turn := int(snap.get("turn", 0))
	if cur_turn == _last_seen_turn:
		return
	_last_seen_turn = cur_turn
	for ev in snap.get("events", []):
		audio_mgr.play_sfx(str(ev.get("sound", "")))


func _update_hud(snap: Dictionary) -> void:
	var local_pid := bridge.get_local_player_id()
	for p in snap.get("players", []):
		if int(p["player_id"]) == local_pid:
			hud_label.text = "Nahrung: %d  |  Holz: %d  |  Gold: %d  |  Stein: %d  |  Bev: %d/%d  |  Zeitalter: %s  |  Kills: %d  |  Punkte: %d" % [
				int(p["food"]),
				int(p["wood"]),
				int(p["gold"]),
				int(p["stone"]),
				int(p["pop_current"]),
				int(p["pop_capacity"]),
				_age_label(str(p["age"])),
				int(p.get("units_killed", 0)),
				int(p.get("score", 0)),
			]
			if bool(snap.get("finished", false)):
				banner_label.visible = true
				var won := (int(snap.get("winner_team", -1)) == int(p["team"])) and not bool(p["defeated"])
				banner_label.text = "SIEG! Dein Imperium herrscht! (Punkte: %d)" % int(p["score"]) if won else "NIEDERLAGE! Klicke 'Neues Spiel' für eine Revanche."
			return


func _age_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Steinzeit"
		"Tool": return "Werkzeugzeit"
		"Bronze": return "Bronzezeit"
		"Iron": return "Eisenzeit"
		_: return age_str


func _update_build_ghost_hover() -> void:
	if renderer.build_ghost_kind < 0:
		return
	var tile := IsoRenderer.iso_to_tile(get_global_mouse_position())
	renderer.build_ghost_tile = tile
	renderer.build_ghost_valid = bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y)


func _unhandled_input(event: InputEvent) -> void:
	if not bridge.has_active_world():
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var world_pos := get_global_mouse_position()

		# Ghost building placement mode
		if renderer.build_ghost_kind >= 0:
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile := IsoRenderer.iso_to_tile(world_pos)
				if bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y):
					var builders := _selected_villager_ids()
					if not builders.is_empty():
						bridge.issue_construct_building(PackedInt32Array(builders), renderer.build_ghost_kind, tile.x, tile.y)
						audio_mgr.play_sfx("BuildHammer")
						_cancel_build_ghost()
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				_cancel_build_ghost()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging_select = true
				_drag_start_world = world_pos
				renderer.drag_box_active = true
				renderer.drag_box_rect = Rect2(world_pos, Vector2.ZERO)
			elif _dragging_select:
				_dragging_select = false
				renderer.drag_box_active = false
				_select_in_rect(Rect2(_drag_start_world, world_pos - _drag_start_world).abs())
				_rebuild_action_panel(true)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_issue_right_click_command(world_pos)
	elif event is InputEventMouseMotion and _dragging_select:
		var cur := get_global_mouse_position()
		renderer.drag_box_rect = Rect2(_drag_start_world, cur - _drag_start_world).abs()
	elif event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_ESCAPE:
			_cancel_build_ghost()
		elif k.keycode == KEY_TAB:
			mp_panel.visible = not mp_panel.visible
		elif k.keycode == KEY_H:
			_center_camera_on_player_base()
		elif k.keycode == KEY_S and not renderer.selected_unit_ids.is_empty():
			bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids))
		elif k.keycode == KEY_V:
			_train_at_selected_or_tc(0)
		elif k.keycode == KEY_U:
			_advance_age_at_tc()
		else:
			# Hotkeys for building placement when villagers selected
			if not _selected_villager_ids().is_empty():
				for binfo in BUILD_MENU:
					if k.keycode == binfo["key"]:
						_begin_build_ghost(int(binfo["idx"]), int(binfo["fp"]))
						return


func _select_in_rect(rect: Rect2) -> void:
	var local_pid := bridge.get_local_player_id()
	var picked: Array[int] = []
	var click_mode := rect.size.length() < 10.0

	for u in _latest_snapshot.get("units", []):
		if int(u["owner"]) != local_pid:
			continue
		var p := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if click_mode:
			if p.distance_to(rect.position) <= 28.0:
				picked.append(int(u["id"]))
				break
		elif rect.has_point(p):
			picked.append(int(u["id"]))

	if not picked.is_empty():
		renderer.selected_unit_ids = picked
		renderer.selected_building_id = -1
		audio_mgr.play_sfx("UnitSelect")
		return

	# If clicking (not dragging), allow selecting own buildings!
	if click_mode:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["owner"]) != local_pid:
				continue
			var t: Dictionary = b["tile"]
			var fp := float(b.get("footprint", 2))
			var center := IsoRenderer.tile_to_iso(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
			if center.distance_to(rect.position) <= fp * 24.0:
				renderer.selected_unit_ids = []
				renderer.selected_building_id = int(b["id"])
				audio_mgr.play_sfx("UnitSelect")
				return

	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1


func _issue_right_click_command(world_pos: Vector2) -> void:
	if renderer.selected_unit_ids.is_empty():
		return
	var local_pid := bridge.get_local_player_id()
	var local_team := _local_player_team()
	var packed := PackedInt32Array(renderer.selected_unit_ids)

	# 1. Check if right-clicked an enemy unit -> Attack!
	for u in _latest_snapshot.get("units", []):
		if _player_team(int(u["owner"])) == local_team:
			continue
		var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= 28.0:
			bridge.issue_attack_target(packed, int(u["id"]))
			audio_mgr.play_sfx("AttackHit")
			return

	# 2. Check if right-clicked an enemy building -> Attack!
	for b in _latest_snapshot.get("buildings", []):
		if _player_team(int(b["owner"])) == local_team:
			continue
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := IsoRenderer.tile_to_iso(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
		if bpos.distance_to(world_pos) <= fp * 24.0:
			bridge.issue_attack_target(packed, int(b["id"]))
			audio_mgr.play_sfx("AttackHit")
			return

	# 3. Check if right-clicked a resource node (villagers gather!)
	var tile := IsoRenderer.iso_to_tile(world_pos)
	if not _selected_villager_ids().is_empty():
		for r in _latest_snapshot.get("resources", []):
			var rt: Dictionary = r["tile"]
			if abs(int(rt["x"]) - tile.x) <= 1 and abs(int(rt["y"]) - tile.y) <= 1:
				bridge.issue_gather_resource(packed, int(r["id"]))
				audio_mgr.play_sfx("UnitMove")
				return

	# 4. Otherwise Move / Explore into Fog of War!
	bridge.issue_move_units(packed, tile.x, tile.y)


func _selected_villager_ids() -> Array[int]:
	var out: Array[int] = []
	for u in _latest_snapshot.get("units", []):
		if renderer.selected_unit_ids.has(int(u["id"])) and str(u["kind"]) == "Villager":
			out.append(int(u["id"]))
	return out


func _local_player_team() -> int:
	return _player_team(bridge.get_local_player_id())


func _player_team(pid: int) -> int:
	for p in _latest_snapshot.get("players", []):
		if int(p["player_id"]) == pid:
			return int(p["team"])
	return -1


func _begin_build_ghost(kind_idx: int, footprint: int) -> void:
	renderer.build_ghost_kind = kind_idx
	renderer.build_ghost_footprint = footprint
	hint_label.text = "Bauplatz wählen: Linksklick platziert Gebäude, Rechtsklick / ESC bricht ab."


func _cancel_build_ghost() -> void:
	renderer.build_ghost_kind = -1


func _train_at_selected_or_tc(unit_kind_idx: int) -> void:
	if renderer.selected_building_id >= 0:
		bridge.issue_train_unit(renderer.selected_building_id, unit_kind_idx)
		audio_mgr.play_sfx("UnitSelect")
		return
	var local_pid := bridge.get_local_player_id()
	for b in _latest_snapshot.get("buildings", []):
		if int(b["owner"]) == local_pid and str(b["kind"]) == "TownCenter":
			bridge.issue_train_unit(int(b["id"]), unit_kind_idx)
			audio_mgr.play_sfx("UnitSelect")
			return


func _advance_age_at_tc() -> void:
	var local_pid := bridge.get_local_player_id()
	for b in _latest_snapshot.get("buildings", []):
		if int(b["owner"]) == local_pid and str(b["kind"]) == "TownCenter":
			bridge.issue_advance_age(int(b["id"]))
			return


func _rebuild_action_panel(force: bool) -> void:
	var ctx := "none"
	var selected_b: Dictionary = {}
	if not renderer.selected_unit_ids.is_empty():
		var vils := _selected_villager_ids()
		if not vils.is_empty():
			ctx = "villager:%d" % renderer.selected_unit_ids.size()
		else:
			ctx = "military:%d" % renderer.selected_unit_ids.size()
	elif renderer.selected_building_id >= 0:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["id"]) == renderer.selected_building_id:
				selected_b = b
				ctx = "building:%s:%d" % [str(b["kind"]), int(b.get("build_percent", 100))]
				break

	if not force and ctx == _last_action_context:
		return
	_last_action_context = ctx

	for child in action_grid.get_children():
		child.queue_free()

	if ctx.begins_with("villager:"):
		selection_label.text = "Auswahl: %d Dorfbewohner (Bauen & Sammeln)" % renderer.selected_unit_ids.size()
		hint_label.text = "Rechtsklick auf Bäume/Beeren/Gold/Stein zum Sammeln – oder Gebäude bauen:"
		for binfo in BUILD_MENU:
			var btn := Button.new()
			btn.text = binfo["label"]
			btn.custom_minimum_size = Vector2(118, 46)
			var idx: int = int(binfo["idx"])
			var fp: int = int(binfo["fp"])
			btn.pressed.connect(func() -> void: _begin_build_ghost(idx, fp))
			action_grid.add_child(btn)
	elif ctx.begins_with("military:"):
		selection_label.text = "Auswahl: %d Militäreinheit(en)" % renderer.selected_unit_ids.size()
		hint_label.text = "Rechtsklick auf Karte = Erkunden/Bewegen | Rechtsklick auf Feind = Angriff | Auto-Verteidigung aktiv"
		_add_action_button("Stopp [S]", func() -> void: bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids)))
	elif ctx.begins_with("building:") and not selected_b.is_empty():
		var bkind := str(selected_b["kind"])
		var bid := int(selected_b["id"])
		var bpct := int(selected_b.get("build_percent", 100))
		selection_label.text = "Gebäude: %s (HP %d/%d | Bau: %d%% | Warteschlange: %d)" % [
			bkind, int(selected_b["hp"]), int(selected_b["max_hp"]), bpct, int(selected_b.get("queue_len", 0))
		]
		if bpct < 100:
			hint_label.text = "Im Bau – schicke weitere Dorfbewohner zum schnelleren Fertigstellen."
			return
		match bkind:
			"TownCenter":
				hint_label.text = "Dorfzentrum: Dorfbewohner ausbilden oder ins nächste Zeitalter aufsteigen."
				_add_action_button("Dorfbewohner\n50N [V]", func() -> void: bridge.issue_train_unit(bid, 0))
				_add_action_button("Zeitalter +\n500N / 800N [U]", func() -> void: bridge.issue_advance_age(bid))
			"Barracks":
				hint_label.text = "Kaserne: Infanterie für Erkundung & Nahkampf ausbilden."
				_add_action_button("Keulenträger\n50N", func() -> void: bridge.issue_train_unit(bid, 1))
				_add_action_button("Axtkämpfer\n50N (Werkzeug)", func() -> void: bridge.issue_train_unit(bid, 2))
				_add_action_button("Schwertkämpfer\n35N 15G (Bronze)", func() -> void: bridge.issue_train_unit(bid, 5))
			"ArcheryRange":
				hint_label.text = "Schießanlage: Fernkämpfer mit fliegenden Pfeilen ausbilden."
				_add_action_button("Bogenschütze\n40N 20H (Werkzeug)", func() -> void: bridge.issue_train_unit(bid, 3))
			"Stable":
				hint_label.text = "Stall: Schnelle Späher & gepanzerte Kavallerie ausbilden."
				_add_action_button("Späher (Pferd)\n100N (Werkzeug)", func() -> void: bridge.issue_train_unit(bid, 4))
				_add_action_button("Kavallerie\n70N 80G (Bronze)", func() -> void: bridge.issue_train_unit(bid, 6))
			"WatchTower":
				hint_label.text = "Wachturm: Feuert automatisch Pfeile auf feindliche Einheiten in Sichtweite!"
			_:
				hint_label.text = "Wirtschaftsgebäude – sichert Bevölkerungskapazität & Ressourcen-Abgabe."
	else:
		selection_label.text = "Kein Objekt ausgewählt (H = Zur Basis | Mausrad = Zoom | Minimap-Klick = Springen)"
		hint_label.text = "Tipp: Wähle Dorfbewohner (Linksklick/Box) zum Bauen (Haus, Kaserne, Turm) oder klicke dein Dorfzentrum an!"


func _add_action_button(label: String, callback: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(148, 46)
	btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UnitSelect")
		callback.call()
	)
	action_grid.add_child(btn)


# --- Top Bar & Multiplayer Callbacks ---

func _on_theme_pressed() -> void:
	var active := theme_loader.toggle_theme()
	theme_btn.text = "Theme: HQ Art" if active == ThemeLoader.THEME_HQ else "Theme: Classic Pixel"
	audio_mgr.play_sfx("UnitSelect")


func _on_music_pressed() -> void:
	var on := audio_mgr.toggle_music()
	music_btn.text = "Musik: AN" if on else "Musik: AUS"


func _on_new_skirmish_pressed() -> void:
	_start_skirmish()


func _on_connect_pressed() -> void:
	status_label.text = "Verbinde mit %s..." % server_input.text
	bridge.connect_server(server_input.text)


func _on_register_pressed() -> void:
	bridge.register_user(user_input.text, pass_input.text)


func _on_login_pressed() -> void:
	bridge.login_user(user_input.text, pass_input.text)


func _on_refresh_lobbies_pressed() -> void:
	bridge.request_lobbies()


func _on_create_lobby_pressed() -> void:
	bridge.create_lobby("LAN XL 8P Match", 6, 8, 100)


func _on_join_lobby_pressed() -> void:
	var sel := lobby_list.get_selected_items()
	if sel.size() > 0 and sel[0] < _known_lobbies.size():
		bridge.join_lobby(str(_known_lobbies[sel[0]]["lobby_id"]))


func _on_start_match_pressed() -> void:
	bridge.set_ready(true)
	bridge.start_match()


func _on_toggle_mp_pressed() -> void:
	mp_panel.visible = not mp_panel.visible


func _handle_net_event_json(raw: String) -> void:
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	if parsed.has("event"):
		status_label.text = "Net: %s %s" % [str(parsed["event"]), str(parsed.get("reason", ""))]
	elif parsed.has("AuthOk"):
		var prof: Dictionary = parsed["AuthOk"]["profile"]
		status_label.text = "Eingeloggt als %s (S:%d / N:%d)" % [str(prof["username"]), int(prof["wins"]), int(prof["losses"])]
		bridge.request_lobbies()
	elif parsed.has("LobbyList"):
		_known_lobbies = parsed["LobbyList"]
		lobby_list.clear()
		for l in _known_lobbies:
			lobby_list.add_item("%s (%d/%d) [%s]" % [str(l["name"]), int(l["current_players"]), int(l["max_players"]), str(l["map_size"])])
	elif parsed.has("LobbyUpdated"):
		var l: Dictionary = parsed["LobbyUpdated"]
		status_label.text = "Lobby %s: %d/%d Spieler" % [str(l["lobby_id"]), l["slots"].size(), int(l["config"]["max_players"])]
	elif parsed.has("MatchStarted"):
		mp_panel.visible = false
		banner_label.visible = false
		_sync_map_from_bridge()
		_center_camera_on_player_base()
		status_label.text = "Multiplayer-Match aktiv!"
	elif parsed.has("Error"):
		status_label.text = "Fehler: %s" % str(parsed["Error"]["message"])
