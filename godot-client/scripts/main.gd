extends Node2D

## Thin Godot 4 AoE 1 Client Coordinator (Zero Game Logic).
## Full Original AoE 1 + Rise of Rome UX:
## - Complete Skirmish & Lobby Setup Dialog (Age, AI Difficulty, 7 Map Types, 7 Map Sizes,
##   16 Civilizations + Bonuses, Resources/Deathmatch, Victory Rules, Reveal Map, Speed, Pop Limit, Teams)
## - 0 A.D. Ancient (default) / HQ Art / Classic Pixel live theme switching + 0 A.D. CC-BY-SA audio
## - 17 Buildings (incl. Dock), 22 Units (Land + Naval), 27 Technologies, Tech Tree & Diplomacy/Tribute UI
## - Control Groups (Ctrl+1..9), Attack-Move (A), Patrol (P), Unit Stances, Delete (Del), Pause (ESC)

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
var _mp_room_ror_enabled: bool = true
var _app_screen: int = AppScreen.MAIN_MENU
var _intro_return_to_menu: bool = false
var _loading_target_screen: int = AppScreen.MAIN_MENU
var _loading_elapsed: float = 0.0
var _loading_duration: float = 1.25
var _loading_start_match_after: bool = false
var _summary_shown_for_match: bool = false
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
var _debug_overlay_visible: bool = false
var _drag_start_world: Vector2 = Vector2.ZERO
var _dragging_select: bool = false
var _known_lobbies: Array = []
var _mp_local_user_id: int = -1
var _mp_local_username: String = ""
var _mp_local_stats: String = ""
var _mp_connected: bool = false
var _mp_connected_url: String = ""
var _mp_pending_auth: String = ""  # "", "login", "register"
var _mp_lobby_host_id: int = -1
var _mp_in_lobby: bool = false
var _mp_local_ready: bool = false
var _mp_current_lobby: Dictionary = {}
var _mp_pill_lbl: Label
var _mp_auth_view: VBoxContainer
var _mp_browser_view: VBoxContainer
var _mp_room_view: VBoxContainer
var _mp_account_lbl: Label
var _mp_empty_lobbies_lbl: Label
var _mp_join_btn: Button
var _mp_create_name_input: LineEdit
var _mp_create_size_opt: OptionButton
var _mp_create_type_opt: OptionButton
var _mp_create_players_opt: OptionButton
var _mp_create_gen_opt: OptionButton
var _mp_create_ai_diff_opt: OptionButton
var _mp_create_fill_ai_chk: Button
var _mp_create_autofarm_chk: Button
var _mp_create_cheats_chk: Button
var _mp_title_lbl: Label
var _mp_room_title_lbl: Label
var _mp_room_info_lbl: Label
var _mp_room_slots_box: VBoxContainer
var _mp_room_civ_opt: OptionButton
var _mp_room_color_opt: OptionButton
var _mp_room_team_opt: OptionButton
var _mp_room_ready_btn: Button
var _mp_room_start_btn: Button
var _mp_room_hint_lbl: Label
var _mp_syncing_slot_ui: bool = false
var _cli_show_mp: bool = false
var _last_action_context: String = ""
var _last_seen_turn: int = -1
var _idle_cycle_idx: int = 0
var _build_page: int = 0
var _paused: bool = false
var _speed_idx: int = 1  # 0=Slow(1.0x), 1=Normal(1.5x), 2=Fast(2.0x)
var _command_mode: String = ""  # "", "attack_move", "patrol", "unload", "rally", "flare"
var _control_groups: Dictionary = {}  # key 1..9 -> {"units": Array[int], "building": int}
var _last_group_key: int = -1
var _last_group_tap_ms: int = 0
var _last_alert_tile: Vector2i = Vector2i(-1, -1)
var _replay_bar_panel: PanelContainer
var _replay_status_lbl: Label
var _replay_time_lbl: Label
var _replay_slider: HSlider
var _replay_back_btn: Button
var _replay_play_btn: Button
var _replay_fwd_btn: Button
var _replay_speed_btn: Button
var _replay_stop_btn: Button
var _replay_speed_mult: float = 1.0  # 0.5, 1.0, 2.0, 4.0, 8.0
var _replay_paused: bool = false
var _replay_scrubbing: bool = false
var _replay_accum: float = 0.0
var _replay_total_turns: int = 0
var _replay_total_secs: int = 0
var _replay_ticks_per_turn: int = 4
var _replay_ticks_per_sec: int = 20
var _menu_replay_btn: Button
var _summary_replay_btn: Button
var _summary_save_replay_btn: Button
var _settings_replay_box: HBoxContainer
var _last_sel_pills_sig: String = ""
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
var _intro_layer: Control
var _intro_video: VideoStreamPlayer
var _intro_hint_lbl: Label
var _loading_layer: Control
var _loading_bg: TextureRect
var _loading_title_lbl: Label
var _loading_bar: ProgressBar
var _loading_tip_lbl: Label
var _loading_skip_lbl: Label
var _menu_layer: Control
var _menu_parallax: Control
var _menu_bg_ambient: TextureRect
var _menu_bg: TextureRect
var _menu_edge_left: TextureRect
var _menu_edge_right: TextureRect
var _menu_hero_box: Control
var _menu_hero_title: Label
var _menu_hero_sub: Label
var _menu_sp_btn: Button
var _menu_mp_btn: Button
var _menu_load_btn: Button
var _menu_corner_top_right: HBoxContainer
var _menu_bot_left: HBoxContainer
var _menu_quit_btn: Button
var _menu_assets_import_btn: Button
var _menu_theme_btn: Button
var _menu_intro_btn: Button
var _menu_badge_lbl: Label
var _menu_cta_tweens: Array[Tween] = []
var _top_bar_tex: Panel
var _pause_overlay_panel: PanelContainer
var _pause_overlay_lbl: Label
var _window_focused: bool = true

# TopBar Modern QoL controls, Resource Icon Bar, Discreet Chat Bar & Debug Insights Overlay
var _autofarm_btn: Button
var _settings_btn: Button
var _res_bar: HBoxContainer
var _top_zone_res: PanelContainer
var _top_zone_age: PanelContainer
var _top_zone_clock: PanelContainer
var _top_btns_sep: ColorRect
var _top_btn_bar: HBoxContainer
var _top_two_row_mode: bool = false
var _res_val_labels: Dictionary = {}  # "wood","food","gold","stone","pop","age","clock" -> Label
var _res_icon_rects: Dictionary = {}  # key -> TextureRect
var _sel_portrait_row: HBoxContainer
var _sel_portrait: TextureRect
var _sel_hp_bar: ProgressBar
var _sel_stats_lbl: Label
var _chat_bar_panel: PanelContainer
var _chat_bar_input: LineEdit
var _chat_feed_panel: PanelContainer
var _chat_feed_lbl: RichTextLabel
var _debug_panel: PanelContainer
var _debug_lbl: Label
var _modal_scrim: ColorRect
var _menu_card: PanelContainer
var _theme_drop_btn: Button
var _theme_quick_panel: PanelContainer
var _theme_quick_sfx_opt: OptionButton
var _theme_quick_music_opt: OptionButton
var _theme_quick_hud_opt: OptionButton
var _theme_quick_gfx_opt: OptionButton
var _theme_quick_track_lbl: Label
var _theme_quick_play_btn: Button
var _chat_preview_lbl: Label
var _chat_send_btn: Button
var _chat_cmds_btn: Button
var _chat_cmds_panel: PanelContainer
var _chat_cmds_tabs: TabContainer
var _chat_feed_margin: MarginContainer
var _chat_feed_scroll: ScrollContainer
var _chat_last_msg_ms: int = 0
var _chat_last_count: int = 0
var _diplo_refresh_accum: float = 0.0
var _ambient_sound_timer: float = 4.0
var _playtime_accum: float = 0.0
var _offline_playtime_accum: float = 0.0
var _offline_profile: Dictionary = {}
var _save_panel: PanelContainer
var _save_list: ItemList
var _save_name_input: LineEdit
var _save_status_lbl: Label
var _save_files: Array[String] = []
var _history_panel: PanelContainer
var _history_list: ItemList
var _history_detail_rtl: RichTextLabel
var _history_chart: Control
var _history_entries: Array = []
var _history_offline_lbl: Label
var _pwd_panel: PanelContainer
var _pwd_cur_input: LineEdit
var _pwd_new_input: LineEdit
var _pwd_status_lbl: Label
var _pwd_forced: bool = false
var _mp_remember_chk: Button
var _mp_bot_bar: HBoxContainer
var _mp_bot_diff_opt: OptionButton
var _mp_bot_civ_opt: OptionButton
var _mp_bot_team_opt: OptionButton
var _mp_must_change_pwd: bool = false
var _desktop_toast_panel: PanelContainer
var _desktop_toast_lbl: Label
var _desktop_toast_until_ms: int = 0

# Dynamic Setup / Diplomacy / TechTree / Cheat / Settings / Summary Panels
var _setup_panel: PanelContainer
var _setup_opts: Dictionary = {}
var _classic_maps: Array = []
var _classic_profiles: Dictionary = {}
const PROFILE_LABELS := {
	"AGGRES_1": "Angriff ab 3 Einheiten", "AGGRES_2": "Angriff ab 4 Einheiten",
	"AGGRES_3": "Angriff mit Reserve", "DEFENS_1": "Defensiv",
	"PASSIVE": "Passiv", "PASSIV_1": "Passiv (Variante)", "SUPERA_1": "Schnelle Angriffswellen"
}
const ScenarioEditor := preload("res://scripts/scenario_editor.gd")
var _scenario_editor: Control
var _editor_button: Button
var _setup_civ_bonus_lbl: Label
var _setup_seed_input: LineEdit
var _diplo_panel: PanelContainer
var _diplo_list_vbox: VBoxContainer
var _tech_panel: PanelContainer
var _tech_refresh_at := 0
var _tech_context := ""
var _tech_title_lbl: Label
var _tech_tabs: TabContainer
var _tech_hdr_lbl: Label
var _tech_age_bar: HBoxContainer
var _tech_bldg_vbox: VBoxContainer
var _tech_list_vbox: VBoxContainer
var _mp_slots_frame: PanelContainer
var _colorblind_mode: bool = false
var _settings_colorblind_btn: Button
var _cheat_panel: PanelContainer
var _cheat_input: LineEdit
var _cheat_status_lbl: Label
var _settings_panel: PanelContainer
var _settings_music_slider: Control
var _settings_sfx_slider: Control
var _settings_theme_opt: OptionButton
var _settings_sfx_opt: OptionButton
var _settings_music_opt: OptionButton
var _settings_hud_opt: OptionButton
var _settings_track_lbl: Label
var _settings_play_btn: Button
var _settings_byoa_lbl: Label
var _settings_autofarm_btn: Button
var _settings_debug_btn: Button
var _settings_autofarm_on: bool = true
var _settings_pl_row: HBoxContainer
var _settings_pl_1997_btn: Button
var _settings_pl_pixel_btn: Button
var _settings_pl_0ad_btn: Button
var _settings_pl_shuffle_btn: Button
var _settings_ingame_box: VBoxContainer
var _settings_sp_box: HBoxContainer
var _settings_mp_box: HBoxContainer
var _settings_postgame_box: HBoxContainer
var _settings_tabs: TabContainer
const HUD_ZOOM_MIN := 0.60
const HUD_ZOOM_BASE := 1.00
const HUD_ZOOM_MAX := 2.00
var _settings_hud_zoom_slider: Control
var _hud_zoom: float = 1.00
var _last_built_theme_zoom: float = -1.0
var _hover_rtl: RichTextLabel
var _last_hover_mouse: Vector2 = Vector2(-9999.0, -9999.0)
var _last_hover_ms: int = 0
var _last_hover_shift: bool = false
var _wall_dragging: bool = false
var _wall_drag_start: Vector2i = Vector2i(-1, -1)
var _wall_chain_segments: int = 0
var _score_panel: PanelContainer
var _score_lbl: RichTextLabel
var _score_toggle_btn: Button
var _score_pinned: bool = false
var _score_hovering: bool = false
var _score_hover_until_ms: int = 0
var _scaled_cursors: Dictionary = {}
var _scaled_cursors_zoom: float = -1.0
var _video_vsync: bool = true
var _video_max_fps: int = 0
var _settings_edge_scroll_slider: Control
var _settings_zoom_cursor_btn: Button
var _settings_vsync_btn: Button
var _settings_fps_opt: OptionButton
var _settings_water_anim_btn: Button
var _settings_birds_btn: Button
var _settings_fast_slopes_btn: Button
var _settings_chunk_budget_slider: Control
var _mp_create_age_opt: OptionButton
var _mp_create_res_opt: OptionButton
var _mp_create_victory_opt: OptionButton
var _mp_create_reveal_opt: OptionButton
var _mp_create_speed_opt: OptionButton
var _mp_create_pop_opt: OptionButton
var _mp_create_fixed_pos_chk: Button
var _mp_create_full_tech_chk: Button
var _mp_create_ror_chk: Button
var _mp_create_custom_chk: Button
var _setup_ror_techs_chk: CheckBox
var _setup_custom_techs_chk: CheckBox
var _mp_create_seed_input: LineEdit
var _postgame_bar: PanelContainer
var _postgame_lbl: Label
var _sel_card_panel: PanelContainer
var _sel_hp_lbl: Label
var _sel_icons_row: HFlowContainer
var _sel_title_lbl: Label
var _bot_left_orig_wrap: PanelContainer
var _bot_mid_orig_bg: Control
var _bot_mid_margin: MarginContainer
var _modal_base_sizes: Dictionary = {}
var _minimap_orig_frame: Control
var _minimap_orig_bg: TextureRect
var _orig_top_clean_tex: ImageTexture
var _orig_bot_left_tex: ImageTexture
var _orig_bot_mid_tex: ImageTexture
var _orig_bot_right_tex: ImageTexture
var _orig_hud_slices_built: bool = false
var _orig_hud_slices_style: int = -1
var _orig_hud_slices_hd: bool = false
var _last_release_markdown: String = ""
var _keybindings: Dictionary = {}
var _keybind_buttons: Dictionary = {}
var _rebinding_action: String = ""
var _resign_confirm_panel: PanelContainer
var _resign_confirm_is_mp: bool = false
var _save_load_btn: Button
var _save_save_btn: Button
var _custom_cursor_mode: String = ""
# GitHub Update Checker & Updater state
var _update_http: HTTPRequest
var _update_dl_http: HTTPRequest
var _update_status_lbl: Label
var _update_notes_rtl: RichTextLabel
var _update_check_btn: Button
var _update_dl_btn: Button
var _update_open_btn: Button
var _update_progress: ProgressBar
var _menu_update_btn: Button
var _latest_release_tag: String = ""
var _latest_release_url: String = ""
var _latest_asset_url: String = ""
var _latest_asset_name: String = ""
var _update_downloading: bool = false
var _summary_panel: PanelContainer
var _summary_bg: TextureRect
var _summary_header_lbl: Label
var _summary_sub_lbl: Label
var _summary_tabs: TabContainer
var _summary_chart: Control
var _summary_metric_opt: OptionButton
var _summary_table_grid: GridContainer
var _summary_table_scroll: ScrollContainer
var _summary_cheats_rtl: RichTextLabel
var _summary_rematch_btn: Button
var _summary_return_lobby_btn: Button
var _summary_main_menu_btn: Button
var _summary_view_map_btn: Button
var _cached_summary: Dictionary = {}
var _assets_import_panel: PanelContainer
var _assets_import_status_lbl: Label
var _assets_import_prog_panel: PanelContainer
var _assets_import_spinner_lbl: Label
var _assets_import_progress: ProgressBar
var _assets_import_detail_lbl: Label
var _assets_import_url_input: LineEdit
var _assets_import_http: HTTPRequest
var _assets_import_file_dlg: FileDialog
var _assets_import_action_btns: Array[Button] = []
var _assets_import_close_btn: Button
var _assets_import_active: bool = false
var _assets_import_use_rust: bool = false
var _assets_import_pct_base: float = 0.0
var _assets_import_downloading: bool = false
var _assets_import_finalizing: bool = false
var _assets_import_started_ms: int = 0
var _assets_import_spin_accum: float = 0.0
var _assets_import_spin_idx: int = 0
var _assets_import_thread: Thread
var _assets_import_mutex: Mutex
var _assets_import_cancel: bool = false
var _assets_import_stage: String = ""  # "", "download", "stage_copy", "extract", "finalize", "done", "error"
var _assets_import_pct: float = 0.0
var _assets_import_files_done: int = 0
var _assets_import_files_total: int = 0
var _assets_import_bytes_done: int = 0
var _assets_import_bytes_total: int = 0
var _assets_import_cur_file: String = ""
var _assets_import_err: String = ""
var _assets_import_cleanup_zip: String = ""
var _assets_stage_src: FileAccess
var _assets_stage_dst: FileAccess
var _assets_stage_out_path: String = ""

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

const INTRO_VIDEO_PATH := "res://assets/video/intro_original.ogv"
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
const SETTINGS_ENC_PATH := "user://settings.enc"
const CREDS_ENC_PATH := "user://credentials.enc"
const OFFLINE_ENC_PATH := "user://offline_profile.enc"
const SAVES_DIR := "user://saves"
const APP_VERSION := "0.6.5"
const GITHUB_REPO := "KingJJBurger/aoe-remake"
const GITHUB_RELEASES_API := "https://api.github.com/repos/KingJJBurger/aoe-remake/releases/latest"

const DEFAULT_KEYBINDINGS := {
	"pause": KEY_PAUSE,
	"menu_settings": KEY_O,
	"center_base": KEY_H,
	"idle_villager": KEY_PERIOD,
	"tech_tree": KEY_T,
	"diplomacy": KEY_L,
	"attack_move": KEY_A,
	"patrol": KEY_P,
	"stop": KEY_S,
	"delete": KEY_DELETE,
	"train_villager": KEY_V,
	"advance_age": KEY_U,
	"speed_up": KEY_EQUAL,
	"speed_down": KEY_MINUS,
	"chat": KEY_ENTER,
	"debug_insights": KEY_I,
}

const KEYBIND_LABELS := {
	"pause": "Spiel pausieren / fortsetzen",
	"menu_settings": "Menü / Einstellungen öffnen",
	"center_base": "Kamera auf Basis zentrieren",
	"idle_villager": "Freien Dorfbewohner wählen",
	"tech_tree": "Technologiebaum öffnen",
	"diplomacy": "Diplomatie öffnen",
	"attack_move": "Angriffs-Marsch",
	"patrol": "Patrouille",
	"stop": "Einheiten stoppen",
	"delete": "Einheit / Gebäude entfernen",
	"train_villager": "Dorfbewohner ausbilden",
	"advance_age": "Nächstes Zeitalter",
	"speed_up": "Geschwindigkeit erhöhen",
	"speed_down": "Geschwindigkeit verringern",
	"chat": "Chat öffnen",
	"debug_insights": "Performance-Insights umschalten",
}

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

const KNOWN_CHEATS := [
	"PEPPERONI PIZZA", "COINAGE", "WOODSTOCK", "QUARRY", "NO FOG", "REVEAL MAP",
	"STEROIDS", "GAIA", "PHOTON MAN", "BIGDADDY", "E=MC2 TROOPER", "HOYOHOYO",
	"RESIGN", "HOMERUN", "HOME RUN", "DIEDIEDIE", "HARI KARI", "ICBM", "MEDUSA",
	"FLYING DUTCHMAN", "BIG MOMMA", "BIGMOMMA", "POW", "STORM BILLY", "STORMBILLY", "KING ARTHUR",
	"GRANTLINKSPENCE", "DARK RAIN", "JACK BE NIMBLE", "CONVERT THIS!", "CONVERT THIS",
	"BLACK RIDER", "UPSIDFLINTMOBILE", "AGEUP", "FASTAGE", "GODMODE", "SPEEDX4",
	"GIFTALL", "MAXPOP", "SPAWNARMY", "PEACE", "BIG BERTHA",
	"KILL1", "KILL2", "KILL3", "KILL4", "KILL5", "KILL6", "KILL7", "KILL8",
]

const LOADING_TIPS := [
	"Tipp: Einheiten auf Hügeln erhalten +50% Bergab-Kampfbonus und +1 Sichtweite — bergauf marschieren sie langsamer!",
	"Tipp: Halte [Shift] beim Bauen, um mehrere Gebäude als Arbeiterkette nacheinander in Auftrag zu geben!",
	"Tipp: Im Gefecht führen Holzfäller ihre Arbeit selbstständig fort, bis der gesamte zusammenhängende Wald gefällt ist.",
	"Tipp: Mit 'Auto-Feld' in der oberen Leiste säen Dorfbewohner erschöpfte Weizenfelder automatisch neu aus.",
	"Tipp: Alle 4 Zeitalter (Stein, Werkzeug, Bronze, Eisen) verändern die Architektur deiner Gebäude sichtbar!",
	"Tipp: Tippe Zahlen 1 bis 25 im Chat ein, um originale AoE-Sprach-Taunts abzuspielen (z.B. 11 = Lachen, 14 = Fang an!).",
	"Tipp: Probier die Kartentypen 'Binnenland', 'Hügelland' und 'Engpass' im Gefechts-Setup aus!",
]

const BUILD_ECON := [
	{"idx": 0, "fp": 3, "icon": "bldg_town_center", "label": "Dorfzentrum [N]", "tip": "Dorfbewohner, Ressourcen-Abgabe & Zeitalter (Nomaden-Start / Regierungszentrum)", "key": KEY_N},
	{"idx": 9, "fp": 2, "icon": "bldg_farm", "label": "Feld [F]", "tip": "Liefert Nahrung", "key": KEY_F},
	{"idx": 1, "fp": 2, "icon": "bldg_house", "label": "Haus [Q]", "tip": "+4 Bevölkerungskapazität", "key": KEY_Q},
	{"idx": 2, "fp": 3, "icon": "bldg_granary", "label": "Kornspeicher [G]", "tip": "Für Beeren und Felder. Hier werden Türme und Mauern erforscht.", "key": KEY_G},
	{"idx": 3, "fp": 3, "icon": "bldg_storage_pit", "label": "Lagergrube [E]", "tip": "Für Holz, Jagdbeute, Uferfisch, Gold und Stein.", "key": KEY_E},
	{"idx": 16, "fp": 3, "icon": "bldg_dock", "label": "Hafen [D]", "tip": "Schiffe, Fischerboote & Seehandel", "key": KEY_D},
	{"idx": 8, "fp": 3, "icon": "bldg_market", "label": "Marktplatz [M]", "tip": "Handeln & Wirtschafts-Techs", "key": KEY_M},
	{"idx": 14, "fp": 3, "icon": "bldg_government_center", "label": "Regierungsz.", "tip": "Architektur, Schrift, Ingenieurwesen", "key": 0},
	{"idx": 15, "fp": 4, "icon": "bldg_wonder", "label": "Weltwunder", "tip": "Startet 2000-Jahre-Sieg-Countdown!", "key": 0},
]

const BUILD_MIL := [
	{"idx": 4, "fp": 3, "icon": "bldg_barracks", "label": "Kaserne [B]", "tip": "Keulen, Axt, Schleuderer, Schwertkämpfer", "key": KEY_B},
	{"idx": 5, "fp": 3, "icon": "bldg_archery_range", "label": "Schießanl. [R]", "tip": "Bogenschützen & Streitwagen-Bog.", "key": KEY_R},
	{"idx": 6, "fp": 3, "icon": "bldg_stable", "label": "Stall [T]", "tip": "Späher, Streitwagen, Kavallerie, Kriegselefant", "key": KEY_T},
	{"idx": 7, "fp": 2, "icon": "bldg_watch_tower", "label": "Wachturm [W]", "tip": "Automatische Verteidigung", "key": KEY_W},
	{"idx": 10, "fp": 1, "icon": "bldg_stone_wall", "label": "Mauer [X]", "tip": "Shift für Mauerzug", "key": KEY_X},
	{"idx": 11, "fp": 3, "icon": "bldg_temple", "label": "Tempel", "tip": "Priester (Heilen & Wololo-Bekehrung)", "key": 0},
	{"idx": 12, "fp": 3, "icon": "bldg_academy", "label": "Akademie", "tip": "Hopliten-Phalanx", "key": 0},
	{"idx": 13, "fp": 3, "icon": "bldg_siege_workshop", "label": "Belagerung", "tip": "Katapulte & Ballisten", "key": 0},
]


func _detect_touch_environment() -> bool:
	var user_args := OS.get_cmdline_user_args()
	if user_args.has("--desktop"):
		return false
	if user_args.has("--touch"):
		return true
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func _ready() -> void:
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
				_cli_hud_zoom = clampf(float(hz), HUD_ZOOM_MIN, HUD_ZOOM_MAX)
		elif arg.begins_with("--cam-zoom="):
			var cz := arg.substr("--cam-zoom=".length())
			if cz.is_valid_float():
				_cli_cam_zoom = clampf(float(cz), 0.25, 2.20)
		elif arg.begins_with("--theme="):
			cli_theme_override = arg.substr("--theme=".length()).to_lower()

	_reset_keybindings_to_defaults()
	_load_encrypted_settings()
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
	ui_theme_provider.sync_from(theme_loader, _colorblind_mode)
	theme_btn.text = _compact_theme_btn_label()
	audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
	audio_mgr.set_audio_theme(theme_loader.active_theme)

	var parsed_civs = JSON.parse_string(bridge.get_civ_list_json())
	if parsed_civs is Array:
		_civ_catalog = parsed_civs

	# Add Original-inspired Resource Icon TopBar, Portrait Card, Discreet Chat Bar & Debug Insights Overlay
	_build_modern_topbar_controls()
	pause_btn.custom_minimum_size = Vector2(36, 0)
	_build_theme_quick_panel()
	_build_selection_portrait_card()
	_build_chat_feed_overlay()
	_build_discreet_chat_bar()
	_build_debug_insights_overlay()
	_build_desktop_toast()
	_build_postgame_bar()
	_apply_hud_theme_styling()
	if _cli_show_debug:
		_set_debug_overlay(true)

	# Build Full-Screen Lifecycle Screens (Main Menu -> Loading -> Intro Video)
	_build_main_menu_screen()
	_build_loading_screen()
	_build_intro_video_screen()

	# Darkened scrim sits above Main Menu / HUD and below all modal dialogs (zero overlap!)
	_modal_scrim = ColorRect.new()
	_modal_scrim.color = Color(0.0, 0.0, 0.0, 0.72)
	_modal_scrim.visible = false
	_modal_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_layer.add_child(_modal_scrim)

	# Build Modals (placed AFTER full-screen layers + scrim so Setup/Settings/MP open cleanly!)
	_build_setup_panel()
	_build_diplomacy_panel()
	_build_tech_tree_panel()
	_build_cheat_panel()
	_build_settings_panel()
	_build_summary_panel()
	_build_multiplayer_panel()
	_build_save_load_panel()
	_build_history_panel()
	_build_password_panel()
	_build_assets_import_panel()
	_build_pause_overlay()
	_build_score_overlay()
	_ensure_hover_rich_label()

	# Keep mp_panel, pwd_panel & assets import above _menu_layer + _modal_scrim
	_all_modals.append(mp_panel)
	mp_panel.visibility_changed.connect(_sync_modal_backdrop)
	canvas_layer.move_child(mp_panel, canvas_layer.get_child_count() - 1)
	canvas_layer.move_child(_pwd_panel, canvas_layer.get_child_count() - 1)
	if _assets_import_panel != null:
		canvas_layer.move_child(_assets_import_panel, canvas_layer.get_child_count() - 1)

	if _is_touch_ui:
		_build_mobile_ui()
		camera.set_zoom_immediate(1.35 * _display_scale_factor())

	_apply_video_settings()
	_apply_unified_ui_theme()
	_apply_hud_zoom()
	get_viewport().size_changed.connect(_apply_hud_zoom)
	_sync_music_play_icons()
	_try_mp_auto_login()

	if _screenshot_path.is_empty():
		var fresh := int(Time.get_ticks_usec() ^ (int(Time.get_unix_time_from_system()) * 2654435761)) & 0x7FFFFFFF
		_current_setup["seed"] = fresh if fresh > 0 else 1997

	# Authentic AoE Game Flow: NEVER spawn directly into an active game unless CLI flag asks for it!
	if _cli_show_loading:
		_enter_loading_screen(AppScreen.MAIN_MENU, 10.0, false, "AGE OF EMPIRES — WIRD GELADEN...")
	elif _cli_show_menu or _screenshot_open_setup or _cli_show_mp:
		_set_app_screen(AppScreen.MAIN_MENU)
		if _screenshot_open_setup:
			_setup_panel.visible = true
			_sync_modal_backdrop()
		elif _cli_show_mp:
			mp_panel.visible = true
			_refresh_mp_view_visibility()
			_sync_modal_backdrop()
	elif _cli_skip_intro or _cli_show_summary or _cli_show_settings or _cli_show_tech or _cli_show_quick_hud or _cli_show_pause:
		_start_skirmish_from_setup()
		if _cli_show_settings:
			_on_settings_pressed()
		elif _cli_show_tech:
			_on_tech_tree_pressed()
		elif _cli_show_quick_hud and _theme_quick_panel != null:
			_theme_quick_panel.visible = true
			_refresh_track_labels()
			_apply_hud_zoom()
		elif _cli_show_pause:
			_paused = true
			_sync_pause_ui()
	else:
		if _has_intro_video():
			_enter_intro_video(false)
		else:
			_enter_loading_screen(AppScreen.MAIN_MENU, 1.15, false, "AGE OF EMPIRES — WIRD GELADEN...")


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
	if _assets_import_thread != null and _assets_import_thread.is_started():
		_assets_import_cancel = true
		_assets_import_thread.wait_to_finish()
		_assets_import_thread = null
	if _assets_stage_src != null:
		_assets_stage_src.close()
		_assets_stage_src = null
	if _assets_stage_dst != null:
		_assets_stage_dst.close()
		_assets_stage_dst = null
	if _intro_video != null and _intro_video.is_playing():
		_intro_video.stop()
		_intro_video.stream = null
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
	if is_instance_valid(_scenario_editor):
		_scenario_editor.queue_free()
		return
	if _app_screen == AppScreen.INTRO_VIDEO:
		_finish_intro_video()
		return
	if _app_screen == AppScreen.LOADING and not _cli_show_loading:
		_complete_loading_screen()
		return
	if _any_modal_open() or _is_chat_bar_open() or (_theme_quick_panel != null and _theme_quick_panel.visible):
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
			_rebuild_action_panel(true)
			_update_touch_controls_ui()
			return
		if bridge.is_replay_active():
			_replay_paused = not _replay_paused
			_update_replay_bar()
			return
		if _is_match_ended():
			_open_summary_panel()
			return
		_on_toggle_mobile_menu()
		return
	# Main Menu: require double-back within 2.2s so accidental back gestures never exit the app!
	var now_ms := Time.get_ticks_msec()
	if now_ms <= _android_back_quit_until_ms:
		get_tree().quit()
	else:
		_android_back_quit_until_ms = now_ms + 2200
		_show_toast("Erneut Zurück tippen zum Beenden")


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
		and not _is_chat_bar_open()
	)
	var desired := Input.MOUSE_MODE_CONFINED if should_confine else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != desired:
		Input.mouse_mode = desired


func _has_intro_video() -> bool:
	return not theme_loader.get_intro_video_path().is_empty()


func _set_ingame_hud_visible(vis: bool) -> void:
	top_bar_bg.visible = vis
	top_bar.visible = vis
	if _top_btn_bar != null:
		_top_btn_bar.visible = vis and _top_two_row_mode
	bottom_bar.visible = vis
	var is_mp := bridge.is_multiplayer_active()
	if new_game_btn != null:
		new_game_btn.visible = false
	if mp_toggle_btn != null:
		mp_toggle_btn.visible = false
	if _theme_drop_btn != null:
		_theme_drop_btn.visible = false
	if not vis:
		objective_label.visible = false
		hover_panel.visible = false
		banner_label.visible = false
		if _theme_quick_panel != null:
			_theme_quick_panel.visible = false
	if _chat_feed_panel != null and not vis:
		_chat_feed_panel.visible = false
	if _chat_bar_panel != null and not vis:
		_chat_bar_panel.visible = false
	if _chat_cmds_panel != null and not vis:
		_chat_cmds_panel.visible = false
	if _debug_panel != null:
		_debug_panel.visible = vis and _debug_overlay_visible
	if _touch_rail != null:
		_touch_rail.visible = vis and _is_touch_ui
	if _touch_confirm_bar != null and not vis:
		_touch_confirm_bar.visible = false
	if not vis:
		if _replay_bar_panel != null:
			_replay_bar_panel.visible = false
		if _postgame_bar != null:
			_postgame_bar.visible = false
		if _score_panel != null:
			_score_panel.visible = false
		if _pause_overlay_panel != null:
			_pause_overlay_panel.visible = false
		if _touch_toast_panel != null:
			_touch_toast_panel.visible = false
		if _desktop_toast_panel != null:
			_desktop_toast_panel.visible = false


func _set_app_screen(screen: int) -> void:
	_app_screen = screen
	if _intro_layer != null:
		_intro_layer.visible = (screen == AppScreen.INTRO_VIDEO)
	if _loading_layer != null:
		_loading_layer.visible = (screen == AppScreen.LOADING)
	if _menu_layer != null:
		_menu_layer.visible = (screen == AppScreen.MAIN_MENU)
	_set_ingame_hud_visible(screen == AppScreen.IN_GAME)
	_sync_modal_backdrop()
	if screen == AppScreen.MAIN_MENU:
		_refresh_menu_backdrops()
		audio_mgr.pause_music_temporarily(false)
	elif screen == AppScreen.IN_GAME:
		audio_mgr.pause_music_temporarily(false)


func _enter_intro_video(return_to_menu: bool) -> void:
	_intro_return_to_menu = return_to_menu
	_close_all_modals()
	_set_app_screen(AppScreen.INTRO_VIDEO)
	audio_mgr.pause_music_temporarily(true)
	if _intro_video != null:
		var video_path := theme_loader.get_intro_video_path()
		var stream: VideoStream = null
		if video_path.begins_with("res://") and ResourceLoader.exists(video_path):
			var loaded = ResourceLoader.load(video_path)
			if loaded is VideoStream:
				stream = loaded
		if stream == null and not video_path.is_empty():
			var th := VideoStreamTheora.new()
			th.file = video_path
			stream = th
		_intro_video.stream = stream
		if stream != null:
			_intro_video.play()


func _finish_intro_video() -> void:
	if _app_screen != AppScreen.INTRO_VIDEO:
		return
	if bridge != null and bridge.has_method("cancel_zip_extract"):
		bridge.cancel_zip_extract()
	DisplayServer.screen_set_keep_on(false)
	if _assets_import_thread != null and _assets_import_thread.is_started():
		_assets_import_cancel = true
		_assets_import_thread.wait_to_finish()
		_assets_import_thread = null
	if _assets_stage_src != null:
		_assets_stage_src.close()
		_assets_stage_src = null
	if _assets_stage_dst != null:
		_assets_stage_dst.close()
		_assets_stage_dst = null
	if _intro_video != null and _intro_video.is_playing():
		_intro_video.stop()
	audio_mgr.pause_music_temporarily(false)
	if _intro_return_to_menu:
		_set_app_screen(AppScreen.MAIN_MENU)
	else:
		_enter_loading_screen(AppScreen.MAIN_MENU, 1.15, false, "AGE OF EMPIRES — WIRD GELADEN...")


func _enter_loading_screen(target_screen: int, duration_secs: float, start_match: bool, title_txt: String) -> void:
	_loading_target_screen = target_screen
	_loading_duration = maxf(duration_secs, 0.01) if _cli_show_loading else 0.0
	_loading_elapsed = 0.0
	_loading_start_match_after = start_match
	_close_all_modals()
	_refresh_menu_backdrops()
	if _loading_title_lbl != null:
		_loading_title_lbl.text = title_txt
	if _loading_bar != null:
		_loading_bar.value = 100.0 if not _cli_show_loading else 0.0
	if _loading_tip_lbl != null and not LOADING_TIPS.is_empty():
		var pool: Array[String] = []
		for tip in LOADING_TIPS:
			if _is_touch_ui and (tip.contains("[Shift]") or tip.contains("Chat")):
				continue
			pool.append(tip)
		if pool.is_empty():
			pool.append("Tipp: Nutze 2 Finger zum Zoomen und tippe doppelt auf eine Einheit, um alle gleichen Typs auszuwählen!")
		_loading_tip_lbl.text = pool[randi() % pool.size()]
	_set_app_screen(AppScreen.LOADING)
	if not _cli_show_loading:
		# No artificial waiting delay: proceed directly on the next deferred step!
		call_deferred("_complete_loading_screen")


func _complete_loading_screen() -> void:
	if _app_screen != AppScreen.LOADING:
		return
	if _loading_start_match_after:
		_loading_start_match_after = false
		_start_skirmish_from_setup()
	else:
		_set_app_screen(_loading_target_screen)


func _close_all_modals() -> void:
	if _setup_panel != null: _setup_panel.visible = false
	if _diplo_panel != null: _diplo_panel.visible = false
	if _tech_panel != null: _tech_panel.visible = false
	if _cheat_panel != null: _cheat_panel.visible = false
	if _settings_panel != null: _settings_panel.visible = false
	if _summary_panel != null: _summary_panel.visible = false
	if _chat_bar_panel != null: _chat_bar_panel.visible = false
	if _chat_cmds_panel != null: _chat_cmds_panel.visible = false
	if _theme_quick_panel != null: _theme_quick_panel.visible = false
	if _save_panel != null: _save_panel.visible = false
	if _history_panel != null: _history_panel.visible = false
	if _assets_import_panel != null and not _assets_import_active and not _assets_import_downloading:
		_assets_import_panel.visible = false
	if _resign_confirm_panel != null: _resign_confirm_panel.visible = false
	if _pwd_panel != null and not _pwd_forced: _pwd_panel.visible = false
	if mp_panel != null: mp_panel.visible = false
	if _mobile_menu_panel != null: _mobile_menu_panel.visible = false
	_sync_chat_feed_layout()
	_sync_modal_backdrop()


func _sync_modal_backdrop() -> void:
	var open := _any_modal_open()
	if _modal_scrim != null:
		_modal_scrim.visible = open
	if _menu_card != null:
		_menu_card.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if _menu_hero_box != null:
		_menu_hero_box.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if _menu_corner_top_right != null:
		_menu_corner_top_right.visible = (_app_screen == AppScreen.MAIN_MENU and not open)
	if _pause_overlay_panel != null:
		_pause_overlay_panel.visible = (_app_screen == AppScreen.IN_GAME and _paused and not _is_match_ended() and not open)
	if _touch_rail != null:
		_touch_rail.visible = (_app_screen == AppScreen.IN_GAME and _is_touch_ui and not open)
	if _touch_confirm_bar != null and open:
		_touch_confirm_bar.visible = false
	_sync_postgame_ui()
	_update_mouse_confinement()


func _is_chat_bar_open() -> bool:
	return _chat_bar_panel != null and _chat_bar_panel.visible


func _start_skirmish_from_setup() -> void:
	_paused = false
	_summary_shown_for_match = false
	_cli_cheats_fired = false
	_last_seen_turn = -1
	_last_seen_taunt_turn = -1
	_last_fetched_tick = -1
	_force_snapshot_refresh = true
	_sync_pause_ui()
	_command_mode = ""
	_touch_box_mode = false
	_delete_confirm_until_ms = 0
	banner_label.visible = false
	_close_all_modals()
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_cancel_build_ghost()

	_speed_idx = int(_current_setup.get("game_speed", 1))
	_update_speed_button_label()
	bridge.start_skirmish_json(JSON.stringify(_local_config()))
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
	_rebuild_action_panel(true)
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
		_update_hud(snap)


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


func _update_speed_button_label() -> void:
	match _speed_idx:
		0: speed_btn.text = "1.0x"
		2: speed_btn.text = "2.0x"
		_: speed_btn.text = "1.5x"
	speed_btn.tooltip_text = "Spielgeschwindigkeit: 1.0x (Langsam) / 1.5x (Normal) / 2.0x (Schnell)\nSteuert das Gesamttempo von Bewegung, Sammeln, Bauen & Kampf."


func _process(delta: float) -> void:
	# Lock map camera zoom/pan/WASD whenever we are not actively playing or any modal/chat bar is open!
	camera.input_locked = (_app_screen != AppScreen.IN_GAME) or _any_modal_open() or _is_chat_bar_open() or _paused or not _window_focused
	_update_mouse_confinement()

	if _app_screen == AppScreen.LOADING:
		_loading_elapsed += delta
		var pct := clampf(_loading_elapsed / maxf(_loading_duration, 0.1), 0.0, 1.0) * 100.0
		if _loading_bar != null:
			_loading_bar.value = pct
		if not _cli_show_loading and _loading_elapsed >= _loading_duration:
			_complete_loading_screen()

	var net_events := bridge.poll_network()
	for raw in net_events:
		_handle_net_event_json(raw)

	# Poll live async Original 1997 Assets (.zip) download, Android SAF staging & extraction progress!
	if _assets_import_active or _assets_import_downloading:
		_poll_assets_import(delta)

	# Hide desktop toast banner when expired
	if _desktop_toast_panel != null and _desktop_toast_panel.visible and Time.get_ticks_msec() >= _desktop_toast_until_ms:
		_desktop_toast_panel.visible = false

	# Track playtime: online reports every 60s, offline accumulates in encrypted profile
	if _app_screen == AppScreen.IN_GAME and not _paused:
		if _mp_connected and _mp_local_user_id >= 0 and bridge.is_multiplayer_active():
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
	if _diplo_panel != null and _diplo_panel.visible:
		_diplo_refresh_accum += delta
		if _diplo_refresh_accum >= 0.45:
			_diplo_refresh_accum = 0.0
			_refresh_diplomacy_panel()

	# Auto-hide chat overlay after 8 seconds of inactivity (when chat bar is closed)
	if _chat_feed_panel != null and _chat_feed_panel.visible and not _is_chat_bar_open():
		if _chat_last_msg_ms > 0 and Time.get_ticks_msec() - _chat_last_msg_ms > 8000:
			_chat_feed_panel.visible = false

	if _app_screen == AppScreen.IN_GAME:
		if _cli_run_cheats and not _cli_cheats_fired and bridge.has_active_world():
			_cli_cheats_fired = true
			for code in ["PEPPERONI PIZZA", "BIGDADDY", "PHOTON MAN", "AGEUP", "NO FOG"]:
				bridge.issue_trigger_cheat(code)
				bridge.step_local_sandbox()
			_force_snapshot_refresh = true

		if bridge.is_replay_active():
			if not _replay_paused and not _replay_scrubbing:
				_replay_accum += delta
				var r_dt := _step_interval_secs() * (2.0 if _replay_speed_mult < 1.0 else 1.0)
				if _replay_accum >= r_dt:
					_replay_accum = 0.0
					var step_n := maxi(1, int(round(_replay_speed_mult)))
					if not bridge.step_replay_turn(step_n):
						_replay_paused = true
						_show_toast("Replay beendet.")
			_update_replay_bar()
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
					_update_hud(snap)
					_play_sim_events(snap)
					if _tech_panel.visible and Time.get_ticks_msec() >= _tech_refresh_at:
						_tech_refresh_at = Time.get_ticks_msec() + 750
						var tech_context := str(_local_player_dict().get("age", "")) + bridge.get_production_json(-1)
						for idx in range(17):
							tech_context += bridge.get_building_status_json(idx)
						if tech_context != _tech_context:
							_tech_context = tech_context
							_refresh_tech_tree_panel()
					_rebuild_action_panel(false)
					var match_over := _is_match_ended()
					if match_over and not _summary_shown_for_match and not bridge.is_replay_active():
						_summary_shown_for_match = true
						_paused = false
						_sync_pause_ui()
						if not bridge.is_multiplayer_active():
							var won_sp := false
							var lp := _local_player_dict()
							if not lp.is_empty():
								won_sp = (int(snap.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
							_record_offline_match(won_sp)
						_open_summary_panel()
					if not bridge.is_replay_active():
						_sync_postgame_ui()
			elif not _latest_snapshot.is_empty():
				minimap.update_minimap(_latest_snapshot, renderer.fog_grid, delta)
			_update_build_ghost_hover()
			_update_hover_tooltip()
			_update_dynamic_cursor()
			_update_score_overlay()
			if _is_touch_ui:
				_process_touch_timers()
				_update_touch_controls_ui()
			if _debug_overlay_visible:
				_update_debug_insights(delta)

	if _update_downloading and _update_dl_http != null and _update_progress != null:
		var total_b := _update_dl_http.get_body_size()
		var got_b := _update_dl_http.get_downloaded_bytes()
		if total_b > 0:
			_update_progress.value = clampf(float(got_b) / float(total_b) * 100.0, 0.0, 100.0)
		elif got_b > 0:
			_update_progress.value = fmod(_update_progress.value + delta * 25.0, 95.0)

	if not _screenshot_path.is_empty():
		_screenshot_frames += 1
		if _app_screen == AppScreen.IN_GAME and _screenshot_frames == 10:
			var vils: Array[int] = []
			for u in _latest_snapshot.get("units", []):
				if int(u["owner"]) == bridge.get_local_player_id():
					vils.append(int(u["id"]))
			renderer.selected_unit_ids = vils
			_rebuild_action_panel(true)
			if _screenshot_open_setup:
				_close_all_modals()
				_setup_panel.visible = true
			if _cli_show_summary:
				bridge.issue_resign()
				bridge.step_local_sandbox()
				_fetch_snapshot()
				_open_summary_panel()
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
				var alarm_col := Color(0.98, 0.54, 0.08) if _colorblind_mode else Color(1.0, 0.22, 0.18)
				minimap.add_ping(ev_tile, alarm_col, 6.0)
				_show_toast("⚔ Du wirst angegriffen! [Leertaste = Kamera springen]")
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


func _update_hud(snap: Dictionary) -> void:
	var local_pid := bridge.get_local_player_id()

	var idle_vils := 0
	for u in snap.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == "Villager" and bool(u.get("is_idle", false)):
			idle_vils += 1
	idle_btn.text = ("Frei: %d" % idle_vils) if _is_touch_ui else ("Frei: %d [.]" % idle_vils)

	var is_mp_now := bridge.is_multiplayer_active()
	var is_replay_now := bridge.is_replay_active()
	if idle_btn != null:
		idle_btn.visible = (_app_screen == AppScreen.IN_GAME) and not is_replay_now
	if speed_btn != null:
		speed_btn.visible = (_app_screen == AppScreen.IN_GAME) and not is_replay_now
	if pause_btn != null:
		pause_btn.visible = (_app_screen == AppScreen.IN_GAME) and not is_replay_now
	if diplo_btn != null:
		diplo_btn.visible = (_app_screen == AppScreen.IN_GAME) and not is_replay_now and not _is_touch_ui
	if _autofarm_btn != null:
		_autofarm_btn.visible = (_app_screen == AppScreen.IN_GAME) and not is_replay_now and not _is_touch_ui
	if new_game_btn != null:
		new_game_btn.visible = false
	if mp_toggle_btn != null:
		mp_toggle_btn.visible = false

	var obj_parts: Array[String] = []
	var goal := str(snap.get("scenario_goal", "Standard"))
	if goal != "Standard" and ScenarioEditor.GOALS.has(goal):
		obj_parts.append(ScenarioEditor.GOALS[goal])
	if local_pid >= 0:
		for rule in snap.get("scenario_triggers", []):
			if int(rule.slot) in [0, local_pid + 1] and (int(rule.fired) & (1 << local_pid)) == 0:
				obj_parts.append(ScenarioEditor.rule_label(rule))
				break
	if _paused:
		obj_parts.append("== PAUSIERT ==")
	if not _command_mode.is_empty() and not _is_touch_ui:
		obj_parts.append("MODUS: %s (Linksklick Ziel / Rechtsklick Abbruch)" % _command_mode.to_upper())
	if int(snap.get("speed_cheat_mult", 1)) > 1:
		obj_parts.append("⚡ SPEEDX%d AKTIV" % int(snap.get("speed_cheat_mult", 1)))
	if snap.get("ruins_victory_team") != null:
		var r_secs := int(snap.get("ruins_remaining_secs", 0))
		var r_years := int(ceil(float(r_secs) * 2000.0 / 600.0))
		obj_parts.append("RUINEN-SIEG (Team %d): %d Jahre (%02d:%02d)" % [int(snap["ruins_victory_team"]), r_years, r_secs / 60, r_secs % 60])
	if snap.get("wonder_countdown_team") != null:
		var w_secs := int(snap.get("wonder_remaining_secs", 0))
		var w_years := int(ceil(float(w_secs) * 2000.0 / 600.0))
		obj_parts.append("WELTWUNDER-COUNTDOWN (Team %d): %d Jahre (%02d:%02d)" % [int(snap["wonder_countdown_team"]), w_years, w_secs / 60, w_secs % 60])
	var art_arr: Array = snap.get("artifacts", [])
	var total_arts := maxi(art_arr.size(), 5)
	var team_art_counts: Dictionary = {}
	var art_rem_secs: int = -1
	for a in art_arr:
		var ct = a.get("controller_team")
		if ct != null:
			var tkey := int(ct)
			team_art_counts[tkey] = int(team_art_counts.get(tkey, 0)) + 1
			var rs := int(a.get("remaining_secs", -1))
			if rs >= 0 and (art_rem_secs < 0 or rs < art_rem_secs):
				art_rem_secs = rs
	for tkey in team_art_counts:
		var cnt: int = int(team_art_counts[tkey])
		if cnt >= total_arts and art_rem_secs >= 0:
			var a_years := int(ceil(float(art_rem_secs) * 2000.0 / 600.0))
			obj_parts.append("ARTEFAKTE: Team %d hält %d/%d — Sieg in %d Jahren (%02d:%02d)!" % [tkey, cnt, total_arts, a_years, art_rem_secs / 60, art_rem_secs % 60])
		else:
			obj_parts.append("ARTEFAKTE: Team %d hält %d/%d (Alle %d nötig)" % [tkey, cnt, total_arts, total_arts])
	objective_label.visible = not obj_parts.is_empty()
	if objective_label.visible:
		objective_label.text = "  |  ".join(obj_parts)

	# Update live Chat & Cheat notification feed (auto-hide after 8s unless chat bar open!)
	if _chat_feed_panel != null and _chat_feed_lbl != null:
		var feed: Array = snap.get("chat_feed", [])
		var got_new_msg := false
		if feed.size() != _chat_last_count:
			if feed.size() > _chat_last_count:
				_chat_last_msg_ms = Time.get_ticks_msec()
				got_new_msg = true
			_chat_last_count = feed.size()
		var show_full := _is_chat_bar_open()
		if feed.is_empty():
			_chat_feed_panel.visible = show_full
			_chat_feed_lbl.text = "[color=#a89f8c]Noch keine Nachrichten.[/color]"
		else:
			var recent_ok := (_chat_last_msg_ms > 0 and Time.get_ticks_msec() - _chat_last_msg_ms <= 8000)
			_chat_feed_panel.visible = show_full or recent_ok
			var slice_from := 0 if show_full else maxi(0, feed.size() - 5)
			var shown := feed.slice(slice_from, feed.size())
			var styled: Array[String] = []
			for line in shown:
				var s := str(line)
				if s.contains("[CHEAT") or s.contains("CHEAT"):
					styled.append("[color=#ffd25c]%s[/color]" % s)
				elif s.contains("Taunt") or s.contains("[T"):
					styled.append("[color=#9ee6ff]%s[/color]" % s)
				else:
					styled.append("[color=#e8e4d8]%s[/color]" % s)
			_chat_feed_lbl.text = "\n".join(styled)
			if got_new_msg:
				_scroll_chat_to_bottom()

	var elapsed := int(snap.get("elapsed_secs", 0))
	var mm := elapsed / 60
	var ss := elapsed % 60

	for p in snap.get("players", []):
		if int(p["player_id"]) == local_pid:
			var wf := int(p.get("workers_food", 0))
			var ww := int(p.get("workers_wood", 0))
			var wg := int(p.get("workers_gold", 0))
			var ws := int(p.get("workers_stone", 0))
			var af := bool(p.get("auto_reseed_farms", true))
			var af_allowed := bool(snap.get("auto_reseed_allowed", true))
			var ch_cnt := int(p.get("cheats_count", 0))
			var god := bool(p.get("god_mode", false))
			var ster := bool(p.get("steroids_mode", false))

			if _autofarm_btn != null:
				_autofarm_btn.visible = af_allowed and not _is_touch_ui
				_autofarm_btn.text = "Feld:AN" if af else "Feld:AUS"
			if _mobile_autofarm_btn != null:
				_mobile_autofarm_btn.disabled = not af_allowed
				_mobile_autofarm_btn.text = ("Auto-Feld: AN" if af else "Auto-Feld: AUS") if af_allowed else "Auto-Feld: Gesperrt"
			_settings_autofarm_on = af
			if _settings_autofarm_btn != null:
				_settings_autofarm_btn.disabled = not af_allowed
				_settings_autofarm_btn.text = ("Weizenfelder automatisch neu aussäen: AN" if af else "Weizenfelder automatisch neu aussäen: AUS") if af_allowed else "Weizenfelder automatisch neu aussäen: Gesperrt"

			var badges := ""
			if god:
				badges += " [GOD]"
			if ster:
				badges += " [FAST]"
			if ch_cnt > 0:
				badges += " [CH:%d]" % ch_cnt

			if not _res_val_labels.is_empty():
				var has_ico := theme_loader.has_original_assets
				(_res_val_labels["wood"] as Label).text = ("" if has_ico else "H:") + ("%d" % int(p["wood"]) if ww == 0 else "%d (%d)" % [int(p["wood"]), ww])
				(_res_val_labels["food"] as Label).text = ("" if has_ico else "N:") + ("%d" % int(p["food"]) if wf == 0 else "%d (%d)" % [int(p["food"]), wf])
				(_res_val_labels["gold"] as Label).text = ("" if has_ico else "G:") + ("%d" % int(p["gold"]) if wg == 0 else "%d (%d)" % [int(p["gold"]), wg])
				(_res_val_labels["stone"] as Label).text = ("" if has_ico else "S:") + ("%d" % int(p["stone"]) if ws == 0 else "%d (%d)" % [int(p["stone"]), ws])
				(_res_val_labels["pop"] as Label).text = ("" if has_ico else "Bev:") + "%d/%d" % [int(p["pop_current"]), int(p["pop_capacity"])]
				var age_text := _age_label(str(p.age))
				for town in snap.get("buildings", []):
					if int(town.owner) == int(p.player_id) and town.kind == "TownCenter" and town.get("research") is Dictionary:
						var rt = town.research.get("target")
						if rt is Dictionary and rt.has("Advance"):
							age_text = "→ %s %s" % [_age_short_label(str(rt.Advance)), _progress_text(town.research).split(" · ")[0]]
							break
				(_res_val_labels["age"] as Label).text = age_text + badges
				(_res_val_labels["clock"] as Label).text = "%02d:%02d | %d Pkt" % [mm, ss, int(p.get("score", 0))]
			else:
				hud_label.text = "H:%d N:%d G:%d S:%d | %d/%d | %s | %02d:%02d" % [
					int(p["wood"]), int(p["food"]), int(p["gold"]), int(p["stone"]),
					int(p["pop_current"]), int(p["pop_capacity"]),
					_age_short_label(str(p["age"])), mm, ss,
				]
			_refresh_selection_portrait()
			if theme_loader.is_sandstone_hud():
				var want_hud_s := theme_loader.resolve_original_hud_style_index(str(p.get("civ", "Greek")))
				if want_hud_s != _orig_hud_slices_style:
					_apply_hud_theme_styling()
			if bool(snap.get("finished", false)) or bool(p.get("defeated", false)):
				banner_label.visible = false
				_sync_postgame_ui()
			return


func _any_modal_open() -> bool:
	var mobile_menu_open := _mobile_menu_panel != null and _mobile_menu_panel.visible
	var cheat_open := _cheat_panel != null and _cheat_panel.visible
	var settings_open := _settings_panel != null and _settings_panel.visible
	var summary_open := _summary_panel != null and _summary_panel.visible
	var save_open := _save_panel != null and _save_panel.visible
	var hist_open := _history_panel != null and _history_panel.visible
	var pwd_open := _pwd_panel != null and _pwd_panel.visible
	var imp_open := _assets_import_panel != null and _assets_import_panel.visible
	var res_open := _resign_confirm_panel != null and _resign_confirm_panel.visible
	return mp_panel.visible or _setup_panel.visible or _diplo_panel.visible or _tech_panel.visible or cheat_open or settings_open or summary_open or mobile_menu_open or save_open or hist_open or pwd_open or imp_open or res_open


func _ensure_hover_rich_label() -> void:
	if hover_panel == null or hover_label == null or _hover_rtl != null:
		return
	var parent := hover_label.get_parent()
	hover_label.visible = false
	_hover_rtl = RichTextLabel.new()
	_hover_rtl.bbcode_enabled = true
	_hover_rtl.fit_content = true
	_hover_rtl.scroll_active = false
	_hover_rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hover_rtl.custom_minimum_size = Vector2(240.0, 0.0)
	_hover_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_hover_rtl)


func _format_hover_bbcode(raw_tip: String) -> String:
	if raw_tip.is_empty():
		return ""
	var orig := theme_loader.is_sandstone_hud()
	var hdr_col := "#6b2b04" if orig else "#f6d776"
	var sep_col := "#8a6d43" if orig else "#6b5a3a"
	var cost_col := "#8a4200" if orig else "#ffcb6b"
	var ok_col := "#0f5c1a" if orig else "#6ee787"
	var warn_col := "#9c1c14" if orig else "#ff7a6b"
	var hint_col := "#1d4f78" if orig else "#8fd3ff"
	var body_col := "#2b1c0e" if orig else "#ede6d6"
	var lines := raw_tip.split("\n")
	var out: Array[String] = []
	for i in range(lines.size()):
		var ln := lines[i].strip_edges()
		if ln.is_empty():
			continue
		var esc := ln.replace("[", "[lb]").replace("]", "[rb]")
		if i == 0:
			var pipe_parts := esc.split(" | ")
			var first_part := pipe_parts[0]
			var paren_i := first_part.find(" (")
			if paren_i > 0 and first_part.ends_with(")"):
				var title_s := first_part.substr(0, paren_i)
				var meta_s := first_part.substr(paren_i + 2, first_part.length() - paren_i - 3)
				out.append("[b][color=%s]%s[/color][/b]" % [hdr_col, title_s])
				out.append("[color=%s]──────────[/color]" % sep_col)
				out.append("[color=%s]%s[/color]" % [body_col, meta_s])
			else:
				out.append("[b][color=%s]%s[/color][/b]" % [hdr_col, first_part])
				if lines.size() > 1 or pipe_parts.size() > 1:
					out.append("[color=%s]──────────[/color]" % sep_col)
			for pi in range(1, pipe_parts.size()):
				var pp := pipe_parts[pi]
				var pcol := hint_col if ("Rechtsklick" in pp or "Linksklick" in pp or "Schicke" in pp) else (warn_col if "Feind" in pp else body_col)
				out.append("[color=%s]• %s[/color]" % [pcol, pp])
		else:
			var lcol := body_col
			if "Gesperrt" in ln or "fehlen" in ln or "Zu wenig" in ln or "Benötigt" in ln or "Noch " in ln:
				lcol = warn_col
			elif ln == "Bereit" or ln.begins_with("✓"):
				lcol = ok_col
			elif "Nahrung" in ln or "Holz" in ln or "Gold" in ln or "Stein" in ln or " · " in ln:
				lcol = cost_col
			elif "Klicken" in ln or "Rechtsklick" in ln:
				lcol = hint_col
			out.append("[color=%s]%s[/color]" % [lcol, esc])
	return "\n".join(out)


static func _strip_stat_tags(raw_tip: String) -> String:
	var out: Array[String] = []
	for ln in raw_tip.split("\n"):
		if ln.begins_with("@stat:"):
			var p := ln.substr(6).split("|")
			if p.size() >= 3:
				out.append("%s: %s" % [p[1], p[2]])
			continue
		out.append(ln)
	return "\n".join(out)


func _populate_hover_rich_text(raw_tip: String, z: float) -> void:
	if _hover_rtl == null:
		return
	_hover_rtl.clear()
	if raw_tip.is_empty():
		return
	var orig := theme_loader.is_sandstone_hud()
	var hdr_col := "#6b2b04" if orig else "#f6d776"
	var sep_col := "#8a6d43" if orig else "#6b5a3a"
	var cost_col := "#8a4200" if orig else "#ffcb6b"
	var ok_col := "#0f5c1a" if orig else "#6ee787"
	var warn_col := "#9c1c14" if orig else "#ff7a6b"
	var hint_col := "#1d4f78" if orig else "#8fd3ff"
	var body_col := "#2b1c0e" if orig else "#ede6d6"
	var stat_val_col := "#4a2204" if orig else "#fff2c6"
	var ico_w := int(round(20.0 * z))
	var ico_h := int(round(14.0 * z))

	var lines := raw_tip.split("\n")
	var first_out := true
	for i in range(lines.size()):
		var ln := lines[i].strip_edges()
		if ln.is_empty():
			continue
		if not first_out:
			_hover_rtl.append_text("\n")
		first_out = false
		if ln.begins_with("@stat:"):
			var sp := ln.substr(6).split("|")
			if sp.size() >= 3:
				var ikey := sp[0]
				var slbl := sp[1].replace("[", "[lb]").replace("]", "[rb]")
				var sval := sp[2].replace("[", "[lb]").replace("]", "[rb]")
				var tex := _resolve_hud_icon(ikey) if not ikey.is_empty() else null
				if tex != null:
					_hover_rtl.add_image(tex, ico_w, ico_h, Color.WHITE, INLINE_ALIGNMENT_CENTER)
					_hover_rtl.append_text(" ")
				_hover_rtl.append_text("[color=%s]%s:[/color] [b][color=%s]%s[/color][/b]" % [body_col, slbl, stat_val_col, sval])
			continue
		var esc := ln.replace("[", "[lb]").replace("]", "[rb]")
		if i == 0:
			var pipe_parts := esc.split(" | ")
			var first_part := pipe_parts[0]
			var paren_i := first_part.find(" (")
			if paren_i > 0 and first_part.ends_with(")"):
				var title_s := first_part.substr(0, paren_i)
				var meta_s := first_part.substr(paren_i + 2, first_part.length() - paren_i - 3)
				_hover_rtl.append_text("[b][color=%s]%s[/color][/b]\n[color=%s]──────────[/color]\n[color=%s]%s[/color]" % [hdr_col, title_s, sep_col, body_col, meta_s])
			else:
				_hover_rtl.append_text("[b][color=%s]%s[/color][/b]" % [hdr_col, first_part])
				if lines.size() > 1 or pipe_parts.size() > 1:
					_hover_rtl.append_text("\n[color=%s]──────────[/color]" % sep_col)
			for pi in range(1, pipe_parts.size()):
				var pp := pipe_parts[pi]
				var pcol := hint_col if ("Rechtsklick" in pp or "Linksklick" in pp or "Schicke" in pp) else (warn_col if "Feind" in pp else body_col)
				_hover_rtl.append_text("\n[color=%s]• %s[/color]" % [pcol, pp])
		else:
			var lcol := body_col
			if "Gesperrt" in ln or "fehlen" in ln or "Zu wenig" in ln or "Benötigt" in ln or "Noch " in ln:
				lcol = warn_col
			elif ln == "Bereit" or ln.begins_with("✓"):
				lcol = ok_col
			elif "Nahrung" in ln or "Holz" in ln or "Gold" in ln or "Stein" in ln or " · " in ln:
				lcol = cost_col
			elif "Klicken" in ln or "Rechtsklick" in ln:
				lcol = hint_col
			_hover_rtl.append_text("[color=%s]%s[/color]" % [lcol, esc])


func _update_hover_tooltip() -> void:
	if _is_touch_ui or _latest_snapshot.is_empty() or renderer.build_ghost_kind >= 0 or _any_modal_open():
		renderer.hovered_entity = {}
		hover_panel.visible = false
		return
	var mouse_vp := get_viewport().get_mouse_position()
	var hovered := get_viewport().gui_get_hovered_control()
	var over_action_btn := (hovered is Button and action_grid.is_ancestor_of(hovered))
	var shift_held := Input.is_key_pressed(KEY_SHIFT)
	var now_ms := Time.get_ticks_msec()
	# Only throttle map-entity queries when mouse is stationary & Shift state unchanged; HUD action buttons stay instant!
	if not over_action_btn and shift_held == _last_hover_shift and mouse_vp.distance_squared_to(_last_hover_mouse) < 1.0 and (now_ms - _last_hover_ms) < 90:
		return
	_last_hover_mouse = mouse_vp
	_last_hover_ms = now_ms
	_last_hover_shift = shift_held
	renderer.hovered_entity = {}
	var z := _effective_hud_zoom()
	var vp_h := get_viewport_rect().size.y
	var top_h := top_bar_bg.offset_bottom if top_bar_bg != null else roundf(44.0 * _hud_bar_zoom())
	var bot_h := -bottom_bar.offset_top if bottom_bar != null else roundf(188.0 * _hud_bar_zoom())
	var tip := ""
	if over_action_btn:
		if hovered.has_meta("production"):
			tip = _production_tip(hovered.get_meta("production"))
			if hovered.get_meta("cancel", false):
				tip += "\nKlicken zum Abbrechen · volle Erstattung"
		else:
			tip = str(hovered.get_meta("hud_tip", ""))
	elif mouse_vp.y >= top_h and mouse_vp.y <= vp_h - bot_h:
		# Always update hovered_entity (highlight ring & dynamic cursor),
		# but only show floating map-entity help box while holding Shift!
		var map_tip := _describe_entity_at(get_global_mouse_position())
		if shift_held:
			tip = map_tip
	if tip.is_empty():
		hover_panel.visible = false
	else:
		hover_label.text = _strip_stat_tags(tip)
		_ensure_hover_rich_label()
		if _hover_rtl != null:
			var fs := int(round(13.0 * z))
			_hover_rtl.add_theme_font_size_override("normal_font_size", fs)
			_hover_rtl.add_theme_font_size_override("bold_font_size", fs + 2)
			var max_hw := maxf(240.0, get_viewport_rect().size.x * 0.65)
			_hover_rtl.custom_minimum_size = Vector2(clampf(roundf(235.0 * z), 210.0, minf(720.0, max_hw)), 0.0)
			_populate_hover_rich_text(tip, z)
		hover_panel.visible = true
		hover_panel.move_to_front()
		hover_panel.reset_size()
		var vp_sz := get_viewport_rect().size
		var ps := hover_panel.size
		var hx := clampf(mouse_vp.x + 18.0 * z, 8.0, maxf(8.0, vp_sz.x - ps.x - 10.0))
		var hy := clampf(mouse_vp.y + 16.0 * z, top_h + 4.0, maxf(top_h + 4.0, vp_sz.y - bot_h - ps.y - 6.0))
		hover_panel.position = Vector2(hx, hy)


func _format_resource_hover_desc(r_id: int, sp: String, r_kind: String, fallback_rem: int, r_alive: bool, r_hp: int, r_mhp: int) -> String:
	var live_rem := bridge.get_resource_remaining(r_id)
	var rem := live_rem if live_rem >= 0 else fallback_rem
	match sp:
		"ResourceBerryBush": return "Beerenstrauch (%d Nahrung)" % rem
		"ResourceGazelle":
			return ("Wilde Gazelle (HP %d/%d | %d Nahrung — Speerjagd, flieht!)" % [r_hp, r_mhp, rem]) if r_alive else ("Gazellen-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceElephant":
			return ("Wilder Elefant (HP %d/%d | %d Nahrung — Großwild, wehrt sich!)" % [r_hp, r_mhp, rem]) if r_alive else ("Elefanten-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceLion":
			return ("Wilder Löwe (HP %d/%d | %d Nahrung — Raubtier!)" % [r_hp, r_mhp, rem]) if r_alive else ("Löwen-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceCrocodile":
			return ("Wildes Krokodil (HP %d/%d | %d Nahrung — Küsten-Raubtier!)" % [r_hp, r_mhp, rem]) if r_alive else ("Krokodil-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceFish": return "Fischschwarm (%d Nahrung — Arbeiter oder Fischerboot!)" % rem
		"ResourceWhale": return "Wal (%d Nahrung — Tiefsee, Fischerboot!)" % rem
		"ResourceFarmPlot": return "Weizenfeld (%d Nahrung)" % rem
		"ResourceTree": return "Wald / Baum (%d Holz)" % rem
		"ResourceTreeStump": return "Baumstumpf — Begehbar & bebaubar"
		"ResourceGoldMine": return "Goldmine (%d Gold)" % rem
		"ResourceStoneMine": return "Steinbruch (%d Stein)" % rem
		_: return "%s (%d)" % [r_kind, rem]


static func _fmt_de_num(val: float) -> String:
	var rounded := snappedf(val, 0.1)
	if absf(rounded - roundf(rounded)) < 0.05:
		return str(int(roundf(rounded)))
	return ("%.1f" % rounded).replace(".", ",")


static func _format_unit_stat_lines(hp_val: String, atk: int, armor: int, r_armor: int, reload_ms: int, range_milli: int, speed_milli: int = 0, los_val: int = 0) -> Array[String]:
	var lines: Array[String] = []
	if not hp_val.is_empty():
		lines.append("@stat:stat_hp|Lebenspunkte|%s" % hp_val)
	if atk > 0:
		lines.append("@stat:stat_attack|Angriff|%d" % atk)
	lines.append("@stat:stat_armor|Abwehr|%d" % armor)
	lines.append("@stat:stat_shield|Schild|%d" % r_armor)
	if atk > 0 and reload_ms > 0:
		lines.append("@stat:stat_time|Schlagfolge|%s s" % _fmt_de_num(float(reload_ms) / 1000.0))
	if range_milli > 1500:
		lines.append("@stat:stat_range|Reichweite|%s" % _fmt_de_num(float(range_milli) / 1000.0))
	if speed_milli > 0:
		lines.append("@stat:stat_speed|Tempo|%s" % _fmt_de_num(float(speed_milli) / 1000.0))
	if los_val > 0:
		lines.append("@stat:stat_los|Sichtweite|%d" % los_val)
	return lines


func _is_tile_explored(tile: Vector2i) -> bool:
	return renderer.fog_grid.is_empty() or renderer.fog_at(tile.x, tile.y) > 0


func _is_tile_visible(tile: Vector2i) -> bool:
	return renderer.fog_grid.is_empty() or renderer.fog_at(tile.x, tile.y) == 2


func _describe_entity_at(world_pos: Vector2, touch_mode: bool = false) -> String:
	var tile := renderer.iso_to_tile_elevated(world_pos)
	# Never leak terrain, hills, units, resources, artifacts, or buildings inside unexplored black shroud!
	if not _is_tile_explored(tile):
		return ""
	var local_team := _local_player_team()
	var unit_r := _touch_unit_hit_radius() if touch_mode else 26.0
	var res_r := _touch_resource_hit_radius() if touch_mode else 32.0
	for u in _latest_snapshot.get("units", []):
		var u_tx := int(floor(float(u["pos_x_milli"]) / 1000.0))
		var u_ty := int(floor(float(u["pos_y_milli"]) / 1000.0))
		var enemy := _player_team(int(u["owner"])) != local_team
		if enemy and not _is_tile_visible(Vector2i(u_tx, u_ty)):
			continue
		var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			if not touch_mode:
				renderer.hovered_entity = {
					"kind": "unit",
					"id": int(u["id"]),
					"color": Color(1.0, 0.28, 0.22, 0.95) if enemy else Color(0.95, 0.95, 0.45, 0.85),
				}
			var suffix := (" | Feind" if touch_mode else " | Rechtsklick: Angreifen / Bekehren") if enemy else ""
			var extra := ""
			if int(u.get("passengers", 0)) > 0:
				extra += " | Passagiere: %d/5" % int(u["passengers"])
			if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
				extra += " | Trägt %d %s" % [int(u["carry_amount"]), str(u["carrying"])]
			if str(u["kind"]) == "Priest":
				extra += " | Glaube: %d%%" % int(round(float(u.get("faith", 1000)) / 10.0))
			var uname := str(u.get("display_name", str(u["kind"])))
			var u_lines: Array[String] = ["%s (%s)%s%s" % [uname, str(u.get("stance", "Aggressive")), extra, suffix]]
			u_lines.append_array(_format_unit_stat_lines(
				"%d / %d" % [int(u["hp"]), int(u["max_hp"])],
				int(u.get("attack", 0)),
				int(u.get("armor", 0)),
				int(u.get("ranged_armor", 0)),
				int(u.get("reload_ms", 0)),
				int(u.get("range_milli", 0)),
				int(u.get("speed_milli", 0))
			))
			var res_txt := "\n".join(u_lines)
			return _strip_stat_tags(res_txt) if touch_mode else res_txt

	# 1. Dynamic resources (wildlife, fish, whales, farms — tiny list!)
	for r in _latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
		var sp := str(r.get("sprite", ""))
		var r_is_hunt := bool(r.get("is_huntable", false))
		if (r_is_hunt and not _is_tile_visible(r_tile)) or (not r_is_hunt and not _is_tile_explored(r_tile)):
			continue
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos := renderer.tile_to_iso_elevated(rx, ry)
		var is_farm_hit := sp == "ResourceFarmPlot" and absi(tile.x - int(rt["x"])) <= 1 and absi(tile.y - int(rt["y"])) <= 1
		if is_farm_hit or rpos.distance_to(world_pos) <= res_r or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
			var r_alive := bool(r.get("alive", false))
			if not touch_mode and sp != "ResourceTreeStump":
				var is_predator := r_alive and sp in ["ResourceLion", "ResourceCrocodile", "ResourceElephant"]
				renderer.hovered_entity = {
					"kind": "resource",
					"id": int(r["id"]),
					"color": Color(1.0, 0.34, 0.22, 0.95) if is_predator else Color(1.0, 0.86, 0.28, 0.92),
				}
			return _format_resource_hover_desc(int(r["id"]), sp, str(r.get("kind", "")), int(r.get("remaining", 0)), r_alive, int(r.get("hp", 0)), int(r.get("max_hp", 0)))

	# 2. Static resources via O(1) spatial chunk lookup (eliminates 5,000+ per-frame tree scan on huge maps!)
	var sr := renderer.find_nearest_static_resource(world_pos, res_r, tile)
	if not sr.is_empty():
		var sr_sp := str(sr.get("sprite", ""))
		var sr_id := int(sr.get("id", -1))
		if not touch_mode and sr_sp != "ResourceTreeStump" and sr_id >= 0:
			renderer.hovered_entity = {
				"kind": "resource",
				"id": sr_id,
				"color": Color(1.0, 0.86, 0.28, 0.92),
			}
		return _format_resource_hover_desc(sr_id, sr_sp, str(sr.get("kind", "")), int(sr.get("remaining", 0)), false, 0, 0)

	for a in _latest_snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		if not _is_tile_explored(Vector2i(int(floor(ax)), int(floor(ay)))):
			continue
		var apos := renderer.tile_to_iso_elevated(ax, ay)
		if apos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				renderer.hovered_entity = {"kind": "artifact", "id": int(a["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var a_owner = a.get("owner", null)
			if a_owner == null:
				return "Antikes Artefakt (Neutral) — Schicke eine Einheit hin, um es zu übernehmen!"
			var owner_pid := int(a_owner)
			var owner_name := "Spieler %d" % (owner_pid + 1)
			for p in _latest_snapshot.get("players", []):
				if int(p["player_id"]) == owner_pid:
					owner_name = str(p.get("username", owner_name))
					break
			if owner_pid == bridge.get_local_player_id():
				return "Antikes Artefakt (%s) — Linksklick: Auswählen | Rechtsklick: Rollen / Auf Transportschiff verladen" % owner_name
			return "Antikes Artefakt (Besitzer: %s) — Schicke eine Einheit hin zum Erobern!" % owner_name

	for rn in _latest_snapshot.get("ruins", []):
		var rnt: Dictionary = rn["tile"]
		var rnpos := renderer.tile_to_iso_elevated(float(rnt["x"]) + 0.5, float(rnt["y"]) + 0.5)
		if rnpos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				renderer.hovered_entity = {"kind": "ruin", "id": int(rn["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var rn_owner = rn.get("owner", null)
			if rn_owner == null:
				return "Antike Ruine (Neutral) — Schicke eine Einheit hin zum Erobern!"
			var r_pid := int(rn_owner)
			var r_name := "Spieler %d" % (r_pid + 1)
			for p in _latest_snapshot.get("players", []):
				if int(p["player_id"]) == r_pid:
					r_name = str(p.get("username", r_name))
					break
			return "Antike Ruine (Besitzer: %s) — Alle Ruinen halten startet den Sieg-Countdown!" % r_name

	for b in _latest_snapshot.get("buildings", []):
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos := renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var enemy := _player_team(int(b["owner"])) != local_team
			if not touch_mode:
				renderer.hovered_entity = {
					"kind": "building",
					"id": int(b["id"]),
					"color": Color(1.0, 0.28, 0.22, 0.95) if enemy else Color(0.95, 0.90, 0.35, 0.85),
				}
			var hint := ""
			if not touch_mode:
				hint = " | Rechtsklick: Angreifen" if enemy else (" | Rechtsklick mit Arbeiter: Reparieren" if int(b["hp"]) < int(b["max_hp"]) else "")
			elif enemy:
				hint = " | Feind"
			return "%s (HP %d/%d)%s" % [str(b["kind"]), int(b["hp"]), int(b["max_hp"]), hint]

	var ttype := renderer.tile_type_at(tile.x, tile.y)
	if ttype == 5:
		return "Wasserfurt (Flachwasser) — Begehbar für Landtruppen & befahrbar für Schiffe"

	var elev := renderer.elevation_at(tile.x, tile.y)
	if elev > 0:
		return "Hügel (Höhe +%d) — +50%% Bergab-Kampfbonus, langsamer bergauf" % elev

	return ""


func _age_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Altsteinzeit"
		"Tool": return "Jungsteinzeit"
		"Bronze": return "Bronzezeit"
		"Iron": return "Eisenzeit"
		_: return age_str


func _age_short_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Stein"
		"Tool": return "Werkz."
		"Bronze": return "Bronze"
		"Iron": return "Eisen"
		_: return age_str


func _compact_theme_btn_label() -> String:
	match theme_loader.active_theme:
		ThemeLoader.THEME_ORIGINAL: return "1997"
		ThemeLoader.THEME_ORIGINAL_HD: return "1997 HD"
		ThemeLoader.THEME_HQ: return "HQ"
		_: return "Pixel"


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
	if is_instance_valid(_scenario_editor):
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_scenario_editor.queue_free()
			get_viewport().set_input_as_handled()
		return
	# Keybinding capture inside Settings -> Tastenbelegung
	if not _rebinding_action.is_empty() and event is InputEventKey:
		var rk := event as InputEventKey
		if rk.pressed and not rk.echo:
			if rk.keycode == KEY_ESCAPE:
				_rebinding_action = ""
				_refresh_keybind_buttons()
			elif rk.keycode != KEY_SHIFT and rk.keycode != KEY_CTRL and rk.keycode != KEY_ALT and rk.keycode != KEY_META:
				_keybindings[_rebinding_action] = int(rk.keycode)
				_rebinding_action = ""
				_refresh_keybind_buttons()
				_save_encrypted_settings()
				audio_mgr.play_sfx("UiClick")
			get_viewport().set_input_as_handled()
		return

	# Allow skipping Intro Video or Loading Screen with ANY key, click, or touch immediately!
	if _app_screen == AppScreen.INTRO_VIDEO:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			_finish_intro_video()
			get_viewport().set_input_as_handled()
		return
	if _app_screen == AppScreen.LOADING and not _cli_show_loading:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			_complete_loading_screen()
			get_viewport().set_input_as_handled()
		return
	# Auto-dismiss Quick Design/Theme/Audio dropdown whenever clicking back into the game
	if _theme_quick_panel != null and _theme_quick_panel.visible:
		var is_press := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press:
			var opt_popup_open := false
			for opt in [_theme_quick_gfx_opt, _theme_quick_sfx_opt, _theme_quick_music_opt, _theme_quick_hud_opt]:
				if opt != null and opt.get_popup().visible:
					opt_popup_open = true
					break
			if not opt_popup_open:
				var pos: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
				var in_panel := _theme_quick_panel.get_global_rect().has_point(pos)
				var in_btn := music_btn != null and music_btn.get_global_rect().has_point(pos)
				if not in_panel and not in_btn:
					_theme_quick_panel.visible = false
	# Auto-dismiss Chat Commands popup when clicking outside it and outside the Befehle button
	if _chat_cmds_panel != null and _chat_cmds_panel.visible:
		var is_press_c := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press_c:
			var pos_c: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
			var in_cp := _chat_cmds_panel.get_global_rect().has_point(pos_c)
			var in_cb := _chat_cmds_btn != null and _chat_cmds_btn.get_global_rect().has_point(pos_c)
			if not in_cp and not in_cb:
				_chat_cmds_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_scenario_editor):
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
			if _any_modal_open() or _is_chat_bar_open() or (_theme_quick_panel != null and _theme_quick_panel.visible):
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
				_rebuild_action_panel(true)
				return
			# Replay mode: ESC pauses/resumes replay cleanly (never triggers game pause or summary!)
			if bridge.is_replay_active():
				_replay_paused = not _replay_paused
				_update_replay_bar()
				return
			# Post-game map view: ESC re-opens match summary instead of toggling Pause!
			if _is_match_ended():
				_open_summary_panel()
				return
			# No selected unit/building and no open HUD modal -> automatically trigger Pause!
			_on_pause_pressed()
			return
		if k.keycode == _get_keybind("pause"):
			_on_pause_pressed()
			return
		if k.keycode == _get_keybind("menu_settings"):
			if not _is_chat_bar_open():
				_on_settings_pressed()
				return
		if k.keycode == _get_keybind("debug_insights"):
			if not _any_modal_open() and not _is_chat_bar_open():
				_set_debug_overlay(not _debug_overlay_visible)
				return
		if (k.keycode == _get_keybind("chat") or k.keycode == KEY_KP_ENTER) and not _any_modal_open() and not _is_chat_bar_open():
			_open_discreet_chat_bar()
			return
		if _any_modal_open() or _is_chat_bar_open():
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
			_show_toast("Signal-Flare: Linksklick auf Karte oder Alt+Klick auf Minimap!")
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
				_show_toast("Gruppe %d gespeichert" % grp)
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
					_rebuild_action_panel(true)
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
							_rebuild_action_panel(true)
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
			_on_toggle_mp_pressed()
		elif k.keycode == _get_keybind("center_base"):
			_center_camera_on_player_base()
		elif k.keycode == _get_keybind("idle_villager"):
			_select_next_idle_villager()
		elif k.keycode == _get_keybind("tech_tree") and _selected_villager_ids().is_empty():
			_on_tech_tree_pressed()
		elif k.keycode == _get_keybind("diplomacy"):
			_on_diplomacy_pressed()
		elif k.keycode == _get_keybind("attack_move") and not renderer.selected_unit_ids.is_empty():
			_command_mode = "attack_move"
		elif k.keycode == _get_keybind("patrol") and not renderer.selected_unit_ids.is_empty():
			_command_mode = "patrol"
		elif k.keycode == _get_keybind("stop") and not renderer.selected_unit_ids.is_empty():
			bridge.issue_stop_units(PackedInt32Array(renderer.selected_unit_ids))
		elif k.keycode == _get_keybind("delete"):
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
		elif k.keycode == _get_keybind("train_villager"):
			_train_at_selected_or_tc(0)
		elif k.keycode == _get_keybind("advance_age"):
			_advance_age_at_tc()
		elif k.keycode == _get_keybind("speed_up") or k.keycode == KEY_KP_ADD:
			_speed_idx = mini(_speed_idx + 1, 2)
			_update_speed_button_label()
		elif k.keycode == _get_keybind("speed_down") or k.keycode == KEY_KP_SUBTRACT:
			_speed_idx = maxi(_speed_idx - 1, 0)
			_update_speed_button_label()
		else:
			if not _selected_villager_ids().is_empty():
				for binfo in BUILD_ECON + BUILD_MIL:
					if int(binfo["key"]) != 0 and k.keycode == int(binfo["key"]):
						_begin_build_ghost(int(binfo["idx"]), int(binfo["fp"]))
						return
		return

	if _any_modal_open() or _is_chat_bar_open():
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
				_rebuild_action_panel(true)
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
			_show_toast("Hafen muss an der Küste (flaches Wasser / Strand) platziert werden.")
		elif _is_touch_ui:
			_show_touch_toast("Hier kann nicht gebaut werden (blockiert / zu wenig Platz)")
		else:
			_show_toast("Hier kann nicht gebaut werden (Voraussetzung / Platz / Ressourcen prüfen).")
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
				_rebuild_action_panel(true)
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
				_rebuild_action_panel(true)
				return

	if not hit_building.is_empty() and int(hit_building["owner"]) == local_pid:
		renderer.selected_unit_ids = []
		renderer.selected_building_id = int(hit_building["id"])
		_delete_confirm_until_ms = 0
		audio_mgr.play_building_select(str(hit_building["kind"]))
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
	audio_mgr.play_unit_select(kind_name)
	_rebuild_action_panel(true)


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
		_rebuild_action_panel(true)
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
	_rebuild_action_panel(true)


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
		for row in _production_rows(int(b.id)):
			if int(row.index) == -1:
				if row.status == "Ready":
					bridge.issue_advance_age(int(b.id))
					return
				message = _production_tip(row)
	_show_toast(message)


func _rebuild_action_panel(force: bool) -> void:
	var ctx := "none"
	var selected_b: Dictionary = {}
	var production_json := "[]"
	var me := _local_player_dict()
	var my_techs: Array = me.get("techs", [])

	if bridge.is_replay_active():
		ctx = "replay_observer"
	elif not renderer.selected_unit_ids.is_empty():
		var sel_art := _selected_artifact_ids()
		if not _selected_villager_ids().is_empty():
			var completed := 0
			for b in _latest_snapshot.get("buildings", []):
				if int(b.owner) == bridge.get_local_player_id() and int(b.build_percent) == 100:
					completed += 1
			ctx = "villager:%s:%d:%s:%s:%d:%d:%d:%d:%d" % [str(renderer.selected_unit_ids), _build_page, str(me.get("age", "")), str(me.get("civ", "")), completed, my_techs.size(), int(me.get("wood", 0)), int(me.get("stone", 0)), int(me.get("gold", 0))]
		elif not _selected_unit_ids_of("Priest").is_empty():
			ctx = "priest:%d" % renderer.selected_unit_ids.size()
		elif not _selected_unit_ids_of("TransportShip").is_empty():
			ctx = "transport:%d" % renderer.selected_unit_ids.size()
		elif not _selected_unit_ids_of("TradeBoat").is_empty():
			var tr_res := "Wood"
			var tr_ids := _selected_unit_ids_of("TradeBoat")
			for u in _latest_snapshot.get("units", []):
				if int(u["id"]) == tr_ids[0]:
					tr_res = str(u.get("trade_resource", "Wood"))
					break
			ctx = "trader:%d:%s" % [renderer.selected_unit_ids.size(), tr_res]
		elif not sel_art.is_empty() and sel_art.size() == renderer.selected_unit_ids.size():
			ctx = "artifact:%d" % sel_art.size()
		else:
			ctx = "military:%d" % renderer.selected_unit_ids.size()
	elif renderer.selected_building_id >= 0:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["id"]) == renderer.selected_building_id:
				selected_b = b
				production_json = bridge.get_production_json(int(b.id))
				ctx = "building:%d:%d:%s:%d:%s" % [int(b.id), int(b.build_percent), str(b.train_queue), my_techs.size(), production_json]
				break

	if not force and ctx == _last_action_context:
		return
	_last_action_context = ctx

	for child in action_grid.get_children():
		child.queue_free()

	var packed_sel := PackedInt32Array(renderer.selected_unit_ids)

	if ctx == "replay_observer":
		selection_label.text = "Replay — Beobachter-Modus"
		hint_label.text = "Freie Kamera & Einheiten-Inspektion (1x–8x Vorspulen oben)."
		return

	if ctx.begins_with("villager:"):
		selection_label.text = "Dorfbewohner (%d) — %s" % [renderer.selected_unit_ids.size(), "Wirtschaft & Hafen" if _build_page == 0 else "Militär & Verteidigung"]
		hint_label.text = "Tippe Ressource zum Sammeln oder wähle Bauwerk." if _is_touch_ui else "Rechtsklick: Sammeln/Jagen/Bauen | [Del] Auflösen"
		_add_action_button(
			">> Militär" if _build_page == 0 else "<< Wirtschaft",
			func() -> void:
				_build_page = 1 - _build_page
				_rebuild_action_panel(true),
			"cmd_next" if _build_page == 0 else "cmd_back",
			"Wechselt zwischen Wirtschafts- und Militärgebäuden"
		)
		var menu := BUILD_ECON if _build_page == 0 else BUILD_MIL
		for binfo in menu:
			var idx: int = int(binfo["idx"])
			var fp: int = int(binfo["fp"])
			var base_lbl := _format_action_label(str(binfo["label"]))
			var base_tip := str(binfo.get("tip", ""))
			var status_raw := bridge.get_building_status_json(idx)
			var status_obj = JSON.parse_string(status_raw) if not status_raw.is_empty() else {}
			if not (status_obj is Dictionary):
				status_obj = {}
			var real_cost: Dictionary = status_obj.get("cost", {})
			base_lbl += "\n" + _cost_text(real_cost, false, true)
			var can_build := bool(status_obj.get("can_build", true))
			var locked_age := bool(status_obj.get("locked_age", false))
			var locked_prereq := bool(status_obj.get("locked_prereq", false))
			var affordable := bool(status_obj.get("affordable", true))
			var reason := str(status_obj.get("reason", ""))
			var req_age := str(status_obj.get("required_age", ""))
			var miss_pr := str(status_obj.get("missing_prereq", ""))
			var btn := Button.new()
			var tile_sz := _action_tile_size()
			btn.custom_minimum_size = tile_sz
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _is_touch_ui else Control.SIZE_SHRINK_BEGIN
			var disp_lbl := base_lbl
			var disp_tip := "%s\n%s\n%s" % [base_lbl.split("\n")[0], _cost_text(real_cost), base_tip]
			if locked_age or locked_prereq:
				var req_parts: Array[String] = []
				if locked_age and not req_age.is_empty():
					req_parts.append(_age_short_label(req_age))
				if locked_prereq and not miss_pr.is_empty():
					req_parts.append(_building_german_name(miss_pr))
				disp_lbl = "✕ " + base_lbl.split("\n")[0] + ("\n" + " + ".join(req_parts) if not req_parts.is_empty() else "")
				disp_tip = "%s\nGesperrt: %s" % [disp_tip, reason if not reason.is_empty() else " + ".join(req_parts)]
			elif not affordable:
				disp_lbl = base_lbl
				disp_tip = "%s\nZu wenig Rohstoffe: %s" % [disp_tip, reason]
			btn.text = disp_lbl
			_style_hud_action_button(btn, str(binfo.get("icon", "")), disp_tip)
			var orig_hud := theme_loader.is_sandstone_hud()
			if locked_age or locked_prereq:
				if orig_hud:
					btn.add_theme_stylebox_override("normal", _make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", _make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.24, 0.17, 0.09))
					btn.modulate = Color(0.84, 0.80, 0.74, 0.92)
				else:
					btn.add_theme_stylebox_override("normal", _make_button_style(Color(0.16, 0.14, 0.12, 0.90), Color(0.46, 0.40, 0.32, 0.88), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", _make_button_style(Color(0.22, 0.19, 0.15, 0.95), Color(0.72, 0.58, 0.34, 0.95), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
					btn.modulate = Color(0.82, 0.80, 0.76, 0.90)
				_add_tile_corner_badge(btn, "✕", Color(0.95, 0.88, 0.72))
			elif not affordable:
				var u_bg := UiThemeManagerScript.unaffordable_bg(orig_hud, _colorblind_mode)
				var u_bd := UiThemeManagerScript.unaffordable_border(orig_hud, _colorblind_mode)
				var u_exp := UiThemeManagerScript.HOVER_EXPAND_PX if orig_hud else 0.0
				btn.add_theme_stylebox_override("normal", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("hover", UiThemeManagerScript.make_flat(u_bg if orig_hud else u_bg.lightened(0.08), u_bd, 3, 4, 4, 4, u_exp))
				btn.add_theme_stylebox_override("pressed", UiThemeManagerScript.make_flat(u_bg.darkened(0.10), u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("focus", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_color_override("font_color", Color(0.06, 0.14, 0.32) if (_colorblind_mode and orig_hud) else (Color(0.42, 0.06, 0.02) if orig_hud else Color(0.92, 0.96, 1.0)))
				_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(_colorblind_mode))
			if _is_touch_ui:
				btn.mouse_filter = Control.MOUSE_FILTER_PASS
				_bind_action_help(btn, disp_tip)
			var click_can := can_build
			btn.pressed.connect(func() -> void:
				if btn.get_meta("help_shown", false):
					return
				if click_can:
					audio_mgr.play_sfx("UiClick")
					_begin_build_ghost(idx, fp)
				else:
					audio_mgr.play_sfx("UiError")
					_show_toast(disp_tip)
			)
			action_grid.add_child(btn)
		if _is_touch_ui:
			_add_action_button("Stopp", func() -> void: bridge.issue_stop_units(packed_sel), "cmd_stop")
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("priest:"):
		selection_label.text = "Priester (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Tippe verwundeten Freund = Heilen | Feind = Bekehren" if _is_touch_ui else "Rechtsklick Freund = Heilen | Feind = Bekehren (Wololo!)"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: _command_mode = "patrol", "cmd_patrol")
		if _is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("transport:"):
		selection_label.text = "Transportschiff (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Landeinheit wählen & Schiff antippen zum Einsteigen | 'Ausladen' für Küste" if _is_touch_ui else "Landeinheiten rechtsklicken auf Schiff | 'Ausladen' für Küste"
		_add_action_button("Truppen\nausladen", func() -> void: _command_mode = "unload", "cmd_unload")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel), "cmd_stop")
		if _is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("trader:"):
		var tr_cur := ctx.split(":")[2] if ctx.split(":").size() > 2 else "Wood"
		selection_label.text = "Handelsboot (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Tippe fremden/eigenen Hafen für Handelsroute | Fracht wählen" if _is_touch_ui else "Rechtsklick auf fremden oder zweiten eigenen Hafen = Handelsroute | Fracht wählen"
		_add_action_button(("✓ Holz" if tr_cur == "Wood" else "Holz") + "\nhandeln", func() -> void:
			bridge.issue_set_trade_resource(packed_sel, 1)
			_rebuild_action_panel(true), "res_wood", "20 Holz gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(("✓ Nahrung" if tr_cur == "Food" else "Nahrung") + "\nhandeln", func() -> void:
			bridge.issue_set_trade_resource(packed_sel, 0)
			_rebuild_action_panel(true), "res_food", "20 Nahrung gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(("✓ Stein" if tr_cur == "Stone" else "Stein") + "\nhandeln", func() -> void:
			bridge.issue_set_trade_resource(packed_sel, 2)
			_rebuild_action_panel(true), "res_stone", "20 Stein gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel), "cmd_stop")
		if _is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("artifact:"):
		selection_label.text = "Antikes Artefakt (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Tippe Ziel zum Rollen | Tippe eigenes Transportschiff zum Verschiffen!" if _is_touch_ui else "Rechtsklick: Rollen auf Rädern | Rechtsklick auf Transportschiff: Verschiffen"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel), "cmd_stop")
	elif ctx.begins_with("military:"):
		selection_label.text = "Militär / Flotte (%d)" % renderer.selected_unit_ids.size()
		hint_label.text = "Tippe Boden = Marsch | Feind = Angriff | Doppel-Tippen = Alle" if _is_touch_ui else "[A] Angriff-Marsch | [P] Patrouille | [S] Stopp | [Strg+1..9] Gruppe"
		_add_action_button(_format_action_label("Angriff [A]"), func() -> void: _command_mode = "attack_move", "cmd_attack", "Angriffs-Marsch: greift Gegner auf dem Weg automatisch an")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: _command_mode = "patrol", "cmd_patrol", "Patrouille zwischen Startpunkt und Zielpunkt")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button("Aggressiv", func() -> void: bridge.issue_set_stance(packed_sel, 0), "stat_attack", "Haltung: Aggressiv (verfolgt Feinde in Sichtweite)")
		_add_action_button("Defensiv", func() -> void: bridge.issue_set_stance(packed_sel, 1), "stat_shield", "Haltung: Defensiv (verteidigt nahe Umgebung)")
		_add_action_button("Standhaft", func() -> void: bridge.issue_set_stance(packed_sel, 2), "stat_armor", "Haltung: Standhaft (hält Position)")
		_add_action_button("Kein Angr.", func() -> void: bridge.issue_set_stance(packed_sel, 3), "cmd_stop", "Haltung: Kein automatischer Angriff")
		if _is_touch_ui:
			var del_txt := "Sicher?\nAuflösen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Auflösen"
			_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("building:") and not selected_b.is_empty():
		var bkind := str(selected_b["kind"])
		var bid := int(selected_b["id"])
		var bpct := int(selected_b.get("build_percent", 100))
		var qlen := int(selected_b.get("queue_len", 0))
		selection_label.text = "%s (%d/%d HP | Bau %d%%)" % [
			_building_german_name(bkind), int(selected_b["hp"]), int(selected_b["max_hp"]), bpct
		]
		if bpct < 100:
			hint_label.text = "Im Bau — weitere Dorfbewohner beschleunigen den Bau."
			if _is_touch_ui:
				var del_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Abreißen"
				_add_action_button(del_txt, func() -> void: _trigger_delete_selected_with_confirm(), "cmd_delete")
			_sync_action_grid_columns()
			_refresh_selection_portrait()
			return
		hint_label.text = "Tippe 'Sammelpunkt' für Zielpunkt." if _is_touch_ui else "Rechtsklick setzt Sammelpunkt | Queue: %d | [Del] Abreißen" % qlen
		var tq: Array = selected_b.get("train_queue", [])
		if not tq.is_empty():
			var grp_start := 0
			while grp_start < tq.size():
				var qitem: Dictionary = tq[grp_start] if tq[grp_start] is Dictionary else {}
				var qname := str(qitem.get("kind", str(tq[grp_start])))
				var grp_end := grp_start
				while grp_end + 1 < tq.size():
					var nitem: Dictionary = tq[grp_end + 1] if tq[grp_end + 1] is Dictionary else {}
					var nname := str(nitem.get("kind", str(tq[grp_end + 1])))
					if nname != qname:
						break
					grp_end += 1
				var gcnt := grp_end - grp_start + 1
				var prog_txt := ""
				if grp_start == 0:
					var pct := int(selected_b.get("train_percent", qitem.get("percent", 0)))
					if pct > 0:
						prog_txt = " (%d%%)" % pct
				var chip_lbl := ("%dx %s%s" % [gcnt, qname, prog_txt]) if gcnt > 1 else ("%s%s" % [qname, prog_txt])
				var cancel_idx := grp_end
				var q_badge := ("%d" % gcnt) if gcnt > 1 else ""
				_add_action_button(chip_lbl, func() -> void: bridge.issue_cancel_train(bid, cancel_idx), _unit_kind_to_icon(qname), "Klick bricht letzte Einheit dieser Gruppe ab (100% Erstattung)", q_badge)
				grp_start = grp_end + 1
		elif qlen > 0:
			_add_action_button("Abbruch\n(100% Zur.)", func() -> void: bridge.issue_cancel_train(bid, 0), "cmd_delete", "Bricht aktuelles Training ab und erstattet Rohstoffe")
		var rows: Array = JSON.parse_string(production_json)
		for row in rows:
			if row.status in ["Done", "Unavailable"]:
				continue
			# Show the next step of each line. Later steps are in the full tree.
			if row.has("tech") and not row.missing.is_empty():
				var same_line := rows.any(func(r): return row.missing.has(r.name) and r.has("tech"))
				if same_line:
					continue
			_add_production_button(bid, row)
		if bkind == "Market" and int(selected_b.owner) == bridge.get_local_player_id():
			var sale := 85 if my_techs.has("Coinage") else 75
			var purchase := 115 if my_techs.has("Coinage") else 125
			_add_action_button("100H→%dG" % sale, func() -> void: bridge.issue_market_trade(1, 2, 100), "trade_wood_gold", "100 Holz für %d Gold verkaufen" % sale)
			_add_action_button("100N→%dG" % sale, func() -> void: bridge.issue_market_trade(0, 2, 100), "trade_food_gold", "100 Nahrung für %d Gold verkaufen" % sale)
			_add_action_button("%dG→100N" % purchase, func() -> void: bridge.issue_market_trade(2, 0, 100), "trade_gold_food", "100 Nahrung für %d Gold kaufen" % purchase)
			_add_action_button("%dG→100H" % purchase, func() -> void: bridge.issue_market_trade(2, 1, 100), "trade_gold_wood", "100 Holz für %d Gold kaufen" % purchase)
		if _is_touch_ui:
			if bkind in ["TownCenter", "Barracks", "ArcheryRange", "Stable", "Dock", "Academy", "Temple", "SiegeWorkshop"]:
				_add_action_button("Sammelpunkt", func() -> void: _command_mode = "rally", "cmd_rally")
			var del_b_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= _delete_confirm_until_ms else "Abreißen"
			_add_action_button(del_b_txt, func() -> void: _trigger_delete_selected_with_confirm(), "cmd_delete")
	else:
		if _is_touch_ui:
			selection_label.text = "Touch-Steuerung aktiv"
			hint_label.text = "1 Finger: Karte | 2 Finger: Zoom | Tippen: Wählen & Befehle"
		else:
			selection_label.text = "Bereit — Einheit oder Gebäude anklicken"
			hint_label.text = "[.] Freier Arbeiter | [H] Basis | [Enter] Chat | [ESC] Pause"
	_sync_action_grid_columns()
	_refresh_selection_portrait()


func _building_german_name(bkind: String) -> String:
	match bkind:
		"TownCenter": return "Dorfzentrum"
		"House": return "Haus"
		"Granary": return "Kornspeicher"
		"StoragePit": return "Lagergrube"
		"Barracks": return "Kaserne"
		"ArcheryRange": return "Schießanlage"
		"Stable": return "Stall"
		"WatchTower": return "Wachturm"
		"Market": return "Marktplatz"
		"Farm": return "Weizenfeld"
		"StoneWall": return "Steinmauer"
		"Temple": return "Tempel"
		"Academy": return "Akademie"
		"SiegeWorkshop": return "Belagerungswerkstatt"
		"GovernmentCenter": return "Regierungszentrum"
		"Wonder": return "Weltwunder"
		"Dock": return "Hafen"
		_: return bkind


func _format_action_label(raw_label: String) -> String:
	if not _is_touch_ui:
		return raw_label
	var out := raw_label
	for tag in [" [F]", " [Q]", " [G]", " [E]", " [D]", " [M]", " [B]", " [R]", " [T]", " [W]", " [X]", " [A]", " [P]", " [S]", " [V]", " [U]"]:
		out = out.replace(tag, "")
	return out


func _action_tile_size() -> Vector2:
	if _is_touch_ui:
		var z := _effective_hud_zoom()
		return Vector2(roundf(114.0 * z), roundf(48.0 * z))
	# Authentic 1997 proportions: large icon-first square tiles, STRICTLY max 2 rows inside BottomBar!
	# Scales linearly with HUD zoom all the way up to 200% (3.00x) with no premature 114px cap!
	var bar_z := _hud_bar_zoom()
	var bot_h := -bottom_bar.offset_top if (bottom_bar != null and bottom_bar.offset_top < -100.0) else roundf(188.0 * bar_z)
	var eff_z := bot_h / 188.0
	var s := clampf(floorf((bot_h - roundf(28.0 * eff_z)) * 0.5), 54.0, 260.0)
	return Vector2(s, s)


func _sync_action_grid_columns() -> void:
	if action_grid == null:
		return
	if _is_touch_ui:
		# The mobile layout chooses three or four columns from the safe area.
		return
	# Count live non-queued-for-deletion children so we keep at most 2 stacked rows!
	var cnt := 0
	for ch in action_grid.get_children():
		if not ch.is_queued_for_deletion():
			cnt += 1
	action_grid.columns = maxi(5, int(ceil(float(cnt) / 2.0)))


func _add_tile_corner_badge(btn: Button, badge_text: String, badge_col: Color) -> void:
	if _is_touch_ui or badge_text.is_empty():
		return
	var z := _effective_hud_zoom()
	var b := Label.new()
	b.text = badge_text
	b.set_meta("_tile_badge", true)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.anchor_top = 0.0
	b.anchor_bottom = 0.0
	b.offset_left = -roundf(42.0 * z)
	b.offset_right = -roundf(3.0 * z)
	b.offset_top = roundf(1.0 * z)
	b.offset_bottom = roundf(30.0 * z)
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	b.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	b.add_theme_color_override("font_color", badge_col)
	b.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.01, 0.98))
	b.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.90))
	b.add_theme_constant_override("outline_size", maxi(3, int(round(3.5 * z))))
	b.add_theme_constant_override("shadow_offset_x", 1)
	b.add_theme_constant_override("shadow_offset_y", 1)
	btn.add_child(b)


static func _age_str_to_idx(age_s: String) -> int:
	match age_s:
		"Tool": return 1
		"Bronze": return 2
		"Iron": return 3
		_: return 0


func _resolve_hud_icon(icon_key: String, owner_id: int = -1) -> Texture2D:
	if icon_key.is_empty():
		return null
	if icon_key.begins_with("bldg_"):
		var p: Dictionary = _local_player_dict()
		if owner_id >= 0:
			for cand in _latest_snapshot.get("players", []):
				if int(cand.get("player_id", -1)) == owner_id:
					p = cand
					break
		var age_i := _age_str_to_idx(str(p.get("age", "Stone")))
		var civ_s := str(p.get("civ", "Greek"))
		var p_slot := int(p.get("color_id", p.get("color_slot", int(p.get("player_id", 0)) % 8)))
		var tier_ov := -1
		if icon_key == "bldg_watch_tower":
			var ptechs: Array = p.get("techs", [])
			tier_ov = 3 if ptechs.has("BallistaTower") else (2 if ptechs.has("GuardTower") else (1 if ptechs.has("SentryTower") else 0))
		elif icon_key == "bldg_stone_wall":
			var ptechs: Array = p.get("techs", [])
			tier_ov = 2 if ptechs.has("FortifiedWall") else (1 if ptechs.has("MediumWall") else 0)
		return theme_loader.get_building_icon(icon_key, age_i, civ_s, p_slot, tier_ov)
	return theme_loader.get_icon(icon_key)


func _style_hud_action_button(btn: Button, icon_key: String, tip: String) -> void:
	var has_icon := false
	if not icon_key.is_empty():
		var tex := _resolve_hud_icon(icon_key)
		if tex != null:
			btn.icon = tex
			btn.expand_icon = true
			has_icon = true
	var orig_label := btn.text.strip_edges()
	var full_tip := tip
	if not orig_label.is_empty():
		var clean_lbl := orig_label.replace("\n", " · ")
		if full_tip.is_empty():
			full_tip = clean_lbl
		elif not full_tip.to_lower().contains(clean_lbl.split(" · ")[0].to_lower()):
			full_tip = "%s\n%s" % [clean_lbl, full_tip]
	if not full_tip.is_empty():
		btn.set_meta("hud_tip", full_tip)

	# Desktop: authentic icon-only tiles (full text shown in hover popup tooltip!)
	if not _is_touch_ui and has_icon:
		btn.text = ""
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", 15 if _is_touch_ui else int(round(12.0 * _effective_hud_zoom())))
	if theme_loader.is_sandstone_hud():
		# 1997 button design: identical brightness on hover, uniform +3px outward expansion on all 4 sides!
		var st_n := UiThemeManagerScript.make_flat(Color(0.90, 0.82, 0.65, 0.99), Color(0.36, 0.24, 0.10, 1.0), 2, 4, 4, 4, 0.0)
		var st_h := UiThemeManagerScript.make_flat(Color(0.90, 0.82, 0.65, 0.99), Color(0.36, 0.24, 0.10, 1.0), 2, 4, 4, 4, UiThemeManagerScript.HOVER_EXPAND_PX)
		var st_p := UiThemeManagerScript.make_flat(Color(0.78, 0.68, 0.50, 1.0), Color(0.26, 0.16, 0.06, 1.0), 2, 4, 4, 4, 0.0)
		btn.add_theme_stylebox_override("normal", st_n)
		btn.add_theme_stylebox_override("hover", st_h)
		btn.add_theme_stylebox_override("focus", st_n)
		btn.add_theme_stylebox_override("pressed", st_p)
		btn.add_theme_color_override("font_color", Color(0.06, 0.03, 0.01))
		btn.add_theme_color_override("font_hover_color", Color(0.06, 0.03, 0.01))
		btn.add_theme_color_override("font_pressed_color", Color(0.04, 0.02, 0.0))
	else:
		var dk_n := UiThemeManagerScript.make_flat(Color(0.16, 0.13, 0.10, 0.95), Color(0.68, 0.54, 0.30, 0.92), 2, 4, 4, 4, 0.0)
		var dk_h := UiThemeManagerScript.make_flat(Color(0.24, 0.19, 0.13, 0.98), Color(0.92, 0.76, 0.40, 1.0), 2, 4, 4, 4, 0.0)
		var dk_p := UiThemeManagerScript.make_flat(Color(0.34, 0.26, 0.15, 1.0), Color(1.0, 0.86, 0.46, 1.0), 2, 4, 4, 4, 0.0)
		btn.add_theme_stylebox_override("normal", dk_n)
		btn.add_theme_stylebox_override("hover", dk_h)
		btn.add_theme_stylebox_override("focus", dk_h)
		btn.add_theme_stylebox_override("pressed", dk_p)
		btn.add_theme_color_override("font_color", Color(0.95, 0.91, 0.82))
		btn.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.86))
		btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.76))


func _production_rows(bid: int) -> Array:
	var parsed = JSON.parse_string(bridge.get_production_json(bid))
	return parsed if parsed is Array else []


func _cost_text(cost: Dictionary, deficit := false, compact := false) -> String:
	var keys := ["food", "wood", "gold", "stone"]
	var labels := ["N", "H", "G", "S"] if compact else [" Nahrung", " Holz", " Gold", " Stein"]
	var me := _local_player_dict() if deficit else {}
	var parts: Array[String] = []
	for i in range(keys.size()):
		var amount := int(cost.get(keys[i], 0)) - int(me.get(keys[i], 0))
		if amount > 0:
			parts.append(str(amount) + str(labels[i]))
	return " ".join(parts) if compact else " · ".join(parts)


func _production_status(row: Dictionary) -> String:
	match str(row.status):
		"Ready": return "Bereit"
		"Done": return "Erforscht"
		"Running": return "In Forschung"
		"Unavailable": return "Für dieses Volk gesperrt"
		"Population": return "Bevölkerungsgrenze erreicht"
		"MissingAge": return "Ab " + _age_label(str(row.age))
		"MissingTech": return "Benötigt " + " + ".join(row.missing)
		"MissingBuildings":
			if not row.choices.is_empty() and row.built.size() < 2:
				return "Noch %d Gebäudetypen nötig" % (2 - row.built.size()) if row.built.is_empty() else "Noch ein Gebäudetyp nötig"
			return "Benötigt " + _building_german_name(str(row.building))
		"Busy": return "Gebäude belegt"
		"Unaffordable": return "Es fehlen " + _cost_text(row.cost, true)
	return ""


func _production_icon(row: Dictionary) -> String:
	if row.has("unit"):
		return _unit_kind_to_icon(str(row.unit))
	return str(row.icon)


func _production_detail(row: Dictionary) -> String:
	var lines: Array[String] = []
	if not row.get("choices", []).is_empty():
		lines.append("Zwei verschiedene Gebäude fertigstellen (%d/2)" % mini(2, row.built.size()))
		var choices: Array[String] = []
		for kind in row.choices:
			choices.append(("✓ " if row.built.has(kind) else "") + _building_german_name(str(kind)))
		lines.append(" · ".join(choices))
	elif row.has("unit") and row.has("hp"):
		lines.append_array(_format_unit_stat_lines(
			str(int(row.get("hp", 0))),
			int(row.get("attack", 0)),
			int(row.get("armor", 0)),
			int(row.get("ranged_armor", 0)),
			int(row.get("reload_ms", 0)),
			int(row.get("range_milli", 0)),
			int(row.get("speed_milli", 0)),
			int(row.get("los", 0))
		))
	elif row.has("tech"):
		var key := str(row.tech)
		var effect := str(TECH_EFFECTS.get(key, ""))
		if key.begins_with("Leather") or key.begins_with("Scale") or key.begins_with("Chain"):
			effect = "+2 Rüstung für diese Truppengattung"
		if not effect.is_empty():
			lines.append(effect)
		if row.icon == "":
			lines.append("Erweiterung des Remakes")
	if row.status != "MissingTech" and not row.missing.is_empty() and row.status != "Done":
		lines.append("Benötigt " + " + ".join(row.missing))
	return "\n".join(lines)


const TECH_EFFECTS := {
	"SmallWall": "Schaltet den Mauerbau frei", "WatchTower": "Schaltet den Turmbau frei",
	"MediumWall": "+100 LP für Mauern", "FortifiedWall": "+100 LP für Mauern",
	"SentryTower": "Türme +50 LP, +1 Angriff und +1 Reichweite",
	"GuardTower": "Türme +50 LP, +2 Angriff und +1 Reichweite", "BallistaTower": "Türme schießen alle 3 s mit 20 Angriff",
	"Toolworking": "+2 Nahkampfangriff", "Metalworking": "+2 Nahkampfangriff", "Metallurgy": "+3 Nahkampfangriff",
	"BronzeShield": "+1 Fernkampfrüstung für Infanterie", "IronShield": "+1 Fernkampfrüstung für Infanterie",
	"TowerShield": "+1 Fernkampfrüstung für Infanterie", "HuntingDogs": "Schnellere Jagd",
	"Domestication": "+75 Nahrung pro neuem Feld", "Plow": "+75 Nahrung pro neuem Feld", "Irrigation": "+75 Nahrung pro neuem Feld",
	"Woodworking": "+2 Holz pro Gang und +1 Fernkampfreichweite", "Artisanship": "+2 Holz pro Gang und +1 Fernkampfreichweite",
	"Craftsmanship": "+2 Holz pro Gang und +1 Fernkampfreichweite", "GoldMining": "+3 Gold pro Gang", "StoneMining": "+3 Stein pro Gang",
	"Wheel": "Dorfbewohner +0,7 Felder/s und Zugang zu Streitwagen", "Coinage": "Bessere Marktpreise und steuerfreier Tribut",
	"Siegecraft": "Dorfbewohner erhalten +3 Stein pro Gang und beschädigen Mauern und Türme stärker", "Architecture": "Schnellerer Bau und mehr Gebäude-LP",
	"Writing": "Gemeinsame Sicht mit Verbündeten", "Ballistics": "Fernkämpfer halten auf bewegliche Ziele vor",
	"Logistics": "Kaserneneinheiten benötigen nur einen halben Platz", "Fanaticism": "Schnellere Glaubensregeneration",
	"Monotheism": "Priester können Gebäude bekehren", "Axe": "Rüstet Keulenträger zu Axtkämpfern auf",
	"ShortSword": "Schaltet Kurzschwertkämpfer frei", "CompositeBow": "Rüstet Bogenschützen auf",
	"HeavyTransport": "Erhöht den Transportraum auf 10 Einheiten",
	"FishingShip": "Schnellere Fischerboote mit Platz für 10 weitere Fische",
	"MerchantShip": "Schnellere Handelsschiffe mit mehr Laderaum",
	"WarGalleyUpgrade": "Spähschiffe erhalten +40 LP, +3 Angriff und +1 Reichweite",
	"TriremeUpgrade": "Rüstet Kriegsgaleeren zu Triremen auf",
	"CatapultTriremeUpgrade": "Schaltet die Katapult-Trireme frei",
	"Juggernaut": "Vergrößert Reichweite und Explosionsradius der Katapult-Triremen",
	"Mysticism": "Verdoppelt die Lebenspunkte der Priester",
	"Medicine": "Verbessert die Heilung durch Priester",
	"Astrology": "Priester bekehren ihre Ziele schneller",
	"Polytheism": "Priester bewegen sich 40 % schneller",
	"Afterlife": "+3 Reichweite für Priester",
	"Jihad": "Dorfbewohner +40 LP, +7 Angriff, +0,3 Felder/s, −8 Traglast",
	"Martyrdom": "Sterbende Priester bekehren ihr aktuelles Einheitenziel",
	"Nobility": "+15 % LP für Reiterei und Streitwagen",
	"Alchemy": "+1 Angriff für Fernkämpfer",
	"Aristocracy": "Hopliten bewegen sich 0,25 Felder/s schneller",
	"Engineering": "+2 Reichweite für Belagerungswaffen und Katapult-Triremen",
	"ImprovedBowman": "+5 LP, +1 Angriff und +1 Reichweite für Bogenschützen",
	"BroadSwordsman": "Schwertkämpfer erhalten +10 LP und +2 Angriff",
	"LongSwordsman": "Breitschwertkämpfer erhalten +10 LP, +2 Angriff und +1 Rüstung",
	"Legion": "Rüstet Langschwertkämpfer zu Legionären auf",
	"HeavyCavalry": "Reiter erhalten +2 Angriff und +1 Rüstung",
	"Cataphract": "Rüstet die schwere Kavallerie zu Kataphrakten auf",
	"ScytheChariot": "Streitwagen verursachen Flächenschaden",
	"ArmoredElephant": "Stärkere und widerstandsfähigere Kriegselefanten",
	"Phalanx": "Hopliten erhalten +3 Angriff und +2 Rüstung",
	"Centurion": "Rüstet Phalanxen zu Zenturionen auf",
	"CatapultUpgrade": "Steinschleudern erhalten +10 Angriff, +2 Reichweite und +1 Streuradius",
	"HeavyCatapult": "Katapulte erhalten +75 LP und +1 Reichweite",
	"Helepolis": "Ballisten erhalten +1 Reichweite und schießen doppelt so oft",
	"HeavyHorseArcher": "Berittene Bogenschützen erhalten +30 LP, +1 Angriff und +0,3 Felder/s"
}


func _production_tip(row: Dictionary) -> String:
	var title := str(row.name)
	if int(row.index) == -1 and not _is_touch_ui:
		title += " [U]"
	var lines: Array[String] = [title, "%s  ·  %s s" % [_cost_text(row.cost), str(row.seconds).trim_suffix(".0")]]
	var detail := _production_detail(row)
	if not detail.is_empty():
		lines.append(detail)
	lines.append(_production_status(row))
	if row.status not in ["Ready", "Done", "Running", "Unaffordable"]:
		var deficit := _cost_text(row.cost, true)
		if not deficit.is_empty():
			lines.append("Es fehlen " + deficit)
	return "\n".join(lines)


func _progress_text(order: Dictionary) -> String:
	var left := int(order.remaining)
	return "%d%% · %d s" % [floori(100.0 * (1.0 - float(left) / maxf(1, order.total))), ceili(left / 20.0)]


func _fit_touch_action(btn: Button) -> void:
	var z := _effective_hud_zoom()
	var font := btn.get_theme_font("font")
	var icon_pad := roundf(36.0 * z) if btn.icon != null else 10.0
	var available := btn.size.x - icon_pad
	var font_size := maxi(14, int(round(14.0 * z)))
	var min_size := maxi(11, int(round(10.5 * z)))
	for line in btn.text.split("\n"):
		while font_size > min_size and font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > available:
			font_size -= 1
	btn.add_theme_font_size_override("font_size", font_size)


# A hold explains even affordable actions without buying or cancelling them.
func _bind_action_help(btn: Button, tip: String) -> void:
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = 0.5
	btn.add_child(timer)
	btn.button_down.connect(func() -> void:
		btn.set_meta("help_shown", false)
		timer.start()
	)
	btn.button_up.connect(timer.stop)
	timer.timeout.connect(func() -> void:
		btn.set_meta("help_shown", true)
		_show_touch_toast(tip)
	)


func _add_production_button(bid: int, row: Dictionary) -> void:
	var running_here: bool = row.status == "Running" and int(row.active) == bid
	var ready: bool = row.status == "Ready"
	var btn := Button.new()
	btn.custom_minimum_size = _action_tile_size()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _is_touch_ui else Control.SIZE_SHRINK_BEGIN
	btn.text = str(row.name) + "\n" + ("Abbrechen" if running_here else _cost_text(row.cost, false, true))
	_style_hud_action_button(btn, _production_icon(row), "")
	btn.set_meta("production", row)
	btn.set_meta("cancel", running_here)
	btn.clip_text = true
	if _is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
		btn.add_theme_constant_override("icon_max_width", int(round(28.0 * _effective_hud_zoom())))
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.resized.connect(_fit_touch_action.bind(btn))
		_bind_action_help(btn, _strip_stat_tags(_production_tip(row)))
	elif btn.icon == null:
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var orig := theme_loader.is_sandstone_hud()
	if running_here or (ready and row.has("tech")):
		var col := Color(0.98, 0.65, 0.14) if running_here else UiThemeManagerScript.status_ok_color(orig, _colorblind_mode)
		for state in ["normal", "hover", "focus"]:
			var sb := btn.get_theme_stylebox(state)
			var style := sb.duplicate() as StyleBoxFlat if sb != null else null
			if style != null:
				style.border_color = col
				style.set_border_width_all(3)
				btn.add_theme_stylebox_override(state, style)
		_add_tile_corner_badge(btn, "×" if running_here else "↑", Color.WHITE)
	elif not ready:
		if row.status == "Unaffordable":
			var col := UiThemeManagerScript.unaffordable_border(orig, _colorblind_mode)
			for state in ["normal", "hover"]:
				var sb := btn.get_theme_stylebox(state)
				var style := sb.duplicate() as StyleBoxFlat if sb != null else null
				if style != null:
					style.border_color = col
					style.set_border_width_all(3)
					btn.add_theme_stylebox_override(state, style)
			_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(_colorblind_mode))
		else:
			btn.self_modulate = Color(0.67, 0.67, 0.67, 0.88)
			_add_tile_corner_badge(btn, "–", Color.WHITE)
	btn.pressed.connect(func() -> void:
		if btn.get_meta("help_shown", false):
			return
		if running_here:
			bridge.issue_cancel_research(bid)
		elif not ready:
			_show_toast(_strip_stat_tags(_production_tip(row)))
			audio_mgr.play_sfx("UiError")
			return
		elif row.has("unit"):
			bridge.issue_train_unit(bid, int(row.index))
		elif int(row.index) == -1:
			bridge.issue_advance_age(bid)
		else:
			bridge.issue_research_tech(bid, int(row.index))
		audio_mgr.play_sfx("UiClick")
	)
	action_grid.add_child(btn)


func _add_action_button(label: String, callback: Callable, icon_key: String = "", tooltip: String = "", badge: String = "") -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = _action_tile_size()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _is_touch_ui else Control.SIZE_SHRINK_BEGIN
	_style_hud_action_button(btn, icon_key, tooltip)
	if not badge.is_empty():
		_add_tile_corner_badge(btn, badge, Color(1.0, 0.92, 0.55))
	if _is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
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
	p.visibility_changed.connect(_sync_modal_backdrop)
	_all_modals.append(p)
	_modal_base_sizes[p] = Vector2(half_w, half_h)
	canvas_layer.add_child(p)
	return p


func _local_config() -> Dictionary:
	# Keep CD data out of persisted preferences and multiplayer setup messages.
	var config := _current_setup.duplicate()
	var base := theme_loader.original_assets_root
	var index := int(config.get("classic_map", 0)) - 1
	if index >= 0 and index < _classic_maps.size():
		var entry: Dictionary = _classic_maps[index]
		config["template_json"] = FileAccess.get_file_as_string(_template_path(entry))
		config["player_count"] = mini(int(config.player_count), int(entry.players))
	if int(config.get("classic_ai", 0)) == 1 and not base.is_empty() and FileAccess.file_exists(base + "classic/orders.json"):
		config["orders_json"] = FileAccess.get_file_as_string(base + "classic/orders.json")
		var profile_name := str(config.get("classic_profile", ""))
		if _classic_profiles.has(profile_name):
			config["personality"] = _classic_profiles[profile_name].duplicate(true)
			# JSON.parse_string produces floats. Rust expects integer strategic numbers.
			for key in config.personality:
				var v = config.personality[key]
				if key == "raw_params" and v is Dictionary:
					var clean_raw := {}
					for rk in v:
						clean_raw[str(rk)] = int(v[rk])
					config.personality[key] = clean_raw
				elif key != "name" and (v is float or v is int):
					config.personality[key] = int(v)
	return config


func _template_path(entry: Dictionary) -> String:
	if entry.has("local"):
		return ScenarioEditor.DIR + str(entry.local).get_file()
	return theme_loader.original_assets_root + "classic/" + str(entry.id).get_file() + ".json"


func _open_editor() -> void:
	if is_instance_valid(_scenario_editor):
		return
	var index: int = _setup_opts.classic_map.selected - 1
	var editor := ScenarioEditor.new()
	_scenario_editor = editor
	canvas_layer.add_child(editor)
	if index >= 0 and index < _classic_maps.size():
		var info: Dictionary = _classic_maps[index]
		var template = JSON.parse_string(FileAccess.get_file_as_string(_template_path(info)))
		if not template is Dictionary:
			editor.queue_free()
			_scenario_editor = null
			return
		template.source = info.id
		template.title = info.title
		editor.open(template, theme_loader.original_assets_root, _effective_hud_zoom(), theme_loader.is_sandstone_hud())
	else:
		# Open brand-new blank custom map matching current setup size & player count!
		var size_map := [72, 96, 120, 144, 200, 200, 200]
		var sz_idx := clampi((_setup_opts.map_size as OptionButton).selected, 0, size_map.size() - 1)
		var pcount := clampi((_setup_opts.player_count as OptionButton).selected + 2, 2, 8)
		editor.open_new(size_map[sz_idx], pcount, theme_loader.original_assets_root, _effective_hud_zoom(), theme_loader.is_sandstone_hud())
	editor.saved.connect(func(path: String) -> void:
		var ai: int = _setup_opts.classic_ai.selected
		var personality: int = _setup_opts.classic_profile.selected
		_refresh_classic_setup()
		_setup_opts.classic_ai.selected = ai
		_setup_opts.classic_profile.selected = personality
		_set_profile_enabled(ai)
		for i in _classic_maps.size():
			if _classic_maps[i].get("local", "") == path.get_file():
				_setup_opts.classic_map.selected = i + 1
				_setup_opts.classic_map.tooltip_text = _setup_opts.classic_map.text
				_select_template(i + 1)
				break
	)


func _select_template(idx: int) -> void:
	if _editor_button != null:
		_editor_button.disabled = false
		_editor_button.text = "Karte bearbeiten" if idx > 0 else "Neue Karte (Editor)"
		_editor_button.tooltip_text = "Ausgewählte Kartenvorlage im Karten-Editor bearbeiten" if idx > 0 else "Neue benutzerdefinierte Karte im Karten-Editor erstellen"
	for key in ["map_type", "map_size", "map_generator"]:
		_setup_opts[key].disabled = idx > 0
	var size: OptionButton = _setup_opts.map_size
	if idx > 0:
		if not size.has_meta("random_size"):
			size.set_meta("random_size", size.selected)
		var side_to_idx := {48: 0, 72: 0, 96: 1, 120: 2, 144: 3, 200: 4}
		size.selected = int(side_to_idx.get(int(_classic_maps[idx - 1].side), 2))
	elif size.has_meta("random_size"):
		size.selected = size.get_meta("random_size")
		size.remove_meta("random_size")
	var count: OptionButton = _setup_opts.player_count
	var limit := int(_classic_maps[idx - 1].players) if idx > 0 else 8
	count.selected = mini(count.selected, limit - 2)
	for i in count.item_count:
		count.set_item_disabled(i, i + 2 > limit)


func _set_profile_enabled(ai: int) -> void:
	_setup_opts.classic_profile.disabled = ai != 1 or _classic_profiles.is_empty()


func _refresh_classic_setup() -> void:
	var base := theme_loader.original_assets_root
	_classic_maps.clear()
	var map_opt: OptionButton = _setup_opts.classic_map
	var ai_opt: OptionButton = _setup_opts.classic_ai
	map_opt.clear()
	map_opt.add_item("Zufallskarte")
	if not base.is_empty() and FileAccess.file_exists(base + "classic/index.json"):
		var data = JSON.parse_string(FileAccess.get_file_as_string(base + "classic/index.json"))
		if data is Array:
			_classic_maps = data
			for info in data:
				map_opt.add_item("%s · bis %d" % [info.title, info.players])
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(ScenarioEditor.DIR)):
		for filename in DirAccess.get_files_at(ScenarioEditor.DIR):
			if filename.get_extension() != "json":
				continue
			var copy = JSON.parse_string(FileAccess.get_file_as_string(ScenarioEditor.DIR + filename))
			if not copy is Dictionary or not copy.get("players") is Array or int(copy.get("side", 0)) not in ScenarioEditor.VALID_SIDES:
				continue
			var name := str(copy.get("title", filename))
			_classic_maps.append({"id": copy.get("source", ""), "local": filename, "title": name, "side": copy.side, "players": copy.players.size()})
			map_opt.add_item("Eigene · " + name)
	map_opt.disabled = _classic_maps.is_empty()
	map_opt.selected = clampi(int(_current_setup.get("classic_map", 0)), 0, _classic_maps.size())
	map_opt.tooltip_text = map_opt.text
	_select_template(map_opt.selected)
	ai_opt.disabled = base.is_empty() or not FileAccess.file_exists(base + "classic/orders.json")
	ai_opt.selected = 0 if ai_opt.disabled else int(_current_setup.get("classic_ai", int(theme_loader.is_original())))
	ai_opt.tooltip_text = ai_opt.text
	var profiles: OptionButton = _setup_opts.classic_profile
	profiles.clear()
	profiles.add_item("Standard")
	profiles.set_item_metadata(0, "")
	_classic_profiles.clear()
	if not base.is_empty() and FileAccess.file_exists(base + "classic/personalities.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(base + "classic/personalities.json"))
		if parsed is Dictionary:
			_classic_profiles = parsed
			for key in PROFILE_LABELS:
				if parsed.has(key):
					profiles.add_item(PROFILE_LABELS[key])
					profiles.set_item_metadata(profiles.item_count - 1, key)
					if _current_setup.get("classic_profile", "") == key:
						profiles.selected = profiles.item_count - 1
	_set_profile_enabled(ai_opt.selected)


func _build_setup_panel() -> void:
	_setup_panel = _make_modal_panel(460.0, 305.0)
	_setup_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH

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
	title.text = "Gefecht einrichten"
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

	var civ_opt := OptionButton.new()
	civ_opt.fit_to_longest_item = false
	civ_opt.clip_text = true
	civ_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	civ_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _is_touch_ui:
		civ_opt.custom_minimum_size = Vector2(0, 46)
		civ_opt.mouse_filter = Control.MOUSE_FILTER_PASS
		civ_opt.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	var civ_lbl := Label.new()
	civ_lbl.text = "Zivilisation:"
	grid.add_child(civ_lbl)
	_populate_civ_option(civ_opt, bool(_current_setup.get("ror_techs", true)), false)
	civ_opt.tooltip_text = civ_opt.text
	civ_opt.item_selected.connect(func(_idx: int) -> void: civ_opt.tooltip_text = civ_opt.text)
	grid.add_child(civ_opt)
	_setup_opts["player_civ"] = civ_opt
	_add_setup_dropdown(grid, "Farbe:", "player_color", ["Blau", "Rot", "Gelb", "Braun", "Orange", "Grün", "Grau", "Türkis"], 0)
	_add_setup_dropdown(grid, "Gegner-Stärke:", "ai_difficulty", ["Sehr Leicht", "Leicht", "Mittel", "Schwer", "Sehr Schwer"], 2)
	_add_setup_dropdown(grid, "Spieleranzahl:", "player_count", ["2 Spieler", "3 Spieler", "4 Spieler", "5 Spieler", "6 Spieler", "7 Spieler", "8 Spieler"], 2)
	_add_setup_dropdown(grid, "KI-Bauplan:", "classic_ai", ["Bisherige Steuerung", "CD-Baupläne (1997)"], 0)
	_add_setup_dropdown(grid, "CD-Verhalten:", "classic_profile", ["Standard"], 0)
	_add_setup_dropdown(grid, "Kartenvorlage:", "classic_map", ["Zufallskarte"], 0)
	_add_setup_dropdown(grid, "Technologiebaum:", "full_tech_tree", ["Nach Volk", "Alle Technologien"], 0)
	var ext_lbl := Label.new()
	ext_lbl.text = "Erweiterungen:"
	grid.add_child(ext_lbl)
	var ext_box := HBoxContainer.new()
	ext_box.add_theme_constant_override("separation", 12)
	ext_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(ext_box)
	_setup_ror_techs_chk = CheckBox.new()
	_setup_ror_techs_chk.text = "RoR"
	_setup_ror_techs_chk.tooltip_text = "The Rise of Rome (1998) Erweiterungs-Völker & -Technologien (Römer, Karthager, Palmyrer, Makedonier; Medizin, Logistik, Martyrium, Sichelwagen, Gepanzerter Elefant)"
	_setup_ror_techs_chk.button_pressed = bool(_current_setup.get("ror_techs", true))
	_setup_ror_techs_chk.toggled.connect(func(enabled: bool) -> void:
		if _setup_opts.has("player_civ"):
			var co: OptionButton = _setup_opts["player_civ"]
			_populate_civ_option(co, enabled, false)
			co.tooltip_text = co.text
			_refresh_civ_bonus_label(co.selected)
	)
	ext_box.add_child(_setup_ror_techs_chk)
	_setup_custom_techs_chk = CheckBox.new()
	_setup_custom_techs_chk.text = "Eigene"
	_setup_custom_techs_chk.tooltip_text = "Eigene Remake-Erweiterungen (z. B. Jagdhunde im Lagerhaus)"
	_setup_custom_techs_chk.button_pressed = bool(_current_setup.get("custom_techs", true))
	ext_box.add_child(_setup_custom_techs_chk)
	_add_setup_dropdown(grid, "Start-Zeitalter:", "starting_age", ["Altsteinzeit", "Jungsteinzeit", "Bronzezeit", "Eisenzeit", "Nach-Eisenzeit", "Nomade (Altsteinzeit, kein DZ)"], 0)
	_add_setup_dropdown(grid, "Start-Rohstoffe:", "starting_resources", ["Standard (200N/200H)", "Mittel (500N/500H)", "Hoch (1000N/1000H)", "Deathmatch (20k!)", "Nomaden (kein DZ, 400H)"], 0)
	_add_setup_dropdown(grid, "Kartentyp:", "map_type", ["Hochland", "Binnenland", "Küste", "Kontinental", "Mittelmeer", "Inseln (See)", "Flüsse (Furten)", "Hügelland", "Engpass"], int(_current_setup.get("map_type", 1)))
	_add_setup_dropdown(grid, "Kartengröße:", "map_size", ["Winzig (72x72)", "Klein (96x96)", "Mittel (120x120)", "Groß (144x144)", "Riesig (200x200)", "Gigantisch (240x240)", "XL Arena (256x256)"], int(_current_setup.get("map_size", 1)))
	_add_setup_dropdown(grid, "Siegbedingung:", "victory", ["Standard (Alle)", "Nur Eroberung", "Punkte (4000)", "Zeitlimit (30 Min)"], 0)
	_add_setup_dropdown(grid, "Karte aufdecken:", "reveal_map", ["Normal (Nebel)", "Erkundet", "Alles sichtbar"], 0)
	_add_setup_dropdown(grid, "Geschwindigkeit:", "game_speed", ["Langsam (1.0x)", "Normal (1.5x)", "Schnell (2.0x)"], 1)
	_add_setup_dropdown(grid, "Bev.-Limit:", "pop_limit", ["25", "50", "75", "100", "150", "200"], 2)
	_add_setup_dropdown(grid, "Teams:", "teams_mode", ["Jeder gegen Jeden", "2 Teams (Ausgeglichen)", "Du gegen KI-Allianz"], 0)
	_add_setup_dropdown(grid, "Feste Positionen:", "fixed_positions", ["Zufällig (Standard)", "Fest (Slot-Reihenfolge)"], 1 if bool(_current_setup.get("fixed_positions", false)) else 0)
	_add_setup_dropdown(grid, "Cheats erlauben:", "cheats_enabled", ["Ja (Original & Modern)", "Nein (Fair-Play)"], 0)
	_add_setup_dropdown(grid, "Weltgenerator:", "map_generator", ["Original AoE (1997)", "Modern (Multi-Noise)"], 0 if theme_loader.is_original() else 1)
	_add_setup_dropdown(grid, "Auto-Feld erlauben:", "auto_reseed_allowed", ["Ja (Modern QoL)", "Nein (Original / MP Fair)"], 0)

	_setup_opts.classic_ai.item_selected.connect(_set_profile_enabled)
	_setup_opts.classic_map.item_selected.connect(_select_template)
	_refresh_classic_setup()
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

	_editor_button = Button.new()
	_editor_button.text = "Karte bearbeiten" if _setup_opts.classic_map.selected > 0 else "Neue Karte (Editor)"
	_editor_button.tooltip_text = "Karten-Editor öffnen (Vorlage bearbeiten oder neue Karte erstellen)"
	_editor_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _is_touch_ui:
		_editor_button.custom_minimum_size = Vector2(0, 50)
	_editor_button.pressed.connect(_open_editor)
	btn_row.add_child(_editor_button)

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
	opt.fit_to_longest_item = false
	opt.clip_text = true
	opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opt.item_selected.connect(func(_idx: int) -> void: opt.tooltip_text = opt.text)
	for it in items:
		opt.add_item(str(it))
	opt.selected = default_idx
	opt.tooltip_text = opt.text
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _is_touch_ui:
		opt.custom_minimum_size = Vector2(0, 46)
		opt.mouse_filter = Control.MOUSE_FILTER_PASS
		opt.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	grid.add_child(opt)
	_setup_opts[key] = opt


func _refresh_civ_bonus_label(idx: int) -> void:
	var civ_id := idx
	if _setup_opts.has("player_civ"):
		var co: OptionButton = _setup_opts["player_civ"]
		if idx >= 0 and idx < co.item_count:
			civ_id = co.get_item_id(idx)
	if civ_id >= 0 and civ_id < _civ_catalog.size():
		var c: Dictionary = _civ_catalog[civ_id]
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
	var p_civ_opt: OptionButton = _setup_opts["player_civ"]
	var p_civ_id := p_civ_opt.get_selected_id() if p_civ_opt.selected >= 0 else 0
	_current_setup = {
		"player_civ": p_civ_id,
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
		"full_tech_tree": _setup_opts.full_tech_tree.selected == 1,
		"classic_map": _setup_opts.classic_map.selected,
		"classic_ai": _setup_opts.classic_ai.selected,
		"classic_profile": _setup_opts.classic_profile.get_item_metadata(_setup_opts.classic_profile.selected),
		"cheats_enabled": (_setup_opts["cheats_enabled"] as OptionButton).selected == 0,
		"map_generator": (_setup_opts["map_generator"] as OptionButton).selected,
		"auto_reseed_allowed": (_setup_opts["auto_reseed_allowed"] as OptionButton).selected == 0,
		"fixed_positions": _setup_opts.has("fixed_positions") and (_setup_opts["fixed_positions"] as OptionButton).selected == 1,
		"ror_techs": _setup_ror_techs_chk.button_pressed if _setup_ror_techs_chk != null else true,
		"custom_techs": _setup_custom_techs_chk.button_pressed if _setup_custom_techs_chk != null else true,
		"extended_techs": (_setup_ror_techs_chk.button_pressed if _setup_ror_techs_chk != null else true) or (_setup_custom_techs_chk.button_pressed if _setup_custom_techs_chk != null else true),
	}


func _on_apply_setup_and_start() -> void:
	_read_setup_from_ui()
	_setup_panel.visible = false
	_enter_loading_screen(AppScreen.IN_GAME, 0.55, true, "KARTE WIRD GENERIERT...")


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
	close.pressed.connect(func() -> void:
		_diplo_panel.visible = false
		_sync_modal_backdrop()
	)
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
			var ally_bg := Color(0.10, 0.34, 0.62, 0.98) if _colorblind_mode else Color(0.14, 0.44, 0.20, 0.98)
			var ally_bd := Color(0.38, 0.80, 1.0, 1.0) if _colorblind_mode else Color(0.45, 0.96, 0.52, 1.0)
			var enemy_bg := Color(0.64, 0.30, 0.04, 0.98) if _colorblind_mode else Color(0.50, 0.14, 0.14, 0.98)
			var enemy_bd := Color(1.0, 0.68, 0.20, 1.0) if _colorblind_mode else Color(1.0, 0.42, 0.38, 1.0)
			var st_defs := [
				[0, "Verbündet", ally_bg, ally_bd],
				[1, "Neutral", Color(0.46, 0.34, 0.10, 0.98), Color(0.98, 0.80, 0.34, 1.0)],
				[2, "Feindlich", enemy_bg, enemy_bd],
			]
			var cur_idx := 0 if cur_st == "Ally" else (1 if cur_st == "Neutral" else 2)
			for sd in st_defs:
				var sidx: int = int(sd[0])
				var sname: String = str(sd[1])
				var active := (sidx == cur_idx)
				var sb_btn := Button.new()
				sb_btn.text = ("● " + sname) if active else sname
				sb_btn.custom_minimum_size = Vector2(90 if _is_touch_ui else 82, 42 if _is_touch_ui else 30)
				if active:
					var act_sb := UiThemeManagerScript.make_flat(sd[2], sd[3], 2, 6, 4, 4)
					sb_btn.add_theme_stylebox_override("normal", act_sb)
					sb_btn.add_theme_stylebox_override("hover", act_sb)
					sb_btn.add_theme_stylebox_override("pressed", act_sb)
					sb_btn.add_theme_stylebox_override("focus", act_sb)
					sb_btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
					sb_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
					sb_btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
				sb_btn.pressed.connect(func() -> void:
					audio_mgr.play_sfx("UiClick")
					bridge.issue_set_diplomacy(pid, sidx)
					if not bridge.is_multiplayer_active():
						bridge.step_local_sandbox()
					_force_snapshot_refresh = true
					_fetch_snapshot()
					_refresh_diplomacy_panel()
				)
				row.add_child(sb_btn)

			for res_pair in [[0, "+100N"], [1, "+100H"], [2, "+100G"]]:
				var ridx: int = int(res_pair[0])
				var tbtn := Button.new()
				tbtn.text = str(res_pair[1])
				if _is_touch_ui:
					tbtn.custom_minimum_size = Vector2(72, 42)
				tbtn.pressed.connect(func() -> void:
					bridge.issue_send_tribute(pid, ridx, 100)
					audio_mgr.play_sfx("MarketTrade")
				)
				row.add_child(tbtn)


# ---------------------------------------------------------------------------
# Modern Visual Tech Tree & Building Progression Dialog ([T]) — Theme-Aware!
# ---------------------------------------------------------------------------

func _build_tech_tree_panel() -> void:
	_tech_panel = _make_modal_panel(540.0, 315.0)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	_tech_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "Technologiebaum & Gebäude-Ketten"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", int(round(22.0 * _hud_zoom)))
	_tech_title_lbl = title
	vbox.add_child(title)

	_tech_hdr_lbl = Label.new()
	_tech_hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tech_hdr_lbl.add_theme_font_size_override("font_size", int(round(16.0 * _hud_zoom)))
	vbox.add_child(_tech_hdr_lbl)

	# 4-Age visual progression bar
	_tech_age_bar = HBoxContainer.new()
	_tech_age_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_tech_age_bar.add_theme_constant_override("separation", 8)
	vbox.add_child(_tech_age_bar)

	_tech_tabs = TabContainer.new()
	_tech_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_tech_tabs)

	# Tab 1: Gebäude-Ketten (Visual icon progression!)
	var bldg_scroll := ScrollContainer.new()
	bldg_scroll.name = "Gebäude-Ketten"
	bldg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tech_tabs.add_child(bldg_scroll)
	var bm := MarginContainer.new()
	bm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bm.add_theme_constant_override("margin_left", 10)
	bm.add_theme_constant_override("margin_right", 10)
	bm.add_theme_constant_override("margin_top", 10)
	bm.add_theme_constant_override("margin_bottom", 10)
	bldg_scroll.add_child(bm)
	_tech_bldg_vbox = VBoxContainer.new()
	_tech_bldg_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tech_bldg_vbox.add_theme_constant_override("separation", 10)
	bm.add_child(_tech_bldg_vbox)

	# Tab 2: Technologien nach Gebäude (Visual tech cards!)
	var tech_scroll := ScrollContainer.new()
	tech_scroll.name = "Technologien"
	tech_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tech_tabs.add_child(tech_scroll)
	var tm := MarginContainer.new()
	tm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tm.add_theme_constant_override("margin_left", 10)
	tm.add_theme_constant_override("margin_right", 10)
	tm.add_theme_constant_override("margin_top", 10)
	tm.add_theme_constant_override("margin_bottom", 10)
	tech_scroll.add_child(tm)
	_tech_list_vbox = VBoxContainer.new()
	_tech_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tech_list_vbox.add_theme_constant_override("separation", 12)
	tm.add_child(_tech_list_vbox)

	var close := Button.new()
	close.text = "Schließen"
	close.custom_minimum_size = Vector2(0, 48 if _is_touch_ui else 38)
	close.pressed.connect(func() -> void:
		_tech_panel.visible = false
		_sync_modal_backdrop()
	)
	vbox.add_child(close)


func _make_tech_visual_card(icon_key: String, title_txt: String, sub_txt: String, state_txt: String, card_bg: Color, card_bd: Color, title_col: Color, sub_col: Color, state_col: Color) -> PanelContainer:
	var z := _effective_hud_zoom()
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_theme_stylebox_override("panel", UiThemeManagerScript.make_flat(card_bg, card_bd, 2, int(round(8.0 * z)), int(round(6.0 * z)), 5))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(round(8.0 * z)))
	pc.add_child(h)
	var tex := _resolve_hud_icon(icon_key) if not icon_key.is_empty() else null
	if tex != null:
		var ico := TextureRect.new()
		var isz := roundf(40.0 * z)
		ico.custom_minimum_size = Vector2(isz, isz)
		ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ico.texture = tex
		h.add_child(ico)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	var tl := Label.new()
	tl.text = title_txt
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	tl.add_theme_color_override("font_color", title_col)
	v.add_child(tl)
	if not sub_txt.is_empty():
		var sl := Label.new()
		sl.text = sub_txt
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.add_theme_font_size_override("font_size", int(round(14.5 * z)))
		sl.add_theme_color_override("font_color", sub_col)
		v.add_child(sl)
	if not state_txt.is_empty():
		var st := Label.new()
		st.text = state_txt
		st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		st.add_theme_font_size_override("font_size", int(round(14.5 * z)))
		st.add_theme_color_override("font_color", state_col)
		v.add_child(st)
	return pc


func _refresh_tech_tree_panel() -> void:
	if _tech_bldg_vbox == null or _tech_list_vbox == null or _tech_age_bar == null:
		return
	for box in [_tech_age_bar, _tech_bldg_vbox, _tech_list_vbox]:
		for ch in box.get_children():
			ch.queue_free()

	var me := _local_player_dict()
	var done: Array = me.get("techs", [])
	var cur_age := str(me.get("age", "Stone"))
	var age_order := ["Stone", "Tool", "Bronze", "Iron"]
	var age_names := ["Altsteinzeit", "Jungsteinzeit", "Bronzezeit", "Eisenzeit"]
	var cur_age_idx := maxi(age_order.find(cur_age), 0)
	var orig := theme_loader.is_sandstone_hud()

	var c_title := Color(0.06, 0.03, 0.01) if orig else Color(0.97, 0.93, 0.84)
	var c_sub := Color(0.32, 0.22, 0.10) if orig else Color(0.75, 0.72, 0.64)
	var c_ok := UiThemeManagerScript.status_ok_color(orig, _colorblind_mode)
	var c_lock := Color(0.45, 0.36, 0.25) if orig else Color(0.62, 0.58, 0.52)
	var c_card_ok_bg := Color(0.96, 0.92, 0.82, 0.98) if orig else Color(0.14, 0.12, 0.09, 0.96)
	var c_card_done_bg := (Color(0.84, 0.91, 0.98, 0.98) if _colorblind_mode else Color(0.86, 0.95, 0.84, 0.98)) if orig else (Color(0.08, 0.20, 0.30, 0.96) if _colorblind_mode else Color(0.10, 0.22, 0.13, 0.96))
	var c_card_lock_bg := Color(0.84, 0.78, 0.66, 0.88) if orig else Color(0.09, 0.085, 0.075, 0.88)
	var c_bd_norm := Color(0.48, 0.34, 0.16, 0.95) if orig else Color(0.56, 0.45, 0.24, 0.90)

	var civ_name := str(me.get("civ", "Greek"))
	var full_tt := bool(_latest_snapshot.get("full_tech_tree", false))
	var rest_raw := bridge.get_civ_restrictions_json(civ_name, full_tt)
	var rest_parsed = JSON.parse_string(rest_raw) if not rest_raw.is_empty() else {}
	var locked_techs: Array = rest_parsed.get("locked_techs", []) if (rest_parsed is Dictionary) else []
	var locked_units: Array = rest_parsed.get("locked_units", []) if (rest_parsed is Dictionary) else []
	var c_civ_lock := Color(0.82, 0.42, 0.05) if _colorblind_mode else Color(0.76, 0.14, 0.14)
	var tt_mode_note := " · Alle Techs aktiv" if full_tt else (" · %d Ziv-Sperren" % (locked_techs.size() + locked_units.size()))
	var z := _effective_hud_zoom()
	if _tech_title_lbl != null:
		_tech_title_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))
	_tech_hdr_lbl.text = "Volk: %s   ·   Zeitalter: %s   ·   Erforscht: %d%s" % [civ_name, _age_label(cur_age), done.size(), tt_mode_note]
	_tech_hdr_lbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	_tech_hdr_lbl.add_theme_color_override("font_color", c_sub)

	for i in range(4):
		var reached := i <= cur_age_idx
		var is_cur := i == cur_age_idx
		var pill := PanelContainer.new()
		var pbg := c_card_done_bg if is_cur else (c_card_ok_bg if reached else c_card_lock_bg)
		var pbd := c_ok if is_cur else c_bd_norm
		pill.add_theme_stylebox_override("panel", UiThemeManagerScript.make_flat(pbg, pbd, 2 if is_cur else 1, int(round(12.0 * z)), int(round(5.0 * z)), 4))
		var pl := Label.new()
		pl.text = ("★ " + age_names[i]) if is_cur else (("✓ " + age_names[i]) if reached else age_names[i])
		pl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
		pl.add_theme_color_override("font_color", c_ok if reached else c_lock)
		pill.add_child(pl)
		_tech_age_bar.add_child(pill)
		if i < 3:
			var arr := Label.new()
			arr.text = "→"
			arr.add_theme_font_size_override("font_size", int(round(16.0 * z)))
			arr.add_theme_color_override("font_color", c_sub)
			_tech_age_bar.add_child(arr)

	var bldg_groups := [
		{
			"name": "Wirtschaft & Hafen",
			"items": [
				[2, "Kornspeicher", "bldg_granary"],
				[8, "Marktplatz", "bldg_market"],
				[9, "Weizenfeld", "bldg_farm"],
				[3, "Lagergrube", "bldg_storage_pit"],
				[16, "Hafen", "bldg_dock"],
			],
		},
		{
			"name": "Militär & Verteidigung",
			"items": [
				[4, "Kaserne", "bldg_barracks"],
				[5, "Schießanlage", "bldg_archery_range"],
				[6, "Stall", "bldg_stable"],
				[7, "Wachturm", "bldg_watch_tower"],
				[10, "Steinmauer", "bldg_stone_wall"],
			],
		},
		{
			"name": "Bronze- & Eisenzeit (Endgame)",
			"items": [
				[11, "Tempel", "bldg_temple"],
				[12, "Akademie", "bldg_academy"],
				[13, "Belagerungswerkstatt", "bldg_siege_workshop"],
				[14, "Regierungszentrum", "bldg_government_center"],
				[15, "Weltwunder", "bldg_wonder"],
			],
		},
	]
	for grp in bldg_groups:
		var gh := Label.new()
		gh.text = str(grp["name"])
		gh.add_theme_font_size_override("font_size", int(round(18.0 * z)))
		gh.add_theme_color_override("font_color", c_title)
		_tech_bldg_vbox.add_child(gh)
		var ggrid := GridContainer.new()
		ggrid.columns = 2 if _is_touch_ui else 3
		ggrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ggrid.add_theme_constant_override("h_separation", 8)
		ggrid.add_theme_constant_override("v_separation", 8)
		_tech_bldg_vbox.add_child(ggrid)
		for it in grp["items"]:
			var bidx: int = int(it[0])
			var raw := bridge.get_building_status_json(bidx)
			var st = JSON.parse_string(raw) if not raw.is_empty() else {}
			var locked := not bool(st.get("can_build", false))
			var card := _make_tech_visual_card(
				str(it[2]),
				str(it[1]),
				str(st.get("required_age", "")) + " · " + _cost_text(st.get("cost", {}), false, true),
				str(st.get("reason", "")) if locked else "✓ Baubar",
				c_card_lock_bg if locked else c_card_ok_bg,
				c_bd_norm if locked else c_ok,
				c_lock if locked else c_title,
				c_sub,
				c_lock if locked else c_ok,
			)
			ggrid.add_child(card)

	var ror_on := bool(_latest_snapshot.get("ror_techs", true))
	var custom_on := bool(_latest_snapshot.get("custom_techs", true))
	var tech_groups := {}
	for row in _production_rows(-1):
		if bool(row.get("removed", false)):
			continue
		if row.has("tech") and row.tech != null:
			if bool(row.get("ror", false)) and not ror_on:
				continue
			if bool(row.get("custom", false)) and not custom_on:
				continue
			if not bool(row.get("original", true)) and not bool(row.get("ror", false)) and not bool(row.get("custom", false)) and not (ror_on or custom_on):
				continue
		var group := str(row.building)
		if not tech_groups.has(group):
			tech_groups[group] = []
		tech_groups[group].append(row)
	if not locked_units.is_empty():
		var uh := Label.new()
		uh.text = "Gesperrte Einheiten für %s" % civ_name
		uh.add_theme_font_size_override("font_size", int(round(18.0 * z)))
		uh.add_theme_color_override("font_color", c_civ_lock)
		_tech_bldg_vbox.add_child(uh)
		var ulbl := Label.new()
		var u_names: PackedStringArray = PackedStringArray()
		for lu in locked_units:
			u_names.append("✕ " + str(lu))
		ulbl.text = "   ".join(u_names)
		ulbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ulbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
		ulbl.add_theme_color_override("font_color", c_civ_lock)
		_tech_bldg_vbox.add_child(ulbl)

	for tgrp in tech_groups:
		var th := Label.new()
		th.text = _building_german_name(str(tgrp))
		th.add_theme_font_size_override("font_size", int(round(18.0 * z)))
		th.add_theme_color_override("font_color", c_title)
		_tech_list_vbox.add_child(th)
		var tgrid := GridContainer.new()
		tgrid.columns = 2 if _is_touch_ui else 3
		tgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tgrid.add_theme_constant_override("h_separation", 8)
		tgrid.add_theme_constant_override("v_separation", 8)
		_tech_list_vbox.add_child(tgrid)
		for row in tech_groups[tgrp]:
			var ready: bool = row.status == "Ready"
			var finished: bool = row.status == "Done"
			var blocked: bool = row.status in ["Unavailable", "Unaffordable"]
			var accent := c_ok if ready or finished else (c_civ_lock if blocked else c_lock)
			var details := "%s · %s s" % [_cost_text(row.cost, false, true), str(row.seconds).trim_suffix(".0")]
			var extra := _production_detail(row)
			if not extra.is_empty():
				details += "\n" + extra
			var card := _make_tech_visual_card(_production_icon(row), str(row.name), details,
				_production_status(row), c_card_done_bg if finished else (c_card_ok_bg if ready else c_card_lock_bg),
				accent, c_title, c_sub, accent)
			tgrid.add_child(card)


# --- Top Bar & Multiplayer Callbacks ---

func _on_idle_pressed() -> void:
	_select_next_idle_villager()


func _on_speed_pressed() -> void:
	_speed_idx = (_speed_idx + 1) % 3
	_update_speed_button_label()


func _is_match_ended() -> bool:
	if _latest_snapshot.is_empty():
		return false
	if bool(_latest_snapshot.get("finished", false)):
		return true
	var lp := _local_player_dict()
	return not lp.is_empty() and bool(lp.get("defeated", false))


func _on_pause_pressed() -> void:
	if bridge.is_replay_active():
		_replay_paused = not _replay_paused
		_update_replay_bar()
		return
	if _is_match_ended():
		_paused = false
		_sync_pause_ui()
		_open_summary_panel()
		return
	_paused = not _paused
	_sync_pause_ui()
	_update_mouse_confinement()


func _sync_pause_ui() -> void:
	var ended := _is_match_ended()
	if ended:
		_paused = false
	if pause_btn != null:
		pause_btn.visible = (_app_screen == AppScreen.IN_GAME and not ended)
		pause_btn.text = "▶" if _paused else "||"
		pause_btn.tooltip_text = "Spiel fortsetzen" if _paused else "Spiel pausieren"
		if _paused:
			pause_btn.add_theme_stylebox_override("normal", _make_button_style(Color(0.68, 0.44, 0.08, 0.98), Color(1.0, 0.86, 0.34, 1.0), 2, 10, 4))
			pause_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.88))
		else:
			_apply_hud_theme_styling()
	if speed_btn != null:
		speed_btn.visible = (_app_screen == AppScreen.IN_GAME and not ended)
	if _pause_overlay_panel != null:
		_pause_overlay_panel.visible = (_app_screen == AppScreen.IN_GAME and _paused and not ended and not _any_modal_open())
	if _pause_overlay_lbl != null:
		_pause_overlay_lbl.text = "SPIEL PAUSIERT"


func _build_postgame_bar() -> void:
	_postgame_bar = PanelContainer.new()
	_postgame_bar.visible = false
	_postgame_bar.anchor_left = 0.5
	_postgame_bar.anchor_right = 0.5
	_postgame_bar.anchor_top = 0.0
	_postgame_bar.anchor_bottom = 0.0
	_postgame_bar.offset_left = -350.0
	_postgame_bar.offset_right = 350.0
	_postgame_bar.offset_top = 58.0
	_postgame_bar.offset_bottom = 104.0
	canvas_layer.add_child(_postgame_bar)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	m.add_theme_constant_override("margin_right", 14)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	_postgame_bar.add_child(m)

	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 10)
	m.add_child(h)

	_postgame_lbl = Label.new()
	_postgame_lbl.text = "GEFECHT BEENDET — Kartenansicht"
	_postgame_lbl.add_theme_font_size_override("font_size", 15)
	h.add_child(_postgame_lbl)

	var b_stats := Button.new()
	b_stats.text = "Statistik"
	b_stats.pressed.connect(func() -> void: _open_summary_panel())
	h.add_child(b_stats)

	var b_new := Button.new()
	b_new.text = "Neues Gefecht"
	b_new.pressed.connect(func() -> void:
		_close_all_modals()
		_setup_panel.visible = true
		_sync_modal_backdrop()
	)
	h.add_child(b_new)

	var b_menu := Button.new()
	b_menu.text = "Hauptmenü"
	b_menu.pressed.connect(func() -> void:
		_close_all_modals()
		if bridge.is_multiplayer_active():
			bridge.return_to_lobby()
		_set_app_screen(AppScreen.MAIN_MENU)
	)
	h.add_child(b_menu)


func _sync_postgame_ui() -> void:
	var ended := (_app_screen == AppScreen.IN_GAME and _is_match_ended())
	if _postgame_bar != null:
		_postgame_bar.visible = ended and not _any_modal_open()
		if ended and _postgame_lbl != null:
			var lp := _local_player_dict()
			var won := bool(_latest_snapshot.get("finished", false)) and not lp.is_empty() and (int(_latest_snapshot.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
			_postgame_lbl.text = "★ SIEG — Kartenansicht" if won else "NIEDERLAGE — Kartenansicht"
	if pause_btn != null and _app_screen == AppScreen.IN_GAME:
		pause_btn.visible = not ended
	if speed_btn != null and _app_screen == AppScreen.IN_GAME:
		speed_btn.visible = not ended


func _build_pause_overlay() -> void:
	_pause_overlay_panel = PanelContainer.new()
	_pause_overlay_panel.visible = false
	_pause_overlay_panel.anchor_left = 0.5
	_pause_overlay_panel.anchor_right = 0.5
	_pause_overlay_panel.anchor_top = 0.5
	_pause_overlay_panel.anchor_bottom = 0.5
	_pause_overlay_panel.offset_left = -220.0
	_pause_overlay_panel.offset_right = 220.0
	_pause_overlay_panel.offset_top = -82.0
	_pause_overlay_panel.offset_bottom = 82.0
	canvas_layer.add_child(_pause_overlay_panel)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	_pause_overlay_panel.add_child(m)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)

	_pause_overlay_lbl = Label.new()
	_pause_overlay_lbl.text = "SPIEL PAUSIERT"
	_pause_overlay_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_overlay_lbl.add_theme_font_size_override("font_size", 24)
	v.add_child(_pause_overlay_lbl)

	var resume_btn := Button.new()
	resume_btn.text = "▶  Fortsetzen"
	resume_btn.custom_minimum_size = Vector2(210, 44 if _is_touch_ui else 40)
	resume_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	resume_btn.pressed.connect(func() -> void:
		_paused = false
		_sync_pause_ui()
		_update_mouse_confinement()
	)
	v.add_child(resume_btn)


func _on_tech_tree_pressed() -> void:
	var opening := not _tech_panel.visible
	_close_all_modals()
	_tech_panel.visible = opening
	if opening:
		_refresh_tech_tree_panel()
	_sync_modal_backdrop()


func _on_diplomacy_pressed() -> void:
	var opening := not _diplo_panel.visible
	_close_all_modals()
	_diplo_panel.visible = opening
	if opening:
		_diplo_refresh_accum = 0.0
		_refresh_diplomacy_panel()
	_sync_modal_backdrop()


func _on_theme_pressed() -> void:
	theme_loader.toggle_theme()
	_sync_theme_everywhere()
	_save_encrypted_settings()
	audio_mgr.play_sfx("UiClick")


func _sync_theme_everywhere() -> void:
	ui_theme_provider.sync_from(theme_loader, _colorblind_mode)
	var lbl := theme_loader.theme_display_label()
	theme_btn.text = _compact_theme_btn_label()
	if _mobile_theme_btn != null:
		_mobile_theme_btn.text = lbl
	if _menu_theme_btn != null:
		_menu_theme_btn.text = _compact_theme_btn_label()
	if _menu_intro_btn != null:
		_menu_intro_btn.visible = _has_intro_video()
		_menu_intro_btn.text = "▶ Intro"
	if _menu_badge_lbl != null:
		var src_hint := ""
		if theme_loader.is_original():
			src_hint = " [Extern]" if theme_loader.original_assets_is_external else ""
		_menu_badge_lbl.text = "Paket: %s%s" % [lbl.replace("Theme: ", ""), src_hint]
	if _settings_byoa_lbl != null:
		if theme_loader.has_original_assets:
			_settings_byoa_lbl.text = "Original-1997-Assets: %s" % theme_loader.original_assets_source_label()
			ui_theme_provider.bind_label(_settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
		else:
			_settings_byoa_lbl.text = "Original-1997-Assets nicht installiert — nutze '1997-Assets importieren'."
			ui_theme_provider.bind_label(_settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
	var themes := theme_loader.available_themes()
	var idx := themes.find(theme_loader.active_theme)
	if _settings_theme_opt != null and idx >= 0:
		_settings_theme_opt.selected = idx
	if _theme_quick_gfx_opt != null and idx >= 0:
		_theme_quick_gfx_opt.selected = idx
	if _theme_quick_sfx_opt != null:
		var sidx := 0
		for i in range(SFX_MODES.size()):
			if str(SFX_MODES[i]["key"]) == audio_mgr.sfx_theme:
				sidx = i
				break
		_theme_quick_sfx_opt.selected = sidx
	if _settings_sfx_opt != null:
		var sidx2 := 0
		for i in range(SFX_MODES.size()):
			if str(SFX_MODES[i]["key"]) == audio_mgr.sfx_theme:
				sidx2 = i
				break
		_settings_sfx_opt.selected = sidx2
	if _theme_quick_music_opt != null:
		var midx := 0
		for i in range(MUSIC_MODES.size()):
			if str(MUSIC_MODES[i]["key"]) == audio_mgr.music_theme:
				midx = i
				break
		_theme_quick_music_opt.selected = midx
	if _settings_music_opt != null:
		var midx2 := 0
		for i in range(MUSIC_MODES.size()):
			if str(MUSIC_MODES[i]["key"]) == audio_mgr.music_theme:
				midx2 = i
				break
		_settings_music_opt.selected = midx2
	if _settings_pl_1997_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_pl_1997_btn, bool(audio_mgr.music_playlist_sources.get("original_1997", true)))
	if _settings_pl_pixel_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_pl_pixel_btn, bool(audio_mgr.music_playlist_sources.get("pixel_classic", true)))
	if _settings_pl_0ad_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_pl_0ad_btn, bool(audio_mgr.music_playlist_sources.get("0ad_ancient", true)))
	if _settings_pl_shuffle_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_pl_shuffle_btn, audio_mgr.music_shuffle)
	if _settings_colorblind_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_colorblind_btn, _colorblind_mode)
	var hud_idx := 0 if theme_loader.hud_style == "auto" else (1 if theme_loader.hud_style == "original_1997" else 2)
	if _theme_quick_hud_opt != null:
		_theme_quick_hud_opt.selected = hud_idx
	if _settings_hud_opt != null:
		_settings_hud_opt.selected = hud_idx
	_refresh_track_labels()
	if renderer != null:
		renderer.colorblind_mode = _colorblind_mode
		renderer.invalidate_chunks()
	if minimap != null:
		minimap.is_original_theme = theme_loader.is_sandstone_hud()
		minimap.queue_redraw()
	_apply_hud_theme_styling()
	_apply_unified_ui_theme()
	_apply_hud_zoom()
	if is_instance_valid(_scenario_editor):
		_scenario_editor.set_ui_theme(theme_loader.is_sandstone_hud())
	_apply_custom_cursors()
	_rebuild_action_panel(true)
	_refresh_menu_backdrops()
	_sync_music_play_icons()
	if _tech_panel != null and _tech_panel.visible:
		_refresh_tech_tree_panel()
	if _summary_panel != null and _summary_panel.visible:
		_refresh_summary_panel()


func _refresh_track_labels() -> void:
	var tlabel := audio_mgr.current_track_label()
	if _theme_quick_track_lbl != null:
		_theme_quick_track_lbl.text = "♪ " + tlabel
	if _settings_track_lbl != null:
		_settings_track_lbl.text = "♪ " + tlabel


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
	if _theme_quick_play_btn != null:
		_theme_quick_play_btn.text = "||" if on else "▶"
	if _settings_play_btn != null:
		_settings_play_btn.text = "||" if on else "▶"


func _on_new_skirmish_pressed() -> void:
	var opening := not _setup_panel.visible
	_close_all_modals()
	_setup_panel.visible = opening
	_sync_modal_backdrop()


func _load_mp_prefs() -> Dictionary:
	if FileAccess.file_exists(CREDS_ENC_PATH):
		var f := FileAccess.open_encrypted_with_pass(CREDS_ENC_PATH, FileAccess.READ, ENC_KEY)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				return parsed
	const PREFS_PATH := "user://mp_prefs.json"
	if FileAccess.file_exists(PREFS_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PREFS_PATH))
		if parsed is Dictionary:
			return parsed
	return {}


func _save_mp_prefs() -> void:
	var remember := (_mp_remember_chk == null) or _mp_remember_chk.button_pressed
	var data := {
		"server_url": server_input.text.strip_edges(),
		"username": user_input.text.strip_edges(),
		"password": pass_input.text if remember else "",
		"remember": remember,
	}
	var f := FileAccess.open_encrypted_with_pass(CREDS_ENC_PATH, FileAccess.WRITE, ENC_KEY)
	if f != null:
		f.store_string(JSON.stringify(data))


func _build_multiplayer_panel() -> void:
	var prefs := _load_mp_prefs()
	var default_url := str(prefs.get("server_url", server_input.text if server_input != null else "ws://192.168.178.11:7777/ws"))
	if default_url.is_empty():
		default_url = "ws://192.168.178.11:7777/ws"
	var default_user := str(prefs.get("username", ""))

	# Replace legacy bare scene children with our clean 3-step Multiplayer UI
	for ch in mp_panel.get_children():
		mp_panel.remove_child(ch)
		ch.queue_free()

	mp_panel.anchor_left = 0.5
	mp_panel.anchor_top = 0.5
	mp_panel.anchor_right = 0.5
	mp_panel.anchor_bottom = 0.5
	mp_panel.offset_left = -335.0
	mp_panel.offset_top = -275.0
	mp_panel.offset_right = 335.0
	mp_panel.offset_bottom = 275.0
	mp_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.09, 0.08, 0.07, 0.97), Color(0.86, 0.70, 0.34, 1.0), 2, 10))

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 14)
	m.add_theme_constant_override("margin_bottom", 14)
	mp_panel.add_child(m)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	m.add_child(root)

	# Header Row: Title + Live Status Pill
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	root.add_child(hdr)

	var title := Label.new()
	title.text = "⚔  Multiplayer-Lobby"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", int(round(20.0 * _hud_zoom)))
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	_mp_title_lbl = title
	hdr.add_child(title)

	_mp_pill_lbl = Label.new()
	_mp_pill_lbl.text = "● Nicht verbunden"
	ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_DANGER)
	hdr.add_child(_mp_pill_lbl)

	root.add_child(HSeparator.new())

	# Scroll area so everything fits cleanly even on smaller screens / Android
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)

	# =========================================================================
	# STEP 1: SERVER & ANMELDUNG (1-Klick Verbinden + Login / Registrieren)
	# =========================================================================
	_mp_auth_view = VBoxContainer.new()
	_mp_auth_view.add_theme_constant_override("separation", 10)
	body.add_child(_mp_auth_view)

	var step1_hdr := Label.new()
	step1_hdr.text = "Schritt 1: Mit Server verbinden & anmelden"
	ui_theme_provider.bind_label(step1_hdr, UiThemeProviderScript.ROLE_TEXT_SUBHEADING)
	_mp_auth_view.add_child(step1_hdr)

	var auth_grid := GridContainer.new()
	auth_grid.columns = 2
	auth_grid.add_theme_constant_override("h_separation", 12)
	auth_grid.add_theme_constant_override("v_separation", 8)
	_mp_auth_view.add_child(auth_grid)

	var lbl_srv := Label.new()
	lbl_srv.text = "Server-Adresse:"
	auth_grid.add_child(lbl_srv)
	server_input = LineEdit.new()
	server_input.text = default_url
	server_input.placeholder_text = "ws://<server-ip>:7777/ws"
	server_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_grid.add_child(server_input)

	var lbl_usr := Label.new()
	lbl_usr.text = "Spielername:"
	auth_grid.add_child(lbl_usr)
	user_input = LineEdit.new()
	user_input.text = default_user
	user_input.placeholder_text = "Dein Name (mind. 3 Zeichen)"
	user_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_grid.add_child(user_input)

	var lbl_pwd := Label.new()
	lbl_pwd.text = "Passwort:"
	auth_grid.add_child(lbl_pwd)
	pass_input = LineEdit.new()
	pass_input.placeholder_text = "Passwort (mind. 6 Zeichen)"
	pass_input.text = str(prefs.get("password", ""))
	pass_input.secret = true
	pass_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pass_input.text_submitted.connect(func(_t: String) -> void: _on_login_pressed())
	auth_grid.add_child(pass_input)

	_mp_remember_chk = UiThemeManagerScript.create_toggle_button(
		"Zugangsdaten verschlüsselt merken",
		bool(prefs.get("remember", true)),
		Callable(),
		"Speichert Server, Spielername und Passwort lokal verschlüsselt"
	)
	_mp_auth_view.add_child(_mp_remember_chk)

	var auth_btns := HBoxContainer.new()
	auth_btns.add_theme_constant_override("separation", 10)
	_mp_auth_view.add_child(auth_btns)

	var login_btn := Button.new()
	login_btn.text = "▶  Verbinden & Einloggen"
	login_btn.custom_minimum_size = Vector2(0, 40)
	login_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	login_btn.pressed.connect(_on_login_pressed)
	auth_btns.add_child(login_btn)

	var reg_btn := Button.new()
	reg_btn.text = "+  Neu registrieren & Verbinden"
	reg_btn.custom_minimum_size = Vector2(0, 40)
	reg_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reg_btn.pressed.connect(_on_register_pressed)
	auth_btns.add_child(reg_btn)

	var auth_tip := Label.new()
	auth_tip.text = "Tipp: Beim ersten Mal 'Neu registrieren & Verbinden' wählen — Name & Server werden automatisch gemerkt. Danach seht ihr eure offenen Lobbys live in Echtzeit!"
	auth_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(auth_tip, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	_mp_auth_view.add_child(auth_tip)

	# =========================================================================
	# STEP 2: OFFENE LOBBYS & NEUE LOBBY ERSTELLEN (Browser)
	# =========================================================================
	_mp_browser_view = VBoxContainer.new()
	_mp_browser_view.visible = false
	_mp_browser_view.add_theme_constant_override("separation", 8)
	body.add_child(_mp_browser_view)

	var acct_row := HBoxContainer.new()
	acct_row.add_theme_constant_override("separation", 8)
	_mp_browser_view.add_child(acct_row)

	_mp_account_lbl = Label.new()
	_mp_account_lbl.text = "Angemeldet als: -"
	_mp_account_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui_theme_provider.bind_label(_mp_account_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	acct_row.add_child(_mp_account_lbl)

	var hist_btn := Button.new()
	hist_btn.text = "📊 Verlauf"
	hist_btn.pressed.connect(func() -> void: _open_history_panel())
	acct_row.add_child(hist_btn)

	var pwd_btn := Button.new()
	pwd_btn.text = "Passwort"
	pwd_btn.pressed.connect(func() -> void: _open_password_panel(false))
	acct_row.add_child(pwd_btn)

	var logout_btn := Button.new()
	logout_btn.text = "Abmelden"
	logout_btn.pressed.connect(_on_mp_disconnect_pressed)
	acct_row.add_child(logout_btn)

	var list_hdr := HBoxContainer.new()
	_mp_browser_view.add_child(list_hdr)

	var list_lbl := Label.new()
	list_lbl.text = "Offene Lobbys (aktualisiert automatisch live):"
	list_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui_theme_provider.bind_label(list_lbl, UiThemeProviderScript.ROLE_TEXT_SUBHEADING)
	list_hdr.add_child(list_lbl)

	lobby_list = ItemList.new()
	lobby_list.custom_minimum_size = Vector2(0, 115)
	lobby_list.item_activated.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _known_lobbies.size():
			_join_lobby_by_index(idx)
	)
	_mp_browser_view.add_child(lobby_list)

	_mp_empty_lobbies_lbl = Label.new()
	_mp_empty_lobbies_lbl.text = "Aktuell keine offenen Lobbys — erstelle unten eine neue Lobby."
	_mp_empty_lobbies_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(_mp_empty_lobbies_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	_mp_browser_view.add_child(_mp_empty_lobbies_lbl)

	_mp_join_btn = Button.new()
	_mp_join_btn.text = "➡  Ausgewählter Lobby beitreten (oder Doppelklick)"
	_mp_join_btn.custom_minimum_size = Vector2(0, 38)
	_mp_join_btn.pressed.connect(_on_join_lobby_pressed)
	_mp_browser_view.add_child(_mp_join_btn)

	_mp_browser_view.add_child(HSeparator.new())

	var cr_lbl := Label.new()
	cr_lbl.text = "+ Neue Lobby erstellen:"
	ui_theme_provider.bind_label(cr_lbl, UiThemeProviderScript.ROLE_TEXT_SUBHEADING)
	_mp_browser_view.add_child(cr_lbl)

	var cr_grid := GridContainer.new()
	cr_grid.columns = 4
	cr_grid.add_theme_constant_override("h_separation", 8)
	cr_grid.add_theme_constant_override("v_separation", 6)
	_mp_browser_view.add_child(cr_grid)

	var add_cr_lbl := func(t: String) -> void:
		var l := Label.new()
		l.text = t
		cr_grid.add_child(l)

	add_cr_lbl.call("Name:")
	_mp_create_name_input = LineEdit.new()
	_mp_create_name_input.placeholder_text = "Auto: Gefecht von ..."
	_mp_create_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_name_input)

	add_cr_lbl.call("Plätze:")
	_mp_create_players_opt = OptionButton.new()
	for pc in [2, 3, 4, 6, 8]:
		_mp_create_players_opt.add_item("%d Spieler" % pc, pc)
	_mp_create_players_opt.selected = 2  # 4 Spieler
	_mp_create_players_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_players_opt)

	add_cr_lbl.call("Größe:")
	_mp_create_size_opt = OptionButton.new()
	for s in ["Winzig (72)", "Klein (96)", "Mittel (120)", "Groß (144)", "Riesig (200)", "Gigantisch (240)", "XL Arena (256)"]:
		_mp_create_size_opt.add_item(s)
	_mp_create_size_opt.selected = 1
	_mp_create_size_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_size_opt)

	add_cr_lbl.call("Karte:")
	_mp_create_type_opt = OptionButton.new()
	for mt in ["Hochland", "Binnenland", "Küste", "Kontinental", "Mittelmeer", "Inseln", "Flüsse", "Hügelland", "Engpass"]:
		_mp_create_type_opt.add_item(mt)
	_mp_create_type_opt.selected = 1  # Binnenland
	_mp_create_type_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_type_opt)

	add_cr_lbl.call("Weltgen:")
	_mp_create_gen_opt = OptionButton.new()
	_mp_create_gen_opt.add_item("Original AoE (1997)")
	_mp_create_gen_opt.add_item("Modern (Multi-Noise)")
	_mp_create_gen_opt.selected = 0
	_mp_create_gen_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_gen_opt)

	add_cr_lbl.call("KI-Stärke:")
	_mp_create_ai_diff_opt = OptionButton.new()
	for d in ["Sehr Leicht", "Leicht", "Mittel", "Schwer", "Sehr Schwer"]:
		_mp_create_ai_diff_opt.add_item(d)
	_mp_create_ai_diff_opt.selected = 1
	_mp_create_ai_diff_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_ai_diff_opt)

	add_cr_lbl.call("Zeitalter:")
	_mp_create_age_opt = OptionButton.new()
	for a_lbl in ["Altsteinzeit", "Jungsteinzeit", "Bronzezeit", "Eisenzeit", "Nach-Eisenzeit", "Nomade"]:
		_mp_create_age_opt.add_item(a_lbl)
	_mp_create_age_opt.selected = 0
	_mp_create_age_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_age_opt)

	add_cr_lbl.call("Rohstoffe:")
	_mp_create_res_opt = OptionButton.new()
	for r_lbl in ["Standard", "Mittel", "Hoch", "Deathmatch", "Nomaden (400H)"]:
		_mp_create_res_opt.add_item(r_lbl)
	_mp_create_res_opt.selected = 0
	_mp_create_res_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_res_opt)

	add_cr_lbl.call("Sieg:")
	_mp_create_victory_opt = OptionButton.new()
	for v_lbl in ["Standard", "Eroberung", "Punkte (4000)", "Zeitlimit"]:
		_mp_create_victory_opt.add_item(v_lbl)
	_mp_create_victory_opt.selected = 0
	_mp_create_victory_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_victory_opt)

	add_cr_lbl.call("Aufdecken:")
	_mp_create_reveal_opt = OptionButton.new()
	for rv_lbl in ["Normal", "Erkundet", "Alles sichtbar"]:
		_mp_create_reveal_opt.add_item(rv_lbl)
	_mp_create_reveal_opt.selected = 0
	_mp_create_reveal_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_reveal_opt)

	add_cr_lbl.call("Tempo:")
	_mp_create_speed_opt = OptionButton.new()
	for sp_lbl in ["Langsam (1.0x)", "Normal (1.5x)", "Schnell (2.0x)"]:
		_mp_create_speed_opt.add_item(sp_lbl)
	_mp_create_speed_opt.selected = 1
	_mp_create_speed_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_speed_opt)

	add_cr_lbl.call("Bev.-Limit:")
	_mp_create_pop_opt = OptionButton.new()
	for pl in [25, 50, 75, 100, 150, 200]:
		_mp_create_pop_opt.add_item("%d" % pl, pl)
	_mp_create_pop_opt.selected = 2
	_mp_create_pop_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_pop_opt)

	add_cr_lbl.call("Seed:")
	_mp_create_seed_input = LineEdit.new()
	_mp_create_seed_input.placeholder_text = "0 = Zufall"
	_mp_create_seed_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_seed_input)

	var chk_row := HBoxContainer.new()
	chk_row.add_theme_constant_override("separation", 8)
	_mp_browser_view.add_child(chk_row)

	_mp_create_fill_ai_chk = UiThemeManagerScript.create_toggle_button(
		"Mit KI",
		false,
		Callable(),
		"Füllt freie Plätze beim Start mit KI-Gegnern (z.B. 2v2 Koop gegen KI!)"
	)
	_mp_create_fill_ai_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_fill_ai_chk)

	_mp_create_autofarm_chk = UiThemeManagerScript.create_toggle_button("Auto-Feld", true)
	_mp_create_autofarm_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_autofarm_chk)

	_mp_create_cheats_chk = UiThemeManagerScript.create_toggle_button("Cheats", true)
	_mp_create_cheats_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_cheats_chk)

	_mp_create_fixed_pos_chk = UiThemeManagerScript.create_toggle_button("Feste Pos.", false, Callable(), "Feste Startpositionen (Slot-Reihenfolge statt zufällige Verteilung)")
	_mp_create_fixed_pos_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_fixed_pos_chk)

	_mp_create_full_tech_chk = UiThemeManagerScript.create_toggle_button("Alle Techs", false, Callable(), "Vollständiger Technologiebaum für alle Völker")
	_mp_create_full_tech_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_full_tech_chk)

	_mp_create_ror_chk = UiThemeManagerScript.create_toggle_button("RoR", true, Callable(), "Rise of Rome Erweiterungs-Völker & -Technologien aktivieren (Römer, Karthager, Palmyrer, Makedonier)")
	_mp_create_ror_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_ror_chk)

	_mp_create_custom_chk = UiThemeManagerScript.create_toggle_button("Eigene", true, Callable(), "Eigene Remake-Erweiterungen aktivieren")
	_mp_create_custom_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_custom_chk)

	var create_btn := Button.new()
	create_btn.text = "+  Neue Lobby erstellen"
	create_btn.custom_minimum_size = Vector2(0, 38)
	create_btn.pressed.connect(_on_create_lobby_pressed)
	_mp_browser_view.add_child(create_btn)

	# =========================================================================
	# STEP 3: LOBBY-WARTERAUM (Spielerliste, Volk/Farbe/Team, Bereit & Start)
	# =========================================================================
	_mp_room_view = VBoxContainer.new()
	_mp_room_view.visible = false
	_mp_room_view.add_theme_constant_override("separation", 10)
	body.add_child(_mp_room_view)

	_mp_room_title_lbl = Label.new()
	_mp_room_title_lbl.text = "★  Lobby-Warteraum"
	_mp_room_title_lbl.add_theme_font_size_override("font_size", int(round(18.0 * _hud_zoom)))
	ui_theme_provider.bind_label(_mp_room_title_lbl, UiThemeProviderScript.ROLE_TEXT_HEADING)
	_mp_room_view.add_child(_mp_room_title_lbl)

	_mp_room_info_lbl = Label.new()
	_mp_room_info_lbl.text = ""
	_mp_room_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(_mp_room_info_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	_mp_room_view.add_child(_mp_room_info_lbl)

	_mp_slots_frame = PanelContainer.new()
	_mp_room_view.add_child(_mp_slots_frame)

	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 10)
	sm.add_theme_constant_override("margin_right", 10)
	sm.add_theme_constant_override("margin_top", 8)
	sm.add_theme_constant_override("margin_bottom", 8)
	_mp_slots_frame.add_child(sm)

	_mp_room_slots_box = VBoxContainer.new()
	_mp_room_slots_box.add_theme_constant_override("separation", 5)
	sm.add_child(_mp_room_slots_box)

	var my_row := HBoxContainer.new()
	my_row.add_theme_constant_override("separation", 8)
	_mp_room_view.add_child(my_row)

	var my_lbl := Label.new()
	my_lbl.text = "Dein Platz:"
	my_row.add_child(my_lbl)

	_mp_room_civ_opt = OptionButton.new()
	_mp_room_civ_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_populate_civ_option(_mp_room_civ_opt, true, false)
	_mp_room_civ_opt.item_selected.connect(func(_i: int) -> void: _send_my_lobby_slot_update())
	my_row.add_child(_mp_room_civ_opt)

	_mp_room_color_opt = OptionButton.new()
	for cn in ["Blau", "Rot", "Gelb", "Braun", "Orange", "Grün", "Grau", "Türkis"]:
		_mp_room_color_opt.add_item(cn)
	_mp_room_color_opt.item_selected.connect(func(_i: int) -> void: _send_my_lobby_slot_update())
	my_row.add_child(_mp_room_color_opt)

	_mp_room_team_opt = OptionButton.new()
	for t in range(1, 9):
		_mp_room_team_opt.add_item("Team %d" % t, t)
	_mp_room_team_opt.item_selected.connect(func(_i: int) -> void: _send_my_lobby_slot_update())
	my_row.add_child(_mp_room_team_opt)

	# Host-only Per-Slot KI-Bot Bar
	_mp_bot_bar = HBoxContainer.new()
	_mp_bot_bar.add_theme_constant_override("separation", 6)
	_mp_room_view.add_child(_mp_bot_bar)

	var bot_lbl := Label.new()
	bot_lbl.text = "KI-Bot:"
	_mp_bot_bar.add_child(bot_lbl)

	_mp_bot_diff_opt = OptionButton.new()
	for bd in ["Sehr Leicht", "Leicht", "Mittel", "Schwer", "Sehr Schwer"]:
		_mp_bot_diff_opt.add_item(bd)
	_mp_bot_diff_opt.selected = 1
	_mp_bot_bar.add_child(_mp_bot_diff_opt)

	_mp_bot_civ_opt = OptionButton.new()
	_populate_civ_option(_mp_bot_civ_opt, true, true)
	_mp_bot_civ_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mp_bot_bar.add_child(_mp_bot_civ_opt)

	_mp_bot_team_opt = OptionButton.new()
	for bt in range(1, 9):
		_mp_bot_team_opt.add_item("T%d" % bt, bt)
	_mp_bot_team_opt.selected = 1
	_mp_bot_bar.add_child(_mp_bot_team_opt)

	var add_bot_btn := Button.new()
	add_bot_btn.text = "+ KI-Bot"
	add_bot_btn.pressed.connect(func() -> void:
		var civ_arg := _mp_bot_civ_opt.get_selected_id() if _mp_bot_civ_opt.selected >= 0 else -1
		bridge.add_lobby_bot(_mp_bot_diff_opt.selected, civ_arg, _mp_bot_team_opt.selected + 1)
	)
	_mp_bot_bar.add_child(add_bot_btn)

	_mp_room_hint_lbl = Label.new()
	_mp_room_hint_lbl.text = ""
	_mp_room_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mp_room_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_theme_provider.bind_label(_mp_room_hint_lbl, UiThemeProviderScript.ROLE_TEXT_ACCENT)
	_mp_room_view.add_child(_mp_room_hint_lbl)

	var room_btns := HBoxContainer.new()
	room_btns.add_theme_constant_override("separation", 10)
	_mp_room_view.add_child(room_btns)

	var leave_btn := Button.new()
	leave_btn.text = "← Lobby verlassen"
	leave_btn.custom_minimum_size = Vector2(0, 42)
	leave_btn.pressed.connect(_on_leave_lobby_pressed)
	room_btns.add_child(leave_btn)

	_mp_room_ready_btn = Button.new()
	_mp_room_ready_btn.text = "✓  Ich bin bereit!"
	_mp_room_ready_btn.custom_minimum_size = Vector2(0, 42)
	_mp_room_ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mp_room_ready_btn.pressed.connect(_on_toggle_ready_pressed)
	room_btns.add_child(_mp_room_ready_btn)

	_mp_room_start_btn = Button.new()
	_mp_room_start_btn.text = "▶  Match jetzt starten"
	_mp_room_start_btn.custom_minimum_size = Vector2(0, 42)
	_mp_room_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mp_room_start_btn.pressed.connect(_on_start_match_pressed)
	room_btns.add_child(_mp_room_start_btn)

	# Bottom Status + Close
	root.add_child(HSeparator.new())
	var bot := HBoxContainer.new()
	bot.add_theme_constant_override("separation", 10)
	root.add_child(bot)

	status_label = Label.new()
	status_label.text = "Bereit zum Verbinden."
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(status_label, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	bot.add_child(status_label)

	var close_btn := Button.new()
	close_btn.text = "Schließen"
	close_btn.pressed.connect(_on_toggle_mp_pressed)
	bot.add_child(close_btn)

	_refresh_mp_view_visibility()


func _refresh_mp_view_visibility() -> void:
	if _mp_auth_view == null:
		return
	var logged_in := (_mp_connected and _mp_local_user_id >= 0)
	_mp_auth_view.visible = not logged_in
	_mp_browser_view.visible = logged_in and not _mp_in_lobby
	_mp_room_view.visible = logged_in and _mp_in_lobby
	if _mp_pill_lbl != null:
		if not _mp_connected:
			_mp_pill_lbl.text = "● Nicht verbunden"
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_DANGER)
		elif _mp_local_user_id < 0:
			_mp_pill_lbl.text = "● Verbunden (Anmelden...)"
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
		elif _mp_in_lobby:
			_mp_pill_lbl.text = "● In Lobby (%s)" % _mp_local_username
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
		else:
			_mp_pill_lbl.text = "● Online: %s" % _mp_local_username
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	if _mp_account_lbl != null and logged_in:
		_mp_account_lbl.text = "Angemeldet als: %s %s" % [_mp_local_username, _mp_local_stats]


func _begin_mp_auth(mode: String) -> void:
	var url := server_input.text.strip_edges()
	var uname := user_input.text.strip_edges()
	var pwd := pass_input.text
	if url.is_empty() or (not url.begins_with("ws://") and not url.begins_with("wss://")):
		status_label.text = "Bitte gültige Server-Adresse eingeben (z.B. ws://192.168.178.11:7777/ws)."
		return
	if uname.length() < 3:
		status_label.text = "Spielername muss mindestens 3 Zeichen lang sein."
		return
	if pwd.length() < 6:
		status_label.text = "Passwort muss mindestens 6 Zeichen lang sein."
		return
	_save_mp_prefs()
	if _mp_connected and _mp_connected_url == url and bridge.is_server_connected():
		_mp_pending_auth = ""
		status_label.text = "Sende %s für %s..." % ["Anmeldung" if mode == "login" else "Registrierung", uname]
		if mode == "login":
			bridge.login_user(uname, pwd)
		else:
			bridge.register_user(uname, pwd)
	else:
		_mp_connected = false
		_mp_local_user_id = -1
		_mp_in_lobby = false
		_mp_pending_auth = mode
		_mp_connected_url = url
		status_label.text = "Verbinde mit %s ..." % url
		if not bridge.connect_server(url):
			_mp_pending_auth = ""
			status_label.text = "Fehler: Ungültige Server-URL (%s)." % url


func _on_connect_pressed() -> void:
	_begin_mp_auth("login")


func _on_register_pressed() -> void:
	_begin_mp_auth("register")


func _on_login_pressed() -> void:
	_begin_mp_auth("login")


func _on_mp_disconnect_pressed() -> void:
	bridge.disconnect_server()
	_mp_connected = false
	_mp_local_user_id = -1
	_mp_local_username = ""
	_mp_in_lobby = false
	_mp_current_lobby = {}
	_mp_pending_auth = ""
	_known_lobbies = []
	lobby_list.clear()
	status_label.text = "Verbindung getrennt."
	_refresh_mp_view_visibility()


func _on_refresh_lobbies_pressed() -> void:
	status_label.text = "Aktualisiere offene Lobbys..."
	bridge.request_lobbies()


func _try_mp_auto_login() -> void:
	# Automatically check connection & log in on startup if saved credentials exist (skip in headless tests)
	if DisplayServer.get_name() == "headless" or not _screenshot_path.is_empty():
		return
	var prefs := _load_mp_prefs()
	var url := str(prefs.get("server_url", "")).strip_edges()
	var uname := str(prefs.get("username", "")).strip_edges()
	var pwd := str(prefs.get("password", ""))
	if url.is_empty() or (not url.begins_with("ws://") and not url.begins_with("wss://")):
		return
	if uname.length() < 3 or pwd.length() < 6:
		return
	if server_input != null:
		server_input.text = url
	if user_input != null:
		user_input.text = uname
	if pass_input != null:
		pass_input.text = pwd
	_mp_connected = false
	_mp_local_user_id = -1
	_mp_in_lobby = false
	_mp_pending_auth = "login"
	_mp_connected_url = url
	if status_label != null:
		status_label.text = "Automatische Anmeldung bei %s..." % url
	bridge.connect_server(url)


func _on_create_lobby_pressed() -> void:
	_read_setup_from_ui()
	var mp_cfg := _current_setup.duplicate(true)
	if _mp_create_players_opt != null:
		mp_cfg["player_count"] = _mp_create_players_opt.get_selected_id()
	if _mp_create_size_opt != null:
		mp_cfg["map_size"] = _mp_create_size_opt.selected
	if _mp_create_type_opt != null:
		mp_cfg["map_type"] = _mp_create_type_opt.selected
	if _mp_create_gen_opt != null:
		mp_cfg["map_generator"] = _mp_create_gen_opt.selected
	if _mp_create_ai_diff_opt != null:
		mp_cfg["ai_difficulty"] = _mp_create_ai_diff_opt.selected
	if _mp_create_age_opt != null:
		mp_cfg["starting_age"] = _mp_create_age_opt.selected
	if _mp_create_res_opt != null:
		mp_cfg["starting_resources"] = _mp_create_res_opt.selected
	if _mp_create_victory_opt != null:
		mp_cfg["victory"] = _mp_create_victory_opt.selected
	if _mp_create_reveal_opt != null:
		mp_cfg["reveal_map"] = _mp_create_reveal_opt.selected
	if _mp_create_speed_opt != null:
		mp_cfg["game_speed"] = _mp_create_speed_opt.selected
	if _mp_create_pop_opt != null:
		mp_cfg["pop_limit"] = _mp_create_pop_opt.get_selected_id()
	if _mp_create_seed_input != null:
		var stxt := _mp_create_seed_input.text.strip_edges()
		mp_cfg["seed"] = int(stxt) if stxt.is_valid_int() else 0
	if _mp_create_fill_ai_chk != null:
		mp_cfg["fill_with_ai"] = _mp_create_fill_ai_chk.button_pressed
	if _mp_create_autofarm_chk != null:
		mp_cfg["auto_reseed_allowed"] = _mp_create_autofarm_chk.button_pressed
	if _mp_create_cheats_chk != null:
		mp_cfg["cheats_enabled"] = _mp_create_cheats_chk.button_pressed
	if _mp_create_fixed_pos_chk != null:
		mp_cfg["fixed_positions"] = _mp_create_fixed_pos_chk.button_pressed
	if _mp_create_full_tech_chk != null:
		mp_cfg["full_tech_tree"] = _mp_create_full_tech_chk.button_pressed
	var mp_ror := _mp_create_ror_chk.button_pressed if _mp_create_ror_chk != null else true
	var mp_custom := _mp_create_custom_chk.button_pressed if _mp_create_custom_chk != null else true
	mp_cfg["ror_techs"] = mp_ror
	mp_cfg["custom_techs"] = mp_custom
	mp_cfg["extended_techs"] = mp_ror or mp_custom
	var custom_name := _mp_create_name_input.text.strip_edges() if _mp_create_name_input != null else ""
	if custom_name.is_empty():
		custom_name = "Gefecht von %s" % (_mp_local_username if not _mp_local_username.is_empty() else "Host")
	status_label.text = "Erstelle Lobby '%s'..." % custom_name
	bridge.create_lobby_json(custom_name, JSON.stringify(mp_cfg))


func _join_lobby_by_index(idx: int) -> void:
	if idx < 0 or idx >= _known_lobbies.size():
		return
	var lid := str(_known_lobbies[idx].get("lobby_id", ""))
	if lid.is_empty():
		return
	status_label.text = "Trete Lobby '%s' bei..." % str(_known_lobbies[idx].get("name", lid))
	bridge.join_lobby(lid)


func _on_join_lobby_pressed() -> void:
	if _known_lobbies.is_empty():
		status_label.text = "Keine offene Lobby gefunden — erstelle unten eine neue oder klicke auf 'Aktualisieren'!"
		return
	var sel := lobby_list.get_selected_items()
	if sel.size() > 0:
		_join_lobby_by_index(sel[0])
	elif _known_lobbies.size() == 1:
		# Super intuitive: if there is exactly 1 open lobby, join it directly!
		_join_lobby_by_index(0)
	else:
		status_label.text = "Bitte klicke zuerst eine Lobby in der Liste an (oder Doppelklick)."


func _on_leave_lobby_pressed() -> void:
	bridge.leave_lobby()
	_mp_in_lobby = false
	_mp_current_lobby = {}
	_mp_local_ready = false
	status_label.text = "Lobby verlassen."
	_refresh_mp_view_visibility()


func _on_toggle_ready_pressed() -> void:
	_mp_local_ready = not _mp_local_ready
	_send_my_lobby_slot_update()


# Canonical Rust CivilizationId::ALL order (0..11 Classic 1997, 12..15 Rise of Rome).
const FALLBACK_CIV_ENUMS := [
	"Greek", "Egyptian", "Babylonian", "Assyrian", "Minoan", "Hittite",
	"Phoenician", "Sumerian", "Persian", "Shang", "Yamato", "Choson",
	"Roman", "Carthaginian", "Palmyran", "Macedonian",
]
const FALLBACK_CIV_LABELS := [
	"Griechen", "Ägypter", "Babylonier", "Assyrer", "Minoer", "Hethiter",
	"Phönizier", "Sumerer", "Perser", "Shang", "Yamato", "Choson",
	"Römer", "Karthager", "Palmyrer", "Makedonier",
]
const COLOR_ENUM_NAMES := ["Blue", "Red", "Yellow", "Brown", "Orange", "Green", "Grey", "Cyan"]
const COLOR_GERMAN_LABELS := ["Blau", "Rot", "Gelb", "Braun", "Orange", "Grün", "Grau", "Türkis"]


func _civ_enum_to_id(enum_name: String) -> int:
	for i in range(_civ_catalog.size()):
		var c: Dictionary = _civ_catalog[i]
		if str(c.get("enum_name", "")) == enum_name or str(c.get("name", "")) == enum_name:
			return int(c.get("id", i))
	return FALLBACK_CIV_ENUMS.find(enum_name)


func _civ_display_name(enum_name: String) -> String:
	var cid := _civ_enum_to_id(enum_name)
	if cid >= 0 and cid < _civ_catalog.size():
		return str(_civ_catalog[cid].get("name", enum_name))
	if cid >= 0 and cid < FALLBACK_CIV_LABELS.size():
		return FALLBACK_CIV_LABELS[cid]
	return enum_name


func _color_enum_to_id(enum_name: String) -> int:
	if enum_name == "Teal":
		return 7
	return COLOR_ENUM_NAMES.find(enum_name)


func _color_display_name(enum_name: String) -> String:
	var idx := _color_enum_to_id(enum_name)
	if idx >= 0 and idx < COLOR_GERMAN_LABELS.size():
		return COLOR_GERMAN_LABELS[idx]
	return enum_name


func _populate_civ_option(opt: OptionButton, include_ror: bool, include_random: bool = false) -> void:
	if opt == null:
		return
	var prev_id := opt.get_selected_id() if opt.selected >= 0 and opt.item_count > 0 else (-1 if include_random else 0)
	opt.clear()
	if include_random:
		opt.add_item("Zufall", -1)
	if not _civ_catalog.is_empty():
		for i in range(_civ_catalog.size()):
			var c: Dictionary = _civ_catalog[i]
			var cid := int(c.get("id", i))
			var is_ror := bool(c.get("is_ror", cid >= 12))
			if is_ror and not include_ror:
				continue
			opt.add_item(str(c.get("name", "Volk")), cid)
	else:
		var max_count := FALLBACK_CIV_LABELS.size() if include_ror else 12
		for cid in range(max_count):
			opt.add_item(FALLBACK_CIV_LABELS[cid], cid)
	var restored := opt.get_item_index(prev_id)
	if restored >= 0:
		opt.selected = restored
	elif opt.item_count > 0:
		opt.selected = 0


func _send_my_lobby_slot_update() -> void:
	if _mp_syncing_slot_ui or not _mp_in_lobby:
		return
	var civ_idx := _mp_room_civ_opt.get_selected_id() if (_mp_room_civ_opt != null and _mp_room_civ_opt.selected >= 0) else -1
	var col_idx := _mp_room_color_opt.selected if _mp_room_color_opt != null else -1
	var team_num := _mp_room_team_opt.get_selected_id() if _mp_room_team_opt != null else -1
	var is_host := (_mp_local_user_id >= 0 and _mp_local_user_id == _mp_lobby_host_id)
	bridge.update_lobby_slot(civ_idx, col_idx, team_num, true if is_host else _mp_local_ready)


func _on_start_match_pressed() -> void:
	if not _mp_in_lobby or _mp_local_user_id < 0 or _mp_local_user_id != _mp_lobby_host_id:
		status_label.text = "Nur der Lobby-Host kann das Match starten."
		return
	status_label.text = "Starte Multiplayer-Match..."
	bridge.start_match()


func _on_toggle_mp_pressed() -> void:
	var opening := not mp_panel.visible
	_close_all_modals()
	mp_panel.visible = opening
	if opening:
		_refresh_mp_view_visibility()
		if _mp_connected and _mp_local_user_id >= 0 and not _mp_in_lobby:
			bridge.request_lobbies()
	_sync_modal_backdrop()


func _render_mp_room(l: Dictionary) -> void:
	_mp_current_lobby = l
	_mp_in_lobby = true
	_mp_lobby_host_id = int(l.get("host_user_id", -1))
	var cfg: Dictionary = l.get("config", {})
	var slots: Array = l.get("slots", [])
	var max_p: int = int(cfg.get("max_players", 4))
	var fill_ai: bool = bool(cfg.get("fill_with_ai", false))
	var room_ror: bool = bool(cfg.get("ror_techs", true))
	var lid: String = str(l.get("lobby_id", ""))
	var is_host: bool = (_mp_local_user_id >= 0 and _mp_local_user_id == _mp_lobby_host_id)

	var expected_civ_count := 16 if room_ror else 12
	if _mp_room_ror_enabled != room_ror or (_mp_room_civ_opt != null and _mp_room_civ_opt.item_count != expected_civ_count):
		_mp_room_ror_enabled = room_ror
		_mp_syncing_slot_ui = true
		_populate_civ_option(_mp_room_civ_opt, room_ror, false)
		_populate_civ_option(_mp_bot_civ_opt, room_ror, true)
		_mp_syncing_slot_ui = false

	if _mp_room_title_lbl != null:
		_mp_room_title_lbl.text = "★  %s   [ID: %s]" % [str(cfg.get("name", "Lobby")), lid]
	if _mp_room_info_lbl != null:
		_mp_room_info_lbl.text = "Karte: %s (%s)  ·  Plätze: %d/%d  ·  KI auffüllen: %s  ·  Auto-Feld: %s  ·  RoR: %s" % [
			str(cfg.get("map_type", "Inland")),
			str(cfg.get("map_size", "Medium")),
			slots.size(),
			max_p,
			"AN" if fill_ai else "AUS",
			"AN" if bool(cfg.get("auto_reseed_allowed", true)) else "AUS",
			"AN" if room_ror else "AUS",
		]

	var all_ready := true
	if _mp_room_slots_box != null:
		for ch in _mp_room_slots_box.get_children():
			ch.queue_free()
		for i in range(slots.size()):
			var s: Dictionary = slots[i]
			var r := bool(s.get("ready", false))
			if not r:
				all_ready = false
			var uid := int(s.get("user_id", -1))
			var is_me := (uid == _mp_local_user_id)
			if is_me:
				_mp_local_ready = r
				_sync_my_slot_dropdowns(s)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var is_ai_slot := bool(s.get("is_ai", false))
			var name_l := Label.new()
			var badges := (" (Host)" if bool(s.get("is_host", false)) else "") + (" [KI]" if is_ai_slot else "") + (" [DU]" if is_me else "")
			name_l.text = "%d. %s%s" % [i + 1, str(s.get("username", "?")), badges]
			name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var name_role := UiThemeProviderScript.ROLE_TEXT_ACCENT if is_me else (UiThemeProviderScript.ROLE_TEXT_INFO if is_ai_slot else UiThemeProviderScript.ROLE_TEXT_PRIMARY)
			ui_theme_provider.bind_label(name_l, name_role)
			row.add_child(name_l)

			var meta_l := Label.new()
			meta_l.text = "%s · %s · Team %d" % [_civ_display_name(str(s.get("civ", "Greek"))), _color_display_name(str(s.get("color", "Blue"))), int(s.get("team", i + 1))]
			ui_theme_provider.bind_label(meta_l, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
			row.add_child(meta_l)

			var r_l := Label.new()
			r_l.text = "✓ Bereit" if r else "… Wartet"
			ui_theme_provider.bind_label(r_l, UiThemeProviderScript.ROLE_TEXT_SUCCESS if r else UiThemeProviderScript.ROLE_TEXT_WARNING)
			row.add_child(r_l)

			if is_host and is_ai_slot:
				var rm_idx := int(s.get("slot_index", i))
				var rm_btn := Button.new()
				rm_btn.text = "✕"
				rm_btn.tooltip_text = "KI-Bot entfernen"
				rm_btn.pressed.connect(func() -> void: bridge.remove_lobby_bot(rm_idx))
				row.add_child(rm_btn)
			_mp_room_slots_box.add_child(row)

		for j in range(slots.size(), max_p):
			var empty_l := Label.new()
			empty_l.text = "%d. %s" % [j + 1, "[KI-Gegner beim Start]" if fill_ai else "[Freier Platz — warte auf Mitspieler]"]
			ui_theme_provider.bind_label(empty_l, UiThemeProviderScript.ROLE_TEXT_MUTED)
			_mp_room_slots_box.add_child(empty_l)

	if _mp_bot_bar != null:
		_mp_bot_bar.visible = is_host and (slots.size() < max_p)

	var enough_players := (slots.size() >= 2) or fill_ai
	if _mp_room_ready_btn != null:
		_mp_room_ready_btn.visible = not is_host
		_mp_room_ready_btn.text = "✗  Bereit zurücknehmen" if _mp_local_ready else "✓  Ich bin bereit!"
	if _mp_room_start_btn != null:
		_mp_room_start_btn.visible = is_host
		_mp_room_start_btn.disabled = not (enough_players and all_ready)
	if _mp_room_hint_lbl != null:
		if not enough_players:
			_mp_room_hint_lbl.text = "… Warte auf Mitspieler (%d/%d) — aktualisiert live." % [slots.size(), max_p]
		elif not all_ready:
			_mp_room_hint_lbl.text = "… Warte bis alle Mitspieler auf 'Ich bin bereit!' geklickt haben..." if is_host else "Klicke unten auf '✓ Ich bin bereit!', damit der Host starten kann!"
		else:
			_mp_room_hint_lbl.text = "✓ Alle Spieler bereit — klicke auf '▶ Match jetzt starten'!" if is_host else "✓ Alle bereit — warte bis der Host das Match startet!"
	_refresh_mp_view_visibility()


func _sync_my_slot_dropdowns(slot: Dictionary) -> void:
	_mp_syncing_slot_ui = true
	if _mp_room_civ_opt != null:
		var civ_id := _civ_enum_to_id(str(slot.get("civ", "Greek")))
		var item_idx := _mp_room_civ_opt.get_item_index(civ_id)
		if item_idx >= 0:
			_mp_room_civ_opt.selected = item_idx
	if _mp_room_color_opt != null:
		var coli := _color_enum_to_id(str(slot.get("color", "Blue")))
		if coli >= 0 and coli < _mp_room_color_opt.item_count:
			_mp_room_color_opt.selected = coli
	if _mp_room_team_opt != null:
		var tm := clampi(int(slot.get("team", 1)), 1, 8)
		_mp_room_team_opt.selected = tm - 1
	_mp_syncing_slot_ui = false


func _handle_net_event_json(raw: String) -> void:
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	if parsed.has("event"):
		var ev_name := str(parsed["event"])
		if ev_name == "connected":
			_mp_connected = true
			status_label.text = "Mit Server verbunden!"
			_refresh_mp_view_visibility()
			if not _mp_pending_auth.is_empty():
				var mode := _mp_pending_auth
				_mp_pending_auth = ""
				var uname := user_input.text.strip_edges()
				var pwd := pass_input.text
				status_label.text = "Verbunden — sende %s..." % ("Login" if mode == "login" else "Registrierung")
				if mode == "login":
					bridge.login_user(uname, pwd)
				else:
					bridge.register_user(uname, pwd)
		elif ev_name == "disconnected":
			_mp_connected = false
			_mp_local_user_id = -1
			_mp_in_lobby = false
			_mp_pending_auth = ""
			_mp_current_lobby = {}
			_known_lobbies = []
			if lobby_list != null:
				lobby_list.clear()
			var reason := str(parsed.get("reason", ""))
			status_label.text = "Verbindung getrennt%s" % (": " + reason if not reason.is_empty() else ".")
			_refresh_mp_view_visibility()
		else:
			status_label.text = "Netzwerk: %s %s" % [ev_name, str(parsed.get("reason", ""))]
	elif parsed.has("AuthOk"):
		var auth_obj: Dictionary = parsed["AuthOk"]
		var prof: Dictionary = auth_obj["profile"]
		_mp_local_user_id = int(prof.get("user_id", -1))
		_mp_local_username = str(prof.get("username", "Spieler"))
		_mp_must_change_pwd = bool(auth_obj.get("must_change_password", false))
		_mp_local_stats = "(S:%d / N:%d)" % [int(prof.get("wins", 0)), int(prof.get("losses", 0))]
		_mp_in_lobby = false
		status_label.text = "Erfolgreich angemeldet als %s!" % _mp_local_username
		_migrate_offline_stats_if_needed(_mp_local_username)
		_refresh_mp_view_visibility()
		bridge.request_lobbies()
		if _mp_must_change_pwd:
			_open_password_panel(true)
	elif parsed.has("PasswordChanged"):
		_mp_must_change_pwd = false
		_pwd_forced = false
		if _pwd_status_lbl != null:
			_pwd_status_lbl.text = "✓ Passwort erfolgreich geändert!"
		if _pwd_panel != null:
			_pwd_panel.visible = false
		_sync_modal_backdrop()
		_show_toast("Passwort wurde erfolgreich geändert!")
	elif parsed.has("OfflineStatsSynced"):
		var synced: Dictionary = parsed["OfflineStatsSynced"]
		_mp_local_stats = "(S:%d / N:%d)" % [int(synced.get("wins", 0)), int(synced.get("losses", 0))]
		_refresh_mp_view_visibility()
		_show_toast("Offline-Statistiken wurden mit deinem Konto synchronisiert!")
	elif parsed.has("MatchHistory"):
		_populate_history_panel(parsed["MatchHistory"])
	elif parsed.has("Kicked"):
		var k_reason := str(parsed["Kicked"].get("reason", "Vom Admin entfernt."))
		_mp_in_lobby = false
		_mp_current_lobby = {}
		status_label.text = "Entfernt: %s" % k_reason
		_show_toast("Vom Server getrennt: %s" % k_reason)
		if _app_screen == AppScreen.IN_GAME:
			_close_all_modals()
			_set_app_screen(AppScreen.MAIN_MENU)
	elif parsed.has("ServerNotice"):
		var n_msg := str(parsed["ServerNotice"].get("message", ""))
		if not n_msg.is_empty():
			_show_toast("Server-Hinweis: %s" % n_msg)
			status_label.text = "Server: %s" % n_msg
	elif parsed.has("LobbyList"):
		_known_lobbies = parsed["LobbyList"]
		lobby_list.clear()
		for l in _known_lobbies:
			var host_n := str(l.get("host_username", "?"))
			var mtype := str(l.get("map_type", "Inland"))
			var msize := str(l.get("map_size", "Medium"))
			var lid := str(l.get("lobby_id", ""))
			lobby_list.add_item("%s  |  Host: %s  |  %d/%d Spieler  |  %s · %s  [%s]" % [
				str(l.get("name", "Match")), host_n, int(l.get("current_players", 1)), int(l.get("max_players", 4)), mtype, msize, lid
			])
		if _mp_empty_lobbies_lbl != null:
			_mp_empty_lobbies_lbl.visible = _known_lobbies.is_empty()
		if _mp_join_btn != null:
			_mp_join_btn.disabled = _known_lobbies.is_empty()
		if _known_lobbies.size() == 1:
			lobby_list.select(0)
	elif parsed.has("LobbyUpdated"):
		var l: Dictionary = parsed["LobbyUpdated"]
		_render_mp_room(l)
		status_label.text = "Lobby aktualisiert (%d Spieler im Warteraum)." % l.get("slots", []).size()
	elif parsed.has("LobbyLeft"):
		_mp_in_lobby = false
		_mp_current_lobby = {}
		_mp_local_ready = false
		status_label.text = "Zurück in der Lobby-Übersicht."
		_refresh_mp_view_visibility()
	elif parsed.has("MatchStarted"):
		_mp_in_lobby = false
		_close_all_modals()
		banner_label.visible = false
		_summary_shown_for_match = false
		_set_app_screen(AppScreen.IN_GAME)
		_sync_map_from_bridge()
		_center_camera_on_player_base()
		status_label.text = "Multiplayer-Match aktiv!"
	elif parsed.has("MatchEnded"):
		_fetch_snapshot()
		if not _summary_shown_for_match:
			_summary_shown_for_match = true
			_open_summary_panel()
	elif parsed.has("Error"):
		var err_code := str(parsed["Error"].get("code", ""))
		var err_msg := str(parsed["Error"].get("message", "Unbekannter Fehler"))
		if err_code == "BANNED":
			status_label.text = "Konto gesperrt: %s" % err_msg
			_show_toast("Konto gesperrt: %s" % err_msg)
		else:
			status_label.text = "Fehler: %s" % err_msg
			if _pwd_panel != null and _pwd_panel.visible and _pwd_status_lbl != null:
				_pwd_status_lbl.text = "Fehler: %s" % err_msg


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
	if _theme_drop_btn != null: _theme_drop_btn.visible = false
	if _autofarm_btn != null: _autofarm_btn.visible = false
	if _settings_btn != null: _settings_btn.visible = false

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
	for k in _res_val_labels:
		var rlbl := _res_val_labels[k] as Label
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
		_open_save_load_panel(true)
	)
	add_menu_btn.call("Verlauf & Statistiken", func() -> void:
		_mobile_menu_panel.visible = false
		_open_history_panel()
	)
	add_menu_btn.call("1997-Assets importieren", func() -> void:
		_mobile_menu_panel.visible = false
		_open_assets_import_panel()
	)
	add_menu_btn.call("Cheats & Taunts", func() -> void:
		_mobile_menu_panel.visible = false
		_on_cheat_panel_pressed()
	)
	_mobile_autofarm_btn = add_menu_btn.call("Auto-Feld: AN", func() -> void:
		_on_autofarm_toggled()
	)
	add_menu_btn.call("Einstellungen", func() -> void:
		_mobile_menu_panel.visible = false
		_on_settings_pressed()
	)
	add_menu_btn.call("Aufgeben", func() -> void:
		_mobile_menu_panel.visible = false
		_open_resign_confirm_panel(bridge.is_multiplayer_active())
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
		_setup_panel,
		_diplo_panel,
		_tech_panel,
		_cheat_panel,
		_settings_panel,
		_summary_panel,
		_menu_layer,
		_loading_layer,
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
	for k in _res_val_labels:
		var rlbl := _res_val_labels[k] as Label
		if rlbl != null:
			rlbl.add_theme_font_size_override("font_size", m_res_fs)
	for k in _res_icon_rects:
		var tr := _res_icon_rects[k] as TextureRect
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
	if _bot_left_orig_wrap != null:
		_bot_left_orig_wrap.custom_minimum_size = Vector2(left_w, 0.0)
		left_info.custom_minimum_size = Vector2.ZERO
	else:
		left_info.custom_minimum_size = Vector2(left_w, 0.0)
	var orig_hud := theme_loader.is_sandstone_hud()
	if _minimap_orig_frame != null:
		if orig_hud and _orig_bot_right_tex != null:
			var mm_w := clampf(roundf(240.0 * bottom_h / 126.0), 150.0, safe_w * 0.30)
			_minimap_orig_frame.custom_minimum_size = Vector2(mm_w, bottom_h)
		else:
			var map_h := clampf(bottom_h - 14.0, 84.0, 176.0)
			_minimap_orig_frame.custom_minimum_size = Vector2(clampf(map_h * 1.65, 145.0, safe_w * 0.28), map_h)
		minimap.custom_minimum_size = Vector2.ZERO
	else:
		var map_h2 := clampf(bottom_h - 14.0, 84.0, 176.0)
		minimap.custom_minimum_size = Vector2(clampf(map_h2 * 1.65, 145.0, safe_w * 0.28), map_h2)
	action_grid.columns = 3 if safe_w < 880.0 else 4
	if action_grid != null:
		var tsz := _action_tile_size()
		for ch in action_grid.get_children():
			if ch is Button:
				(ch as Button).custom_minimum_size = tsz
				if ch.has_meta("production"):
					_fit_touch_action(ch)
				else:
					(ch as Button).add_theme_font_size_override("font_size", int(round(13.5 * z)))
	if _sel_portrait != null and _sel_portrait.get_parent() is Control:
		var ps := roundf(46.0 * z)
		(_sel_portrait.get_parent() as Control).custom_minimum_size = Vector2(ps, ps)
	if _sel_title_lbl != null:
		_sel_title_lbl.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if _sel_hp_lbl != null:
		_sel_hp_lbl.add_theme_font_size_override("font_size", int(round(12.0 * z)))
	if selection_label != null:
		selection_label.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if hint_label != null:
		hint_label.add_theme_font_size_override("font_size", int(round(13.5 * z)))
	if _bot_mid_orig_bg != null:
		_bot_mid_orig_bg.queue_redraw()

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
	for modal in [_setup_panel, _diplo_panel, _tech_panel, _cheat_panel, _settings_panel, _summary_panel, mp_panel, _save_panel, _history_panel, _pwd_panel, _assets_import_panel, _mobile_menu_panel]:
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

func _make_card_style(bg: Color, border: Color, border_w: int = 2, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


func _build_modern_topbar_controls() -> void:
	top_bar.add_theme_constant_override("separation", 5)
	hud_label.visible = false

	# Authentic AoE Top Bar organized into 4 clearly separated visual zones:
	# [1: Rohstoffe]  [2: Zeitalter]  [3: Zeit & Punkte]  |  [4: Aktions- & Einstellungs-Buttons]
	_res_bar = HBoxContainer.new()
	_res_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_bar.add_theme_constant_override("separation", 8 if not _is_touch_ui else 5)
	top_bar.add_child(_res_bar)
	top_bar.move_child(_res_bar, 0)

	# Zone 1: Resources
	_top_zone_res = PanelContainer.new()
	_top_zone_res.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_res_bar.add_child(_top_zone_res)
	var res_hbox := HBoxContainer.new()
	res_hbox.add_theme_constant_override("separation", 10 if not _is_touch_ui else 6)
	_top_zone_res.add_child(res_hbox)

	var res_defs := [
		["wood", "res_wood", "Holz (Arbeiter)"],
		["food", "res_food", "Nahrung (Arbeiter)"],
		["gold", "res_gold", "Gold (Arbeiter)"],
		["stone", "res_stone", "Stein (Arbeiter)"],
		["pop", "res_pop", "Bevölkerung / Limit"],
	]
	for rd in res_defs:
		var rkey: String = rd[0]
		var ikey: String = rd[1]
		var tip: String = rd[2]
		var slot := HBoxContainer.new()
		slot.add_theme_constant_override("separation", 4)
		slot.tooltip_text = tip
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(22, 22)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = theme_loader.get_icon(ikey)
		tr.visible = (tr.texture != null)
		slot.add_child(tr)
		_res_icon_rects[rkey] = tr
		var vl := Label.new()
		vl.text = "0"
		vl.add_theme_font_size_override("font_size", 14)
		vl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		slot.add_child(vl)
		_res_val_labels[rkey] = vl
		res_hbox.add_child(slot)

	# Zone 2: Age (centered banner pill)
	_top_zone_age = PanelContainer.new()
	_top_zone_age.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_zone_age.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_res_bar.add_child(_top_zone_age)
	var age_lbl := Label.new()
	age_lbl.text = "Altsteinzeit"
	age_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	age_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	age_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	age_lbl.add_theme_font_size_override("font_size", 15)
	_top_zone_age.add_child(age_lbl)
	_res_val_labels["age"] = age_lbl

	# Zone 3: Clock & Score
	_top_zone_clock = PanelContainer.new()
	_top_zone_clock.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_res_bar.add_child(_top_zone_clock)
	var clk_lbl := Label.new()
	clk_lbl.text = "00:00"
	clk_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clk_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	clk_lbl.add_theme_font_size_override("font_size", 13)
	_top_zone_clock.add_child(clk_lbl)
	_res_val_labels["clock"] = clk_lbl

	# Visual vertical divider between Info Zones and Zone 4 (Buttons)
	_top_btns_sep = ColorRect.new()
	_top_btns_sep.custom_minimum_size = Vector2(2.0, 0.0)
	_top_btns_sep.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_top_btns_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(_top_btns_sep)
	top_bar.move_child(_top_btns_sep, 1)

	tech_btn.text = "Tech"
	diplo_btn.text = "Diplo"
	music_btn.text = "♪ || ▾"
	music_btn.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				music_btn.accept_event()
				if _theme_quick_panel != null:
					_theme_quick_panel.visible = not _theme_quick_panel.visible
					if _theme_quick_panel.visible:
						_refresh_track_labels()
						_apply_hud_zoom()
	)
	if new_game_btn != null:
		new_game_btn.visible = false
	if mp_toggle_btn != null:
		mp_toggle_btn.visible = false
	_update_speed_button_label()

	_autofarm_btn = Button.new()
	_autofarm_btn.text = "Feld:AN"
	_autofarm_btn.tooltip_text = "Weizenfelder automatisch neu aussäen (Modern QoL — in Setup/MP sperrbar)"
	_autofarm_btn.pressed.connect(_on_autofarm_toggled)
	top_bar.add_child(_autofarm_btn)
	top_bar.move_child(_autofarm_btn, tech_btn.get_index())

	_settings_btn = Button.new()
	_settings_btn.text = "Menü ⚙"
	_settings_btn.tooltip_text = "Einstellungen & Spielmenü"
	_settings_btn.pressed.connect(_on_settings_pressed)
	top_bar.add_child(_settings_btn)

	for b in [idle_btn, speed_btn, pause_btn, _autofarm_btn, tech_btn, diplo_btn, theme_btn, music_btn, _settings_btn]:
		if b != null:
			b.add_theme_font_size_override("font_size", 13)


func _build_selection_portrait_card() -> void:
	# Framed dark contrasting selection card (inspired by original 1997 left info box, modernized with icons!)
	_sel_card_panel = PanelContainer.new()
	_sel_card_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_card_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sel_card_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.065, 0.05, 0.95), Color(0.62, 0.46, 0.24, 1.0), 2, 5))
	left_info.add_child(_sel_card_panel)
	left_info.move_child(_sel_card_panel, 0)

	var cm := MarginContainer.new()
	cm.add_theme_constant_override("margin_left", 10)
	cm.add_theme_constant_override("margin_right", 10)
	cm.add_theme_constant_override("margin_top", 8)
	cm.add_theme_constant_override("margin_bottom", 8)
	_sel_card_panel.add_child(cm)

	var cv := VBoxContainer.new()
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_theme_constant_override("separation", 6)
	cm.add_child(cv)

	_sel_title_lbl = Label.new()
	_sel_title_lbl.text = "Bereit"
	_sel_title_lbl.add_theme_font_size_override("font_size", 17)
	_sel_title_lbl.add_theme_color_override("font_color", Color(0.99, 0.92, 0.70))
	_sel_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cv.add_child(_sel_title_lbl)

	_sel_portrait_row = HBoxContainer.new()
	_sel_portrait_row.add_theme_constant_override("separation", 10)
	_sel_portrait_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_child(_sel_portrait_row)

	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(68, 68)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.add_theme_stylebox_override("panel", _make_card_style(Color(0.04, 0.035, 0.03, 0.98), Color(0.76, 0.58, 0.28, 1.0), 2, 4))
	_sel_portrait_row.add_child(frame)

	_sel_portrait = TextureRect.new()
	_sel_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sel_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_sel_portrait)

	var stat_col := VBoxContainer.new()
	stat_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stat_col.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_col.add_theme_constant_override("separation", 6)
	_sel_portrait_row.add_child(stat_col)

	var hp_wrap := Control.new()
	hp_wrap.custom_minimum_size = Vector2(0, 20)
	hp_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_col.add_child(hp_wrap)

	_sel_hp_bar = ProgressBar.new()
	_sel_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sel_hp_bar.min_value = 0.0
	_sel_hp_bar.max_value = 100.0
	_sel_hp_bar.value = 100.0
	_sel_hp_bar.show_percentage = false
	_sel_hp_bar.add_theme_stylebox_override("background", _make_card_style(Color(0.28, 0.05, 0.05, 1.0), Color(0.45, 0.34, 0.18, 1.0), 1, 3))
	_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(Color(0.16, 0.78, 0.22, 1.0), Color(0.32, 0.94, 0.38, 1.0), 0, 3))
	hp_wrap.add_child(_sel_hp_bar)

	_sel_hp_lbl = Label.new()
	_sel_hp_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sel_hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sel_hp_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sel_hp_lbl.add_theme_font_size_override("font_size", 13)
	_sel_hp_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	_sel_hp_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	_sel_hp_lbl.add_theme_constant_override("outline_size", 3)
	hp_wrap.add_child(_sel_hp_lbl)

	# Modern wrapping icon-stat pill grid (Attack, Armor, Shield, Attack Speed, Range, Move Speed, Carry, Passengers)
	_sel_icons_row = HFlowContainer.new()
	_sel_icons_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_icons_row.add_theme_constant_override("h_separation", 8)
	_sel_icons_row.add_theme_constant_override("v_separation", 3)
	stat_col.add_child(_sel_icons_row)

	_sel_stats_lbl = Label.new()
	_sel_stats_lbl.text = ""
	_sel_stats_lbl.visible = false
	_sel_stats_lbl.add_theme_font_size_override("font_size", 13)
	_sel_stats_lbl.add_theme_color_override("font_color", Color(0.90, 0.86, 0.76))
	_sel_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	stat_col.add_child(_sel_stats_lbl)

	# Move scene's selection_label & hint_label inside the framed card for idle state only
	if selection_label != null and selection_label.get_parent() == left_info:
		left_info.remove_child(selection_label)
		cv.add_child(selection_label)
		selection_label.visible = false
	if hint_label != null and hint_label.get_parent() == left_info:
		left_info.remove_child(hint_label)
		cv.add_child(hint_label)
		hint_label.add_theme_color_override("font_color", Color(0.84, 0.80, 0.70))
		hint_label.add_theme_font_size_override("font_size", 13)


func _add_sel_stat_pill(icon_key: String, val_text: String, tip: String = "") -> void:
	if _sel_icons_row == null:
		return
	var pill := HBoxContainer.new()
	pill.add_theme_constant_override("separation", 4)
	if not tip.is_empty():
		pill.tooltip_text = tip
	var tex := _resolve_hud_icon(icon_key) if not icon_key.is_empty() else null
	if tex != null:
		var tr := TextureRect.new()
		var isz := roundf(19.0 * _effective_hud_zoom())
		tr.custom_minimum_size = Vector2(isz, isz)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = tex
		pill.add_child(tr)
	var lbl := Label.new()
	lbl.text = val_text
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", int(round(12.5 * _effective_hud_zoom())))
	lbl.add_theme_color_override("font_color", Color(0.98, 0.94, 0.82))
	pill.add_child(lbl)
	_sel_icons_row.add_child(pill)


func _clear_sel_stat_pills() -> void:
	if _sel_icons_row == null:
		return
	for ch in _sel_icons_row.get_children():
		_sel_icons_row.remove_child(ch)
		ch.queue_free()


func _set_sel_stat_pills(pills: Array) -> void:
	var sig_parts: PackedStringArray = PackedStringArray()
	for p in pills:
		sig_parts.append("%s=%s" % [str(p[0]), str(p[1])])
	var sig := "|".join(sig_parts) + ("@%.2f" % _effective_hud_zoom())
	if sig == _last_sel_pills_sig and _sel_icons_row != null and _sel_icons_row.get_child_count() == pills.size():
		return
	_last_sel_pills_sig = sig
	_clear_sel_stat_pills()
	for p in pills:
		_add_sel_stat_pill(str(p[0]), str(p[1]), str(p[2]) if p.size() > 2 else "")


func _carry_kind_to_icon(ckind: String) -> String:
	match ckind:
		"Wood": return "res_wood"
		"Food", "Berries", "Meat", "Fish": return "res_food"
		"Gold": return "res_gold"
		"Stone": return "res_stone"
		_: return "res_food"


func _unit_german_name(ukind: String) -> String:
	match ukind:
		"Villager": return "Dorfbewohner"
		"Clubman": return "Keulenträger"
		"Axeman": return "Axtkämpfer"
		"Bowman": return "Bogenschütze"
		"Scout": return "Späher"
		"Swordsman": return "Schwertkämpfer"
		"Cavalry": return "Kavallerie"
		"Slinger": return "Schleuderer"
		"Hoplite": return "Hoplit"
		"Priest": return "Priester"
		"Catapult": return "Katapult"
		"Ballista": return "Ballista"
		"CompositeBowman": return "Kompositbogen"
		"Chariot": return "Streitwagen"
		"ChariotArcher": return "Streitwagen-Bog."
		"HorseArcher": return "Beritt. Bogensch."
		"WarElephant": return "Kriegselefant"
		"FishingBoat": return "Fischerboot"
		"TradeBoat": return "Handelsboot"
		"WarGalley": return "Kriegsgaleere"
		"Trireme": return "Trireme"
		"TransportShip": return "Transportschiff"
		"CamelRider": return "Kamelreiter"
		"ElephantArcher": return "Elefantenbogensch."
		"CatapultTrireme": return "Katapult-Trireme"
		_: return ukind


func _refresh_selection_portrait() -> void:
	if _sel_portrait == null or _sel_portrait_row == null:
		return
	var sel_cnt := renderer.selected_unit_ids.size()
	if sel_cnt > 0:
		var uid := renderer.selected_unit_ids[0]
		for u in _latest_snapshot.get("units", []):
			if int(u["id"]) == uid:
				_sel_portrait_row.visible = true
				if selection_label != null:
					selection_label.visible = false
				if hint_label != null:
					hint_label.visible = false
				var ukind := str(u["kind"])
				var ikey := _unit_kind_to_icon(ukind)
				_sel_portrait.texture = theme_loader.get_icon(ikey)
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(u["hp"])
				var mhp := maxi(int(u["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				var hpc := UiThemeManagerScript.hp_bar_color(float(hp) / float(mhp), _colorblind_mode)
				_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(hpc, hpc.lightened(0.18), 0, 3))
				if _sel_hp_lbl != null:
					_sel_hp_lbl.text = "%d / %d" % [hp, mhp]
				var title_txt := str(u.get("display_name", ""))
				if title_txt.is_empty():
					title_txt = _unit_german_name(ukind)
				if ukind == "Villager":
					var rlbl := _villager_role_label(str(u.get("villager_role", "Default")))
					if rlbl != "Bewohner":
						title_txt = rlbl
				if sel_cnt > 1:
					title_txt += "  (×%d)" % sel_cnt
				if _sel_title_lbl != null:
					_sel_title_lbl.text = title_txt
				var pills: Array = []
				if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
					var ck := str(u["carrying"])
					pills.append([_carry_kind_to_icon(ck), str(int(u["carry_amount"])), "Getragene Rohstoffe: %s" % ck])
				var u_atk := int(u.get("attack", 0))
				var u_arm := int(u.get("armor", 0))
				var u_rarm := int(u.get("ranged_armor", 0))
				var u_rel := int(u.get("reload_ms", 0))
				var u_rng := int(u.get("range_milli", 0))
				var u_spd := int(u.get("speed_milli", 0))
				var is_civilian := ukind in ["Villager", "FishingBoat", "TradeBoat", "TransportShip"]
				if u_atk > 0:
					pills.append(["stat_attack", str(u_atk), "Angriffskraft"])
				if u_arm > 0 or not is_civilian:
					pills.append(["stat_armor", str(u_arm), "Abwehr (Nahkampfrüstung)"])
				if u_rarm > 0 or not is_civilian:
					pills.append(["stat_shield", str(u_rarm), "Schild (Fernkampfrüstung)"])
				if u_atk > 0 and u_rel > 0:
					pills.append(["stat_time", "%ss" % _fmt_de_num(float(u_rel) / 1000.0), "Schlagfolge (Angriffsintervall)"])
				if u_rng > 1500:
					pills.append(["stat_range", _fmt_de_num(float(u_rng) / 1000.0), "Reichweite (Felder)"])
				if u_spd > 0:
					pills.append(["stat_speed", _fmt_de_num(float(u_spd) / 1000.0), "Bewegungstempo (Felder/s)"])
				if ukind == "Priest":
					var faith_pct := clampi(int(u.get("faith", 1000)) / 10, 0, 100)
					pills.append(["unit_priest", "%d%%" % faith_pct, "Glaube (Bekehrungskraft)"])
				if ukind == "TransportShip":
					var me_d := _local_player_dict()
					var my_t: Array = me_d.get("techs", [])
					var t_cap := 10 if my_t.has("HeavyTransport") else 5
					pills.append(["res_pop", "%d/%d" % [int(u.get("passengers", 0)), t_cap], "Passagiere an Bord"])
				elif ukind == "TradeBoat":
					var tr_r := str(u.get("trade_resource", "Wood"))
					var tr_icon := "res_food" if tr_r == "Food" else ("res_stone" if tr_r == "Stone" else "res_wood")
					var tr_de := "Nahrung" if tr_r == "Food" else ("Stein" if tr_r == "Stone" else "Holz")
					pills.append([tr_icon, tr_de, "Ausgewählte Handelsfracht (20 Einheiten)"])
					var tg := int(u.get("trade_gold", 0))
					if tg > 0:
						pills.append(["res_gold", "+%d" % tg, "Gold an Bord für Heimathafen"])
				if sel_cnt > 1:
					pills.append(["res_pop", "×%d" % sel_cnt, "Ausgewählte Einheiten"])
				_set_sel_stat_pills(pills)
				return
		for a in _latest_snapshot.get("artifacts", []):
			if int(a["id"]) == uid:
				_sel_portrait_row.visible = true
				if selection_label != null:
					selection_label.visible = false
				if hint_label != null:
					hint_label.visible = false
				_sel_portrait.texture = theme_loader.get_icon("res_artifact")
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				_sel_hp_bar.max_value = 100.0
				_sel_hp_bar.value = 100.0
				if _sel_hp_lbl != null:
					_sel_hp_lbl.text = "∞"
				if _sel_title_lbl != null:
					_sel_title_lbl.text = "Antikes Artefakt"
				_set_sel_stat_pills([["res_artifact", "Steuerbar", "Auf Rädern — Rechtsklick zum Bewegen oder Verschiffen"]])
				return
	elif renderer.selected_building_id >= 0:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["id"]) == renderer.selected_building_id:
				_sel_portrait_row.visible = true
				if selection_label != null:
					selection_label.visible = false
				if hint_label != null:
					hint_label.visible = false
				_sel_portrait.texture = _resolve_hud_icon(_building_kind_to_icon(str(b["kind"])), int(b.get("owner", -1)))
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(b["hp"])
				var mhp := maxi(int(b["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				var hpc := UiThemeManagerScript.hp_bar_color(float(hp) / float(mhp), _colorblind_mode)
				_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(hpc, hpc.lightened(0.18), 0, 3))
				if _sel_hp_lbl != null:
					_sel_hp_lbl.text = "%d / %d" % [hp, mhp]
				if _sel_title_lbl != null:
					_sel_title_lbl.text = _building_german_name(str(b["kind"]))
				var bpills: Array = []
				if b.get("research") is Dictionary and int(b.owner) == bridge.get_local_player_id():
					var order: Dictionary = b.research
					bpills.append(["stat_time", _progress_text(order), "Forschungsfortschritt und verbleibende Spielzeit"])
					for tile in action_grid.get_children():
						if tile.get_meta("cancel", false) and not tile.is_queued_for_deletion():
							var row: Dictionary = tile.get_meta("production")
							_sel_title_lbl.text = str(row.name)
							break
				var bpct := int(b.get("build_percent", 100))
				if bpct < 100:
					bpills.append(["bldg_house", "%d%%" % bpct, "Baufortschritt"])
				var qlen := int(b.get("queue_len", 0))
				if qlen > 0:
					var tpct := int(b.get("train_percent", 0))
					bpills.append(["res_pop", "%d (%d%%)" % [qlen, tpct], "Ausbildungswarteschlange"])
				_set_sel_stat_pills(bpills)
				return
	_set_sel_stat_pills([])
	_sel_portrait_row.visible = false
	if _sel_title_lbl != null:
		_sel_title_lbl.text = "Bereit"
	if selection_label != null:
		selection_label.visible = false
	if hint_label != null:
		hint_label.visible = true
		hint_label.text = "Einheit oder Gebäude anklicken" if not _is_touch_ui else "Tippe Einheit oder Gebäude"


func _villager_role_label(role_name: String) -> String:
	match role_name:
		"Builder": return "Baumeister"
		"Lumberjack": return "Holzfäller"
		"Miner": return "Bergarbeiter"
		"Forager": return "Sammler"
		"Hunter": return "Jäger"
		"Butcher": return "Schlachter"
		"Farmer": return "Bauer"
		_: return "Bewohner"


func _unit_kind_to_icon(ukind: String) -> String:
	match ukind:
		"Villager": return "unit_villager"
		"Clubman": return "unit_clubman"
		"Axeman": return "unit_axeman"
		"Bowman": return "unit_bowman"
		"Scout": return "unit_scout"
		"Swordsman": return "unit_swordsman"
		"Cavalry": return "unit_cavalry"
		"Slinger": return "unit_slinger"
		"Hoplite": return "unit_hoplite"
		"Priest": return "unit_priest"
		"Catapult": return "unit_catapult"
		"Ballista": return "unit_ballista"
		"CompositeBowman": return "unit_composite_bowman"
		"Chariot": return "unit_chariot"
		"ChariotArcher": return "unit_chariot_archer"
		"HorseArcher": return "unit_horse_archer"
		"WarElephant": return "unit_war_elephant"
		"FishingBoat": return "unit_fishing_boat"
		"TradeBoat": return "unit_trade_boat"
		"WarGalley": return "unit_war_galley"
		"Trireme": return "unit_trireme"
		"TransportShip": return "unit_transport_ship"
		"CamelRider": return "unit_cavalry"
		"ElephantArcher": return "unit_war_elephant"
		"CatapultTrireme": return "unit_trireme"
		"BigDaddy": return "unit_bigdaddy"
		"PhotonMan": return "unit_photon_man"
		"NukeTrooper": return "unit_nuke_trooper"
		"BigMomma": return "unit_big_momma"
		"Stormbilly": return "unit_stormbilly"
		"Pow": return "unit_pow"
		"SaintFrancis": return "unit_saint_francis"
		"DragonBird": return "unit_dragon_bird"
		"LaserBear": return "unit_laser_bear"
		_: return "unit_villager"


func _building_kind_to_icon(bkind: String) -> String:
	match bkind:
		"TownCenter": return "bldg_town_center"
		"House": return "bldg_house"
		"Granary": return "bldg_granary"
		"StoragePit": return "bldg_storage_pit"
		"Barracks": return "bldg_barracks"
		"ArcheryRange": return "bldg_archery_range"
		"Stable": return "bldg_stable"
		"WatchTower": return "bldg_watch_tower"
		"Market": return "bldg_market"
		"Farm": return "bldg_farm"
		"StoneWall": return "bldg_stone_wall"
		"Temple": return "bldg_temple"
		"Academy": return "bldg_academy"
		"SiegeWorkshop": return "bldg_siege_workshop"
		"GovernmentCenter": return "bldg_government_center"
		"Wonder": return "bldg_wonder"
		"Dock": return "bldg_dock"
		_: return "bldg_town_center"


func _current_orig_hud_style_index() -> int:
	var me := _local_player_dict()
	var civ_s := str(me.get("civ", "Egyptian")) if not me.is_empty() else "Egyptian"
	return theme_loader.resolve_original_hud_style_index(civ_s)


func _ensure_orig_hud_slices(style_idx: int = -1) -> void:
	var si := _current_orig_hud_style_index() if style_idx < 0 else clampi(style_idx, 0, 3)
	var want_hd := theme_loader.is_original_hd()
	if _orig_hud_slices_built and _orig_hud_slices_style == si and _orig_hud_slices_hd == want_hd:
		return
	_orig_top_clean_tex = null
	_orig_bot_left_tex = null
	_orig_bot_mid_tex = null
	_orig_bot_right_tex = null
	if want_hd:
		var hd_top := theme_loader.get_hud_hd_slice("top", si)
		var hd_left := theme_loader.get_hud_hd_slice("left", si)
		var hd_mid := theme_loader.get_hud_hd_slice("mid", si)
		var hd_right := theme_loader.get_hud_hd_slice("right", si)
		if hd_top is ImageTexture: _orig_top_clean_tex = hd_top
		if hd_left is ImageTexture: _orig_bot_left_tex = hd_left
		if hd_mid is ImageTexture: _orig_bot_mid_tex = hd_mid
		if hd_right is ImageTexture: _orig_bot_right_tex = hd_right
	var top_tex := theme_loader.get_hud_style_texture("top", si)
	var bot_tex := theme_loader.get_hud_style_texture("bottom", si)
	if top_tex == null and bot_tex == null and _orig_bot_mid_tex == null:
		return
	_orig_hud_slices_built = true
	_orig_hud_slices_style = si
	_orig_hud_slices_hd = want_hd
	if _orig_top_clean_tex == null and top_tex != null:
		var timg := top_tex.get_image()
		if timg != null and timg.get_width() >= 512:
			# Right 768px (x=256..1024) of hud_top_s0..s3.png is 100% pure border texture with ZERO baked-in icons!
			var sx := mini(256, timg.get_width() - 256)
			var sw := timg.get_width() - sx
			var clean_top := timg.get_region(Rect2i(sx, 0, sw, timg.get_height()))
			_orig_top_clean_tex = ImageTexture.create_from_image(clean_top)
	if bot_tex != null and (_orig_bot_left_tex == null or _orig_bot_mid_tex == null or _orig_bot_right_tex == null):
		var bimg := bot_tex.get_image()
		if bimg != null and bimg.get_width() >= 1024 and bimg.get_height() >= 126:
			var bh := bimg.get_height()
			if _orig_bot_left_tex == null:
				var left_img := bimg.get_region(Rect2i(0, 0, 136, bh))
				_orig_bot_left_tex = ImageTexture.create_from_image(left_img)
			if _orig_bot_mid_tex == null:
				var mid_img := bimg.get_region(Rect2i(136, 0, 648, bh))
				_orig_bot_mid_tex = ImageTexture.create_from_image(mid_img)
			if _orig_bot_right_tex == null:
				var right_img := bimg.get_region(Rect2i(784, 0, 240, bh))
				if right_img.get_format() != Image.FORMAT_RGBA8:
					right_img.convert(Image.FORMAT_RGBA8)
				var dark_backing := Color(0.02, 0.02, 0.03, 1.0)
				for py in range(right_img.get_height()):
					for px in range(right_img.get_width()):
						var c := right_img.get_pixel(px, py)
						if c.r > 0.55 and c.b > 0.55 and c.g < 0.35:
							right_img.set_pixel(px, py, dark_backing)
				_orig_bot_right_tex = ImageTexture.create_from_image(right_img)


func _ensure_bottom_hud_segments() -> void:
	if bottom_bar == null or left_info == null or action_scroll == null or minimap == null:
		return
	var hbox := bottom_bar.get_node_or_null("HBox") as HBoxContainer
	if hbox == null:
		return
	if _bot_mid_orig_bg == null:
		# Uniform aspect-preserving 1997 Pharaoh relief background (tiles horizontally using the EXACT same
		# uniform scale factor s = height / 126.0 as the Minimap so Pharaohs never stretch/squash!)
		_bot_mid_orig_bg = Control.new()
		_bot_mid_orig_bg.name = "BotMidOrigBg"
		_bot_mid_orig_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_bot_mid_orig_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bot_mid_orig_bg.clip_contents = true
		_bot_mid_orig_bg.visible = false
		_bot_mid_orig_bg.draw.connect(_draw_bot_mid_orig_bg)
		bottom_bar.add_child(_bot_mid_orig_bg)
		bottom_bar.move_child(_bot_mid_orig_bg, 0)
		bottom_bar.resized.connect(func() -> void:
			if _bot_mid_orig_bg != null:
				_bot_mid_orig_bg.queue_redraw()
		)
	if _bot_left_orig_wrap == null:
		_bot_left_orig_wrap = PanelContainer.new()
		_bot_left_orig_wrap.name = "LeftOrigWrap"
		_bot_left_orig_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var l_idx := left_info.get_index()
		hbox.remove_child(left_info)
		left_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_bot_left_orig_wrap.add_child(left_info)
		hbox.add_child(_bot_left_orig_wrap)
		hbox.move_child(_bot_left_orig_wrap, l_idx)
	if _bot_mid_margin == null:
		_bot_mid_margin = MarginContainer.new()
		_bot_mid_margin.name = "MidActionMargin"
		_bot_mid_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bot_mid_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var a_idx := action_scroll.get_index()
		hbox.remove_child(action_scroll)
		action_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		action_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		action_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		action_scroll.custom_minimum_size = Vector2(120.0, 0.0)
		_bot_mid_margin.add_child(action_scroll)
		hbox.add_child(_bot_mid_margin)
		hbox.move_child(_bot_mid_margin, a_idx)
	if _minimap_orig_frame == null:
		_minimap_orig_frame = Control.new()
		_minimap_orig_frame.name = "MinimapOrigFrame"
		_minimap_orig_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_minimap_orig_frame.clip_contents = true
		var m_idx := minimap.get_index()
		hbox.remove_child(minimap)
		_minimap_orig_bg = TextureRect.new()
		_minimap_orig_bg.name = "MinimapOrigBg"
		_minimap_orig_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_minimap_orig_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_minimap_orig_bg.stretch_mode = TextureRect.STRETCH_SCALE
		_minimap_orig_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_minimap_orig_bg.visible = false
		_minimap_orig_frame.add_child(_minimap_orig_bg)
		_minimap_orig_frame.add_child(minimap)
		# Scoreboard Toggle Button tucked right at bottom-left of the Minimap frame (click = pin, hover = 4s afterglow!)
		_score_toggle_btn = Button.new()
		_score_toggle_btn.name = "ScoreToggleBtn"
		_score_toggle_btn.text = "★"
		_score_toggle_btn.tooltip_text = "Punktzahl aller Spieler ein-/ausblenden (Hovern = Vorschau)"
		_score_toggle_btn.anchor_left = 0.0
		_score_toggle_btn.anchor_right = 0.0
		_score_toggle_btn.anchor_top = 1.0
		_score_toggle_btn.anchor_bottom = 1.0
		_score_toggle_btn.offset_left = 6.0
		_score_toggle_btn.offset_right = 38.0
		_score_toggle_btn.offset_top = -36.0
		_score_toggle_btn.offset_bottom = -6.0
		_score_toggle_btn.pressed.connect(func() -> void:
			_score_pinned = not _score_pinned
			audio_mgr.play_sfx("UiClick")
			_update_score_overlay()
		)
		_score_toggle_btn.mouse_entered.connect(func() -> void:
			_score_hovering = true
			_score_hover_until_ms = Time.get_ticks_msec() + 4000
			_update_score_overlay()
		)
		_score_toggle_btn.mouse_exited.connect(func() -> void:
			_score_hovering = false
			_score_hover_until_ms = Time.get_ticks_msec() + 4000
		)
		_minimap_orig_frame.add_child(_score_toggle_btn)
		hbox.add_child(_minimap_orig_frame)
		hbox.move_child(_minimap_orig_frame, m_idx)


func _draw_bot_mid_orig_bg() -> void:
	if _bot_mid_orig_bg == null or _orig_bot_mid_tex == null:
		return
	var sz := _bot_mid_orig_bg.size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return
	# Exact uniform aspect-preserving scale factor shared identically with Minimap (s = bot_h / 126.0)!
	var src_w := float(_orig_bot_mid_tex.get_width())
	var src_h := maxf(float(_orig_bot_mid_tex.get_height()), 1.0)
	var s := sz.y / src_h
	var tile_w := src_w * s
	var tile_h := sz.y
	var start_x := _bot_left_orig_wrap.size.x if (_bot_left_orig_wrap != null and _bot_left_orig_wrap.size.x > 1.0) else 0.0
	var mod := Color(1.10, 1.07, 1.02, 1.0)
	# Cover any narrow gap on the far left just in case
	var x := start_x
	while x > 0.0:
		x -= tile_w
	while x < sz.x:
		_bot_mid_orig_bg.draw_texture_rect(_orig_bot_mid_tex, Rect2(x, 0.0, tile_w, tile_h), false, mod)
		x += tile_w


func _apply_hud_theme_styling() -> void:
	var orig := theme_loader.is_sandstone_hud()
	_ensure_bottom_hud_segments()
	if minimap != null:
		minimap.is_original_theme = orig
	if _top_bar_tex == null and top_bar_bg != null:
		_top_bar_tex = Panel.new()
		_top_bar_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		_top_bar_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_bar_bg.add_child(_top_bar_tex)
	var hbox := bottom_bar.get_node_or_null("HBox") as HBoxContainer if bottom_bar != null else null
	if orig:
		var hud_si := _current_orig_hud_style_index()
		var is_dark_orig := (hud_si == 2 or hud_si == 3)  # Babylonian Dark Stone & Asian Timber need bright text!
		_ensure_orig_hud_slices(hud_si)
		var top_tex: Texture2D = _orig_top_clean_tex if _orig_top_clean_tex != null else theme_loader.get_hud_style_texture("top", hud_si)
		var btn_tex := theme_loader.get_hud_style_texture("btn", hud_si)
		var btn_p_tex := theme_loader.get_hud_style_texture("btn_pressed", hud_si)
		var tex_mod := Color(1.06, 1.05, 1.03, 1.0) if hud_si == 1 else (Color(1.08, 1.06, 1.04, 1.0) if is_dark_orig else Color(1.10, 1.07, 1.02, 1.0))
		if _top_bar_tex != null:
			if top_tex != null:
				# Pure cropped 1997 strip: tile horizontally, stretch vertically -> ZERO stripe lines & ZERO ghost icons!
				var top_sb := StyleBoxTexture.new()
				top_sb.texture = top_tex
				var top_m := 12.0 if top_tex.get_height() >= 60 else 3.0
				top_sb.texture_margin_top = top_m
				top_sb.texture_margin_bottom = top_m
				top_sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
				top_sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
				top_sb.modulate_color = tex_mod
				_top_bar_tex.add_theme_stylebox_override("panel", top_sb)
			_top_bar_tex.visible = (top_tex != null)
		top_bar_bg.color = Color(0.22, 0.21, 0.20, 0.99) if hud_si == 2 else (Color(0.42, 0.30, 0.16, 0.99) if hud_si == 3 else (Color(0.80, 0.81, 0.82, 0.99) if hud_si == 1 else Color(0.88, 0.79, 0.62, 0.99)))
		if hbox != null:
			hbox.add_theme_constant_override("separation", 0)
		if _orig_bot_mid_tex != null and _bot_mid_orig_bg != null:
			var empty_bot := StyleBoxEmpty.new()
			bottom_bar.add_theme_stylebox_override("panel", empty_bot)
			_bot_mid_orig_bg.visible = true
			_bot_mid_orig_bg.queue_redraw()
		elif _orig_bot_mid_tex != null:
			var bot_sb := StyleBoxTexture.new()
			bot_sb.texture = _orig_bot_mid_tex
			bot_sb.modulate_color = tex_mod
			bot_sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
			bot_sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
			bottom_bar.add_theme_stylebox_override("panel", bot_sb)
		else:
			if _bot_mid_orig_bg != null:
				_bot_mid_orig_bg.visible = false
			bottom_bar.add_theme_stylebox_override("panel", _make_card_style(Color(0.88, 0.79, 0.62, 0.99), Color(0.42, 0.30, 0.14, 1.0), 3, 2))
		# TopBar 4-zone visual separation matching active 1997 culture/age palette!
		var z_bg_col := Color(0.14, 0.14, 0.15, 0.72) if hud_si == 2 else (Color(0.24, 0.16, 0.09, 0.68) if hud_si == 3 else (Color(0.76, 0.77, 0.79, 0.62) if hud_si == 1 else Color(0.84, 0.74, 0.54, 0.62)))
		var z_bd_col := Color(0.54, 0.46, 0.34, 0.90) if is_dark_orig else (Color(0.32, 0.34, 0.38, 0.90) if hud_si == 1 else Color(0.42, 0.29, 0.13, 0.90))
		var z_sb_sand := UiThemeManagerScript.make_flat(z_bg_col, z_bd_col, 1, 9, 2, 3)
		for zp in [_top_zone_res, _top_zone_age, _top_zone_clock]:
			if zp != null:
				zp.add_theme_stylebox_override("panel", z_sb_sand)
		if _top_btns_sep != null:
			_top_btns_sep.color = z_bd_col
		# Segment 1: Authentic 1997 carved left selection frame wrapping _sel_card_panel pixel-exact inside the recess!
		if _bot_left_orig_wrap != null:
			if _orig_bot_left_tex != null:
				var lsb := StyleBoxTexture.new()
				lsb.texture = _orig_bot_left_tex
				lsb.modulate_color = tex_mod
				var lm_scale := 4.0 if _orig_bot_left_tex.get_width() >= 400 else 1.0
				lsb.texture_margin_left = 8.0 * lm_scale
				lsb.texture_margin_right = 8.0 * lm_scale
				lsb.texture_margin_top = 9.0 * lm_scale
				lsb.texture_margin_bottom = 9.0 * lm_scale
				lsb.content_margin_left = 7.0
				lsb.content_margin_right = 6.0
				lsb.content_margin_top = 8.0
				lsb.content_margin_bottom = 7.0
				_bot_left_orig_wrap.add_theme_stylebox_override("panel", lsb)
			else:
				_bot_left_orig_wrap.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		if _sel_card_panel != null:
			# Recessed dark obsidian card sitting flush inside the carved 1997 stone bevels (zero double border!)
			var inset_sb := StyleBoxFlat.new()
			inset_sb.bg_color = Color(0.045, 0.04, 0.035, 0.97)
			inset_sb.set_border_width_all(0)
			inset_sb.set_corner_radius_all(0)
			_sel_card_panel.add_theme_stylebox_override("panel", inset_sb)
		# Segment 3: Authentic 1997 right minimap housing (240x126 aspect locked, cutout anchored at exact 12..231, 7..116!)
		if _minimap_orig_bg != null:
			_minimap_orig_bg.texture = _orig_bot_right_tex
			_minimap_orig_bg.modulate = tex_mod
			_minimap_orig_bg.visible = (_orig_bot_right_tex != null)
		if minimap != null:
			if _orig_bot_right_tex != null:
				minimap.anchor_left = 12.0 / 240.0
				minimap.anchor_right = 231.0 / 240.0
				minimap.anchor_top = 7.0 / 126.0
				minimap.anchor_bottom = 116.0 / 126.0
				minimap.offset_left = 0.0
				minimap.offset_right = 0.0
				minimap.offset_top = 0.0
				minimap.offset_bottom = 0.0
			else:
				minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
			minimap.queue_redraw()
		var orig_txt_col := Color(0.97, 0.93, 0.80) if is_dark_orig else Color(0.05, 0.02, 0.0)
		var orig_shd_col := Color(0.0, 0.0, 0.0, 0.92) if is_dark_orig else Color(1.0, 0.97, 0.86, 0.90)
		var orig_out_col := Color(0.04, 0.03, 0.02, 0.90) if is_dark_orig else Color(0.97, 0.92, 0.79, 0.88)
		for k in _res_val_labels:
			var rlbl := _res_val_labels[k] as Label
			rlbl.add_theme_color_override("font_color", orig_txt_col)
			rlbl.add_theme_color_override("font_shadow_color", orig_shd_col)
			rlbl.add_theme_color_override("font_outline_color", orig_out_col)
			rlbl.add_theme_constant_override("outline_size", 2)
			rlbl.add_theme_constant_override("shadow_offset_x", 1)
			rlbl.add_theme_constant_override("shadow_offset_y", 1)
		selection_label.add_theme_color_override("font_color", Color(0.98, 0.91, 0.68))
		selection_label.add_theme_constant_override("outline_size", 0)
		hint_label.add_theme_color_override("font_color", Color(0.88, 0.84, 0.74))
		hint_label.add_theme_constant_override("outline_size", 0)
		if _sel_stats_lbl != null:
			_sel_stats_lbl.add_theme_color_override("font_color", Color(0.94, 0.90, 0.80))
			_sel_stats_lbl.add_theme_constant_override("outline_size", 0)
		for b in [idle_btn, speed_btn, pause_btn, _autofarm_btn, tech_btn, diplo_btn, theme_btn, _theme_drop_btn, music_btn, new_game_btn, mp_toggle_btn, _settings_btn]:
			if b != null and not _is_touch_ui:
				UiThemeManagerScript.clear_stale_control_overrides(b)
				var hpad := 7 if b == _theme_drop_btn else 11
				if btn_tex != null:
					# Authentic 1997 design: hover keeps identical brightness & expands uniformly by +3px on ALL 4 sides!
					var bm := 16 if btn_tex.get_height() >= 60 else 4
					var st_n := UiThemeManagerScript.make_tex(btn_tex, tex_mod, bm, hpad, 3, 0.0)
					var st_h := UiThemeManagerScript.make_tex(btn_tex, tex_mod, bm, hpad, 3, UiThemeManagerScript.HOVER_EXPAND_PX)
					var st_p := UiThemeManagerScript.make_tex(btn_p_tex if btn_p_tex != null else btn_tex, Color(0.92, 0.88, 0.82, 1.0), bm, hpad, 3, 0.0)
					b.add_theme_stylebox_override("normal", st_n)
					b.add_theme_stylebox_override("hover", st_h)
					b.add_theme_stylebox_override("focus", st_n)
					b.add_theme_stylebox_override("pressed", st_p)
				else:
					var st_f := UiThemeManagerScript.make_flat(Color(0.88, 0.79, 0.60, 0.99), Color(0.38, 0.26, 0.12, 1.0), 2, hpad, 3, 3, 0.0)
					var st_fh := UiThemeManagerScript.make_flat(Color(0.88, 0.79, 0.60, 0.99), Color(0.38, 0.26, 0.12, 1.0), 2, hpad, 3, 3, UiThemeManagerScript.HOVER_EXPAND_PX)
					var st_fp := UiThemeManagerScript.make_flat(Color(0.76, 0.66, 0.48, 1.0), Color(0.28, 0.18, 0.08, 1.0), 2, hpad, 3, 3, 0.0)
					b.add_theme_stylebox_override("normal", st_f)
					b.add_theme_stylebox_override("hover", st_fh)
					b.add_theme_stylebox_override("focus", st_f)
					b.add_theme_stylebox_override("pressed", st_fp)
				b.add_theme_color_override("font_color", orig_txt_col)
				b.add_theme_color_override("font_hover_color", orig_txt_col)
				b.add_theme_color_override("font_pressed_color", orig_txt_col)
				b.add_theme_color_override("font_focus_color", orig_txt_col)
		if hover_panel != null and hover_label != null:
			hover_panel.add_theme_stylebox_override("panel", _make_button_style(Color(0.14, 0.13, 0.12, 0.97) if is_dark_orig else Color(0.93, 0.87, 0.72, 0.98), z_bd_col, 2, 8, 5))
			hover_label.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82) if is_dark_orig else Color(0.06, 0.03, 0.01))
	else:
		# Sleek dark ancient bronze-gold palette for 0 A.D. / Enhanced HQ / Classic Pixel (strictly zero 1997 leftovers!)
		if _top_bar_tex != null:
			_top_bar_tex.visible = false
		if _bot_mid_orig_bg != null:
			_bot_mid_orig_bg.visible = false
		top_bar_bg.color = Color(0.09, 0.075, 0.06, 0.96)
		var z_sb_dk := UiThemeManagerScript.make_flat(Color(0.14, 0.115, 0.085, 0.92), Color(0.58, 0.46, 0.24, 0.85), 1, 9, 2, 4)
		for zp in [_top_zone_res, _top_zone_age, _top_zone_clock]:
			if zp != null:
				zp.add_theme_stylebox_override("panel", z_sb_dk)
		if _top_btns_sep != null:
			_top_btns_sep.color = Color(0.68, 0.54, 0.28, 0.75)
		if hbox != null:
			hbox.add_theme_constant_override("separation", 10)
		bottom_bar.add_theme_stylebox_override("panel", _make_button_style(Color(0.09, 0.075, 0.06, 0.96), Color(0.76, 0.60, 0.30, 1.0), 2, 10, 8))
		if _bot_left_orig_wrap != null:
			_bot_left_orig_wrap.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		if _sel_card_panel != null:
			_sel_card_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.065, 0.05, 0.95), Color(0.62, 0.46, 0.24, 1.0), 2, 5))
		if _minimap_orig_bg != null:
			_minimap_orig_bg.visible = false
		if minimap != null:
			minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
			minimap.queue_redraw()
		for k in _res_val_labels:
			var rlbl := _res_val_labels[k] as Label
			rlbl.add_theme_color_override("font_color", Color(0.96, 0.91, 0.78))
			rlbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
			rlbl.add_theme_constant_override("outline_size", 0)
		selection_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.55))
		selection_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
		selection_label.add_theme_constant_override("outline_size", 0)
		hint_label.add_theme_color_override("font_color", Color(0.82, 0.79, 0.72))
		hint_label.add_theme_constant_override("outline_size", 0)
		if _sel_stats_lbl != null:
			_sel_stats_lbl.add_theme_color_override("font_color", Color(0.93, 0.90, 0.82))
			_sel_stats_lbl.add_theme_constant_override("outline_size", 0)
		for b in [idle_btn, speed_btn, pause_btn, _autofarm_btn, tech_btn, diplo_btn, theme_btn, _theme_drop_btn, music_btn, new_game_btn, mp_toggle_btn, _settings_btn]:
			if b != null and not _is_touch_ui:
				UiThemeManagerScript.clear_stale_control_overrides(b)
				var hpad := 7 if b == _theme_drop_btn else 11
				var dk_n := UiThemeManagerScript.make_flat(Color(0.17, 0.14, 0.10, 0.96), Color(0.70, 0.56, 0.30, 0.95), 2, hpad, 3, 4)
				var dk_h := UiThemeManagerScript.make_flat(Color(0.28, 0.22, 0.15, 0.98), Color(0.96, 0.80, 0.40, 1.0), 2, hpad, 3, 4)
				var dk_p := UiThemeManagerScript.make_flat(Color(0.36, 0.28, 0.16, 1.0), Color(1.0, 0.88, 0.48, 1.0), 2, hpad, 3, 4)
				b.add_theme_stylebox_override("normal", dk_n)
				b.add_theme_stylebox_override("hover", dk_h)
				b.add_theme_stylebox_override("focus", dk_h)
				b.add_theme_stylebox_override("pressed", dk_p)
				b.add_theme_color_override("font_color", Color(0.96, 0.93, 0.85))
				b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.90))
				b.add_theme_color_override("font_pressed_color", Color(1.0, 0.95, 0.78))
				b.add_theme_color_override("font_focus_color", Color(0.96, 0.93, 0.85))
		if hover_panel != null and hover_label != null:
			hover_panel.add_theme_stylebox_override("panel", _make_button_style(Color(0.10, 0.09, 0.07, 0.95), Color(0.76, 0.62, 0.32, 0.95), 2, 8, 5))
			hover_label.add_theme_color_override("font_color", Color(0.96, 0.93, 0.85))
	if _is_touch_ui:
		var stone_tex := theme_loader.get_hud_texture("hud_btn_1997") if orig else null
		for b in [_mobile_base_btn, _mobile_menu_btn, idle_btn, speed_btn, pause_btn]:
			if b == null:
				continue
			UiThemeManagerScript.clear_stale_control_overrides(b)
			if orig and stone_tex != null:
				var st_n := UiThemeManagerScript.make_tex(stone_tex, Color(1.10, 1.06, 0.98, 1.0), 4, 10, 6)
				b.add_theme_stylebox_override("normal", st_n)
				b.add_theme_stylebox_override("hover", st_n)
				b.add_theme_stylebox_override("pressed", st_n)
				b.add_theme_stylebox_override("focus", st_n)
				b.add_theme_color_override("font_color", Color(0.05, 0.02, 0.0))
			else:
				var dk_m := UiThemeManagerScript.make_flat(Color(0.16, 0.13, 0.10, 0.94), Color(0.72, 0.58, 0.30, 0.95), 2, 12, 8, 4)
				b.add_theme_stylebox_override("normal", dk_m)
				b.add_theme_stylebox_override("hover", dk_m)
				b.add_theme_stylebox_override("pressed", dk_m)
				b.add_theme_stylebox_override("focus", dk_m)
				b.add_theme_color_override("font_color", Color(0.96, 0.93, 0.86))
	if _paused and pause_btn != null:
		pause_btn.add_theme_stylebox_override("normal", _make_button_style(Color(0.68, 0.44, 0.08, 0.98), Color(1.0, 0.86, 0.34, 1.0), 2, 10, 4))
		pause_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.88))


func _apply_unified_ui_theme() -> void:
	ui_theme_provider.sync_from(theme_loader, _colorblind_mode)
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
	if _top_btn_bar != null:
		_top_btn_bar.theme = th
	if _mp_slots_frame != null:
		_mp_slots_frame.add_theme_stylebox_override("panel", inner_sb)
	if _assets_import_prog_panel != null:
		_assets_import_prog_panel.add_theme_stylebox_override("panel", inner_sb)
	if _summary_chart != null and _summary_chart.has_method("set_light_theme"):
		_summary_chart.set_light_theme(orig)
	if _history_chart != null and _history_chart.has_method("set_light_theme"):
		_history_chart.set_light_theme(orig)

	var click_cb := func() -> void: audio_mgr.play_sfx("UiClick")
	for modal in _all_modals:
		if modal != null:
			UiThemeManagerScript.clear_stale_control_overrides(modal)
			modal.theme = th
			modal.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(modal)
			UiThemeManagerScript.wire_button_click_sfx(modal, click_cb)
	for extra_panel in [_resign_confirm_panel, _theme_quick_panel, _postgame_bar, _pause_overlay_panel, _chat_cmds_panel]:
		if extra_panel != null:
			UiThemeManagerScript.clear_stale_control_overrides(extra_panel)
			extra_panel.theme = th
			extra_panel.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(extra_panel)
			UiThemeManagerScript.wire_button_click_sfx(extra_panel, click_cb)
	if _menu_corner_top_right != null:
		UiThemeManagerScript.clear_stale_control_overrides(_menu_corner_top_right)
		_menu_corner_top_right.theme = th
		UiThemeManagerScript.wire_button_click_sfx(_menu_corner_top_right, click_cb)
	if _menu_bot_left != null:
		UiThemeManagerScript.clear_stale_control_overrides(_menu_bot_left)
		_menu_bot_left.theme = th
		UiThemeManagerScript.wire_button_click_sfx(_menu_bot_left, click_cb)
	if _menu_layer != null:
		_menu_layer.theme = th
		UiThemeManagerScript.wire_button_click_sfx(_menu_layer, click_cb)
	if _loading_layer != null:
		_loading_layer.theme = th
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
	for sl in [_settings_music_slider, _settings_sfx_slider, _settings_hud_zoom_slider, _settings_chunk_budget_slider, _settings_edge_scroll_slider]:
		if sl != null:
			sl.set_theme_style(orig, _effective_hud_zoom())
	_render_update_notes_markdown()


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


func _build_discreet_chat_bar() -> void:
	_chat_bar_panel = PanelContainer.new()
	_chat_bar_panel.visible = false
	_chat_bar_panel.anchor_left = 0.0
	_chat_bar_panel.anchor_right = 0.0
	_chat_bar_panel.anchor_top = 1.0
	_chat_bar_panel.anchor_bottom = 1.0
	_chat_bar_panel.offset_left = 12.0
	_chat_bar_panel.offset_right = 560.0
	_chat_bar_panel.offset_top = -268.0
	_chat_bar_panel.offset_bottom = -188.0
	_chat_bar_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.05, 0.94), Color(0.78, 0.62, 0.32, 0.95), 2, 5))
	canvas_layer.add_child(_chat_bar_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_chat_bar_panel.add_child(v)

	# Row 1: Chat input + Senden button (fixed top row — never jumps when taunt preview updates!)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)

	var lbl := Label.new()
	lbl.text = "Chat:"
	lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48))
	h.add_child(lbl)

	_chat_bar_input = LineEdit.new()
	_chat_bar_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_bar_input.placeholder_text = "Nachricht oder Taunt (1–25) eingeben…" if _is_touch_ui else "Nachricht oder Taunt (1–25) eingeben… [Enter]"
	_chat_bar_input.text_changed.connect(func(txt: String) -> void:
		var t := txt.strip_edges()
		if t.is_valid_int():
			var tid := int(t)
			if TAUNT_TEXTS.has(tid):
				_chat_preview_lbl.text = "Taunt #%d: „%s“" % [tid, str(TAUNT_TEXTS[tid])]
				_chat_preview_lbl.add_theme_color_override("font_color", Color(0.62, 0.92, 1.0))
				return
		_chat_preview_lbl.text = "Tipp: 1–25 für Taunts"
		_chat_preview_lbl.add_theme_color_override("font_color", Color(0.66, 0.63, 0.56, 0.80))
	)
	_chat_bar_input.text_submitted.connect(func(txt: String) -> void:
		_submit_cheat_code(txt)
		_chat_bar_input.text = ""
		_reset_chat_preview_label()
		_chat_bar_panel.visible = false
		if _chat_cmds_panel != null:
			_chat_cmds_panel.visible = false
		_chat_last_msg_ms = Time.get_ticks_msec()
		_sync_chat_feed_layout()
		_scroll_chat_to_bottom()
	)
	h.add_child(_chat_bar_input)

	_chat_send_btn = Button.new()
	_chat_send_btn.text = "Senden"
	_chat_send_btn.pressed.connect(func() -> void:
		_submit_cheat_code(_chat_bar_input.text)
		_chat_bar_input.text = ""
		_reset_chat_preview_label()
		_chat_bar_panel.visible = false
		if _chat_cmds_panel != null:
			_chat_cmds_panel.visible = false
		_chat_last_msg_ms = Time.get_ticks_msec()
		_sync_chat_feed_layout()
		_scroll_chat_to_bottom()
	)
	h.add_child(_chat_send_btn)

	# Row 2 (BELOW input row so chat input never shifts!): Taunt preview left + Commands Popup button right under Senden!
	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 6)
	v.add_child(sub_row)

	_chat_preview_lbl = Label.new()
	_chat_preview_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_preview_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_chat_preview_lbl.clip_text = true
	_chat_preview_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_reset_chat_preview_label()
	sub_row.add_child(_chat_preview_lbl)

	_chat_cmds_btn = Button.new()
	_chat_cmds_btn.text = "Befehle ▾"
	_chat_cmds_btn.tooltip_text = "Verfügbare Chat-Befehle nach Kategorie anzeigen"
	_chat_cmds_btn.pressed.connect(func() -> void:
		if _chat_cmds_panel != null:
			_chat_cmds_panel.visible = not _chat_cmds_panel.visible
			if _chat_cmds_panel.visible:
				_sync_chat_feed_layout()
				_chat_cmds_panel.move_to_front()
	)
	sub_row.add_child(_chat_cmds_btn)

	_build_chat_commands_popup()


func _reset_chat_preview_label() -> void:
	if _chat_preview_lbl == null:
		return
	_chat_preview_lbl.text = "Tipp: 1–25 für Taunts"
	_chat_preview_lbl.add_theme_color_override("font_color", Color(0.66, 0.63, 0.56, 0.80))


func _build_chat_commands_popup() -> void:
	_chat_cmds_panel = PanelContainer.new()
	_chat_cmds_panel.visible = false
	_chat_cmds_panel.anchor_left = 0.0
	_chat_cmds_panel.anchor_right = 0.0
	_chat_cmds_panel.anchor_top = 1.0
	_chat_cmds_panel.anchor_bottom = 1.0
	_chat_cmds_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.09, 0.08, 0.06, 0.97), Color(0.84, 0.68, 0.34, 0.98), 2, 6))
	canvas_layer.add_child(_chat_cmds_panel)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	_chat_cmds_panel.add_child(m)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 6)
	m.add_child(pv)

	var hdr := HBoxContainer.new()
	pv.add_child(hdr)
	var title := Label.new()
	title.text = "Chat-Befehle"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var xbtn := Button.new()
	xbtn.text = "✕"
	xbtn.pressed.connect(func() -> void: _chat_cmds_panel.visible = false)
	hdr.add_child(xbtn)

	_chat_cmds_tabs = TabContainer.new()
	_chat_cmds_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_cmds_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_child(_chat_cmds_tabs)

	# Kategorie 1: Taunts (weitere Kategorien lassen sich hier einfach als weitere Tabs ergänzen)
	var t_scroll := ScrollContainer.new()
	t_scroll.name = "Taunts"
	t_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	t_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_cmds_tabs.add_child(t_scroll)

	var t_list := VBoxContainer.new()
	t_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_list.add_theme_constant_override("separation", 3)
	t_scroll.add_child(t_list)

	var ids := TAUNT_TEXTS.keys()
	ids.sort()
	for tid in ids:
		var tbtn := Button.new()
		tbtn.text = "%2d — %s" % [int(tid), str(TAUNT_TEXTS[tid])]
		tbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.clip_text = true
		tbtn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tbtn.tooltip_text = "Klicken zum Senden von Taunt #%d" % int(tid)
		var captured_id := int(tid)
		tbtn.pressed.connect(func() -> void:
			_submit_cheat_code(str(captured_id))
			_chat_cmds_panel.visible = false
			if _chat_bar_input != null:
				_chat_bar_input.text = ""
				_chat_bar_input.grab_focus()
			_reset_chat_preview_label()
			_chat_last_msg_ms = Time.get_ticks_msec()
			_scroll_chat_to_bottom()
		)
		t_list.add_child(tbtn)


func _open_discreet_chat_bar() -> void:
	if _chat_bar_panel == null or _chat_bar_input == null:
		return
	_close_all_modals()
	_chat_bar_panel.visible = true
	_chat_bar_input.text = ""
	_reset_chat_preview_label()
	_sync_chat_feed_layout()
	if _chat_feed_panel != null:
		_chat_feed_panel.visible = true
	_scroll_chat_to_bottom()
	_chat_bar_input.grab_focus()


func _scroll_chat_to_bottom() -> void:
	if _chat_feed_scroll == null:
		return
	call_deferred("_do_scroll_chat_to_bottom")


func _do_scroll_chat_to_bottom() -> void:
	if _chat_feed_scroll == null or not is_instance_valid(_chat_feed_scroll):
		return
	var vbar := _chat_feed_scroll.get_v_scroll_bar()
	if vbar != null:
		_chat_feed_scroll.scroll_vertical = int(ceil(vbar.max_value))


func _build_debug_insights_overlay() -> void:
	_debug_panel = PanelContainer.new()
	_debug_panel.visible = false
	_debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_panel.anchor_left = 1.0
	_debug_panel.anchor_right = 1.0
	_debug_panel.anchor_top = 0.0
	_debug_panel.anchor_bottom = 0.0
	_debug_panel.offset_left = -310.0
	_debug_panel.offset_right = -10.0
	_debug_panel.offset_top = 48.0
	_debug_panel.offset_bottom = 228.0
	_debug_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.03, 0.05, 0.07, 0.84), Color(0.32, 0.78, 0.92, 0.80), 1, 5))
	canvas_layer.add_child(_debug_panel)

	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	_debug_panel.add_child(m)

	_debug_lbl = Label.new()
	_debug_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_lbl.add_theme_font_size_override("font_size", 12)
	_debug_lbl.add_theme_color_override("font_color", Color(0.74, 0.96, 1.0))
	m.add_child(_debug_lbl)


func _set_debug_overlay(enabled: bool) -> void:
	_debug_overlay_visible = enabled
	if _debug_panel != null:
		_debug_panel.visible = enabled and (_app_screen == AppScreen.IN_GAME)
	if _settings_debug_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_debug_btn, enabled)


func _update_debug_insights(delta: float) -> void:
	if _debug_lbl == null:
		return
	var fps := Engine.get_frames_per_second()
	var frame_ms := delta * 1000.0
	var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var u_cnt: int = _latest_snapshot.get("units", []).size()
	var b_cnt: int = _latest_snapshot.get("buildings", []).size()
	var r_cnt: int = _latest_snapshot.get("resources", []).size() + _latest_snapshot.get("static_resources", []).size()
	var mgen := str(_latest_snapshot.get("map_generator", "ModernNoise"))
	var insights_hdr := "PERFORMANCE INSIGHTS"
	_debug_lbl.text = "%s\nFPS: %d  (%.1f ms/Frame)\nDraw: %.2f ms | Snap: %.2f ms\nChunks: %d sichtbar / %d Cache (%d neu)\nEntities: %d gez. (U:%d B:%d R:%d)\nSim-Tick: %d | Zoom: %.2fx\nMap: %dx%d (%s)\nTheme: %s | RAM: %.1f MB" % [
		insights_hdr,
		fps, frame_ms,
		renderer.perf_draw_ms, _perf_parse_ms,
		renderer.perf_chunks_drawn, renderer.perf_chunks_cached, renderer.perf_chunks_baked_last,
		renderer.perf_entities_drawn, u_cnt, b_cnt, r_cnt,
		_last_fetched_tick, camera.zoom.x,
		renderer.map_width, renderer.map_height, mgen,
		theme_loader.active_theme, mem_mb,
	]


func _build_chat_feed_overlay() -> void:
	_chat_feed_panel = PanelContainer.new()
	_chat_feed_panel.visible = false
	_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_panel.anchor_left = 0.0
	_chat_feed_panel.anchor_right = 0.0
	_chat_feed_panel.anchor_top = 0.0
	_chat_feed_panel.anchor_bottom = 0.0
	_chat_feed_panel.offset_left = 12.0
	_chat_feed_panel.offset_top = 48.0
	_chat_feed_panel.offset_right = 560.0
	_chat_feed_panel.offset_bottom = 178.0
	_chat_feed_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.06, 0.05, 0.04, 0.78), Color(0.66, 0.52, 0.28, 0.60), 1, 6))
	canvas_layer.add_child(_chat_feed_panel)

	_chat_feed_margin = MarginContainer.new()
	_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_margin.add_theme_constant_override("margin_left", 10)
	_chat_feed_margin.add_theme_constant_override("margin_right", 10)
	_chat_feed_margin.add_theme_constant_override("margin_top", 6)
	_chat_feed_margin.add_theme_constant_override("margin_bottom", 6)
	_chat_feed_panel.add_child(_chat_feed_margin)

	_chat_feed_scroll = ScrollContainer.new()
	_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chat_feed_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_chat_feed_scroll.scroll_deadzone = 6
	_chat_feed_scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if not _is_chat_bar_open():
			return
		var vbar := _chat_feed_scroll.get_v_scroll_bar()
		if vbar == null:
			return
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_chat_feed_scroll.scroll_vertical = maxi(0, _chat_feed_scroll.scroll_vertical - int(round(36.0 * _effective_hud_zoom())))
				_chat_feed_scroll.accept_event()
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_chat_feed_scroll.scroll_vertical = mini(int(ceil(vbar.max_value)), _chat_feed_scroll.scroll_vertical + int(round(36.0 * _effective_hud_zoom())))
				_chat_feed_scroll.accept_event()
		elif ev is InputEventScreenDrag:
			var sd := ev as InputEventScreenDrag
			_chat_feed_scroll.scroll_vertical = clampi(_chat_feed_scroll.scroll_vertical - int(round(sd.relative.y)), 0, int(ceil(vbar.max_value)))
			_chat_feed_scroll.accept_event()
	)
	_chat_feed_margin.add_child(_chat_feed_scroll)

	_chat_feed_lbl = RichTextLabel.new()
	_chat_feed_lbl.bbcode_enabled = true
	_chat_feed_lbl.fit_content = true
	_chat_feed_lbl.scroll_active = false
	_chat_feed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	_chat_feed_lbl.add_theme_font_size_override("normal_font_size", 14)
	_chat_feed_scroll.add_child(_chat_feed_lbl)


func _build_score_overlay() -> void:
	_score_panel = PanelContainer.new()
	_score_panel.visible = false
	_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_panel.anchor_left = 1.0
	_score_panel.anchor_right = 1.0
	_score_panel.anchor_top = 1.0
	_score_panel.anchor_bottom = 1.0
	_score_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.05, 0.04, 0.03, 0.84), Color(0.84, 0.68, 0.34, 0.85), 1, 6))
	canvas_layer.add_child(_score_panel)

	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	_score_panel.add_child(m)

	_score_lbl = RichTextLabel.new()
	_score_lbl.bbcode_enabled = true
	_score_lbl.fit_content = true
	_score_lbl.scroll_active = false
	_score_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_score_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(_score_lbl)


func _update_score_overlay() -> void:
	if _score_panel == null or _score_lbl == null:
		return
	var show_now := _app_screen == AppScreen.IN_GAME and not _latest_snapshot.is_empty() and (_score_pinned or _score_hovering or Time.get_ticks_msec() < _score_hover_until_ms)
	_score_panel.visible = show_now
	if _score_toggle_btn != null:
		_score_toggle_btn.text = "★" if _score_pinned else "☆"
	if not show_now:
		return
	var players: Array = _latest_snapshot.get("players", []).duplicate()
	players.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0))
	)
	var lines: Array[String] = ["[b][color=#f6d776]Punktestand[/color][/b]"]
	var plain_lines: Array[String] = ["Punktestand"]
	for p in players:
		var rgb: Array = p.get("color_rgb", [220, 220, 220])
		var col := Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0)
		var hex := col.to_html(false)
		var raw_name := str(p.get("username", "Spieler"))
		var pname := raw_name.replace("[", "[lb]").replace("]", "[rb]")
		var sc := int(p.get("score", 0))
		var def := bool(p.get("defeated", false))
		var team := int(p.get("team", 1))
		if def:
			lines.append("[color=#777777]✕ %s (T%d): %d[/color]" % [pname, team, sc])
			plain_lines.append("✕ %s (T%d): %d" % [raw_name, team, sc])
		else:
			lines.append("[color=#%s]■[/color] [b]%s[/b] [color=#c8bfa8](T%d)[/color]  [color=#f6d776]%d[/color]" % [hex, pname, team, sc])
			plain_lines.append("■ %s (T%d)  %d" % [raw_name, team, sc])
	_score_lbl.text = "\n".join(lines)
	var z := _effective_hud_zoom()
	var sfs := int(round(12.5 * z))
	var fnt: Font = _score_lbl.get_theme_font("normal_font")
	var max_line_w := roundf(180.0 * z)
	if fnt != null:
		for pl in plain_lines:
			max_line_w = maxf(max_line_w, fnt.get_string_size(pl, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs + 1).x)
	var bot_h := -bottom_bar.offset_top if bottom_bar != null else roundf(188.0 * _hud_bar_zoom())
	var max_sw := maxf(260.0, get_viewport_rect().size.x * 0.72)
	var pw := clampf(ceilf(max_line_w + roundf(36.0 * z)), roundf(220.0 * z), max_sw)
	_score_panel.custom_minimum_size = Vector2(pw, 0.0)
	_score_panel.reset_size()
	var ph := maxf(_score_panel.size.y, 40.0)
	_score_panel.offset_right = -10.0
	_score_panel.offset_left = -(pw + 10.0)
	_score_panel.offset_bottom = -(bot_h + 8.0)
	_score_panel.offset_top = -(bot_h + 8.0 + ph)


func _sync_chat_feed_layout() -> void:
	if _chat_feed_panel == null or _chat_feed_scroll == null or _chat_feed_lbl == null:
		return
	var z := _effective_hud_zoom()
	var top_h := top_bar_bg.offset_bottom if top_bar_bg != null else roundf(44.0 * _hud_bar_zoom())
	var bot_h := -bottom_bar.offset_top if bottom_bar != null else roundf(188.0 * _hud_bar_zoom())
	var vp_sz := get_viewport_rect().size
	var chat_w := clampf(roundf(440.0 * z), 320.0, maxf(320.0, vp_sz.x - 24.0))
	var bar_h := roundf(74.0 * z)
	_chat_feed_panel.offset_left = 12.0
	_chat_feed_panel.offset_right = 12.0 + chat_w
	_chat_feed_lbl.add_theme_font_size_override("normal_font_size", int(round(13.0 * z)))
	if _chat_bar_panel != null:
		_chat_bar_panel.offset_left = 12.0
		_chat_bar_panel.offset_right = 12.0 + chat_w
		_chat_bar_panel.offset_bottom = -(bot_h + 6.0)
		_chat_bar_panel.offset_top = -(bot_h + 6.0 + bar_h)
		if _chat_bar_input != null:
			_chat_bar_input.add_theme_font_size_override("font_size", int(round(13.0 * z)))
		if _chat_preview_lbl != null:
			_chat_preview_lbl.add_theme_font_size_override("font_size", int(round(12.0 * z)))
		var act_btn_w := roundf(88.0 * z)
		if _chat_send_btn != null:
			_chat_send_btn.custom_minimum_size = Vector2(act_btn_w, 0.0)
			_chat_send_btn.add_theme_font_size_override("font_size", int(round(13.0 * z)))
		if _chat_cmds_btn != null:
			_chat_cmds_btn.custom_minimum_size = Vector2(act_btn_w, 0.0)
			_chat_cmds_btn.add_theme_font_size_override("font_size", int(round(12.0 * z)))
	if _chat_cmds_panel != null:
		var cw := clampf(roundf(340.0 * z), 260.0, maxf(260.0, vp_sz.x - 24.0))
		var ch := clampf(roundf(290.0 * z), 200.0, maxf(200.0, vp_sz.y - top_h - bot_h - bar_h - 24.0))
		var cleft := minf(12.0 + chat_w - cw, maxf(12.0, vp_sz.x - cw - 12.0))
		cleft = maxf(12.0, cleft)
		_chat_cmds_panel.offset_left = cleft
		_chat_cmds_panel.offset_right = cleft + cw
		_chat_cmds_panel.offset_bottom = -(bot_h + 10.0 + bar_h)
		_chat_cmds_panel.offset_top = -(bot_h + 10.0 + bar_h + ch)
	var expanded := _is_chat_bar_open()
	if expanded:
		var feed_h := clampf(roundf(200.0 * z), 140.0, maxf(140.0, vp_sz.y - top_h - bot_h - bar_h - 32.0))
		_chat_feed_panel.anchor_top = 1.0
		_chat_feed_panel.anchor_bottom = 1.0
		_chat_feed_panel.offset_bottom = -(bot_h + 10.0 + bar_h)
		_chat_feed_panel.offset_top = -(bot_h + 10.0 + bar_h + feed_h)
		_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		if _chat_feed_margin != null:
			_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_PASS
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
		_chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		_chat_feed_lbl.scroll_active = false
		_chat_feed_lbl.fit_content = true
		_chat_feed_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_scroll_chat_to_bottom()
	else:
		_chat_feed_panel.anchor_top = 0.0
		_chat_feed_panel.anchor_bottom = 0.0
		_chat_feed_panel.offset_top = top_h + 6.0
		_chat_feed_panel.offset_bottom = top_h + 6.0 + roundf(120.0 * z)
		_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _chat_feed_margin != null:
			_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_lbl.scroll_active = false
		_chat_feed_lbl.fit_content = true
		_scroll_chat_to_bottom()


func _build_intro_video_screen() -> void:
	_intro_layer = Control.new()
	_intro_layer.visible = false
	_intro_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_layer.add_child(_intro_layer)

	var black_bg := ColorRect.new()
	black_bg.color = Color(0.0, 0.0, 0.0, 1.0)
	black_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro_layer.add_child(black_bg)

	_intro_video = VideoStreamPlayer.new()
	_intro_video.expand = true
	_intro_video.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro_video.finished.connect(_finish_intro_video)
	_intro_layer.add_child(_intro_video)
	_intro_hint_lbl = null


func _build_loading_screen() -> void:
	_loading_layer = Control.new()
	_loading_layer.visible = false
	_loading_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_layer.add_child(_loading_layer)

	var fallback_bg := ColorRect.new()
	fallback_bg.color = Color(0.08, 0.06, 0.04, 1.0)
	fallback_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_layer.add_child(fallback_bg)

	_loading_bg = TextureRect.new()
	_loading_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loading_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_loading_layer.add_child(_loading_bg)

	var scrim := ColorRect.new()
	scrim.color = Color(0.04, 0.03, 0.02, 0.42)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_layer.add_child(scrim)

	var card := PanelContainer.new()
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 1.0
	card.anchor_bottom = 1.0
	card.offset_left = -360.0
	card.offset_right = 360.0
	card.offset_top = -188.0
	card.offset_bottom = -28.0
	card.add_theme_stylebox_override("panel", _make_card_style(Color(0.09, 0.07, 0.05, 0.90), Color(0.84, 0.68, 0.34, 1.0), 2, 10))
	_loading_layer.add_child(card)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 14)
	card.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	m.add_child(vbox)

	_loading_title_lbl = Label.new()
	_loading_title_lbl.text = "AGE OF EMPIRES — WIRD GELADEN..."
	_loading_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_title_lbl.add_theme_font_size_override("font_size", 22)
	_loading_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.48))
	vbox.add_child(_loading_title_lbl)

	_loading_bar = ProgressBar.new()
	_loading_bar.min_value = 0.0
	_loading_bar.max_value = 100.0
	_loading_bar.value = 35.0
	_loading_bar.custom_minimum_size = Vector2(0, 22)
	var bar_bg := _make_card_style(Color(0.16, 0.13, 0.09, 1.0), Color(0.65, 0.52, 0.26, 1.0), 1, 4)
	var bar_fill := _make_card_style(Color(0.84, 0.64, 0.22, 1.0), Color(1.0, 0.88, 0.48, 1.0), 1, 4)
	_loading_bar.add_theme_stylebox_override("background", bar_bg)
	_loading_bar.add_theme_stylebox_override("fill", bar_fill)
	vbox.add_child(_loading_bar)

	_loading_tip_lbl = Label.new()
	_loading_tip_lbl.text = LOADING_TIPS[0]
	_loading_tip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_loading_tip_lbl.add_theme_color_override("font_color", Color(0.92, 0.89, 0.82))
	vbox.add_child(_loading_tip_lbl)

	var skip_lbl := Label.new()
	skip_lbl.text = "Tippen zum sofortigen Überspringen" if _is_touch_ui else "Beliebige Taste / Klick zum sofortigen Überspringen"
	skip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	skip_lbl.add_theme_color_override("font_color", Color(0.75, 0.70, 0.58))
	_loading_skip_lbl = skip_lbl
	vbox.add_child(skip_lbl)


func _make_edge_fade_rect(from_left: bool) -> TextureRect:
	var tr := TextureRect.new()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad := Gradient.new()
	if from_left:
		grad.offsets = PackedFloat32Array([0.0, 0.56, 1.0])
		grad.colors = PackedColorArray([Color(0.05, 0.035, 0.02, 1.0), Color(0.05, 0.035, 0.02, 1.0), Color(0.05, 0.035, 0.02, 0.0)])
	else:
		grad.offsets = PackedFloat32Array([0.0, 0.44, 1.0])
		grad.colors = PackedColorArray([Color(0.05, 0.035, 0.02, 0.0), Color(0.05, 0.035, 0.02, 1.0), Color(0.05, 0.035, 0.02, 1.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 160
	gt.height = 8
	gt.fill_from = Vector2(0.0, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	tr.texture = gt
	return tr


func _attach_cta_hover_anim(btn: Button) -> void:
	btn.pivot_offset = btn.custom_minimum_size * 0.5
	btn.resized.connect(func() -> void: btn.pivot_offset = btn.size * 0.5)
	btn.mouse_entered.connect(func() -> void:
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(1.04, 1.04), 0.14)
	)
	btn.mouse_exited.connect(func() -> void:
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(1.0, 1.0), 0.14)
	)


func _build_main_menu_screen() -> void:
	_menu_layer = Control.new()
	_menu_layer.visible = false
	_menu_layer.clip_contents = true
	_menu_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_layer.add_child(_menu_layer)

	var fallback_bg := ColorRect.new()
	fallback_bg.color = Color(0.05, 0.035, 0.02, 1.0)
	fallback_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_layer.add_child(fallback_bg)

	# 1. Interactive 2.5D Parallax Startscreen (used in 0 A.D. / HQ / Pixel themes)
	_menu_parallax = StartScreenParallaxScript.new()
	_menu_parallax.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_layer.add_child(_menu_parallax)

	# 2. Seamless Original 1997 Backdrop (ambient stretched dark backing + fitted 4:3 center + soft edge fades)
	_menu_bg_ambient = TextureRect.new()
	_menu_bg_ambient.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_bg_ambient.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_menu_bg_ambient.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_menu_bg_ambient.modulate = Color(0.28, 0.22, 0.16, 1.0)
	_menu_bg_ambient.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_layer.add_child(_menu_bg_ambient)

	_menu_bg = TextureRect.new()
	_menu_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_menu_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_menu_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_layer.add_child(_menu_bg)

	_menu_edge_left = _make_edge_fade_rect(true)
	_menu_edge_left.anchor_left = 0.0
	_menu_edge_left.anchor_right = 0.24
	_menu_edge_left.anchor_top = 0.0
	_menu_edge_left.anchor_bottom = 1.0
	_menu_layer.add_child(_menu_edge_left)

	_menu_edge_right = _make_edge_fade_rect(false)
	_menu_edge_right.anchor_left = 0.76
	_menu_edge_right.anchor_right = 1.0
	_menu_edge_right.anchor_top = 0.0
	_menu_edge_right.anchor_bottom = 1.0
	_menu_layer.add_child(_menu_edge_right)

	# Soft lower gradient scrim so hero title & CTAs pop with crisp readability
	var scrim := TextureRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sgrad := Gradient.new()
	sgrad.offsets = PackedFloat32Array([0.0, 0.35, 0.78, 1.0])
	sgrad.colors = PackedColorArray([
		Color(0.03, 0.02, 0.01, 0.42),
		Color(0.03, 0.02, 0.01, 0.08),
		Color(0.03, 0.02, 0.01, 0.46),
		Color(0.03, 0.02, 0.01, 0.80),
	])
	var sgt := GradientTexture2D.new()
	sgt.gradient = sgrad
	sgt.width = 16
	sgt.height = 160
	sgt.fill_from = Vector2(0.5, 0.0)
	sgt.fill_to = Vector2(0.5, 1.0)
	scrim.texture = sgt
	_menu_layer.add_child(scrim)

	# 3. Clean Inviting Center Hero Layout (Title + 2 Large Animated CTAs + Compact Save/Load)
	var hero := VBoxContainer.new()
	_menu_hero_box = hero
	_menu_card = null
	hero.anchor_left = 0.5
	hero.anchor_right = 0.5
	hero.anchor_top = 0.52
	hero.anchor_bottom = 0.52
	hero.offset_left = -330.0
	hero.offset_right = 330.0
	hero.offset_top = -175.0
	hero.offset_bottom = 175.0
	hero.alignment = BoxContainer.ALIGNMENT_CENTER
	hero.add_theme_constant_override("separation", 14)
	_menu_layer.add_child(hero)

	_menu_hero_title = Label.new()
	_menu_hero_title.text = "AGE OF EMPIRES"
	_menu_hero_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_hero_title.add_theme_font_size_override("font_size", 54 if not _is_touch_ui else 46)
	_menu_hero_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48))
	_menu_hero_title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.92))
	_menu_hero_title.add_theme_constant_override("shadow_offset_x", 3)
	_menu_hero_title.add_theme_constant_override("shadow_offset_y", 4)
	_menu_hero_title.add_theme_constant_override("outline_size", 4)
	_menu_hero_title.add_theme_color_override("font_outline_color", Color(0.14, 0.08, 0.02, 0.95))
	hero.add_child(_menu_hero_title)

	_menu_hero_sub = Label.new()
	_menu_hero_sub.text = "1997 Classic & Rise of Rome — Remake"
	_menu_hero_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_hero_sub.add_theme_font_size_override("font_size", 17)
	_menu_hero_sub.add_theme_color_override("font_color", Color(0.95, 0.90, 0.76))
	_menu_hero_sub.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.90))
	_menu_hero_sub.add_theme_constant_override("shadow_offset_x", 2)
	_menu_hero_sub.add_theme_constant_override("shadow_offset_y", 2)
	hero.add_child(_menu_hero_sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 18)
	hero.add_child(spacer)

	var cta_row := HBoxContainer.new()
	cta_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cta_row.add_theme_constant_override("separation", 20)
	hero.add_child(cta_row)

	_menu_sp_btn = Button.new()
	_menu_sp_btn.text = "⚔  EINZELSPIELER"
	_menu_sp_btn.set_meta("_keep_custom_style", true)
	_menu_sp_btn.custom_minimum_size = Vector2(340, 76 if _is_touch_ui else 74)
	_menu_sp_btn.add_theme_font_size_override("font_size", 28)
	_menu_sp_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_close_all_modals()
		_setup_panel.visible = true
		_sync_modal_backdrop()
	)
	_attach_cta_hover_anim(_menu_sp_btn)
	cta_row.add_child(_menu_sp_btn)

	_menu_mp_btn = Button.new()
	_menu_mp_btn.text = "★  MEHRSPIELER"
	_menu_mp_btn.set_meta("_keep_custom_style", true)
	_menu_mp_btn.custom_minimum_size = Vector2(340, 76 if _is_touch_ui else 74)
	_menu_mp_btn.add_theme_font_size_override("font_size", 28)
	_menu_mp_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_close_all_modals()
		mp_panel.visible = true
		_refresh_mp_view_visibility()
		if _mp_connected and _mp_local_user_id >= 0 and not _mp_in_lobby:
			bridge.request_lobbies()
		_sync_modal_backdrop()
	)
	_attach_cta_hover_anim(_menu_mp_btn)
	cta_row.add_child(_menu_mp_btn)

	var util_row := HBoxContainer.new()
	util_row.alignment = BoxContainer.ALIGNMENT_CENTER
	util_row.add_theme_constant_override("separation", 20)
	hero.add_child(util_row)

	_menu_load_btn = Button.new()
	_menu_load_btn.text = "Spielstand laden"
	_menu_load_btn.set_meta("_keep_custom_style", true)
	_menu_load_btn.custom_minimum_size = Vector2(340, 50 if _is_touch_ui else 48)
	_menu_load_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_open_save_load_panel(false)
	)
	util_row.add_child(_menu_load_btn)

	_menu_replay_btn = Button.new()
	_menu_replay_btn.text = "▶ Letztes Replay"
	_menu_replay_btn.set_meta("_keep_custom_style", true)
	_menu_replay_btn.custom_minimum_size = Vector2(340, 50 if _is_touch_ui else 48)
	_menu_replay_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_start_latest_replay()
	)
	util_row.add_child(_menu_replay_btn)

	# 4. Unobtrusive Top-Right Corner Utility Icons (Theme, History, Intro, Settings, Quit — ~30% larger to match Load/Replay!)
	var corner := HBoxContainer.new()
	_menu_corner_top_right = corner
	corner.anchor_left = 1.0
	corner.anchor_right = 1.0
	corner.anchor_top = 0.0
	corner.anchor_bottom = 0.0
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	corner.offset_left = -640.0
	corner.offset_right = -18.0
	corner.offset_top = 14.0
	corner.offset_bottom = 62.0
	corner.alignment = BoxContainer.ALIGNMENT_END
	corner.add_theme_constant_override("separation", 10)
	_menu_layer.add_child(corner)

	_menu_theme_btn = Button.new()
	_menu_theme_btn.text = _compact_theme_btn_label()
	_menu_theme_btn.tooltip_text = "Grafik-Theme wechseln"
	_menu_theme_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_on_theme_pressed()
	)
	corner.add_child(_menu_theme_btn)

	var hist_btn := Button.new()
	hist_btn.text = "Verlauf"
	hist_btn.tooltip_text = "Statistiken & Spielverlauf"
	hist_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_open_history_panel()
	)
	corner.add_child(hist_btn)

	_menu_intro_btn = Button.new()
	_menu_intro_btn.text = "▶ Intro"
	_menu_intro_btn.tooltip_text = "Intro-Video abspielen"
	_menu_intro_btn.visible = _has_intro_video()
	_menu_intro_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_enter_intro_video(true)
	)
	corner.add_child(_menu_intro_btn)

	var opt_btn := Button.new()
	opt_btn.text = "⚙ Optionen"
	opt_btn.tooltip_text = "Audio, Theme, 1997-Assets & QoL"
	opt_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_close_all_modals()
		_on_settings_pressed()
	)
	corner.add_child(opt_btn)

	if not _is_touch_ui:
		var quit_btn := Button.new()
		quit_btn.text = "✕"
		quit_btn.tooltip_text = "Spiel beenden"
		quit_btn.custom_minimum_size = Vector2(46, 0)
		quit_btn.pressed.connect(func() -> void: get_tree().quit())
		_menu_quit_btn = quit_btn
		corner.add_child(quit_btn)

	# 5. Subtle Bottom-Left Asset Badge + In-App 1997-Assets Importer CTA
	var bot_left := HBoxContainer.new()
	_menu_bot_left = bot_left
	bot_left.anchor_left = 0.0
	bot_left.anchor_right = 0.65
	bot_left.anchor_top = 1.0
	bot_left.anchor_bottom = 1.0
	bot_left.offset_left = 18.0
	bot_left.offset_right = 0.0
	bot_left.offset_top = -54.0
	bot_left.offset_bottom = -12.0
	bot_left.add_theme_constant_override("separation", 10)
	_menu_layer.add_child(bot_left)

	_menu_badge_lbl = Label.new()
	var init_src_hint := ""
	if theme_loader.is_original():
		init_src_hint = " [Extern]" if theme_loader.original_assets_is_external else ""
	_menu_badge_lbl.text = "Paket: %s%s" % [theme_loader.theme_display_label().replace("Theme: ", ""), init_src_hint]
	_menu_badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_menu_badge_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.78))
	_menu_badge_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	bot_left.add_child(_menu_badge_lbl)

	_menu_assets_import_btn = Button.new()
	_menu_assets_import_btn.text = "1997-Assets importieren"
	_menu_assets_import_btn.visible = not theme_loader.has_original_assets
	_menu_assets_import_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_open_assets_import_panel()
	)
	bot_left.add_child(_menu_assets_import_btn)

	_menu_update_btn = Button.new()
	_menu_update_btn.text = "⬇ Update verfügbar!"
	_menu_update_btn.visible = false
	_menu_update_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_close_all_modals()
		_on_settings_pressed()
		if _settings_tabs != null and _settings_tabs.get_tab_count() >= 3:
			_settings_tabs.current_tab = 2
	)
	bot_left.add_child(_menu_update_btn)

	_refresh_menu_backdrops()


func _refresh_menu_backdrops() -> void:
	if _loading_bg != null:
		_loading_bg.texture = theme_loader.get_menu_backdrop("loading")
	if _summary_bg != null:
		_summary_bg.texture = theme_loader.get_menu_backdrop("summary")
	# Always use the modern Parallax Startscreen (1997 flat startscreen removed per user preference!)
	if _menu_parallax != null:
		_menu_parallax.visible = true
	if _menu_bg_ambient != null:
		_menu_bg_ambient.visible = false
	if _menu_bg != null:
		_menu_bg.visible = false
	if _menu_edge_left != null:
		_menu_edge_left.visible = false
	if _menu_edge_right != null:
		_menu_edge_right.visible = false
	if _menu_hero_title != null:
		_menu_hero_title.visible = true
	if _menu_hero_sub != null:
		_menu_hero_sub.visible = true
	if _menu_hero_box != null:
		_menu_hero_box.anchor_top = 0.50
		_menu_hero_box.anchor_bottom = 0.50
		_menu_hero_box.offset_top = -175.0
		_menu_hero_box.offset_bottom = 175.0
	if _menu_assets_import_btn != null:
		_menu_assets_import_btn.visible = not theme_loader.has_original_assets
	if _menu_sp_btn != null and _menu_mp_btn != null:
		for b in [_menu_sp_btn, _menu_mp_btn, _menu_load_btn, _menu_replay_btn]:
			if b != null:
				for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
					b.remove_theme_stylebox_override(st)
				for col in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
					b.remove_theme_color_override(col)
		_menu_sp_btn.modulate = Color.WHITE
		_menu_mp_btn.modulate = Color.WHITE
		var sp_n := UiThemeManagerScript.make_flat(Color(0.46, 0.30, 0.08, 0.95), Color(1.0, 0.84, 0.38, 1.0), 2, 18, 10, 5)
		var sp_h := UiThemeManagerScript.make_flat(Color(0.58, 0.39, 0.11, 0.98), Color(1.0, 0.92, 0.54, 1.0), 3, 18, 10, 5)
		var sp_p := UiThemeManagerScript.make_flat(Color(0.36, 0.23, 0.06, 1.0), Color(1.0, 0.88, 0.48, 1.0), 2, 18, 10, 5)
		_menu_sp_btn.add_theme_stylebox_override("normal", sp_n)
		_menu_sp_btn.add_theme_stylebox_override("hover", sp_h)
		_menu_sp_btn.add_theme_stylebox_override("focus", sp_h)
		_menu_sp_btn.add_theme_stylebox_override("pressed", sp_p)
		_menu_sp_btn.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))
		_menu_sp_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.92))
		_menu_sp_btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.95, 0.82))
		var mp_n := UiThemeManagerScript.make_flat(Color(0.14, 0.24, 0.36, 0.95), Color(0.55, 0.82, 1.0, 1.0), 2, 18, 10, 5)
		var mp_h := UiThemeManagerScript.make_flat(Color(0.18, 0.32, 0.48, 0.98), Color(0.75, 0.92, 1.0, 1.0), 3, 18, 10, 5)
		var mp_p := UiThemeManagerScript.make_flat(Color(0.10, 0.19, 0.30, 1.0), Color(0.70, 0.88, 1.0, 1.0), 2, 18, 10, 5)
		_menu_mp_btn.add_theme_stylebox_override("normal", mp_n)
		_menu_mp_btn.add_theme_stylebox_override("hover", mp_h)
		_menu_mp_btn.add_theme_stylebox_override("focus", mp_h)
		_menu_mp_btn.add_theme_stylebox_override("pressed", mp_p)
		_menu_mp_btn.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0))
		_menu_mp_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
		_menu_mp_btn.add_theme_color_override("font_pressed_color", Color(0.88, 0.95, 1.0))
		var ld_n := UiThemeManagerScript.make_flat(Color(0.14, 0.12, 0.09, 0.90), Color(0.76, 0.62, 0.34, 0.90), 2, 14, 6, 4)
		var ld_h := UiThemeManagerScript.make_flat(Color(0.22, 0.18, 0.13, 0.96), Color(0.94, 0.78, 0.42, 1.0), 2, 14, 6, 4)
		var ld_p := UiThemeManagerScript.make_flat(Color(0.30, 0.24, 0.16, 1.0), Color(1.0, 0.86, 0.48, 1.0), 2, 14, 6, 4)
		for ub in [_menu_load_btn, _menu_replay_btn]:
			if ub != null:
				ub.add_theme_stylebox_override("normal", ld_n)
				ub.add_theme_stylebox_override("hover", ld_h)
				ub.add_theme_stylebox_override("focus", ld_h)
				ub.add_theme_stylebox_override("pressed", ld_p)
				ub.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
				ub.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.88))
				ub.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.78))
	if _loading_bg != null:
		_loading_bg.texture = theme_loader.get_menu_backdrop("loading")
	if _summary_bg != null:
		_summary_bg.texture = theme_loader.get_menu_backdrop("summary")


# ---------------------------------------------------------------------------
# Chat, Original 1997 & Modern Cheats + Taunts Modal ([Enter])
# ---------------------------------------------------------------------------

func _build_cheat_panel() -> void:
	_cheat_panel = _make_modal_panel(410.0, 260.0)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_cheat_panel.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	m.add_child(vbox)

	var title := Label.new()
	title.text = "Chat, Original-1997 & Moderne Cheats + Taunts" if _is_touch_ui else "Chat, Original-1997 & Moderne Cheats + Taunts [Enter]"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	vbox.add_child(title)

	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 8)
	vbox.add_child(input_row)

	_cheat_input = LineEdit.new()
	_cheat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cheat_input.placeholder_text = "Code eingeben (z.B. BIGDADDY, PHOTON MAN, AGEUP, 11)..."
	_cheat_input.text_submitted.connect(func(txt: String) -> void:
		_submit_cheat_code(txt)
	)
	input_row.add_child(_cheat_input)

	var send_btn := Button.new()
	send_btn.text = "Ausführen"
	send_btn.pressed.connect(func() -> void:
		_submit_cheat_code(_cheat_input.text)
	)
	input_row.add_child(send_btn)

	_cheat_status_lbl = Label.new()
	_cheat_status_lbl.text = "Alle eingesetzten Cheats werden mit Zeitstempel im Spiel-Protokoll gespeichert!"
	ui_theme_provider.bind_label(_cheat_status_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	vbox.add_child(_cheat_status_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 8)
	scroll.add_child(inner)

	var add_section := func(hdr: String, entries: Array) -> void:
		var lbl := Label.new()
		lbl.text = hdr
		ui_theme_provider.bind_label(lbl, UiThemeProviderScript.ROLE_TEXT_SUBHEADING)
		inner.add_child(lbl)
		var g := GridContainer.new()
		g.columns = 3 if _is_touch_ui else 4
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_theme_constant_override("h_separation", 6)
		g.add_theme_constant_override("v_separation", 6)
		inner.add_child(g)
		for entry in entries:
			var code: String = str(entry[0])
			var desc: String = str(entry[1])
			var b := Button.new()
			b.text = "%s\n%s" % [code, desc]
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size = Vector2(0, 44 if _is_touch_ui else 38)
			b.pressed.connect(func() -> void:
				_submit_cheat_code(code)
			)
			g.add_child(b)

	add_section.call("Original AoE (1997) & Rise of Rome:", [
		["PEPPERONI PIZZA", "+1000 Nahrung"],
		["WOODSTOCK", "+1000 Holz"],
		["COINAGE", "+1000 Gold"],
		["QUARRY", "+1000 Stein"],
		["BIGDADDY", "Raketen-Auto"],
		["BIG MOMMA", "Weißes Raketen-Auto"],
		["STORMBILLY", "Kampf-Mech"],
		["POW", "Baby auf Dreirad"],
		["PHOTON MAN", "Laser-Soldat"],
		["E=MC2 TROOPER", "Atom-Soldat"],
		["CONVERT THIS!", "Heiliger Franziskus"],
		["KING ARTHUR", "Drachen-Vögel"],
		["GRANTLINKSPENCE", "Laser-Bären"],
		["HOYOHOYO", "Turbo-Priester"],
		["DARK RAIN", "Super-Kompositb."],
		["UPSIDFLINTMOBILE", "Turbo-Streitw.-B."],
		["BLACK RIDER", "Schwarzer Reiter"],
		["JACK BE NIMBLE", "Super-Katapult"],
		["MEDUSA", "Dorfbewohner→Kat."],
		["GAIA", "Tiere steuern"],
		["STEROIDS", "Sofort-Bau/Train"],
		["NO FOG", "Nebel AUS"],
		["REVEAL MAP", "Karte zeigen"],
		["BIG BERTHA", "Mega-Katapulte"],
		["ICBM", "100-RW Ballista"],
		["HOMERUN", "Sofort-Sieg"],
		["DIEDIEDIE", "Sofort-Sieg"],
	])

	add_section.call("Moderne QoL- & Spaß-Cheats:", [
		["AGEUP", "Zeitalter +"],
		["GIFTALL", "+5000 Alles"],
		["MAXPOP", "Bev. 200"],
		["GODMODE", "Unsterblich"],
		["SPAWNARMY", "Gratis-Armee"],
		["SPEEDX4", "4x Tempo"],
		["PEACE", "Frieden"],
	])

	add_section.call("Originale Sprach-Taunts (1–25):", [
		["1", "Ja"],
		["2", "Nein"],
		["3", "Nahrung bitte!"],
		["4", "Holz bitte!"],
		["5", "Gold bitte!"],
		["11", "Hahaha!"],
		["14", "Los geht's!"],
		["21", "Schöne Stadt!"],
	])

	var close := Button.new()
	close.text = "Schließen" if _is_touch_ui else "Schließen [Esc]"
	close.pressed.connect(func() -> void: _cheat_panel.visible = false)
	vbox.add_child(close)


func _on_cheat_panel_pressed() -> void:
	if _cheat_panel == null:
		return
	var opening := not _cheat_panel.visible
	_close_all_modals()
	_cheat_panel.visible = opening
	if opening and _cheat_input != null:
		_cheat_input.text = ""
		_cheat_input.grab_focus()


func _submit_cheat_code(raw_code: String) -> void:
	var trimmed := raw_code.strip_edges()
	if trimmed.is_empty():
		return
	if _cheat_input != null:
		_cheat_input.text = ""
	if trimmed.is_valid_int():
		var tid := int(trimmed)
		if tid >= 1 and tid <= 25:
			bridge.issue_send_taunt(tid)
			audio_mgr.play_taunt(tid)
			if _cheat_status_lbl != null:
				_cheat_status_lbl.text = "Taunt #%d: %s" % [tid, str(TAUNT_TEXTS.get(tid, ""))]
			return
	var upper := trimmed.to_upper()
	var is_cheat := KNOWN_CHEATS.has(upper) or upper.begins_with("KILL ")
	if is_cheat:
		bridge.issue_trigger_cheat(trimmed)
		audio_mgr.play_sfx("CheatActivated")
		if _cheat_status_lbl != null:
			_cheat_status_lbl.text = "Befehl ausgeführt."
	else:
		bridge.issue_chat_message(trimmed)
		_chat_last_msg_ms = Time.get_ticks_msec()
		if _cheat_status_lbl != null:
			_cheat_status_lbl.text = "Nachricht gesendet."


# ---------------------------------------------------------------------------
# Modern Settings Dialog (Audio Volumes, Theme, Auto-Farm, Intro, Main Menu)
# ---------------------------------------------------------------------------

func _build_settings_panel() -> void:
	_settings_panel = _make_modal_panel(395.0, 295.0)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 14)
	m.add_theme_constant_override("margin_bottom", 14)
	_settings_panel.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	m.add_child(vbox)

	var title := Label.new()
	title.text = "Einstellungen & Spielmenü"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_meta("_modal_title", true)
	title.add_theme_font_size_override("font_size", int(round(21.0 * _hud_zoom)))
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	vbox.add_child(title)

	_settings_tabs = TabContainer.new()
	_settings_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_settings_tabs)

	var make_settings_tab := func(tab_title: String) -> VBoxContainer:
		var sc := ScrollContainer.new()
		sc.name = tab_title
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_settings_tabs.add_child(sc)
		var tm := MarginContainer.new()
		tm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tm.add_theme_constant_override("margin_left", 10)
		tm.add_theme_constant_override("margin_right", 10)
		tm.add_theme_constant_override("margin_top", 8)
		tm.add_theme_constant_override("margin_bottom", 8)
		sc.add_child(tm)
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 7)
		tm.add_child(tv)
		return tv

	# --- TAB 1: Grafik & Leistung ---
	var gfx_v: VBoxContainer = make_settings_tab.call("Grafik & Leistung")
	var gfx_grid := GridContainer.new()
	gfx_grid.columns = 2
	gfx_grid.add_theme_constant_override("h_separation", 12)
	gfx_grid.add_theme_constant_override("v_separation", 7)
	gfx_v.add_child(gfx_grid)

	var t_lbl := Label.new()
	t_lbl.text = "Grafik-Paket:"
	gfx_grid.add_child(t_lbl)
	_settings_theme_opt = OptionButton.new()
	_settings_theme_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for tkey in theme_loader.available_themes():
		match tkey:
			ThemeLoader.THEME_ORIGINAL: _settings_theme_opt.add_item("Original AoE (1997)")
			ThemeLoader.THEME_ORIGINAL_HD: _settings_theme_opt.add_item("Original AoE HD (4×)")
			ThemeLoader.THEME_HQ: _settings_theme_opt.add_item("Enhanced HQ (Nano Banana)")
			_: _settings_theme_opt.add_item("Classic Pixel")
	_settings_theme_opt.item_selected.connect(func(idx: int) -> void:
		var list := theme_loader.available_themes()
		if idx >= 0 and idx < list.size():
			theme_loader.set_theme(list[idx])
			_sync_theme_everywhere()
			_save_encrypted_settings()
			audio_mgr.play_sfx("UiClick")
	)
	gfx_grid.add_child(_settings_theme_opt)

	var hud_lbl := Label.new()
	hud_lbl.text = "HUD-Stil:"
	gfx_grid.add_child(hud_lbl)
	_settings_hud_opt = OptionButton.new()
	_settings_hud_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_hud_opt.add_item("Auto (Original 1997 Kulturkreis)")
	_settings_hud_opt.add_item("Original 1997 (Kulturkreis)")
	_settings_hud_opt.add_item("Modern Dunkel")
	_settings_hud_opt.item_selected.connect(func(idx: int) -> void:
		theme_loader.hud_style = "auto" if idx == 0 else ("original_1997" if idx == 1 else "modern_dark")
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	gfx_grid.add_child(_settings_hud_opt)

	var fps_lbl := Label.new()
	fps_lbl.text = "FPS-Limit:"
	gfx_grid.add_child(fps_lbl)
	_settings_fps_opt = OptionButton.new()
	_settings_fps_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for fp_item in [[0, "Unbegrenzt"], [120, "120 FPS"], [60, "60 FPS"], [30, "30 FPS (Stromsparen)"]]:
		_settings_fps_opt.add_item(str(fp_item[1]), int(fp_item[0]))
	_settings_fps_opt.item_selected.connect(func(idx: int) -> void:
		_video_max_fps = _settings_fps_opt.get_item_id(idx)
		_apply_video_settings()
		_save_encrypted_settings()
	)
	gfx_grid.add_child(_settings_fps_opt)

	_settings_vsync_btn = UiThemeManagerScript.create_toggle_button("V-Sync (Vertikale Synchronisation)", _video_vsync, func(on: bool) -> void:
		_video_vsync = on
		_apply_video_settings()
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_vsync_btn)

	_settings_water_anim_btn = UiThemeManagerScript.create_toggle_button("Animiertes Wasser & Wellen", renderer.video_water_anim if renderer != null else true, func(on: bool) -> void:
		if renderer != null:
			renderer.video_water_anim = on
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_water_anim_btn)

	_settings_birds_btn = UiThemeManagerScript.create_toggle_button("Fliegende Adler / Himmels-Deko", renderer.video_soaring_birds if renderer != null else true, func(on: bool) -> void:
		if renderer != null:
			renderer.video_soaring_birds = on
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_birds_btn)

	_settings_fast_slopes_btn = UiThemeManagerScript.create_toggle_button(
		"Schnelles Hügel-/Nebel-Rendering (Performance-Modus)",
		renderer.video_fast_slopes if renderer != null else false,
		func(on: bool) -> void:
			if renderer != null:
				renderer.video_fast_slopes = on
				renderer.invalidate_chunks()
			_save_encrypted_settings(),
		"Deutlich schnelleres Chunk-Baken auf riesigen Hügelkarten wie 'Am Scheideweg'"
	)
	gfx_v.add_child(_settings_fast_slopes_btn)

	_settings_chunk_budget_slider = ClassicSliderScript.new()
	_settings_chunk_budget_slider.min_value = 1.0
	_settings_chunk_budget_slider.max_value = 6.0
	_settings_chunk_budget_slider.step = 1.0
	_settings_chunk_budget_slider.label_prefix = "Karten-Chunks pro Frame"
	_settings_chunk_budget_slider.value_formatter = func(v: float) -> String: return "%d" % int(round(v))
	_settings_chunk_budget_slider.set_value_no_signal(float(renderer.video_chunk_budget if renderer != null else 2))
	_settings_chunk_budget_slider.drag_ended.connect(func(v: float) -> void:
		if renderer != null:
			renderer.video_chunk_budget = clampi(int(round(v)), 1, 6)
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_chunk_budget_slider)

	_settings_debug_btn = UiThemeManagerScript.create_toggle_button("Performance- & Debug-Insights", _debug_overlay_visible, func(on: bool) -> void:
		_set_debug_overlay(on)
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_debug_btn)

	# --- TAB 2: HUD & Oberfläche ---
	var hud_v: VBoxContainer = make_settings_tab.call("HUD & Oberfläche")

	# HUD-Zoom slider: 60%..200% in exact 5% steps (0.60..2.00, step 0.05 around 1.00 = 100%)!
	_settings_hud_zoom_slider = ClassicSliderScript.new()
	_settings_hud_zoom_slider.min_value = HUD_ZOOM_MIN
	_settings_hud_zoom_slider.max_value = HUD_ZOOM_MAX
	_settings_hud_zoom_slider.step = 0.05
	_settings_hud_zoom_slider.label_prefix = "HUD- & Cursor-Zoom"
	_settings_hud_zoom_slider.value_formatter = func(v: float) -> String:
		var pct := int(round((v / HUD_ZOOM_BASE) * 100.0))
		var ds := _display_scale_factor()
		if ds > 1.05:
			return "%d%% (Auto ×%.2f)" % [pct, ds]
		return "%d%%" % pct
	_settings_hud_zoom_slider.set_value_no_signal(_hud_zoom)
	_settings_hud_zoom_slider.drag_ended.connect(func(v: float) -> void:
		_hud_zoom = clampf(v, HUD_ZOOM_MIN, HUD_ZOOM_MAX)
		_apply_unified_ui_theme()
		_apply_hud_zoom()
		_rebuild_action_panel(true)
		_save_encrypted_settings()
	)
	hud_v.add_child(_settings_hud_zoom_slider)

	_settings_colorblind_btn = UiThemeManagerScript.create_toggle_button(
		"Rot-Grün-Schwäche-Modus",
		_colorblind_mode,
		func(on: bool) -> void:
			_colorblind_mode = on
			_sync_theme_everywhere()
			_save_encrypted_settings(),
		"Ersetzt Rot/Grün-Markierungen (z.B. fehlende Rohstoffe, HP-Balken, Baugeist) durch kontrastreiches Blau/Orange"
	)
	hud_v.add_child(_settings_colorblind_btn)

	var byoa_row := HBoxContainer.new()
	byoa_row.add_theme_constant_override("separation", 8)
	hud_v.add_child(byoa_row)

	var byoa_lbl := Label.new()
	byoa_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	byoa_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if theme_loader.has_original_assets:
		byoa_lbl.text = "Original-1997-Assets: %s" % theme_loader.original_assets_source_label()
		ui_theme_provider.bind_label(byoa_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	else:
		byoa_lbl.text = "Original-1997-Assets nicht gefunden. Importiere das .zip-Paket."
		ui_theme_provider.bind_label(byoa_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
	_settings_byoa_lbl = byoa_lbl
	byoa_row.add_child(byoa_lbl)

	var byoa_btn := Button.new()
	byoa_btn.text = "Import"
	byoa_btn.tooltip_text = "Original 1997 Asset-Pack (.zip) importieren"
	byoa_btn.pressed.connect(func() -> void: _open_assets_import_panel())
	byoa_row.add_child(byoa_btn)

	# --- TAB 3: Steuerung & Kamera ---
	var ctrl_v: VBoxContainer = make_settings_tab.call("Steuerung & Kamera")

	_settings_edge_scroll_slider = ClassicSliderScript.new()
	_settings_edge_scroll_slider.min_value = 0.0
	_settings_edge_scroll_slider.max_value = 1600.0
	_settings_edge_scroll_slider.step = 80.0
	_settings_edge_scroll_slider.label_prefix = "Kartenrand-Scrolltempo"
	_settings_edge_scroll_slider.value_formatter = func(v: float) -> String: return "AUS" if v < 10.0 else "%d px/s" % int(round(v))
	_settings_edge_scroll_slider.set_value_no_signal(camera.edge_scroll_speed if camera != null else 720.0)
	_settings_edge_scroll_slider.drag_ended.connect(func(v: float) -> void:
		if camera != null:
			camera.edge_scroll_speed = v
		_save_encrypted_settings()
	)
	ctrl_v.add_child(_settings_edge_scroll_slider)

	_settings_zoom_cursor_btn = UiThemeManagerScript.create_toggle_button(
		"Zoom auf Mauszeiger als Mittelpunkt",
		camera.zoom_to_cursor if camera != null else false,
		func(on: bool) -> void:
			if camera != null:
				camera.zoom_to_cursor = on
			_save_encrypted_settings(),
		"Zoomt mit dem Mausrad direkt auf die Position unter dem Mauszeiger statt zur Bildschirmmitte"
	)
	ctrl_v.add_child(_settings_zoom_cursor_btn)

	_settings_autofarm_btn = UiThemeManagerScript.create_toggle_button("Weizenfelder automatisch neu aussäen", _settings_autofarm_on, func(on: bool) -> void:
		_settings_autofarm_on = on
		if bridge.has_active_world():
			bridge.issue_set_auto_reseed_farms(_settings_autofarm_on)
	)
	ctrl_v.add_child(_settings_autofarm_btn)

	# --- TAB 4: Audio ---
	var aud_v: VBoxContainer = make_settings_tab.call("Audio")

	_settings_music_slider = ClassicSliderScript.new()
	_settings_music_slider.min_value = 0.0
	_settings_music_slider.max_value = 1.0
	_settings_music_slider.step = 0.05
	_settings_music_slider.label_prefix = "Musik-Lautstärke"
	_settings_music_slider.value_formatter = func(v: float) -> String: return "AUS" if v <= 0.01 else "%d%%" % int(round(v * 100.0))
	_settings_music_slider.set_value_no_signal(audio_mgr.music_volume_linear)
	_settings_music_slider.value_changed.connect(func(v: float) -> void:
		audio_mgr.set_music_volume_linear(v)
	)
	_settings_music_slider.drag_ended.connect(func(v: float) -> void:
		audio_mgr.set_music_volume_linear(v)
		_save_encrypted_settings()
	)
	aud_v.add_child(_settings_music_slider)

	_settings_sfx_slider = ClassicSliderScript.new()
	_settings_sfx_slider.min_value = 0.0
	_settings_sfx_slider.max_value = 1.0
	_settings_sfx_slider.step = 0.05
	_settings_sfx_slider.label_prefix = "Soundeffekte"
	_settings_sfx_slider.value_formatter = func(v: float) -> String: return "AUS" if v <= 0.01 else "%d%%" % int(round(v * 100.0))
	_settings_sfx_slider.set_value_no_signal(audio_mgr.sfx_volume_linear)
	_settings_sfx_slider.value_changed.connect(func(v: float) -> void:
		audio_mgr.set_sfx_volume_linear(v)
	)
	_settings_sfx_slider.drag_ended.connect(func(v: float) -> void:
		audio_mgr.set_sfx_volume_linear(v)
		_save_encrypted_settings()
	)
	aud_v.add_child(_settings_sfx_slider)

	var aud_grid := GridContainer.new()
	aud_grid.columns = 2
	aud_grid.add_theme_constant_override("h_separation", 12)
	aud_grid.add_theme_constant_override("v_separation", 7)
	aud_v.add_child(aud_grid)

	var sfx_lbl := Label.new()
	sfx_lbl.text = "SFX-Stil:"
	aud_grid.add_child(sfx_lbl)
	_settings_sfx_opt = OptionButton.new()
	_settings_sfx_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sm in SFX_MODES:
		_settings_sfx_opt.add_item(str(sm["label"]))
	_settings_sfx_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < SFX_MODES.size():
			audio_mgr.set_sfx_theme(str(SFX_MODES[idx]["key"]))
			_sync_theme_everywhere()
			_save_encrypted_settings()
	)
	aud_grid.add_child(_settings_sfx_opt)

	var mus_lbl := Label.new()
	mus_lbl.text = "Musik-Quelle / Modus:"
	aud_grid.add_child(mus_lbl)
	_settings_music_opt = OptionButton.new()
	_settings_music_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for mm in MUSIC_MODES:
		_settings_music_opt.add_item(str(mm["label"]))
	_settings_music_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < MUSIC_MODES.size():
			audio_mgr.set_music_theme(str(MUSIC_MODES[idx]["key"]))
			_sync_theme_everywhere()
			_save_encrypted_settings()
	)
	aud_grid.add_child(_settings_music_opt)

	_settings_pl_row = HBoxContainer.new()
	_settings_pl_row.add_theme_constant_override("separation", 6)
	aud_v.add_child(_settings_pl_row)
	_settings_pl_1997_btn = UiThemeManagerScript.create_toggle_button("1997", bool(audio_mgr.music_playlist_sources.get("original_1997", true)), func(on: bool) -> void:
		var s := audio_mgr.music_playlist_sources.duplicate()
		s["original_1997"] = on
		audio_mgr.set_music_theme("playlist")
		audio_mgr.set_playlist_sources(s, audio_mgr.music_shuffle)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	_settings_pl_1997_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(_settings_pl_1997_btn)
	_settings_pl_pixel_btn = UiThemeManagerScript.create_toggle_button("Pixel", bool(audio_mgr.music_playlist_sources.get("pixel_classic", true)), func(on: bool) -> void:
		var s := audio_mgr.music_playlist_sources.duplicate()
		s["pixel_classic"] = on
		audio_mgr.set_music_theme("playlist")
		audio_mgr.set_playlist_sources(s, audio_mgr.music_shuffle)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	_settings_pl_pixel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(_settings_pl_pixel_btn)
	_settings_pl_0ad_btn = UiThemeManagerScript.create_toggle_button("0 A.D.", bool(audio_mgr.music_playlist_sources.get("0ad_ancient", true)), func(on: bool) -> void:
		var s := audio_mgr.music_playlist_sources.duplicate()
		s["0ad_ancient"] = on
		audio_mgr.set_music_theme("playlist")
		audio_mgr.set_playlist_sources(s, audio_mgr.music_shuffle)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	_settings_pl_0ad_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(_settings_pl_0ad_btn)
	_settings_pl_shuffle_btn = UiThemeManagerScript.create_toggle_button("Zufall", audio_mgr.music_shuffle, func(on: bool) -> void:
		audio_mgr.set_music_shuffle(on)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	_settings_pl_shuffle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(_settings_pl_shuffle_btn)

	var trk_row := HBoxContainer.new()
	trk_row.add_theme_constant_override("separation", 6)
	aud_v.add_child(trk_row)
	_settings_track_lbl = Label.new()
	_settings_track_lbl.text = "♪ -"
	_settings_track_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_track_lbl.clip_text = true
	_settings_track_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	trk_row.add_child(_settings_track_lbl)
	var prev_b := Button.new()
	prev_b.text = "⏮"
	prev_b.pressed.connect(func() -> void:
		audio_mgr.prev_music_track()
		_refresh_track_labels()
	)
	trk_row.add_child(prev_b)
	var play_b := Button.new()
	play_b.text = "||" if audio_mgr.music_enabled else "▶"
	play_b.pressed.connect(_on_music_pressed)
	_settings_play_btn = play_b
	trk_row.add_child(play_b)
	var next_b := Button.new()
	next_b.text = "⏭ Weiter"
	next_b.pressed.connect(func() -> void:
		audio_mgr.next_music_track()
		_refresh_track_labels()
	)
	trk_row.add_child(next_b)

	# --- TAB 5: Tastenbelegung (Keybindings!) ---
	var kb_scroll := ScrollContainer.new()
	kb_scroll.name = "Tastenbelegung"
	kb_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_tabs.add_child(kb_scroll)

	var kb_m := MarginContainer.new()
	kb_m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kb_m.add_theme_constant_override("margin_left", 10)
	kb_m.add_theme_constant_override("margin_right", 10)
	kb_m.add_theme_constant_override("margin_top", 8)
	kb_m.add_theme_constant_override("margin_bottom", 8)
	kb_scroll.add_child(kb_m)

	var kb_v := VBoxContainer.new()
	kb_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kb_v.add_theme_constant_override("separation", 6)
	kb_m.add_child(kb_v)

	var kb_hint := Label.new()
	kb_hint.text = "Klicke auf eine Taste und drücke danach die gewünschte neue Taste (ESC bricht ab)."
	kb_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	kb_v.add_child(kb_hint)

	var kb_grid := GridContainer.new()
	kb_grid.columns = 2
	kb_grid.add_theme_constant_override("h_separation", 12)
	kb_grid.add_theme_constant_override("v_separation", 5)
	kb_v.add_child(kb_grid)

	_keybind_buttons.clear()
	for act_key in KEYBIND_LABELS:
		var albl := Label.new()
		albl.text = str(KEYBIND_LABELS[act_key])
		albl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kb_grid.add_child(albl)

		var kbtn := Button.new()
		kbtn.custom_minimum_size = Vector2(130, 30)
		var captured_act: String = act_key
		kbtn.pressed.connect(func() -> void:
			_rebinding_action = captured_act
			_refresh_keybind_buttons()
		)
		_keybind_buttons[act_key] = kbtn
		kb_grid.add_child(kbtn)
	_refresh_keybind_buttons()

	var kb_reset := Button.new()
	kb_reset.text = "Standard-Tasten wiederherstellen"
	kb_reset.pressed.connect(func() -> void:
		_rebinding_action = ""
		_reset_keybindings_to_defaults()
		_refresh_keybind_buttons()
		_save_encrypted_settings()
		audio_mgr.play_sfx("UiClick")
	)
	kb_v.add_child(kb_reset)

	# --- TAB 3: Updates (GitHub Release Checker & Updater!) ---
	var upd_m := MarginContainer.new()
	upd_m.name = "Updates"
	upd_m.add_theme_constant_override("margin_left", 10)
	upd_m.add_theme_constant_override("margin_right", 10)
	upd_m.add_theme_constant_override("margin_top", 10)
	upd_m.add_theme_constant_override("margin_bottom", 10)
	_settings_tabs.add_child(upd_m)

	var upd_v := VBoxContainer.new()
	upd_v.add_theme_constant_override("separation", 8)
	upd_m.add_child(upd_v)

	var ver_lbl := Label.new()
	ver_lbl.text = "Installierte Version: v%s  (GitHub: %s)" % [_app_version(), GITHUB_REPO]
	upd_v.add_child(ver_lbl)

	_update_status_lbl = Label.new()
	_update_status_lbl.text = "Bereit zum Prüfen auf neue Releases auf GitHub."
	_update_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	upd_v.add_child(_update_status_lbl)

	_update_progress = ProgressBar.new()
	_update_progress.min_value = 0.0
	_update_progress.max_value = 100.0
	_update_progress.value = 0.0
	_update_progress.visible = false
	_update_progress.custom_minimum_size = Vector2(0, 18)
	upd_v.add_child(_update_progress)

	_update_notes_rtl = RichTextLabel.new()
	_update_notes_rtl.bbcode_enabled = true
	_update_notes_rtl.selection_enabled = true
	_update_notes_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_update_notes_rtl.meta_clicked.connect(func(meta) -> void: OS.shell_open(str(meta)))
	_last_release_markdown = "Klicke auf **Nach Updates suchen**, um die neueste Version und Release-Notizen von GitHub abzurufen."
	_render_update_notes_markdown()
	upd_v.add_child(_update_notes_rtl)

	var upd_row := HBoxContainer.new()
	upd_row.add_theme_constant_override("separation", 8)
	upd_v.add_child(upd_row)

	_update_check_btn = Button.new()
	_update_check_btn.text = "Nach Updates suchen"
	_update_check_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_check_btn.pressed.connect(func() -> void: _check_for_github_updates(false))
	upd_row.add_child(_update_check_btn)

	_update_dl_btn = Button.new()
	_update_dl_btn.text = "⬇ Update herunterladen"
	_update_dl_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_dl_btn.visible = false
	_update_dl_btn.pressed.connect(func() -> void: _start_github_update_download())
	upd_row.add_child(_update_dl_btn)

	_update_open_btn = Button.new()
	_update_open_btn.text = "GitHub öffnen"
	_update_open_btn.pressed.connect(func() -> void:
		var u := _latest_release_url if not _latest_release_url.is_empty() else ("https://github.com/%s/releases" % GITHUB_REPO)
		OS.shell_open(u)
	)
	upd_row.add_child(_update_open_btn)

	# --- Clean, Uncluttered In-Game Actions Bar (NO Load, NO Hauptmenü, Resign with Confirmation!) ---
	_settings_ingame_box = VBoxContainer.new()
	_settings_ingame_box.add_theme_constant_override("separation", 6)
	vbox.add_child(_settings_ingame_box)

	# Singleplayer in-game actions: ONLY Speichern, Neues Gefecht, Aufgeben (mit Bestätigung!)
	_settings_sp_box = HBoxContainer.new()
	_settings_sp_box.add_theme_constant_override("separation", 8)
	_settings_ingame_box.add_child(_settings_sp_box)
	var sp_save_b := Button.new()
	sp_save_b.text = "Speichern"
	sp_save_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_save_b.pressed.connect(func() -> void: _open_save_load_panel(true))
	_settings_sp_box.add_child(sp_save_b)
	var sp_new_b := Button.new()
	sp_new_b.text = "Neues Gefecht"
	sp_new_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_new_b.pressed.connect(func() -> void:
		_close_all_modals()
		_setup_panel.visible = true
		_sync_modal_backdrop()
	)
	_settings_sp_box.add_child(sp_new_b)
	var sp_res_b := Button.new()
	sp_res_b.text = "Aufgeben"
	sp_res_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_res_b.pressed.connect(func() -> void: _open_resign_confirm_panel(false))
	_settings_sp_box.add_child(sp_res_b)

	# Multiplayer in-game actions
	_settings_mp_box = HBoxContainer.new()
	_settings_mp_box.add_theme_constant_override("separation", 8)
	_settings_ingame_box.add_child(_settings_mp_box)
	var mp_lob_b := Button.new()
	mp_lob_b.text = "Zurück zur Lobby"
	mp_lob_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_lob_b.pressed.connect(func() -> void:
		_close_all_modals()
		bridge.return_to_lobby()
		_set_app_screen(AppScreen.MAIN_MENU)
		mp_panel.visible = true
		_refresh_mp_view_visibility()
		_sync_modal_backdrop()
	)
	_settings_mp_box.add_child(mp_lob_b)
	var mp_res_b := Button.new()
	mp_res_b.text = "Aufgeben"
	mp_res_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_res_b.pressed.connect(func() -> void: _open_resign_confirm_panel(true))
	_settings_mp_box.add_child(mp_res_b)
	var mp_leave_b := Button.new()
	mp_leave_b.text = "Match verlassen"
	mp_leave_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_leave_b.pressed.connect(func() -> void:
		_close_all_modals()
		bridge.leave_lobby()
		_mp_in_lobby = false
		_set_app_screen(AppScreen.MAIN_MENU)
		mp_panel.visible = true
		_refresh_mp_view_visibility()
		_sync_modal_backdrop()
	)
	_settings_mp_box.add_child(mp_leave_b)

	# Post-game in-game actions (after victory/defeat/resign — clean exit without needing a second Resign!)
	_settings_postgame_box = HBoxContainer.new()
	_settings_postgame_box.add_theme_constant_override("separation", 8)
	_settings_ingame_box.add_child(_settings_postgame_box)

	# Replay-only in-game actions (NO Resign, NO Setup, NO Save, NO Replay-of-Replay!)
	_settings_replay_box = HBoxContainer.new()
	_settings_replay_box.add_theme_constant_override("separation", 8)
	_settings_replay_box.visible = false
	_settings_ingame_box.add_child(_settings_replay_box)
	var rep_exit_b := Button.new()
	rep_exit_b.text = "⏹ Replay beenden (Hauptmenü)"
	rep_exit_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rep_exit_b.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_close_all_modals()
		bridge.stop_replay_mode()
		if _replay_bar_panel != null:
			_replay_bar_panel.visible = false
		_set_app_screen(AppScreen.MAIN_MENU)
	)
	_settings_replay_box.add_child(rep_exit_b)
	var pg_stats_b := Button.new()
	pg_stats_b.text = "Statistik anzeigen"
	pg_stats_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pg_stats_b.pressed.connect(func() -> void: _open_summary_panel())
	_settings_postgame_box.add_child(pg_stats_b)
	var pg_new_b := Button.new()
	pg_new_b.text = "Neues Gefecht"
	pg_new_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pg_new_b.pressed.connect(func() -> void:
		_close_all_modals()
		_setup_panel.visible = true
		_sync_modal_backdrop()
	)
	_settings_postgame_box.add_child(pg_new_b)
	var pg_menu_b := Button.new()
	pg_menu_b.text = "Hauptmenü"
	pg_menu_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pg_menu_b.pressed.connect(func() -> void:
		_close_all_modals()
		if bridge.is_multiplayer_active():
			bridge.return_to_lobby()
		_set_app_screen(AppScreen.MAIN_MENU)
	)
	_settings_postgame_box.add_child(pg_menu_b)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 8)
	vbox.add_child(bottom_row)

	var close := Button.new()
	close.text = "Schließen"
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(func() -> void:
		_rebinding_action = ""
		_refresh_keybind_buttons()
		_settings_panel.visible = false
		_sync_modal_backdrop()
	)
	bottom_row.add_child(close)

	_build_resign_confirm_panel()
	_setup_github_updater_nodes()
	_sync_theme_everywhere()
	# Quietly check GitHub once after startup for available updates
	if _screenshot_path.is_empty():
		_check_for_github_updates(true)


func _build_resign_confirm_panel() -> void:
	_resign_confirm_panel = _make_modal_panel(215.0, 95.0)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	_resign_confirm_panel.add_child(m)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	m.add_child(v)

	var hdr := Label.new()
	hdr.text = "Wirklich aufgeben?"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.set_meta("_modal_title", true)
	hdr.add_theme_font_size_override("font_size", int(round(20.0 * _hud_zoom)))
	ui_theme_provider.bind_label(hdr, UiThemeProviderScript.ROLE_TEXT_HEADING)
	v.add_child(hdr)

	var msg := Label.new()
	msg.text = "Dein aktuelles Gefecht wird sofort als Niederlage beendet."
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(msg)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)

	var yes_btn := Button.new()
	yes_btn.text = "Ja, aufgeben"
	yes_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	yes_btn.pressed.connect(func() -> void:
		_resign_confirm_panel.visible = false
		if bridge.has_active_world():
			bridge.issue_resign()
			if not _resign_confirm_is_mp:
				bridge.step_local_sandbox()
				_fetch_snapshot()
			_summary_shown_for_match = true
			_open_summary_panel()
		_sync_modal_backdrop()
	)
	row.add_child(yes_btn)

	var no_btn := Button.new()
	no_btn.text = "Abbrechen"
	no_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	no_btn.pressed.connect(func() -> void:
		_resign_confirm_panel.visible = false
		_sync_modal_backdrop()
	)
	row.add_child(no_btn)


func _open_resign_confirm_panel(is_mp: bool) -> void:
	if _resign_confirm_panel == null or bridge.is_replay_active():
		return
	_resign_confirm_is_mp = is_mp
	_close_all_modals()
	_resign_confirm_panel.visible = true
	_sync_modal_backdrop()


func _on_settings_pressed() -> void:
	if _settings_panel == null:
		return
	var opening := not _settings_panel.visible
	_rebinding_action = ""
	_refresh_keybind_buttons()
	_close_all_modals()
	if _settings_ingame_box != null:
		var in_game := (_app_screen == AppScreen.IN_GAME)
		var in_replay := in_game and bridge.is_replay_active()
		var ended := in_game and not in_replay and _is_match_ended()
		_settings_ingame_box.visible = in_game
		if _settings_sp_box != null:
			_settings_sp_box.visible = in_game and not in_replay and not ended and not bridge.is_multiplayer_active()
		if _settings_mp_box != null:
			_settings_mp_box.visible = in_game and not in_replay and not ended and bridge.is_multiplayer_active()
		if _settings_postgame_box != null:
			_settings_postgame_box.visible = ended
		if _settings_replay_box != null:
			_settings_replay_box.visible = in_replay
	_refresh_track_labels()
	_settings_panel.visible = opening
	_sync_modal_backdrop()


func _on_autofarm_toggled() -> void:
	var me := _local_player_dict()
	var cur := bool(me.get("auto_reseed_farms", true))
	bridge.issue_set_auto_reseed_farms(not cur)
	audio_mgr.play_sfx("UiClick")


# ---------------------------------------------------------------------------
# Modern Post-Game Statistics & Cheat Audit Log Screen
# ---------------------------------------------------------------------------

func _build_summary_panel() -> void:
	_summary_panel = _make_modal_panel(590.0, 335.0)

	_summary_bg = TextureRect.new()
	_summary_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_summary_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_summary_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_summary_bg.modulate = Color(1.0, 1.0, 1.0, 0.14)
	_summary_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary_panel.add_child(_summary_bg)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	_summary_panel.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	m.add_child(vbox)

	_summary_header_lbl = Label.new()
	_summary_header_lbl.text = "GEFECHTS-ZUSAMMENFASSUNG"
	_summary_header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_header_lbl.add_theme_font_size_override("font_size", int(round(24.0 * _hud_zoom)))
	vbox.add_child(_summary_header_lbl)

	_summary_sub_lbl = Label.new()
	_summary_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_sub_lbl.add_theme_font_size_override("font_size", int(round(16.0 * _hud_zoom)))
	vbox.add_child(_summary_sub_lbl)

	_summary_tabs = TabContainer.new()
	_summary_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_summary_tabs)

	# Tab 1: Verlaufskurven (Original AoE 1 Timeline Chart!)
	var chart_tab := MarginContainer.new()
	chart_tab.name = "Verlaufskurven"
	chart_tab.add_theme_constant_override("margin_left", 10)
	chart_tab.add_theme_constant_override("margin_right", 10)
	chart_tab.add_theme_constant_override("margin_top", 10)
	chart_tab.add_theme_constant_override("margin_bottom", 10)
	_summary_tabs.add_child(chart_tab)

	var chart_v := VBoxContainer.new()
	chart_v.add_theme_constant_override("separation", 8)
	chart_tab.add_child(chart_v)

	var m_row := HBoxContainer.new()
	m_row.add_theme_constant_override("separation", 10)
	chart_v.add_child(m_row)
	var mlbl := Label.new()
	mlbl.text = "Kennzahl:"
	m_row.add_child(mlbl)
	_summary_metric_opt = OptionButton.new()
	_summary_metric_opt.custom_minimum_size = Vector2(200, 32)
	for md in ["Gesamtpunkte", "Wirtschaft", "Militär", "Technologie", "Bevölkerung", "Rohstoffe gesamt"]:
		_summary_metric_opt.add_item(md)
	_summary_metric_opt.item_selected.connect(func(_i: int) -> void: _update_summary_chart())
	m_row.add_child(_summary_metric_opt)

	_summary_chart = StatsChartScript.new()
	_summary_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary_chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_chart.custom_minimum_size = Vector2(0, 280)
	chart_v.add_child(_summary_chart)

	# Tab 2: Detaillierte Tabelle (True structured multi-column table!)
	var table_tab := MarginContainer.new()
	table_tab.name = "Detaillierte Tabelle"
	table_tab.add_theme_constant_override("margin_left", 8)
	table_tab.add_theme_constant_override("margin_right", 8)
	table_tab.add_theme_constant_override("margin_top", 8)
	table_tab.add_theme_constant_override("margin_bottom", 8)
	_summary_tabs.add_child(table_tab)

	_summary_table_scroll = ScrollContainer.new()
	_summary_table_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_table_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	table_tab.add_child(_summary_table_scroll)

	_summary_table_grid = GridContainer.new()
	_summary_table_grid.columns = 13
	_summary_table_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_table_grid.add_theme_constant_override("h_separation", 2)
	_summary_table_grid.add_theme_constant_override("v_separation", 2)
	_summary_table_scroll.add_child(_summary_table_grid)

	# Tab 3: Cheat-Protokoll
	var cheat_tab := MarginContainer.new()
	cheat_tab.name = "Cheat-Protokoll"
	cheat_tab.add_theme_constant_override("margin_left", 10)
	cheat_tab.add_theme_constant_override("margin_right", 10)
	cheat_tab.add_theme_constant_override("margin_top", 10)
	cheat_tab.add_theme_constant_override("margin_bottom", 10)
	_summary_tabs.add_child(cheat_tab)
	_summary_cheats_rtl = RichTextLabel.new()
	_summary_cheats_rtl.bbcode_enabled = true
	_summary_cheats_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cheat_tab.add_child(_summary_cheats_rtl)

	var btn_pad := MarginContainer.new()
	btn_pad.add_theme_constant_override("margin_top", 6)
	vbox.add_child(btn_pad)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 14)
	btn_pad.add_child(btn_row)

	_summary_return_lobby_btn = Button.new()
	_summary_return_lobby_btn.text = "↩ Zurück in die Lobby"
	_summary_return_lobby_btn.custom_minimum_size = Vector2(0, 40)
	_summary_return_lobby_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_return_lobby_btn.pressed.connect(func() -> void:
		_close_all_modals()
		bridge.return_to_lobby()
		_set_app_screen(AppScreen.MAIN_MENU)
		mp_panel.visible = true
		_refresh_mp_view_visibility()
		_sync_modal_backdrop()
	)
	btn_row.add_child(_summary_return_lobby_btn)

	_summary_rematch_btn = Button.new()
	_summary_rematch_btn.text = "Neues Gefecht (Setup)"
	_summary_rematch_btn.custom_minimum_size = Vector2(0, 40)
	_summary_rematch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_rematch_btn.pressed.connect(func() -> void:
		_summary_panel.visible = false
		_setup_panel.visible = true
		_sync_modal_backdrop()
	)
	btn_row.add_child(_summary_rematch_btn)

	_summary_main_menu_btn = Button.new()
	_summary_main_menu_btn.text = "Hauptmenü"
	_summary_main_menu_btn.custom_minimum_size = Vector2(0, 40)
	_summary_main_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_main_menu_btn.pressed.connect(func() -> void:
		_close_all_modals()
		if bridge.is_multiplayer_active():
			bridge.return_to_lobby()
		_set_app_screen(AppScreen.MAIN_MENU)
	)
	btn_row.add_child(_summary_main_menu_btn)

	_summary_view_map_btn = Button.new()
	_summary_view_map_btn.text = "Karte ansehen"
	_summary_view_map_btn.custom_minimum_size = Vector2(0, 40)
	_summary_view_map_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_view_map_btn.pressed.connect(func() -> void:
		_summary_panel.visible = false
		_sync_modal_backdrop()
	)
	btn_row.add_child(_summary_view_map_btn)

	_summary_replay_btn = Button.new()
	_summary_replay_btn.text = "▶ Replay ansehen"
	_summary_replay_btn.custom_minimum_size = Vector2(0, 40)
	_summary_replay_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_replay_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		if bridge.has_recorded_replay():
			_save_latest_replay()
		_start_latest_replay()
	)
	btn_row.add_child(_summary_replay_btn)


func _latest_replay_abs_path() -> String:
	return ProjectSettings.globalize_path("user://replays/latest_replay.aoerep")


func _save_latest_replay() -> bool:
	if not bridge.has_recorded_replay():
		return false
	return bridge.save_replay_file(_latest_replay_abs_path())


static func _format_replay_time(total_secs: int) -> String:
	var s := maxi(0, total_secs)
	var h := s / 3600
	var m := (s % 3600) / 60
	var sec := s % 60
	if h > 0:
		return "%d:%02d:%02d" % [h, m, sec]
	return "%02d:%02d" % [m, sec]


func _turn_to_replay_secs(turn_idx: int) -> int:
	var tps := maxi(_replay_ticks_per_sec, 1)
	var tpt := maxi(_replay_ticks_per_turn, 1)
	return int((maxi(0, turn_idx) * tpt) / tps)


func _seek_replay_to_turn(target_turn: int) -> void:
	if not bridge.is_replay_active():
		return
	var clamped := clampi(target_turn, 0, maxi(_replay_total_turns, 0))
	if bridge.seek_replay_turn(clamped):
		_replay_accum = 0.0
		_last_fetched_tick = -1
		_force_snapshot_refresh = true
		var snap := _fetch_snapshot()
		var fog := bridge.get_fog_of_war()
		if not snap.is_empty():
			renderer.update_state(snap, fog)
			minimap.update_minimap(snap, fog, 0.0)
			_update_hud(snap)
		_update_replay_bar()


func _ensure_replay_bar() -> void:
	if _replay_bar_panel != null:
		return
	_replay_bar_panel = PanelContainer.new()
	_replay_bar_panel.anchor_left = 0.5
	_replay_bar_panel.anchor_right = 0.5
	_replay_bar_panel.anchor_top = 0.0
	_replay_bar_panel.anchor_bottom = 0.0
	_replay_bar_panel.offset_left = -320.0
	_replay_bar_panel.offset_right = 320.0
	_replay_bar_panel.offset_top = 48.0
	_replay_bar_panel.offset_bottom = 122.0
	_replay_bar_panel.visible = false
	_replay_bar_panel.add_theme_stylebox_override("panel", UiThemeManagerScript.make_flat(Color(0.10, 0.08, 0.05, 0.94), Color(0.86, 0.72, 0.34, 0.95), 2, 12, 6, 8))
	canvas_layer.add_child(_replay_bar_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_replay_bar_panel.add_child(vb)

	# Row 1: Status + Controls
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(hb)

	_replay_status_lbl = Label.new()
	_replay_status_lbl.text = "REPLAY · Runde 0 / 0"
	_replay_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_status_lbl.clip_text = true
	_replay_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_replay_status_lbl.add_theme_font_size_override("font_size", 14)
	_replay_status_lbl.add_theme_color_override("font_color", Color(0.98, 0.92, 0.72))
	hb.add_child(_replay_status_lbl)

	_replay_back_btn = Button.new()
	_replay_back_btn.text = "⏮ −15s"
	_replay_back_btn.tooltip_text = "15 Sekunden zurückspringen"
	_replay_back_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		var step_15s := maxi(1, int(round(15.0 * float(_replay_ticks_per_sec) / float(maxi(_replay_ticks_per_turn, 1)))))
		var cur_t := int(_replay_slider.value) if _replay_slider != null else 0
		_seek_replay_to_turn(cur_t - step_15s)
	)
	hb.add_child(_replay_back_btn)

	_replay_play_btn = Button.new()
	_replay_play_btn.text = "|| Pause"
	_replay_play_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		_replay_paused = not _replay_paused
		_update_replay_bar()
	)
	hb.add_child(_replay_play_btn)

	_replay_fwd_btn = Button.new()
	_replay_fwd_btn.text = "+15s ⏭"
	_replay_fwd_btn.tooltip_text = "15 Sekunden vorspringen"
	_replay_fwd_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		var step_15s := maxi(1, int(round(15.0 * float(_replay_ticks_per_sec) / float(maxi(_replay_ticks_per_turn, 1)))))
		var cur_t := int(_replay_slider.value) if _replay_slider != null else 0
		_seek_replay_to_turn(cur_t + step_15s)
	)
	hb.add_child(_replay_fwd_btn)

	_replay_speed_btn = Button.new()
	_replay_speed_btn.text = "1x"
	_replay_speed_btn.tooltip_text = "Wiedergabegeschwindigkeit umschalten (0.5x – 8x)"
	_replay_speed_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		if _replay_speed_mult < 0.75:
			_replay_speed_mult = 1.0
		elif _replay_speed_mult < 1.5:
			_replay_speed_mult = 2.0
		elif _replay_speed_mult < 3.0:
			_replay_speed_mult = 4.0
		elif _replay_speed_mult < 6.0:
			_replay_speed_mult = 8.0
		else:
			_replay_speed_mult = 0.5
		_update_replay_bar()
	)
	hb.add_child(_replay_speed_btn)

	_replay_stop_btn = Button.new()
	_replay_stop_btn.text = "⏹ Beenden"
	_replay_stop_btn.pressed.connect(func() -> void:
		audio_mgr.play_sfx("UiClick")
		bridge.stop_replay_mode()
		_replay_scrubbing = false
		_replay_bar_panel.visible = false
		_set_app_screen(AppScreen.MAIN_MENU)
	)
	hb.add_child(_replay_stop_btn)

	# Row 2: Interactive Timeline Slider + Live Timestamp Display (MM:SS / MM:SS)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row2)

	_replay_slider = HSlider.new()
	_replay_slider.min_value = 0.0
	_replay_slider.max_value = 1.0
	_replay_slider.step = 1.0
	_replay_slider.scrollable = false
	_replay_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_replay_slider.tooltip_text = "Ziehen oder anklicken, um zu einem beliebigen Zeitpunkt zu springen"
	_replay_slider.drag_started.connect(func() -> void:
		_replay_scrubbing = true
	)
	_replay_slider.value_changed.connect(func(v: float) -> void:
		if _replay_scrubbing and _replay_time_lbl != null:
			var t_idx := int(round(v))
			_replay_time_lbl.text = "%s / %s" % [_format_replay_time(_turn_to_replay_secs(t_idx)), _format_replay_time(_replay_total_secs)]
			if _replay_status_lbl != null:
				_replay_status_lbl.text = "REPLAY (Sprung…) · Runde %d / %d" % [t_idx, _replay_total_turns]
	)
	_replay_slider.drag_ended.connect(func(value_changed: bool) -> void:
		_replay_scrubbing = false
		if value_changed:
			_seek_replay_to_turn(int(round(_replay_slider.value)))
	)
	_replay_slider.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and not (ev as InputEventMouseButton).pressed:
			if not _replay_scrubbing:
				_seek_replay_to_turn(int(round(_replay_slider.value)))
	)
	row2.add_child(_replay_slider)

	_replay_time_lbl = Label.new()
	_replay_time_lbl.text = "00:00 / 00:00"
	_replay_time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_replay_time_lbl.add_theme_font_size_override("font_size", 14)
	_replay_time_lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.56))
	row2.add_child(_replay_time_lbl)

	_apply_replay_bar_zoom(_effective_hud_zoom(), top_bar_bg.offset_bottom if top_bar_bg != null else 44.0, get_viewport().get_visible_rect().size.x if get_viewport() != null else 1280.0)


func _apply_replay_bar_zoom(z: float, top_h: float, vp_w: float) -> void:
	if _replay_bar_panel == null:
		return
	var bar_w := clampf(roundf(660.0 * z), 380.0, maxf(340.0, vp_w - 24.0))
	var bar_h := roundf(74.0 * z)
	_replay_bar_panel.offset_left = -bar_w * 0.5
	_replay_bar_panel.offset_right = bar_w * 0.5
	_replay_bar_panel.offset_top = top_h + 6.0
	_replay_bar_panel.offset_bottom = top_h + 6.0 + bar_h
	var fs := maxi(10, int(round(13.0 * z)))
	if _replay_status_lbl != null:
		_replay_status_lbl.add_theme_font_size_override("font_size", fs)
	if _replay_time_lbl != null:
		_replay_time_lbl.add_theme_font_size_override("font_size", fs)
		_replay_time_lbl.custom_minimum_size = Vector2(roundf(108.0 * z), 0.0)
	for b in [_replay_back_btn, _replay_play_btn, _replay_fwd_btn, _replay_speed_btn, _replay_stop_btn]:
		if b != null:
			b.add_theme_font_size_override("font_size", fs)
			b.custom_minimum_size = Vector2(0.0, roundf(28.0 * z))
	if _replay_slider != null:
		_replay_slider.custom_minimum_size = Vector2(0.0, roundf(22.0 * z))


func _update_replay_bar() -> void:
	if _replay_bar_panel == null:
		return
	var active := bridge.is_replay_active()
	_replay_bar_panel.visible = active and _app_screen == AppScreen.IN_GAME
	if not active:
		return
	var raw := bridge.get_replay_progress_json()
	var d = JSON.parse_string(raw) if not raw.is_empty() else {}
	var cur := int(d.get("turn", 0)) if (d is Dictionary) else 0
	var tot := int(d.get("total", 0)) if (d is Dictionary) else 0
	var elapsed_s := int(d.get("elapsed_secs", 0)) if (d is Dictionary) else 0
	var total_s := int(d.get("total_secs", 0)) if (d is Dictionary) else 0
	_replay_total_turns = tot
	_replay_total_secs = total_s
	_replay_ticks_per_turn = int(d.get("ticks_per_turn", 4)) if (d is Dictionary) else 4
	_replay_ticks_per_sec = int(d.get("ticks_per_sec", 20)) if (d is Dictionary) else 20
	if not _replay_scrubbing:
		if _replay_slider != null:
			_replay_slider.max_value = float(maxi(tot, 1))
			_replay_slider.set_value_no_signal(float(clampi(cur, 0, maxi(tot, 1))))
		if _replay_time_lbl != null:
			_replay_time_lbl.text = "%s / %s" % [_format_replay_time(elapsed_s), _format_replay_time(total_s)]
		if _replay_status_lbl != null:
			_replay_status_lbl.text = "REPLAY (Beobachter) · Runde %d / %d" % [cur, tot]
	if _replay_play_btn != null:
		_replay_play_btn.text = "▶ Weiter" if _replay_paused else "|| Pause"
	if _replay_speed_btn != null:
		_replay_speed_btn.text = "0.5x" if _replay_speed_mult < 0.75 else ("%dx" % int(round(_replay_speed_mult)))


func _start_latest_replay() -> void:
	var p := _latest_replay_abs_path()
	if not FileAccess.file_exists(p):
		_show_toast("Noch kein gespeichertes Replay vorhanden — spiele zuerst ein Gefecht!")
		return
	if not bridge.start_replay_file(p):
		_show_toast("Replay konnte nicht geladen werden.")
		return
	_close_all_modals()
	if _postgame_bar != null:
		_postgame_bar.visible = false
	if _pause_overlay_panel != null:
		_pause_overlay_panel.visible = false
	renderer.selected_unit_ids = []
	renderer.selected_building_id = -1
	_cancel_build_ghost()
	_command_mode = ""
	_ensure_replay_bar()
	_replay_paused = false
	_replay_scrubbing = false
	_replay_speed_mult = 1.0
	_replay_accum = 0.0
	_paused = false
	_last_fetched_tick = -1
	_force_snapshot_refresh = true
	_sync_map_from_bridge()
	_set_app_screen(AppScreen.IN_GAME)
	_center_camera_on_player_base()
	_apply_hud_zoom()
	_update_replay_bar()
	_show_toast("Replay gestartet — Freie Beobachter-Sicht (Zeitleiste + 0.5x–8x)!")


func _open_summary_panel() -> void:
	if _summary_panel == null or bridge.is_replay_active():
		return
	if bridge.has_recorded_replay():
		_save_latest_replay()
	_close_all_modals()
	# Fit generously to viewport width so graphs & 13-column stats table shine!
	var vp := get_viewport_rect().size
	if not _is_touch_ui and vp.x > 640.0 and vp.y > 480.0:
		var hw := clampf(vp.x * 0.45, 480.0, 740.0)
		var hh := clampf(vp.y * 0.42, 290.0, 420.0)
		_summary_panel.offset_left = -hw
		_summary_panel.offset_right = hw
		_summary_panel.offset_top = -hh
		_summary_panel.offset_bottom = hh
	_refresh_summary_panel()
	var is_mp := bridge.is_multiplayer_active()
	if _summary_return_lobby_btn != null:
		_summary_return_lobby_btn.visible = is_mp
	if _summary_rematch_btn != null:
		_summary_rematch_btn.visible = not is_mp
	_summary_panel.visible = true
	_sync_modal_backdrop()


func _add_stats_table_cell(text_val: String, bg: Color, fg: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, bold: bool = false, swatch: Color = Color(0, 0, 0, 0)) -> void:
	if _summary_table_grid == null:
		return
	var z := _effective_hud_zoom()
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.content_margin_left = int(round(8.0 * z))
	sb.content_margin_right = int(round(8.0 * z))
	sb.content_margin_top = int(round(5.0 * z))
	sb.content_margin_bottom = int(round(5.0 * z))
	cell.add_theme_stylebox_override("panel", sb)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(round(6.0 * z)))
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		h.alignment = BoxContainer.ALIGNMENT_END
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		h.alignment = BoxContainer.ALIGNMENT_CENTER
	cell.add_child(h)

	if swatch.a > 0.1:
		var dot := ColorRect.new()
		var dsz := roundf(11.0 * z)
		dot.custom_minimum_size = Vector2(dsz, dsz)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.color = swatch
		h.add_child(dot)

	var lbl := Label.new()
	lbl.text = text_val
	lbl.horizontal_alignment = align
	lbl.add_theme_color_override("font_color", fg)
	lbl.add_theme_font_size_override("font_size", int(round((16.5 if bold else 16.0) * z)))
	h.add_child(lbl)
	_summary_table_grid.add_child(cell)


func _update_summary_chart() -> void:
	if _summary_chart == null or _summary_metric_opt == null:
		return
	const METRICS := ["score", "economy_score", "military_score", "tech_score", "population", "resources_total"]
	var m_idx := clampi(_summary_metric_opt.selected, 0, METRICS.size() - 1)
	if _summary_chart.has_method("set_ui_scale"):
		_summary_chart.set_ui_scale(_effective_hud_zoom())
	_summary_chart.set_data(_cached_summary.get("timeline", []), _cached_summary.get("players", []), METRICS[m_idx])


func _age_index_label(idx: int) -> String:
	match idx:
		0: return "Altsteinzeit"
		1: return "Jungsteinzeit"
		2: return "Bronzezeit"
		3: return "Eisenzeit"
		_: return "Zeitalter %d" % idx


func _fmt_opt_time(v) -> String:
	if v == null:
		return "-"
	var s := int(v)
	return "%02d:%02d" % [s / 60, s % 60]


func _refresh_summary_panel() -> void:
	var summary: Dictionary = {}
	var snap_sum = _latest_snapshot.get("summary", null)
	if snap_sum is Dictionary and not snap_sum.is_empty():
		summary = snap_sum
	else:
		var raw := bridge.get_match_summary_json()
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			summary = parsed

	_cached_summary = summary
	if _summary_table_grid != null:
		for ch in _summary_table_grid.get_children():
			ch.queue_free()
	var orig_s := theme_loader.is_sandstone_hud()
	if summary.is_empty():
		_summary_header_lbl.text = "GEFECHTS-STATISTIK"
		_summary_header_lbl.add_theme_color_override("font_color", Color(0.24, 0.11, 0.02) if orig_s else Color(0.98, 0.85, 0.44))
		_summary_sub_lbl.text = "Keine laufende Partie vorhanden."
		_summary_sub_lbl.add_theme_color_override("font_color", Color(0.26, 0.17, 0.08) if orig_s else Color(0.86, 0.82, 0.72))
		_summary_cheats_rtl.text = ""
		_update_summary_chart()
		return

	var local_pid := bridge.get_local_player_id()
	var dur := int(summary.get("duration_secs", 0))
	var mm := dur / 60
	var ss := dur % 60
	var players: Array = summary.get("players", [])
	var cheats: Array = summary.get("cheats_used", [])

	var local_won := false
	var local_defeated := bool(_local_player_dict().get("defeated", false))
	for p in players:
		if int(p.get("player_id", -1)) == local_pid:
			local_won = bool(p.get("won", false))
			break

	if bool(_latest_snapshot.get("finished", false)):
		_summary_header_lbl.text = "★  SIEG! DEIN IMPERIUM HERRSCHT!  ★" if local_won else "NIEDERLAGE — ZUSAMMENFASSUNG"
		var c_win := UiThemeManagerScript.status_ok_color(orig_s, _colorblind_mode)
		var c_lose := UiThemeManagerScript.status_danger_color(orig_s, _colorblind_mode)
		_summary_header_lbl.add_theme_color_override("font_color", c_win if local_won else c_lose)
	elif local_defeated:
		_summary_header_lbl.text = "AUFGEGEBEN — GEFECHTS-ZUSAMMENFASSUNG"
		_summary_header_lbl.add_theme_color_override("font_color", UiThemeManagerScript.status_danger_color(orig_s, _colorblind_mode))
	else:
		_summary_header_lbl.text = "ZWISCHENSTAND & GEFECHTS-STATISTIK"
		_summary_header_lbl.add_theme_color_override("font_color", Color(0.28, 0.14, 0.02) if orig_s else Color(0.98, 0.85, 0.44))

	_summary_sub_lbl.text = "Spieldauer: %02d:%02d   |   Spieler: %d   |   Cheats: %d" % [mm, ss, players.size(), cheats.size()]
	_summary_sub_lbl.add_theme_color_override("font_color", Color(0.24, 0.16, 0.07) if orig_s else Color(0.86, 0.82, 0.72))
	_update_summary_chart()

	# Build real structured 13-column Table!
	var hdr_bg := Color(0.68, 0.56, 0.38, 1.0) if orig_s else Color(0.20, 0.16, 0.11, 1.0)
	var hdr_fg := Color(0.08, 0.04, 0.01, 1.0) if orig_s else Color(0.98, 0.88, 0.52, 1.0)
	var row_a := Color(0.96, 0.91, 0.80, 1.0) if orig_s else Color(0.11, 0.10, 0.08, 1.0)
	var row_b := Color(0.90, 0.84, 0.71, 1.0) if orig_s else Color(0.15, 0.13, 0.10, 1.0)
	var row_fg := Color(0.08, 0.04, 0.01, 1.0) if orig_s else Color(0.95, 0.92, 0.84, 1.0)
	var c_fair := UiThemeManagerScript.status_ok_color(orig_s, _colorblind_mode)
	var c_warn := Color(0.64, 0.24, 0.02, 1.0) if orig_s else Color(1.0, 0.72, 0.32, 1.0)

	var headers := [
		["Spieler", HORIZONTAL_ALIGNMENT_LEFT],
		["Volk", HORIZONTAL_ALIGNMENT_LEFT],
		["Zeitalter", HORIZONTAL_ALIGNMENT_LEFT],
		["Punkte", HORIZONTAL_ALIGNMENT_RIGHT],
		["Wirtsch.", HORIZONTAL_ALIGNMENT_RIGHT],
		["Militär", HORIZONTAL_ALIGNMENT_RIGHT],
		["Tech", HORIZONTAL_ALIGNMENT_RIGHT],
		["Rel.", HORIZONTAL_ALIGNMENT_RIGHT],
		["Rohstoffe", HORIZONTAL_ALIGNMENT_RIGHT],
		["K / D", HORIZONTAL_ALIGNMENT_RIGHT],
		["Bekehrt", HORIZONTAL_ALIGNMENT_RIGHT],
		["Geb. +/-", HORIZONTAL_ALIGNMENT_RIGHT],
		["Status", HORIZONTAL_ALIGNMENT_CENTER],
	]
	for hdef in headers:
		_add_stats_table_cell(str(hdef[0]), hdr_bg, hdr_fg, int(hdef[1]), true)

	var pcolor_map: Dictionary = {}
	for sp in _latest_snapshot.get("players", []):
		var rgb: Array = sp.get("color_rgb", [180, 180, 180])
		pcolor_map[int(sp["player_id"])] = Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0, 1.0)

	var row_idx := 0
	for p in players:
		var pid := int(p.get("player_id", -1))
		var rbg := row_a if (row_idx % 2 == 0) else row_b
		row_idx += 1
		var uname := str(p.get("username", "Spieler"))
		var civ := str(p.get("civ", "Greek"))
		var won := bool(p.get("won", false))
		var score := int(p.get("score", 0))
		var ec_s := int(p.get("economy_score", 0))
		var mil_s := int(p.get("military_score", 0))
		var tch_s := int(p.get("tech_score", 0))
		var rel_s := int(p.get("religion_score", 0))
		var age_txt := _age_index_label(int(p.get("age_reached", 0)))
		var kills := int(p.get("units_killed", 0))
		var losses := int(p.get("units_lost", 0))
		var conv := int(p.get("units_converted", 0))
		var b_built := int(p.get("buildings_constructed", 0))
		var b_razed := int(p.get("buildings_razed", 0))
		var ch := int(p.get("cheats_count", 0))
		var fg := int(p.get("food_gathered", 0))
		var wg := int(p.get("wood_gathered", 0))
		var gg := int(p.get("gold_gathered", 0))
		var sg := int(p.get("stone_gathered", 0))
		var total_res := int(p.get("resources_gathered", fg + wg + gg + sg))

		var sw: Color = pcolor_map.get(pid, Color(0.55, 0.55, 0.55, 1.0))
		var name_disp := ("★ " + uname) if won else uname
		_add_stats_table_cell(name_disp, rbg, row_fg, HORIZONTAL_ALIGNMENT_LEFT, won, sw)
		_add_stats_table_cell(civ, rbg, row_fg, HORIZONTAL_ALIGNMENT_LEFT)
		_add_stats_table_cell(age_txt, rbg, row_fg, HORIZONTAL_ALIGNMENT_LEFT)
		_add_stats_table_cell(str(score), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT, true)
		_add_stats_table_cell(str(ec_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(mil_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(tch_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(rel_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(total_res), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell("%d / %d" % [kills, losses], rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(conv), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell("%d / %d" % [b_built, b_razed], rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		var st_txt := ("⚠ %d Cheat" % ch) if ch > 0 else "✓ Fair"
		_add_stats_table_cell(st_txt, rbg, c_warn if ch > 0 else c_fair, HORIZONTAL_ALIGNMENT_CENTER, true)

	var orig_c := theme_loader.is_sandstone_hud()
	if cheats.is_empty():
		_summary_cheats_rtl.text = "[color=%s][b]✓ Ehrenhaftes Gefecht — Es wurden keine Cheats eingesetzt![/b][/color]" % ("#0e5c22" if orig_c else "#66ee88")
	else:
		var clines: Array[String] = []
		for c in cheats:
			var csec := int(c.get("match_seconds", 0))
			var cmm := csec / 60
			var css := csec % 60
			var pname := str(c.get("player_name", "Spieler"))
			var cat := str(c.get("category", "Original 1997"))
			var code := str(c.get("code", ""))
			var eff := str(c.get("effect", ""))
			var cat_col := ("#7d3e00" if orig_c else "#ffbe55") if cat.contains("Original") else ("#124f7c" if orig_c else "#78d8ff")
			var ts_col := "#5c4d3a" if orig_c else "#b5ad9c"
			var code_col := "#6e2b00" if orig_c else "#ffe066"
			clines.append("[color=%s][%02d:%02d][/color]  [b]%s[/b]  [color=%s][%s][/color]  [b][color=%s]%s[/color][/b]  →  %s" % [
				ts_col, cmm, css, pname, cat_col, cat, code_col, code, eff
			])
		_summary_cheats_rtl.text = "\n".join(clines)


# ---------------------------------------------------------------------------
# v0.5.0 Quick Theme/Audio/HUD Dropdown, Toast, Save/Load, History, Password & Encryption
# ---------------------------------------------------------------------------

func _build_theme_quick_panel() -> void:
	_theme_quick_panel = PanelContainer.new()
	_theme_quick_panel.visible = false
	_theme_quick_panel.anchor_left = 1.0
	_theme_quick_panel.anchor_right = 1.0
	_theme_quick_panel.anchor_top = 0.0
	_theme_quick_panel.anchor_bottom = 0.0
	_theme_quick_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_theme_quick_panel.grow_vertical = Control.GROW_DIRECTION_END
	_theme_quick_panel.clip_contents = true
	_theme_quick_panel.offset_left = -352.0
	_theme_quick_panel.offset_right = -12.0
	_theme_quick_panel.offset_top = 46.0
	_theme_quick_panel.offset_bottom = 46.0
	_theme_quick_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.055, 0.96), Color(0.84, 0.68, 0.34, 0.98), 2, 8))
	canvas_layer.add_child(_theme_quick_panel)

	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 10)
	_theme_quick_panel.add_child(m)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)

	var g := GridContainer.new()
	g.columns = 2
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 5)
	v.add_child(g)

	var _prep_opt := func(opt: OptionButton) -> void:
		opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		opt.fit_to_longest_item = false
		opt.clip_text = true
		opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		opt.custom_minimum_size = Vector2(0, 28)

	var lg := Label.new(); lg.text = "Grafik:"; g.add_child(lg)
	_theme_quick_gfx_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_gfx_opt)
	for tkey in theme_loader.available_themes():
		match tkey:
			ThemeLoader.THEME_ORIGINAL: _theme_quick_gfx_opt.add_item("Original 1997")
			ThemeLoader.THEME_ORIGINAL_HD: _theme_quick_gfx_opt.add_item("Original 1997 HD (4×)")
			ThemeLoader.THEME_HQ: _theme_quick_gfx_opt.add_item("Enhanced HQ")
			_: _theme_quick_gfx_opt.add_item("Classic Pixel")
	_theme_quick_gfx_opt.item_selected.connect(func(idx: int) -> void:
		var list := theme_loader.available_themes()
		if idx >= 0 and idx < list.size():
			theme_loader.set_theme(list[idx])
			_sync_theme_everywhere()
			_save_encrypted_settings()
	)
	g.add_child(_theme_quick_gfx_opt)

	var ls := Label.new(); ls.text = "SFX:"; g.add_child(ls)
	_theme_quick_sfx_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_sfx_opt)
	for sm in SFX_MODES:
		_theme_quick_sfx_opt.add_item(str(sm["label"]))
	_theme_quick_sfx_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < SFX_MODES.size():
			audio_mgr.set_sfx_theme(str(SFX_MODES[idx]["key"]))
			_sync_theme_everywhere()
			_save_encrypted_settings()
	)
	g.add_child(_theme_quick_sfx_opt)

	var lm := Label.new(); lm.text = "Musik:"; g.add_child(lm)
	_theme_quick_music_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_music_opt)
	for mm in MUSIC_MODES:
		_theme_quick_music_opt.add_item(str(mm["label"]))
	_theme_quick_music_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < MUSIC_MODES.size():
			audio_mgr.set_music_theme(str(MUSIC_MODES[idx]["key"]))
			_sync_theme_everywhere()
			_save_encrypted_settings()
	)
	g.add_child(_theme_quick_music_opt)

	var lh := Label.new(); lh.text = "HUD:"; g.add_child(lh)
	_theme_quick_hud_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_hud_opt)
	_theme_quick_hud_opt.add_item("Auto (1997)")
	_theme_quick_hud_opt.add_item("Original 1997")
	_theme_quick_hud_opt.add_item("Modern Dunkel")
	_theme_quick_hud_opt.item_selected.connect(func(idx: int) -> void:
		theme_loader.hud_style = "auto" if idx == 0 else ("original_1997" if idx == 1 else "modern_dark")
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	g.add_child(_theme_quick_hud_opt)

	_theme_quick_track_lbl = Label.new()
	_theme_quick_track_lbl.text = "♪ -"
	_theme_quick_track_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_theme_quick_track_lbl.clip_text = true
	_theme_quick_track_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ui_theme_provider.bind_label(_theme_quick_track_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	v.add_child(_theme_quick_track_lbl)

	var tr := HBoxContainer.new()
	tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tr.add_theme_constant_override("separation", 6)
	v.add_child(tr)
	var b_prev := Button.new(); b_prev.text = "⏮"; b_prev.tooltip_text = "Vorheriger Titel"; b_prev.clip_text = true; b_prev.custom_minimum_size = Vector2(0, 28); b_prev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_prev.pressed.connect(func() -> void: audio_mgr.prev_music_track(); _refresh_track_labels())
	tr.add_child(b_prev)
	var b_play := Button.new(); b_play.text = "||" if audio_mgr.music_enabled else "▶"; b_play.tooltip_text = "Musik pausieren / fortsetzen"; b_play.clip_text = true; b_play.custom_minimum_size = Vector2(0, 28); b_play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_play.pressed.connect(_on_music_pressed)
	_theme_quick_play_btn = b_play
	tr.add_child(b_play)
	var b_next := Button.new(); b_next.text = "⏭ Titel"; b_next.tooltip_text = "Nächster Titel"; b_next.clip_text = true; b_next.custom_minimum_size = Vector2(0, 28); b_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_next.pressed.connect(func() -> void: audio_mgr.next_music_track(); _refresh_track_labels())
	tr.add_child(b_next)


func _build_desktop_toast() -> void:
	_desktop_toast_panel = PanelContainer.new()
	_desktop_toast_panel.visible = false
	_desktop_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_desktop_toast_panel.anchor_left = 0.5
	_desktop_toast_panel.anchor_right = 0.5
	_desktop_toast_panel.anchor_top = 0.0
	_desktop_toast_panel.anchor_bottom = 0.0
	_desktop_toast_panel.offset_left = -280.0
	_desktop_toast_panel.offset_right = 280.0
	_desktop_toast_panel.offset_top = 56.0
	_desktop_toast_panel.offset_bottom = 94.0
	_desktop_toast_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.05, 0.92), Color(0.95, 0.78, 0.34, 0.95), 2, 8))
	canvas_layer.add_child(_desktop_toast_panel)
	_desktop_toast_lbl = Label.new()
	_desktop_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desktop_toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_desktop_toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desktop_toast_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
	_desktop_toast_panel.add_child(_desktop_toast_lbl)


func _sync_desktop_toast_layout() -> void:
	if _desktop_toast_panel == null or _desktop_toast_lbl == null:
		return
	var z := _effective_hud_zoom()
	var vp_w := get_viewport().get_visible_rect().size.x if get_viewport() != null else 1280.0
	var top_h := top_bar_bg.offset_bottom if (top_bar_bg != null and top_bar_bg.visible) else roundf(44.0 * _hud_bar_zoom())
	if _replay_bar_panel != null and _replay_bar_panel.visible:
		top_h = maxf(top_h, _replay_bar_panel.offset_bottom + 4.0)
	var tw := clampf(roundf(560.0 * z), 320.0, maxf(300.0, vp_w - 24.0))
	var pad_x := maxi(10, int(round(14.0 * z)))
	var pad_y := maxi(6, int(round(8.0 * z)))
	_desktop_toast_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.05, 0.94), Color(0.95, 0.78, 0.34, 0.96), maxi(2, int(round(2.0 * z))), pad_x))
	var sb := _desktop_toast_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.content_margin_left = float(pad_x)
		sb.content_margin_right = float(pad_x)
		sb.content_margin_top = float(pad_y)
		sb.content_margin_bottom = float(pad_y)
	_desktop_toast_lbl.add_theme_font_size_override("font_size", int(round(14.5 * z)))
	_desktop_toast_panel.custom_minimum_size = Vector2(tw, roundf(36.0 * z))
	_desktop_toast_panel.offset_left = -tw * 0.5
	_desktop_toast_panel.offset_right = tw * 0.5
	_desktop_toast_panel.offset_top = top_h + roundf(10.0 * z)
	_desktop_toast_panel.offset_bottom = _desktop_toast_panel.offset_top + roundf(36.0 * z)
	_desktop_toast_panel.reset_size()
	var rh := maxf(_desktop_toast_panel.size.y, roundf(36.0 * z))
	_desktop_toast_panel.offset_bottom = _desktop_toast_panel.offset_top + rh


func _show_toast(msg: String) -> void:
	if _is_touch_ui:
		_show_touch_toast(msg)
		return
	if _desktop_toast_panel == null or _desktop_toast_lbl == null:
		return
	_desktop_toast_lbl.text = msg
	_sync_desktop_toast_layout()
	_desktop_toast_panel.visible = true
	_desktop_toast_until_ms = Time.get_ticks_msec() + 3600


func _build_save_load_panel() -> void:
	_save_panel = _make_modal_panel(300.0, 225.0)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_save_panel.add_child(m)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	m.add_child(v)

	var t := Label.new()
	t.text = "Lokales Spiel speichern / laden"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.set_meta("_modal_title", true)
	t.add_theme_font_size_override("font_size", int(round(20.0 * _hud_zoom)))
	ui_theme_provider.bind_label(t, UiThemeProviderScript.ROLE_TEXT_HEADING)
	v.add_child(t)

	_save_list = ItemList.new()
	_save_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_save_list.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _save_files.size():
			_save_name_input.text = _save_files[idx]
	)
	v.add_child(_save_list)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	_save_name_input = LineEdit.new()
	_save_name_input.placeholder_text = "Spielstand-Name..."
	_save_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_save_name_input)

	var save_b := Button.new()
	save_b.text = "Speichern"
	save_b.pressed.connect(func() -> void:
		if not bridge.has_active_world() or bridge.is_multiplayer_active():
			_save_status_lbl.text = "Speichern ist nur im Einzelspieler möglich."
			return
		var nm := _save_name_input.text.strip_edges().replace("/", "_").replace("\\", "_")
		if nm.is_empty():
			nm = "spielstand_%d" % int(Time.get_unix_time_from_system())
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVES_DIR))
		var p_save := SAVES_DIR + "/" + nm + ".aoesave"
		var ok := bridge.save_local_game(ProjectSettings.globalize_path(p_save))
		if ok:
			var meta := {"name": nm, "time": Time.get_datetime_string_from_system(false, true), "tick": _last_fetched_tick}
			var mf := FileAccess.open(SAVES_DIR + "/" + nm + ".meta.json", FileAccess.WRITE)
			if mf != null:
				mf.store_string(JSON.stringify(meta))
			_save_status_lbl.text = "✓ Gespeichert als '%s'!" % nm
			_refresh_save_list()
		else:
			_save_status_lbl.text = "Fehler beim Speichern."
	)
	_save_save_btn = save_b
	row.add_child(save_b)

	var load_b := Button.new()
	load_b.text = "Laden"
	load_b.pressed.connect(func() -> void:
		if _app_screen != AppScreen.MAIN_MENU:
			_save_status_lbl.text = "Spielstände können nur über das Hauptmenü geladen werden."
			return
		var nm := _save_name_input.text.strip_edges()
		if nm.is_empty() and _save_list.get_selected_items().size() > 0:
			nm = _save_files[_save_list.get_selected_items()[0]]
		if nm.is_empty():
			return
		var p_save := SAVES_DIR + "/" + nm + ".aoesave"
		if bridge.load_local_game(ProjectSettings.globalize_path(p_save)):
			_paused = false
			_summary_shown_for_match = false
			_last_seen_turn = -1
			_last_fetched_tick = -1
			_force_snapshot_refresh = true
			_close_all_modals()
			_set_app_screen(AppScreen.IN_GAME)
			_sync_map_from_bridge()
			_center_camera_on_player_base()
			_show_toast("Spielstand '%s' geladen!" % nm)
		else:
			_save_status_lbl.text = "Spielstand konnte nicht geladen werden."
	)
	_save_load_btn = load_b
	row.add_child(load_b)

	_save_status_lbl = Label.new()
	v.add_child(_save_status_lbl)

	var close_b := Button.new()
	close_b.text = "Schließen"
	close_b.pressed.connect(func() -> void:
		_save_panel.visible = false
		_sync_modal_backdrop()
	)
	v.add_child(close_b)


func _open_save_load_panel(save_mode: bool) -> void:
	if _save_panel == null:
		return
	_close_all_modals()
	_refresh_save_list()
	var from_main_menu := (_app_screen == AppScreen.MAIN_MENU)
	if _save_save_btn != null:
		_save_save_btn.visible = save_mode and not from_main_menu
	if _save_load_btn != null:
		_save_load_btn.visible = from_main_menu
	if save_mode and not from_main_menu:
		_save_name_input.text = "aoe_%s" % Time.get_date_string_from_system()
		_save_status_lbl.text = "Aktuelles Gefecht speichern (Laden über den Startscreen)."
	else:
		_save_status_lbl.text = "Wähle einen Spielstand zum Laden."
	_save_panel.visible = true
	_sync_modal_backdrop()


func _refresh_save_list() -> void:
	_save_files.clear()
	_save_list.clear()
	var abs_dir := ProjectSettings.globalize_path(SAVES_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var d := DirAccess.open(abs_dir)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if not d.current_is_dir() and fn.ends_with(".aoesave"):
			var stem := fn.substr(0, fn.length() - 8)
			_save_files.append(stem)
			var meta_lbl := stem
			var mp := SAVES_DIR + "/" + stem + ".meta.json"
			if FileAccess.file_exists(mp):
				var parsed = JSON.parse_string(FileAccess.get_file_as_string(mp))
				if parsed is Dictionary:
					meta_lbl = "%s  (%s)" % [stem, str(parsed.get("time", ""))]
			_save_list.add_item(meta_lbl)
		fn = d.get_next()
	d.list_dir_end()


func _build_history_panel() -> void:
	_history_panel = _make_modal_panel(460.0, 290.0)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_history_panel.add_child(m)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	m.add_child(v)

	var t := Label.new()
	t.text = "Statistiken & Spielverlauf"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.set_meta("_modal_title", true)
	t.add_theme_font_size_override("font_size", int(round(21.0 * _hud_zoom)))
	ui_theme_provider.bind_label(t, UiThemeProviderScript.ROLE_TEXT_HEADING)
	v.add_child(t)

	_history_offline_lbl = Label.new()
	_history_offline_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_theme_provider.bind_label(_history_offline_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	v.add_child(_history_offline_lbl)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)

	_history_list = ItemList.new()
	_history_list.custom_minimum_size = Vector2(260, 0)
	_history_list.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _history_entries.size():
			var e: Dictionary = _history_entries[idx]
			var s_obj = JSON.parse_string(str(e.get("summary_json", "{}")))
			if s_obj is Dictionary:
				_history_chart.set_data(s_obj.get("timeline", []), s_obj.get("players", []), "score")
				var p_lines: Array[String] = ["[b]Match: %s[/b] (%s · %s · %ds)" % [str(e.get("match_id", "")), str(e.get("map_type", "")), str(e.get("map_size", "")), int(e.get("duration_secs", 0))]]
				for p in s_obj.get("players", []):
					p_lines.append("  • %s (%s): %d Pkt | K/D %d/%d | %s" % [str(p.get("username", "?")), str(p.get("civ", "?")), int(p.get("score", 0)), int(p.get("units_killed", 0)), int(p.get("units_lost", 0)), "SIEG" if bool(p.get("won", false)) else "-"])
				_history_detail_rtl.text = "\n".join(p_lines)
	)
	split.add_child(_history_list)

	var right_v := VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.add_theme_constant_override("separation", 6)
	split.add_child(right_v)

	_history_chart = StatsChartScript.new()
	_history_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_history_chart.custom_minimum_size = Vector2(0, 180)
	right_v.add_child(_history_chart)

	_history_detail_rtl = RichTextLabel.new()
	_history_detail_rtl.bbcode_enabled = true
	_history_detail_rtl.custom_minimum_size = Vector2(0, 110)
	right_v.add_child(_history_detail_rtl)

	var close_b := Button.new()
	close_b.text = "Schließen"
	close_b.pressed.connect(func() -> void:
		_history_panel.visible = false
		_sync_modal_backdrop()
	)
	v.add_child(close_b)


func _open_history_panel() -> void:
	if _history_panel == null:
		return
	_close_all_modals()
	var pt := int(_offline_profile.get("playtime_secs", 0))
	_history_offline_lbl.text = "Offline-Profil: %d Spiele (%d Siege) | Spielzeit: %d min" % [
		int(_offline_profile.get("matches_played", 0)),
		int(_offline_profile.get("wins", 0)),
		pt / 60,
	]
	if _mp_connected and _mp_local_user_id >= 0:
		bridge.request_match_history(25)
		_history_detail_rtl.text = "Lade Spielverlauf vom Server..."
	else:
		_history_detail_rtl.text = "Melde dich im Multiplayer an, um den Server-Spielverlauf abzurufen."
	_history_panel.visible = true
	_sync_modal_backdrop()


func _populate_history_panel(entries: Array) -> void:
	_history_entries = entries
	if _history_list == null:
		return
	_history_list.clear()
	for e in entries:
		if e is Dictionary:
			_history_list.add_item("%s  ·  %s (%ds)" % [str(e.get("started_at", "")).substr(0, 16), str(e.get("map_type", "")), int(e.get("duration_secs", 0))])
	if entries.is_empty():
		_history_detail_rtl.text = "Noch keine abgeschlossenen Server-Matches gespeichert."
	else:
		_history_list.select(0)
		_history_list.item_selected.emit(0)


func _build_password_panel() -> void:
	_pwd_panel = _make_modal_panel(230.0, 150.0)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_pwd_panel.add_child(m)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	m.add_child(v)

	var t := Label.new()
	t.text = "Passwort ändern"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_theme_provider.bind_label(t, UiThemeProviderScript.ROLE_TEXT_HEADING)
	v.add_child(t)

	_pwd_cur_input = LineEdit.new()
	_pwd_cur_input.placeholder_text = "Aktuelles / temporäres Passwort"
	_pwd_cur_input.secret = true
	v.add_child(_pwd_cur_input)

	_pwd_new_input = LineEdit.new()
	_pwd_new_input.placeholder_text = "Neues Passwort (mind. 6 Zeichen)"
	_pwd_new_input.secret = true
	v.add_child(_pwd_new_input)

	_pwd_status_lbl = Label.new()
	_pwd_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_pwd_status_lbl)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var ok_b := Button.new()
	ok_b.text = "Ändern"
	ok_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok_b.pressed.connect(func() -> void:
		if _pwd_new_input.text.length() < 6:
			_pwd_status_lbl.text = "Mindestens 6 Zeichen erforderlich."
			return
		bridge.change_password(_pwd_cur_input.text, _pwd_new_input.text)
		_pwd_status_lbl.text = "Wird gesendet..."
	)
	row.add_child(ok_b)
	var cancel_b := Button.new()
	cancel_b.text = "Abbrechen"
	cancel_b.pressed.connect(func() -> void:
		if _pwd_forced:
			_pwd_status_lbl.text = "Bitte ändere zuerst dein zurückgesetztes Passwort."
			return
		_pwd_panel.visible = false
		_sync_modal_backdrop()
	)
	row.add_child(cancel_b)


func _open_password_panel(forced: bool) -> void:
	if _pwd_panel == null:
		return
	_pwd_forced = forced
	_pwd_cur_input.text = pass_input.text if forced else ""
	_pwd_new_input.text = ""
	_pwd_status_lbl.text = "Dein Passwort wurde vom Admin zurückgesetzt — bitte jetzt neu festlegen!" if forced else ""
	_pwd_panel.visible = true
	_sync_modal_backdrop()


func _load_encrypted_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_ENC_PATH):
		return
	var f := FileAccess.open_encrypted_with_pass(SETTINGS_ENC_PATH, FileAccess.READ, ENC_KEY)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return
	if parsed.has("theme") and str(parsed["theme"]) in theme_loader.available_themes():
		theme_loader.set_theme(str(parsed["theme"]))
	if parsed.has("sfx_theme"):
		audio_mgr.set_sfx_theme(str(parsed["sfx_theme"]))
	if parsed.has("music_playlist_sources") and parsed["music_playlist_sources"] is Dictionary:
		audio_mgr.set_playlist_sources(parsed["music_playlist_sources"], bool(parsed.get("music_shuffle", false)))
	elif parsed.has("music_shuffle"):
		audio_mgr.set_music_shuffle(bool(parsed["music_shuffle"]))
	if parsed.has("music_theme"):
		audio_mgr.set_music_theme(str(parsed["music_theme"]))
	if parsed.has("hud_style"):
		theme_loader.hud_style = str(parsed["hud_style"])
	if parsed.has("music_vol"):
		audio_mgr.set_music_volume_linear(float(parsed["music_vol"]))
	if parsed.has("sfx_vol"):
		audio_mgr.set_sfx_volume_linear(float(parsed["sfx_vol"]))
	if parsed.has("debug_overlay"):
		_debug_overlay_visible = bool(parsed["debug_overlay"])
	if parsed.has("colorblind_mode"):
		_colorblind_mode = bool(parsed["colorblind_mode"])
	if parsed.has("hud_zoom"):
		_hud_zoom = clampf(float(parsed["hud_zoom"]), HUD_ZOOM_MIN, HUD_ZOOM_MAX)
	if parsed.has("edge_scroll_speed") and camera != null:
		camera.edge_scroll_speed = clampf(float(parsed["edge_scroll_speed"]), 0.0, 1600.0)
	if parsed.has("zoom_to_cursor") and camera != null:
		camera.zoom_to_cursor = bool(parsed["zoom_to_cursor"])
	if parsed.has("video_vsync"):
		_video_vsync = bool(parsed["video_vsync"])
	if parsed.has("video_max_fps"):
		_video_max_fps = int(parsed["video_max_fps"])
	if renderer != null:
		if parsed.has("video_water_anim"):
			renderer.video_water_anim = bool(parsed["video_water_anim"])
		if parsed.has("video_soaring_birds"):
			renderer.video_soaring_birds = bool(parsed["video_soaring_birds"])
		if parsed.has("video_fast_slopes"):
			renderer.video_fast_slopes = bool(parsed["video_fast_slopes"])
		if parsed.has("video_chunk_budget"):
			renderer.video_chunk_budget = clampi(int(parsed["video_chunk_budget"]), 1, 6)
	if parsed.has("keybindings") and parsed["keybindings"] is Dictionary:
		for k in parsed["keybindings"]:
			if DEFAULT_KEYBINDINGS.has(k):
				_keybindings[k] = int(parsed["keybindings"][k])
	if parsed.has("setup") and parsed["setup"] is Dictionary:
		for k in parsed["setup"]:
			_current_setup[k] = parsed["setup"][k]


func _save_encrypted_settings() -> void:
	var f := FileAccess.open_encrypted_with_pass(SETTINGS_ENC_PATH, FileAccess.WRITE, ENC_KEY)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"theme": theme_loader.active_theme,
		"sfx_theme": audio_mgr.sfx_theme,
		"music_theme": audio_mgr.music_theme,
		"music_playlist_sources": audio_mgr.music_playlist_sources,
		"music_shuffle": audio_mgr.music_shuffle,
		"hud_style": theme_loader.hud_style,
		"music_vol": audio_mgr.music_volume_linear,
		"sfx_vol": audio_mgr.sfx_volume_linear,
		"debug_overlay": _debug_overlay_visible,
		"colorblind_mode": _colorblind_mode,
		"hud_zoom": _hud_zoom,
		"edge_scroll_speed": camera.edge_scroll_speed if camera != null else 720.0,
		"zoom_to_cursor": camera.zoom_to_cursor if camera != null else false,
		"video_vsync": _video_vsync,
		"video_max_fps": _video_max_fps,
		"video_water_anim": renderer.video_water_anim if renderer != null else true,
		"video_soaring_birds": renderer.video_soaring_birds if renderer != null else true,
		"video_fast_slopes": renderer.video_fast_slopes if renderer != null else false,
		"video_chunk_budget": renderer.video_chunk_budget if renderer != null else 2,
		"keybindings": _keybindings,
		"setup": _current_setup,
	}))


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

func _build_assets_import_panel() -> void:
	_assets_import_panel = _make_modal_panel(380.0, 270.0)
	_assets_import_mutex = Mutex.new()
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_assets_import_panel.add_child(m)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	scroll.add_child(v)

	var t := Label.new()
	t.text = "Original 1997 Assets importieren"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.set_meta("_modal_title", true)
	t.add_theme_font_size_override("font_size", int(round(20.0 * _effective_hud_zoom())))
	v.add_child(t)

	var info := Label.new()
	if OS.has_feature("android"):
		info.text = "Wähle 'AoE-Original-1997-Assets-Addon.zip' über die Android-System-Dateiauswahl (SAF — funktioniert auch auf GrapheneOS!), per Downloads-Suche oder per LAN-URL. Daten werden im Hintergrund nach user://original_assets/ entpackt."
	else:
		info.text = "Wähle 'AoE-Original-1997-Assets-Addon.zip' aus Downloads, per Dateiauswahl oder direkt per LAN-URL. Die Daten werden im Hintergrund nach user://original_assets/ entpackt."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(info)

	_assets_import_action_btns.clear()

	var pick_btn := Button.new()
	pick_btn.text = ".zip Datei auswählen (Empfohlen / SAF)..." if OS.has_feature("android") else ".zip Datei auswählen..."
	pick_btn.custom_minimum_size = Vector2(0, 44)
	pick_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
			var start_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
			var cb := func(status: bool, selected_paths: PackedStringArray, _filter_idx: int) -> void:
				if status and selected_paths.size() > 0:
					# Defer out of native Android/OS dialog callback so the GL surface resumes cleanly (no black screen)!
					call_deferred("_import_original_assets_zip", selected_paths[0])
			DisplayServer.file_dialog_show(
				"AoE 1997 Asset-Paket (.zip) auswählen",
				start_dir,
				"",
				false,
				DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
				PackedStringArray(["*.zip ; Asset-Pakete ; application/zip"]),
				cb
			)
		elif _assets_import_file_dlg != null:
			_assets_import_file_dlg.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
			_assets_import_file_dlg.popup_centered_ratio(0.85)
	)
	v.add_child(pick_btn)
	_assets_import_action_btns.append(pick_btn)

	if OS.has_feature("android"):
		var perm_btn := Button.new()
		perm_btn.text = "Speicher-Berechtigung anfordern (Android / GrapheneOS)"
		perm_btn.custom_minimum_size = Vector2(0, 42)
		perm_btn.pressed.connect(func() -> void:
			var granted := OS.request_permissions()
			if granted:
				_assets_import_status_lbl.text = "✓ Speicher-Berechtigung erteilt! Klicke jetzt auf 'Downloads durchsuchen'."
			else:
				_assets_import_status_lbl.text = "Berechtigung angefordert. Tipp für GrapheneOS: Apps → AoE Remake → Berechtigungen → Speicher-Bereiche (Storage Scopes) → Downloads-Ordner freigeben — oder direkt '.zip Datei auswählen' / LAN-URL nutzen!"
		)
		v.add_child(perm_btn)
		_assets_import_action_btns.append(perm_btn)

	var scan_btn := Button.new()
	scan_btn.text = "Downloads & App-Ordner durchsuchen"
	scan_btn.custom_minimum_size = Vector2(0, 42)
	scan_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		_scan_and_import_assets_zip()
	)
	v.add_child(scan_btn)
	_assets_import_action_btns.append(scan_btn)

	var url_row := HBoxContainer.new()
	url_row.add_theme_constant_override("separation", 6)
	v.add_child(url_row)
	_assets_import_url_input = LineEdit.new()
	_assets_import_url_input.placeholder_text = "http://192.168.178.x:8080/AoE-Original-1997-Assets-Addon.zip"
	_assets_import_url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	url_row.add_child(_assets_import_url_input)
	var dl_btn := Button.new()
	dl_btn.text = "Laden"
	dl_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		var u := _assets_import_url_input.text.strip_edges()
		if u.is_empty() or (not u.begins_with("http://") and not u.begins_with("https://")):
			_assets_import_status_lbl.text = "Bitte gültige http:// oder https:// URL eingeben."
			return
		var target := OS.get_user_data_dir().path_join("import_tmp.zip")
		_assets_import_http.download_file = target
		_assets_import_downloading = true
		_assets_import_started_ms = Time.get_ticks_msec()
		_assets_import_stage = "download"
		_assets_import_pct = 0.0
		_set_assets_import_busy(true)
		_show_assets_import_progress(true, "◐ Verbinde & lade Asset-Paket…", 0.0, u)
		var err := _assets_import_http.request(u)
		if err != OK:
			_assets_import_downloading = false
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Download konnte nicht gestartet werden (Code %d)." % err
	)
	url_row.add_child(dl_btn)
	_assets_import_action_btns.append(dl_btn)

	# Dedicated animated loading & progress card (visible during download, Android SAF copy, extract & reload!)
	_assets_import_prog_panel = PanelContainer.new()
	_assets_import_prog_panel.visible = false
	_assets_import_prog_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.09, 0.08, 0.05, 0.96), Color(0.92, 0.76, 0.34, 0.95), 2, 8))
	v.add_child(_assets_import_prog_panel)

	var pm := MarginContainer.new()
	pm.add_theme_constant_override("margin_left", 10)
	pm.add_theme_constant_override("margin_right", 10)
	pm.add_theme_constant_override("margin_top", 8)
	pm.add_theme_constant_override("margin_bottom", 8)
	_assets_import_prog_panel.add_child(pm)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 6)
	pm.add_child(pv)

	_assets_import_spinner_lbl = Label.new()
	_assets_import_spinner_lbl.text = "◐ Bereite Import vor…  0%"
	ui_theme_provider.bind_label(_assets_import_spinner_lbl, UiThemeProviderScript.ROLE_TEXT_HEADING)
	_assets_import_spinner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(_assets_import_spinner_lbl)

	_assets_import_progress = ProgressBar.new()
	_assets_import_progress.min_value = 0.0
	_assets_import_progress.max_value = 100.0
	_assets_import_progress.value = 0.0
	_assets_import_progress.show_percentage = false
	_assets_import_progress.custom_minimum_size = Vector2(0, 22)
	var pbg := StyleBoxFlat.new()
	pbg.bg_color = Color(0.16, 0.14, 0.10, 1.0)
	pbg.border_color = Color(0.55, 0.44, 0.22, 0.9)
	pbg.set_border_width_all(1)
	pbg.set_corner_radius_all(4)
	var pfill := StyleBoxFlat.new()
	pfill.bg_color = Color(0.92, 0.74, 0.26, 1.0)
	pfill.set_corner_radius_all(4)
	_assets_import_progress.add_theme_stylebox_override("background", pbg)
	_assets_import_progress.add_theme_stylebox_override("fill", pfill)
	pv.add_child(_assets_import_progress)

	_assets_import_detail_lbl = Label.new()
	_assets_import_detail_lbl.text = ""
	_assets_import_detail_lbl.clip_text = true
	_assets_import_detail_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ui_theme_provider.bind_label(_assets_import_detail_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	pv.add_child(_assets_import_detail_lbl)

	_assets_import_status_lbl = Label.new()
	_assets_import_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_assets_import_status_lbl.text = "Bereit."
	v.add_child(_assets_import_status_lbl)

	_assets_import_close_btn = Button.new()
	_assets_import_close_btn.text = "Schließen"
	_assets_import_close_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		_assets_import_panel.visible = false
		_sync_modal_backdrop()
	)
	v.add_child(_assets_import_close_btn)

	_assets_import_http = HTTPRequest.new()
	_assets_import_http.request_completed.connect(func(result: int, code: int, _hdrs: PackedStringArray, _body: PackedByteArray) -> void:
		_assets_import_downloading = false
		var dl_file := _assets_import_http.download_file
		_assets_import_http.download_file = ""
		if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Download fehlgeschlagen (HTTP %d, Result %d)." % [code, result]
			return
		_assets_import_cleanup_zip = dl_file
		_import_original_assets_zip(dl_file)
	)
	add_child(_assets_import_http)

	_assets_import_file_dlg = FileDialog.new()
	_assets_import_file_dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_assets_import_file_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_assets_import_file_dlg.use_native_dialog = true
	_assets_import_file_dlg.filters = PackedStringArray(["*.zip ; Asset-Pakete ; application/zip"])
	_assets_import_file_dlg.file_selected.connect(func(path: String) -> void:
		call_deferred("_import_original_assets_zip", path)
	)
	canvas_layer.add_child(_assets_import_file_dlg)


func _set_assets_import_busy(busy: bool) -> void:
	DisplayServer.screen_set_keep_on(busy)
	for b in _assets_import_action_btns:
		if b != null:
			b.disabled = busy
	if _assets_import_url_input != null:
		_assets_import_url_input.editable = not busy
	if _assets_import_close_btn != null:
		_assets_import_close_btn.disabled = busy
		_assets_import_close_btn.text = "Import läuft…" if busy else "Schließen"


func _show_assets_import_progress(vis: bool, headline: String = "", pct: float = 0.0, detail: String = "") -> void:
	if _assets_import_prog_panel != null:
		_assets_import_prog_panel.visible = vis
	if _assets_import_spinner_lbl != null and not headline.is_empty():
		_assets_import_spinner_lbl.text = headline
	if _assets_import_progress != null:
		_assets_import_progress.value = clampf(pct, 0.0, 100.0)
	if _assets_import_detail_lbl != null:
		_assets_import_detail_lbl.text = detail


func _zip_has_asset_manifest(zip_path: String) -> bool:
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return false
	var ok := false
	for fn in zr.get_files():
		var norm := fn.replace("\\", "/")
		if norm == "manifest.json" or norm.ends_with("/manifest.json"):
			ok = true
			break
	zr.close()
	return ok


func _scan_and_import_assets_zip() -> void:
	if OS.has_feature("android"):
		OS.request_permissions()
	var unpacked_manifest := OS.get_user_data_dir().path_join("original_assets/manifest.json")
	if FileAccess.file_exists(unpacked_manifest):
		_assets_import_started_ms = Time.get_ticks_msec()
		_set_assets_import_busy(true)
		_finalize_assets_import(1)
		return
	var dirs: Array[String] = [
		OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS),
		OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("AoE-Original-Assets"),
		"/storage/emulated/0/Download",
		"/sdcard/Download",
		OS.get_user_data_dir(),
		OS.get_executable_path().get_base_dir(),
	]
	var seen_dirs: Dictionary = {}
	var readable_dirs := 0
	for raw_dir in dirs:
		if raw_dir.is_empty() or seen_dirs.has(raw_dir):
			continue
		seen_dirs[raw_dir] = true
		for known_name in ["AoE-Original-1997-Assets-Addon.zip", "original_assets.zip"]:
			var kp := raw_dir.path_join(known_name)
			if FileAccess.file_exists(kp):
				_import_original_assets_zip(kp)
				return
		var da := DirAccess.open(raw_dir)
		if da == null:
			continue
		readable_dirs += 1
		da.list_dir_begin()
		var fname := da.get_next()
		while not fname.is_empty():
			if not da.current_is_dir() and fname.to_lower().ends_with(".zip"):
				var full_p := raw_dir.path_join(fname)
				if _zip_has_asset_manifest(full_p):
					da.list_dir_end()
					_import_original_assets_zip(full_p)
					return
			fname = da.get_next()
		da.list_dir_end()
	if OS.has_feature("android") and readable_dirs <= 1:
		_assets_import_status_lbl.text = "Kein direkter Zugriff auf Downloads (Android Scoped Storage / GrapheneOS). Nutze oben '.zip Datei auswählen (SAF)', erteile 'Speicher-Bereiche' (Storage Scopes) oder lade per LAN-URL!"
	else:
		_assets_import_status_lbl.text = "Keine gültige 1997-Assets .zip in Downloads gefunden — nutze '.zip Datei auswählen...' oder LAN-URL."


func _open_assets_import_panel() -> void:
	if _assets_import_panel == null:
		return
	_close_all_modals()
	if not _assets_import_active and not _assets_import_downloading:
		_show_assets_import_progress(false)
		_assets_import_status_lbl.text = "Bereit. (Aktuell: %s)" % theme_loader.original_assets_source_label()
	_assets_import_panel.visible = true
	_sync_modal_backdrop()


func _import_original_assets_zip(zip_path: String) -> void:
	if _assets_import_active or _assets_import_finalizing:
		return
	if _assets_import_panel != null:
		_assets_import_panel.visible = true
		_sync_modal_backdrop()
	_assets_import_active = true
	_assets_import_cancel = false
	_assets_import_started_ms = Time.get_ticks_msec()
	_assets_import_spin_accum = 0.0
	_assets_import_files_done = 0
	_assets_import_files_total = 0
	_assets_import_bytes_done = 0
	_assets_import_bytes_total = 0
	_assets_import_cur_file = ""
	_assets_import_err = ""
	_set_assets_import_busy(true)
	_assets_import_status_lbl.text = "Starte Import von '%s'…" % zip_path.get_file()

	# On Android SAF, `content://` URIs MUST be streamed sequentially once into local app-private storage!
	# Once local (or for direct file paths), Rust `bridge.start_zip_extract()` runs a single-pass O(N) extraction in ~1-2s!
	var needs_stage := zip_path.begins_with("content://")
	if not needs_stage:
		var abs_zip := ProjectSettings.globalize_path(zip_path)
		if not FileAccess.file_exists(abs_zip):
			needs_stage = true
		else:
			zip_path = abs_zip

	if needs_stage:
		_assets_stage_src = FileAccess.open(zip_path, FileAccess.READ)
		if _assets_stage_src == null:
			_assets_import_active = false
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Datei konnte nicht geöffnet werden (Android-Zugriff verweigert). Tipp: Datei über '.zip Datei auswählen (SAF)' oder LAN-URL laden!"
			return
		_assets_stage_out_path = OS.get_user_data_dir().path_join("import_stage.zip")
		_assets_stage_dst = FileAccess.open(_assets_stage_out_path, FileAccess.WRITE)
		if _assets_stage_dst == null:
			_assets_stage_src.close()
			_assets_stage_src = null
			_assets_import_active = false
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Zwischenspeicher in user:// konnte nicht angelegt werden (Speicherplatz prüfen)."
			return
		_assets_import_bytes_total = _assets_stage_src.get_length()
		_assets_import_bytes_done = 0
		_assets_import_cleanup_zip = _assets_stage_out_path
		_assets_import_stage = "stage_copy"
		_assets_import_pct = 1.0
		_show_assets_import_progress(true, "◐ Kopiere Archiv aus Android-Speicher…  0%", 1.0, "0,0 MB gelesen")
		return

	_launch_extract_thread(zip_path)


func _launch_extract_thread(local_zip_path: String) -> void:
	var dest_orig := OS.get_user_data_dir().path_join("original_assets")
	var dest_hd := OS.get_user_data_dir().path_join("original_assets_hd")
	var pct_base := 20.0 if not _assets_stage_out_path.is_empty() else 0.0
	_assets_import_pct_base = pct_base
	_assets_import_stage = "extract"
	_assets_import_pct = maxf(pct_base, 2.0)
	_show_assets_import_progress(true, "◐ Entpacke Original-1997-Assets…", _assets_import_pct, "Analysiere ZIP-Inhaltsverzeichnis…")

	# Prefer native Rust single-pass O(N) buffered ZIP extractor (1000x faster than Godot ZIPReader on Android!)
	if bridge != null and bridge.has_method("start_zip_extract"):
		if bridge.start_zip_extract(local_zip_path, dest_orig, dest_hd):
			_assets_import_use_rust = true
			return

	_assets_import_use_rust = false
	_assets_import_mutex.lock()
	_assets_import_stage = "extract"
	_assets_import_pct = 20.0 if not _assets_stage_out_path.is_empty() else 2.0
	_assets_import_files_done = 0
	_assets_import_files_total = 0
	_assets_import_cur_file = local_zip_path.get_file()
	_assets_import_err = ""
	_assets_import_mutex.unlock()

	_assets_import_thread = Thread.new()
	var err := _assets_import_thread.start(_assets_extract_worker.bind(local_zip_path, dest_orig, dest_hd, pct_base))
	if err != OK:
		_assets_import_thread = null
		# Synchronous fallback if Thread creation is unavailable on an exotic device
		_assets_extract_worker(local_zip_path, dest_orig, dest_hd, pct_base)


func _assets_extract_worker(local_zip_path: String, dest_root: String, hd_root: String, pct_base: float) -> void:
	var zr := ZIPReader.new()
	var err := zr.open(local_zip_path)
	if err != OK:
		_assets_import_mutex.lock()
		_assets_import_stage = "error"
		_assets_import_err = "ZIP konnte nicht geöffnet werden (Fehler %d)." % err
		_assets_import_mutex.unlock()
		return

	DirAccess.make_dir_recursive_absolute(dest_root)
	var all_entries := zr.get_files()
	var entries: PackedStringArray = PackedStringArray()
	for raw_e in all_entries:
		if raw_e.ends_with("/"):
			continue
		var norm := raw_e.replace("\\", "/")
		if norm.contains(".."):
			continue
		entries.append(raw_e)

	var total := entries.size()
	if total == 0:
		zr.close()
		_assets_import_mutex.lock()
		_assets_import_stage = "error"
		_assets_import_err = "Keine Dateien im ZIP-Archiv gefunden."
		_assets_import_mutex.unlock()
		return

	_assets_import_mutex.lock()
	_assets_import_files_total = total
	_assets_import_mutex.unlock()

	var created_dirs: Dictionary = {}
	created_dirs[dest_root] = true
	var extracted := 0
	var pct_span := 94.0 - pct_base

	for i in range(total):
		if _assets_import_cancel:
			break
		var raw_entry := entries[i]
		var rel := raw_entry.replace("\\", "/")
		var out_path := ""
		if rel.begins_with("original_assets_hd/"):
			out_path = hd_root.path_join(rel.substr("original_assets_hd/".length()))
		else:
			if rel.begins_with("original_assets/"):
				rel = rel.substr("original_assets/".length())
			out_path = dest_root.path_join(rel)
		var base_dir := out_path.get_base_dir()
		if not created_dirs.has(base_dir):
			DirAccess.make_dir_recursive_absolute(base_dir)
			created_dirs[base_dir] = true
		var bytes := zr.read_file(raw_entry)
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(bytes)
			f.close()
			extracted += 1
		if (i % 8) == 0 or i == total - 1:
			_assets_import_mutex.lock()
			_assets_import_files_done = extracted
			_assets_import_pct = pct_base + (float(i + 1) / float(total)) * pct_span
			_assets_import_cur_file = rel
			_assets_import_mutex.unlock()

	zr.close()
	_assets_import_mutex.lock()
	_assets_import_files_done = extracted
	_assets_import_pct = 95.0
	_assets_import_stage = "done" if not _assets_import_cancel else "error"
	if _assets_import_cancel:
		_assets_import_err = "Import abgebrochen."
	_assets_import_mutex.unlock()


func _poll_assets_import(delta: float) -> void:
	const SPIN_FRAMES: PackedStringArray = ["◐", "◓", "◑", "◒"]
	_assets_import_spin_accum += delta
	if _assets_import_spin_accum >= 0.12:
		_assets_import_spin_accum = 0.0
		_assets_import_spin_idx = (_assets_import_spin_idx + 1) % SPIN_FRAMES.size()
	var sp := SPIN_FRAMES[_assets_import_spin_idx]
	var elapsed_s := int((Time.get_ticks_msec() - _assets_import_started_ms) / 1000)
	var time_s := _format_replay_time(elapsed_s)

	# 1. Live LAN-URL HTTP Download progress
	if _assets_import_downloading and _assets_import_http != null:
		var got := _assets_import_http.get_downloaded_bytes()
		var tot := _assets_import_http.get_body_size()
		var pct := (float(got) / float(tot)) * 100.0 if tot > 0 else fmod(float(elapsed_s) * 12.0, 95.0)
		var detail := "%.1f / %.1f MB · %s" % [float(got) / 1048576.0, float(tot) / 1048576.0, time_s] if tot > 0 else ("%.1f MB geladen · %s" % [float(got) / 1048576.0, time_s])
		_show_assets_import_progress(true, "%s Lade Asset-Paket herunter…  %d%%" % [sp, int(round(pct))], pct, detail)
		return

	if not _assets_import_active:
		return

	# 2. Non-blocking chunked copy for Android SAF `content://` URIs (~12 ms frame budget -> smooth 60 FPS, zero black screen!)
	if _assets_import_stage == "stage_copy":
		if _assets_stage_src == null or _assets_stage_dst == null:
			_assets_import_stage = "error"
			_assets_import_err = "SAF-Lesezugriff unterbrochen."
		else:
			var t0 := Time.get_ticks_msec()
			var chunk_bytes := 1048576  # 1 MB sequential chunks
			var eof_hit := false
			while Time.get_ticks_msec() - t0 < 12:
				var buf := _assets_stage_src.get_buffer(chunk_bytes)
				if buf.is_empty():
					eof_hit = true
					break
				_assets_stage_dst.store_buffer(buf)
				_assets_import_bytes_done += buf.size()
				if _assets_stage_src.eof_reached():
					eof_hit = true
					break
			var ratio := clampf(float(_assets_import_bytes_done) / maxf(float(_assets_import_bytes_total), 1.0), 0.0, 1.0) if _assets_import_bytes_total > 0 else 0.5
			var pct := 1.0 + ratio * 19.0
			var mb_done := float(_assets_import_bytes_done) / 1048576.0
			var mb_tot := float(_assets_import_bytes_total) / 1048576.0
			var det := "%.1f / %.1f MB kopiert · %s" % [mb_done, mb_tot, time_s] if _assets_import_bytes_total > 0 else ("%.1f MB kopiert · %s" % [mb_done, time_s])
			_show_assets_import_progress(true, "%s Kopiere Archiv aus Android-Speicher…  %d%%" % [sp, int(round(pct))], pct, det)
			if eof_hit:
				_assets_stage_src.close()
				_assets_stage_dst.close()
				_assets_stage_src = null
				_assets_stage_dst = null
				_launch_extract_thread(_assets_stage_out_path)
		return

	# 3. Poll background extraction worker (native Rust single-pass O(N) preferred, GDScript Thread fallback)
	var st := ""
	var pct_now := _assets_import_pct
	var done_n := 0
	var tot_n := 0
	var cur_f := ""
	var err_s := ""
	var mb_s := ""

	if _assets_import_use_rust and bridge != null and bridge.has_method("get_zip_extract_status_json"):
		var raw_st := str(bridge.get_zip_extract_status_json())
		var parsed = JSON.parse_string(raw_st) if not raw_st.is_empty() else {}
		if parsed is Dictionary:
			st = str(parsed.get("stage", "extract"))
			done_n = int(parsed.get("done", 0))
			tot_n = int(parsed.get("total", 0))
			cur_f = str(parsed.get("cur_file", ""))
			err_s = str(parsed.get("error", ""))
			var b_done := int(parsed.get("bytes_done", 0))
			if b_done > 0:
				mb_s = " · %.1f MB" % (float(b_done) / 1048576.0)
			var span := 94.0 - _assets_import_pct_base
			pct_now = _assets_import_pct_base + (float(done_n) / maxf(float(tot_n), 1.0)) * span if tot_n > 0 else maxf(_assets_import_pct_base, 2.0)
	else:
		_assets_import_mutex.lock()
		st = _assets_import_stage
		pct_now = _assets_import_pct
		done_n = _assets_import_files_done
		tot_n = _assets_import_files_total
		cur_f = _assets_import_cur_file
		err_s = _assets_import_err
		_assets_import_mutex.unlock()

	if st == "extract":
		var det := "%d / %d Dateien%s · %s · %s" % [done_n, tot_n, mb_s, time_s, cur_f] if tot_n > 0 else ("Öffne Archiv… · %s" % time_s)
		_show_assets_import_progress(true, "%s Entpacke Original-1997-Assets…  %d%%" % [sp, int(round(pct_now))], pct_now, det)
	elif st == "done":
		_assets_import_active = false
		_assets_import_use_rust = false
		if _assets_import_thread != null and _assets_import_thread.is_started():
			_assets_import_thread.wait_to_finish()
		_assets_import_thread = null
		_cleanup_temp_import_zip()
		_finalize_assets_import(done_n)
	elif st == "error":
		_assets_import_active = false
		_assets_import_use_rust = false
		if _assets_import_thread != null and _assets_import_thread.is_started():
			_assets_import_thread.wait_to_finish()
		_assets_import_thread = null
		_cleanup_temp_import_zip()
		_set_assets_import_busy(false)
		_show_assets_import_progress(false)
		_assets_import_status_lbl.text = "✗ " + err_s


func _cleanup_temp_import_zip() -> void:
	if not _assets_import_cleanup_zip.is_empty():
		DirAccess.remove_absolute(_assets_import_cleanup_zip)
		_assets_import_cleanup_zip = ""
	_assets_stage_out_path = ""


func _finalize_assets_import(extracted: int) -> void:
	_assets_import_finalizing = true
	_show_assets_import_progress(true, "◐ Aktiviere Original-1997-Grafik & Audio…  97%", 97.0, "%d Dateien entpackt — lade Manifest & Sound-Katalog…" % extracted)
	await get_tree().process_frame
	await get_tree().process_frame
	if theme_loader.reload_original_assets():
		_refresh_classic_setup()
		audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
		audio_mgr.set_audio_theme(ThemeLoader.THEME_ORIGINAL)
		_sync_theme_everywhere()
		_save_encrypted_settings()
		_show_assets_import_progress(true, "✓ Import abgeschlossen!  100%", 100.0, "%d Dateien geladen — Original-1997-Theme aktiv." % extracted)
		_assets_import_status_lbl.text = "✓ %d Dateien importiert! Original-1997-Theme aktiv." % extracted
		_show_toast("1997-Assets erfolgreich importiert (%d Dateien)!" % extracted)
	else:
		_show_assets_import_progress(false)
		_assets_import_status_lbl.text = "Entpackt (%d Dateien), aber manifest.json fehlt im Archiv!" % extracted
	_assets_import_finalizing = false
	_set_assets_import_busy(false)


# ---------------------------------------------------------------------------
# Artifact Helper, Keybindings, HUD Zoom, Original 1997 Cursors & GitHub Updater
# ---------------------------------------------------------------------------

func _selected_artifact_ids() -> Array[int]:
	var out: Array[int] = []
	for a in _latest_snapshot.get("artifacts", []):
		if renderer.selected_unit_ids.has(int(a["id"])):
			out.append(int(a["id"]))
	return out


func _reset_keybindings_to_defaults() -> void:
	_keybindings = DEFAULT_KEYBINDINGS.duplicate()


func _get_keybind(action: String) -> int:
	return int(_keybindings.get(action, DEFAULT_KEYBINDINGS.get(action, 0)))


func _refresh_keybind_buttons() -> void:
	for act_key in _keybind_buttons:
		var btn: Button = _keybind_buttons[act_key]
		if btn == null:
			continue
		if _rebinding_action == act_key:
			btn.text = "[ Taste drücken... ]"
		else:
			var kc := _get_keybind(act_key)
			var kname := OS.get_keycode_string(kc) if kc != 0 else "-"
			btn.text = kname if not kname.is_empty() else str(kc)


func _apply_startscreen_zoom(z: float) -> void:
	var vp := get_viewport_rect().size if get_viewport() != null else Vector2(1280.0, 720.0)
	var safe_w := maxf(vp.x - 40.0, 480.0)
	var btn_w := clampf(roundf(340.0 * z), 210.0, (safe_w - 30.0) * 0.48)
	var cta_h := roundf((76.0 if _is_touch_ui else 74.0) * z)
	var util_h := roundf((50.0 if _is_touch_ui else 48.0) * z)
	var cta_fs := int(round(28.0 * minf(z, btn_w / 280.0)))
	var util_fs := int(round(16.0 * z))

	if _menu_hero_box != null:
		var hero_hw := minf(btn_w + 30.0, safe_w * 0.48)
		_menu_hero_box.offset_left = -hero_hw
		_menu_hero_box.offset_right = hero_hw
	if _menu_hero_title != null:
		_menu_hero_title.add_theme_font_size_override("font_size", int(round((44.0 if _is_touch_ui else 54.0) * minf(z, safe_w / 900.0))))
	if _menu_hero_sub != null:
		_menu_hero_sub.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	for cta in [_menu_sp_btn, _menu_mp_btn]:
		if cta != null:
			cta.custom_minimum_size = Vector2(btn_w, cta_h)
			cta.add_theme_font_size_override("font_size", cta_fs)
	for ub in [_menu_load_btn, _menu_replay_btn]:
		if ub != null:
			ub.custom_minimum_size = Vector2(btn_w, util_h)
			ub.add_theme_font_size_override("font_size", util_fs)
	if _menu_corner_top_right != null:
		var ch := roundf(48.0 * z)
		_menu_corner_top_right.offset_top = 14.0
		_menu_corner_top_right.offset_bottom = 14.0 + ch
		_menu_corner_top_right.offset_right = -18.0
		_menu_corner_top_right.offset_left = -(minf(roundf(680.0 * z), safe_w))
		_menu_corner_top_right.add_theme_constant_override("separation", int(round(10.0 * z)))
		if _menu_quit_btn != null:
			_menu_quit_btn.custom_minimum_size = Vector2(roundf(44.0 * z), 0.0)
	if _menu_bot_left != null:
		var bh := roundf(44.0 * z)
		_menu_bot_left.offset_top = -(12.0 + bh)
		_menu_bot_left.offset_bottom = -12.0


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
	if _resign_confirm_panel != null:
		_scale_modal_titles(_resign_confirm_panel, z)
	if _mp_title_lbl != null:
		_mp_title_lbl.add_theme_font_size_override("font_size", int(round(20.0 * z)))
	if _mp_room_title_lbl != null:
		_mp_room_title_lbl.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	if _tech_title_lbl != null:
		_tech_title_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))
	if _summary_header_lbl != null:
		_summary_header_lbl.add_theme_font_size_override("font_size", int(round(24.0 * z)))
	if _summary_sub_lbl != null:
		_summary_sub_lbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	if _summary_chart != null and _summary_chart.has_method("set_ui_scale"):
		_summary_chart.set_ui_scale(z)
	if _history_chart != null and _history_chart.has_method("set_ui_scale"):
		_history_chart.set_ui_scale(z)
	if _tech_panel != null and _tech_panel.visible:
		_refresh_tech_tree_panel()
	if _summary_panel != null and _summary_panel.visible:
		_refresh_summary_panel()


func _scale_modal_titles(node: Node, z: float) -> void:
	if node is Label and node.has_meta("_modal_title"):
		(node as Label).add_theme_font_size_override("font_size", int(round(21.0 * z)))
	for ch in node.get_children():
		_scale_modal_titles(ch, z)


func _apply_video_settings() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if _video_vsync else DisplayServer.VSYNC_DISABLED
		)
	Engine.max_fps = maxi(0, _video_max_fps)
	if _settings_fps_opt != null:
		for i in range(_settings_fps_opt.item_count):
			if _settings_fps_opt.get_item_id(i) == _video_max_fps:
				_settings_fps_opt.selected = i
				break
	if _settings_vsync_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_vsync_btn, _video_vsync)
	if renderer != null:
		if _settings_water_anim_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_water_anim_btn, renderer.video_water_anim)
		if _settings_birds_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_birds_btn, renderer.video_soaring_birds)
		if _settings_fast_slopes_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_fast_slopes_btn, renderer.video_fast_slopes)
		if _settings_chunk_budget_slider != null:
			_settings_chunk_budget_slider.set_value_no_signal(float(renderer.video_chunk_budget))
	if camera != null:
		if _settings_edge_scroll_slider != null:
			_settings_edge_scroll_slider.set_value_no_signal(camera.edge_scroll_speed)
		if _settings_zoom_cursor_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_zoom_cursor_btn, camera.zoom_to_cursor)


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
	return clampf(_hud_zoom * ds, HUD_ZOOM_MIN, HUD_ZOOM_MAX * ds)


func _hud_bar_zoom() -> float:
	var ds := _display_scale_factor()
	var z := _effective_hud_zoom()
	if get_viewport() != null:
		var vp_h := get_viewport().get_visible_rect().size.y
		if vp_h > 100.0:
			# Allow full 200% on 1080p/4K+, while preserving map playability on smaller windows.
			z = minf(z, clampf((vp_h * 0.76) / 232.0, HUD_ZOOM_MIN, HUD_ZOOM_MAX * ds))
	return z


func _top_bar_action_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for b in [idle_btn, speed_btn, pause_btn, _autofarm_btn, tech_btn, diplo_btn, theme_btn, music_btn, _settings_btn]:
		if b != null:
			out.append(b)
	return out


func _sync_top_bar_rows(two_row: bool) -> void:
	if _is_touch_ui or top_bar == null:
		return
	if two_row and _top_btn_bar == null:
		_top_btn_bar = HBoxContainer.new()
		_top_btn_bar.name = "TopBtnBar"
		_top_btn_bar.anchor_left = 0.0
		_top_btn_bar.anchor_right = 1.0
		_top_btn_bar.anchor_top = 0.0
		_top_btn_bar.anchor_bottom = 0.0
		_top_btn_bar.offset_left = 8.0
		_top_btn_bar.offset_right = -8.0
		_top_btn_bar.alignment = BoxContainer.ALIGNMENT_END
		_top_btn_bar.add_theme_constant_override("separation", 6)
		_top_btn_bar.theme = top_bar.theme
		canvas_layer.add_child(_top_btn_bar)
		canvas_layer.move_child(_top_btn_bar, top_bar.get_index() + 1)
	if _top_two_row_mode == two_row:
		if _top_btn_bar != null:
			_top_btn_bar.visible = top_bar.visible and two_row
		return
	_top_two_row_mode = two_row
	var target_parent: Node = _top_btn_bar if two_row else top_bar
	for b in _top_bar_action_buttons():
		if b.get_parent() != target_parent:
			b.reparent(target_parent, false)
	if _top_btns_sep != null:
		_top_btns_sep.visible = not two_row
	if _top_btn_bar != null:
		_top_btn_bar.visible = top_bar.visible and two_row


func _apply_hud_zoom() -> void:
	var z := _effective_hud_zoom()
	var bar_z := _hud_bar_zoom()
	if _last_built_theme_zoom > 0.0 and absf(z - _last_built_theme_zoom) > 0.02:
		_apply_unified_ui_theme()
	if _settings_hud_zoom_slider != null and absf(_settings_hud_zoom_slider.value - _hud_zoom) > 0.01:
		_settings_hud_zoom_slider.set_value_no_signal(_hud_zoom)

	# Always zoom Startscreen, Modals, Charts, Map Builder & Tech/Stats tables on BOTH Desktop and Android!
	_apply_startscreen_zoom(z)
	_apply_modal_zoom(z)
	if is_instance_valid(_scenario_editor):
		_scenario_editor.set_hud_zoom(z)

	if _is_touch_ui:
		_apply_responsive_layout()
		return

	var vp_sz := get_viewport().get_visible_rect().size if get_viewport() != null else Vector2(1280.0, 720.0)
	var vp_w_now := vp_sz.x
	var vp_h_now := vp_sz.y

	# Adaptive 1-row / 2-row TopBar so fonts, icons & buttons zoom smoothly up to 200% without clipping!
	var two_row := (1050.0 * z > vp_w_now)
	_sync_top_bar_rows(two_row)

	var res_fit := z if not two_row else minf(z, clampf((vp_w_now - 36.0) / 580.0, 0.60, HUD_ZOOM_MAX))
	var btn_fit := z if not two_row else minf(z, clampf((vp_w_now - 36.0) / 580.0, 0.60, HUD_ZOOM_MAX))

	var row1_h := roundf(44.0 * bar_z) if not two_row else roundf(40.0 * res_fit)
	var row2_h := 0.0 if not two_row else roundf(36.0 * btn_fit)
	var top_h := row1_h if not two_row else (row1_h + row2_h + 6.0)
	var bot_h := roundf(188.0 * bar_z)
	if vp_h_now > 100.0 and (top_h + bot_h) > vp_h_now * 0.76:
		var avail_bot := maxf(roundf(140.0), vp_h_now * 0.76 - top_h)
		bot_h = minf(bot_h, avail_bot)

	if top_bar_bg != null:
		top_bar_bg.offset_bottom = top_h
	if top_bar != null:
		top_bar.offset_top = roundf(3.0 * minf(bar_z, res_fit))
		top_bar.offset_bottom = row1_h - roundf(2.0 * minf(bar_z, res_fit))
		top_bar.add_theme_constant_override("separation", maxi(4, int(round(5.0 * res_fit))))
	if _top_btn_bar != null and two_row:
		_top_btn_bar.offset_top = row1_h + 2.0
		_top_btn_bar.offset_bottom = top_h - 3.0
		_top_btn_bar.add_theme_constant_override("separation", maxi(3, int(round(4.0 * btn_fit))))
		_top_btn_bar.visible = top_bar.visible
	if _postgame_bar != null:
		_postgame_bar.offset_top = top_h + 8.0
		_postgame_bar.offset_bottom = top_h + 8.0 + roundf(44.0 * z)
	_apply_replay_bar_zoom(z, top_h, vp_w_now)
	if _theme_quick_panel != null:
		var qw := clampf(roundf(340.0 * z), 300.0, maxf(260.0, vp_w_now - 24.0))
		_theme_quick_panel.custom_minimum_size = Vector2(qw, 0.0)
		_theme_quick_panel.offset_right = -12.0
		_theme_quick_panel.offset_left = -(qw + 12.0)
		_theme_quick_panel.offset_top = top_h + 4.0
		_theme_quick_panel.offset_bottom = top_h + 4.0
		_theme_quick_panel.reset_size()
	_ensure_bottom_hud_segments()
	var orig_hud := theme_loader.is_sandstone_hud()
	if bottom_bar != null:
		bottom_bar.offset_top = -bot_h
	var eff_bot_z := bot_h / 188.0
	var max_left_w := roundf(vp_w_now * 0.25)
	var max_mm_w := roundf(vp_w_now * 0.30)
	if _bot_left_orig_wrap != null:
		# Keep original 1997 left box generous & readable while guaranteeing >=45% width for ActionGrid!
		var left_w := minf(roundf(256.0 * eff_bot_z) if orig_hud else roundf(265.0 * eff_bot_z), max_left_w)
		_bot_left_orig_wrap.custom_minimum_size = Vector2(left_w, 0.0)
		if left_info != null:
			left_info.custom_minimum_size = Vector2.ZERO
	elif left_info != null:
		left_info.custom_minimum_size = Vector2(minf(roundf(265.0 * eff_bot_z), max_left_w), 0.0)
	if _bot_mid_margin != null:
		var m_pad := int(round(10.0 * eff_bot_z)) if orig_hud else 0
		_bot_mid_margin.add_theme_constant_override("margin_left", m_pad)
		_bot_mid_margin.add_theme_constant_override("margin_right", m_pad)
		_bot_mid_margin.add_theme_constant_override("margin_top", m_pad)
		_bot_mid_margin.add_theme_constant_override("margin_bottom", m_pad)
	if _minimap_orig_frame != null:
		if orig_hud and _orig_bot_right_tex != null:
			# Exact 240:126 aspect ratio lock so the 2:1 diamond minimap fits the original 1997 cutout pixel-accurately at ANY zoom!
			var mm_w := minf(roundf(240.0 * bot_h / 126.0), max_mm_w)
			var mm_h := minf(bot_h, roundf(mm_w * 126.0 / 240.0))
			_minimap_orig_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER if mm_h < bot_h - 1.0 else Control.SIZE_EXPAND_FILL
			_minimap_orig_frame.custom_minimum_size = Vector2(mm_w, mm_h)
		else:
			var dk_mm_w := minf(roundf(320.0 * eff_bot_z), max_mm_w)
			var dk_mm_h := minf(roundf(168.0 * eff_bot_z), roundf(dk_mm_w * 168.0 / 320.0))
			_minimap_orig_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER if dk_mm_h < bot_h - 1.0 else Control.SIZE_EXPAND_FILL
			_minimap_orig_frame.custom_minimum_size = Vector2(dk_mm_w, dk_mm_h)
		if minimap != null:
			minimap.custom_minimum_size = Vector2.ZERO
	elif minimap != null:
		var fb_mm_w := minf(roundf(320.0 * eff_bot_z), max_mm_w)
		minimap.custom_minimum_size = Vector2(fb_mm_w, roundf(fb_mm_w * 168.0 / 320.0))
	if _bot_mid_orig_bg != null:
		_bot_mid_orig_bg.queue_redraw()
	if objective_label != null:
		objective_label.offset_top = top_h + 6.0
		objective_label.offset_bottom = top_h + 34.0 * z
		objective_label.add_theme_font_size_override("font_size", int(round(16.0 * z)))

	# Resource icons & text scale smoothly all the way to 200% (3.00x)!
	var res_fs := int(round(15.0 * res_fit))
	var ico_sz := roundf(27.0 * res_fit)
	for k in _res_val_labels:
		var lbl: Label = _res_val_labels[k]
		if lbl != null:
			lbl.add_theme_font_size_override("font_size", res_fs + (1 if k == "age" else (-1 if k == "clock" else 0)))
	if _top_zone_clock != null:
		_top_zone_clock.custom_minimum_size = Vector2(roundf(104.0 * res_fit), 0.0)
	for k in _res_icon_rects:
		var tr: TextureRect = _res_icon_rects[k]
		if tr != null:
			tr.custom_minimum_size = Vector2(ico_sz, ico_sz)
	# TopBar action buttons scale smoothly with btn_fit
	var fixed_btn_widths := {
		idle_btn: roundf(94.0 * btn_fit),
		speed_btn: roundf(52.0 * btn_fit),
		pause_btn: roundf(38.0 * btn_fit),
		_autofarm_btn: roundf(80.0 * btn_fit),
		tech_btn: roundf(54.0 * btn_fit),
		diplo_btn: roundf(58.0 * btn_fit),
		theme_btn: roundf(62.0 * btn_fit),
		music_btn: roundf(68.0 * btn_fit),
		_settings_btn: roundf(78.0 * btn_fit),
	}
	for b in _top_bar_action_buttons():
		b.add_theme_font_size_override("font_size", int(round(13.5 * btn_fit)))
		b.custom_minimum_size = Vector2(float(fixed_btn_widths.get(b, 52.0 * btn_fit)), 0.0)

	# Scale framed Left Selection Card portrait, HP bar & typography
	if _sel_portrait != null and _sel_portrait.get_parent() is Control:
		var ps := roundf(66.0 * eff_bot_z)
		(_sel_portrait.get_parent() as Control).custom_minimum_size = Vector2(ps, ps)
	if _sel_title_lbl != null:
		_sel_title_lbl.add_theme_font_size_override("font_size", int(round(17.0 * z)))
	if _sel_hp_bar != null and _sel_hp_bar.get_parent() is Control:
		(_sel_hp_bar.get_parent() as Control).custom_minimum_size = Vector2(0.0, roundf(20.0 * eff_bot_z))
	if _sel_hp_lbl != null:
		_sel_hp_lbl.add_theme_font_size_override("font_size", int(round(13.0 * z)))
	if selection_label != null:
		selection_label.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if hint_label != null:
		hint_label.add_theme_font_size_override("font_size", int(round(14.0 * z)))
	if _sel_stats_lbl != null:
		_sel_stats_lbl.add_theme_font_size_override("font_size", int(round(14.0 * z)))

	# Scale all existing ActionGrid tiles, labels & corner badges live with HUD zoom (max 2 rows!)
	if action_grid != null:
		var gsep := maxi(4, int(round(4.0 * eff_bot_z)))
		action_grid.add_theme_constant_override("h_separation", gsep)
		action_grid.add_theme_constant_override("v_separation", gsep)
		var tsz := _action_tile_size()
		var tile_fs := int(round(12.0 * z))
		for ch in action_grid.get_children():
			if ch is Button:
				var ab := ch as Button
				ab.custom_minimum_size = tsz
				ab.add_theme_font_size_override("font_size", tile_fs)
				for sub in ab.get_children():
					if sub is Label and sub.has_meta("_tile_badge"):
						var bl := sub as Label
						bl.offset_left = -roundf(42.0 * z)
						bl.offset_right = -roundf(3.0 * z)
						bl.offset_top = roundf(1.0 * z)
						bl.offset_bottom = roundf(30.0 * z)
						bl.add_theme_font_size_override("font_size", int(round(18.0 * z)))
						bl.add_theme_constant_override("outline_size", maxi(3, int(round(3.5 * z))))
		_sync_action_grid_columns()
	_refresh_selection_portrait()

	# Scale Desktop Toast dynamically below TopBar / ReplayBar (never overlaps status bar!)
	_sync_desktop_toast_layout()

	# Scale Chat Feed + Chat Bar dynamically above bottom HUD (never overlaps!)
	_sync_chat_feed_layout()

	# Scale Debug Insights overlay with HUD zoom
	if _debug_panel != null and _debug_lbl != null:
		var dw := roundf(280.0 * z)
		_debug_panel.offset_right = -10.0
		_debug_panel.offset_left = -(dw + 10.0)
		_debug_panel.offset_top = top_h + 6.0
		_debug_panel.offset_bottom = top_h + 6.0 + roundf(165.0 * z)
		_debug_lbl.add_theme_font_size_override("font_size", int(round(11.0 * z)))

	# Scale Pause overlay with HUD zoom
	if _pause_overlay_panel != null:
		var pw_p := roundf(210.0 * z)
		var ph_p := roundf(74.0 * z)
		_pause_overlay_panel.offset_left = -pw_p
		_pause_overlay_panel.offset_right = pw_p
		_pause_overlay_panel.offset_top = -ph_p
		_pause_overlay_panel.offset_bottom = ph_p
		if _pause_overlay_lbl != null:
			_pause_overlay_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))

	# Scale Scoreboard toggle button & overlay with HUD zoom
	if _score_toggle_btn != null:
		var sb := roundf(28.0 * z)
		_score_toggle_btn.offset_left = roundf(6.0 * z)
		_score_toggle_btn.offset_right = roundf(6.0 * z) + sb
		_score_toggle_btn.offset_bottom = -roundf(6.0 * z)
		_score_toggle_btn.offset_top = -(roundf(6.0 * z) + sb)
		_score_toggle_btn.add_theme_font_size_override("font_size", int(round(14.0 * z)))
	if _score_lbl != null:
		var sfs := int(round(12.5 * z))
		_score_lbl.add_theme_font_size_override("normal_font_size", sfs)
		_score_lbl.add_theme_font_size_override("bold_font_size", sfs + 1)
	_update_score_overlay()

	# Scale Mouse Cursors cleanly with HUD zoom!
	_apply_custom_cursors()


func _get_scaled_cursor(cursor_key: String) -> Dictionary:
	var ds := _display_scale_factor()
	var scale_f := clampf(_effective_hud_zoom(), HUD_ZOOM_MIN, HUD_ZOOM_MAX * ds)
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
	if not _any_modal_open() and not _is_chat_bar_open():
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


func _setup_github_updater_nodes() -> void:
	if _update_http == null:
		_update_http = HTTPRequest.new()
		_update_http.request_completed.connect(_on_github_release_checked)
		add_child(_update_http)
	if _update_dl_http == null:
		_update_dl_http = HTTPRequest.new()
		_update_dl_http.request_completed.connect(_on_github_update_downloaded)
		add_child(_update_dl_http)


func _check_for_github_updates(silent: bool) -> void:
	if _update_http == null:
		_setup_github_updater_nodes()
	if not silent and _update_status_lbl != null:
		_update_status_lbl.text = "Suche auf GitHub (%s) nach neuer Version..." % GITHUB_REPO
	if _update_check_btn != null:
		_update_check_btn.disabled = true
	var hdrs := PackedStringArray([
		"Accept: application/vnd.github+json",
		"User-Agent: AoE-Remake-Updater/" + _app_version(),
	])
	var err := _update_http.request(GITHUB_RELEASES_API, hdrs)
	if err != OK:
		if _update_check_btn != null:
			_update_check_btn.disabled = false
		if not silent and _update_status_lbl != null:
			_update_status_lbl.text = "Update-Prüfung konnte nicht gestartet werden (Fehler %d)." % err


static func _parse_semver(tag: String) -> Array[int]:
	var clean := tag.strip_edges().lstrip("vV")
	var dash := clean.find("-")
	if dash >= 0:
		clean = clean.substr(0, dash)
	var parts := clean.split(".")
	var nums: Array[int] = [0, 0, 0]
	for i in range(mini(3, parts.size())):
		if parts[i].is_valid_int():
			nums[i] = int(parts[i])
	return nums


static func _is_newer_version(remote_tag: String, local_ver: String) -> bool:
	var r := _parse_semver(remote_tag)
	var l := _parse_semver(local_ver)
	for i in range(3):
		if r[i] > l[i]:
			return true
		if r[i] < l[i]:
			return false
	return false


func _pick_platform_release_asset(assets: Array) -> Dictionary:
	var want_linux := OS.has_feature("linux") and not OS.has_feature("android")
	var want_win := OS.has_feature("windows")
	var want_android := OS.has_feature("android")
	for a in assets:
		if not (a is Dictionary):
			continue
		var nm := str(a.get("name", "")).to_lower()
		if nm.contains("original") or nm.contains("assets-addon"):
			continue
		if want_linux and (nm.ends_with(".appimage") or nm.ends_with(".tar.gz") or nm.contains("linux")):
			return a
		if want_win and (nm.ends_with(".msi") or nm.ends_with(".exe") or nm.ends_with(".zip")) and (nm.contains("win") or nm.contains("x64")):
			return a
		if want_android and nm.ends_with(".apk"):
			return a
	for a in assets:
		if a is Dictionary and not str(a.get("name", "")).to_lower().contains("original"):
			return a
	return {}


func _render_update_notes_markdown() -> void:
	if _update_notes_rtl == null:
		return
	var md := _last_release_markdown if not _last_release_markdown.is_empty() else "Klicke auf **Nach Updates suchen**, um die neueste Version von GitHub abzurufen."
	_update_notes_rtl.text = MarkdownBBCodeScript.to_bbcode(md, theme_loader.is_sandstone_hud())


func _on_github_release_checked(result: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray) -> void:
	if _update_check_btn != null:
		_update_check_btn.disabled = false
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		if _update_status_lbl != null:
			_update_status_lbl.text = "GitHub nicht erreichbar oder noch kein Release veröffentlicht (HTTP %d)." % code
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		if _update_status_lbl != null:
			_update_status_lbl.text = "Unerwartete Antwort von GitHub."
		return
	_latest_release_tag = str(parsed.get("tag_name", ""))
	_latest_release_url = str(parsed.get("html_url", "https://github.com/%s/releases" % GITHUB_REPO))
	var release_body := str(parsed.get("body", "")).strip_edges()
	var assets: Array = parsed.get("assets", [])
	var chosen := _pick_platform_release_asset(assets)
	_latest_asset_url = str(chosen.get("browser_download_url", ""))
	_latest_asset_name = str(chosen.get("name", ""))

	var local_ver := _app_version()
	var newer := _is_newer_version(_latest_release_tag, local_ver)
	_last_release_markdown = "## GitHub-Release %s\n**Paket:** `%s`\n\n---\n\n%s" % [
		_latest_release_tag if not _latest_release_tag.is_empty() else "unbekannt",
		_latest_asset_name if not _latest_asset_name.is_empty() else "(kein Plattform-Asset)",
		release_body if not release_body.is_empty() else "Keine Release-Notizen hinterlegt.",
	]
	_render_update_notes_markdown()
	if newer:
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ Neues Update verfügbar: %s (aktuell: v%s)!" % [_latest_release_tag, local_ver]
		if _update_dl_btn != null:
			_update_dl_btn.visible = not _latest_asset_url.is_empty()
			if OS.has_feature("android"):
				_update_dl_btn.text = "⬇ APK im Browser laden (%s)" % _latest_release_tag
			else:
				_update_dl_btn.text = "⬇ Update %s herunterladen" % _latest_release_tag
		if _menu_update_btn != null:
			_menu_update_btn.text = "⬇ Update %s verfügbar" % _latest_release_tag
			_menu_update_btn.visible = true
	else:
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ Du spielst bereits die neueste Version (v%s, GitHub: %s)." % [local_ver, _latest_release_tag]
		if _update_dl_btn != null:
			_update_dl_btn.visible = not _latest_asset_url.is_empty()
			if OS.has_feature("android"):
				_update_dl_btn.text = "⬇ %s APK im Browser laden" % _latest_release_tag
			else:
				_update_dl_btn.text = "⬇ %s erneut laden" % _latest_release_tag


func _start_github_update_download() -> void:
	if _latest_asset_url.is_empty() or _update_downloading:
		return
	# On Android, app-private user://updates/ cannot be opened directly by the system package
	# installer without a FileProvider + REQUEST_INSTALL_PACKAGES permission. Opening the direct
	# GitHub APK download URL in the system browser downloads into public Downloads/ so the user
	# can tap the download notification to install/update in-place!
	if OS.has_feature("android"):
		var target_url := _latest_asset_url if not _latest_asset_url.is_empty() else _latest_release_url
		var open_err := OS.shell_open(target_url)
		if open_err != OK and not _latest_release_url.is_empty() and target_url != _latest_release_url:
			open_err = OS.shell_open(_latest_release_url)
		if _update_progress != null:
			_update_progress.visible = false
		if _update_status_lbl != null:
			if open_err == OK:
				_update_status_lbl.text = "✓ APK-Download im Browser gestartet (%s).\nNach dem Download auf die Benachrichtigung tippen, um direkt zu aktualisieren!" % _latest_asset_name
			else:
				_update_status_lbl.text = "Browser konnte nicht geöffnet werden — bitte auf GitHub laden:\n%s" % _latest_release_url
		return
	var upd_dir := OS.get_user_data_dir().path_join("updates")
	DirAccess.make_dir_recursive_absolute(upd_dir)
	var fname := _latest_asset_name if not _latest_asset_name.is_empty() else "aoe_update.bin"
	var out_path := upd_dir.path_join(fname)
	_update_dl_http.download_file = out_path
	_update_downloading = true
	if _update_progress != null:
		_update_progress.value = 0.0
		_update_progress.visible = true
	if _update_dl_btn != null:
		_update_dl_btn.disabled = true
	if _update_status_lbl != null:
		_update_status_lbl.text = "Lade %s von GitHub herunter..." % fname
	var hdrs := PackedStringArray(["User-Agent: AoE-Remake-Updater/" + _app_version()])
	var err := _update_dl_http.request(_latest_asset_url, hdrs)
	if err != OK:
		_update_downloading = false
		if _update_dl_btn != null:
			_update_dl_btn.disabled = false
		if _update_status_lbl != null:
			_update_status_lbl.text = "Download konnte nicht gestartet werden (Code %d)." % err


func _on_github_update_downloaded(result: int, code: int, _hdrs: PackedStringArray, _body: PackedByteArray) -> void:
	_update_downloading = false
	if _update_dl_btn != null:
		_update_dl_btn.disabled = false
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		if _update_status_lbl != null:
			_update_status_lbl.text = "Download fehlgeschlagen (HTTP %d, Result %d)." % [code, result]
		return
	if _update_progress != null:
		_update_progress.value = 100.0
	var dl_path := _update_dl_http.download_file
	var stage_dir := OS.get_user_data_dir().path_join("updates/staged_" + _latest_release_tag.replace("/", "_"))
	DirAccess.make_dir_recursive_absolute(stage_dir)

	if OS.has_feature("linux") and not OS.has_feature("android") and dl_path.to_lower().ends_with(".appimage"):
		OS.execute("chmod", PackedStringArray(["+x", dl_path]))
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ AppImage heruntergeladen & ausführbar gemacht:\n%s" % dl_path
		OS.shell_open("file://" + dl_path.get_base_dir())
		return
	elif OS.has_feature("linux") and not OS.has_feature("android") and dl_path.ends_with(".tar.gz"):
		var out_arr := []
		var rc := OS.execute("tar", PackedStringArray(["-xzf", dl_path, "-C", stage_dir]), out_arr, true)
		if rc == 0:
			var exe_dir := OS.get_executable_path().get_base_dir()
			if not OS.has_feature("editor") and DirAccess.dir_exists_absolute(exe_dir):
				var helper_sh := OS.get_user_data_dir().path_join("updates/apply_update.sh")
				var f := FileAccess.open(helper_sh, FileAccess.WRITE)
				if f != null:
					f.store_string("#!/usr/bin/env bash\nsleep 1\ncp -rf \"%s\"/* \"%s\"/ 2>/dev/null || true\nexec \"%s\" &\n" % [stage_dir, exe_dir, OS.get_executable_path()])
					f.close()
					OS.execute("chmod", PackedStringArray(["+x", helper_sh]))
					OS.create_process("/bin/bash", PackedStringArray([helper_sh]))
					if _update_status_lbl != null:
						_update_status_lbl.text = "✓ Update entpackt — Spiel startet neu..."
					get_tree().quit()
					return
			if _update_status_lbl != null:
				_update_status_lbl.text = "✓ Update heruntergeladen & entpackt nach:\n%s" % stage_dir
			OS.shell_open("file://" + stage_dir)
			return
	elif OS.has_feature("windows") and dl_path.to_lower().ends_with(".msi"):
		# Ensure HTTPRequest releases the download file handle before Windows Installer opens it!
		_update_dl_http.download_file = ""
		var valid_msi := false
		if FileAccess.file_exists(dl_path):
			var mf := FileAccess.open(dl_path, FileAccess.READ)
			if mf != null:
				var mlen := mf.get_length()
				var hdr := mf.get_buffer(4)
				mf.close()
				# Valid Windows Installer (.msi) is an OLE Compound File starting with D0 CF 11 E0
				valid_msi = mlen >= 65536 and hdr.size() == 4 and hdr[0] == 0xD0 and hdr[1] == 0xCF and hdr[2] == 0x11 and hdr[3] == 0xE0
		if not valid_msi:
			if _update_status_lbl != null:
				_update_status_lbl.text = "Fehler: Geladene MSI-Datei ist unvollständig oder ungültig — bitte über GitHub laden."
			if not _latest_release_url.is_empty():
				OS.shell_open(_latest_release_url)
			return
		# Windows msiexec.exe REQUIRES native backslashes (\) instead of forward slashes (/)!
		var win_path := ProjectSettings.globalize_path(dl_path).replace("/", "\\")
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ MSI-Installer geladen — starte Installation...\n(%s)" % win_path
		var pid := OS.create_process("msiexec.exe", PackedStringArray(["/i", win_path]))
		if pid <= 0:
			OS.shell_open(win_path)
		return
	elif OS.has_feature("windows") and dl_path.ends_with(".zip"):
		var zr := ZIPReader.new()
		if zr.open(dl_path) == OK:
			for raw_entry in zr.get_files():
				if raw_entry.ends_with("/") or raw_entry.contains(".."):
					continue
				var out_p := stage_dir.path_join(raw_entry.replace("\\", "/"))
				DirAccess.make_dir_recursive_absolute(out_p.get_base_dir())
				var wf := FileAccess.open(out_p, FileAccess.WRITE)
				if wf != null:
					wf.store_buffer(zr.read_file(raw_entry))
					wf.close()
			zr.close()
			if _update_status_lbl != null:
				_update_status_lbl.text = "✓ Update entpackt nach: %s (bitte Installer/neue .exe starten)" % stage_dir
			OS.shell_open(stage_dir)
			return
	elif OS.has_feature("android") and dl_path.ends_with(".apk"):
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ APK geladen: %s — öffne GitHub/Installer..." % dl_path
		OS.shell_open(_latest_release_url if not _latest_release_url.is_empty() else dl_path)
		return

	if _update_status_lbl != null:
		_update_status_lbl.text = "✓ Update gespeichert: %s" % dl_path
	OS.shell_open(dl_path.get_base_dir())
