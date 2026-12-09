extends Node2D

## Thin Godot 4 AoE 1 Client Coordinator (Zero Game Logic).
## Full RTS UX: Hover Tooltips, Idle Villager Finder (.), 15-Building Menu, Tech Research,
## Market Trading, Priest Heal/Convert, Building Repair, Rally Points, Wonder/Artifact Timers.

@onready var bridge: AoeGameBridge = $AoeGameBridge
@onready var camera: CameraController = $Camera2D
@onready var renderer: IsoRenderer = $IsoRenderer
@onready var audio_mgr: AudioManager = $AudioManager

@onready var hud_label: Label = $CanvasLayer/TopBar/HudLabel
@onready var idle_btn: Button = $CanvasLayer/TopBar/IdleBtn
@onready var theme_btn: Button = $CanvasLayer/TopBar/ThemeBtn
@onready var music_btn: Button = $CanvasLayer/TopBar/MusicBtn
@onready var objective_label: Label = $CanvasLayer/ObjectiveLabel
@onready var hover_panel: PanelContainer = $CanvasLayer/HoverTooltip
@onready var hover_label: Label = $CanvasLayer/HoverTooltip/HoverLabel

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
var _idle_cycle_idx: int = 0
var _build_page: int = 0  # 0 = Economy/Base, 1 = Military/Advanced
var _screenshot_path: String = ""
var _screenshot_frames: int = 0

const BUILD_ECON := [
	{"idx": 9, "fp": 2, "label": "Feld/Farm\n75H -> Nahrung [F]", "key": KEY_F},
	{"idx": 1, "fp": 2, "label": "Haus (+4 Bev)\n30H [Q]", "key": KEY_Q},
	{"idx": 2, "fp": 3, "label": "Kornspeicher\n120H [G]", "key": KEY_G},
	{"idx": 3, "fp": 3, "label": "Lagergrube\n120H [E]", "key": KEY_E},
	{"idx": 8, "fp": 3, "label": "Marktplatz\n150H Werkz. [M]", "key": KEY_M},
	{"idx": 14, "fp": 3, "label": "Regierungsz.\n175H Bronze", "key": 0},
	{"idx": 15, "fp": 4, "label": "Weltwunder\n1k H/G/S Eisen", "key": 0},
]

const BUILD_MIL := [
	{"idx": 4, "fp": 3, "label": "Kaserne\n125H [B]", "key": KEY_B},
	{"idx": 5, "fp": 3, "label": "Schießanlage\n150H Werkz. [R]", "key": KEY_R},
	{"idx": 6, "fp": 3, "label": "Stall\n150H Werkz. [T]", "key": KEY_T},
	{"idx": 7, "fp": 2, "label": "Wachturm\n150S Werkz. [W]", "key": KEY_W},
	{"idx": 10, "fp": 1, "label": "Steinmauer\n5S Werkz. [X]", "key": KEY_X},
	{"idx": 11, "fp": 3, "label": "Tempel (Priester)\n200H Bronze", "key": 0},
	{"idx": 12, "fp": 3, "label": "Akademie (Hoplit)\n200H Bronze", "key": 0},
	{"idx": 13, "fp": 3, "label": "Belagerungswerk.\n200H Bronze", "key": 0},
]


func _ready() -> void:
	renderer.bridge = bridge
	renderer.theme_loader = theme_loader
	renderer.camera = camera
	minimap.camera = camera
	hover_panel.visible = false
	objective_label.visible = false

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.substr("--screenshot=".length())

	_start_skirmish()


