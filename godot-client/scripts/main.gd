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
const MobileHudControllerScript := preload("res://scripts/ui/mobile_hud_controller.gd")
const InputControllerScript := preload("res://scripts/input_controller.gd")
const ActionPanelScript := preload("res://scripts/ui/action_panel.gd")
const TooltipControllerScript := preload("res://scripts/ui/tooltip_controller.gd")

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
var mobile_hud := MobileHudControllerScript.new(self)
var controls := InputControllerScript.new(self)
var action_panel := ActionPanelScript.new(self)
var tooltips := TooltipControllerScript.new(self)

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
var _cli_show_mp: bool = false
var _last_seen_turn: int = -1
var _paused: bool = false
var _speed_idx: int = 1  # 0=Slow(1.0x), 1=Normal(1.5x), 2=Fast(2.0x)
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
var _touch_toast_lbl: Label:
	get: return mobile_hud._touch_toast_lbl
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
var _modal_base_sizes: Dictionary = {}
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
	_is_touch_ui = mobile_hud._detect_touch_environment()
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
	tooltips._ensure_hover_rich_label()

	# Keep mp_panel, pwd_panel & assets import above _menu_layer + _modal_scrim
	_all_modals.append(mp_panel)
	mp_panel.visibility_changed.connect(_sync_modal_backdrop)
	canvas_layer.move_child(mp_panel, canvas_layer.get_child_count() - 1)
	canvas_layer.move_child(password_dialog._pwd_panel, canvas_layer.get_child_count() - 1)
	if assets_importer._assets_import_panel != null:
		canvas_layer.move_child(assets_importer._assets_import_panel, canvas_layer.get_child_count() - 1)

	if _is_touch_ui:
		mobile_hud._build_mobile_ui()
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
		mobile_hud._handle_android_back_button()


func _handle_android_back_button() -> void:
	mobile_hud._handle_android_back_button()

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
	if mobile_hud._mobile_menu_panel != null: mobile_hud._mobile_menu_panel.visible = false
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
	if mobile_hud._touch_rail != null:
		mobile_hud._touch_rail.visible = (_app_screen == AppScreen.IN_GAME and _is_touch_ui and not open)
	if mobile_hud._touch_confirm_bar != null and open:
		mobile_hud._touch_confirm_bar.visible = false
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
	controls._command_mode = ""
	controls._touch_box_mode = false
	controls._delete_confirm_until_ms = 0
	banner_label.visible = false
	_close_all_modals()
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	controls._cancel_build_ghost()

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
	action_panel._rebuild_action_panel(true)
	mobile_hud._update_touch_controls_ui()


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
					action_panel._rebuild_action_panel(false)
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
			controls._update_build_ghost_hover()
			tooltips._update_hover_tooltip()
			controls._update_dynamic_cursor()
			hud._update_score_overlay()
			if _is_touch_ui:
				controls._process_touch_timers()
				mobile_hud._update_touch_controls_ui()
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
			action_panel._rebuild_action_panel(true)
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
	var mobile_menu_open := mobile_hud._mobile_menu_panel != null and mobile_hud._mobile_menu_panel.visible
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
	tooltips._update_hover_tooltip()


func _input(event: InputEvent) -> void:
	controls._input(event)


func _unhandled_input(event: InputEvent) -> void:
	controls._unhandled_input(event)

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


func _rebuild_action_panel(force: bool) -> void:
	action_panel._rebuild_action_panel(force)


func _production_rows(bid: int) -> Array:
	return action_panel._production_rows(bid)


func _production_tip(row: Dictionary) -> String:
	return action_panel._production_tip(row)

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
	if mobile_hud._mobile_theme_btn != null:
		mobile_hud._mobile_theme_btn.text = lbl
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
	controls._apply_custom_cursors()
	action_panel._rebuild_action_panel(true)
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
	if mobile_hud._mobile_music_btn != null:
		mobile_hud._mobile_music_btn.text = "Musik: AN ||" if on else "Musik: AUS ▶"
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
	if mobile_hud._touch_rail != null:
		mobile_hud._touch_rail.theme = th
		UiThemeManagerScript.wire_button_click_sfx(mobile_hud._touch_rail, click_cb)
	if mobile_hud._touch_confirm_bar != null:
		mobile_hud._touch_confirm_bar.theme = th
		UiThemeManagerScript.wire_button_click_sfx(mobile_hud._touch_confirm_bar, click_cb)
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


func _on_assets_imported() -> void:
	setup_dialog._refresh_classic_setup()
	audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
	audio_mgr.set_audio_theme(ThemeLoader.THEME_ORIGINAL)
	_sync_theme_everywhere()
	settings._save_encrypted_settings()


func _on_skirmish_requested() -> void:
	menu_screens._enter_loading_screen(AppScreen.IN_GAME, 0.55, true, "KARTE WIRD GENERIERT...")
