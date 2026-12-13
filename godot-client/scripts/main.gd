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

@onready var top_bar_bg: ColorRect = $CanvasLayer/TopBarBg
@onready var top_bar: HBoxContainer = $CanvasLayer/TopBar
@onready var hud_label: Label = $CanvasLayer/TopBar/HudLabel
@onready var idle_btn: Button = $CanvasLayer/TopBar/IdleBtn
@onready var speed_btn: Button = $CanvasLayer/TopBar/SpeedBtn
@onready var pause_btn: Button = $CanvasLayer/TopBar/PauseBtn
@onready var tech_btn: Button = $CanvasLayer/TopBar/TechBtn
@onready var diplo_btn: Button = $CanvasLayer/TopBar/DiploBtn
@onready var theme_btn: Button = $CanvasLayer/TopBar/ThemeBtn
@onready var music_btn: Button = $CanvasLayer/TopBar/MusicBtn
@onready var new_game_btn: Button = $CanvasLayer/TopBar/NewGameBtn
@onready var mp_toggle_btn: Button = $CanvasLayer/TopBar/MpToggleBtn
@onready var objective_label: Label = $CanvasLayer/ObjectiveLabel
@onready var hover_panel: PanelContainer = $CanvasLayer/HoverTooltip
@onready var hover_label: Label = $CanvasLayer/HoverTooltip/HoverLabel

@onready var bottom_bar: PanelContainer = $CanvasLayer/BottomBar
@onready var left_info: VBoxContainer = $CanvasLayer/BottomBar/HBox/LeftInfo
@onready var selection_label: Label = $CanvasLayer/BottomBar/HBox/LeftInfo/SelectionLabel
@onready var hint_label: Label = $CanvasLayer/BottomBar/HBox/LeftInfo/HintLabel
@onready var action_scroll: ScrollContainer = $CanvasLayer/BottomBar/HBox/ActionScroll
@onready var action_grid: GridContainer = $CanvasLayer/BottomBar/HBox/ActionScroll/ActionGrid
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
var _command_mode: String = ""  # "", "attack_move", "patrol", "unload", "rally"
var _control_groups: Dictionary = {}  # key 1..9 -> Array[int]
var _civ_catalog: Array = []
var _screenshot_path: String = ""
var _screenshot_frames: int = 0
var _screenshot_open_setup: bool = false

# Touch / Mobile UI & Gesture State
var _is_touch_ui: bool = false
var _touches: Dictionary = {}  # finger_id -> Vector2 (viewport coords)
var _touch_primary_id: int = -1
var _touch_start_screen: Vector2 = Vector2.ZERO
var _touch_start_world: Vector2 = Vector2.ZERO
var _touch_start_ms: int = 0
var _touch_dragged: bool = false
var _touch_long_pressed: bool = false
var _touch_was_pinching: bool = false
var _touch_box_mode: bool = false
var _pinch_prev_dist: float = 0.0
var _pinch_prev_center: Vector2 = Vector2.ZERO
var _last_tap_ms: int = 0
var _last_tap_screen: Vector2 = Vector2.ZERO
var _last_tap_unit_kind: String = ""
var _delete_confirm_until_ms: int = 0
var _toast_hide_at_ms: int = 0

# Mobile HUD widgets
var _mobile_base_btn: Button
var _mobile_menu_btn: Button
var _mobile_menu_panel: PanelContainer
var _mobile_theme_btn: Button
var _mobile_music_btn: Button
var _touch_rail: VBoxContainer
var _box_select_btn: Button
var _deselect_btn: Button
var _touch_confirm_bar: PanelContainer
var _touch_confirm_lbl: Label
var _touch_confirm_ok_btn: Button
var _touch_toast_panel: PanelContainer
var _touch_toast_lbl: Label
var _mobile_btn_style_normal: StyleBoxFlat
var _mobile_btn_style_active: StyleBoxFlat
var _mobile_btn_style_ok: StyleBoxFlat
var _mobile_btn_style_danger: StyleBoxFlat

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


func _detect_touch_environment() -> bool:
	var user_args := OS.get_cmdline_user_args()
	if user_args.has("--desktop"):
		return false
	if user_args.has("--touch"):
		return true
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func _ready() -> void:
	_is_touch_ui = _detect_touch_environment()
	camera.touch_mode = _is_touch_ui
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

	if _is_touch_ui:
		_build_mobile_ui()
		camera.set_zoom_immediate(1.35)
		get_viewport().size_changed.connect(_apply_responsive_layout)
		_apply_responsive_layout()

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
	_touch_box_mode = false
	_delete_confirm_until_ms = 0
	banner_label.visible = false
	_setup_panel.visible = false
	_diplo_panel.visible = false
	_tech_panel.visible = false
	if _mobile_menu_panel != null:
		_mobile_menu_panel.visible = false
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_cancel_build_ghost()

	_speed_idx = int(_current_setup.get("game_speed", 1))
	_update_speed_button_label()
	bridge.start_skirmish_json(JSON.stringify(_current_setup))
	_sync_map_from_bridge()
	_center_camera_on_player_base()
	_rebuild_action_panel(true)
	_update_touch_controls_ui()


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

	if _is_touch_ui:
		_process_touch_timers()
		_update_touch_controls_ui()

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
	idle_btn.text = ("Frei: %d" % idle_vils) if _is_touch_ui else ("Frei: %d [.]" % idle_vils)

	var obj_parts: Array[String] = []
	if _paused:
		obj_parts.append("== PAUSIERT ==" if _is_touch_ui else "== PAUSIERT (F3 zum Fortsetzen) ==")
	if not _command_mode.is_empty() and not _is_touch_ui:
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
			if _is_touch_ui:
				hud_label.text = "N:%d  H:%d  G:%d  S:%d | %d/%d | %s | %02d:%02d" % [
					int(p["food"]),
					int(p["wood"]),
					int(p["gold"]),
					int(p["stone"]),
					int(p["pop_current"]),
					int(p["pop_capacity"]),
					_age_label(str(p["age"])),
					mm,
					ss,
				]
			else:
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
	var mobile_menu_open := _mobile_menu_panel != null and _mobile_menu_panel.visible
	return mp_panel.visible or _setup_panel.visible or _diplo_panel.visible or _tech_panel.visible or mobile_menu_open


func _update_hover_tooltip() -> void:
	if _is_touch_ui or _latest_snapshot.is_empty() or renderer.build_ghost_kind >= 0 or _any_modal_open():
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


func _describe_entity_at(world_pos: Vector2, touch_mode: bool = false) -> String:
	var local_team := _local_player_team()
	var unit_r := _touch_unit_hit_radius() if touch_mode else 26.0
	var res_r := _touch_resource_hit_radius() if touch_mode else 32.0
	for u in _latest_snapshot.get("units", []):
		var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			var enemy := _player_team(int(u["owner"])) != local_team
			var suffix := (" | Feind" if touch_mode else " | Rechtsklick: Angreifen / Bekehren") if enemy else ""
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
		if rpos.distance_to(world_pos) <= res_r or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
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
		if apos.distance_to(world_pos) <= res_r:
			return "Antikes Artefakt — Halte Einheiten hier (%ds bis Artefakt-Sieg!)" % int(a.get("remaining_secs", 120))

	for b in _latest_snapshot.get("buildings", []):
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := IsoRenderer.tile_to_iso(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
		if bpos.distance_to(world_pos) <= maxf(fp * 22.0, unit_r):
			var enemy := _player_team(int(b["owner"])) != local_team
			var hint := ""
			if not touch_mode:
				hint = " | Rechtsklick: Angreifen" if enemy else (" | Rechtsklick mit Arbeiter: Reparieren" if int(b["hp"]) < int(b["max_hp"]) else "")
			elif enemy:
				hint = " | Feind"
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
	if renderer.build_ghost_kind < 0 or _is_touch_ui:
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

	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_handle_touch_event(event)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var world_pos := get_global_mouse_position()

		# Attack-Move / Patrol / Transport Unload / Rally target click
		if not _command_mode.is_empty():
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_execute_command_mode_at(world_pos)
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				_command_mode = ""
			return

		if renderer.build_ghost_kind >= 0:
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile := IsoRenderer.iso_to_tile(world_pos)
				renderer.build_ghost_tile = tile
				renderer.build_ghost_valid = bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y)
				_confirm_build_placement(Input.is_key_pressed(KEY_SHIFT))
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
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var cur := get_global_mouse_position()
		renderer.drag_box_rect = Rect2(_drag_start_world, cur - _drag_start_world).abs()


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen_pos


