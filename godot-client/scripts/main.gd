extends Node2D

## Thin Godot 4 AoE 1 Client Coordinator (Zero Game Logic).
## Full Original AoE 1 + Rise of Rome UX:
## - Complete Skirmish & Lobby Setup Dialog (Age, AI Difficulty, 7 Map Types, 7 Map Sizes,
##   16 Civilizations + Bonuses, Resources/Deathmatch, Victory Rules, Reveal Map, Speed, Pop Limit, Teams)
## - 0 A.D. Ancient (default) / HQ Art / Classic Pixel live theme switching + 0 A.D. CC-BY-SA audio
## - 17 Buildings (incl. Dock), 22 Units (Land + Naval), 27 Technologies, Tech Tree & Diplomacy/Tribute UI
## - Control Groups (Ctrl+1..9), Attack-Move (A), Patrol (P), Unit Stances, Delete (Del), Pause (F3)

@onready var bridge: AoeGameBridge = $AoeGameBridge
@onready var camera: CameraController = $Camera2D
@onready var renderer: IsoRenderer = $IsoRenderer
@onready var audio_mgr: AudioManager = $AudioManager
@onready var canvas_layer: CanvasLayer = $CanvasLayer

@onready var hud_label: Label = $CanvasLayer/TopBar/HudLabel
@onready var idle_btn: Button = $CanvasLayer/TopBar/IdleBtn
@onready var speed_btn: Button = $CanvasLayer/TopBar/SpeedBtn
@onready var pause_btn: Button = $CanvasLayer/TopBar/PauseBtn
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
var _build_page: int = 0
var _paused: bool = false
var _speed_idx: int = 1  # 0=Slow(1.0x), 1=Normal(1.5x), 2=Fast(2.0x)
var _command_mode: String = ""  # "", "attack_move", "patrol", "unload"
var _control_groups: Dictionary = {}  # key 1..9 -> Array[int]
var _civ_catalog: Array = []
var _screenshot_path: String = ""
var _screenshot_frames: int = 0
var _screenshot_open_setup: bool = false

# Dynamic Setup / Diplomacy / TechTree Panels
var _setup_panel: PanelContainer
var _setup_opts: Dictionary = {}
var _setup_civ_bonus_lbl: Label
var _setup_seed_input: LineEdit
var _diplo_panel: PanelContainer
var _diplo_list_vbox: VBoxContainer
var _tech_panel: PanelContainer
var _tech_scroll_label: RichTextLabel

var _current_setup: Dictionary = {
	"map_size": 1,
	"map_type": 0,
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
}

