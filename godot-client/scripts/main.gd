extends Node2D

## Thin Godot 4 AoE 1 Client Coordinator (Zero Game Logic).
## Full Original AoE 1 + Rise of Rome UX:
## - Complete Skirmish & Lobby Setup Dialog (Age, AI Difficulty, 7 Map Types, 7 Map Sizes,
##   16 Civilizations + Bonuses, Resources/Deathmatch, Victory Rules, Reveal Map, Speed, Pop Limit, Teams)
## - 0 A.D. Ancient (default) / HQ Art / Classic Pixel live theme switching + 0 A.D. CC-BY-SA audio
## - 17 Buildings (incl. Dock), 22 Units (Land + Naval), 27 Technologies, Tech Tree & Diplomacy/Tribute UI
## - Control Groups (Ctrl+1..9), Attack-Move (A), Patrol (P), Unit Stances, Delete (Del), Pause (ESC)

const AssetsImporterPanelScript := preload("res://scripts/ui/assets_importer_panel.gd")
const PasswordPanelScript := preload("res://scripts/ui/password_panel.gd")
const SaveLoadPanelScript := preload("res://scripts/ui/save_load_panel.gd")
const HistoryPanelScript := preload("res://scripts/ui/history_panel.gd")
const CheatPanelScript := preload("res://scripts/ui/cheat_panel.gd")
const DiplomacyPanelScript := preload("res://scripts/ui/diplomacy_panel.gd")
const TechTreePanelScript := preload("res://scripts/ui/tech_tree_panel.gd")
const SummaryReplayPanelScript := preload("res://scripts/ui/summary_replay_panel.gd")
const MultiplayerLobbyPanelScript := preload("res://scripts/ui/multiplayer_lobby_panel.gd")
const SkirmishSetupPanelScript := preload("res://scripts/ui/skirmish_setup_panel.gd")
const SettingsPanelScript := preload("res://scripts/ui/settings_panel.gd")
const GithubUpdaterScript := preload("res://scripts/ui/github_updater.gd")
const MainMenuScreensScript := preload("res://scripts/ui/main_menu_screens.gd")
const HudControllerScript := preload("res://scripts/ui/hud_controller.gd")

var assets_importer := AssetsImporterPanelScript.new(self)
var password_dialog := PasswordPanelScript.new(self)
var saves := SaveLoadPanelScript.new(self)
var history := HistoryPanelScript.new(self)
var cheat_dialog := CheatPanelScript.new(self)
var diplomacy := DiplomacyPanelScript.new(self)
var tech_tree := TechTreePanelScript.new(self)
var results := SummaryReplayPanelScript.new(self)
var lobby_ui := MultiplayerLobbyPanelScript.new(self)
var setup_dialog := SkirmishSetupPanelScript.new(self)
var settings := SettingsPanelScript.new(self)
var updater := GithubUpdaterScript.new(self)
var menu_screens := MainMenuScreensScript.new(self)
var hud := HudControllerScript.new(self)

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

enum AppScreen { INTRO_VIDEO, LOADING, MAIN_MENU, IN_GAME }

var theme_loader := ThemeLoader.new()
var ui_theme_provider = UiThemeProviderScript.new()
var _app_screen: int = AppScreen.MAIN_MENU
var _loading_target_screen: int = AppScreen.MAIN_MENU
var _last_seen_taunt_turn: int = -1

var _sandbox_accum: float = 0.0
var _latest_snapshot: Dictionary = {}
var _cached_static_res_sig: int = -1
var _cached_static_resources: Array = []
var _cached_cliffs: Array = []
var _cli_cam_zoom: float = -1.0
var _cli_hud_zoom: float = -1.0
var _last_fetched_tick: int = -1
var _force_snapshot_refresh: bool = true
var _perf_parse_ms: float = 0.0
var _drag_start_world: Vector2 = Vector2.ZERO
var _dragging_select: bool = false
var _cli_show_mp: bool = false
var _last_seen_turn: int = -1
var _idle_cycle_idx: int = 0
var _paused: bool = false
var _speed_idx: int = 1  # 0=Slow(1.0x), 1=Normal(1.5x), 2=Fast(2.0x)
var _command_mode: String = ""  # "", "attack_move", "patrol", "unload", "rally", "flare"
var _control_groups: Dictionary = {}  # key 1..9 -> {"units": Array[int], "building": int}
var _last_group_key: int = -1
var _last_group_tap_ms: int = 0
var _last_alert_tile: Vector2i = Vector2i(-1, -1)
var _civ_catalog: Array = []
var _screenshot_path: String = ""
var _screenshot_frames: int = 0
var _screenshot_open_setup: bool = false
var _cli_skip_intro: bool = false
var _cli_show_menu: bool = false
var _cli_show_loading: bool = false
var _cli_show_summary: bool = false
var _cli_run_cheats: bool = false
var _cli_cheats_fired: bool = false
var _cli_show_debug: bool = false
var _cli_show_settings: bool = false
var _cli_show_tech: bool = false
var _cli_show_quick_hud: bool = false
var _cli_show_pause: bool = false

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
var _android_back_quit_until_ms: int = 0

# Mobile HUD widgets
var _mobile_base_btn: Button
var _mobile_menu_btn: Button
var _mobile_menu_panel: PanelContainer
var _mobile_theme_btn: Button
var _mobile_music_btn: Button
var _mobile_autofarm_btn: Button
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

# Full Game Screens (Intro Video, Loading, Main Menu) & Modern QoL Modals
var _all_modals: Array[Control] = []
var _window_focused: bool = true

var _modal_scrim: ColorRect
var _ambient_sound_timer: float = 4.0
var _playtime_accum: float = 0.0
var _offline_playtime_accum: float = 0.0
var _offline_profile: Dictionary = {}
var _setup_panel: PanelContainer:
	get: return setup_dialog._setup_panel
var _setup_opts: Dictionary:
	get: return setup_dialog._setup_opts
var _classic_maps: Array:
	get: return setup_dialog._classic_maps
var _scenario_editor: Control:
	get: return setup_dialog._scenario_editor
var _tech_tabs: TabContainer:
	get: return tech_tree._tech_tabs