func _is_screen_pos_over_hud(screen_pos: Vector2) -> bool:
	if top_bar_bg != null and top_bar_bg.visible and top_bar_bg.get_global_rect().has_point(screen_pos):
		return true
	if bottom_bar != null and bottom_bar.visible and bottom_bar.get_global_rect().has_point(screen_pos):
		return true
	if _touch_rail != null and _touch_rail.visible and _touch_rail.get_global_rect().has_point(screen_pos):
		return true
	if _touch_confirm_bar != null and _touch_confirm_bar.visible and _touch_confirm_bar.get_global_rect().has_point(screen_pos):
		return true
	return false


func _execute_command_mode_at(world_pos: Vector2) -> void:
	var tile := IsoRenderer.iso_to_tile(world_pos)
	var packed := PackedInt32Array(renderer.selected_unit_ids)
	if _command_mode == "rally" and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		renderer.add_command_marker(world_pos, Color(0.25, 0.90, 1.0))
		audio_mgr.play_sfx("UnitMove")
		_command_mode = ""
		return
	if _command_mode == "attack_move" and not packed.is_empty():
		bridge.issue_attack_move(packed, tile.x, tile.y)
		renderer.add_command_marker(world_pos, Color(1.0, 0.30, 0.25))
	elif _command_mode == "patrol" and not packed.is_empty():
		bridge.issue_patrol(packed, tile.x, tile.y)
		renderer.add_command_marker(world_pos, Color(0.35, 0.85, 1.0))
	elif _command_mode == "unload" and not packed.is_empty():
		bridge.issue_unload_transport(packed[0], tile.x, tile.y)
		renderer.add_command_marker(world_pos, Color(0.25, 0.95, 0.85))
	audio_mgr.play_sfx("UnitMove")
	_command_mode = ""


func _confirm_build_placement(keep_walls: bool = false) -> bool:
	if renderer.build_ghost_kind < 0:
		return false
	var tile := renderer.build_ghost_tile
	if not bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y):
		renderer.build_ghost_valid = false
		if _is_touch_ui:
			_show_touch_toast("Hier kann nicht gebaut werden (blockiert / zu wenig Platz)")
		return false
	var builders := _selected_villager_ids()
	if builders.is_empty():
		_cancel_build_ghost()
		return false
	bridge.issue_construct_building(PackedInt32Array(builders), renderer.build_ghost_kind, tile.x, tile.y)
	var fp := float(renderer.build_ghost_footprint)
	var center := IsoRenderer.tile_to_iso(float(tile.x) + fp * 0.5, float(tile.y) + fp * 0.5)
	renderer.add_command_marker(center, Color(0.95, 0.85, 0.30))
	audio_mgr.play_sfx("BuildHammer")
	if not (renderer.build_ghost_kind == 10 and keep_walls):
		_cancel_build_ghost()
	else:
		# For wall chains on touch, keep ghost ready for next segment
		renderer.build_ghost_valid = false
	return true


func _handle_touch_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _is_screen_pos_over_hud(st.position):
				return
			_touches[st.index] = st.position
			if _touches.size() == 1:
				_touch_primary_id = st.index
				_touch_start_screen = st.position
				_touch_start_world = _screen_to_world(st.position)
				_touch_start_ms = Time.get_ticks_msec()
				_touch_dragged = false
				_touch_long_pressed = false
				_touch_was_pinching = false
				if _touch_box_mode and renderer.build_ghost_kind < 0 and _command_mode.is_empty():
					renderer.drag_box_active = true
					renderer.drag_box_rect = Rect2(_touch_start_world, Vector2.ZERO)
			elif _touches.size() == 2:
				_touch_was_pinching = true
				_touch_dragged = true
				_touch_long_pressed = false
				renderer.drag_box_active = false
				var pts := _touches.values()
				var p0: Vector2 = pts[0]
				var p1: Vector2 = pts[1]
				_pinch_prev_dist = p0.distance_to(p1)
				_pinch_prev_center = (p0 + p1) * 0.5
		else:
			if not _touches.has(st.index):
				return
			var was_single := (_touches.size() == 1 and st.index == _touch_primary_id and not _touch_was_pinching)
			_touches.erase(st.index)
			if _touches.size() < 2:
				_pinch_prev_dist = 0.0
			if was_single:
				var end_world := _screen_to_world(st.position)
				if _touch_box_mode and renderer.drag_box_active:
					renderer.drag_box_active = false
					var sel_rect := Rect2(_touch_start_world, end_world - _touch_start_world).abs()
					_select_in_rect(sel_rect, true)
					_touch_box_mode = false
					_rebuild_action_panel(true)
				elif not _touch_dragged and not _touch_long_pressed:
					_handle_touch_tap(end_world, st.position)
				_touch_primary_id = -1
			elif _touches.is_empty():
				_touch_primary_id = -1
				_touch_was_pinching = false
				renderer.drag_box_active = false

	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touches.has(sd.index):
			return
		_touches[sd.index] = sd.position

		if _touches.size() >= 2:
			_touch_was_pinching = true
			_touch_dragged = true
			renderer.drag_box_active = false
			var pts := _touches.values()
			var p0: Vector2 = pts[0]
			var p1: Vector2 = pts[1]
			var cur_dist := p0.distance_to(p1)
			var cur_center := (p0 + p1) * 0.5
			if _pinch_prev_dist > 12.0 and cur_dist > 12.0:
				var factor := cur_dist / _pinch_prev_dist
				camera.zoom_by_factor(factor, cur_center)
				camera.pan_by_screen_delta(cur_center - _pinch_prev_center)
			_pinch_prev_dist = cur_dist
			_pinch_prev_center = cur_center
			return

		if sd.index != _touch_primary_id or _touch_was_pinching:
			return

		var move_dist := sd.position.distance_to(_touch_start_screen)
		if renderer.build_ghost_kind >= 0:
			if move_dist > 12.0:
				_touch_dragged = true
				var world_p := _screen_to_world(sd.position)
				var tile := IsoRenderer.iso_to_tile(world_p)
				renderer.build_ghost_tile = tile
				renderer.build_ghost_valid = bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y)
			return

		if _touch_box_mode and renderer.drag_box_active:
			if move_dist > 8.0:
				_touch_dragged = true
			var cur_world := _screen_to_world(sd.position)
			renderer.drag_box_rect = Rect2(_touch_start_world, cur_world - _touch_start_world).abs()
			return

		if move_dist > 14.0:
			_touch_dragged = true
			camera.pan_by_screen_delta(sd.relative)