const BUILD_ECON := [
	{"idx": 9, "fp": 2, "label": "Feld/Farm\n75H -> Nahrung [F]", "key": KEY_F},
	{"idx": 1, "fp": 2, "label": "Haus (+4 Bev)\n30H [Q]", "key": KEY_Q},
	{"idx": 2, "fp": 3, "label": "Kornspeicher\n120H [G]", "key": KEY_G},
	{"idx": 3, "fp": 3, "label": "Lagergrube\n120H [E]", "key": KEY_E},
	{"idx": 16, "fp": 3, "label": "Hafen (Küste)\n100H [D]", "key": KEY_D},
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
	theme_btn.text = theme_loader.theme_display_label()
	audio_mgr.set_0ad_mode(theme_loader.is_0ad())

	var parsed_civs = JSON.parse_string(bridge.get_civ_list_json())
	if parsed_civs is Array:
		_civ_catalog = parsed_civs

	_build_setup_panel()
	_build_diplomacy_panel()
	_build_tech_tree_panel()

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.substr("--screenshot=".length())
		elif arg == "--show-setup":
			_screenshot_open_setup = true

	if _screenshot_path.is_empty():
		var fresh := int(Time.get_ticks_usec() ^ (int(Time.get_unix_time_from_system()) * 2654435761)) & 0x7FFFFFFF
		_current_setup["seed"] = fresh if fresh > 0 else 1997

	_start_skirmish_from_setup()


func _start_skirmish_from_setup() -> void:
	_paused = false
	pause_btn.text = "Pause"
	_command_mode = ""
	banner_label.visible = false
	_setup_panel.visible = false
	_diplo_panel.visible = false
	_tech_panel.visible = false
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_cancel_build_ghost()

	_speed_idx = int(_current_setup.get("game_speed", 1))
	_update_speed_button_label()
	bridge.start_skirmish_json(JSON.stringify(_current_setup))
	_sync_map_from_bridge()
	_center_camera_on_player_base()
	_rebuild_action_panel(true)


func _sync_map_from_bridge() -> void:
	var w := bridge.get_map_width()
	var h := bridge.get_map_height()
	var tiles := bridge.get_map_tiles()
	renderer.set_map_data(w, h, tiles)
	minimap.set_map(w, h, tiles)
	var snap := _fetch_snapshot()
	var fog := bridge.get_fog_of_war()
	if not snap.is_empty():
		renderer.update_state(snap, fog)
		minimap.update_minimap(snap, fog, 1.0)


func _center_camera_on_player_base() -> void:
	var snap := _fetch_snapshot()
	var local_pid := bridge.get_local_player_id()
	for b in snap.get("buildings", []):
		if int(b["owner"]) == local_pid:
			var t: Dictionary = b["tile"]
			camera.position = IsoRenderer.tile_to_iso(float(t["x"]) + 1.5, float(t["y"]) + 1.5)
			return


func _step_interval_secs() -> float:
	match _speed_idx:
		0: return 0.14  # Slow (1.0x)
		2: return 0.06  # Fast (2.0x)
		_: return 0.095 # Normal (1.5x)


func _update_speed_button_label() -> void:
	match _speed_idx:
		0: speed_btn.text = "1.0x"
		2: speed_btn.text = "2.0x"
		_: speed_btn.text = "1.5x"


func _process(delta: float) -> void:
	var net_events := bridge.poll_network()
	for raw in net_events:
		_handle_net_event_json(raw)

	if not _paused:
		_sandbox_accum += delta
		var step_dt := _step_interval_secs()
		if _sandbox_accum >= step_dt:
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
			if _screenshot_open_setup:
				_setup_panel.visible = true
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

	var idle_vils := 0
	for u in snap.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == "Villager" and bool(u.get("is_idle", false)):
			idle_vils += 1
	idle_btn.text = "Frei: %d [.]" % idle_vils

	var obj_parts: Array[String] = []
	if _paused:
		obj_parts.append("== PAUSIERT (F3 zum Fortsetzen) ==")
	if not _command_mode.is_empty():
		obj_parts.append("MODUS: %s (Linksklick Ziel / Rechtsklick Abbruch)" % _command_mode.to_upper())
	if snap.get("wonder_countdown_team") != null:
		obj_parts.append("WELTWUNDER-COUNTDOWN (Team %d): %ds" % [int(snap["wonder_countdown_team"]), int(snap.get("wonder_remaining_secs", 0))])
	for a in snap.get("artifacts", []):
		if a.get("controller_team") != null:
			obj_parts.append("ARTEFAKT gehalten von Team %d: %ds" % [int(a["controller_team"]), int(a.get("remaining_secs", 0))])
	objective_label.visible = not obj_parts.is_empty()
	if objective_label.visible:
		objective_label.text = "  |  ".join(obj_parts)

	var elapsed := int(snap.get("elapsed_secs", 0))
	var mm := elapsed / 60
	var ss := elapsed % 60

	for p in snap.get("players", []):
		if int(p["player_id"]) == local_pid:
			hud_label.text = "N:%d H:%d G:%d S:%d | Bev %d/%d | %s | %s | Pkt %d | %02d:%02d" % [
				int(p["food"]),
				int(p["wood"]),
				int(p["gold"]),
				int(p["stone"]),
				int(p["pop_current"]),
				int(p["pop_capacity"]),
				_age_label(str(p["age"])),
				str(p.get("civ", "Greek")),
				int(p.get("score", 0)),
				mm,
				ss,
			]
			if bool(snap.get("finished", false)):
				banner_label.visible = true
				var won := (int(snap.get("winner_team", -1)) == int(p["team"])) and not bool(p["defeated"])
				banner_label.text = "SIEG! Dein Imperium herrscht! (Punkte: %d)" % int(p["score"]) if won else "NIEDERLAGE! Öffne 'Setup / Neu' für eine Revanche."
			return


func _any_modal_open() -> bool:
	return mp_panel.visible or _setup_panel.visible or _diplo_panel.visible or _tech_panel.visible


func _update_hover_tooltip() -> void:
	if _latest_snapshot.is_empty() or renderer.build_ghost_kind >= 0 or _any_modal_open():
		hover_panel.visible = false
		return
	var mouse_vp := get_viewport().get_mouse_position()
	var vp_h := get_viewport_rect().size.y
	if mouse_vp.y < 44.0 or mouse_vp.y > vp_h - 186.0:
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
	for u in _latest_snapshot.get("units", []):
		var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= 26.0:
			var enemy := _player_team(int(u["owner"])) != local_team
			var suffix := " | Rechtsklick: Angreifen / Bekehren" if enemy else ""
			var extra := ""
			if int(u.get("passengers", 0)) > 0:
				extra += " | Passagiere: %d/5" % int(u["passengers"])
			if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
				extra += " | Trägt %d %s" % [int(u["carry_amount"]), str(u["carrying"])]
			return "%s (HP %d/%d | %s)%s%s" % [str(u["kind"]), int(u["hp"]), int(u["max_hp"]), str(u.get("stance", "Aggressive")), extra, suffix]

	var tile := IsoRenderer.iso_to_tile(world_pos)
	for r in _latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var rpos := IsoRenderer.tile_to_iso(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
		if rpos.distance_to(world_pos) <= 32.0 or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
			var sp := str(r.get("sprite", ""))
			var rem := int(r.get("remaining", 0))
			match sp:
				"ResourceBerryBush": return "Beerenstrauch (%d Nahrung)" % rem
				"ResourceGazelle": return "Wilde Gazelle (%d Nahrung — Jagd!)" % rem
				"ResourceElephant": return "Wilder Elefant (%d Nahrung — Großwild!)" % rem
				"ResourceFish": return "Fischschwarm (%d Nahrung — Arbeiter oder Fischerboot!)" % rem
				"ResourceFarmPlot": return "Weizenfeld (%d Nahrung)" % rem
				"ResourceTree": return "Wald / Baum (%d Holz)" % rem
				"ResourceGoldMine": return "Goldmine (%d Gold)" % rem
				"ResourceStoneMine": return "Steinbruch (%d Stein)" % rem
				_: return "%s (%d)" % [str(r["kind"]), rem]

	for a in _latest_snapshot.get("artifacts", []):
		var at: Dictionary = a["tile"]
		var apos := IsoRenderer.tile_to_iso(float(at["x"]) + 0.5, float(at["y"]) + 0.5)
		if apos.distance_to(world_pos) <= 32.0:
			return "Antikes Artefakt — Halte Einheiten hier (%ds bis Artefakt-Sieg!)" % int(a.get("remaining_secs", 120))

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

	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_F3:
			_on_pause_pressed()
			return
		if k.keycode == KEY_F10:
			_on_new_skirmish_pressed()
			return
		if k.keycode == KEY_ESCAPE:
			_cancel_build_ghost()
			_command_mode = ""
			_setup_panel.visible = false
			_diplo_panel.visible = false
			_tech_panel.visible = false
			mp_panel.visible = false
			return
		if _any_modal_open():
			return

		# Control Groups (Ctrl+1..9 assign, 1..9 select)
		if k.keycode >= KEY_1 and k.keycode <= KEY_9:
			var grp := int(k.keycode - KEY_0)
			if k.ctrl_pressed:
				_control_groups[grp] = renderer.selected_unit_ids.duplicate()
			elif _control_groups.has(grp):
				var ids: Array[int] = []
				for id_v in _control_groups[grp]:
					ids.append(int(id_v))
				renderer.selected_unit_ids = ids
				renderer.selected_building_id = -1
				_rebuild_action_panel(true)
			return

		if k.keycode == KEY_TAB:
			mp_panel.visible = not mp_panel.visible
		elif k.keycode == KEY_H:
			_center_camera_on_player_base()
		elif k.keycode == KEY_PERIOD:
			_select_next_idle_villager()
		elif k.keycode == KEY_T and _selected_villager_ids().is_empty():
			_on_tech_tree_pressed()
		elif k.keycode == KEY_A and not renderer.selected_unit_ids.is_empty():
			_command_mode = "attack_move"
		elif k.keycode == KEY_P and not renderer.selected_unit_ids.is_empty():
			_command_mode = "patrol"
		elif k.keycode == KEY_S and not renderer.selected_unit_ids.is_empty():
			bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids))
		elif k.keycode == KEY_DELETE:
			var del_ids: Array[int] = []
			if not renderer.selected_unit_ids.is_empty():
				del_ids = renderer.selected_unit_ids.duplicate()
				renderer.selected_unit_ids = []
			elif renderer.selected_building_id >= 0:
				del_ids = [renderer.selected_building_id]
				renderer.selected_building_id = -1
			if not del_ids.is_empty():
				bridge.issue_delete_entities(PackedInt32Array(del_ids))
				_rebuild_action_panel(true)
		elif k.keycode == KEY_V:
			_train_at_selected_or_tc(0)
		elif k.keycode == KEY_U:
			_advance_age_at_tc()
		elif k.keycode == KEY_EQUAL or k.keycode == KEY_KP_ADD:
			_speed_idx = mini(_speed_idx + 1, 2)
			_update_speed_button_label()
		elif k.keycode == KEY_MINUS or k.keycode == KEY_KP_SUBTRACT:
			_speed_idx = maxi(_speed_idx - 1, 0)
			_update_speed_button_label()
		else:
			if not _selected_villager_ids().is_empty():
				for binfo in BUILD_ECON + BUILD_MIL:
					if int(binfo["key"]) != 0 and k.keycode == int(binfo["key"]):
						_begin_build_ghost(int(binfo["idx"]), int(binfo["fp"]))
						return
		return

	if _any_modal_open():
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var world_pos := get_global_mouse_position()

		# Attack-Move / Patrol / Transport Unload target click
		if not _command_mode.is_empty():
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile := IsoRenderer.iso_to_tile(world_pos)
				var packed := PackedInt32Array(renderer.selected_unit_ids)
				if _command_mode == "attack_move" and not packed.is_empty():
					bridge.issue_attack_move(packed, tile.x, tile.y)
				elif _command_mode == "patrol" and not packed.is_empty():
					bridge.issue_patrol(packed, tile.x, tile.y)
				elif _command_mode == "unload" and not packed.is_empty():
					bridge.issue_unload_transport(packed[0], tile.x, tile.y)
				audio_mgr.play_sfx("UnitMove")
				_command_mode = ""
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				_command_mode = ""
			return

		if renderer.build_ghost_kind >= 0:
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile := IsoRenderer.iso_to_tile(world_pos)
				if bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y):
					var builders := _selected_villager_ids()
					if not builders.is_empty():
						bridge.issue_construct_building(PackedInt32Array(builders), renderer.build_ghost_kind, tile.x, tile.y)
						audio_mgr.play_sfx("BuildHammer")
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

	if renderer.selected_unit_ids.is_empty() and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		audio_mgr.play_sfx("UnitMove")
		return

	if renderer.selected_unit_ids.is_empty():
		return

	var local_pid := bridge.get_local_player_id()
	var local_team := _local_player_team()
	var packed := PackedInt32Array(renderer.selected_unit_ids)
	var priests := _selected_unit_ids_of("Priest")
	var vils := _selected_unit_ids_of("Villager")
	var fishers := _selected_unit_ids_of("FishingBoat")
	var traders := _selected_unit_ids_of("TradeBoat")

	# 1. Right-click a unit (Friendly TransportShip -> Board! Priest -> Heal/Convert! Enemy -> Attack!)
	for u in _latest_snapshot.get("units", []):
		var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= 28.0:
			var is_enemy := _player_team(int(u["owner"])) != local_team
			if not is_enemy and int(u["owner"]) == local_pid and str(u["kind"]) == "TransportShip":
				bridge.issue_load_transport(packed, int(u["id"]))
				audio_mgr.play_sfx("UnitMove")
				return
			if not priests.is_empty():
				bridge.issue_heal_or_convert(PackedInt32Array(priests), int(u["id"]))
				audio_mgr.play_sfx("PriestConvert" if is_enemy else "PriestHeal")
				return
			if is_enemy:
				bridge.issue_attack_target(packed, int(u["id"]))
				audio_mgr.play_sfx("AttackHit")
				return

	# 2. Right-click a building (TradeBoat -> Dock trade! Enemy -> Attack/Convert! Damaged friendly -> Repair!)
	for b in _latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm":
			continue
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := IsoRenderer.tile_to_iso(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
		if bpos.distance_to(world_pos) <= fp * 24.0:
			var is_enemy := _player_team(int(b["owner"])) != local_team
			if str(b["kind"]) == "Dock" and not traders.is_empty():
				bridge.issue_trade_dock(PackedInt32Array(traders), int(b["id"]))
				audio_mgr.play_sfx("MarketTrade")
				return
			if is_enemy:
				if not priests.is_empty():
					bridge.issue_heal_or_convert(PackedInt32Array(priests), int(b["id"]))
					audio_mgr.play_sfx("PriestConvert")
				else:
					bridge.issue_attack_target(packed, int(b["id"]))
					audio_mgr.play_sfx("AttackHit")
				return
			elif not vils.is_empty() and int(b["hp"]) < int(b["max_hp"]):
				bridge.issue_repair_building(PackedInt32Array(vils), int(b["id"]))
				audio_mgr.play_sfx("BuildHammer")
				return

	# 3. Right-click a resource (Villagers or FishingBoats)
	var gatherers: Array[int] = vils + fishers
	if not gatherers.is_empty():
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
			bridge.issue_gather_resource(PackedInt32Array(gatherers), best_rid)
			audio_mgr.play_sfx("UnitMove")
			return

	# 4. Otherwise Move / Sail!
	bridge.issue_move_units(packed, tile.x, tile.y)


func _selected_unit_ids_of(kind_name: String) -> Array[int]:
	var out: Array[int] = []
	for u in _latest_snapshot.get("units", []):
		if renderer.selected_unit_ids.has(int(u["id"])) and str(u["kind"]) == kind_name:
			out.append(int(u["id"]))
	return out


func _selected_villager_ids() -> Array[int]:
	return _selected_unit_ids_of("Villager")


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
	hint_label.text = "Bauplatz wählen: Linksklick baut | Rechtsklick/ESC Abbruch | Hafen an Küste platzieren"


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
		elif not _selected_unit_ids_of("Priest").is_empty():
			ctx = "priest:%d" % renderer.selected_unit_ids.size()
		elif not _selected_unit_ids_of("TransportShip").is_empty():
			ctx = "transport:%d" % renderer.selected_unit_ids.size()
		else:
			ctx = "military:%d" % renderer.selected_unit_ids.size()
	elif renderer.selected_building_id >= 0:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["id"]) == renderer.selected_building_id:
				selected_b = b
				ctx = "building:%s:%d:q%d:t%d" % [str(b["kind"]), int(b.get("build_percent", 100)), int(b.get("queue_len", 0)), my_techs.size()]
				break

	if not force and ctx == _last_action_context:
		return
	_last_action_context = ctx

	for child in action_grid.get_children():
		child.queue_free()

	var packed_sel := PackedInt32Array(renderer.selected_unit_ids)

	if ctx.begins_with("villager:"):
		selection_label.text = "Dorfbewohner (%d) — %s" % [renderer.selected_unit_ids.size(), "Wirtschaft & Hafen" if _build_page == 0 else "Militär & Verteidigung"]
		hint_label.text = "Sammeln: Beeren, Gazellen/Elefanten, Fisch, Felder, Holz, Gold, Stein | [Del] Löschen"
		_add_action_button(">> Militär-Bauten" if _build_page == 0 else "<< Wirtschaft/Hafen", func() -> void:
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
		hint_label.text = "Rechtsklick Freund = Heilen | Feind = Bekehren (mit Monotheismus auch Gebäude!)"
		_add_action_button("Stopp [S]", func() -> void: bridge.issue_stop_units(packed_sel))
		_add_action_button("Patrouille [P]", func() -> void: _command_mode = "patrol")
	elif ctx.begins_with("transport:"):
		selection_label.text = "Transportschiff (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Landeinheiten rechtsklicken auf Schiff zum Einsteigen | Klicke 'Ausladen' für Küste"
		_add_action_button("Truppen ausladen", func() -> void: _command_mode = "unload")
		_add_action_button("Stopp [S]", func() -> void: bridge.issue_stop_units(packed_sel))
	elif ctx.begins_with("military:"):
		selection_label.text = "Militär / Flotte (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Hotkeys: [A] Angriff-Marsch | [P] Patrouille | [S] Stopp | [Strg+1..9] Gruppe | [Del] Auflösen"
		_add_action_button("Angriff-Marsch [A]", func() -> void: _command_mode = "attack_move")
		_add_action_button("Patrouille [P]", func() -> void: _command_mode = "patrol")
		_add_action_button("Stopp [S]", func() -> void: bridge.issue_stop_units(packed_sel))
		_add_action_button("Haltung:\nAggressiv", func() -> void: bridge.issue_set_stance(packed_sel, 0))
		_add_action_button("Haltung:\nDefensiv", func() -> void: bridge.issue_set_stance(packed_sel, 1))
		_add_action_button("Haltung:\nStandhaft", func() -> void: bridge.issue_set_stance(packed_sel, 2))
		_add_action_button("Haltung:\nKein Angriff", func() -> void: bridge.issue_set_stance(packed_sel, 3))
	elif ctx.begins_with("building:") and not selected_b.is_empty():
		var bkind := str(selected_b["kind"])
		var bid := int(selected_b["id"])
		var bpct := int(selected_b.get("build_percent", 100))
		var qlen := int(selected_b.get("queue_len", 0))
		selection_label.text = "%s (HP %d/%d | Bau %d%% | Queue %d)" % [
			bkind, int(selected_b["hp"]), int(selected_b["max_hp"]), bpct, qlen
		]
		if bpct < 100:
			hint_label.text = "Im Bau – weitere Dorfbewohner beschleunigen den Bau."
			return
		hint_label.text = "Rechtsklick auf Karte setzt Sammelpunkt | [Del] Gebäude abreißen"
		if qlen > 0:
			_add_action_button("Abbrechen\n(Erstattung)", func() -> void: bridge.issue_cancel_train(bid, 0))
		match bkind:
			"TownCenter":
				_add_action_button("Dorfbewohner\n50N [V]", func() -> void: bridge.issue_train_unit(bid, 0))
				_add_action_button("Zeitalter +\n500/800/1k+800G [U]", func() -> void: bridge.issue_advance_age(bid))
			"Barracks":
				_add_action_button("Keulenträger\n50N", func() -> void: bridge.issue_train_unit(bid, 1))
				_add_action_button("Axtkämpfer\n50N (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 2))
				_add_action_button("Steinschleuderer\n30N 30H (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 7))
				_add_action_button("Schwertkämpfer\n35N 15G (Bronze)", func() -> void: bridge.issue_train_unit(bid, 5))
			"ArcheryRange":
				_add_action_button("Bogenschütze\n40N 20H (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 3))
				_add_action_button("Kompositbogen\n40N 20H 15G (Brz.)", func() -> void: bridge.issue_train_unit(bid, 12))
				_add_action_button("Streitwagen-Bog.\n40N 70H (Rad)", func() -> void: bridge.issue_train_unit(bid, 14))
				_add_action_button("Ber. Bogensch.\n50N 70G (Eisen)", func() -> void: bridge.issue_train_unit(bid, 15))
			"Stable":
				_add_action_button("Späher (Pferd)\n80N (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 4))
				_add_action_button("Streitwagen\n40N 60H (Rad)", func() -> void: bridge.issue_train_unit(bid, 13))
				_add_action_button("Kavallerie\n70N 80G (Bronze)", func() -> void: bridge.issue_train_unit(bid, 6))
				_add_action_button("Kriegselefant\n170N 40G (Eisen)", func() -> void: bridge.issue_train_unit(bid, 16))
			"Dock":
				hint_label.text = "Hafen: Fischerboote fangen Fisch, Handelsboote fahren zu anderen Häfen, Schiffe beherrschen das Meer!"
				_add_action_button("Fischerboot\n50H (Stein)", func() -> void: bridge.issue_train_unit(bid, 17))
				_add_action_button("Handelsboot\n100H (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 18))
				_add_action_button("Kriegsgaleere\n135H (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 19))
				_add_action_button("Trireme\n135H 50G (Bronze)", func() -> void: bridge.issue_train_unit(bid, 20))
				_add_action_button("Transportschiff\n150H (Werkz.)", func() -> void: bridge.issue_train_unit(bid, 21))
			"Academy":
				_add_action_button("Hoplit (Phalanx)\n35N 30G (Anti-Kav)", func() -> void: bridge.issue_train_unit(bid, 8))
			"Temple":
				_add_action_button("Priester\n125G (Heilen/Wololo)", func() -> void: bridge.issue_train_unit(bid, 9))
				_add_tech_button(bid, 11, "Medicine", "Medizin (2x Heil)\n150G Bronze", my_techs)
				_add_tech_button(bid, 25, "Mysticism", "Mystik (2x HP)\n120G Bronze", my_techs)
				_add_tech_button(bid, 26, "Monotheism", "Monotheismus\n350G Eisen", my_techs)
			"SiegeWorkshop":
				_add_action_button("Katapult (Splash)\n180H 80G", func() -> void: bridge.issue_train_unit(bid, 10))
				_add_action_button("Ballista (Bolzen)\n150H 80G", func() -> void: bridge.issue_train_unit(bid, 11))
			"StoragePit":
				_add_tech_button(bid, 3, "HuntingDogs", "Jagdhunde\n75N Stein", my_techs)
				_add_tech_button(bid, 0, "Toolworking", "Werkzeuge (+2)\n120N Werkz.", my_techs)
				_add_tech_button(bid, 12, "Metalworking", "Metallbau (+2)\n200N 120G Brz.", my_techs)
				_add_tech_button(bid, 13, "Metallurgy", "Metallurgie (+3)\n300N 180G Eis.", my_techs)
				_add_tech_button(bid, 1, "LeatherArmor", "Lederrüst. (+2)\n100N Werkz.", my_techs)
				_add_tech_button(bid, 14, "ScaleArmor", "Schuppenr. (+2)\n150N 80G Brz.", my_techs)
				_add_tech_button(bid, 15, "ChainMail", "Kettenhemd (+2)\n220N 140G Eis.", my_techs)
				_add_tech_button(bid, 2, "BronzeShield", "Bronzeschild\n150N 80G Brz.", my_techs)
				_add_tech_button(bid, 16, "IronShield", "Eisenschild\n220N 160G Eis.", my_techs)
			"Market":
				hint_label.text = "Marktplatz: Handeln & Wirtschafts-/Rad-Technologien erforschen."
				_add_action_button("Verk. 100H->Gold", func() -> void: bridge.issue_market_trade(1, 2, 100))
				_add_action_button("Verk. 100N->Gold", func() -> void: bridge.issue_market_trade(0, 2, 100))
				_add_action_button("Kaufe 100N", func() -> void: bridge.issue_market_trade(2, 0, 100))
				_add_action_button("Kaufe 100H", func() -> void: bridge.issue_market_trade(2, 1, 100))
				_add_tech_button(bid, 4, "Woodworking", "Holzfällerei\n120N 75H Wkz.", my_techs)
				_add_tech_button(bid, 19, "Artisanship", "Handwerk\n170N 150H Brz.", my_techs)
				_add_tech_button(bid, 5, "Domestication", "Felder +125N\n200N 50H Wkz.", my_techs)
				_add_tech_button(bid, 18, "Plow", "Pflug +150N\n250N 75H Brz.", my_techs)
				_add_tech_button(bid, 6, "GoldMining", "Goldabbau\n120N 100H Wkz.", my_techs)
				_add_tech_button(bid, 7, "StoneMining", "Steinabbau\n120N 100H Wkz.", my_techs)
				_add_tech_button(bid, 17, "Wheel", "Rad (+30%/Wagen)\n175N 75H Brz.", my_techs)
				_add_tech_button(bid, 20, "Coinage", "Münzwesen\n100N 100G Brz.", my_techs)
			"Granary":
				_add_tech_button(bid, 8, "GuardTower", "Wachturm-Upgr.\n200N 100S Brz.", my_techs)
				_add_tech_button(bid, 21, "BallistaTower", "Ballistaturm\n300N 200S Eis.", my_techs)
				_add_tech_button(bid, 9, "MediumWall", "Mittl. Mauer\n180N 100S Brz.", my_techs)
				_add_tech_button(bid, 22, "FortifiedWall", "Festungsmauer\n300N 175S Eis.", my_techs)
			"GovernmentCenter":
				_add_tech_button(bid, 10, "Architecture", "Architektur (+25%)\n150N 175H Brz.", my_techs)
				_add_tech_button(bid, 24, "Writing", "Schrift (Allianz-Sicht)\n200N Brz.", my_techs)
				_add_tech_button(bid, 23, "Engineering", "Ingenieur (+2 Belag.)\n200N 120H Eis.", my_techs)
			"WatchTower":
				hint_label.text = "Wachturm: Verteidigt automatisch gegen feindliche Einheiten in Reichweite."
			"Wonder":
				hint_label.text = "Weltwunder! Verteidige es bis zum Ablauf des Countdowns für den Sieg!"
			_:
				hint_label.text = "Wirtschafts-/Verteidigungsgebäude."
	else:
		selection_label.text = "Nichts ausgewählt  |  [.] Freier Arbeiter  |  [H] Basis  |  [F10] Setup"
		hint_label.text = "Tipp: Klicke 'Setup / Neu' um Zeitalter, Gegner-Stärke, Kartentyp (z.B. Inseln/Mittelmeer), Volk & Deathmatch einzustellen!"


func _add_tech_button(bid: int, tech_idx: int, tech_name: String, label: String, researched: Array) -> void:
	var done := researched.has(tech_name)
	var btn := Button.new()
	btn.text = ("[OK] " + label.split("\n")[0]) if done else label
	btn.disabled = done
	btn.custom_minimum_size = Vector2(132, 38)
	btn.pressed.connect(func() -> void:
		bridge.issue_research_tech(bid, tech_idx)
		audio_mgr.play_sfx("UnitSelect")
	)
	action_grid.add_child(btn)


func _add_action_button(label: String, callback: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(132, 38)
	btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UnitSelect")
		callback.call()
	)
	action_grid.add_child(btn)


# ---------------------------------------------------------------------------
# Full Original AoE 1 Random Map / Skirmish Setup Dialog
# ---------------------------------------------------------------------------

func _make_modal_panel(half_w: float, half_h: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.visible = false
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -half_w
	p.offset_right = half_w
	p.offset_top = -half_h
	p.offset_bottom = half_h
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.09, 0.08, 0.96)
	sb.border_color = Color(0.76, 0.62, 0.34, 1.0)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	p.add_theme_stylebox_override("panel", sb)
	canvas_layer.add_child(p)
	return p


func _build_setup_panel() -> void:
	_setup_panel = _make_modal_panel(390.0, 265.0)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_setup_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "Age of Empires 1 — Zufallskarte & Gefechts-Einstellungen"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(grid)

	var civ_names: Array[String] = []
	if _civ_catalog.is_empty():
		civ_names = ["Griechen", "Ägypter", "Babylonier", "Assyrer", "Minoer", "Hethiter", "Phönizier", "Sumerer", "Perser", "Shang", "Yamato", "Choson", "Römer", "Karthager", "Palmyrer", "Makedonier"]
	else:
		for c in _civ_catalog:
			civ_names.append(str(c["name"]))

	_add_setup_dropdown(grid, "Zivilisation:", "player_civ", civ_names, 0)
	_add_setup_dropdown(grid, "Farbe:", "player_color", ["Blau", "Rot", "Gelb", "Braun", "Orange", "Grün", "Grau", "Türkis"], 0)
	_add_setup_dropdown(grid, "Gegner-Stärke:", "ai_difficulty", ["Sehr Leicht", "Leicht", "Mittel", "Schwer", "Sehr Schwer"], 2)
	_add_setup_dropdown(grid, "Spieleranzahl:", "player_count", ["2 Spieler", "3 Spieler", "4 Spieler", "5 Spieler", "6 Spieler", "7 Spieler", "8 Spieler"], 2)
	_add_setup_dropdown(grid, "Start-Zeitalter:", "starting_age", ["Steinzeit", "Werkzeugzeit", "Bronzezeit", "Eisenzeit", "Post-Eisenzeit (Alle Techs)"], 0)
	_add_setup_dropdown(grid, "Start-Rohstoffe:", "starting_resources", ["Standard (200N/200H)", "Mittel (500N/500H)", "Hoch (1000N/1000H)", "Deathmatch (20k!)"], 0)
	_add_setup_dropdown(grid, "Kartentyp:", "map_type", ["Hochland", "Binnenland", "Küste", "Kontinental", "Mittelmeer", "Inseln (See)", "Flüsse (Furten)", "Hügelland", "Engpass"], 1)
	_add_setup_dropdown(grid, "Kartengröße:", "map_size", ["Winzig (72x72)", "Klein (96x96)", "Mittel (120x120)", "Groß (144x144)", "Riesig (200x200)", "Gigantisch (240x240)", "XL Arena (256x256)"], 1)
	_add_setup_dropdown(grid, "Siegbedingung:", "victory", ["Standard (Alle)", "Nur Eroberung", "Punkte (4000)", "Zeitlimit (30 Min)"], 0)
	_add_setup_dropdown(grid, "Karte aufdecken:", "reveal_map", ["Normal (Nebel)", "Erkundet", "Alles sichtbar"], 0)
	_add_setup_dropdown(grid, "Geschwindigkeit:", "game_speed", ["Langsam (1.0x)", "Normal (1.5x)", "Schnell (2.0x)"], 1)
	_add_setup_dropdown(grid, "Bev.-Limit:", "pop_limit", ["25", "50", "75", "100", "150", "200"], 2)
	_add_setup_dropdown(grid, "Teams:", "teams_mode", ["Jeder gegen Jeden", "2 Teams (Ausgeglichen)", "Du gegen KI-Allianz"], 0)

	var seed_lbl := Label.new()
	seed_lbl.text = "Karten-Seed (0=Zufall):"
	grid.add_child(seed_lbl)
	_setup_seed_input = LineEdit.new()
	_setup_seed_input.text = "0"
	_setup_seed_input.placeholder_text = "0 = Neuer Zufall"
	grid.add_child(_setup_seed_input)

	_setup_civ_bonus_lbl = Label.new()
	_setup_civ_bonus_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(_setup_civ_bonus_lbl)
	_refresh_civ_bonus_label(0)

	var civ_opt: OptionButton = _setup_opts["player_civ"]
	civ_opt.item_selected.connect(_refresh_civ_bonus_label)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var start_btn := Button.new()
	start_btn.text = "Gefecht starten!"
	start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_btn.pressed.connect(_on_apply_setup_and_start)
	btn_row.add_child(start_btn)

	var close_btn := Button.new()
	close_btn.text = "Abbrechen"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_btn.pressed.connect(func() -> void: _setup_panel.visible = false)
	btn_row.add_child(close_btn)


func _add_setup_dropdown(grid: GridContainer, label_text: String, key: String, items: Array, default_idx: int) -> void:
	var lbl := Label.new()
	lbl.text = label_text
	grid.add_child(lbl)
	var opt := OptionButton.new()
	for it in items:
		opt.add_item(str(it))
	opt.selected = default_idx
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(opt)
	_setup_opts[key] = opt


func _refresh_civ_bonus_label(idx: int) -> void:
	if idx >= 0 and idx < _civ_catalog.size():
		var c: Dictionary = _civ_catalog[idx]
		_setup_civ_bonus_lbl.text = "Volksbonus (%s): %s" % [str(c["name"]), str(c["bonus"])]
	else:
		_setup_civ_bonus_lbl.text = "Volksbonus aktiv!"


func _read_setup_from_ui() -> void:
	var pop_vals := [25, 50, 75, 100, 150, 200]
	var raw_seed := int(_setup_seed_input.text) if _setup_seed_input.text.is_valid_int() else 0
	if raw_seed <= 0:
		raw_seed = int(Time.get_ticks_usec() ^ (int(Time.get_unix_time_from_system()) * 2654435761)) & 0x7FFFFFFF
		if raw_seed == 0:
			raw_seed = 1997
	_current_setup = {
		"player_civ": (_setup_opts["player_civ"] as OptionButton).selected,
		"player_color": (_setup_opts["player_color"] as OptionButton).selected,
		"ai_difficulty": (_setup_opts["ai_difficulty"] as OptionButton).selected,
		"player_count": (_setup_opts["player_count"] as OptionButton).selected + 2,
		"starting_age": (_setup_opts["starting_age"] as OptionButton).selected,
		"starting_resources": (_setup_opts["starting_resources"] as OptionButton).selected,
		"map_type": (_setup_opts["map_type"] as OptionButton).selected,
		"map_size": (_setup_opts["map_size"] as OptionButton).selected,
		"victory": (_setup_opts["victory"] as OptionButton).selected,
		"reveal_map": (_setup_opts["reveal_map"] as OptionButton).selected,
		"game_speed": (_setup_opts["game_speed"] as OptionButton).selected,
		"pop_limit": pop_vals[(_setup_opts["pop_limit"] as OptionButton).selected],
		"teams_mode": (_setup_opts["teams_mode"] as OptionButton).selected,
		"seed": raw_seed,
		"full_tech_tree": false,
	}


func _on_apply_setup_and_start() -> void:
	_read_setup_from_ui()
	_start_skirmish_from_setup()


# ---------------------------------------------------------------------------
# Diplomacy & Tribute Dialog
# ---------------------------------------------------------------------------

func _build_diplomacy_panel() -> void:
	_diplo_panel = _make_modal_panel(350.0, 220.0)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_diplo_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "Diplomatie & Tribut (Münzwesen senkt Tribut-Gebühr auf 10%)"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	_diplo_list_vbox = VBoxContainer.new()
	_diplo_list_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_diplo_list_vbox)

	var close := Button.new()
	close.text = "Schließen"
	close.pressed.connect(func() -> void: _diplo_panel.visible = false)
	vbox.add_child(close)


func _refresh_diplomacy_panel() -> void:
	for c in _diplo_list_vbox.get_children():
		c.queue_free()
	var local_pid := bridge.get_local_player_id()
	var me := _local_player_dict()
	var my_diplo: Dictionary = me.get("diplomacy", {})

	for p in _latest_snapshot.get("players", []):
		var pid := int(p["player_id"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_diplo_list_vbox.add_child(row)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var status_txt := "BESIEGT" if bool(p["defeated"]) else ("Team %d | Pkt %d" % [int(p["team"]), int(p["score"])])
		lbl.text = "%s (%s) — %s" % [str(p["username"]), _age_label(str(p["age"])), status_txt]
		row.add_child(lbl)

		if pid != local_pid and not bool(p["defeated"]):
			var cur_st := str(my_diplo.get(str(pid), "Enemy"))
			var st_btn := Button.new()
			st_btn.text = cur_st
			st_btn.pressed.connect(func() -> void:
				var next_st := 0 if cur_st == "Enemy" else (1 if cur_st == "Ally" else 2)
				bridge.issue_set_diplomacy(pid, next_st)
				_refresh_diplomacy_panel()
			)
			row.add_child(st_btn)

			for res_pair in [[0, "+100N"], [1, "+100H"], [2, "+100G"]]:
				var ridx: int = int(res_pair[0])
				var tbtn := Button.new()
				tbtn.text = str(res_pair[1])
				tbtn.pressed.connect(func() -> void:
					bridge.issue_send_tribute(pid, ridx, 100)
					audio_mgr.play_sfx("MarketTrade")
				)
				row.add_child(tbtn)


# ---------------------------------------------------------------------------
# Tech Tree Reference Dialog ([T])
# ---------------------------------------------------------------------------

func _build_tech_tree_panel() -> void:
	_tech_panel = _make_modal_panel(370.0, 235.0)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_tech_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "Technologiebaum & Zivilisations-Boni [T]"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	_tech_scroll_label = RichTextLabel.new()
	_tech_scroll_label.bbcode_enabled = true
	_tech_scroll_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_tech_scroll_label)

	var close := Button.new()
	close.text = "Schließen"
	close.pressed.connect(func() -> void: _tech_panel.visible = false)
	vbox.add_child(close)


func _refresh_tech_tree_panel() -> void:
	var me := _local_player_dict()
	var done: Array = me.get("techs", [])
	var mk := func(key: String, txt: String) -> String:
		return ("[color=#66ff88][OK] %s[/color]" % txt) if done.has(key) else txt
	var lines := [
		"[b]Aktuelles Zeitalter:[/b] %s  |  [b]Volk:[/b] %s" % [_age_label(str(me.get("age", "Stone"))), str(me.get("civ", "Greek"))],
		"",
		"[b]Lagergrube (Kampf & Rüstung):[/b] %s | %s | %s | %s | %s | %s | %s | %s | %s" % [
			mk.call("HuntingDogs", "Jagdhunde"),
			mk.call("Toolworking", "Werkzeuge"),
			mk.call("Metalworking", "Metallbau"),
			mk.call("Metallurgy", "Metallurgie"),
			mk.call("LeatherArmor", "Lederrüst."),
			mk.call("ScaleArmor", "Schuppenr."),
			mk.call("ChainMail", "Kettenhemd"),
			mk.call("BronzeShield", "Bronzeschild"),
			mk.call("IronShield", "Eisenschild"),
		],
		"",
		"[b]Marktplatz (Wirtschaft & Rad):[/b] %s | %s | %s | %s | %s | %s | %s | %s" % [
			mk.call("Woodworking", "Holzfällerei"),
			mk.call("Artisanship", "Handwerk"),
			mk.call("Domestication", "Domestikation"),
			mk.call("Plow", "Pflug"),
			mk.call("GoldMining", "Goldabbau"),
			mk.call("StoneMining", "Steinabbau"),
			mk.call("Wheel", "Rad [Streitwagen]"),
			mk.call("Coinage", "Münzwesen"),
		],
		"",
		"[b]Kornspeicher (Verteidigung):[/b] %s | %s | %s | %s" % [
			mk.call("GuardTower", "Wachturm"),
			mk.call("BallistaTower", "Ballistaturm"),
			mk.call("MediumWall", "Mittl. Mauer"),
			mk.call("FortifiedWall", "Festungsmauer"),
		],
		"",
		"[b]Regierungszentrum:[/b] %s | %s | %s" % [
			mk.call("Architecture", "Architektur"),
			mk.call("Writing", "Schrift"),
			mk.call("Engineering", "Ingenieurwesen"),
		],
		"",
		"[b]Tempel (Priester):[/b] %s | %s | %s" % [
			mk.call("Medicine", "Medizin"),
			mk.call("Mysticism", "Mystik"),
			mk.call("Monotheism", "Monotheismus"),
		],
		"",
		"[b]Einheiten-Klassen:[/b] Kaserne (Keule/Axt/Schleuder/Schwert) | Schießanlage (Bogen/Komposit/Streitwagen-Bog./Ber. Bog.) | Stall (Späher/Streitwagen/Kavallerie/Kriegselefant) | Akademie (Hoplit) | Belagerung (Katapult/Ballista) | Tempel (Priester) | Hafen (Fischer/Handel/Galeere/Trireme/Transport)",
	]
	_tech_scroll_label.text = "\n".join(lines)


# --- Top Bar & Multiplayer Callbacks ---

func _on_idle_pressed() -> void:
	_select_next_idle_villager()


func _on_speed_pressed() -> void:
	_speed_idx = (_speed_idx + 1) % 3
	_update_speed_button_label()


func _on_pause_pressed() -> void:
	_paused = not _paused
	pause_btn.text = "Weiter" if _paused else "Pause"


func _on_tech_tree_pressed() -> void:
	_tech_panel.visible = not _tech_panel.visible
	if _tech_panel.visible:
		_refresh_tech_tree_panel()


func _on_diplomacy_pressed() -> void:
	_diplo_panel.visible = not _diplo_panel.visible
	if _diplo_panel.visible:
		_refresh_diplomacy_panel()


func _on_theme_pressed() -> void:
	theme_loader.toggle_theme()
	theme_btn.text = theme_loader.theme_display_label()
	audio_mgr.set_0ad_mode(theme_loader.is_0ad())
	audio_mgr.play_sfx("UnitSelect")


func _on_music_pressed() -> void:
	var on := audio_mgr.toggle_music()
	music_btn.text = "Musik: AN" if on else "Musik: AUS"


func _on_new_skirmish_pressed() -> void:
	_setup_panel.visible = not _setup_panel.visible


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
	_read_setup_from_ui()
	bridge.create_lobby_json("AoE 1 Custom Match", JSON.stringify(_current_setup))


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
		_setup_panel.visible = false
		banner_label.visible = false
		_sync_map_from_bridge()
		_center_camera_on_player_base()
		status_label.text = "Multiplayer-Match aktiv!"
	elif parsed.has("Error"):
		status_label.text = "Fehler: %s" % str(parsed["Error"]["message"])