func _start_skirmish() -> void:
	banner_label.visible = false
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_cancel_build_ghost()
	bridge.start_local_sandbox(1, 4, 1997)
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
	var net_events := bridge.poll_network()
	for raw in net_events:
		_handle_net_event_json(raw)

	_sandbox_accum += delta
	if _sandbox_accum >= 0.1:
		_sandbox_accum = 0.0
		bridge.step_local_sandbox()

	if bridge.has_active_world():
		var snap := _fetch_snapshot()
		var fog := bridge.get_fog_of_war()
		if not snap.is_empty():
			renderer.update_state(snap, fog)
			minimap.update_minimap(snap, fog, delta)
			_update_hud(snap)
			_play_sim_events(snap)
			_update_build_ghost_hover()
			_update_hover_tooltip()
			_rebuild_action_panel(false)

	if not _screenshot_path.is_empty():
		_screenshot_frames += 1
		if _screenshot_frames == 10:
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

	# Count idle villagers for quick jump button
	var idle_vils := 0
	for u in snap.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == "Villager" and bool(u.get("is_idle", false)):
			idle_vils += 1
	idle_btn.text = "Frei: %d [.]" % idle_vils

	# Wonder / Artifact global countdown banner
	var obj_parts: Array[String] = []
	if snap.get("wonder_countdown_team") != null:
		obj_parts.append("WELTWUNDER-COUNTDOWN (Team %d): %ds" % [int(snap["wonder_countdown_team"]), int(snap.get("wonder_remaining_secs", 0))])
	for a in snap.get("artifacts", []):
		if a.get("controller_team") != null:
			obj_parts.append("ARTEFAKT gehalten von Team %d: %ds bis Sieg" % [int(a["controller_team"]), int(a.get("remaining_secs", 0))])
	objective_label.visible = not obj_parts.is_empty()
	if objective_label.visible:
		objective_label.text = "  |  ".join(obj_parts)

	for p in snap.get("players", []):
		if int(p["player_id"]) == local_pid:
			hud_label.text = "Nahrung: %d | Holz: %d | Gold: %d | Stein: %d | Bev: %d/%d | %s | Kills: %d | Pkt: %d" % [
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


func _update_hover_tooltip() -> void:
	if _latest_snapshot.is_empty() or renderer.build_ghost_kind >= 0:
		hover_panel.visible = false
		return
	var mouse_vp := get_viewport().get_mouse_position()
	var vp_h := get_viewport_rect().size.y
	if mouse_vp.y < 42.0 or mouse_vp.y > vp_h - 180.0 or mp_panel.visible:
		hover_panel.visible = false
		return

	var world_pos := get_global_mouse_position()
	var tip := _describe_entity_at(world_pos)
	if tip.is_empty():
		hover_panel.visible = false
	else:
		hover_label.text = tip
		hover_panel.position = mouse_vp + Vector2(18, 16)
		hover_panel.visible = true


func _describe_entity_at(world_pos: Vector2) -> String:
	var local_team := _local_player_team()
	# 1. Units
	for u in _latest_snapshot.get("units", []):
		var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= 24.0:
			var enemy := _player_team(int(u["owner"])) != local_team
			var suffix := " | Rechtsklick: Angreifen / Bekehren" if enemy else ""
			var carry := ""
			if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
				carry = " | Trägt %d %s" % [int(u["carry_amount"]), str(u["carrying"])]
			return "%s (HP %d/%d)%s%s" % [str(u["kind"]), int(u["hp"]), int(u["max_hp"]), carry, suffix]

	# 2. Resources (Berries, Gazelles, Elephants, Fish, Farms, Trees, Gold, Stone)
	var tile := IsoRenderer.iso_to_tile(world_pos)
	for r in _latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var rpos := IsoRenderer.tile_to_iso(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
		if rpos.distance_to(world_pos) <= 32.0 or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
			var sp := str(r.get("sprite", ""))
			var rem := int(r.get("remaining", 0))
			match sp:
				"ResourceBerryBush": return "Beerenstrauch (%d Nahrung) — Rechtsklick mit Dorfbewohner" % rem
				"ResourceGazelle": return "Wilde Gazelle (%d Nahrung — Jagd!) — Rechtsklick mit Dorfbewohner" % rem
				"ResourceElephant": return "Wilder Elefant (%d Nahrung — Großwild!) — Rechtsklick mit Dorfbewohner" % rem
				"ResourceFish": return "Küstenfisch (%d Nahrung — Angeln!) — Rechtsklick mit Dorfbewohner" % rem
				"ResourceFarmPlot": return "Weizenfeld (%d Nahrung) — Rechtsklick mit Dorfbewohner" % rem
				"ResourceTree": return "Wald / Baum (%d Holz) — Rechtsklick mit Dorfbewohner" % rem
				"ResourceGoldMine": return "Goldmine (%d Gold) — Rechtsklick mit Dorfbewohner" % rem
				"ResourceStoneMine": return "Steinbruch (%d Stein) — Rechtsklick mit Dorfbewohner" % rem
				_: return "%s (%d)" % [str(r["kind"]), rem]

	# 3. Artifacts
	for a in _latest_snapshot.get("artifacts", []):
		var at: Dictionary = a["tile"]
		var apos := IsoRenderer.tile_to_iso(float(at["x"]) + 0.5, float(at["y"]) + 0.5)
		if apos.distance_to(world_pos) <= 32.0:
			return "Antikes Artefakt — Halte Einheiten hier (%ds bis Artefakt-Sieg!)" % int(a.get("remaining_secs", 120))

	# 4. Buildings
	for b in _latest_snapshot.get("buildings", []):
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := IsoRenderer.tile_to_iso(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
		if bpos.distance_to(world_pos) <= fp * 22.0:
			var enemy := _player_team(int(b["owner"])) != local_team
			var hint := " | Rechtsklick: Angreifen" if enemy else (" | Rechtsklick mit Arbeiter: Reparieren" if int(b["hp"]) < int(b["max_hp"]) else "")
			return "%s (HP %d/%d)%s" % [str(b["kind"]), int(b["hp"]), int(b["max_hp"]), hint]

	return ""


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

		if renderer.build_ghost_kind >= 0:
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile := IsoRenderer.iso_to_tile(world_pos)
				if bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y):
					var builders := _selected_villager_ids()
					if not builders.is_empty():
						bridge.issue_construct_building(PackedInt32Array(builders), renderer.build_ghost_kind, tile.x, tile.y)
						audio_mgr.play_sfx("BuildHammer")
						# Keep wall placement active with Shift for rapid wall building!
						if not (renderer.build_ghost_kind == 10 and Input.is_key_pressed(KEY_SHIFT)):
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
		elif k.keycode == KEY_PERIOD:
			_select_next_idle_villager()
		elif k.keycode == KEY_S and not renderer.selected_unit_ids.is_empty():
			bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids))
		elif k.keycode == KEY_V:
			_train_at_selected_or_tc(0)
		elif k.keycode == KEY_U:
			_advance_age_at_tc()
		else:
			if not _selected_villager_ids().is_empty():
				for binfo in BUILD_ECON + BUILD_MIL:
					if int(binfo["key"]) != 0 and k.keycode == int(binfo["key"]):
						_begin_build_ghost(int(binfo["idx"]), int(binfo["fp"]))
						return