var _hud_zoom: float = 1.00
var _last_built_theme_zoom: float = -1.0
var _wall_dragging: bool = false
var _wall_drag_start: Vector2i = Vector2i(-1, -1)
var _wall_chain_segments: int = 0
var _scaled_cursors: Dictionary = {}
var _scaled_cursors_zoom: float = -1.0
var _modal_base_sizes: Dictionary = {}
var _custom_cursor_mode: String = ""
var _current_setup: Dictionary = {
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

const StatsChartScript := preload("res://scripts/stats_chart.gd")
const StartScreenParallaxScript := preload("res://scripts/startscreen_parallax.gd")
const ClassicSliderScript := preload("res://scripts/classic_slider.gd")
const MarkdownBBCodeScript := preload("res://scripts/markdown_bbcode.gd")
const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")
const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")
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
const OFFLINE_ENC_PATH := "user://offline_profile.enc"
const SAVES_DIR := "user://saves"
const APP_VERSION := "0.6.5"
const TAUNT_TEXTS := {
	1: "Ja.",
	2: "Nein.",
	3: "Nahrung, bitte.",
	4: "Holz, bitte.",
	5: "Gold, bitte.",
	6: "Stein, bitte.",
	7: "Aaaah!",
	8: "Alle Heil dem König der Verlierer!",
	9: "Oooooh!",
	10: "Ich komme wieder!",
	11: "Herb-Lachen (Hahaha!)",
	12: "Hilfe! Ich werde angegriffen!",
	13: "Schuld ist dein Internet!",
	14: "Fang endlich an!",
	15: "Nicht auf mich zeigen!",
	16: "Feind in Sicht!",
	17: "Es ist gut, König zu sein.",
	18: "Ein Mönch! Ich brauche einen Mönch!",
	19: "Lange nicht gesehen.",
	20: "Meine Oma könnte das besser!",
	21: "Schöne Stadt, ich nehm sie mir.",
	22: "Hör auf zu stupsen!",
	23: "Überfall!",
	24: "Verdammt nochmal!",
	25: "Nieder mit den Feinden!",
}

func _detect_touch_environment() -> bool:
	var user_args := OS.get_cmdline_user_args()
	if user_args.has("--desktop"):
		return false
	if user_args.has("--touch"):
		return true
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func _ready() -> void:
	setup_dialog.start_skirmish_requested.connect(_on_skirmish_requested)
	assets_importer.assets_imported.connect(_on_assets_imported)
	# Wine and some Windows installations lack the UI symbol glyphs.
	if OS.has_feature("windows"):
		var symbols := load("res://assets/fonts/windows/DejaVuSans.ttf") as Font
		var ui_font := top_bar.get_theme_default_font()
		if symbols != null and not ui_font.fallbacks.has(symbols):
			var fonts := ui_font.fallbacks
			fonts.append(symbols)
			ui_font.fallbacks = fonts
	_is_touch_ui = _detect_touch_environment()
	get_tree().set_quit_on_go_back(false)
	camera.touch_mode = _is_touch_ui
	renderer.bridge = bridge
	renderer.theme_loader = theme_loader
	renderer.camera = camera
	minimap.camera = camera
	minimap.flare_requested.connect(func(ftile: Vector2i) -> void:
		if _app_screen == AppScreen.IN_GAME and bridge.has_active_world() and not bridge.is_replay_active():
			bridge.issue_send_flare(ftile.x, ftile.y)
			minimap.add_ping(ftile, Color(1.0, 0.88, 0.22), 5.0)
			audio_mgr.play_sfx("Flare")
	)
	hover_panel.visible = false
	objective_label.visible = false

	# Parse CLI arguments early (for automated testing, custom themes & quick launch)
	var cli_theme_override := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.substr("--screenshot=".length())
		elif arg == "--show-setup":
			_screenshot_open_setup = true
		elif arg == "--show-mp":
			_cli_show_mp = true
		elif arg == "--skip-intro":
			_cli_skip_intro = true
		elif arg == "--show-menu":
			_cli_show_menu = true
		elif arg == "--show-loading":
			_cli_show_loading = true
		elif arg == "--show-summary":
			_cli_show_summary = true
		elif arg == "--run-cheats":
			_cli_run_cheats = true
		elif arg == "--show-debug":
			_cli_show_debug = true
		elif arg == "--show-settings":
			_cli_show_settings = true
		elif arg == "--show-tech":
			_cli_show_tech = true
		elif arg == "--show-quick-hud":
			_cli_show_quick_hud = true
		elif arg == "--show-pause":
			_cli_show_pause = true
		elif arg.begins_with("--map-gen="):
			var mg := arg.substr("--map-gen=".length()).to_lower()
			_current_setup["map_generator"] = 0 if (mg == "original" or mg == "0") else 1
		elif arg.begins_with("--map-type="):
			var mt := arg.substr("--map-type=".length())
			if mt.is_valid_int():
				_current_setup["map_type"] = clampi(int(mt), 0, 8)
		elif arg.begins_with("--map-size="):
			var ms := arg.substr("--map-size=".length())
			if ms.is_valid_int():
				_current_setup["map_size"] = clampi(int(ms), 0, 6)
		elif arg.begins_with("--hud-zoom="):
			var hz := arg.substr("--hud-zoom=".length())
			if hz.is_valid_float():
				_cli_hud_zoom = clampf(float(hz), settings.HUD_ZOOM_MIN, settings.HUD_ZOOM_MAX)
		elif arg.begins_with("--cam-zoom="):
			var cz := arg.substr("--cam-zoom=".length())
			if cz.is_valid_float():
				_cli_cam_zoom = clampf(float(cz), 0.25, 2.20)
		elif arg.begins_with("--theme="):
			cli_theme_override = arg.substr("--theme=".length()).to_lower()

	settings._reset_keybindings_to_defaults()
	settings._load_encrypted_settings()
	if _cli_hud_zoom > 0.0:
		_hud_zoom = _cli_hud_zoom
	if not cli_theme_override.is_empty():
		theme_loader.hud_style = "auto"
		match cli_theme_override:
			"original": theme_loader.set_theme(ThemeLoader.THEME_ORIGINAL)
			"original_hd", "original_1997_hd", "1997_hd", "hd": theme_loader.set_theme(ThemeLoader.THEME_ORIGINAL_HD)
			"0ad": theme_loader.set_theme(ThemeLoader.THEME_HQ)
			"hq", "enhanced": theme_loader.set_theme(ThemeLoader.THEME_HQ)
			"pixel": theme_loader.set_theme(ThemeLoader.THEME_PIXEL_CLASSIC)
	_load_offline_profile()
	ui_theme_provider.sync_from(theme_loader, settings._colorblind_mode)
	theme_btn.text = hud._compact_theme_btn_label()
	audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
	audio_mgr.set_audio_theme(theme_loader.active_theme)

	var parsed_civs = JSON.parse_string(bridge.get_civ_list_json())
	if parsed_civs is Array:
		_civ_catalog = parsed_civs

	# Add Original-inspired Resource Icon TopBar, Portrait Card, Discreet Chat Bar & Debug Insights Overlay
	hud._build_modern_topbar_controls()
	pause_btn.custom_minimum_size = Vector2(36, 0)
	hud._build_theme_quick_panel()
	hud._build_selection_portrait_card()
	hud._build_chat_feed_overlay()
	hud._build_discreet_chat_bar()
	hud._build_debug_insights_overlay()
	hud._build_desktop_toast()
	results._build_postgame_bar()
	hud._apply_hud_theme_styling()
	if _cli_show_debug:
		hud._set_debug_overlay(true)

	# Build Full-Screen Lifecycle Screens (Main Menu -> Loading -> Intro Video)
	menu_screens._build_main_menu_screen()
	menu_screens._build_loading_screen()
	menu_screens._build_intro_video_screen()

	# Darkened scrim sits above Main Menu / HUD and below all modal dialogs (zero overlap!)
	_modal_scrim = ColorRect.new()
	_modal_scrim.color = Color(0.0, 0.0, 0.0, 0.72)
	_modal_scrim.visible = false
	_modal_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_layer.add_child(_modal_scrim)

	# Build Modals (placed AFTER full-screen layers + scrim so Setup/Settings/MP open cleanly!)
	setup_dialog._build_setup_panel()
	diplomacy._build_diplomacy_panel()
	tech_tree._build_tech_tree_panel()
	cheat_dialog._build_cheat_panel()
	settings._build_settings_panel()
	results._build_summary_panel()
	lobby_ui._build_multiplayer_panel()
	saves._build_save_load_panel()
	history._build_history_panel()
	password_dialog._build_password_panel()
	assets_importer._build_assets_import_panel()
	hud._build_pause_overlay()
	hud._build_score_overlay()
	hud._ensure_hover_rich_label()

	# Keep mp_panel, pwd_panel & assets import above _menu_layer + _modal_scrim
	_all_modals.append(mp_panel)
	mp_panel.visibility_changed.connect(_sync_modal_backdrop)
	canvas_layer.move_child(mp_panel, canvas_layer.get_child_count() - 1)
	canvas_layer.move_child(password_dialog._pwd_panel, canvas_layer.get_child_count() - 1)
	if assets_importer._assets_import_panel != null:
		canvas_layer.move_child(assets_importer._assets_import_panel, canvas_layer.get_child_count() - 1)

	if _is_touch_ui:
		_build_mobile_ui()
		camera.set_zoom_immediate(1.35 * _display_scale_factor())

	settings._apply_video_settings()
	_apply_unified_ui_theme()
	hud._apply_hud_zoom()
	get_viewport().size_changed.connect(hud._apply_hud_zoom)
	_sync_music_play_icons()
	lobby_ui._try_mp_auto_login()

	if _screenshot_path.is_empty():
		var fresh := int(Time.get_ticks_usec() ^ (int(Time.get_unix_time_from_system()) * 2654435761)) & 0x7FFFFFFF
		_current_setup["seed"] = fresh if fresh > 0 else 1997

	# Authentic AoE Game Flow: NEVER spawn directly into an active game unless CLI flag asks for it!
	if _cli_show_loading:
		menu_screens._enter_loading_screen(AppScreen.MAIN_MENU, 10.0, false, "AGE OF EMPIRES — WIRD GELADEN...")
	elif _cli_show_menu or _screenshot_open_setup or _cli_show_mp:
		_set_app_screen(AppScreen.MAIN_MENU)
		if _screenshot_open_setup:
			setup_dialog._setup_panel.visible = true
			_sync_modal_backdrop()
		elif _cli_show_mp:
			mp_panel.visible = true
			lobby_ui._refresh_mp_view_visibility()
			_sync_modal_backdrop()
	elif _cli_skip_intro or _cli_show_summary or _cli_show_settings or _cli_show_tech or _cli_show_quick_hud or _cli_show_pause:
		_start_skirmish_from_setup()
		if _cli_show_settings:
			settings._on_settings_pressed()
		elif _cli_show_tech:
			tech_tree._on_tech_tree_pressed()
		elif _cli_show_quick_hud and hud._theme_quick_panel != null:
			hud._theme_quick_panel.visible = true
			_refresh_track_labels()
			hud._apply_hud_zoom()
		elif _cli_show_pause:
			_paused = true
			hud._sync_pause_ui()
	else:
		if menu_screens._has_intro_video():
			menu_screens._enter_intro_video(false)
		else:
			menu_screens._enter_loading_screen(AppScreen.MAIN_MENU, 1.15, false, "AGE OF EMPIRES — WIRD GELADEN...")


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for shape in [
		Input.CURSOR_ARROW,
		Input.CURSOR_POINTING_HAND,
		Input.CURSOR_CROSS,
		Input.CURSOR_FORBIDDEN,
		Input.CURSOR_WAIT,
		Input.CURSOR_BUSY,
		Input.CURSOR_MOVE,
		Input.CURSOR_HELP,
	]:
		Input.set_custom_mouse_cursor(null, shape)
	if bridge != null and bridge.has_method("cancel_zip_extract"):
		bridge.cancel_zip_extract()
	DisplayServer.screen_set_keep_on(false)
	if assets_importer._assets_import_thread != null and assets_importer._assets_import_thread.is_started():
		assets_importer._assets_import_cancel = true
		assets_importer._assets_import_thread.wait_to_finish()
		assets_importer._assets_import_thread = null
	if assets_importer._assets_stage_src != null:
		assets_importer._assets_stage_src.close()
		assets_importer._assets_stage_src = null
	if assets_importer._assets_stage_dst != null:
		assets_importer._assets_stage_dst.close()
		assets_importer._assets_stage_dst = null
	if menu_screens._intro_video != null and menu_screens._intro_video.is_playing():
		menu_screens._intro_video.stop()
		menu_screens._intro_video.stream = null
	if renderer != null:
		renderer.invalidate_chunks()
	if theme_loader != null:
		theme_loader.clear_cache()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_window_focused = false
		_update_mouse_confinement()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_window_focused = true
		call_deferred("_update_mouse_confinement")
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_android_back_button()


func _handle_android_back_button() -> void:
	if is_instance_valid(setup_dialog._scenario_editor):
		setup_dialog._scenario_editor.queue_free()
		return
	if _app_screen == AppScreen.INTRO_VIDEO:
		menu_screens._finish_intro_video()
		return
	if _app_screen == AppScreen.LOADING and not _cli_show_loading:
		menu_screens._complete_loading_screen()
		return
	if _any_modal_open() or hud._is_chat_bar_open() or (hud._theme_quick_panel != null and hud._theme_quick_panel.visible):
		_close_all_modals()
		return
	if _app_screen == AppScreen.IN_GAME:
		if renderer.build_ghost_kind >= 0 or not _command_mode.is_empty():
			_cancel_build_ghost()
			_command_mode = ""
			_update_touch_controls_ui()
			return
		if not renderer.selected_unit_ids.is_empty() or renderer.selected_building_id >= 0:
			renderer.selected_unit_ids = []
			renderer.selected_building_id = -1
			hud._rebuild_action_panel(true)
			_update_touch_controls_ui()
			return
		if bridge.is_replay_active():
			results._replay_paused = not results._replay_paused
			results._update_replay_bar()
			return
		if _is_match_ended():
			results._open_summary_panel()
			return
		_on_toggle_mobile_menu()
		return
	# Main Menu: require double-back within 2.2s so accidental back gestures never exit the app!
	var now_ms := Time.get_ticks_msec()
	if now_ms <= _android_back_quit_until_ms:
		get_tree().quit()
	else:
		_android_back_quit_until_ms = now_ms + 2200
		hud._show_toast("Erneut Zurück tippen zum Beenden")


func _update_mouse_confinement() -> void:
	if _is_touch_ui or not _screenshot_path.is_empty():
		return
	var win := get_window()
	var os_focused := DisplayServer.window_is_focused() and (win != null and win.has_focus())
	var should_confine := (
		_window_focused
		and os_focused
		and _app_screen == AppScreen.IN_GAME
		and not _paused
		and not _any_modal_open()
		and not hud._is_chat_bar_open()
	)
	var desired := Input.MOUSE_MODE_CONFINED if should_confine else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != desired:
		Input.mouse_mode = desired


func _set_app_screen(screen: int) -> void:
	_app_screen = screen
	if menu_screens._intro_layer != null:
		menu_screens._intro_layer.visible = (screen == AppScreen.INTRO_VIDEO)
	if menu_screens._loading_layer != null:
		menu_screens._loading_layer.visible = (screen == AppScreen.LOADING)
	if menu_screens._menu_layer != null:
		menu_screens._menu_layer.visible = (screen == AppScreen.MAIN_MENU)
	hud._set_ingame_hud_visible(screen == AppScreen.IN_GAME)
	_sync_modal_backdrop()
	if screen == AppScreen.MAIN_MENU:
		menu_screens._refresh_menu_backdrops()
		audio_mgr.pause_music_temporarily(false)
	elif screen == AppScreen.IN_GAME:
		audio_mgr.pause_music_temporarily(false)


func _close_all_modals() -> void:
	if setup_dialog._setup_panel != null: setup_dialog._setup_panel.visible = false
	if diplomacy._diplo_panel != null: diplomacy._diplo_panel.visible = false
	if tech_tree._tech_panel != null: tech_tree._tech_panel.visible = false
	if cheat_dialog._cheat_panel != null: cheat_dialog._cheat_panel.visible = false
	if settings._settings_panel != null: settings._settings_panel.visible = false
	if results._summary_panel != null: results._summary_panel.visible = false
	if hud._chat_bar_panel != null: hud._chat_bar_panel.visible = false
	if hud._chat_cmds_panel != null: hud._chat_cmds_panel.visible = false
	if hud._theme_quick_panel != null: hud._theme_quick_panel.visible = false
	if saves._save_panel != null: saves._save_panel.visible = false
	if history._history_panel != null: history._history_panel.visible = false
	if assets_importer._assets_import_panel != null and not assets_importer._assets_import_active and not assets_importer._assets_import_downloading:
		assets_importer._assets_import_panel.visible = false
	if settings._resign_confirm_panel != null: settings._resign_confirm_panel.visible = false
	if password_dialog._pwd_panel != null and not password_dialog._pwd_forced: password_dialog._pwd_panel.visible = false
	if mp_panel != null: mp_panel.visible = false
	if _mobile_menu_panel != null: _mobile_menu_panel.visible = false
	hud._sync_chat_feed_layout()
	_sync_modal_backdrop()


func _sync_modal_backdrop() -> void:
	var open := _any_modal_open()
	if _modal_scrim != null:
		_modal_scrim.visible = open
	if menu_screens._menu_card != null:
		menu_screens._menu_card.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if menu_screens._menu_hero_box != null:
		menu_screens._menu_hero_box.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if menu_screens._menu_corner_top_right != null:
		menu_screens._menu_corner_top_right.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if hud._pause_overlay_panel != null:
		hud._pause_overlay_panel.visible = (_app_screen == AppScreen.IN_GAME and _paused and not _is_match_ended() and not open)
	if _touch_rail != null:
		_touch_rail.visible = (_app_screen == AppScreen.IN_GAME and _is_touch_ui and not open)
	if _touch_confirm_bar != null and open:
		_touch_confirm_bar.visible = false
	results._sync_postgame_ui()
	_update_mouse_confinement()


func _start_skirmish_from_setup() -> void:
	_paused = false
	results._summary_shown_for_match = false
	_cli_cheats_fired = false
	_last_seen_turn = -1
	_last_seen_taunt_turn = -1
	_last_fetched_tick = -1
	_force_snapshot_refresh = true
	hud._sync_pause_ui()
	_command_mode = ""
	_touch_box_mode = false
	_delete_confirm_until_ms = 0
	banner_label.visible = false
	_close_all_modals()
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_cancel_build_ghost()

	_speed_idx = int(_current_setup.get("game_speed", 1))
	hud._update_speed_button_label()
	bridge.start_skirmish_json(JSON.stringify(setup_dialog._local_config()))
	_set_app_screen(AppScreen.IN_GAME)
	_sync_map_from_bridge()
	_center_camera_on_player_base()
	if OS.get_cmdline_user_args().has("--focus-shallows") and camera != null:
		var mw := renderer.map_width
		var mh := renderer.map_height
		var best_s := Vector2i(-1, -1)
		for sy in range(mh / 3, mh):
			for sx in range(mw / 3, mw):
				if renderer.tile_type_at(sx, sy) == 5:
					best_s = Vector2i(sx, sy)
					break
			if best_s.x >= 0:
				break
		if best_s.x >= 0:
			camera.position = renderer.tile_to_iso_elevated(float(best_s.x) + 0.5, float(best_s.y) + 0.5)
	hud._rebuild_action_panel(true)
	_update_touch_controls_ui()


func _sync_map_from_bridge() -> void:
	var w := bridge.get_map_width()
	var h := bridge.get_map_height()
	var tiles := bridge.get_map_tiles()
	var elev := bridge.get_map_elevation()
	renderer.set_map_data(w, h, tiles, elev)
	minimap.set_map(w, h, tiles, elev)
	minimap.is_original_theme = theme_loader.is_sandstone_hud()
	_cached_static_res_sig = -1
	_cached_static_resources = []
	_cached_cliffs = []
	if _cli_cam_zoom > 0.0 and camera != null:
		camera.set_zoom_immediate(_cli_cam_zoom)
	_last_fetched_tick = -1
	_force_snapshot_refresh = true
	var snap := _fetch_snapshot()
	var fog := bridge.get_fog_of_war()
	if not snap.is_empty():
		renderer.update_state(snap, fog)
		minimap.update_minimap(snap, fog, 1.0)
		hud._update_hud(snap)


func _center_camera_on_player_base() -> void:
	var snap := _fetch_snapshot()
	var local_pid := bridge.get_local_player_id()
	for b in snap.get("buildings", []):
		if int(b["owner"]) == local_pid:
			var t: Dictionary = b["tile"]
			var fp := float(b.get("footprint", 3))
			var off := (fp - 1.0) * 0.5
			camera.position = renderer.tile_to_iso_elevated(float(t["x"]) + off, float(t["y"]) + off)
			return
	# Nomad start (no starting Town Center): center camera on the player's first unit (Villager)!
	for u in snap.get("units", []):
		if int(u["owner"]) == local_pid:
			camera.position = renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
			return


func _step_interval_secs() -> float:
	# 1 Turn = 2 Simulation-Ticks; 20 Ticks = 1.0 Spielsekunde (authentische AoE-1-EMPIRES.DAT-Uhr)
	match _speed_idx:
		0: return 0.100  # Langsam (1.0x = 20 Ticks/s)
		2: return 0.050  # Schnell (2.0x = 40 Ticks/s)
		_: return 1.0 / 15.0  # Normal  (1.5x = 30 Ticks/s)


func _process(delta: float) -> void:
	# Lock map camera zoom/pan/WASD whenever we are not actively playing or any modal/chat bar is open!
	camera.input_locked = (_app_screen != AppScreen.IN_GAME) or _any_modal_open() or hud._is_chat_bar_open() or _paused or not _window_focused
	_update_mouse_confinement()

	if _app_screen == AppScreen.LOADING:
		menu_screens._loading_elapsed += delta
		var pct := clampf(menu_screens._loading_elapsed / maxf(menu_screens._loading_duration, 0.1), 0.0, 1.0) * 100.0
		if menu_screens._loading_bar != null:
			menu_screens._loading_bar.value = pct
		if not _cli_show_loading and menu_screens._loading_elapsed >= menu_screens._loading_duration:
			menu_screens._complete_loading_screen()

	var net_events := bridge.poll_network()
	for raw in net_events:
		lobby_ui._handle_net_event_json(raw)

	# Poll live async Original 1997 Assets (.zip) download, Android SAF staging & extraction progress!
	if assets_importer._assets_import_active or assets_importer._assets_import_downloading:
		assets_importer._poll_assets_import(delta)

	# Hide desktop toast banner when expired
	if hud._desktop_toast_panel != null and hud._desktop_toast_panel.visible and Time.get_ticks_msec() >= hud._desktop_toast_until_ms:
		hud._desktop_toast_panel.visible = false

	# Track playtime: online reports every 60s, offline accumulates in encrypted profile
	if _app_screen == AppScreen.IN_GAME and not _paused:
		if lobby_ui._mp_connected and lobby_ui._mp_local_user_id >= 0 and bridge.is_multiplayer_active():
			_playtime_accum += delta
			if _playtime_accum >= 60.0:
				var secs := int(floor(_playtime_accum))
				_playtime_accum -= float(secs)
				bridge.report_playtime(secs)
		elif not bridge.is_multiplayer_active():
			_offline_playtime_accum += delta
			if _offline_playtime_accum >= 30.0:
				var osecs := int(floor(_offline_playtime_accum))
				_offline_playtime_accum -= float(osecs)
				_offline_profile["playtime_secs"] = int(_offline_profile.get("playtime_secs", 0)) + osecs
				_save_offline_profile()

	# Periodically refresh Diplomacy panel while open so stance updates reflect immediately
	if diplomacy._diplo_panel != null and diplomacy._diplo_panel.visible:
		diplomacy._diplo_refresh_accum += delta
		if diplomacy._diplo_refresh_accum >= 0.45:
			diplomacy._diplo_refresh_accum = 0.0
			diplomacy._refresh_diplomacy_panel()

	# Auto-hide chat overlay after 8 seconds of inactivity (when chat bar is closed)
	if hud._chat_feed_panel != null and hud._chat_feed_panel.visible and not hud._is_chat_bar_open():
		if hud._chat_last_msg_ms > 0 and Time.get_ticks_msec() - hud._chat_last_msg_ms > 8000:
			hud._chat_feed_panel.visible = false

	if _app_screen == AppScreen.IN_GAME:
		if _cli_run_cheats and not _cli_cheats_fired and bridge.has_active_world():
			_cli_cheats_fired = true
			for code in ["PEPPERONI PIZZA", "BIGDADDY", "PHOTON MAN", "AGEUP", "NO FOG"]:
				bridge.issue_trigger_cheat(code)
				bridge.step_local_sandbox()
			_force_snapshot_refresh = true

		if bridge.is_replay_active():
			if not results._replay_paused and not results._replay_scrubbing:
				results._replay_accum += delta
				var r_dt := _step_interval_secs() * (2.0 if results._replay_speed_mult < 1.0 else 1.0)
				if results._replay_accum >= r_dt:
					results._replay_accum = 0.0
					var step_n := maxi(1, int(round(results._replay_speed_mult)))
					if not bridge.step_replay_turn(step_n):
						results._replay_paused = true
						hud._show_toast("Replay beendet.")
			results._update_replay_bar()
		elif not _paused:
			_sandbox_accum += delta
			var step_dt := _step_interval_secs()
			if _sandbox_accum >= step_dt:
				_sandbox_accum = minf(_sandbox_accum - step_dt, step_dt * 2.0)
				bridge.step_local_sandbox()
			_ambient_sound_timer -= delta
			if _ambient_sound_timer <= 0.0:
				_ambient_sound_timer = randf_range(10.0, 16.0)
				if renderer != null and camera != null and audio_mgr != null:
					var ctile := renderer.iso_to_tile(camera.position)
					var ctt := renderer.tile_type_at(ctile.x, ctile.y)
					var biome := "water" if (ctt == 3 or ctt == 5) else ("sand" if ctt == 2 else ("forest" if ctt == 4 else "grass"))
					audio_mgr.play_biome_ambient(biome)

		if bridge.has_active_world():
			var cur_tick := bridge.get_sim_tick()
			if _force_snapshot_refresh or cur_tick != _last_fetched_tick:
				_force_snapshot_refresh = false
				_last_fetched_tick = cur_tick
				var snap := _fetch_snapshot()
				var fog := bridge.get_fog_of_war()
				if not snap.is_empty():
					renderer.update_state(snap, fog)
					minimap.update_minimap(snap, fog, delta)
					hud._update_hud(snap)
					_play_sim_events(snap)
					if tech_tree._tech_panel.visible and Time.get_ticks_msec() >= tech_tree._tech_refresh_at:
						tech_tree._tech_refresh_at = Time.get_ticks_msec() + 750
						var tech_context := str(_local_player_dict().get("age", "")) + bridge.get_production_json(-1)
						for idx in range(17):
							tech_context += bridge.get_building_status_json(idx)
						if tech_context != tech_tree._tech_context:
							tech_tree._tech_context = tech_context
							tech_tree._refresh_tech_tree_panel()
					hud._rebuild_action_panel(false)
					var match_over := _is_match_ended()
					if match_over and not results._summary_shown_for_match and not bridge.is_replay_active():
						results._summary_shown_for_match = true
						_paused = false
						hud._sync_pause_ui()
						if not bridge.is_multiplayer_active():
							var won_sp := false
							var lp := _local_player_dict()
							if not lp.is_empty():
								won_sp = (int(snap.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
							_record_offline_match(won_sp)
						results._open_summary_panel()
					if not bridge.is_replay_active():
						results._sync_postgame_ui()
			elif not _latest_snapshot.is_empty():
				minimap.update_minimap(_latest_snapshot, renderer.fog_grid, delta)
			_update_build_ghost_hover()
			hud._update_hover_tooltip()
			_update_dynamic_cursor()
			hud._update_score_overlay()
			if _is_touch_ui:
				_process_touch_timers()
				_update_touch_controls_ui()
			if hud._debug_overlay_visible:
				hud._update_debug_insights(delta)

	if updater._update_downloading and updater._update_dl_http != null and updater._update_progress != null:
		var total_b := updater._update_dl_http.get_body_size()
		var got_b := updater._update_dl_http.get_downloaded_bytes()
		if total_b > 0:
			updater._update_progress.value = clampf(float(got_b) / float(total_b) * 100.0, 0.0, 100.0)
		elif got_b > 0:
			updater._update_progress.value = fmod(updater._update_progress.value + delta * 25.0, 95.0)

	if not _screenshot_path.is_empty():
		_screenshot_frames += 1
		if _app_screen == AppScreen.IN_GAME and _screenshot_frames == 10:
			var vils: Array[int] = []
			for u in _latest_snapshot.get("units", []):
				if int(u["owner"]) == bridge.get_local_player_id():
					vils.append(int(u["id"]))
			renderer.selected_unit_ids = vils
			hud._rebuild_action_panel(true)
			if _screenshot_open_setup:
				_close_all_modals()
				setup_dialog._setup_panel.visible = true
			if _cli_show_summary:
				bridge.issue_resign()
				bridge.step_local_sandbox()
				_fetch_snapshot()
				results._open_summary_panel()
		elif _screenshot_frames >= 22:
			var img := get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(_screenshot_path)
			get_tree().quit()


func _fetch_snapshot() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var raw := bridge.get_dynamic_snapshot_json()
	if raw.is_empty():
		_perf_parse_ms = 0.0
		return {}
	var parsed = JSON.parse_string(raw)
	if parsed is Dictionary:
		var ssig: int = bridge.get_static_world_signature()
		if ssig != _cached_static_res_sig:
			_cached_static_res_sig = ssig
			var sraw := bridge.get_static_world_json()
			var sparsed = JSON.parse_string(sraw) if not sraw.is_empty() else {}
			if sparsed is Dictionary:
				_cached_static_resources = sparsed.get("resources", [])
				_cached_cliffs = sparsed.get("cliffs", [])
		parsed["static_resources"] = _cached_static_resources
		parsed["static_res_sig"] = _cached_static_res_sig
		parsed["cliffs"] = _cached_cliffs
		_perf_parse_ms = float(Time.get_ticks_usec() - t0) / 1000.0
		_latest_snapshot = parsed
		return parsed
	_perf_parse_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return {}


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
	if camera == null or renderer == null or tile.x < 0:
		return true
	var world_p := renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var vp_size := get_viewport_rect().size / maxf(camera.zoom.x, 0.1)
	var half := vp_size * 0.5 + Vector2(pad_tiles * 64.0, pad_tiles * 32.0)
	return absf(world_p.x - camera.position.x) <= half.x and absf(world_p.y - camera.position.y) <= half.y


func _play_sim_events(snap: Dictionary) -> void:
	var cur_turn := int(snap.get("turn", 0))
	if cur_turn == _last_seen_turn:
		return
	_last_seen_turn = cur_turn
	if theme_loader.is_original():
		for r in snap.get("resources", []):
			if r.sprite != "ResourceWhale":
				continue
			var tile := Vector2i(int(r.tile.x), int(r.tile.y))
			if renderer.whale_sound_due(int(r.id)) and renderer.fog_at(tile.x, tile.y) == 2 and _is_tile_in_camera_view(tile, 0.0):
				audio_mgr.play_sfx("Whale")
	var local_pid := bridge.get_local_player_id()
	var in_replay := bridge.is_replay_active()
	for ev in snap.get("events", []):
		var sname := str(ev.get("sound", ""))
		var ev_owner = ev.get("owner", null)
		var ev_tile_raw = ev.get("tile", null)
		var ev_tile := Vector2i(int(ev_tile_raw["x"]), int(ev_tile_raw["y"])) if (ev_tile_raw is Dictionary) else Vector2i(-1, -1)
		if sname == "CatapultHit" and ev_tile.x >= 0:
			renderer.add_explosion(ev_tile)
		# Record alert coordinates & Minimap pings for Spacebar camera jump!
		if ev_tile.x >= 0 and not in_replay:
			if sname == "UnderAttack" and (ev_owner == null or int(ev_owner) == local_pid):
				_last_alert_tile = ev_tile
				var alarm_col := Color(0.98, 0.54, 0.08) if settings._colorblind_mode else Color(1.0, 0.22, 0.18)
				minimap.add_ping(ev_tile, alarm_col, 6.0)
				hud._show_toast("⚔ Du wirst angegriffen! [Leertaste = Kamera springen]")
			elif sname == "Flare":
				_last_alert_tile = ev_tile
				minimap.add_ping(ev_tile, Color(1.0, 0.88, 0.20), 6.0)
			elif sname in ["BuildingComplete", "UnitTrained", "MilitaryTrained", "AgeAdvance", "WonderStart", "ArtifactHeld"] and (ev_owner == null or int(ev_owner) == local_pid):
				_last_alert_tile = ev_tile
		# Contextual unit move voices are played immediately on local command; avoid generic duplicate.
		if sname == "UnitMove":
			continue
		if sname == "Victory":
			var lp := _local_player_dict()
			var won := not lp.is_empty() and (int(snap.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
			audio_mgr.play_sfx("Victory" if won else "Defeat")
			continue
		# Authentic AoE 1 spatial audio: local world sounds (chopping, mining, combat, splashes, deaths)
		# ONLY play when the event tile is inside the visible camera viewport! Global alerts/fanfares always play.
		if not GLOBAL_SFX_KEYS.has(sname):
			if ev_tile.x >= 0 and not _is_tile_in_camera_view(ev_tile, 3.0):
				continue
		elif in_replay and sname == "UnderAttack":
			continue
		audio_mgr.play_sfx(sname)
	if cur_turn != _last_seen_taunt_turn:
		_last_seen_taunt_turn = cur_turn
		for pair in snap.get("recent_taunts", []):
			if pair is Array and pair.size() >= 2:
				audio_mgr.play_taunt(int(pair[1]))


func _any_modal_open() -> bool:
	var mobile_menu_open := _mobile_menu_panel != null and _mobile_menu_panel.visible
	var cheat_open := cheat_dialog._cheat_panel != null and cheat_dialog._cheat_panel.visible
	var settings_open := settings._settings_panel != null and settings._settings_panel.visible
	var summary_open := results._summary_panel != null and results._summary_panel.visible
	var save_open := saves._save_panel != null and saves._save_panel.visible
	var hist_open := history._history_panel != null and history._history_panel.visible
	var pwd_open := password_dialog._pwd_panel != null and password_dialog._pwd_panel.visible
	var imp_open := assets_importer._assets_import_panel != null and assets_importer._assets_import_panel.visible
	var res_open := settings._resign_confirm_panel != null and settings._resign_confirm_panel.visible
	return mp_panel.visible or setup_dialog._setup_panel.visible or diplomacy._diplo_panel.visible or tech_tree._tech_panel.visible or cheat_open or settings_open or summary_open or mobile_menu_open or save_open or hist_open or pwd_open or imp_open or res_open


func _update_hover_tooltip() -> void:
	hud._update_hover_tooltip()

func _is_tile_explored(tile: Vector2i) -> bool:
	return renderer.fog_grid.is_empty() or renderer.fog_at(tile.x, tile.y) > 0


func _is_tile_visible(tile: Vector2i) -> bool:
	return renderer.fog_grid.is_empty() or renderer.fog_at(tile.x, tile.y) == 2


func _compute_wall_line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var dx := b.x - a.x
	var dy := b.y - a.y
	if abs(dx) >= abs(dy):
		var step := 1 if dx >= 0 else -1
		var len_x: int = mini(abs(dx), 24)
		for i in range(len_x + 1):
			pts.append(Vector2i(a.x + i * step, a.y))
	else:
		var step := 1 if dy >= 0 else -1
		var len_y: int = mini(abs(dy), 24)
		for i in range(len_y + 1):
			pts.append(Vector2i(a.x, a.y + i * step))
	return pts


func _update_wall_line_preview(cur_tile: Vector2i) -> void:
	if not _wall_dragging or renderer.build_ghost_kind != 10:
		renderer.wall_preview_tiles.clear()
		renderer.wall_preview_valid = PackedByteArray()
		return
	var line := _compute_wall_line(_wall_drag_start, cur_tile)
	renderer.wall_preview_tiles = line
	var valids := PackedByteArray()
	valids.resize(line.size())
	for i in range(line.size()):
		valids[i] = 1 if bridge.can_place_building(10, line[i].x, line[i].y) else 0
	renderer.wall_preview_valid = valids


func _commit_wall_line_placement(end_chain: bool = false) -> void:
	var builders := _selected_villager_ids()
	if builders.is_empty():
		_cancel_build_ghost()
		return
	var placed := 0
	var packed := PackedInt32Array(builders)
	var last_tile := _wall_drag_start
	for i in range(renderer.wall_preview_tiles.size()):
		var wt := renderer.wall_preview_tiles[i]
		last_tile = wt
		# Skip the already-placed corner anchor tile on continuation segments
		if _wall_chain_segments > 0 and i == 0 and wt == _wall_drag_start:
			continue
		if bridge.can_place_building(10, wt.x, wt.y):
			bridge.issue_construct_building_queued(packed, 10, wt.x, wt.y, _wall_chain_segments > 0 or placed > 0 or Input.is_key_pressed(KEY_SHIFT))
			var c := renderer.tile_to_iso_elevated(float(wt.x), float(wt.y))
			renderer.add_command_marker(c, Color(0.95, 0.85, 0.30))
			placed += 1
	if placed > 0:
		audio_mgr.play_sfx("BuildHammer")
		_wall_chain_segments += 1
	elif not end_chain:
		audio_mgr.play_sfx("UiError")
	if end_chain:
		_cancel_build_ghost()
		return
	# Keep wall mode active & advance corner/branch anchor to the snapped segment end!
	_wall_dragging = true
	_wall_drag_start = last_tile
	renderer.wall_anchor_tile = last_tile
	_update_wall_line_preview(last_tile)
	if hint_label != null:
		hint_label.text = "Mauer-Bau: Linksklick = nächster Knick | Klick auf letzten Knick = Fertig | ESC = Abbruch"


func _update_build_ghost_hover() -> void:
	if renderer.build_ghost_kind < 0 or _is_touch_ui:
		return
	var tile := renderer.iso_to_tile_elevated(get_global_mouse_position())
	renderer.build_ghost_tile = tile
	renderer.build_ghost_valid = bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y)
	if _wall_dragging and renderer.build_ghost_kind == 10:
		_update_wall_line_preview(tile)


func _input(event: InputEvent) -> void:
	if is_instance_valid(setup_dialog._scenario_editor):
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			setup_dialog._scenario_editor.queue_free()
			get_viewport().set_input_as_handled()
		return
	# Keybinding capture inside Settings -> Tastenbelegung
	if not settings._rebinding_action.is_empty() and event is InputEventKey:
		var rk := event as InputEventKey
		if rk.pressed and not rk.echo:
			if rk.keycode == KEY_ESCAPE:
				settings._rebinding_action = ""
				settings._refresh_keybind_buttons()
			elif rk.keycode != KEY_SHIFT and rk.keycode != KEY_CTRL and rk.keycode != KEY_ALT and rk.keycode != KEY_META:
				settings._keybindings[settings._rebinding_action] = int(rk.keycode)
				settings._rebinding_action = ""
				settings._refresh_keybind_buttons()
				settings._save_encrypted_settings()
				audio_mgr.play_sfx("UiClick")
			get_viewport().set_input_as_handled()
		return

	# Allow skipping Intro Video or Loading Screen with ANY key, click, or touch immediately!
	if _app_screen == AppScreen.INTRO_VIDEO:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			menu_screens._finish_intro_video()
			get_viewport().set_input_as_handled()
		return
	if _app_screen == AppScreen.LOADING and not _cli_show_loading:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			menu_screens._complete_loading_screen()
			get_viewport().set_input_as_handled()
		return
	# Auto-dismiss Quick Design/Theme/Audio dropdown whenever clicking back into the game
	if hud._theme_quick_panel != null and hud._theme_quick_panel.visible:
		var is_press := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press:
			var opt_popup_open := false
			for opt in [hud._theme_quick_gfx_opt, hud._theme_quick_sfx_opt, hud._theme_quick_music_opt, hud._theme_quick_hud_opt]:
				if opt != null and opt.get_popup().visible:
					opt_popup_open = true
					break
			if not opt_popup_open:
				var pos: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
				var in_panel := hud._theme_quick_panel.get_global_rect().has_point(pos)
				var in_btn := music_btn != null and music_btn.get_global_rect().has_point(pos)
				if not in_panel and not in_btn:
					hud._theme_quick_panel.visible = false
	# Auto-dismiss Chat Commands popup when clicking outside it and outside the Befehle button
	if hud._chat_cmds_panel != null and hud._chat_cmds_panel.visible:
		var is_press_c := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press_c:
			var pos_c: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
			var in_cp := hud._chat_cmds_panel.get_global_rect().has_point(pos_c)
			var in_cb := hud._chat_cmds_btn != null and hud._chat_cmds_btn.get_global_rect().has_point(pos_c)
			if not in_cp and not in_cb:
				hud._chat_cmds_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(setup_dialog._scenario_editor):
		return
	if _app_screen == AppScreen.MAIN_MENU:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			_close_all_modals()
		return

	if _app_screen != AppScreen.IN_GAME or not bridge.has_active_world():
		return

	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_ESCAPE:
			if _any_modal_open() or hud._is_chat_bar_open() or (hud._theme_quick_panel != null and hud._theme_quick_panel.visible):
				_close_all_modals()
				return
			if renderer.build_ghost_kind >= 0 or not _command_mode.is_empty():
				_cancel_build_ghost()
				_command_mode = ""
				return
			if not renderer.selected_unit_ids.is_empty() or renderer.selected_building_id >= 0:
				renderer.selected_unit_ids = []
				renderer.selected_building_id = -1
				_delete_confirm_until_ms = 0
				hud._rebuild_action_panel(true)
				return
			# Replay mode: ESC pauses/resumes replay cleanly (never triggers game pause or summary!)
			if bridge.is_replay_active():
				results._replay_paused = not results._replay_paused
				results._update_replay_bar()
				return
			# Post-game map view: ESC re-opens match summary instead of toggling Pause!
			if _is_match_ended():
				results._open_summary_panel()
				return
			# No selected unit/building and no open HUD modal -> automatically trigger Pause!
			hud._on_pause_pressed()
			return
		if k.keycode == settings._get_keybind("pause"):
			hud._on_pause_pressed()
			return
		if k.keycode == settings._get_keybind("menu_settings"):
			if not hud._is_chat_bar_open():
				settings._on_settings_pressed()
				return
		if k.keycode == settings._get_keybind("debug_insights"):
			if not _any_modal_open() and not hud._is_chat_bar_open():
				hud._set_debug_overlay(not hud._debug_overlay_visible)
				return
		if (k.keycode == settings._get_keybind("chat") or k.keycode == KEY_KP_ENTER) and not _any_modal_open() and not hud._is_chat_bar_open():
			hud._open_discreet_chat_bar()
			return
		if _any_modal_open() or hud._is_chat_bar_open():
			return

		# Spacebar: Jump camera to last alert/attack/event (authentic AoE 1 shortcut!)
		if k.keycode == KEY_SPACE:
			if _last_alert_tile.x >= 0:
				camera.position = renderer.tile_to_iso_elevated(float(_last_alert_tile.x) + 0.5, float(_last_alert_tile.y) + 0.5)
				audio_mgr.play_sfx("UiClick")
			else:
				_center_camera_on_player_base()
			return

		# Alt+F: Signal Flare placement mode (left-click map or Alt+Click minimap!)
		if k.keycode == KEY_F and k.alt_pressed:
			_command_mode = "flare"
			hud._show_toast("Signal-Flare: Linksklick auf Karte oder Alt+Klick auf Minimap!")
			audio_mgr.play_sfx("UiClick")
			return

		# Control Groups (Ctrl+1..9 assign units or building, 1..9 recall, double-tap 1..9 centers camera!)
		if k.keycode >= KEY_1 and k.keycode <= KEY_9:
			var grp := int(k.keycode - KEY_0)
			if k.ctrl_pressed:
				_control_groups[grp] = {
					"units": renderer.selected_unit_ids.duplicate(),
					"building": renderer.selected_building_id,
				}
				hud._show_toast("Gruppe %d gespeichert" % grp)
				audio_mgr.play_sfx("UiClick2")
			elif _control_groups.has(grp):
				var entry = _control_groups[grp]
				var live_ids: Array[int] = []
				var sum_pos := Vector2.ZERO
				var live_count := 0
				var saved_units: Array = entry.get("units", []) if (entry is Dictionary) else (entry as Array)
				var saved_bldg: int = int(entry.get("building", -1)) if (entry is Dictionary) else -1
				if not saved_units.is_empty():
					for u in _latest_snapshot.get("units", []):
						var uid := int(u["id"])
						if saved_units.has(uid):
							live_ids.append(uid)
							sum_pos += renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
							live_count += 1
				if not live_ids.is_empty():
					renderer.selected_unit_ids = live_ids
					renderer.selected_building_id = -1
					hud._rebuild_action_panel(true)
					var now_ms := Time.get_ticks_msec()
					if _last_group_key == grp and (now_ms - _last_group_tap_ms) <= 450 and live_count > 0:
						camera.position = sum_pos / float(live_count)
					_last_group_key = grp
					_last_group_tap_ms = now_ms
					_play_selected_unit_select()
				elif saved_bldg >= 0:
					for b in _latest_snapshot.get("buildings", []):
						if int(b["id"]) == saved_bldg:
							renderer.selected_unit_ids = []
							renderer.selected_building_id = saved_bldg
							hud._rebuild_action_panel(true)
							var now_ms := Time.get_ticks_msec()
							if _last_group_key == grp and (now_ms - _last_group_tap_ms) <= 450:
								var bt: Dictionary = b["tile"]
								var fp := float(b.get("footprint", 2))
								camera.position = renderer.tile_to_iso_elevated(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
							_last_group_key = grp
							_last_group_tap_ms = now_ms
							audio_mgr.play_building_select(str(b["kind"]))
							break
			return

		if k.keycode == KEY_TAB:
			lobby_ui._on_toggle_mp_pressed()
		elif k.keycode == settings._get_keybind("center_base"):
			_center_camera_on_player_base()
		elif k.keycode == settings._get_keybind("idle_villager"):
			_select_next_idle_villager()
		elif k.keycode == settings._get_keybind("tech_tree") and _selected_villager_ids().is_empty():
			tech_tree._on_tech_tree_pressed()
		elif k.keycode == settings._get_keybind("diplomacy"):
			diplomacy._on_diplomacy_pressed()
		elif k.keycode == settings._get_keybind("attack_move") and not renderer.selected_unit_ids.is_empty():
			_command_mode = "attack_move"
		elif k.keycode == settings._get_keybind("patrol") and not renderer.selected_unit_ids.is_empty():
			_command_mode = "patrol"
		elif k.keycode == settings._get_keybind("stop") and not renderer.selected_unit_ids.is_empty():
			bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids))
		elif k.keycode == settings._get_keybind("delete"):
			var del_ids: Array[int] = []
			if not renderer.selected_unit_ids.is_empty():
				del_ids = renderer.selected_unit_ids.duplicate()
				renderer.selected_unit_ids = []
			elif renderer.selected_building_id >= 0:
				del_ids = [renderer.selected_building_id]
				renderer.selected_building_id = -1
			if not del_ids.is_empty():
				bridge.issue_delete_entities(PackedInt32Array(del_ids))
				hud._rebuild_action_panel(true)
		elif k.keycode == settings._get_keybind("train_villager"):
			_train_at_selected_or_tc(0)
		elif k.keycode == settings._get_keybind("advance_age"):
			_advance_age_at_tc()
		elif k.keycode == settings._get_keybind("speed_up") or k.keycode == KEY_KP_ADD:
			_speed_idx = mini(_speed_idx + 1, 2)
			hud._update_speed_button_label()
		elif k.keycode == settings._get_keybind("speed_down") or k.keycode == KEY_KP_SUBTRACT:
			_speed_idx = maxi(_speed_idx - 1, 0)
			hud._update_speed_button_label()
		else:
			if not _selected_villager_ids().is_empty():
				for binfo in hud.BUILD_ECON + hud.BUILD_MIL:
					if int(binfo["key"]) != 0 and k.keycode == int(binfo["key"]):
						_begin_build_ghost(int(binfo["idx"]), int(binfo["fp"]))
						return
		return

	if _any_modal_open() or hud._is_chat_bar_open():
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
			if renderer.build_ghost_kind == 10:
				# Click-to-click wall chain with corners/branches:
				# 1st left-click sets start point; each subsequent left-click builds the segment & adds a corner/branch;
				# left-clicking the last corner again finishes & exits; ESC or right-click cancels!
				var tile := renderer.iso_to_tile_elevated(world_pos)
				if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
					if not _wall_dragging:
						_wall_dragging = true
						_wall_drag_start = tile
						_wall_chain_segments = 0
						renderer.wall_anchor_tile = tile
						_update_wall_line_preview(tile)
						if hint_label != null:
							hint_label.text = "Mauer-Bau: Linksklick = nächster Knick | Klick auf Start/Knick = Fertig | ESC = Abbruch"
					elif tile == _wall_drag_start:
						# Clicking the last placed corner/branch again marks the end!
						if _wall_chain_segments == 0:
							_update_wall_line_preview(tile)
							_commit_wall_line_placement(true)
						else:
							audio_mgr.play_sfx("UiClick")
							_cancel_build_ghost()
					else:
						_update_wall_line_preview(tile)
						_commit_wall_line_placement(false)
				elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
					_cancel_build_ghost()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile := renderer.iso_to_tile_elevated(world_pos)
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
				hud._rebuild_action_panel(true)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if not bridge.is_replay_active():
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


func _clamp_map_tile(tile: Vector2i) -> Vector2i:
	if renderer.map_width <= 0 or renderer.map_height <= 0:
		return tile
	return Vector2i(clampi(tile.x, 0, renderer.map_width - 1), clampi(tile.y, 0, renderer.map_height - 1))


func _execute_command_mode_at(world_pos: Vector2) -> void:
	var raw_tile := renderer.iso_to_tile_elevated(world_pos)
	var tile := _clamp_map_tile(raw_tile)
	var marker_pos := world_pos if tile == raw_tile else renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var packed := PackedInt32Array(renderer.selected_unit_ids)
	if _command_mode == "flare":
		bridge.issue_send_flare(tile.x, tile.y)
		minimap.add_ping(tile, Color(1.0, 0.88, 0.22), 5.0)
		audio_mgr.play_sfx("Flare")
		_command_mode = ""
		return
	if _command_mode == "rally" and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
		audio_mgr.play_sfx("UiClick2")
		_command_mode = ""
		return
	if _command_mode == "attack_move" and not packed.is_empty():
		bridge.issue_attack_move(packed, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(1.0, 0.30, 0.25))
	elif _command_mode == "patrol" and not packed.is_empty():
		bridge.issue_patrol(packed, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.35, 0.85, 1.0))
	elif _command_mode == "unload" and not packed.is_empty():
		bridge.issue_unload_transport(packed[0], tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.25, 0.95, 0.85))
	_play_selected_unit_move()
	_command_mode = ""


func _confirm_build_placement(keep_walls: bool = false) -> bool:
	if renderer.build_ghost_kind < 0:
		return false
	var tile := renderer.build_ghost_tile
	if not bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y):
		renderer.build_ghost_valid = false
		audio_mgr.play_sfx("UiError")
		if renderer.build_ghost_kind == 16:
			hud._show_toast("Hafen muss an der Küste (flaches Wasser / Strand) platziert werden.")
		elif _is_touch_ui:
			_show_touch_toast("Hier kann nicht gebaut werden (blockiert / zu wenig Platz)")
		else:
			hud._show_toast("Hier kann nicht gebaut werden (Voraussetzung / Platz / Ressourcen prüfen).")
		return false
	var builders := _selected_villager_ids()
	if builders.is_empty():
		_cancel_build_ghost()
		return false
	var shift_held := Input.is_key_pressed(KEY_SHIFT)
	bridge.issue_construct_building_queued(PackedInt32Array(builders), renderer.build_ghost_kind, tile.x, tile.y, shift_held)
	var fp := float(renderer.build_ghost_footprint)
	var center := renderer.tile_to_iso_elevated(float(tile.x) + fp * 0.5, float(tile.y) + fp * 0.5)
	renderer.add_command_marker(center, Color(0.95, 0.85, 0.30))
	audio_mgr.play_sfx("BuildHammer")
	if not (shift_held or renderer.build_ghost_kind == 10):
		_cancel_build_ghost()
	else:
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
					hud._rebuild_action_panel(true)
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
				var tile := renderer.iso_to_tile_elevated(world_p)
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
					var tip := hud._describe_entity_at(world_pos, true)
					if not tip.is_empty():
						_show_touch_toast(tip)