func _process_touch_timers() -> void:
	var now := Time.get_ticks_msec()
	if _touch_toast_panel != null and _touch_toast_panel.visible and now >= _toast_hide_at_ms:
		_touch_toast_panel.visible = false

	if _touches.size() == 1 and _touch_primary_id >= 0 and not _touch_dragged and not _touch_long_pressed and not _touch_was_pinching:
		if renderer.build_ghost_kind < 0 and _command_mode.is_empty() and not _touch_box_mode and not _any_modal_open():
			if now - _touch_start_ms >= 420:
				_touch_long_pressed = true
				var world_pos := _screen_to_world(_touch_start_screen)
				if not renderer.selected_unit_ids.is_empty() or renderer.selected_building_id >= 0:
					_issue_right_click_command(world_pos, true)
					if renderer.selected_unit_ids.is_empty() and renderer.selected_building_id >= 0:
						_show_touch_toast("Sammelpunkt gesetzt!")
				else:
					var tip := _describe_entity_at(world_pos, true)
					if not tip.is_empty():
						_show_touch_toast(tip)


func _handle_touch_tap(world_pos: Vector2, screen_pos: Vector2) -> void:
	# 1. Active targeted command mode (Attack-Move, Patrol, Unload, Rally)
	if not _command_mode.is_empty():
		_execute_command_mode_at(world_pos)
		return

	# 2. Active build placement mode: 1st tap previews tile, 2nd tap on same valid tile confirms!
	if renderer.build_ghost_kind >= 0:
		var tile := IsoRenderer.iso_to_tile(world_pos)
		if tile == renderer.build_ghost_tile and renderer.build_ghost_valid:
			_confirm_build_placement(true)
		else:
			renderer.build_ghost_tile = tile
			renderer.build_ghost_valid = bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y)
			audio_mgr.play_sfx("UnitSelect")
		return

	var local_pid := bridge.get_local_player_id()
	var local_team := _local_player_team()
	var unit_r := _touch_unit_hit_radius()
	var res_r := _touch_resource_hit_radius()
	var now := Time.get_ticks_msec()

	# Find nearest unit & building at tap position
	var hit_unit: Dictionary = {}
	var best_u_dist := unit_r
	for u in _latest_snapshot.get("units", []):
		var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		var d := upos.distance_to(world_pos)
		if d < best_u_dist:
			best_u_dist = d
			hit_unit = u

	var hit_building: Dictionary = {}
	var best_b_dist := 999999.0
	for b in _latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm":
			continue
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := IsoRenderer.tile_to_iso(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
		var max_r := maxf(fp * 24.0, unit_r)
		var d := bpos.distance_to(world_pos)
		if d <= max_r and d < best_b_dist:
			best_b_dist = d
			hit_building = b

	# 3. Smart Context Tap when OWN UNITS are currently selected
	if not renderer.selected_unit_ids.is_empty():
		var packed := PackedInt32Array(renderer.selected_unit_ids)
		var priests := _selected_unit_ids_of("Priest")
		var vils := _selected_villager_ids()
		var fishers := _selected_unit_ids_of("FishingBoat")
		var traders := _selected_unit_ids_of("TradeBoat")

		if not hit_unit.is_empty():
			var u_owner := int(hit_unit["owner"])
			var u_id := int(hit_unit["id"])
			var u_kind := str(hit_unit["kind"])
			var is_enemy := _player_team(u_owner) != local_team
			var upos := IsoRenderer.tile_to_iso(float(hit_unit["pos_x_milli"]) / 1000.0, float(hit_unit["pos_y_milli"]) / 1000.0)
			if is_enemy:
				if not priests.is_empty():
					bridge.issue_heal_or_convert(PackedInt32Array(priests), u_id)
					audio_mgr.play_sfx("PriestConvert")
				else:
					bridge.issue_attack_target(packed, u_id)
					audio_mgr.play_sfx("AttackHit")
				renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				return
			elif u_owner == local_pid:
				# Board friendly TransportShip if non-ship units are selected
				if u_kind == "TransportShip" and not renderer.selected_unit_ids.has(u_id):
					bridge.issue_load_transport(packed, u_id)
					renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
					audio_mgr.play_sfx("UnitMove")
					return
				# Heal friendly wounded unit if Priest is selected
				if not priests.is_empty() and int(hit_unit["hp"]) < int(hit_unit["max_hp"]) and not renderer.selected_unit_ids.has(u_id):
					bridge.issue_heal_or_convert(PackedInt32Array(priests), u_id)
					renderer.add_command_marker(upos, Color(0.30, 1.0, 0.45))
					audio_mgr.play_sfx("PriestHeal")
					return
				# Double-tap own unit -> select all visible own units of same type!
				if _is_double_tap_same_unit(now, screen_pos, u_kind):
					_select_all_visible_units_of_kind(u_kind)
					return
				_select_single_own_unit(u_id, u_kind, now, screen_pos)
				return

		if not hit_building.is_empty():
			var b_owner := int(hit_building["owner"])
			var b_id := int(hit_building["id"])
			var b_kind := str(hit_building["kind"])
			var is_enemy := _player_team(b_owner) != local_team
			var bt: Dictionary = hit_building["tile"]
			var fp := float(hit_building.get("footprint", 2))
			var bpos := IsoRenderer.tile_to_iso(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
			if is_enemy:
				if not priests.is_empty():
					bridge.issue_heal_or_convert(PackedInt32Array(priests), b_id)
					audio_mgr.play_sfx("PriestConvert")
				else:
					bridge.issue_attack_target(packed, b_id)
					audio_mgr.play_sfx("AttackHit")
				renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				return
			if b_kind == "Dock" and not traders.is_empty():
				bridge.issue_trade_dock(PackedInt32Array(traders), b_id)
				renderer.add_command_marker(bpos, Color(1.0, 0.82, 0.25))
				audio_mgr.play_sfx("MarketTrade")
				return
			if b_owner == local_pid:
				if not vils.is_empty() and (int(hit_building["hp"]) < int(hit_building["max_hp"]) or int(hit_building.get("build_percent", 100)) < 100):
					bridge.issue_repair_building(PackedInt32Array(vils), b_id)
					renderer.add_command_marker(bpos, Color(0.95, 0.85, 0.30))
					audio_mgr.play_sfx("BuildHammer")
					return
				renderer.selected_unit_ids = []
				renderer.selected_building_id = b_id
				_delete_confirm_until_ms = 0
				audio_mgr.play_sfx("UnitSelect")
				_rebuild_action_panel(true)
				return

		# Tap a resource with Villagers / FishingBoats -> Gather!
		var gatherers: Array[int] = vils + fishers
		if not gatherers.is_empty():
			var best_rid := -1
			var best_rpos := world_pos
			var best_dist := res_r
			for r in _latest_snapshot.get("resources", []):
				var rt: Dictionary = r["tile"]
				var rpos := IsoRenderer.tile_to_iso(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
				var d := rpos.distance_to(world_pos)
				if d < best_dist:
					best_dist = d
					best_rid = int(r["id"])
					best_rpos = rpos
			if best_rid >= 0:
				bridge.issue_gather_resource(PackedInt32Array(gatherers), best_rid)
				renderer.add_command_marker(best_rpos, Color(1.0, 0.84, 0.25))
				audio_mgr.play_sfx("UnitMove")
				return

		# Tap empty ground/water -> Move / Sail!
		var tile := IsoRenderer.iso_to_tile(world_pos)
		bridge.issue_move_units(packed, tile.x, tile.y)
		renderer.add_command_marker(world_pos, Color(0.30, 1.0, 0.45))
		audio_mgr.play_sfx("UnitMove")
		return

	# 4. Nothing or a building selected -> Select own unit / own building / Deselect or inspect
	if not hit_unit.is_empty() and int(hit_unit["owner"]) == local_pid:
		var u_id := int(hit_unit["id"])
		var u_kind := str(hit_unit["kind"])
		if _is_double_tap_same_unit(now, screen_pos, u_kind):
			_select_all_visible_units_of_kind(u_kind)
			return
		_select_single_own_unit(u_id, u_kind, now, screen_pos)
		return

	if not hit_building.is_empty() and int(hit_building["owner"]) == local_pid:
		renderer.selected_unit_ids = []
		renderer.selected_building_id = int(hit_building["id"])
		_delete_confirm_until_ms = 0
		audio_mgr.play_sfx("UnitSelect")
		_rebuild_action_panel(true)
		return

	if renderer.selected_building_id >= 0:
		renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		_rebuild_action_panel(true)
		return

	var info := _describe_entity_at(world_pos, true)
	if not info.is_empty():
		_show_touch_toast(info)


func _touch_unit_hit_radius() -> float:
	return clampf(38.0 / maxf(camera.zoom.x, 0.45), 28.0, 62.0)


func _touch_resource_hit_radius() -> float:
	return clampf(50.0 / maxf(camera.zoom.x, 0.45), 40.0, 74.0)


func _is_double_tap_same_unit(now_ms: int, screen_pos: Vector2, kind_name: String) -> bool:
	return (now_ms - _last_tap_ms) <= 380 and screen_pos.distance_to(_last_tap_screen) <= 64.0 and _last_tap_unit_kind == kind_name


func _select_single_own_unit(u_id: int, kind_name: String, now_ms: int, screen_pos: Vector2) -> void:
	renderer.selected_unit_ids = [u_id]
	renderer.selected_building_id = -1
	_delete_confirm_until_ms = 0
	_last_tap_ms = now_ms
	_last_tap_screen = screen_pos
	_last_tap_unit_kind = kind_name
	audio_mgr.play_sfx("UnitSelect")
	_rebuild_action_panel(true)


func _select_all_visible_units_of_kind(kind_name: String) -> void:
	var local_pid := bridge.get_local_player_id()
	var vp_size := get_viewport_rect().size / maxf(camera.zoom.x, 0.01)
	var vis := Rect2(camera.position - vp_size * 0.5, vp_size)
	var picked: Array[int] = []
	for u in _latest_snapshot.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == kind_name:
			var upos := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
			if vis.has_point(upos):
				picked.append(int(u["id"]))
	if not picked.is_empty():
		renderer.selected_unit_ids = picked
		renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		_last_tap_ms = 0
		audio_mgr.play_sfx("UnitSelect")
		_rebuild_action_panel(true)
		_show_touch_toast("%d× %s ausgewählt" % [picked.size(), kind_name])


func _show_touch_toast(msg: String) -> void:
	if _touch_toast_panel == null or _touch_toast_lbl == null or msg.is_empty():
		return
	_touch_toast_lbl.text = msg
	_touch_toast_panel.visible = true
	_toast_hide_at_ms = Time.get_ticks_msec() + 2600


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


func _select_in_rect(rect: Rect2, touch_mode: bool = false) -> void:
	var local_pid := bridge.get_local_player_id()
	var picked: Array[int] = []
	var click_mode := rect.size.length() < (18.0 if touch_mode else 10.0)
	var unit_r := _touch_unit_hit_radius() if touch_mode else 28.0

	for u in _latest_snapshot.get("units", []):
		if int(u["owner"]) != local_pid:
			continue
		var p := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if click_mode:
			if p.distance_to(rect.position) <= unit_r:
				picked.append(int(u["id"]))
				break
		elif rect.has_point(p):
			picked.append(int(u["id"]))

	if not picked.is_empty():
		renderer.selected_unit_ids = picked
		renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		audio_mgr.play_sfx("UnitSelect")
		return

	if click_mode:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["owner"]) != local_pid:
				continue
			var t: Dictionary = b["tile"]
			var fp := float(b.get("footprint", 2))
			var center := IsoRenderer.tile_to_iso(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
			if center.distance_to(rect.position) <= maxf(fp * 24.0, unit_r):
				renderer.selected_unit_ids = []
				renderer.selected_building_id = int(b["id"])
				_delete_confirm_until_ms = 0
				audio_mgr.play_sfx("UnitSelect")
				return

	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_delete_confirm_until_ms = 0


func _issue_right_click_command(world_pos: Vector2, touch_mode: bool = false) -> void:
	var tile := IsoRenderer.iso_to_tile(world_pos)
	var unit_r := _touch_unit_hit_radius() if touch_mode else 28.0
	var res_r := _touch_resource_hit_radius() if touch_mode else 44.0

	if renderer.selected_unit_ids.is_empty() and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		renderer.add_command_marker(world_pos, Color(0.25, 0.90, 1.0))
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
		if upos.distance_to(world_pos) <= unit_r:
			var is_enemy := _player_team(int(u["owner"])) != local_team
			if not is_enemy and int(u["owner"]) == local_pid and str(u["kind"]) == "TransportShip":
				bridge.issue_load_transport(packed, int(u["id"]))
				renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
				audio_mgr.play_sfx("UnitMove")
				return
			if not priests.is_empty():
				bridge.issue_heal_or_convert(PackedInt32Array(priests), int(u["id"]))
				renderer.add_command_marker(upos, Color(1.0, 0.30, 0.25) if is_enemy else Color(0.30, 1.0, 0.45))
				audio_mgr.play_sfx("PriestConvert" if is_enemy else "PriestHeal")
				return
			if is_enemy:
				bridge.issue_attack_target(packed, int(u["id"]))
				renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				audio_mgr.play_sfx("AttackHit")
				return

	# 2. Right-click a building (TradeBoat -> Dock trade! Enemy -> Attack/Convert! Damaged friendly -> Repair!)
	for b in _latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm":
			continue
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := IsoRenderer.tile_to_iso(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var is_enemy := _player_team(int(b["owner"])) != local_team
			if str(b["kind"]) == "Dock" and not traders.is_empty():
				bridge.issue_trade_dock(PackedInt32Array(traders), int(b["id"]))
				renderer.add_command_marker(bpos, Color(1.0, 0.84, 0.25))
				audio_mgr.play_sfx("MarketTrade")
				return
			if is_enemy:
				if not priests.is_empty():
					bridge.issue_heal_or_convert(PackedInt32Array(priests), int(b["id"]))
					audio_mgr.play_sfx("PriestConvert")
				else:
					bridge.issue_attack_target(packed, int(b["id"]))
					audio_mgr.play_sfx("AttackHit")
				renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				return
			elif not vils.is_empty() and (int(b["hp"]) < int(b["max_hp"]) or int(b.get("build_percent", 100)) < 100):
				bridge.issue_repair_building(PackedInt32Array(vils), int(b["id"]))
				renderer.add_command_marker(bpos, Color(0.95, 0.85, 0.30))
				audio_mgr.play_sfx("BuildHammer")
				return

	# 3. Right-click a resource (Villagers or FishingBoats)
	var gatherers: Array[int] = vils + fishers
	if not gatherers.is_empty():
		var best_rid := -1
		var best_rpos := world_pos
		var best_dist := res_r
		for r in _latest_snapshot.get("resources", []):
			var rt: Dictionary = r["tile"]
			var rpos := IsoRenderer.tile_to_iso(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
			var d := rpos.distance_to(world_pos)
			if d < best_dist:
				best_dist = d
				best_rid = int(r["id"])
				best_rpos = rpos
		if best_rid >= 0:
			bridge.issue_gather_resource(PackedInt32Array(gatherers), best_rid)
			renderer.add_command_marker(best_rpos, Color(1.0, 0.84, 0.25))
			audio_mgr.play_sfx("UnitMove")
			return

	# 4. Otherwise Move / Sail!
	bridge.issue_move_units(packed, tile.x, tile.y)
	renderer.add_command_marker(world_pos, Color(0.30, 1.0, 0.45))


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
	_command_mode = ""
	if _is_touch_ui:
		var base_tile := IsoRenderer.iso_to_tile(camera.position)
		var vils := _selected_villager_ids()
		if not vils.is_empty():
			for u in _latest_snapshot.get("units", []):
				if int(u["id"]) == vils[0]:
					base_tile = Vector2i(int(float(u["pos_x_milli"]) / 1000.0), int(float(u["pos_y_milli"]) / 1000.0))
					break
		# Pick a nearby valid tile automatically for instant preview
		var chosen := base_tile
		var found_valid := false
		for off in [Vector2i(2, 1), Vector2i(-2, 1), Vector2i(1, 2), Vector2i(2, -2), Vector2i(-2, -2), Vector2i(0, 3), Vector2i(3, 0), Vector2i(0, 0)]:
			var cand: Vector2i = base_tile + off
			if bridge.can_place_building(kind_idx, cand.x, cand.y):
				chosen = cand
				found_valid = true
				break
		renderer.build_ghost_tile = chosen
		renderer.build_ghost_valid = found_valid
		hint_label.text = "Bauplatz auf Karte antippen/ziehen, dann 'Bauen' tippen"
	else:
		hint_label.text = "Bauplatz wählen: Linksklick baut | Rechtsklick/ESC Abbruch | Hafen an Küste platzieren"


func _cancel_build_ghost() -> void:
	var was_active := renderer.build_ghost_kind >= 0
	renderer.build_ghost_kind = -1
	if was_active:
		_rebuild_action_panel(true)


func _trigger_delete_selected_with_confirm() -> void:
	var now := Time.get_ticks_msec()
	if _is_touch_ui and now > _delete_confirm_until_ms:
		_delete_confirm_until_ms = now + 3500
		_show_touch_toast("Nochmals 'Löschen' tippen zum Bestätigen")
		_rebuild_action_panel(true)
		return
	_delete_confirm_until_ms = 0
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
		hint_label.text = "Tippe Ressource zum Sammeln, Boden zum Bewegen oder wähle Gebäude." if _is_touch_ui else "Sammeln: Beeren, Gazellen/Elefanten, Fisch, Felder, Holz, Gold, Stein | [Del] Löschen"
		_add_action_button(">> Militär" if (_is_touch_ui and _build_page == 0) else ("<< Wirtschaft" if _is_touch_ui else (">> Militär-Bauten" if _build_page == 0 else "<< Wirtschaft/Hafen")), func() -> void:
			_build_page = 1 - _build_page
			_rebuild_action_panel(true)
		)
		var menu := BUILD_ECON if _build_page == 0 else BUILD_MIL
		for binfo in menu:
			var idx: int = int(binfo["idx"])
			var fp: int = int(binfo["fp"])
			_add_action_button(_format_action_label(str(binfo["label"])), func() -> void: _begin_build_ghost(idx, fp))
		if _is_touch_ui:
			_add_action_button("Stopp", func() -> void: bridge.issue_stop_units(packed_sel))
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm())
	elif ctx.begins_with("priest:"):
		selection_label.text = "Priester (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Tippe verwundeten Freund = Heilen | Feind = Bekehren" if _is_touch_ui else "Rechtsklick Freund = Heilen | Feind = Bekehren (mit Monotheismus auch Gebäude!)"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel))
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: _command_mode = "patrol")
		if _is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm())
	elif ctx.begins_with("transport:"):
		selection_label.text = "Transportschiff (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Landeinheit wählen & Schiff antippen zum Einsteigen | 'Ausladen' für Küste" if _is_touch_ui else "Landeinheiten rechtsklicken auf Schiff zum Einsteigen | Klicke 'Ausladen' für Küste"
		_add_action_button("Truppen\nausladen", func() -> void: _command_mode = "unload")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel))
		if _is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm())
	elif ctx.begins_with("military:"):
		selection_label.text = "Militär / Flotte (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Tippe Boden = Marsch | Feind = Angriff | Doppel-Tippen = Alle gleichen Typs" if _is_touch_ui else "Hotkeys: [A] Angriff-Marsch | [P] Patrouille | [S] Stopp | [Strg+1..9] Gruppe | [Del] Auflösen"
		_add_action_button(_format_action_label("Angriff-Marsch [A]"), func() -> void: _command_mode = "attack_move")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: _command_mode = "patrol")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel))
		_add_action_button("Haltung:\nAggressiv", func() -> void: bridge.issue_set_stance(packed_sel, 0))
		_add_action_button("Haltung:\nDefensiv", func() -> void: bridge.issue_set_stance(packed_sel, 1))
		_add_action_button("Haltung:\nStandhaft", func() -> void: bridge.issue_set_stance(packed_sel, 2))
		_add_action_button("Haltung:\nKein Angriff", func() -> void: bridge.issue_set_stance(packed_sel, 3))
		if _is_touch_ui:
			var del_txt := "Sicher?\nAuflösen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Auflösen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm())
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
			if _is_touch_ui:
				var del_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Abreißen"
				_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm())
			return
		hint_label.text = "Tippe 'Sammelpunkt' (oder lange auf Karte drücken) für Zielpunkt." if _is_touch_ui else "Rechtsklick auf Karte setzt Sammelpunkt | [Del] Gebäude abreißen"
		if qlen > 0:
			_add_action_button("Abbrechen\n(Erstattung)", func() -> void: bridge.issue_cancel_train(bid, 0))
		match bkind:
			"TownCenter":
				_add_action_button(_format_action_label("Dorfbewohner\n50N [V]"), func() -> void: bridge.issue_train_unit(bid, 0))
				_add_action_button(_format_action_label("Zeitalter +\n500/800/1k+800G [U]"), func() -> void: bridge.issue_advance_age(bid))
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
		if _is_touch_ui:
			if bkind in ["TownCenter", "Barracks", "ArcheryRange", "Stable", "Dock", "Academy", "Temple", "SiegeWorkshop"]:
				_add_action_button("Sammelpunkt", func() -> void: _command_mode = "rally")
			var del_b_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Abreißen"
			_add_action_button(del_b_txt, func() -> void: _trigger_delete_selected_with_confirm())
	else:
		if _is_touch_ui:
			selection_label.text = "Touch-Steuerung aktiv"
			hint_label.text = "1 Finger: Karte bewegen | 2 Finger: Zoom | Tippen: Wählen & Befehle | 'Rahmen': Gruppe wählen"
		else:
			selection_label.text = "Nichts ausgewählt  |  [.] Freier Arbeiter  |  [H] Basis  |  [F10] Setup"
			hint_label.text = "Tipp: Klicke 'Setup / Neu' um Zeitalter, Gegner-Stärke, Kartentyp (z.B. Inseln/Mittelmeer), Volk & Deathmatch einzustellen!"