func _select_next_idle_villager() -> void:
	var local_pid := bridge.get_local_player_id()
	var idles: Array[Dictionary] = []
	for u in _latest_snapshot.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == "Villager" and bool(u.get("is_idle", false)):
			idles.append(u)
	if idles.is_empty():
		return
	_idle_cycle_idx = _idle_cycle_idx % idles.size()
	var pick := idles[_idle_cycle_idx]
	_idle_cycle_idx += 1
	renderer.selected_unit_ids = [int(pick["id"])]
	renderer.selected_building_id = -1
	camera.position = IsoRenderer.tile_to_iso(float(pick["pos_x_milli"]) / 1000.0, float(pick["pos_y_milli"]) / 1000.0)
	audio_mgr.play_sfx("UnitSelect")
	_rebuild_action_panel(true)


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
	var tile := IsoRenderer.iso_to_tile(world_pos)

	# 0. Selected Building + Right-Click -> Set Rally Point!
	if renderer.selected_unit_ids.is_empty() and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		audio_mgr.play_sfx("UnitMove")
		return

	if renderer.selected_unit_ids.is_empty():
		return

	var local_team := _local_player_team()
	var packed := PackedInt32Array(renderer.selected_unit_ids)
	var priests := _selected_priest_ids()
	var vils := _selected_villager_ids()

	# 1. Right-click a unit (Priest heals allies / converts enemies; others attack enemies)
	for u in _latest_snapshot.get("units", []):
		var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= 28.0:
			var is_enemy := _player_team(int(u["owner"])) != local_team
			if not priests.is_empty():
				bridge.issue_heal_or_convert(PackedInt32Array(priests), int(u["id"]))
				audio_mgr.play_sfx("PriestConvert" if is_enemy else "PriestHeal")
				return
			if is_enemy:
				bridge.issue_attack_target(packed, int(u["id"]))
				audio_mgr.play_sfx("AttackHit")
				return

	# 2. Right-click a building (Enemy -> Attack; Damaged friendly -> Villagers Repair!)
	for b in _latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm":
			continue
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := IsoRenderer.tile_to_iso(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
		if bpos.distance_to(world_pos) <= fp * 24.0:
			var is_enemy := _player_team(int(b["owner"])) != local_team
			if is_enemy:
				bridge.issue_attack_target(packed, int(b["id"]))
				audio_mgr.play_sfx("AttackHit")
				return
			elif not vils.is_empty() and int(b["hp"]) < int(b["max_hp"]):
				bridge.issue_repair_building(PackedInt32Array(vils), int(b["id"]))
				audio_mgr.play_sfx("BuildHammer")
				return

	# 3. Right-click a resource (Berries, Gazelle, Elephant, Fish, Farm, Tree, Gold, Stone)
	if not vils.is_empty():
		var best_rid := -1
		var best_dist := 44.0
		for r in _latest_snapshot.get("resources", []):
			var rt: Dictionary = r["tile"]
			var rpos := IsoRenderer.tile_to_iso(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
			var d := rpos.distance_to(world_pos)
			if d < best_dist:
				best_dist = d
				best_rid = int(r["id"])
		if best_rid >= 0:
			bridge.issue_gather_resource(PackedInt32Array(vils), best_rid)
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


func _selected_priest_ids() -> Array[int]:
	var out: Array[int] = []
	for u in _latest_snapshot.get("units", []):
		if renderer.selected_unit_ids.has(int(u["id"])) and str(u["kind"]) == "Priest":
			out.append(int(u["id"]))
	return out


func _local_player_dict() -> Dictionary:
	var pid := bridge.get_local_player_id()
	for p in _latest_snapshot.get("players", []):
		if int(p["player_id"]) == pid:
			return p
	return {}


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
	hint_label.text = "Bauplatz wählen: Linksklick baut | Rechtsklick/ESC bricht ab | Shift+Klick für Mauern"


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
	var me := _local_player_dict()
	var my_techs: Array = me.get("techs", [])

	if not renderer.selected_unit_ids.is_empty():
		if not _selected_villager_ids().is_empty():
			ctx = "villager:%d:p%d" % [renderer.selected_unit_ids.size(), _build_page]
		elif not _selected_priest_ids().is_empty():
			ctx = "priest:%d" % renderer.selected_unit_ids.size()
		else:
			ctx = "military:%d" % renderer.selected_unit_ids.size()
	elif renderer.selected_building_id >= 0:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["id"]) == renderer.selected_building_id:
				selected_b = b
				ctx = "building:%s:%d:t%d" % [str(b["kind"]), int(b.get("build_percent", 100)), my_techs.size()]
				break

	if not force and ctx == _last_action_context:
		return
	_last_action_context = ctx

	for child in action_grid.get_children():
		child.queue_free()

	if ctx.begins_with("villager:"):
		selection_label.text = "Dorfbewohner (%d) — %s" % [renderer.selected_unit_ids.size(), "Wirtschaft & Felder" if _build_page == 0 else "Militär & Verteidigung"]
		hint_label.text = "Nahrung: Beeren, Gazellen/Elefanten jagen, Küstenfisch angeln oder Felder bauen!"
		_add_action_button(">> Militär-Bauten" if _build_page == 0 else "<< Wirtschaft/Felder", func() -> void:
			_build_page = 1 - _build_page
			_rebuild_action_panel(true)
		)
		var menu := BUILD_ECON if _build_page == 0 else BUILD_MIL
		for binfo in menu:
			var idx: int = int(binfo["idx"])
			var fp: int = int(binfo["fp"])
			_add_action_button(str(binfo["label"]), func() -> void: _begin_build_ghost(idx, fp))
	elif ctx.begins_with("priest:"):
		selection_label.text = "Priester (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Rechtsklick auf eigene Einheit = Heilen | Rechtsklick auf Feind = Bekehren (Wololo!)"
		_add_action_button("Stopp [S]", func() -> void: bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids)))
	elif ctx.begins_with("military:"):
		selection_label.text = "Militär (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Rechtsklick: Bewegen/Erkunden oder Feind angreifen | Auto-Verteidigung aktiv"
		_add_action_button("Stopp [S]", func() -> void: bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids)))
	elif ctx.begins_with("building:") and not selected_b.is_empty():
		var bkind := str(selected_b["kind"])
		var bid := int(selected_b["id"])
		var bpct := int(selected_b.get("build_percent", 100))
		selection_label.text = "%s (HP %d/%d | Bau %d%% | Queue %d)" % [
			bkind, int(selected_b["hp"]), int(selected_b["max_hp"]), bpct, int(selected_b.get("queue_len", 0))
		]
		if bpct < 100:
			hint_label.text = "Im Bau – weitere Dorfbewohner beschleunigen den Bau."
			return
		hint_label.text = "Rechtsklick auf Karte setzt Sammelpunkt für neue Einheiten."
		match bkind:
			"TownCenter":
				_add_action_button("Dorfbewohner\n50N [V]", func() -> void: bridge.issue_train_unit(bid, 0))
				_add_action_button("Zeitalter +\n500N / 800N [U]", func() -> void: bridge.issue_advance_age(bid))
			"Barracks":
				_add_action_button("Keulenträger\n50N", func() -> void: bridge.issue_train_unit(bid, 1))
				_add_action_button("Axtkämpfer\n50N (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 2))
				_add_action_button("Steinschleuderer\n30N 30H (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 7))
				_add_action_button("Schwertkämpfer\n35N 15G (Bronze)", func() -> void: bridge.issue_train_unit(bid, 5))
			"ArcheryRange":
				_add_action_button("Bogenschütze\n40N 20H (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 3))
			"Stable":
				_add_action_button("Späher (Pferd)\n80N (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 4))
				_add_action_button("Kavallerie\n70N 80G (Bronze)", func() -> void: bridge.issue_train_unit(bid, 6))
			"Academy":
				_add_action_button("Hoplit (Phalanx)\n35N 30G (Anti-Kav)", func() -> void: bridge.issue_train_unit(bid, 8))
			"Temple":
				_add_action_button("Priester\n125G (Heilen/Wololo)", func() -> void: bridge.issue_train_unit(bid, 9))
				_add_tech_button(bid, 11, "Medicine", "Medizin (2x Heil)\n150G", my_techs)
			"SiegeWorkshop":
				_add_action_button("Katapult (Splash)\n180H 80G", func() -> void: bridge.issue_train_unit(bid, 10))
				_add_action_button("Ballista (Bolzen)\n150H 80G", func() -> void: bridge.issue_train_unit(bid, 11))
			"StoragePit":
				_add_tech_button(bid, 3, "HuntingDogs", "Jagdhunde (+35%)\n75N", my_techs)
				_add_tech_button(bid, 0, "Toolworking", "Werkzeuge (+2 Ang)\n120N Werkz.", my_techs)
				_add_tech_button(bid, 1, "LeatherArmor", "Lederrüst. (+2 Rüst)\n100N Werkz.", my_techs)
				_add_tech_button(bid, 2, "BronzeShield", "Bronzeschild (+2)\n150N 80G Bronze", my_techs)
			"Market":
				hint_label.text = "Marktplatz: Rohstoffe handeln & Wirtschafts-Technologien erforschen."
				_add_action_button("Verk. 100H\n-> +75 Gold", func() -> void: bridge.issue_market_trade(1, 2, 100))
				_add_action_button("Verk. 100N\n-> +75 Gold", func() -> void: bridge.issue_market_trade(0, 2, 100))
				_add_action_button("Kaufe 100N\n(-125 Gold)", func() -> void: bridge.issue_market_trade(2, 0, 100))
				_add_action_button("Kaufe 100H\n(-125 Gold)", func() -> void: bridge.issue_market_trade(2, 1, 100))
				_add_tech_button(bid, 4, "Woodworking", "Holzfällerei (+25%)\n120N 75H", my_techs)
				_add_tech_button(bid, 5, "Domestication", "Felder +125 Nahr.\n200N 50H", my_techs)
				_add_tech_button(bid, 6, "GoldMining", "Goldabbau (+25%)\n120N 100H", my_techs)
				_add_tech_button(bid, 7, "StoneMining", "Steinabbau (+25%)\n120N 100H", my_techs)
			"Granary":
				_add_tech_button(bid, 8, "GuardTower", "Wachturm-Upgrade\n200N 100S Bronze", my_techs)
				_add_tech_button(bid, 9, "MediumWall", "Mauer-Upgrade\n180N 100S Bronze", my_techs)
			"GovernmentCenter":
				_add_tech_button(bid, 10, "Architecture", "Architektur (+25% HP)\n150N 175H Bronze", my_techs)
			"WatchTower":
				hint_label.text = "Wachturm: Verteidigt automatisch gegen feindliche Einheiten in Reichweite."
			"Wonder":
				hint_label.text = "Weltwunder! Verteidige es bis zum Ablauf des Countdowns für den Sieg!"
			_:
				hint_label.text = "Wirtschafts-/Verteidigungsgebäude."
	else:
		selection_label.text = "Nichts ausgewählt  |  [.] Freier Arbeiter  |  [H] Basis  |  [Mausrad] Zoom"
		hint_label.text = "Tipp: Wähle Dorfbewohner zum Sammeln (Beeren, Gazellen, Fisch, Holz) & Bauen (Feld [F], Haus [Q], Kaserne [B])."


func _add_tech_button(bid: int, tech_idx: int, tech_name: String, label: String, researched: Array) -> void:
	var done := researched.has(tech_name)
	var btn := Button.new()
	btn.text = ("[OK] " + label.split("\n")[0]) if done else label
	btn.disabled = done
	btn.custom_minimum_size = Vector2(142, 38)
	btn.pressed.connect(func() -> void:
		bridge.issue_research_tech(bid, tech_idx)
		audio_mgr.play_sfx("UnitSelect")
	)
	action_grid.add_child(btn)


func _add_action_button(label: String, callback: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(142, 38)
	btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UnitSelect")
		callback.call()
	)
	action_grid.add_child(btn)


# --- Top Bar & Multiplayer Callbacks ---

func _on_idle_pressed() -> void:
	_select_next_idle_villager()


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