func _handle_touch_tap(world_pos: Vector2, screen_pos: Vector2) -> void:
	# 1. Active targeted command mode (Attack-Move, Patrol, Unload, Rally)
	if not _command_mode.is_empty():
		_execute_command_mode_at(world_pos)
		return

	# 2. Active build placement mode: 1st tap previews tile, 2nd tap on same valid tile confirms!
	if renderer.build_ghost_kind >= 0:
		var tile := renderer.iso_to_tile_elevated(world_pos)
		if tile == renderer.build_ghost_tile and renderer.build_ghost_valid:
			_confirm_build_placement(true)
		else:
			renderer.build_ghost_tile = tile
			renderer.build_ghost_valid = bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y)
			audio_mgr.play_sfx("UiClick" if renderer.build_ghost_valid else "UiError")
		return

	var local_pid := bridge.get_local_player_id()
	var local_team := _local_player_team()
	var unit_r := _touch_unit_hit_radius()
	var res_r := _touch_resource_hit_radius()
	var now := Time.get_ticks_msec()
	var raw_tap_tile := renderer.iso_to_tile_elevated(world_pos)
	var tap_tile := _clamp_map_tile(raw_tap_tile)

	# Never reveal or interact with hidden resources, artifacts, units, or buildings under unexplored black shroud!
	if not _is_tile_explored(tap_tile):
		if not renderer.selected_unit_ids.is_empty():
			var packed_fog := PackedInt32Array(renderer.selected_unit_ids)
			var marker_fog := world_pos if tap_tile == raw_tap_tile else renderer.tile_to_iso_elevated(float(tap_tile.x) + 0.5, float(tap_tile.y) + 0.5)
			bridge.issue_move_units(packed_fog, tap_tile.x, tap_tile.y)
			renderer.add_command_marker(marker_fog, Color(0.30, 1.0, 0.45))
			_play_selected_unit_move()
		return

	# Find nearest unit & building at tap position
	var hit_unit: Dictionary = {}
	var best_u_dist := unit_r
	for u in _latest_snapshot.get("units", []):
		var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		var d := upos.distance_to(world_pos)
		if d < best_u_dist:
			best_u_dist = d
			hit_unit = u

	var hit_building: Dictionary = {}
	var best_b_dist := 999999.0
	for b in _latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm" and int(b.get("build_percent", 100)) >= 100:
			continue
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos := renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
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
			var upos := renderer.tile_to_iso_elevated(float(hit_unit["pos_x_milli"]) / 1000.0, float(hit_unit["pos_y_milli"]) / 1000.0)
			if is_enemy:
				if not priests.is_empty():
					bridge.issue_heal_or_convert(PackedInt32Array(priests), u_id)
					audio_mgr.play_sfx("PriestConvert")
				else:
					bridge.issue_attack_target(packed, u_id)
					_play_selected_unit_move()
				renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				renderer.add_target_flash("unit", u_id, Color(1.0, 0.28, 0.24))
				return
			elif u_owner == local_pid:
				# Board friendly TransportShip if non-ship units are selected
				if u_kind == "TransportShip" and not renderer.selected_unit_ids.has(u_id):
					bridge.issue_load_transport(packed, u_id)
					renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
					_play_selected_unit_move()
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
			var b_off := (fp - 1.0) * 0.5
			var bpos := renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
			if is_enemy:
				if not priests.is_empty():
					bridge.issue_heal_or_convert(PackedInt32Array(priests), b_id)
					audio_mgr.play_sfx("PriestConvert")
				else:
					bridge.issue_attack_target(packed, b_id)
					_play_selected_unit_move()
				renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				renderer.add_target_flash("building", b_id, Color(1.0, 0.28, 0.24))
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
				audio_mgr.play_building_select(b_kind)
				hud._rebuild_action_panel(true)
				return

		# Tap a resource / wild animal (Villagers & FishingBoats gather; Military attacks living wild animals!)
		var gatherers: Array[int] = vils + fishers
		var combat_ids: Array[int] = []
		for sid in renderer.selected_unit_ids:
			if not vils.has(sid) and not fishers.has(sid) and not traders.has(sid) and not priests.has(sid):
				combat_ids.append(sid)
		var best_rid := -1
		var best_rpos := world_pos
		var best_dist := res_r
		var best_is_live_animal := false
		var best_is_farm := false
		for r in _latest_snapshot.get("resources", []):
			var rt: Dictionary = r["tile"]
			var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
			var r_sp := str(r.get("sprite", ""))
			var r_is_hunt := bool(r.get("is_huntable", false))
			if (r_is_hunt and not _is_tile_visible(r_tile)) or (not r_is_hunt and not _is_tile_explored(r_tile)):
				continue
			var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
			var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
			var rpos := renderer.tile_to_iso_elevated(rx, ry)
			var d := rpos.distance_to(world_pos)
			var farm_hit := r_sp == "ResourceFarmPlot" and absi(tap_tile.x - int(rt["x"])) <= 1 and absi(tap_tile.y - int(rt["y"])) <= 1
			if farm_hit or d < best_dist:
				best_dist = minf(d, best_dist) if farm_hit else d
				best_rid = int(r["id"])
				best_rpos = rpos
				best_is_live_animal = r_is_hunt and bool(r.get("alive", false))
				best_is_farm = r_sp == "ResourceFarmPlot"
		if best_rid < 0:
			var sr_tap := renderer.find_nearest_static_resource(world_pos, res_r)
			if not sr_tap.is_empty() and str(sr_tap.get("sprite", "")) != "ResourceTreeStump":
				best_rid = int(sr_tap.get("id", -1))
				best_rpos = sr_tap["world_p"]
				best_is_live_animal = false
				best_is_farm = false
		if best_rid >= 0:
			var acted := false
			var res_gatherers: Array[int] = vils if best_is_farm else gatherers
			if not res_gatherers.is_empty():
				bridge.issue_gather_resource(PackedInt32Array(res_gatherers), best_rid)
				acted = true
			if best_is_live_animal and not combat_ids.is_empty():
				bridge.issue_attack_target(PackedInt32Array(combat_ids), best_rid)
				acted = true
			if acted:
				var mcol := Color(1.0, 0.28, 0.24) if (best_is_live_animal and gatherers.is_empty()) else Color(1.0, 0.84, 0.25)
				renderer.add_command_marker(best_rpos, mcol)
				renderer.add_target_flash("resource", best_rid, mcol)
				_play_selected_unit_move()
				return

		# Tap empty ground/water (or beyond map border -> clamp to edge!)
		var raw_tile := renderer.iso_to_tile_elevated(world_pos)
		var tile := _clamp_map_tile(raw_tile)
		var marker_pos := world_pos if tile == raw_tile else renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
		bridge.issue_move_units(packed, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
		_play_selected_unit_move()
		return

	# 4. Nothing or a building selected -> Select own unit / own Artifact / own building / Deselect or inspect
	if not hit_unit.is_empty() and int(hit_unit["owner"]) == local_pid:
		var u_id := int(hit_unit["id"])
		var u_kind := str(hit_unit["kind"])
		if _is_double_tap_same_unit(now, screen_pos, u_kind):
			_select_all_visible_units_of_kind(u_kind)
			return
		_select_single_own_unit(u_id, u_kind, now, screen_pos)
		return

	for a in _latest_snapshot.get("artifacts", []):
		if a.get("owner") != null and int(a["owner"]) == local_pid:
			var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
			var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
			var apos := renderer.tile_to_iso_elevated(ax, ay)
			if apos.distance_to(world_pos) <= unit_r:
				renderer.selected_unit_ids = [int(a["id"])]
				renderer.selected_building_id = -1
				_delete_confirm_until_ms = 0
				audio_mgr.play_unit_select("Artifact")
				hud._rebuild_action_panel(true)
				return

	if not hit_building.is_empty() and int(hit_building["owner"]) == local_pid:
		renderer.selected_unit_ids = []
		renderer.selected_building_id = int(hit_building["id"])
		_delete_confirm_until_ms = 0
		audio_mgr.play_building_select(str(hit_building["kind"]))
		hud._rebuild_action_panel(true)
		return

	if renderer.selected_building_id >= 0:
		renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		hud._rebuild_action_panel(true)
		return

	var info := hud._describe_entity_at(world_pos, true)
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
	audio_mgr.play_unit_select(kind_name)
	hud._rebuild_action_panel(true)


func _select_all_visible_units_of_kind(kind_name: String) -> void:
	var local_pid := bridge.get_local_player_id()
	var vp_size := get_viewport_rect().size / maxf(camera.zoom.x, 0.01)
	var vis := Rect2(camera.position - vp_size * 0.5, vp_size)
	var picked: Array[int] = []
	for u in _latest_snapshot.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == kind_name:
			var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
			if vis.has_point(upos):
				picked.append(int(u["id"]))
	if not picked.is_empty():
		renderer.selected_unit_ids = picked
		renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		_last_tap_ms = 0
		audio_mgr.play_unit_select(kind_name)
		hud._rebuild_action_panel(true)
		_show_touch_toast("%d× %s ausgewählt" % [picked.size(), kind_name])


func _show_touch_toast(msg: String) -> void:
	if _touch_toast_panel == null or _touch_toast_lbl == null or msg.is_empty():
		return
	_touch_toast_lbl.text = msg
	_touch_toast_panel.visible = true
	_toast_hide_at_ms = Time.get_ticks_msec() + (5500 if msg.count("\n") >= 2 else 2600)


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
	camera.position = renderer.tile_to_iso_elevated(float(pick["pos_x_milli"]) / 1000.0, float(pick["pos_y_milli"]) / 1000.0)
	audio_mgr.play_unit_select("Villager")
	hud._rebuild_action_panel(true)


func _select_in_rect(rect: Rect2, touch_mode: bool = false) -> void:
	var local_pid := bridge.get_local_player_id()
	var picked: Array[int] = []
	var click_mode := rect.size.length() < (18.0 if touch_mode else 10.0)
	var unit_r := _touch_unit_hit_radius() if touch_mode else 28.0

	for u in _latest_snapshot.get("units", []):
		if int(u["owner"]) != local_pid:
			continue
		var p := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if click_mode:
			if p.distance_to(rect.position) <= unit_r:
				picked.append(int(u["id"]))
				break
		elif rect.has_point(p):
			picked.append(int(u["id"]))

	# Controllable Ancient Artifacts owned by the local player can be selected just like normal units!
	if picked.is_empty() or not click_mode:
		for a in _latest_snapshot.get("artifacts", []):
			if a.get("owner") == null or int(a["owner"]) != local_pid:
				continue
			var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
			var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
			var ap := renderer.tile_to_iso_elevated(ax, ay)
			if click_mode:
				if ap.distance_to(rect.position) <= unit_r:
					picked.append(int(a["id"]))
					break
			elif rect.has_point(ap):
				picked.append(int(a["id"]))

	if not picked.is_empty():
		renderer.selected_unit_ids = picked
		renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		_play_selected_unit_select()
		return

	if click_mode:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["owner"]) != local_pid:
				continue
			var t: Dictionary = b["tile"]
			var fp := float(b.get("footprint", 2))
			var b_off := (fp - 1.0) * 0.5
			var center := renderer.tile_to_iso_elevated(float(t["x"]) + b_off, float(t["y"]) + b_off)
			if center.distance_to(rect.position) <= maxf(fp * 24.0, unit_r):
				renderer.selected_unit_ids = []
				renderer.selected_building_id = int(b["id"])
				_delete_confirm_until_ms = 0
				audio_mgr.play_building_select(str(b["kind"]))
				return

	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_delete_confirm_until_ms = 0