func _format_action_label(raw_label: String) -> String:
	if not _is_touch_ui:
		return raw_label
	var out := raw_label
	for tag in [" [F]", " [Q]", " [G]", " [E]", " [D]", " [M]", " [B]", " [R]", " [T]", " [W]", " [X]", " [A]", " [P]", " [S]", " [V]", " [U]"]:
		out = out.replace(tag, "")
	return out


func _add_tech_button(bid: int, tech_idx: int, tech_name: String, label: String, researched: Array) -> void:
	var done := researched.has(tech_name)
	var btn := Button.new()
	btn.text = ("[OK] " + label.split("\n")[0]) if done else label
	btn.disabled = done
	btn.custom_minimum_size = Vector2(150, 62) if _is_touch_ui else Vector2(132, 38)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.pressed.connect(func() -> void:
		bridge.issue_research_tech(bid, tech_idx)
		audio_mgr.play_sfx("UnitSelect")
	)
	action_grid.add_child(btn)


func _add_action_button(label: String, callback: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(150, 62) if _is_touch_ui else Vector2(132, 38)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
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
	vbox.add_theme_constant_override("separation", 10 if _is_touch_ui else 8)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "Age of Empires 1 — Zufallskarte & Gefechts-Einstellungen"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if _is_touch_ui:
		scroll.scroll_deadzone = 16
	vbox.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 2 if _is_touch_ui else 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12 if _is_touch_ui else 10)
	grid.add_theme_constant_override("v_separation", 10 if _is_touch_ui else 6)
	scroll.add_child(grid)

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
	if _is_touch_ui:
		start_btn.custom_minimum_size = Vector2(0, 50)
	start_btn.pressed.connect(_on_apply_setup_and_start)
	btn_row.add_child(start_btn)

	var close_btn := Button.new()
	close_btn.text = "Abbrechen"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _is_touch_ui:
		close_btn.custom_minimum_size = Vector2(0, 50)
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
	if _is_touch_ui:
		opt.custom_minimum_size = Vector2(0, 46)
		opt.mouse_filter = Control.MOUSE_FILTER_PASS
		opt.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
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

	var diplo_scroll := ScrollContainer.new()
	diplo_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diplo_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(diplo_scroll)

	_diplo_list_vbox = VBoxContainer.new()
	_diplo_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diplo_list_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_diplo_list_vbox.add_theme_constant_override("separation", 8 if _is_touch_ui else 4)
	diplo_scroll.add_child(_diplo_list_vbox)

	var close := Button.new()
	close.text = "Schließen"
	if _is_touch_ui:
		close.custom_minimum_size = Vector2(0, 48)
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
			if _is_touch_ui:
				st_btn.custom_minimum_size = Vector2(96, 44)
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
				if _is_touch_ui:
					tbtn.custom_minimum_size = Vector2(78, 44)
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
	if _is_touch_ui:
		close.custom_minimum_size = Vector2(0, 48)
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
	var lbl := theme_loader.theme_display_label()
	theme_btn.text = lbl
	if _mobile_theme_btn != null:
		_mobile_theme_btn.text = lbl
	audio_mgr.set_0ad_mode(theme_loader.is_0ad())
	audio_mgr.play_sfx("UnitSelect")


