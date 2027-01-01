extends Node2D

## Thin Godot 4 AoE 1 Client Coordinator (Zero Game Logic).
## Full Original AoE 1 + Rise of Rome UX:
## - Complete Skirmish & Lobby Setup Dialog (Age, AI Difficulty, 7 Map Types, 7 Map Sizes,
##   16 Civilizations + Bonuses, Resources/Deathmatch, Victory Rules, Reveal Map, Speed, Pop Limit, Teams)
## - 0 A.D. Ancient (default) / HQ Art / Classic Pixel live theme switching + 0 A.D. CC-BY-SA audio
## - 17 Buildings (incl. Dock), 22 Units (Land + Naval), 27 Technologies, Tech Tree & Diplomacy/Tribute UI
## - Control Groups (Ctrl+1..9), Attack-Move (A), Patrol (P), Unit Stances, Delete (Del), Pause (ESC)

const L10n := preload("res://scripts/ui/l10n.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const EventFeedback := preload("res://scripts/ui/event_feedback.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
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
const ThemeControllerScript := preload("res://scripts/ui/theme_controller.gd")
const OfflineProfileScript := preload("res://scripts/ui/offline_profile.gd")
const ChatControllerScript := preload("res://scripts/ui/chat_controller.gd")

var session := GameSession.new()
var views := SceneViews.new()
var navigation := UiNavigation.new()
var feedback := EventFeedback.new(session, views)
var ui := UiContext.new(session, views)
var assets_importer := AssetsImporterPanelScript.new(ui, session, views, navigation)
var password_dialog := PasswordPanelScript.new(ui, session, views, navigation)
var saves := SaveLoadPanelScript.new(ui, session, views, navigation)
var history := HistoryPanelScript.new(ui, session, views, navigation)
var cheat_dialog := CheatPanelScript.new(ui, session, views, navigation)
var diplomacy := DiplomacyPanelScript.new(ui, session, views, navigation)
var tech_tree := TechTreePanelScript.new(ui, session, views, navigation)
var results := SummaryReplayPanelScript.new(ui, session, views, navigation)
var lobby_ui := MultiplayerLobbyPanelScript.new(ui, session, views, navigation)
var setup_dialog := SkirmishSetupPanelScript.new(ui, session, views, navigation)
var settings := SettingsPanelScript.new(ui, session, views, navigation)
var updater := GithubUpdaterScript.new(ui, session, views)
var menu_screens := MainMenuScreensScript.new(ui, session, views, navigation)
var hud := HudControllerScript.new(ui, session, views, navigation)
var mobile_hud := MobileHudControllerScript.new(ui, session, views, navigation)
var controls := InputControllerScript.new(ui, session, views, navigation)
var action_panel := ActionPanelScript.new(ui, session, views)
var tooltips := TooltipControllerScript.new(ui, session, views, navigation)
var theme_ui := ThemeControllerScript.new(ui, session, views, navigation)
var profile_store := OfflineProfileScript.new(ui, session)
var chat_ui := ChatControllerScript.new(ui, session, views, navigation)

@onready var bridge: AoeGameBridge = $AoeGameBridge
@onready var camera: CameraController = $Camera2D
@onready var renderer: IsoRenderer = $IsoRenderer
@onready var audio_mgr: AudioManager = $AudioManager
@onready var canvas_layer: CanvasLayer = $CanvasLayer

var idle_btn: Button:
	get: return views.idle_btn
var speed_btn: Button:
	get: return views.speed_btn
var hover_panel: PanelContainer:
	get: return views.hover_panel
var hover_label: Label:
	get: return views.hover_label

var bottom_bar: PanelContainer:
	get: return views.bottom_bar
var selection_label: Label:
	get: return views.selection_label
var hint_label: Label:
	get: return views.hint_label
var action_grid: GridContainer:
	get: return views.action_grid


const AppScreen = GameSession.AppScreen

var theme_loader := ThemeLoader.new()
var ui_theme_provider = UiThemeProviderScript.new()
var _app_screen: int:
	get: return session.app_screen
	set(value): session.app_screen = value

var _sandbox_accum: float = 0.0
var _latest_snapshot: Dictionary:
	get: return session.latest_snapshot
	set(value): session.latest_snapshot = value
var _cli_cam_zoom: float = -1.0
var _cli_hud_zoom: float = -1.0
var _cli_show_mp: bool = false
var _paused: bool:
	get: return session.paused
	set(value): session.paused = value
var _speed_idx: int:
	get: return session.speed_idx
	set(value): session.speed_idx = value
var _screenshot_frames: int = 0
var _screenshot_open_setup: bool = false
var _cli_skip_intro: bool = false
var _cli_show_menu: bool = false
var _cli_show_loading: bool:
	get: return session.cli_show_loading
	set(value): session.cli_show_loading = value
var _cli_show_summary: bool = false
var _cli_run_cheats: bool = false
var _cli_cheats_fired: bool = false
var _cli_show_debug: bool = false
var _cli_show_settings: bool = false
var _cli_show_tech: bool = false
var _cli_show_quick_hud: bool = false
var _cli_show_pause: bool = false

# Touch / Mobile UI & Gesture State
var _is_touch_ui: bool:
	get: return session.is_touch_ui
	set(value): session.is_touch_ui = value
var _touch_toast_lbl: Label:
	get: return mobile_hud._touch_toast_lbl
# Full Game Screens (Intro Video, Loading, Main Menu) & Modern QoL Modals
var _all_modals: Array[Control]:
	get: return navigation.modals
var _window_focused: bool = true

var _modal_scrim: ColorRect
var _ambient_sound_timer: float = 4.0
var _playtime_accum: float = 0.0
var _setup_panel: PanelContainer:
	get: return ui.dialogs.setup_panel
var _setup_opts: Dictionary:
	get: return setup_dialog._setup_opts
var _classic_maps: Array:
	get: return setup_dialog._classic_maps
var _scenario_editor: Control:
	get: return ui.dialogs.scenario_editor
var _tech_tabs: TabContainer:
	get: return tech_tree._tech_tabs
var _current_setup: Dictionary:
	get: return session.current_setup
	set(value): session.current_setup = value


const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")
const MUSIC_MODES = GameSession.MUSIC_MODES
const SFX_MODES = GameSession.SFX_MODES
const ENC_KEY = GameSession.ENC_KEY
const CREDS_ENC_PATH = GameSession.CREDS_ENC_PATH
const SAVES_DIR = GameSession.SAVES_DIR
const APP_VERSION = GameSession.APP_VERSION


func _connect_ui_requests() -> void:
	ui.events.open_assets_import_panel_requested.connect(assets_importer._open_assets_import_panel)
	ui.events.open_password_panel_requested.connect(password_dialog._open_password_panel)
	ui.events.open_save_load_panel_requested.connect(saves._open_save_load_panel)
	ui.events.open_history_panel_requested.connect(history._open_history_panel)
	ui.events.populate_history_panel_requested.connect(history._populate_history_panel)
	ui.events.open_cheat_panel_requested.connect(cheat_dialog._on_cheat_panel_pressed)
	ui.events.submit_cheat_code_requested.connect(cheat_dialog._submit_cheat_code)
	ui.events.open_diplomacy_requested.connect(diplomacy._on_diplomacy_pressed)
	ui.events.open_tech_tree_requested.connect(tech_tree._on_tech_tree_pressed)
	ui.events.refresh_tech_tree_panel_requested.connect(tech_tree._refresh_tech_tree_panel)
	ui.events.apply_replay_bar_zoom_requested.connect(results._apply_replay_bar_zoom)
	ui.events.open_summary_panel_requested.connect(results._open_summary_panel)
	ui.events.refresh_summary_panel_requested.connect(results._refresh_summary_panel)
	ui.events.start_latest_replay_requested.connect(results._start_latest_replay)
	ui.events.sync_postgame_ui_requested.connect(results._sync_postgame_ui)
	ui.events.update_replay_bar_requested.connect(results._update_replay_bar)
	ui.events.multiplayer_toggle_requested.connect(lobby_ui._on_toggle_mp_pressed)
	ui.events.populate_civ_option_requested.connect(lobby_ui._populate_civ_option)
	ui.events.refresh_mp_view_visibility_requested.connect(lobby_ui._refresh_mp_view_visibility)
	ui.events.open_skirmish_setup_requested.connect(setup_dialog._on_new_skirmish_pressed)
	ui.events.read_setup_from_ui_requested.connect(setup_dialog._read_setup_from_ui)
	ui.events.autofarm_toggle_requested.connect(settings._on_autofarm_toggled)
	ui.events.locale_changed_requested.connect(_on_locale_changed)
	ui.events.open_settings_requested.connect(settings._on_settings_pressed)
	ui.events.open_resign_confirm_panel_requested.connect(settings._open_resign_confirm_panel)
	ui.events.refresh_keybind_buttons_requested.connect(settings._refresh_keybind_buttons)
	ui.events.save_encrypted_settings_requested.connect(settings._save_encrypted_settings)
	ui.events.check_for_github_updates_requested.connect(updater._check_for_github_updates)
	ui.events.render_update_notes_markdown_requested.connect(updater._render_update_notes_markdown)
	ui.events.setup_github_updater_nodes_requested.connect(updater._setup_github_updater_nodes)
	ui.events.start_github_update_download_requested.connect(updater._start_github_update_download)
	ui.events.apply_startscreen_zoom_requested.connect(menu_screens._apply_startscreen_zoom)
	ui.events.complete_loading_screen_requested.connect(menu_screens._complete_loading_screen)
	ui.events.finish_intro_video_requested.connect(menu_screens._finish_intro_video)
	ui.events.refresh_menu_backdrops_requested.connect(menu_screens._refresh_menu_backdrops)
	ui.events.apply_hud_theme_styling_requested.connect(hud._apply_hud_theme_styling)
	ui.events.apply_hud_zoom_requested.connect(hud._apply_hud_zoom)
	ui.events.pause_toggle_requested.connect(hud._on_pause_pressed)
	ui.events.sync_pause_ui_requested.connect(hud._sync_pause_ui)
	ui.events.theme_toggle_requested.connect(hud._on_theme_pressed)
	ui.events.refresh_selection_portrait_requested.connect(hud._refresh_selection_portrait)
	ui.events.set_debug_overlay_requested.connect(hud._set_debug_overlay)
	ui.events.toast_requested.connect(hud._show_toast)
	ui.events.update_hud_requested.connect(hud._update_hud)
	ui.events.update_speed_button_label_requested.connect(hud._update_speed_button_label)
	ui.events.apply_responsive_layout_requested.connect(mobile_hud._apply_responsive_layout)
	ui.events.touch_toast_requested.connect(mobile_hud._show_touch_toast)
	ui.events.apply_custom_cursors_requested.connect(controls._apply_custom_cursors)
	ui.events.begin_build_ghost_requested.connect(controls._begin_build_ghost)
	ui.events.cancel_build_ghost_requested.connect(controls._cancel_build_ghost)
	ui.events.confirm_build_placement_requested.connect(controls._confirm_build_placement)
	ui.events.select_next_idle_villager_requested.connect(controls._select_next_idle_villager)
	ui.events.trigger_delete_selected_with_confirm_requested.connect(controls._trigger_delete_selected_with_confirm)
	ui.events.fit_touch_action_requested.connect(action_panel._fit_touch_action)
	ui.events.rebuild_action_panel_requested.connect(action_panel._rebuild_action_panel)
	ui.events.sync_action_grid_columns_requested.connect(action_panel._sync_action_grid_columns)
	ui.events.apply_modal_zoom_requested.connect(theme_ui._apply_modal_zoom)
	ui.events.apply_unified_ui_theme_requested.connect(theme_ui._apply_unified_ui_theme)
	ui.events.music_toggle_requested.connect(theme_ui._on_music_pressed)
	ui.events.refresh_track_labels_requested.connect(theme_ui._refresh_track_labels)
	ui.events.sync_theme_everywhere_requested.connect(theme_ui._sync_theme_everywhere)
	ui.events.migrate_offline_stats_if_needed_requested.connect(profile_store._migrate_offline_stats_if_needed)
	ui.events.open_discreet_chat_bar_requested.connect(chat_ui._open_discreet_chat_bar)
	ui.events.refresh_chat_feed_requested.connect(hud._on_refresh_chat_feed_requested)
	ui.events.scroll_chat_to_bottom_requested.connect(chat_ui._scroll_chat_to_bottom)
	ui.events.sync_chat_feed_layout_requested.connect(chat_ui._sync_chat_feed_layout)


func _ready() -> void:
	L10n.ensure_loaded()
	_connect_ui_requests()
	feedback.alert_requested.connect(hud._show_toast)
	feedback.attack_alert_requested.connect(func(msg: String, tile: Vector2i) -> void:
		if _is_touch_ui:
			mobile_hud._show_attack_toast(msg, tile)
		else:
			hud._show_toast(msg)
	)
	navigation.layer = canvas_layer
	navigation.screen_requested.connect(_set_app_screen)
	navigation.backdrop_requested.connect(_sync_modal_backdrop)
	navigation.close_requested.connect(_close_all_modals)
	navigation.map_sync_requested.connect(_sync_map_from_bridge)
	navigation.center_requested.connect(_center_camera_on_player_base)
	navigation.skirmish_requested.connect(_start_skirmish_from_setup)
	navigation.confinement_requested.connect(_update_mouse_confinement)
	views.bind(canvas_layer, camera, renderer, audio_mgr, theme_loader, ui_theme_provider)
	session.bridge = bridge
	setup_dialog.start_skirmish_requested.connect(_on_skirmish_requested)
	assets_importer.assets_imported.connect(_on_assets_imported)
	# Wine and some Windows installations lack the UI symbol glyphs.
	if OS.has_feature("windows"):
		var symbols := load("res://assets/fonts/windows/DejaVuSans.ttf") as Font
		var ui_font := views.top_bar.get_theme_default_font()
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
	views.minimap.camera = camera
	views.minimap.flare_requested.connect(func(ftile: Vector2i) -> void:
		if _app_screen == AppScreen.IN_GAME and bridge.has_active_world() and not bridge.is_replay_active():
			bridge.issue_send_flare(ftile.x, ftile.y)
			views.minimap.add_ping(ftile, Color(1.0, 0.88, 0.22), 5.0)
			audio_mgr.play_sfx("Flare")
	)
	hover_panel.visible = false
	views.objective_label.visible = false

	# Parse CLI arguments early (for automated testing, custom themes & quick launch)
	var cli_theme_override := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			session.screenshot_path = arg.substr("--screenshot=".length())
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
				_cli_hud_zoom = clampf(float(hz), ui.preferences.HUD_ZOOM_MIN, ui.preferences.HUD_ZOOM_MAX)
		elif arg.begins_with("--cam-zoom="):
			var cz := arg.substr("--cam-zoom=".length())
			if cz.is_valid_float():
				_cli_cam_zoom = clampf(float(cz), 0.25, 2.20)
		elif arg.begins_with("--theme="):
			cli_theme_override = arg.substr("--theme=".length()).to_lower()

	settings._reset_keybindings_to_defaults()
	settings._load_encrypted_settings()
	if _cli_hud_zoom > 0.0:
		session.hud_zoom = _cli_hud_zoom
	if not cli_theme_override.is_empty():
		theme_loader.hud_style = "auto"
		match cli_theme_override:
			"original": theme_loader.set_theme(ThemeLoader.THEME_ORIGINAL)
			"original_hd", "original_1997_hd", "1997_hd", "hd": theme_loader.set_theme(ThemeLoader.THEME_ORIGINAL_HD)
			"0ad": theme_loader.set_theme(ThemeLoader.THEME_HQ)
			"hq", "enhanced": theme_loader.set_theme(ThemeLoader.THEME_HQ)
			"pixel": theme_loader.set_theme(ThemeLoader.THEME_PIXEL_CLASSIC)
	profile_store._load_offline_profile()
	ui_theme_provider.sync_from(theme_loader, ui.preferences.colorblind_mode)
	views.theme_btn.text = ui.layout.compact_theme_btn_label()
	audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
	audio_mgr.set_audio_theme(theme_loader.active_theme)

	var parsed_civs = JSON.parse_string(bridge.get_civ_list_json())
	if parsed_civs is Array:
		session.civ_catalog = parsed_civs

	# Add Original-inspired Resource Icon TopBar, Portrait Card, Discreet Chat Bar & Debug Insights Overlay
	hud._build_modern_topbar_controls()
	hud._build_theme_quick_panel()
	hud._build_selection_portrait_card()
	chat_ui._build_chat_feed_overlay()
	chat_ui._build_discreet_chat_bar()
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

	# Keep views.mp_panel, pwd_panel & assets import above _menu_layer + _modal_scrim
	_all_modals.append(views.mp_panel)
	views.mp_panel.visibility_changed.connect(_sync_modal_backdrop)
	canvas_layer.move_child(views.mp_panel, canvas_layer.get_child_count() - 1)
	canvas_layer.move_child(ui.dialogs.pwd_panel, canvas_layer.get_child_count() - 1)
	if ui.dialogs.assets_import_panel != null:
		canvas_layer.move_child(ui.dialogs.assets_import_panel, canvas_layer.get_child_count() - 1)

	if _is_touch_ui:
		mobile_hud._build_mobile_ui()
		camera.set_zoom_immediate(1.35 * ui.layout.display_scale_factor())

	settings._apply_video_settings()
	theme_ui._apply_unified_ui_theme()
	hud._apply_hud_zoom()
	get_viewport().size_changed.connect(hud._apply_hud_zoom)
	theme_ui._sync_music_play_icons()
	lobby_ui._try_mp_auto_login()

	if session.screenshot_path.is_empty():
		var fresh := int(Time.get_ticks_usec() ^ (int(Time.get_unix_time_from_system()) * 2654435761)) & 0x7FFFFFFF
		_current_setup["seed"] = fresh if fresh > 0 else 1997

	# Authentic AoE Game Flow: NEVER spawn directly into an active game unless CLI flag asks for it!
	if _cli_show_loading:
		menu_screens._enter_loading_screen(AppScreen.MAIN_MENU, 10.0, false, L10n.t("loading.title"))
	elif _cli_show_menu or _screenshot_open_setup or _cli_show_mp:
		_set_app_screen(AppScreen.MAIN_MENU)
		if _screenshot_open_setup:
			ui.dialogs.setup_panel.visible = true
			_sync_modal_backdrop()
		elif _cli_show_mp:
			views.mp_panel.visible = true
			lobby_ui._refresh_mp_view_visibility()
			_sync_modal_backdrop()
	elif _cli_skip_intro or _cli_show_summary or _cli_show_settings or _cli_show_tech or _cli_show_quick_hud or _cli_show_pause:
		_start_skirmish_from_setup()
		if _cli_show_settings:
			settings._on_settings_pressed()
		elif _cli_show_tech:
			tech_tree._on_tech_tree_pressed()
		elif _cli_show_quick_hud and ui.hud.theme_quick_panel != null:
			ui.hud.theme_quick_panel.visible = true
			theme_ui._refresh_track_labels()
			hud._apply_hud_zoom()
		elif _cli_show_pause:
			_paused = true
			hud._sync_pause_ui()
	else:
		if ui.layout.has_intro_video():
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
	if ui.dialogs.assets_import_thread != null and ui.dialogs.assets_import_thread.is_started():
		ui.dialogs.assets_import_cancel = true
		ui.dialogs.assets_import_thread.wait_to_finish()
		ui.dialogs.assets_import_thread = null
	if ui.dialogs.assets_stage_src != null:
		ui.dialogs.assets_stage_src.close()
		ui.dialogs.assets_stage_src = null
	if ui.dialogs.assets_stage_dst != null:
		ui.dialogs.assets_stage_dst.close()
		ui.dialogs.assets_stage_dst = null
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
	if _is_touch_ui or not session.screenshot_path.is_empty():
		return
	var win := get_window()
	var os_focused := DisplayServer.window_is_focused() and (win != null and win.has_focus())
	var should_confine := (
		_window_focused
		and os_focused
		and _app_screen == AppScreen.IN_GAME
		and not _paused
		and not _any_modal_open()
		and not ui.hud.is_chat_bar_open()
	)
	var desired := Input.MOUSE_MODE_CONFINED if should_confine else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != desired:
		Input.mouse_mode = desired


func _set_app_screen(screen: int) -> void:
	_app_screen = screen
	if menu_screens._intro_layer != null:
		menu_screens._intro_layer.visible = (screen == AppScreen.INTRO_VIDEO)
	if ui.dialogs.loading_layer != null:
		ui.dialogs.loading_layer.visible = (screen == AppScreen.LOADING)
	if ui.dialogs.menu_layer != null:
		ui.dialogs.menu_layer.visible = (screen == AppScreen.MAIN_MENU)
	hud._set_ingame_hud_visible(screen == AppScreen.IN_GAME)
	_sync_modal_backdrop()
	if screen == AppScreen.MAIN_MENU:
		menu_screens._refresh_menu_backdrops()
		audio_mgr.pause_music_temporarily(false)
	elif screen == AppScreen.IN_GAME:
		audio_mgr.pause_music_temporarily(false)


func _close_all_modals() -> void:
	if ui.dialogs.setup_panel != null: ui.dialogs.setup_panel.visible = false
	if ui.dialogs.diplo_panel != null: ui.dialogs.diplo_panel.visible = false
	if ui.dialogs.tech_panel != null: ui.dialogs.tech_panel.visible = false
	if ui.dialogs.cheat_panel != null: ui.dialogs.cheat_panel.visible = false
	if ui.preferences.settings_panel != null: ui.preferences.settings_panel.visible = false
	if ui.dialogs.summary_panel != null: ui.dialogs.summary_panel.visible = false
	if ui.hud.chat_bar_panel != null:
		if ui.hud.chat_bar_panel.visible and _is_touch_ui and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_hide()
		ui.hud.chat_bar_panel.visible = false
	if ui.hud.chat_cmds_panel != null: ui.hud.chat_cmds_panel.visible = false
	if ui.hud.theme_quick_panel != null: ui.hud.theme_quick_panel.visible = false
	if ui.dialogs.save_panel != null: ui.dialogs.save_panel.visible = false
	if ui.dialogs.history_panel != null: ui.dialogs.history_panel.visible = false
	if ui.dialogs.assets_import_panel != null and not assets_importer._assets_import_active and not assets_importer._assets_import_downloading:
		ui.dialogs.assets_import_panel.visible = false
	if ui.preferences.resign_confirm_panel != null: ui.preferences.resign_confirm_panel.visible = false
	if ui.dialogs.pwd_panel != null and not ui.dialogs.pwd_forced: ui.dialogs.pwd_panel.visible = false
	if views.mp_panel != null: views.mp_panel.visible = false
	if mobile_hud._mobile_menu_panel != null: mobile_hud._mobile_menu_panel.visible = false
	chat_ui._sync_chat_feed_layout()
	_sync_modal_backdrop()


func _sync_modal_backdrop() -> void:
	var open := _any_modal_open()
	if not open and session.paused_by_menu:
		session.paused_by_menu = false
		session.paused = false
		hud._sync_pause_ui()
	if _modal_scrim != null:
		_modal_scrim.visible = open
	if menu_screens._menu_card != null:
		menu_screens._menu_card.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if menu_screens._menu_hero_box != null:
		menu_screens._menu_hero_box.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if ui.dialogs.menu_corner_top_right != null:
		ui.dialogs.menu_corner_top_right.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if ui.hud.pause_overlay_panel != null:
		ui.hud.pause_overlay_panel.visible = (_app_screen == AppScreen.IN_GAME and _paused and not session.is_match_ended() and not open)
	if ui.hud.touch_deselect_btn != null and open:
		ui.hud.touch_deselect_btn.visible = false
	if ui.hud.touch_attack_btn != null and open:
		ui.hud.touch_attack_btn.visible = false
	if ui.hud.touch_confirm_bar != null and open:
		ui.hud.touch_confirm_bar.visible = false
	results._sync_postgame_ui()
	_update_mouse_confinement()


func _start_skirmish_from_setup() -> void:
	_paused = false
	session.paused_by_menu = false
	ui.dialogs.summary_shown_for_match = false
	_cli_cheats_fired = false
	session.last_seen_turn = -1
	feedback.reset_taunts()
	session.last_fetched_tick = -1
	session.force_snapshot_refresh = true
	hud._sync_pause_ui()
	ui.hud.command_mode = ""
	ui.hud.delete_confirm_until_ms = 0
	views.banner_label.visible = false
	_close_all_modals()
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	controls._cancel_build_ghost()

	_speed_idx = int(_current_setup.get("game_speed", 1))
	hud._update_speed_button_label()
	bridge.start_skirmish_json(JSON.stringify(setup_dialog._local_config()))
	if bool(_current_setup.get("auto_reseed_allowed", true)) and not ui.preferences.settings_autofarm_on:
		bridge.issue_set_auto_reseed_farms(false)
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
	views.minimap.set_map(w, h, tiles, elev)
	views.minimap.is_original_theme = theme_loader.is_sandstone_hud()
	session.reset_static_cache()
	if _cli_cam_zoom > 0.0 and camera != null:
		camera.set_zoom_immediate(_cli_cam_zoom)
	session.last_fetched_tick = -1
	session.force_snapshot_refresh = true
	var snap := _fetch_snapshot()
	var fog := bridge.get_fog_of_war()
	if not snap.is_empty():
		renderer.update_state(snap, fog)
		views.minimap.update_minimap(snap, fog, 1.0)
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
	camera.input_locked = (_app_screen != AppScreen.IN_GAME) or _any_modal_open() or ui.hud.is_chat_bar_open() or _paused or not _window_focused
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
		if ui.dialogs.mp_connected and ui.dialogs.mp_local_user_id >= 0 and bridge.is_multiplayer_active():
			_playtime_accum += delta
			if _playtime_accum >= 60.0:
				var secs := int(floor(_playtime_accum))
				_playtime_accum -= float(secs)
				bridge.report_playtime(secs)
		elif not bridge.is_multiplayer_active():
			profile_store._offline_playtime_accum += delta
			if profile_store._offline_playtime_accum >= 30.0:
				var osecs := int(floor(profile_store._offline_playtime_accum))
				profile_store._offline_playtime_accum -= float(osecs)
				ui.dialogs.offline_profile["playtime_secs"] = int(ui.dialogs.offline_profile.get("playtime_secs", 0)) + osecs
				profile_store._save_offline_profile()

	# Periodically refresh Diplomacy panel while open so stance updates reflect immediately
	if ui.dialogs.diplo_panel != null and ui.dialogs.diplo_panel.visible:
		diplomacy._diplo_refresh_accum += delta
		if diplomacy._diplo_refresh_accum >= 0.45:
			diplomacy._diplo_refresh_accum = 0.0
			diplomacy._refresh_diplomacy_panel()

	# Auto-hide chat overlay after 8 seconds of inactivity (when chat bar is closed)
	if ui.hud.chat_feed_panel != null and ui.hud.chat_feed_panel.visible and not ui.hud.is_chat_bar_open():
		if ui.hud.chat_last_msg_ms > 0 and Time.get_ticks_msec() - ui.hud.chat_last_msg_ms > 8000:
			ui.hud.chat_feed_panel.visible = false

	if _app_screen == AppScreen.IN_GAME:
		if _cli_run_cheats and not _cli_cheats_fired and bridge.has_active_world():
			_cli_cheats_fired = true
			for code in ["PEPPERONI PIZZA", "BIGDADDY", "PHOTON MAN", "AGEUP", "NO FOG"]:
				bridge.issue_trigger_cheat(code)
				bridge.step_local_sandbox()
			session.force_snapshot_refresh = true

		if bridge.is_replay_active():
			if not ui.dialogs.replay_paused and not results._replay_scrubbing:
				results._replay_accum += delta
				var r_dt := _step_interval_secs() * (2.0 if results._replay_speed_mult < 1.0 else 1.0)
				if results._replay_accum >= r_dt:
					results._replay_accum = 0.0
					var step_n := maxi(1, int(round(results._replay_speed_mult)))
					if not bridge.step_replay_turn(step_n):
						ui.dialogs.replay_paused = true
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
			if session.force_snapshot_refresh or cur_tick != session.last_fetched_tick:
				session.force_snapshot_refresh = false
				session.last_fetched_tick = cur_tick
				var snap := _fetch_snapshot()
				var fog := bridge.get_fog_of_war()
				if not snap.is_empty():
					renderer.update_state(snap, fog)
					views.minimap.update_minimap(snap, fog, delta)
					var t_ui0 := Time.get_ticks_usec()
					hud._update_hud(snap)
					feedback.play(snap, ui.preferences.colorblind_mode)
					if ui.dialogs.tech_panel.visible and Time.get_ticks_msec() >= tech_tree._tech_refresh_at:
						tech_tree._tech_refresh_at = Time.get_ticks_msec() + 750
						var tech_context := str(_local_player_dict().get("age", "")) + bridge.get_production_json(-1)
						for idx in range(17):
							tech_context += bridge.get_building_status_json(idx)
						if tech_context != tech_tree._tech_context:
							tech_tree._tech_context = tech_context
							tech_tree._refresh_tech_tree_panel()
					action_panel._rebuild_action_panel(false)
					session.perf_ui_ms = float(Time.get_ticks_usec() - t_ui0) / 1000.0
					var match_over := session.is_match_ended()
					if match_over and not ui.dialogs.summary_shown_for_match and not bridge.is_replay_active():
						ui.dialogs.summary_shown_for_match = true
						_paused = false
						hud._sync_pause_ui()
						if not bridge.is_multiplayer_active():
							var won_sp := false
							var lp := _local_player_dict()
							if not lp.is_empty():
								won_sp = (int(snap.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
							profile_store._record_offline_match(won_sp)
						results._open_summary_panel()
					if not bridge.is_replay_active():
						results._sync_postgame_ui()
			elif not _latest_snapshot.is_empty():
				views.minimap.update_minimap(_latest_snapshot, renderer.fog_grid, delta)
			renderer.sim_paused = _paused or (bridge.is_replay_active() and ui.dialogs.replay_paused)
			controls._update_build_ghost_hover()
			tooltips._update_hover_tooltip()
			controls._update_dynamic_cursor()
			hud._update_score_overlay()
			if _is_touch_ui:
				controls._process_touch_timers()
				mobile_hud._update_touch_controls_ui()
				if ui.hud.is_chat_bar_open():
					chat_ui._update_virtual_keyboard_layout()
			if ui.hud.debug_overlay_visible:
				hud._update_debug_insights(delta)

	if updater._update_downloading and updater._update_dl_http != null and ui.preferences.update_progress != null:
		var total_b := updater._update_dl_http.get_body_size()
		var got_b := updater._update_dl_http.get_downloaded_bytes()
		if total_b > 0:
			ui.preferences.update_progress.value = clampf(float(got_b) / float(total_b) * 100.0, 0.0, 100.0)
		elif got_b > 0:
			ui.preferences.update_progress.value = fmod(ui.preferences.update_progress.value + delta * 25.0, 95.0)

	if not session.screenshot_path.is_empty():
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
				ui.dialogs.setup_panel.visible = true
			if _cli_show_summary:
				bridge.issue_resign()
				bridge.step_local_sandbox()
				_fetch_snapshot()
				results._open_summary_panel()
		elif _screenshot_frames >= 22:
			var img := get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(session.screenshot_path)
			get_tree().quit()


func _fetch_snapshot() -> Dictionary:
	return session.fetch_snapshot()


func _any_modal_open() -> bool:
	return navigation.any_modal_open()


func _update_hover_tooltip() -> void:
	tooltips._update_hover_tooltip()


func _input(event: InputEvent) -> void:
	controls._input(event)


func _unhandled_input(event: InputEvent) -> void:
	controls._unhandled_input(event)

func _local_player_dict() -> Dictionary:
	return session.local_player_dict()


func _rebuild_action_panel(force: bool) -> void:
	action_panel._rebuild_action_panel(force)


func _production_rows(bid: int) -> Array:
	return ui.production.production_rows(bid)


func _production_tip(row: Dictionary) -> String:
	return ui.production.production_tip(row)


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


# Main.tscn connects its buttons to the scene root, even after reparenting.
func _on_idle_pressed() -> void:
	hud._on_idle_pressed()


func _on_speed_pressed() -> void:
	hud._on_speed_pressed()


func _on_tech_tree_pressed() -> void:
	tech_tree._on_tech_tree_pressed()


func _on_diplomacy_pressed() -> void:
	diplomacy._on_diplomacy_pressed()


func _on_theme_pressed() -> void:
	hud._on_theme_pressed()


func _on_music_pressed() -> void:
	theme_ui._on_music_pressed()


func _on_new_skirmish_pressed() -> void:
	setup_dialog._on_new_skirmish_pressed()


func _on_toggle_mp_pressed() -> void:
	lobby_ui._on_toggle_mp_pressed()


func _on_connect_pressed() -> void:
	lobby_ui._on_connect_pressed()


func _on_register_pressed() -> void:
	lobby_ui._on_register_pressed()


func _on_login_pressed() -> void:
	lobby_ui._on_login_pressed()


func _on_refresh_lobbies_pressed() -> void:
	lobby_ui._on_refresh_lobbies_pressed()


func _on_create_lobby_pressed() -> void:
	lobby_ui._on_create_lobby_pressed()


func _on_join_lobby_pressed() -> void:
	lobby_ui._on_join_lobby_pressed()


func _on_start_match_pressed() -> void:
	lobby_ui._on_start_match_pressed()


func _on_assets_imported() -> void:
	setup_dialog._refresh_classic_setup()
	audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
	audio_mgr.set_audio_theme(ThemeLoader.THEME_ORIGINAL)
	theme_ui._sync_theme_everywhere()
	settings._save_encrypted_settings()


func _on_skirmish_requested() -> void:
	menu_screens._enter_loading_screen(AppScreen.IN_GAME, 0.55, true, L10n.t("loading.generating"))


func _on_locale_changed() -> void:
	L10n.refresh_tree(canvas_layer)
	hud._refresh_locale()
	settings._refresh_locale()
	menu_screens._refresh_locale()
	mobile_hud._refresh_locale()
	chat_ui._refresh_locale()
	setup_dialog._refresh_locale()
	lobby_ui._refresh_mp_view_visibility()
	if lobby_ui._mp_room_civ_opt != null:
		lobby_ui._populate_civ_option(lobby_ui._mp_room_civ_opt, lobby_ui._mp_room_ror_enabled, false)
	if lobby_ui._mp_bot_civ_opt != null:
		lobby_ui._populate_civ_option(lobby_ui._mp_bot_civ_opt, lobby_ui._mp_room_ror_enabled, true)
	action_panel._rebuild_action_panel(true)
	if ui.dialogs.diplo_panel != null and ui.dialogs.diplo_panel.visible:
		diplomacy._refresh_diplomacy_panel()
	if ui.dialogs.tech_panel != null and ui.dialogs.tech_panel.visible:
		tech_tree._refresh_tech_tree_panel()
	if ui.dialogs.summary_panel != null and ui.dialogs.summary_panel.visible:
		results._refresh_summary_panel()
	if setup_dialog._setup_opts.has("player_civ"):
		lobby_ui._populate_civ_option(setup_dialog._setup_opts["player_civ"], bool(session.current_setup.get("ror_techs", true)), false)
	if not session.latest_snapshot.is_empty():
		hud._update_hud(session.latest_snapshot)