func _issue_right_click_command(world_pos: Vector2, touch_mode: bool = false) -> void:
	var raw_tile := renderer.iso_to_tile_elevated(world_pos)
	var tile := _clamp_map_tile(raw_tile)
	var marker_pos := world_pos if tile == raw_tile else renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var unit_r := _touch_unit_hit_radius() if touch_mode else 28.0
	var res_r := _touch_resource_hit_radius() if touch_mode else 44.0

	if renderer.selected_unit_ids.is_empty() and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
		audio_mgr.play_sfx("UiClick2")
		return

	if renderer.selected_unit_ids.is_empty():
		return

	var local_pid := bridge.get_local_player_id()
	var local_team := _local_player_team()
	var packed := PackedInt32Array(renderer.selected_unit_ids)

	# Never leak hidden trees, mines, artifacts, ruins, or enemies inside unexplored black shroud:
	# simply issue a plain move order to the clicked tile (walks to closest reachable point!).
	if not _is_tile_explored(tile):
		bridge.issue_move_units(packed, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
		_play_selected_unit_move()
		return

	var priests := _selected_unit_ids_of("Priest")
	var vils := _selected_unit_ids_of("Villager")
	var fishers := _selected_unit_ids_of("FishingBoat")
	var traders := _selected_unit_ids_of("TradeBoat")

	# 1. Right-click a unit (Friendly TransportShip -> Board! Priest -> Heal/Convert! Enemy -> Attack!)
	for u in _latest_snapshot.get("units", []):
		var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			var uid_hit := int(u["id"])
			var is_enemy := _player_team(int(u["owner"])) != local_team
			if not is_enemy and int(u["owner"]) == local_pid and str(u["kind"]) == "TransportShip":
				bridge.issue_load_transport(packed, uid_hit)
				renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
				renderer.add_target_flash("unit", uid_hit, Color(0.25, 0.95, 0.85))
				_play_selected_unit_move()
				return
			if not priests.is_empty():
				bridge.issue_heal_or_convert(PackedInt32Array(priests), uid_hit)
				var pcol := Color(1.0, 0.30, 0.25) if is_enemy else Color(0.30, 1.0, 0.45)
				renderer.add_command_marker(upos, pcol)
				renderer.add_target_flash("unit", uid_hit, pcol)
				audio_mgr.play_sfx("PriestConvert" if is_enemy else "PriestHeal")
				return
			if is_enemy:
				bridge.issue_attack_target(packed, uid_hit)
				renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				renderer.add_target_flash("unit", uid_hit, Color(1.0, 0.28, 0.24))
				_play_selected_unit_move()
				return

	# 2. Right-click a building (TradeBoat -> Dock trade! Enemy -> Attack/Convert! Damaged/unfinished friendly -> Repair/Build!)
	for b in _latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm" and int(b.get("build_percent", 100)) >= 100:
			continue
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos := renderer.tile_to_iso_elevated(float(t["x"]) + b_off, float(t["y"]) + b_off)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var bid_hit := int(b["id"])
			var is_enemy := _player_team(int(b["owner"])) != local_team
			if str(b["kind"]) == "Dock" and not traders.is_empty():
				bridge.issue_trade_dock(PackedInt32Array(traders), bid_hit)
				renderer.add_command_marker(bpos, Color(1.0, 0.84, 0.25))
				renderer.add_target_flash("building", bid_hit, Color(1.0, 0.84, 0.25))
				audio_mgr.play_sfx("MarketTrade")
				return
			if is_enemy:
				if not priests.is_empty():
					bridge.issue_heal_or_convert(PackedInt32Array(priests), bid_hit)
					audio_mgr.play_sfx("PriestConvert")
				else:
					bridge.issue_attack_target(packed, bid_hit)
					_play_selected_unit_move()
				renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				renderer.add_target_flash("building", bid_hit, Color(1.0, 0.28, 0.24))
				return
			elif not vils.is_empty() and (int(b["hp"]) < int(b["max_hp"]) or int(b.get("build_percent", 100)) < 100):
				var append_rep := Input.is_key_pressed(KEY_SHIFT)
				bridge.issue_repair_building_queued(PackedInt32Array(vils), bid_hit, append_rep)
				renderer.add_command_marker(bpos, Color(0.95, 0.85, 0.30))
				renderer.add_target_flash("building", bid_hit, Color(0.95, 0.85, 0.30))
				audio_mgr.play_sfx("BuildHammer")
				return

	# 3. Right-click a resource or living wild animal (Villagers/FishingBoats gather; Military attacks living wild animals!)
	var gatherers: Array[int] = vils + fishers
	var combat_ids: Array[int] = []
	for sid in renderer.selected_unit_ids:
		if not vils.has(sid) and not fishers.has(sid) and not traders.has(sid) and not priests.has(sid):
			combat_ids.append(sid)
	var best_rid := -1
	var best_rpos := world_pos
	var best_dist := res_r
	var best_is_live_animal := false
	var best_is_farm := false
	for r in _latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
		var r_sp := str(r.get("sprite", ""))
		var r_is_hunt := bool(r.get("is_huntable", false))
		if (r_is_hunt and not _is_tile_visible(r_tile)) or (not r_is_hunt and not _is_tile_explored(r_tile)):
			continue
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos := renderer.tile_to_iso_elevated(rx, ry)
		var d := rpos.distance_to(world_pos)
		var farm_hit := r_sp == "ResourceFarmPlot" and absi(tile.x - int(rt["x"])) <= 1 and absi(tile.y - int(rt["y"])) <= 1
		if farm_hit or d < best_dist:
			best_dist = minf(d, best_dist) if farm_hit else d
			best_rid = int(r["id"])
			best_rpos = rpos
			best_is_live_animal = r_is_hunt and bool(r.get("alive", false))
			best_is_farm = r_sp == "ResourceFarmPlot"
	if best_rid < 0:
		var sr_rc := renderer.find_nearest_static_resource(world_pos, res_r, tile)
		if not sr_rc.is_empty() and str(sr_rc.get("sprite", "")) != "ResourceTreeStump":
			best_rid = int(sr_rc.get("id", -1))
			best_rpos = sr_rc["world_p"]
			best_is_live_animal = false
			best_is_farm = false
	if best_rid >= 0:
		var acted := false
		var res_gatherers: Array[int] = vils if best_is_farm else gatherers
		if not res_gatherers.is_empty():
			bridge.issue_gather_resource(PackedInt32Array(res_gatherers), best_rid)
			acted = true
		if best_is_live_animal and not combat_ids.is_empty():
			bridge.issue_attack_target(PackedInt32Array(combat_ids), best_rid)
			acted = true
		if acted:
			var mcol := Color(1.0, 0.28, 0.24) if (best_is_live_animal and gatherers.is_empty()) else Color(1.0, 0.84, 0.25)
			renderer.add_command_marker(best_rpos, mcol)
			renderer.add_target_flash("resource", best_rid, mcol)
			_play_selected_unit_move()
			return

	# 3b. Right-click a visible Ancient Artifact or explored Ruin with own unit(s) -> walk right to it!
	for a in _latest_snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		var a_tile := Vector2i(int(floor(ax)), int(floor(ay)))
		var a_own_team := a.get("owner") != null and _player_team(int(a["owner"])) == local_team
		if not a_own_team and not _is_tile_visible(a_tile):
			continue
		var apos := renderer.tile_to_iso_elevated(ax, ay)
		if apos.distance_to(world_pos) <= res_r and not renderer.selected_unit_ids.has(int(a["id"])):
			var at: Dictionary = a["tile"]
			bridge.issue_move_units(packed, int(at["x"]), int(at["y"]))
			renderer.add_command_marker(apos, Color(1.0, 0.88, 0.25))
			renderer.add_target_flash("artifact", int(a["id"]), Color(1.0, 0.88, 0.25))
			_play_selected_unit_move()
			return
	for rn in _latest_snapshot.get("ruins", []):
		var rnt: Dictionary = rn["tile"]
		if not _is_tile_explored(Vector2i(int(rnt["x"]), int(rnt["y"]))):
			continue
		var rnpos := renderer.tile_to_iso_elevated(float(rnt["x"]) + 0.5, float(rnt["y"]) + 0.5)
		if rnpos.distance_to(world_pos) <= res_r:
			bridge.issue_move_units(packed, int(rnt["x"]), int(rnt["y"]))
			renderer.add_command_marker(rnpos, Color(1.0, 0.88, 0.25))
			renderer.add_target_flash("ruin", int(rn["id"]), Color(1.0, 0.88, 0.25))
			_play_selected_unit_move()
			return

	# 4. Otherwise Move / Sail (clamped to map border if clicked outside unexplored edge!)
	bridge.issue_move_units(packed, tile.x, tile.y)
	renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
	_play_selected_unit_move()


func _primary_selected_unit_kind() -> String:
	if renderer.selected_unit_ids.is_empty():
		return "Villager"
	var first_id: int = renderer.selected_unit_ids[0]
	for u in _latest_snapshot.get("units", []):
		if int(u["id"]) == first_id:
			return str(u["kind"])
	for a in _latest_snapshot.get("artifacts", []):
		if int(a["id"]) == first_id:
			return "Artifact"
	return "Villager"


func _play_selected_unit_select() -> void:
	audio_mgr.play_unit_select(_primary_selected_unit_kind())


func _play_selected_unit_move() -> void:
	audio_mgr.play_unit_move(_primary_selected_unit_kind())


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
		var base_tile := renderer.iso_to_tile_elevated(camera.position)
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
	_wall_dragging = false
	_wall_drag_start = Vector2i(-1, -1)
	_wall_chain_segments = 0
	renderer.wall_anchor_tile = Vector2i(-1, -1)
	renderer.wall_preview_tiles.clear()
	renderer.wall_preview_valid = PackedByteArray()
	if was_active:
		hud._rebuild_action_panel(true)


func _trigger_delete_selected_with_confirm() -> void:
	var now := Time.get_ticks_msec()
	if _is_touch_ui and now > _delete_confirm_until_ms:
		_delete_confirm_until_ms = now + 3500
		_show_touch_toast("Nochmals 'Löschen' tippen zum Bestätigen")
		hud._rebuild_action_panel(true)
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
		hud._rebuild_action_panel(true)


func _train_at_selected_or_tc(unit_kind_idx: int) -> void:
	if renderer.selected_building_id >= 0:
		bridge.issue_train_unit(renderer.selected_building_id, unit_kind_idx)
		audio_mgr.play_sfx("UiClick")
		return
	var local_pid := bridge.get_local_player_id()
	for b in _latest_snapshot.get("buildings", []):
		if int(b["owner"]) == local_pid and str(b["kind"]) == "TownCenter":
			bridge.issue_train_unit(int(b["id"]), unit_kind_idx)
			audio_mgr.play_sfx("UiClick")
			return


func _advance_age_at_tc() -> void:
	var message := "Kein freies Dorfzentrum oder letztes Zeitalter erreicht"
	for b in _latest_snapshot.get("buildings", []):
		if int(b.owner) != bridge.get_local_player_id() or str(b.kind) != "TownCenter":
			continue
		for row in hud._production_rows(int(b.id)):
			if int(row.index) == -1:
				if row.status == "Ready":
					bridge.issue_advance_age(int(b.id))
					return
				message = hud._production_tip(row)
	hud._show_toast(message)


func _rebuild_action_panel(force: bool) -> void:
	hud._rebuild_action_panel(force)


func _production_rows(bid: int) -> Array:
	return hud._production_rows(bid)


func _production_tip(row: Dictionary) -> String:
	return hud._production_tip(row)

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
	p.visibility_changed.connect(_sync_modal_backdrop)
	_all_modals.append(p)
	_modal_base_sizes[p] = Vector2(half_w, half_h)
	canvas_layer.add_child(p)
	return p


func _local_config() -> Dictionary:
	return setup_dialog._local_config()


func _open_editor() -> void:
	setup_dialog._open_editor()


func _select_template(idx: int) -> void:
	setup_dialog._select_template(idx)


func _set_profile_enabled(ai: int) -> void:
	setup_dialog._set_profile_enabled(ai)


func _read_setup_from_ui() -> void:
	setup_dialog._read_setup_from_ui()

func _is_match_ended() -> bool:
	if _latest_snapshot.is_empty():
		return false
	if bool(_latest_snapshot.get("finished", false)):
		return true
	var lp := _local_player_dict()
	return not lp.is_empty() and bool(lp.get("defeated", false))


func _on_tech_tree_pressed() -> void:
	tech_tree._on_tech_tree_pressed()

func _sync_theme_everywhere() -> void:
	ui_theme_provider.sync_from(theme_loader, settings._colorblind_mode)
	var lbl := theme_loader.theme_display_label()
	theme_btn.text = hud._compact_theme_btn_label()
	if _mobile_theme_btn != null:
		_mobile_theme_btn.text = lbl
	if menu_screens._menu_theme_btn != null:
		menu_screens._menu_theme_btn.text = hud._compact_theme_btn_label()
	if menu_screens._menu_intro_btn != null:
		menu_screens._menu_intro_btn.visible = menu_screens._has_intro_video()
		menu_screens._menu_intro_btn.text = "▶ Intro"
	if menu_screens._menu_badge_lbl != null:
		var src_hint := ""
		if theme_loader.is_original():
			src_hint = " [Extern]" if theme_loader.original_assets_is_external else ""
		menu_screens._menu_badge_lbl.text = "Paket: %s%s" % [lbl.replace("Theme: ", ""), src_hint]
	if settings._settings_byoa_lbl != null:
		if theme_loader.has_original_assets:
			settings._settings_byoa_lbl.text = "Original-1997-Assets: %s" % theme_loader.original_assets_source_label()
			ui_theme_provider.bind_label(settings._settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
		else:
			settings._settings_byoa_lbl.text = "Original-1997-Assets nicht installiert — nutze '1997-Assets importieren'."
			ui_theme_provider.bind_label(settings._settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
	var themes := theme_loader.available_themes()
	var idx := themes.find(theme_loader.active_theme)
	if settings._settings_theme_opt != null and idx >= 0:
		settings._settings_theme_opt.selected = idx
	if hud._theme_quick_gfx_opt != null and idx >= 0:
		hud._theme_quick_gfx_opt.selected = idx
	if hud._theme_quick_sfx_opt != null:
		var sidx := 0
		for i in range(SFX_MODES.size()):
			if str(SFX_MODES[i]["key"]) == audio_mgr.sfx_theme:
				sidx = i
				break
		hud._theme_quick_sfx_opt.selected = sidx
	if settings._settings_sfx_opt != null:
		var sidx2 := 0
		for i in range(SFX_MODES.size()):
			if str(SFX_MODES[i]["key"]) == audio_mgr.sfx_theme:
				sidx2 = i
				break
		settings._settings_sfx_opt.selected = sidx2
	if hud._theme_quick_music_opt != null:
		var midx := 0
		for i in range(MUSIC_MODES.size()):
			if str(MUSIC_MODES[i]["key"]) == audio_mgr.music_theme:
				midx = i
				break
		hud._theme_quick_music_opt.selected = midx
	if settings._settings_music_opt != null:
		var midx2 := 0
		for i in range(MUSIC_MODES.size()):
			if str(MUSIC_MODES[i]["key"]) == audio_mgr.music_theme:
				midx2 = i
				break
		settings._settings_music_opt.selected = midx2
	if settings._settings_pl_1997_btn != null:
		UiThemeManagerScript.set_toggle_state(settings._settings_pl_1997_btn, bool(audio_mgr.music_playlist_sources.get("original_1997", true)))
	if settings._settings_pl_pixel_btn != null:
		UiThemeManagerScript.set_toggle_state(settings._settings_pl_pixel_btn, bool(audio_mgr.music_playlist_sources.get("pixel_classic", true)))
	if settings._settings_pl_0ad_btn != null:
		UiThemeManagerScript.set_toggle_state(settings._settings_pl_0ad_btn, bool(audio_mgr.music_playlist_sources.get("0ad_ancient", true)))
	if settings._settings_pl_shuffle_btn != null:
		UiThemeManagerScript.set_toggle_state(settings._settings_pl_shuffle_btn, audio_mgr.music_shuffle)
	if settings._settings_colorblind_btn != null:
		UiThemeManagerScript.set_toggle_state(settings._settings_colorblind_btn, settings._colorblind_mode)
	var hud_idx := 0 if theme_loader.hud_style == "auto" else (1 if theme_loader.hud_style == "original_1997" else 2)
	if hud._theme_quick_hud_opt != null:
		hud._theme_quick_hud_opt.selected = hud_idx
	if settings._settings_hud_opt != null:
		settings._settings_hud_opt.selected = hud_idx
	_refresh_track_labels()
	if renderer != null:
		renderer.colorblind_mode = settings._colorblind_mode
		renderer.invalidate_chunks()
	if minimap != null:
		minimap.is_original_theme = theme_loader.is_sandstone_hud()
		minimap.queue_redraw()
	hud._apply_hud_theme_styling()
	_apply_unified_ui_theme()
	hud._apply_hud_zoom()
	if is_instance_valid(setup_dialog._scenario_editor):
		setup_dialog._scenario_editor.set_ui_theme(theme_loader.is_sandstone_hud())
	_apply_custom_cursors()
	hud._rebuild_action_panel(true)
	menu_screens._refresh_menu_backdrops()
	_sync_music_play_icons()
	if tech_tree._tech_panel != null and tech_tree._tech_panel.visible:
		tech_tree._refresh_tech_tree_panel()
	if results._summary_panel != null and results._summary_panel.visible:
		results._refresh_summary_panel()


func _refresh_track_labels() -> void:
	var tlabel := audio_mgr.current_track_label()
	if hud._theme_quick_track_lbl != null:
		hud._theme_quick_track_lbl.text = "♪ " + tlabel
	if settings._settings_track_lbl != null:
		settings._settings_track_lbl.text = "♪ " + tlabel


func _on_music_pressed() -> void:
	var on := audio_mgr.toggle_music()
	_sync_music_play_icons()
	if _mobile_music_btn != null:
		_mobile_music_btn.text = "Musik: AN ||" if on else "Musik: AUS ▶"
	_refresh_track_labels()


func _sync_music_play_icons() -> void:
	var on := audio_mgr.music_enabled
	if music_btn != null:
		music_btn.text = "♪ || ▾" if on else "♪ ▶ ▾"
		music_btn.tooltip_text = ("Linksklick: Musik pausieren" if on else "Linksklick: Musik fortsetzen") + "\nRechtsklick: Grafik-, Audio-, SFX- & HUD-Einstellungen"
	if hud._theme_quick_play_btn != null:
		hud._theme_quick_play_btn.text = "||" if on else "▶"
	if settings._settings_play_btn != null:
		settings._settings_play_btn.text = "||" if on else "▶"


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
	if hud._theme_drop_btn != null: hud._theme_drop_btn.visible = false
	if hud._autofarm_btn != null: hud._autofarm_btn.visible = false
	if hud._settings_btn != null: hud._settings_btn.visible = false

	_mobile_base_btn = Button.new()
	_mobile_base_btn.text = "Basis"
	_mobile_base_btn.custom_minimum_size = Vector2(88, 50)
	_mobile_base_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_center_camera_on_player_base()
	)
	top_bar.add_child(_mobile_base_btn)
	top_bar.move_child(_mobile_base_btn, idle_btn.get_index() + 1)

	_mobile_menu_btn = Button.new()
	_mobile_menu_btn.text = "Menü"
	_mobile_menu_btn.custom_minimum_size = Vector2(96, 50)
	_mobile_menu_btn.pressed.connect(_on_toggle_mobile_menu)
	top_bar.add_child(_mobile_menu_btn)

	for b in [idle_btn, _mobile_base_btn, speed_btn, pause_btn, _mobile_menu_btn]:
		b.custom_minimum_size = Vector2(92, 50)
		b.add_theme_font_size_override("font_size", 18)
	idle_btn.custom_minimum_size = Vector2(108, 50)
	_mobile_menu_btn.custom_minimum_size = Vector2(96, 50)
	for k in hud._res_val_labels:
		var rlbl := hud._res_val_labels[k] as Label
		if rlbl != null:
			rlbl.add_theme_font_size_override("font_size", 17)
	top_bar.add_theme_constant_override("separation", 8)
	hud_label.clip_text = true

	# 2. Build Mobile Menu Drawer Modal (scrollable so it NEVER overflows on any phone height!)
	_mobile_menu_panel = _make_modal_panel(360.0, 290.0)
	var m_margin := MarginContainer.new()
	m_margin.add_theme_constant_override("margin_left", 16)
	m_margin.add_theme_constant_override("margin_right", 16)
	m_margin.add_theme_constant_override("margin_top", 12)
	m_margin.add_theme_constant_override("margin_bottom", 12)
	_mobile_menu_panel.add_child(m_margin)

	var m_vbox := VBoxContainer.new()
	m_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m_vbox.add_theme_constant_override("separation", 10)
	m_margin.add_child(m_vbox)

	var m_title := Label.new()
	m_title.text = "Spiel-Menü & Touch-Hilfe"
	m_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	m_vbox.add_child(m_title)

	var m_scroll := ScrollContainer.new()
	m_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m_vbox.add_child(m_scroll)

	var m_grid := GridContainer.new()
	m_grid.columns = 2
	m_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_grid.add_theme_constant_override("h_separation", 10)
	m_grid.add_theme_constant_override("v_separation", 8)
	m_scroll.add_child(m_grid)

	var add_menu_btn := func(txt: String, cb: Callable) -> Button:
		var btn := Button.new()
		btn.text = txt
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			audio_mgr.play_sfx("UiClick")
			cb.call()
		)
		m_grid.add_child(btn)
		return btn

	add_menu_btn.call("Gefecht Setup / Neu", func() -> void:
		_mobile_menu_panel.visible = false
		setup_dialog._on_new_skirmish_pressed()
	)
	add_menu_btn.call("Technologiebaum", func() -> void:
		_mobile_menu_panel.visible = false
		tech_tree._on_tech_tree_pressed()
	)
	add_menu_btn.call("Diplomatie & Tribut", func() -> void:
		_mobile_menu_panel.visible = false
		diplomacy._on_diplomacy_pressed()
	)
	add_menu_btn.call("Multiplayer (LAN)", func() -> void:
		_mobile_menu_panel.visible = false
		lobby_ui._on_toggle_mp_pressed()
	)
	_mobile_theme_btn = add_menu_btn.call(theme_loader.theme_display_label(), func() -> void:
		hud._on_theme_pressed()
	)
	_mobile_music_btn = add_menu_btn.call("Musik: AN ||" if audio_mgr.music_enabled else "Musik: AUS ▶", func() -> void:
		_on_music_pressed()
	)
	add_menu_btn.call("Nächster Musiktitel", func() -> void:
		audio_mgr.next_music_track()
		_refresh_track_labels()
		_show_touch_toast("Titel: " + audio_mgr.current_track_label())
	)
	add_menu_btn.call("Spiel speichern", func() -> void:
		_mobile_menu_panel.visible = false
		saves._open_save_load_panel(true)
	)
	add_menu_btn.call("Verlauf & Statistiken", func() -> void:
		_mobile_menu_panel.visible = false
		history._open_history_panel()
	)
	add_menu_btn.call("1997-Assets importieren", func() -> void:
		_mobile_menu_panel.visible = false
		assets_importer._open_assets_import_panel()
	)
	add_menu_btn.call("Cheats & Taunts", func() -> void:
		_mobile_menu_panel.visible = false
		cheat_dialog._on_cheat_panel_pressed()
	)
	_mobile_autofarm_btn = add_menu_btn.call("Auto-Feld: AN", func() -> void:
		settings._on_autofarm_toggled()
	)
	add_menu_btn.call("Einstellungen", func() -> void:
		_mobile_menu_panel.visible = false
		settings._on_settings_pressed()
	)
	add_menu_btn.call("Aufgeben", func() -> void:
		_mobile_menu_panel.visible = false
		settings._open_resign_confirm_panel(bridge.is_multiplayer_active())
	)

	var help_lbl := Label.new()
	help_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	help_lbl.add_theme_font_size_override("font_size", 14)
	help_lbl.text = "Touch: 1 Finger = Kamera | 2 Finger = Zoom | Tippen = Wählen/Befehl | Doppel-Tippen = Alle gleichen Typs | 'Rahmen' = Auswahlbox."
	m_vbox.add_child(help_lbl)

	var m_close := Button.new()
	m_close.text = "Zurück zum Spiel"
	m_close.custom_minimum_size = Vector2(0, 48)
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
		audio_mgr.play_sfx("UiClick")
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
		audio_mgr.play_sfx("UiClick")
		hud._rebuild_action_panel(true)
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
		audio_mgr.play_sfx("UiClick")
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
		setup_dialog._setup_panel,
		diplomacy._diplo_panel,
		tech_tree._tech_panel,
		cheat_dialog._cheat_panel,
		settings._settings_panel,
		results._summary_panel,
		menu_screens._menu_layer,
		menu_screens._loading_layer,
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
	_close_all_modals()
	_mobile_menu_panel.visible = opening


func _get_safe_insets_viewport() -> Dictionary:
	# Rounded corners on modern smartphones (e.g. Pixel 8a/10) are not always covered on the
	# non-cutout edge by `get_display_safe_area()`, so enforce corner-safe minimums scaled for 1.5x Android stretch.
	var min_l := 18.0
	var min_r := 22.0
	var min_t := 6.0
	var min_b := 8.0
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
	var z := _effective_hud_zoom()
	var vp := get_viewport_rect().size
	var ins := _get_safe_insets_viewport()
	var ins_l: float = ins["left"]
	var ins_r: float = ins["right"]
	var ins_t: float = ins["top"]
	var ins_b: float = ins["bottom"]
	var safe_w := maxf(vp.x - ins_l - ins_r, 480.0)
	var safe_h := maxf(vp.y - ins_t - ins_b, 320.0)
	var top_fit := minf(z, clampf(safe_w / 920.0, 0.72, 2.20))

	# TopBar scaled smoothly with _hud_zoom!
	var top_h := clampf(roundf(44.0 * z), 34.0, safe_h * 0.16)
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
	top_bar.offset_left = ins_l + 4.0
	top_bar.offset_right = -(ins_r + 4.0)
	top_bar.offset_top = ins_t + 3.0
	top_bar.offset_bottom = ins_t + top_h - 3.0
	top_bar.add_theme_constant_override("separation", int(round(5.0 * top_fit)))

	var m_btn_h := maxf(top_h - 8.0, 28.0)
	var m_btn_fs := int(round(14.5 * top_fit))
	var m_btn_widths := {
		idle_btn: roundf(88.0 * top_fit),
		_mobile_base_btn: roundf(66.0 * top_fit),
		speed_btn: roundf(58.0 * top_fit),
		pause_btn: roundf(44.0 * top_fit),
		_mobile_menu_btn: roundf(74.0 * top_fit),
	}
	for b in [idle_btn, _mobile_base_btn, speed_btn, pause_btn, _mobile_menu_btn]:
		if b != null:
			b.custom_minimum_size = Vector2(float(m_btn_widths.get(b, 64.0 * top_fit)), m_btn_h)
			b.add_theme_font_size_override("font_size", m_btn_fs)
	var m_res_fs := int(round(14.0 * top_fit))
	var m_ico_sz := roundf(22.0 * top_fit)
	for k in hud._res_val_labels:
		var rlbl := hud._res_val_labels[k] as Label
		if rlbl != null:
			rlbl.add_theme_font_size_override("font_size", m_res_fs)
	for k in hud._res_icon_rects:
		var tr := hud._res_icon_rects[k] as TextureRect
		if tr != null:
			tr.custom_minimum_size = Vector2(m_ico_sz, m_ico_sz)

	# BottomBar scaled smoothly with _hud_zoom!
	var bottom_h := clampf(roundf(130.0 * z), 96.0, safe_h * 0.36)
	bottom_bar.anchor_left = 0.0
	bottom_bar.anchor_right = 1.0
	bottom_bar.anchor_top = 1.0
	bottom_bar.anchor_bottom = 1.0
	bottom_bar.offset_left = ins_l
	bottom_bar.offset_right = -ins_r
	bottom_bar.offset_top = -(ins_b + bottom_h)
	bottom_bar.offset_bottom = -ins_b

	var left_w := clampf(roundf(204.0 * z), 156.0, safe_w * 0.27)
	if hud._bot_left_orig_wrap != null:
		hud._bot_left_orig_wrap.custom_minimum_size = Vector2(left_w, 0.0)
		left_info.custom_minimum_size = Vector2.ZERO
	else:
		left_info.custom_minimum_size = Vector2(left_w, 0.0)
	var orig_hud := theme_loader.is_sandstone_hud()
	if hud._minimap_orig_frame != null:
		if orig_hud and hud._orig_bot_right_tex != null:
			var mm_w := clampf(roundf(240.0 * bottom_h / 126.0), 150.0, safe_w * 0.30)
			hud._minimap_orig_frame.custom_minimum_size = Vector2(mm_w, bottom_h)
		else:
			var map_h := clampf(bottom_h - 14.0, 84.0, 176.0)
			hud._minimap_orig_frame.custom_minimum_size = Vector2(clampf(map_h * 1.65, 145.0, safe_w * 0.28), map_h)
		minimap.custom_minimum_size = Vector2.ZERO
	else:
		var map_h2 := clampf(bottom_h - 14.0, 84.0, 176.0)
		minimap.custom_minimum_size = Vector2(clampf(map_h2 * 1.65, 145.0, safe_w * 0.28), map_h2)
	action_grid.columns = 3 if safe_w < 880.0 else 4
	if action_grid != null:
		var tsz := hud._action_tile_size()
		for ch in action_grid.get_children():
			if ch is Button:
				(ch as Button).custom_minimum_size = tsz
				if ch.has_meta("production"):
					hud._fit_touch_action(ch)
				else:
					(ch as Button).add_theme_font_size_override("font_size", int(round(13.5 * z)))
	if hud._sel_portrait != null and hud._sel_portrait.get_parent() is Control:
		var ps := roundf(46.0 * z)
		(hud._sel_portrait.get_parent() as Control).custom_minimum_size = Vector2(ps, ps)
	if hud._sel_title_lbl != null:
		hud._sel_title_lbl.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if hud._sel_hp_lbl != null:
		hud._sel_hp_lbl.add_theme_font_size_override("font_size", int(round(12.0 * z)))
	if selection_label != null:
		selection_label.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if hint_label != null:
		hint_label.add_theme_font_size_override("font_size", int(round(13.5 * z)))
	if hud._bot_mid_orig_bg != null:
		hud._bot_mid_orig_bg.queue_redraw()

	# Right-side Touch Rail (above BottomBar, growing inward to the left, clear of rounded corners)
	var rail_w := roundf(114.0 * top_fit)
	var rail_h := roundf(148.0 * top_fit)
	if _touch_rail != null:
		_touch_rail.anchor_left = 1.0
		_touch_rail.anchor_right = 1.0
		_touch_rail.anchor_top = 1.0
		_touch_rail.anchor_bottom = 1.0
		_touch_rail.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_touch_rail.offset_left = -(ins_r + rail_w + 8.0)
		_touch_rail.offset_right = -(ins_r + 6.0)
		_touch_rail.offset_top = -(ins_b + bottom_h + rail_h + 10.0)
		_touch_rail.offset_bottom = -(ins_b + bottom_h + 8.0)
	if _box_select_btn != null:
		_box_select_btn.custom_minimum_size = Vector2(rail_w, roundf(42.0 * top_fit))
	if _deselect_btn != null:
		_deselect_btn.custom_minimum_size = Vector2(rail_w, roundf(38.0 * top_fit))

	# Floating Confirm Bar (centered above BottomBar)
	if _touch_confirm_bar != null:
		var bar_half_w := minf(safe_w * 0.38, roundf(270.0 * top_fit))
		_touch_confirm_bar.anchor_left = 0.5
		_touch_confirm_bar.anchor_right = 0.5
		_touch_confirm_bar.anchor_top = 1.0
		_touch_confirm_bar.anchor_bottom = 1.0
		_touch_confirm_bar.offset_left = -bar_half_w
		_touch_confirm_bar.offset_right = bar_half_w
		_touch_confirm_bar.offset_top = -(ins_b + bottom_h + roundf(58.0 * top_fit))
		_touch_confirm_bar.offset_bottom = -(ins_b + bottom_h + 8.0)

	# Floating Toast & Objective Label (below TopBar)
	objective_label.offset_top = ins_t + top_h + 6.0
	objective_label.offset_bottom = ins_t + top_h + 32.0
	if _touch_toast_panel != null:
		var toast_hw := minf(safe_w * 0.40, 320.0)
		_touch_toast_panel.anchor_left = 0.5
		_touch_toast_panel.anchor_right = 0.5
		_touch_toast_panel.anchor_top = 0.0
		_touch_toast_panel.anchor_bottom = 0.0
		_touch_toast_panel.offset_left = -toast_hw
		_touch_toast_panel.offset_right = toast_hw
		_touch_toast_panel.offset_top = ins_t + top_h + 6.0
		_touch_toast_panel.offset_bottom = ins_t + top_h + 42.0

	# Responsive Modals sized inside Safe Area
	var mod_hw := minf(safe_w * 0.45, 480.0)
	var mod_hh := minf(safe_h * 0.44, 320.0)
	for modal in [setup_dialog._setup_panel, diplomacy._diplo_panel, tech_tree._tech_panel, cheat_dialog._cheat_panel, settings._settings_panel, results._summary_panel, mp_panel, saves._save_panel, history._history_panel, password_dialog._pwd_panel, assets_importer._assets_import_panel, _mobile_menu_panel]:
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
		var menu_hh := minf(safe_h * 0.44, 310.0)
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
		var box_style := _mobile_btn_style_active if _touch_box_mode else _mobile_btn_style_normal
		if _box_select_btn.get_theme_stylebox("normal") != box_style:
			_box_select_btn.add_theme_stylebox_override("normal", box_style)
			_box_select_btn.add_theme_color_override("font_color", Color(1.0, 0.95, 0.81))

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


# ---------------------------------------------------------------------------
# Modern QoL TopBar, Live Chat/Cheat Feed & Full Game Lifecycle Screens
# ---------------------------------------------------------------------------

func _apply_unified_ui_theme() -> void:
	ui_theme_provider.sync_from(theme_loader, settings._colorblind_mode)
	var orig := ui_theme_provider.is_light()
	var eff_z := _effective_hud_zoom()
	_last_built_theme_zoom = eff_z
	var built: Dictionary = UiThemeManagerScript.build_theme(orig, eff_z, _is_touch_ui, theme_loader)
	var th: Theme = built["theme"]
	var panel_sb: StyleBox = built["panel_sb"]
	var inner_sb: StyleBox = built["inner_sb"]

	# Apply theme to HUD bars too so ActionScroll & TopBar get 1997 Sandstone Scrollbars & Tooltips!
	if bottom_bar != null:
		bottom_bar.theme = th
	if top_bar != null:
		top_bar.theme = th
	if hud._top_btn_bar != null:
		hud._top_btn_bar.theme = th
	if lobby_ui._mp_slots_frame != null:
		lobby_ui._mp_slots_frame.add_theme_stylebox_override("panel", inner_sb)
	if assets_importer._assets_import_prog_panel != null:
		assets_importer._assets_import_prog_panel.add_theme_stylebox_override("panel", inner_sb)
	if results._summary_chart != null and results._summary_chart.has_method("set_light_theme"):
		results._summary_chart.set_light_theme(orig)
	if history._history_chart != null and history._history_chart.has_method("set_light_theme"):
		history._history_chart.set_light_theme(orig)

	var click_cb := func() -> void: audio_mgr.play_sfx("UiClick")
	for modal in _all_modals:
		if modal != null:
			UiThemeManagerScript.clear_stale_control_overrides(modal)
			modal.theme = th
			modal.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(modal)
			UiThemeManagerScript.wire_button_click_sfx(modal, click_cb)
	for extra_panel in [settings._resign_confirm_panel, hud._theme_quick_panel, results._postgame_bar, hud._pause_overlay_panel, hud._chat_cmds_panel]:
		if extra_panel != null:
			UiThemeManagerScript.clear_stale_control_overrides(extra_panel)
			extra_panel.theme = th
			extra_panel.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(extra_panel)
			UiThemeManagerScript.wire_button_click_sfx(extra_panel, click_cb)
	if menu_screens._menu_corner_top_right != null:
		UiThemeManagerScript.clear_stale_control_overrides(menu_screens._menu_corner_top_right)
		menu_screens._menu_corner_top_right.theme = th
		UiThemeManagerScript.wire_button_click_sfx(menu_screens._menu_corner_top_right, click_cb)
	if menu_screens._menu_bot_left != null:
		UiThemeManagerScript.clear_stale_control_overrides(menu_screens._menu_bot_left)
		menu_screens._menu_bot_left.theme = th
		UiThemeManagerScript.wire_button_click_sfx(menu_screens._menu_bot_left, click_cb)
	if menu_screens._menu_layer != null:
		menu_screens._menu_layer.theme = th
		UiThemeManagerScript.wire_button_click_sfx(menu_screens._menu_layer, click_cb)
	if menu_screens._loading_layer != null:
		menu_screens._loading_layer.theme = th
	if top_bar != null:
		UiThemeManagerScript.wire_button_click_sfx(top_bar, click_cb)
	if bottom_bar != null:
		UiThemeManagerScript.wire_button_click_sfx(bottom_bar, click_cb)
	if _touch_rail != null:
		_touch_rail.theme = th
		UiThemeManagerScript.wire_button_click_sfx(_touch_rail, click_cb)
	if _touch_confirm_bar != null:
		_touch_confirm_bar.theme = th
		UiThemeManagerScript.wire_button_click_sfx(_touch_confirm_bar, click_cb)
	for sl in [settings._settings_music_slider, settings._settings_sfx_slider, settings._settings_hud_zoom_slider, settings._settings_chunk_budget_slider, settings._settings_edge_scroll_slider]:
		if sl != null:
			sl.set_theme_style(orig, _effective_hud_zoom())
	updater._render_update_notes_markdown()


func _wire_1997_button_hover(btn: BaseButton) -> void:
	# Kept as a clean reset helper: 1997 hover now uses uniform absolute-pixel StyleBox expand_margin!
	if btn != null:
		btn.scale = Vector2.ONE


func _wire_1997_hover_tree(node: Node) -> void:
	if node is BaseButton:
		(node as BaseButton).scale = Vector2.ONE
	for ch in node.get_children():
		_wire_1997_hover_tree(ch)


func _apply_sandstone_label_contrast(node: Node, _orig: bool) -> void:
	ui_theme_provider.apply_to_tree(node)


func _load_offline_profile() -> void:
	_offline_profile = {"playtime_secs": 0, "matches_played": 0, "wins": 0, "losses": 0, "resources": 0, "kills": 0, "migrated_accounts": []}
	if not FileAccess.file_exists(OFFLINE_ENC_PATH):
		return
	var f := FileAccess.open_encrypted_with_pass(OFFLINE_ENC_PATH, FileAccess.READ, ENC_KEY)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		for k in parsed:
			_offline_profile[k] = parsed[k]


func _save_offline_profile() -> void:
	var f := FileAccess.open_encrypted_with_pass(OFFLINE_ENC_PATH, FileAccess.WRITE, ENC_KEY)
	if f == null:
		return
	f.store_string(JSON.stringify(_offline_profile))


func _record_offline_match(won: bool) -> void:
	_offline_profile["matches_played"] = int(_offline_profile.get("matches_played", 0)) + 1
	if won:
		_offline_profile["wins"] = int(_offline_profile.get("wins", 0)) + 1
	else:
		_offline_profile["losses"] = int(_offline_profile.get("losses", 0)) + 1
	var lp := _local_player_dict()
	_offline_profile["resources"] = int(_offline_profile.get("resources", 0)) + int(lp.get("food_gathered", 0)) + int(lp.get("wood_gathered", 0)) + int(lp.get("gold_gathered", 0)) + int(lp.get("stone_gathered", 0))
	_save_offline_profile()


func _migrate_offline_stats_if_needed(username: String) -> void:
	var migrated: Array = _offline_profile.get("migrated_accounts", [])
	if migrated.has(username):
		return
	var pt := int(_offline_profile.get("playtime_secs", 0))
	var mp := int(_offline_profile.get("matches_played", 0))
	if pt == 0 and mp == 0:
		return
	var payload := {
		"migration_id": "offline-%s-%d" % [username, mp + pt],
		"offline_playtime_secs": pt,
		"offline_matches": mp,
		"offline_wins": int(_offline_profile.get("wins", 0)),
		"offline_resources": int(_offline_profile.get("resources", 0)),
		"offline_kills": int(_offline_profile.get("kills", 0)),
	}
	if bridge.sync_offline_stats_json(JSON.stringify(payload)):
		migrated.append(username)
		_offline_profile["migrated_accounts"] = migrated
		_save_offline_profile()


# ---------------------------------------------------------------------------
# In-App Original 1997 Assets (.zip) Importer (Android & Desktop BYOA)
# ---------------------------------------------------------------------------

func _selected_artifact_ids() -> Array[int]:
	var out: Array[int] = []
	for a in _latest_snapshot.get("artifacts", []):
		if renderer.selected_unit_ids.has(int(a["id"])):
			out.append(int(a["id"]))
	return out


func _apply_modal_zoom(z: float) -> void:
	var vp := get_viewport_rect().size if get_viewport() != null else Vector2(1280.0, 720.0)
	var max_hw := maxf(vp.x * 0.47, 220.0)
	var max_hh := maxf(vp.y * 0.46, 170.0)
	for p in _modal_base_sizes:
		var modal := p as Control
		if modal == null or not is_instance_valid(modal):
			continue
		var base_sz: Vector2 = _modal_base_sizes[p]
		var hw := minf(roundf(base_sz.x * maxf(z, 1.0)), max_hw)
		var hh := minf(roundf(base_sz.y * maxf(z, 1.0)), max_hh)
		modal.offset_left = -hw
		modal.offset_right = hw
		modal.offset_top = -hh
		modal.offset_bottom = hh
	if mp_panel != null:
		var mp_hw := minf(roundf(375.0 * maxf(z, 1.0)), max_hw)
		var mp_hh := minf(roundf(315.0 * maxf(z, 1.0)), max_hh)
		mp_panel.offset_left = -mp_hw
		mp_panel.offset_right = mp_hw
		mp_panel.offset_top = -mp_hh
		mp_panel.offset_bottom = mp_hh
	for modal in _all_modals:
		if modal != null and is_instance_valid(modal):
			_scale_modal_titles(modal, z)
	if settings._resign_confirm_panel != null:
		_scale_modal_titles(settings._resign_confirm_panel, z)
	if lobby_ui._mp_title_lbl != null:
		lobby_ui._mp_title_lbl.add_theme_font_size_override("font_size", int(round(20.0 * z)))
	if lobby_ui._mp_room_title_lbl != null:
		lobby_ui._mp_room_title_lbl.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	if tech_tree._tech_title_lbl != null:
		tech_tree._tech_title_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))
	if results._summary_header_lbl != null:
		results._summary_header_lbl.add_theme_font_size_override("font_size", int(round(24.0 * z)))
	if results._summary_sub_lbl != null:
		results._summary_sub_lbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	if results._summary_chart != null and results._summary_chart.has_method("set_ui_scale"):
		results._summary_chart.set_ui_scale(z)
	if history._history_chart != null and history._history_chart.has_method("set_ui_scale"):
		history._history_chart.set_ui_scale(z)
	if tech_tree._tech_panel != null and tech_tree._tech_panel.visible:
		tech_tree._refresh_tech_tree_panel()
	if results._summary_panel != null and results._summary_panel.visible:
		results._refresh_summary_panel()