func _on_music_pressed() -> void:
	var on := audio_mgr.toggle_music()
	var lbl := "Musik: AN" if on else "Musik: AUS"
	music_btn.text = lbl
	if _mobile_music_btn != null:
		_mobile_music_btn.text = lbl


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


# ---------------------------------------------------------------------------
# Mobile / Touch HUD, Theme & Responsive Safe-Area Layout
# ---------------------------------------------------------------------------

func _make_button_style(bg: Color, border: Color, border_w: int = 2, pad_x: int = 12, pad_y: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _create_mobile_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 21

	_mobile_btn_style_normal = _make_button_style(Color(0.16, 0.13, 0.10, 0.94), Color(0.68, 0.55, 0.30, 0.90), 2, 12, 8)
	var sb_hover := _make_button_style(Color(0.22, 0.18, 0.13, 0.96), Color(0.85, 0.70, 0.38, 1.0), 2, 12, 8)
	var sb_pressed := _make_button_style(Color(0.32, 0.25, 0.14, 0.98), Color(1.0, 0.84, 0.42, 1.0), 2, 12, 8)
	var sb_disabled := _make_button_style(Color(0.11, 0.10, 0.09, 0.72), Color(0.35, 0.30, 0.24, 0.65), 1, 12, 8)
	_mobile_btn_style_active = _make_button_style(Color(0.45, 0.33, 0.11, 0.98), Color(1.0, 0.86, 0.35, 1.0), 3, 12, 8)
	_mobile_btn_style_ok = _make_button_style(Color(0.14, 0.42, 0.18, 0.96), Color(0.42, 0.95, 0.48, 1.0), 2, 16, 10)
	_mobile_btn_style_danger = _make_button_style(Color(0.42, 0.13, 0.12, 0.96), Color(0.95, 0.40, 0.36, 1.0), 2, 16, 10)

	for cls in ["Button", "OptionButton"]:
		th.set_stylebox("normal", cls, _mobile_btn_style_normal)
		th.set_stylebox("hover", cls, sb_hover)
		th.set_stylebox("pressed", cls, sb_pressed)
		th.set_stylebox("focus", cls, sb_hover)
		th.set_stylebox("disabled", cls, sb_disabled)
		th.set_font_size("font_size", cls, 20)
		th.set_color("font_color", cls, Color(0.96, 0.93, 0.86))
		th.set_color("font_hover_color", cls, Color(1.0, 0.98, 0.90))
		th.set_color("font_pressed_color", cls, Color(1.0, 0.95, 0.75))
		th.set_color("font_disabled_color", cls, Color(0.55, 0.52, 0.46))

	var panel_sb := _make_button_style(Color(0.10, 0.09, 0.07, 0.95), Color(0.72, 0.58, 0.32, 0.95), 2, 8, 8)
	th.set_stylebox("panel", "PanelContainer", panel_sb)
	th.set_font_size("font_size", "Label", 20)
	th.set_font_size("normal_font_size", "RichTextLabel", 20)
	th.set_font_size("bold_font_size", "RichTextLabel", 21)
	th.set_font_size("font_size", "LineEdit", 20)
	th.set_font_size("font_size", "ItemList", 20)
	th.set_font_size("font_size", "PopupMenu", 22)
	return th


func _build_mobile_ui() -> void:
	var mobile_theme := _create_mobile_theme()

	# 1. Simplify TopBar for touch: keep resource HUD + Idle + Base + Speed + Pause + Menu drawer
	tech_btn.visible = false
	diplo_btn.visible = false
	theme_btn.visible = false
	music_btn.visible = false
	new_game_btn.visible = false
	mp_toggle_btn.visible = false

	_mobile_base_btn = Button.new()
	_mobile_base_btn.text = "Basis"
	_mobile_base_btn.custom_minimum_size = Vector2(88, 50)
	_mobile_base_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UnitSelect")
		_center_camera_on_player_base()
	)
	top_bar.add_child(_mobile_base_btn)
	top_bar.move_child(_mobile_base_btn, idle_btn.get_index() + 1)

	_mobile_menu_btn = Button.new()
	_mobile_menu_btn.text = "Menü"
	_mobile_menu_btn.custom_minimum_size = Vector2(96, 50)
	_mobile_menu_btn.pressed.connect(_on_toggle_mobile_menu)
	top_bar.add_child(_mobile_menu_btn)

	for b in [idle_btn, speed_btn, pause_btn]:
		b.custom_minimum_size = Vector2(92, 50)
	idle_btn.custom_minimum_size = Vector2(108, 50)
	top_bar.add_theme_constant_override("separation", 8)
	hud_label.clip_text = true

	# 2. Build Mobile Menu Drawer Modal
	_mobile_menu_panel = _make_modal_panel(340.0, 220.0)
	var m_margin := MarginContainer.new()
	m_margin.add_theme_constant_override("margin_left", 18)
	m_margin.add_theme_constant_override("margin_right", 18)
	m_margin.add_theme_constant_override("margin_top", 14)
	m_margin.add_theme_constant_override("margin_bottom", 14)
	_mobile_menu_panel.add_child(m_margin)

	var m_vbox := VBoxContainer.new()
	m_vbox.add_theme_constant_override("separation", 12)
	m_margin.add_child(m_vbox)

	var m_title := Label.new()
	m_title.text = "Spiel-Menü & Touch-Hilfe"
	m_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	m_vbox.add_child(m_title)

	var m_grid := GridContainer.new()
	m_grid.columns = 2
	m_grid.add_theme_constant_override("h_separation", 12)
	m_grid.add_theme_constant_override("v_separation", 12)
	m_vbox.add_child(m_grid)

	var add_menu_btn := func(txt: String, cb: Callable) -> Button:
		var btn := Button.new()
		btn.text = txt
		btn.custom_minimum_size = Vector2(0, 56)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			audio_mgr.play_sfx("UnitSelect")
			cb.call()
		)
		m_grid.add_child(btn)
		return btn

	add_menu_btn.call("Gefecht Setup / Neu", func() -> void:
		_mobile_menu_panel.visible = false
		_on_new_skirmish_pressed()
	)
	add_menu_btn.call("Technologiebaum", func() -> void:
		_mobile_menu_panel.visible = false
		_on_tech_tree_pressed()
	)
	add_menu_btn.call("Diplomatie & Tribut", func() -> void:
		_mobile_menu_panel.visible = false
		_on_diplomacy_pressed()
	)
	add_menu_btn.call("Multiplayer (LAN)", func() -> void:
		_mobile_menu_panel.visible = false
		_on_toggle_mp_pressed()
	)
	_mobile_theme_btn = add_menu_btn.call(theme_loader.theme_display_label(), func() -> void:
		_on_theme_pressed()
	)
	_mobile_music_btn = add_menu_btn.call("Musik: AN" if audio_mgr.music_enabled else "Musik: AUS", func() -> void:
		_on_music_pressed()
	)

	var help_lbl := Label.new()
	help_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	help_lbl.text = "Touch-Steuerung: 1 Finger ziehen = Kamera | 2 Finger = Zoom | Tippen = Wählen & Befehle (Sammeln/Angriff/Marsch) | Doppel-Tippen auf Einheit = Alle gleichen Typs | Lange drücken = Befehl/Info | 'Rahmen' = Auswahlbox."
	m_vbox.add_child(help_lbl)

	var m_close := Button.new()
	m_close.text = "Zurück zum Spiel"
	m_close.custom_minimum_size = Vector2(0, 52)
	m_close.pressed.connect(func() -> void: _mobile_menu_panel.visible = false)
	m_vbox.add_child(m_close)

	# 3. Right-side Touch Quick-Action Rail (Box Select, Zoom +/-, Deselect)
	# Always grow inward (left) so toggling "Rahmen: AN" can never clip past the right screen edge.
	_touch_rail = VBoxContainer.new()
	_touch_rail.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_touch_rail.add_theme_constant_override("separation", 10)
	canvas_layer.add_child(_touch_rail)

	_box_select_btn = Button.new()
	_box_select_btn.text = "Rahmen"
	_box_select_btn.custom_minimum_size = Vector2(148, 56)
	_box_select_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box_select_btn.pressed.connect(func() -> void:
		_touch_box_mode = not _touch_box_mode
		audio_mgr.play_sfx("UnitSelect")
		if _touch_box_mode:
			_show_touch_toast("Rahmen-Auswahl aktiv: Ziehe über Einheiten")
		_update_touch_controls_ui()
	)
	_touch_rail.add_child(_box_select_btn)

	var zoom_row := HBoxContainer.new()
	zoom_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_row.add_theme_constant_override("separation", 8)
	_touch_rail.add_child(zoom_row)

	var zoom_in_btn := Button.new()
	zoom_in_btn.text = "+"
	zoom_in_btn.custom_minimum_size = Vector2(68, 52)
	zoom_in_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_in_btn.pressed.connect(func() -> void: camera.zoom_by_factor(1.22))
	zoom_row.add_child(zoom_in_btn)

	var zoom_out_btn := Button.new()
	zoom_out_btn.text = "−"
	zoom_out_btn.custom_minimum_size = Vector2(68, 52)
	zoom_out_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_out_btn.pressed.connect(func() -> void: camera.zoom_by_factor(1.0 / 1.22))
	zoom_row.add_child(zoom_out_btn)

	_deselect_btn = Button.new()
	_deselect_btn.text = "Abwählen"
	_deselect_btn.custom_minimum_size = Vector2(148, 52)
	_deselect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deselect_btn.visible = false
	_deselect_btn.pressed.connect(func() -> void:
		_cancel_build_ghost()
		_command_mode = ""
		_touch_box_mode = false
		_delete_confirm_until_ms = 0
		renderer.selected_unit_ids = []
		renderer.selected_building_id = -1
		audio_mgr.play_sfx("UnitSelect")
		_rebuild_action_panel(true)
		_update_touch_controls_ui()
	)
	_touch_rail.add_child(_deselect_btn)

	# 4. Floating Build / Command Mode Confirm Bar (above BottomBar)
	_touch_confirm_bar = PanelContainer.new()
	_touch_confirm_bar.visible = false
	canvas_layer.add_child(_touch_confirm_bar)

	var c_hbox := HBoxContainer.new()
	c_hbox.add_theme_constant_override("separation", 12)
	_touch_confirm_bar.add_child(c_hbox)

	_touch_confirm_lbl = Label.new()
	_touch_confirm_lbl.text = "Bauplatz wählen"
	_touch_confirm_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c_hbox.add_child(_touch_confirm_lbl)

	_touch_confirm_ok_btn = Button.new()
	_touch_confirm_ok_btn.text = "✓ Bauen"
	_touch_confirm_ok_btn.custom_minimum_size = Vector2(130, 52)
	_touch_confirm_ok_btn.add_theme_stylebox_override("normal", _mobile_btn_style_ok)
	_touch_confirm_ok_btn.pressed.connect(func() -> void:
		_confirm_build_placement(true)
		_update_touch_controls_ui()
	)
	c_hbox.add_child(_touch_confirm_ok_btn)

	var c_cancel_btn := Button.new()
	c_cancel_btn.text = "✕ Abbruch"
	c_cancel_btn.custom_minimum_size = Vector2(130, 52)
	c_cancel_btn.add_theme_stylebox_override("normal", _mobile_btn_style_danger)
	c_cancel_btn.pressed.connect(func() -> void:
		_cancel_build_ghost()
		_command_mode = ""
		audio_mgr.play_sfx("UnitSelect")
		_update_touch_controls_ui()
	)
	c_hbox.add_child(c_cancel_btn)

	# 5. Floating Touch Info Toast (non-blocking)
	_touch_toast_panel = PanelContainer.new()
	_touch_toast_panel.visible = false
	_touch_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_layer.add_child(_touch_toast_panel)

	_touch_toast_lbl = Label.new()
	_touch_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_touch_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_toast_panel.add_child(_touch_toast_lbl)

	# 6. Apply mobile theme cleanly across all HUD & Modal controls
	for ctrl in [
		top_bar,
		bottom_bar,
		objective_label,
		banner_label,
		mp_panel,
		_setup_panel,
		_diplo_panel,
		_tech_panel,
		_mobile_menu_panel,
		_touch_rail,
		_touch_confirm_bar,
		_touch_toast_panel,
	]:
		if ctrl != null:
			ctrl.theme = mobile_theme

	# Slightly smaller info text in LeftInfo so hints fit neatly on 3-4 lines
	selection_label.add_theme_font_size_override("font_size", 19)
	hint_label.add_theme_font_size_override("font_size", 16)
	action_grid.add_theme_constant_override("h_separation", 8)
	action_grid.add_theme_constant_override("v_separation", 8)
	action_scroll.scroll_deadzone = 16