func _scale_modal_titles(node: Node, z: float) -> void:
	if node is Label and node.has_meta("_modal_title"):
		(node as Label).add_theme_font_size_override("font_size", int(round(21.0 * z)))
	for ch in node.get_children():
		_scale_modal_titles(ch, z)


func _app_version() -> String:
	if bridge != null and bridge.has_method("get_app_version"):
		var v := str(bridge.get_app_version()).strip_edges()
		if not v.is_empty():
			return v
	return APP_VERSION


## Automatic resolution / DPI display scale factor relative to Full HD (1920x1080 = 1.0x).
## On 1440p -> ~1.33x, on 4K (3840x2160) -> 2.0x so UI & cursors stay crisp and never microscopic!
func _display_scale_factor() -> float:
	if _is_touch_ui:
		return 1.0
	var scale_f := 1.0
	if get_viewport() != null:
		var vp := get_viewport().get_visible_rect().size
		if vp.x > 100.0 and vp.y > 100.0:
			scale_f = maxf(scale_f, minf(vp.x / 1920.0, vp.y / 1080.0))
	if scale_f < 1.05:
		var scr := DisplayServer.window_get_current_screen()
		var os_s := DisplayServer.screen_get_scale(scr)
		if os_s > 1.05 and get_viewport() != null:
			# On HiDPI platforms where viewport stays logical, check physical screen height
			var scr_sz := DisplayServer.screen_get_size(scr)
			var vp_h := get_viewport().get_visible_rect().size.y
			if float(scr_sz.y) > vp_h * 1.35:
				scale_f = maxf(scale_f, 1.0)
			else:
				scale_f = maxf(scale_f, os_s)
	return clampf(scale_f, 1.0, 2.5)