func _on_toggle_mobile_menu() -> void:
	if _mobile_menu_panel == null:
		return
	var opening := not _mobile_menu_panel.visible
	_setup_panel.visible = false
	_diplo_panel.visible = false
	_tech_panel.visible = false
	mp_panel.visible = false
	_mobile_menu_panel.visible = opening


func _get_safe_insets_viewport() -> Dictionary:
	# Rounded corners on modern smartphones (e.g. Pixel 10) are not always covered on the
	# non-cutout edge by `get_display_safe_area()`, so enforce corner-safe minimums on all sides.
	var min_l := 36.0
	var min_r := 44.0
	var min_t := 12.0
	var min_b := 16.0
	var vp_size := get_viewport_rect().size
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 0.0 or win_size.y <= 0.0 or vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return {"left": min_l, "right": min_r, "top": min_t, "bottom": min_b}
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return {"left": min_l, "right": min_r, "top": min_t, "bottom": min_b}
	var sx := vp_size.x / win_size.x
	var sy := vp_size.y / win_size.y
	var inset_l := maxf(float(safe.position.x) * sx, min_l)
	var inset_t := maxf(float(safe.position.y) * sy, min_t)
	var inset_r := maxf((win_size.x - float(safe.position.x + safe.size.x)) * sx, min_r)
	var inset_b := maxf((win_size.y - float(safe.position.y + safe.size.y)) * sy, min_b)
	return {"left": inset_l, "right": inset_r, "top": inset_t, "bottom": inset_b}