func _effective_hud_zoom() -> float:
	var ds := _display_scale_factor()
	return clampf(_hud_zoom * ds, settings.HUD_ZOOM_MIN, settings.HUD_ZOOM_MAX * ds)


func _hud_bar_zoom() -> float:
	var ds := _display_scale_factor()
	var z := _effective_hud_zoom()
	if get_viewport() != null:
		var vp_h := get_viewport().get_visible_rect().size.y
		if vp_h > 100.0:
			# Allow full 200% on 1080p/4K+, while preserving map playability on smaller windows.
			z = minf(z, clampf((vp_h * 0.76) / 232.0, settings.HUD_ZOOM_MIN, settings.HUD_ZOOM_MAX * ds))
	return z


func _get_scaled_cursor(cursor_key: String) -> Dictionary:
	var ds := _display_scale_factor()
	var scale_f := clampf(_effective_hud_zoom(), settings.HUD_ZOOM_MIN, settings.HUD_ZOOM_MAX * ds)
	if absf(scale_f - _scaled_cursors_zoom) > 0.02:
		_scaled_cursors.clear()
		_scaled_cursors_zoom = scale_f
	if _scaled_cursors.has(cursor_key):
		return _scaled_cursors[cursor_key]
	var raw := theme_loader.get_cursor(cursor_key)
	if raw.is_empty():
		return {}
	var tex: Texture2D = raw["texture"]
	var hot: Vector2 = raw["hotspot"]
	if tex == null:
		return {}
	var img := tex.get_image()
	if img == null or img.is_empty():
		return raw
	var nw := clampi(int(round(float(img.get_width()) * scale_f)), 16, 192)
	var nh := clampi(int(round(float(img.get_height()) * scale_f)), 16, 192)
	var scaled_img := img.duplicate()
	scaled_img.resize(nw, nh, Image.INTERPOLATE_NEAREST)
	var out := {
		"texture": ImageTexture.create_from_image(scaled_img),
		"hotspot": Vector2(
			clampf(hot.x * scale_f, 0.0, float(nw - 1)),
			clampf(hot.y * scale_f, 0.0, float(nh - 1))
		),
	}
	_scaled_cursors[cursor_key] = out
	return out