func _apply_responsive_layout() -> void:
	if not _is_touch_ui:
		return
	var vp := get_viewport_rect().size
	var ins := _get_safe_insets_viewport()
	var ins_l: float = ins["left"]
	var ins_r: float = ins["right"]
	var ins_t: float = ins["top"]
	var ins_b: float = ins["bottom"]
	var safe_w := maxf(vp.x - ins_l - ins_r, 640.0)
	var safe_h := maxf(vp.y - ins_t - ins_b, 480.0)

	# TopBar
	var top_h := 62.0
	top_bar_bg.anchor_left = 0.0
	top_bar_bg.anchor_right = 1.0
	top_bar_bg.anchor_top = 0.0
	top_bar_bg.anchor_bottom = 0.0
	top_bar_bg.offset_left = 0.0
	top_bar_bg.offset_right = 0.0
	top_bar_bg.offset_top = 0.0
	top_bar_bg.offset_bottom = ins_t + top_h

	top_bar.anchor_left = 0.0
	top_bar.anchor_right = 1.0
	top_bar.anchor_top = 0.0
	top_bar.anchor_bottom = 0.0
	top_bar.offset_left = ins_l + 6.0
	top_bar.offset_right = -(ins_r + 6.0)
	top_bar.offset_top = ins_t + 4.0
	top_bar.offset_bottom = ins_t + top_h - 4.0

	# BottomBar
	var bottom_h := clampf(safe_h * 0.275, 196.0, 224.0)
	bottom_bar.anchor_left = 0.0
	bottom_bar.anchor_right = 1.0
	bottom_bar.anchor_top = 1.0
	bottom_bar.anchor_bottom = 1.0
	bottom_bar.offset_left = ins_l
	bottom_bar.offset_right = -ins_r
	bottom_bar.offset_top = -(ins_b + bottom_h)
	bottom_bar.offset_bottom = -ins_b

	left_info.custom_minimum_size = Vector2(clampf(safe_w * 0.18, 210.0, 260.0), 0.0)
	var map_side := clampf(bottom_h - 24.0, 168.0, 196.0)
	minimap.custom_minimum_size = Vector2(map_side, map_side)
	action_grid.columns = 3 if safe_w < 1180.0 else 4

	# Right-side Touch Rail (above BottomBar, growing inward to the left, clear of rounded corners)
	if _touch_rail != null:
		_touch_rail.anchor_left = 1.0
		_touch_rail.anchor_right = 1.0
		_touch_rail.anchor_top = 1.0
		_touch_rail.anchor_bottom = 1.0
		_touch_rail.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_touch_rail.offset_left = -(ins_r + 158.0)
		_touch_rail.offset_right = -(ins_r + 8.0)
		_touch_rail.offset_top = -(ins_b + bottom_h + 196.0)
		_touch_rail.offset_bottom = -(ins_b + bottom_h + 14.0)

	# Floating Confirm Bar (centered above BottomBar)
	if _touch_confirm_bar != null:
		var bar_half_w := minf(safe_w * 0.34, 340.0)
		_touch_confirm_bar.anchor_left = 0.5
		_touch_confirm_bar.anchor_right = 0.5
		_touch_confirm_bar.anchor_top = 1.0
		_touch_confirm_bar.anchor_bottom = 1.0
		_touch_confirm_bar.offset_left = -bar_half_w
		_touch_confirm_bar.offset_right = bar_half_w
		_touch_confirm_bar.offset_top = -(ins_b + bottom_h + 76.0)
		_touch_confirm_bar.offset_bottom = -(ins_b + bottom_h + 12.0)

	# Floating Toast & Objective Label (below TopBar)
	objective_label.offset_top = ins_t + top_h + 8.0
	objective_label.offset_bottom = ins_t + top_h + 40.0
	if _touch_toast_panel != null:
		var toast_hw := minf(safe_w * 0.38, 380.0)
		_touch_toast_panel.anchor_left = 0.5
		_touch_toast_panel.anchor_right = 0.5
		_touch_toast_panel.anchor_top = 0.0
		_touch_toast_panel.anchor_bottom = 0.0
		_touch_toast_panel.offset_left = -toast_hw
		_touch_toast_panel.offset_right = toast_hw
		_touch_toast_panel.offset_top = ins_t + top_h + 10.0
		_touch_toast_panel.offset_bottom = ins_t + top_h + 54.0

	# Responsive Modals sized inside Safe Area
	var mod_hw := minf(safe_w * 0.45, 480.0)
	var mod_hh := minf(safe_h * 0.44, 320.0)
	for modal in [_setup_panel, _diplo_panel, _tech_panel, mp_panel]:
		if modal != null:
			modal.anchor_left = 0.5
			modal.anchor_right = 0.5
			modal.anchor_top = 0.5
			modal.anchor_bottom = 0.5
			modal.offset_left = -mod_hw
			modal.offset_right = mod_hw
			modal.offset_top = -mod_hh
			modal.offset_bottom = mod_hh
	if _mobile_menu_panel != null:
		var menu_hh := minf(safe_h * 0.36, 232.0)
		_mobile_menu_panel.anchor_left = 0.5
		_mobile_menu_panel.anchor_right = 0.5
		_mobile_menu_panel.anchor_top = 0.5
		_mobile_menu_panel.anchor_bottom = 0.5
		_mobile_menu_panel.offset_left = -mod_hw
		_mobile_menu_panel.offset_right = mod_hw
		_mobile_menu_panel.offset_top = -menu_hh
		_mobile_menu_panel.offset_bottom = menu_hh