func _apply_custom_cursors() -> void:
	if _is_touch_ui:
		return
	_custom_cursor_mode = ""
	if not theme_loader.is_original():
		for shape in [
			Input.CURSOR_ARROW,
			Input.CURSOR_POINTING_HAND,
			Input.CURSOR_WAIT,
			Input.CURSOR_BUSY,
			Input.CURSOR_CROSS,
			Input.CURSOR_MOVE,
			Input.CURSOR_HELP,
		]:
			Input.set_custom_mouse_cursor(null, shape)
		return
	var pairs := [
		["cursor_arrow", Input.CURSOR_ARROW],
		["cursor_hand", Input.CURSOR_POINTING_HAND],
		["cursor_wait", Input.CURSOR_WAIT],
		["cursor_wait", Input.CURSOR_BUSY],
		["cursor_target", Input.CURSOR_CROSS],
		["cursor_move", Input.CURSOR_MOVE],
		["cursor_help", Input.CURSOR_HELP],
	]
	for pair in pairs:
		var c := _get_scaled_cursor(str(pair[0]))
		if not c.is_empty():
			Input.set_custom_mouse_cursor(c["texture"], int(pair[1]), c["hotspot"])


func _update_dynamic_cursor() -> void:
	if _is_touch_ui or not theme_loader.is_original():
		return
	var want := "cursor_arrow"
	if not _any_modal_open() and not hud._is_chat_bar_open():
		var mpos := get_viewport().get_mouse_position()
		if not _is_screen_pos_over_hud(mpos):
			var hkind := str(renderer.hovered_entity.get("kind", ""))
			if renderer.build_ghost_kind >= 0 or not _command_mode.is_empty():
				want = "cursor_target"
			elif hkind == "artifact":
				# Authentic 1997 Artifact hover cursor: white circle with inward cross arrows (SLP 51000 frame 5)!
				want = "cursor_target"
			elif not renderer.selected_unit_ids.is_empty() and not _latest_snapshot.is_empty():
				if hkind == "unit":
					var uid_h := int(renderer.hovered_entity.get("id", -1))
					var local_team := _local_player_team()
					for u in _latest_snapshot.get("units", []):
						if int(u["id"]) == uid_h and _player_team(int(u["owner"])) != local_team:
							want = "cursor_attack"
							break
				elif hkind == "building":
					var bid_h := int(renderer.hovered_entity.get("id", -1))
					var local_team := _local_player_team()
					for b in _latest_snapshot.get("buildings", []):
						if int(b["id"]) == bid_h and _player_team(int(b["owner"])) != local_team:
							want = "cursor_attack"
							break
				elif hkind == "resource":
					var rid_h := int(renderer.hovered_entity.get("id", -1))
					var is_live_hunt := false
					for r in _latest_snapshot.get("resources", []):
						if int(r["id"]) == rid_h and bool(r.get("is_huntable", false)) and bool(r.get("alive", false)):
							is_live_hunt = true
							break
					want = "cursor_attack" if is_live_hunt else "cursor_hand"
				elif hkind == "ruin":
					want = "cursor_hand"
	if want == _custom_cursor_mode:
		return
	_custom_cursor_mode = want
	var c := _get_scaled_cursor(want)
	if not c.is_empty():
		Input.set_custom_mouse_cursor(c["texture"], Input.CURSOR_ARROW, c["hotspot"])


func _on_assets_imported() -> void:
	setup_dialog._refresh_classic_setup()
	audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
	audio_mgr.set_audio_theme(ThemeLoader.THEME_ORIGINAL)
	_sync_theme_everywhere()
	settings._save_encrypted_settings()


func _on_skirmish_requested() -> void:
	menu_screens._enter_loading_screen(AppScreen.IN_GAME, 0.55, true, "KARTE WIRD GENERIERT...")