func _update_touch_controls_ui() -> void:
	if not _is_touch_ui:
		return
	if _box_select_btn != null:
		_box_select_btn.text = "Rahmen: AN" if _touch_box_mode else "Rahmen"
		_box_select_btn.add_theme_stylebox_override("normal", _mobile_btn_style_active if _touch_box_mode else _mobile_btn_style_normal)

	var has_active := (not renderer.selected_unit_ids.is_empty()) or (renderer.selected_building_id >= 0) or (renderer.build_ghost_kind >= 0) or (not _command_mode.is_empty()) or _touch_box_mode
	if _deselect_btn != null:
		_deselect_btn.visible = has_active

	if _touch_confirm_bar != null:
		if renderer.build_ghost_kind >= 0:
			_touch_confirm_bar.visible = true
			_touch_confirm_ok_btn.visible = true
			_touch_confirm_ok_btn.disabled = not renderer.build_ghost_valid
			_touch_confirm_lbl.text = "Bauplatz OK — Tippe Bauen" if renderer.build_ghost_valid else "Ungültig — Anderen Platz tippen"
		elif not _command_mode.is_empty():
			_touch_confirm_bar.visible = true
			_touch_confirm_ok_btn.visible = false
			var mode_txt := _command_mode.to_upper()
			match _command_mode:
				"attack_move": mode_txt = "ANGRIFF-MARSCH"
				"patrol": mode_txt = "PATROUILLE"
				"unload": mode_txt = "AUSLADEN"
				"rally": mode_txt = "SAMMELPUNKT"
			_touch_confirm_lbl.text = "Ziel auf Karte tippen: %s" % mode_txt
		else:
			_touch_confirm_bar.visible = false
