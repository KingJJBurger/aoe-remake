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

enum AppScreen { INTRO_VIDEO, LOADING, MAIN_MENU, IN_GAME }

var theme_loader := ThemeLoader.new()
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
var _mp_create_fill_ai_chk: CheckButton
var _mp_create_autofarm_chk: CheckButton
var _mp_create_cheats_chk: CheckButton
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
var _command_mode: String = ""  # "", "attack_move", "patrol", "unload", "rally"
var _control_groups: Dictionary = {}  # key 1..9 -> Array[int]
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
var _intro_layer: Control
var _intro_video: VideoStreamPlayer
var _loading_layer: Control
var _loading_bg: TextureRect
var _loading_title_lbl: Label
var _loading_bar: ProgressBar
var _loading_tip_lbl: Label
var _menu_layer: Control
var _menu_bg: TextureRect
var _menu_theme_btn: Button
var _menu_intro_btn: Button
var _menu_badge_lbl: Label

# TopBar Modern QoL controls, Resource Icon Bar, Discreet Chat Bar & Debug Insights Overlay
var _autofarm_btn: Button
var _settings_btn: Button
var _res_bar: HBoxContainer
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
var _settings_debug_chk: CheckButton
var _modal_scrim: ColorRect
var _menu_card: PanelContainer
var _theme_drop_btn: Button
var _theme_quick_panel: PanelContainer
var _theme_quick_sfx_opt: OptionButton
var _theme_quick_music_opt: OptionButton
var _theme_quick_hud_opt: OptionButton
var _theme_quick_gfx_opt: OptionButton
var _theme_quick_track_lbl: Label
var _chat_preview_lbl: Label
var _chat_feed_scroll: ScrollContainer
var _chat_last_msg_ms: int = 0
var _chat_last_count: int = 0
var _diplo_refresh_accum: float = 0.0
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
var _mp_remember_chk: CheckButton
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
var _setup_civ_bonus_lbl: Label
var _setup_seed_input: LineEdit
var _diplo_panel: PanelContainer
var _diplo_list_vbox: VBoxContainer
var _tech_panel: PanelContainer
var _tech_scroll_label: RichTextLabel
var _cheat_panel: PanelContainer
var _cheat_input: LineEdit
var _cheat_status_lbl: Label
var _settings_panel: PanelContainer
var _settings_music_slider: HSlider
var _settings_sfx_slider: HSlider
var _settings_theme_opt: OptionButton
var _settings_sfx_opt: OptionButton
var _settings_music_opt: OptionButton
var _settings_hud_opt: OptionButton
var _settings_track_lbl: Label
var _settings_autofarm_chk: CheckButton
var _settings_ingame_box: VBoxContainer
var _settings_sp_box: HBoxContainer
var _settings_mp_box: HBoxContainer
var _summary_panel: PanelContainer
var _summary_bg: TextureRect
var _summary_header_lbl: Label
var _summary_sub_lbl: Label
var _summary_tabs: TabContainer
var _summary_chart: Control
var _summary_metric_opt: OptionButton
var _summary_stats_rtl: RichTextLabel
var _summary_cheats_rtl: RichTextLabel
var _summary_rematch_btn: Button
var _summary_return_lobby_btn: Button
var _cached_summary: Dictionary = {}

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
}

const INTRO_VIDEO_PATH := "res://assets/video/intro_original.ogv"
const StatsChartScript := preload("res://scripts/stats_chart.gd")
const ENC_KEY := "aoe-remake-local-v050-keystore"
const SETTINGS_ENC_PATH := "user://settings.enc"
const CREDS_ENC_PATH := "user://credentials.enc"
const OFFLINE_ENC_PATH := "user://offline_profile.enc"
const SAVES_DIR := "user://saves"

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
	"RESIGN", "HOMERUN", "KILL", "DIEDIEDIE", "HARI KARI", "ICBM", "MEDUSA",
	"FLYING DUTCHMAN", "BIG MOMMA", "POW", "STORM BILLY", "KING ARTHUR",
	"GRANTLINKSPENCE", "DARK RAIN", "JACK BE NIMBLE", "CONVERT THIS!",
	"BLACK RIDER", "UPSIDFLINTMOBILE", "AGEUP", "GODMODE", "SPEEDX2", "SPEEDX4",
	"FREEZE", "RICH",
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
	{"idx": 9, "fp": 2, "icon": "bldg_farm", "label": "Feld\n75H [F]", "tip": "Weizenfeld (75 Holz, Werkz., benötigt Marktplatz) — Liefert Nahrung", "key": KEY_F},
	{"idx": 1, "fp": 2, "icon": "bldg_house", "label": "Haus\n30H [Q]", "tip": "Haus (30 Holz) — +4 Bevölkerungskapazität", "key": KEY_Q},
	{"idx": 2, "fp": 3, "icon": "bldg_granary", "label": "Kornspeicher\n120H [G]", "tip": "Kornspeicher (120 Holz) — Abgabe Beeren/Feld; Voraussetzung für Markt, Turm & Mauer", "key": KEY_G},
	{"idx": 3, "fp": 3, "icon": "bldg_storage_pit", "label": "Lagergrube\n120H [E]", "tip": "Lagergrube (120 Holz) — Abgabe Holz/Jagd/Gold/Stein & Schmiede-Techs", "key": KEY_E},
	{"idx": 16, "fp": 3, "icon": "bldg_dock", "label": "Hafen\n100H [D]", "tip": "Hafen (100 Holz, an Küste) — Schiffe, Fischerboote & Seehandel", "key": KEY_D},
	{"idx": 8, "fp": 3, "icon": "bldg_market", "label": "Marktplatz\n150H [M]", "tip": "Marktplatz (150 Holz, Werkz., benötigt Kornspeicher) — Handeln & Wirtschafts-Techs", "key": KEY_M},
	{"idx": 14, "fp": 3, "icon": "bldg_government_center", "label": "Regierungsz.\n175H", "tip": "Regierungszentrum (175 Holz, Bronze) — Architektur, Schrift, Ingenieurwesen", "key": 0},
	{"idx": 15, "fp": 4, "icon": "bldg_wonder", "label": "Weltwunder\n1k H/G/S", "tip": "Weltwunder (1000 Holz/Gold/Stein, Eisen) — Startet 2000-Jahre-Sieg-Countdown!", "key": 0},
]

const BUILD_MIL := [
	{"idx": 4, "fp": 3, "icon": "bldg_barracks", "label": "Kaserne\n125H [B]", "tip": "Kaserne (125 Holz) — Keulen, Axt, Schleuderer, Schwertkämpfer", "key": KEY_B},
	{"idx": 5, "fp": 3, "icon": "bldg_archery_range", "label": "Schießanl.\n150H [R]", "tip": "Schießanlage (150 Holz, Werkz.) — Bogenschützen & Streitwagen-Bog.", "key": KEY_R},
	{"idx": 6, "fp": 3, "icon": "bldg_stable", "label": "Stall\n150H [T]", "tip": "Stall (150 Holz, Werkz.) — Späher, Streitwagen, Kavallerie, Kriegselefant", "key": KEY_T},
	{"idx": 7, "fp": 2, "icon": "bldg_watch_tower", "label": "Wachturm\n150S [W]", "tip": "Wachturm (150 Stein, Werkz., benötigt Kornspeicher) — Automatische Verteidigung", "key": KEY_W},
	{"idx": 10, "fp": 1, "icon": "bldg_stone_wall", "label": "Mauer\n5S [X]", "tip": "Steinmauer (5 Stein, Werkz., benötigt Kornspeicher) — Shift für Mauerzug", "key": KEY_X},
	{"idx": 11, "fp": 3, "icon": "bldg_temple", "label": "Tempel\n200H", "tip": "Tempel (200 Holz, Bronze) — Priester (Heilen & Wololo-Bekehrung)", "key": 0},
	{"idx": 12, "fp": 3, "icon": "bldg_academy", "label": "Akademie\n200H", "tip": "Akademie (200 Holz, Bronze) — Hopliten-Phalanx", "key": 0},
	{"idx": 13, "fp": 3, "icon": "bldg_siege_workshop", "label": "Belagerung\n200H", "tip": "Belagerungswerkstatt (200 Holz, Bronze) — Katapulte & Ballisten", "key": 0},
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

	# Parse CLI arguments early (for automated testing, custom themes & quick launch)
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
		elif arg.begins_with("--map-gen="):
			var mg := arg.substr("--map-gen=".length()).to_lower()
			_current_setup["map_generator"] = 0 if (mg == "original" or mg == "0") else 1
		elif arg.begins_with("--map-type="):
			var mt := arg.substr("--map-type=".length())
			if mt.is_valid_int():
				_current_setup["map_type"] = clampi(int(mt), 0, 8)
		elif arg.begins_with("--theme="):
			match arg.substr("--theme=".length()).to_lower():
				"original": theme_loader.set_theme(ThemeLoader.THEME_ORIGINAL)
				"0ad": theme_loader.set_theme(ThemeLoader.THEME_0AD)
				"hq", "enhanced": theme_loader.set_theme(ThemeLoader.THEME_HQ)
				"pixel": theme_loader.set_theme(ThemeLoader.THEME_PIXEL_CLASSIC)

	_load_encrypted_settings()
	_load_offline_profile()
	theme_btn.text = _compact_theme_btn_label()
	audio_mgr.set_original_assets_root(theme_loader.original_assets_root)
	audio_mgr.set_audio_theme(theme_loader.active_theme)

	var parsed_civs = JSON.parse_string(bridge.get_civ_list_json())
	if parsed_civs is Array:
		_civ_catalog = parsed_civs

	# Add Original-inspired Resource Icon TopBar, Portrait Card, Discreet Chat Bar & Debug Insights Overlay
	_build_modern_topbar_controls()
	_build_theme_quick_panel()
	_build_selection_portrait_card()
	_build_chat_feed_overlay()
	_build_discreet_chat_bar()
	_build_debug_insights_overlay()
	_build_desktop_toast()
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

	# Keep mp_panel & pwd_panel above _menu_layer + _modal_scrim
	canvas_layer.move_child(mp_panel, canvas_layer.get_child_count() - 1)
	canvas_layer.move_child(_pwd_panel, canvas_layer.get_child_count() - 1)

	if _is_touch_ui:
		_build_mobile_ui()
		camera.set_zoom_immediate(1.35)
		get_viewport().size_changed.connect(_apply_responsive_layout)
		_apply_responsive_layout()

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
	elif _cli_skip_intro or _cli_show_summary:
		_start_skirmish_from_setup()
	else:
		if _has_intro_video():
			_enter_intro_video(false)
		else:
			_enter_loading_screen(AppScreen.MAIN_MENU, 1.15, false, "AGE OF EMPIRES — WIRD GELADEN...")


func _exit_tree() -> void:
	if _intro_video != null and _intro_video.is_playing():
		_intro_video.stop()
		_intro_video.stream = null
	if renderer != null:
		renderer.invalidate_chunks()
	if theme_loader != null:
		theme_loader.clear_cache()


func _has_intro_video() -> bool:
	return not theme_loader.get_intro_video_path().is_empty()


func _set_ingame_hud_visible(vis: bool) -> void:
	top_bar_bg.visible = vis
	top_bar.visible = vis
	bottom_bar.visible = vis
	var is_mp := bridge.is_multiplayer_active()
	if new_game_btn != null:
		new_game_btn.visible = vis and not is_mp
	if mp_toggle_btn != null:
		mp_toggle_btn.visible = vis and not is_mp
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
	if _debug_panel != null:
		_debug_panel.visible = vis and _debug_overlay_visible
	if _touch_rail != null:
		_touch_rail.visible = vis and _is_touch_ui
	if _touch_confirm_bar != null and not vis:
		_touch_confirm_bar.visible = false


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
	if _intro_video != null and _intro_video.is_playing():
		_intro_video.stop()
	audio_mgr.pause_music_temporarily(false)
	if _intro_return_to_menu:
		_set_app_screen(AppScreen.MAIN_MENU)
	else:
		_enter_loading_screen(AppScreen.MAIN_MENU, 1.15, false, "AGE OF EMPIRES — WIRD GELADEN...")


func _enter_loading_screen(target_screen: int, duration_secs: float, start_match: bool, title_txt: String) -> void:
	_loading_target_screen = target_screen
	_loading_duration = maxf(duration_secs, 0.25)
	_loading_elapsed = 0.0
	_loading_start_match_after = start_match
	_close_all_modals()
	_refresh_menu_backdrops()
	if _loading_title_lbl != null:
		_loading_title_lbl.text = title_txt
	if _loading_bar != null:
		_loading_bar.value = 0.0
	if _loading_tip_lbl != null and not LOADING_TIPS.is_empty():
		_loading_tip_lbl.text = LOADING_TIPS[randi() % LOADING_TIPS.size()]
	_set_app_screen(AppScreen.LOADING)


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
	if _theme_quick_panel != null: _theme_quick_panel.visible = false
	if _save_panel != null: _save_panel.visible = false
	if _history_panel != null: _history_panel.visible = false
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
	pause_btn.text = "Pause"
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
	bridge.start_skirmish_json(JSON.stringify(_current_setup))
	_set_app_screen(AppScreen.IN_GAME)
	_sync_map_from_bridge()
	_center_camera_on_player_base()
	_rebuild_action_panel(true)
	_update_touch_controls_ui()


func _sync_map_from_bridge() -> void:
	var w := bridge.get_map_width()
	var h := bridge.get_map_height()
	var tiles := bridge.get_map_tiles()
	var elev := bridge.get_map_elevation()
	renderer.set_map_data(w, h, tiles, elev)
	minimap.set_map(w, h, tiles, elev)
	minimap.is_original_theme = theme_loader.is_original()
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
			camera.position = renderer.tile_to_iso_elevated(float(t["x"]) + 1.5, float(t["y"]) + 1.5)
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
	speed_btn.tooltip_text = "Spielgeschwindigkeit: 1.0x (Langsam) / 1.5x (Normal) / 2.0x (Schnell)\nSteuert das Gesamttempo von Bewegung, Sammeln, Bauen & Kampf."


func _process(delta: float) -> void:
	# Lock map camera zoom/pan/WASD whenever we are not actively playing or any modal/chat bar is open!
	camera.input_locked = (_app_screen != AppScreen.IN_GAME) or _any_modal_open() or _is_chat_bar_open()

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

		if not _paused:
			_sandbox_accum += delta
			var step_dt := _step_interval_secs()
			if _sandbox_accum >= step_dt:
				_sandbox_accum = 0.0
				bridge.step_local_sandbox()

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
					_rebuild_action_panel(false)
					if bool(snap.get("finished", false)) and not _summary_shown_for_match:
						_summary_shown_for_match = true
						if not bridge.is_multiplayer_active():
							var won_sp := false
							var lp := _local_player_dict()
							if not lp.is_empty():
								won_sp = (int(snap.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
							_record_offline_match(won_sp)
						_open_summary_panel()
			elif not _latest_snapshot.is_empty():
				minimap.update_minimap(_latest_snapshot, renderer.fog_grid, delta)
			_update_build_ghost_hover()
			_update_hover_tooltip()
			if _debug_overlay_visible:
				_update_debug_insights(delta)

		if _is_touch_ui:
			_process_touch_timers()
			_update_touch_controls_ui()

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
	var raw := bridge.get_render_snapshot_json()
	if raw.is_empty():
		_perf_parse_ms = 0.0
		return {}
	var parsed = JSON.parse_string(raw)
	_perf_parse_ms = float(Time.get_ticks_usec() - t0) / 1000.0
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
	if new_game_btn != null:
		new_game_btn.visible = (_app_screen == AppScreen.IN_GAME) and not is_mp_now
	if mp_toggle_btn != null:
		mp_toggle_btn.visible = (_app_screen == AppScreen.IN_GAME) and not is_mp_now

	var obj_parts: Array[String] = []
	if _paused:
		obj_parts.append("== PAUSIERT ==" if _is_touch_ui else "== PAUSIERT (F3 zum Fortsetzen) ==")
	if not _command_mode.is_empty() and not _is_touch_ui:
		obj_parts.append("MODUS: %s (Linksklick Ziel / Rechtsklick Abbruch)" % _command_mode.to_upper())
	if int(snap.get("speed_cheat_mult", 1)) > 1:
		obj_parts.append("⚡ SPEEDX%d AKTIV" % int(snap.get("speed_cheat_mult", 1)))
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
		if feed.size() != _chat_last_count:
			if feed.size() > _chat_last_count:
				_chat_last_msg_ms = Time.get_ticks_msec()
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
			if _settings_autofarm_chk != null:
				_settings_autofarm_chk.disabled = not af_allowed
				if _settings_autofarm_chk.button_pressed != af:
					_settings_autofarm_chk.set_pressed_no_signal(af)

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
				(_res_val_labels["age"] as Label).text = "%s%s" % [_age_label(str(p["age"])), badges]
				(_res_val_labels["clock"] as Label).text = "%02d:%02d | %d Pkt" % [mm, ss, int(p.get("score", 0))]
			else:
				hud_label.text = "H:%d N:%d G:%d S:%d | %d/%d | %s | %02d:%02d" % [
					int(p["wood"]), int(p["food"]), int(p["gold"]), int(p["stone"]),
					int(p["pop_current"]), int(p["pop_capacity"]),
					_age_short_label(str(p["age"])), mm, ss,
				]
			_refresh_selection_portrait()
			if bool(snap.get("finished", false)):
				banner_label.visible = not (_summary_panel != null and _summary_panel.visible)
				var won := (int(snap.get("winner_team", -1)) == int(p["team"])) and not bool(p["defeated"])
				banner_label.text = "SIEG! Dein Imperium herrscht! (Punkte: %d)" % int(p["score"]) if won else "NIEDERLAGE! Öffne Statistik oder 'Setup / Neu' für eine Revanche."
			return


func _any_modal_open() -> bool:
	var mobile_menu_open := _mobile_menu_panel != null and _mobile_menu_panel.visible
	var cheat_open := _cheat_panel != null and _cheat_panel.visible
	var settings_open := _settings_panel != null and _settings_panel.visible
	var summary_open := _summary_panel != null and _summary_panel.visible
	var save_open := _save_panel != null and _save_panel.visible
	var hist_open := _history_panel != null and _history_panel.visible
	var pwd_open := _pwd_panel != null and _pwd_panel.visible
	return mp_panel.visible or _setup_panel.visible or _diplo_panel.visible or _tech_panel.visible or cheat_open or settings_open or summary_open or mobile_menu_open or save_open or hist_open or pwd_open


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
		var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			var enemy := _player_team(int(u["owner"])) != local_team
			var suffix := (" | Feind" if touch_mode else " | Rechtsklick: Angreifen / Bekehren") if enemy else ""
			var extra := ""
			if int(u.get("passengers", 0)) > 0:
				extra += " | Passagiere: %d/5" % int(u["passengers"])
			if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
				extra += " | Trägt %d %s" % [int(u["carry_amount"]), str(u["carrying"])]
			return "%s (HP %d/%d | %s)%s%s" % [str(u["kind"]), int(u["hp"]), int(u["max_hp"]), str(u.get("stance", "Aggressive")), extra, suffix]

	var tile := renderer.iso_to_tile_elevated(world_pos)
	for r in _latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos := renderer.tile_to_iso_elevated(rx, ry)
		if rpos.distance_to(world_pos) <= res_r or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
			var sp := str(r.get("sprite", ""))
			var rem := int(r.get("remaining", 0))
			var r_alive := bool(r.get("alive", false))
			var r_hp := int(r.get("hp", 0))
			var r_mhp := int(r.get("max_hp", 0))
			match sp:
				"ResourceBerryBush": return "Beerenstrauch (%d Nahrung)" % rem
				"ResourceGazelle":
					return ("Wilde Gazelle (HP %d/%d | %d Nahrung — Speerjagd, flieht!)" % [r_hp, r_mhp, rem]) if r_alive else ("Gazellen-Kadaver (%d Nahrung — Schlachten!)" % rem)
				"ResourceElephant":
					return ("Wilder Elefant (HP %d/%d | %d Nahrung — Großwild, wehrt sich!)" % [r_hp, r_mhp, rem]) if r_alive else ("Elefanten-Kadaver (%d Nahrung — Schlachten!)" % rem)
				"ResourceFish": return "Fischschwarm (%d Nahrung — Arbeiter oder Fischerboot!)" % rem
				"ResourceFarmPlot": return "Weizenfeld (%d Nahrung)" % rem
				"ResourceTree": return "Wald / Baum (%d Holz)" % rem
				"ResourceGoldMine": return "Goldmine (%d Gold)" % rem
				"ResourceStoneMine": return "Steinbruch (%d Stein)" % rem
				_: return "%s (%d)" % [str(r["kind"]), rem]

	for a in _latest_snapshot.get("artifacts", []):
		var at: Dictionary = a["tile"]
		var apos := renderer.tile_to_iso_elevated(float(at["x"]) + 0.5, float(at["y"]) + 0.5)
		if apos.distance_to(world_pos) <= res_r:
			return "Antikes Artefakt — Halte Einheiten hier (%ds bis Artefakt-Sieg!)" % int(a.get("remaining_secs", 120))

	for b in _latest_snapshot.get("buildings", []):
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var bpos := renderer.tile_to_iso_elevated(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
		if bpos.distance_to(world_pos) <= maxf(fp * 22.0, unit_r):
			var enemy := _player_team(int(b["owner"])) != local_team
			var hint := ""
			if not touch_mode:
				hint = " | Rechtsklick: Angreifen" if enemy else (" | Rechtsklick mit Arbeiter: Reparieren" if int(b["hp"]) < int(b["max_hp"]) else "")
			elif enemy:
				hint = " | Feind"
			return "%s (HP %d/%d)%s" % [str(b["kind"]), int(b["hp"]), int(b["max_hp"]), hint]

	var elev := renderer.elevation_at(tile.x, tile.y)
	if elev > 0:
		return "Hügel (Höhe +%d) — +50%% Bergab-Kampfbonus, langsamer bergauf" % elev

	return ""


func _age_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Steinzeit"
		"Tool": return "Werkzeugzeit"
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
		ThemeLoader.THEME_0AD: return "0 A.D."
		ThemeLoader.THEME_HQ: return "HQ"
		_: return "Pixel"


func _update_build_ghost_hover() -> void:
	if renderer.build_ghost_kind < 0 or _is_touch_ui:
		return
	var tile := renderer.iso_to_tile_elevated(get_global_mouse_position())
	renderer.build_ghost_tile = tile
	renderer.build_ghost_valid = bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y)


func _input(event: InputEvent) -> void:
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


func _unhandled_input(event: InputEvent) -> void:
	if _app_screen == AppScreen.MAIN_MENU:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			_close_all_modals()
		return

	if _app_screen != AppScreen.IN_GAME or not bridge.has_active_world():
		return

	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_F3:
			_on_pause_pressed()
			return
		if k.keycode == KEY_F10:
			_on_settings_pressed()
			return
		if k.keycode == KEY_F11:
			_set_debug_overlay(not _debug_overlay_visible)
			return
		if k.keycode == KEY_ESCAPE:
			_cancel_build_ghost()
			_command_mode = ""
			_close_all_modals()
			return
		if (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER) and not _any_modal_open() and not _is_chat_bar_open():
			_open_discreet_chat_bar()
			return
		if _any_modal_open() or _is_chat_bar_open():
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
			_on_toggle_mp_pressed()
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
	if _command_mode == "rally" and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
		audio_mgr.play_sfx("UnitMove")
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
	audio_mgr.play_sfx("UnitMove")
	_command_mode = ""


func _confirm_build_placement(keep_walls: bool = false) -> bool:
	if renderer.build_ghost_kind < 0:
		return false
	var tile := renderer.build_ghost_tile
	if not bridge.can_place_building(renderer.build_ghost_kind, tile.x, tile.y):
		renderer.build_ghost_valid = false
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
	if not (shift_held or (renderer.build_ghost_kind == 10 and keep_walls)):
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
		var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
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
		var bpos := renderer.tile_to_iso_elevated(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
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
			var bpos := renderer.tile_to_iso_elevated(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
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
				var rpos := renderer.tile_to_iso_elevated(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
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

		# Tap empty ground/water (or beyond map border -> clamp to edge!)
		var raw_tile := renderer.iso_to_tile_elevated(world_pos)
		var tile := _clamp_map_tile(raw_tile)
		var marker_pos := world_pos if tile == raw_tile else renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
		bridge.issue_move_units(packed, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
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
			var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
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
	camera.position = renderer.tile_to_iso_elevated(float(pick["pos_x_milli"]) / 1000.0, float(pick["pos_y_milli"]) / 1000.0)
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
		var p := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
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
			var center := renderer.tile_to_iso_elevated(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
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
	var raw_tile := renderer.iso_to_tile_elevated(world_pos)
	var tile := _clamp_map_tile(raw_tile)
	var marker_pos := world_pos if tile == raw_tile else renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var unit_r := _touch_unit_hit_radius() if touch_mode else 28.0
	var res_r := _touch_resource_hit_radius() if touch_mode else 44.0

	if renderer.selected_unit_ids.is_empty() and renderer.selected_building_id >= 0:
		bridge.issue_set_rally_point(renderer.selected_building_id, tile.x, tile.y)
		renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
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
		var upos := renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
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
		var bpos := renderer.tile_to_iso_elevated(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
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
				var append_rep := Input.is_key_pressed(KEY_SHIFT)
				bridge.issue_repair_building_queued(PackedInt32Array(vils), int(b["id"]), append_rep)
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
			var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
			var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
			var rpos := renderer.tile_to_iso_elevated(rx, ry)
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

	# 4. Otherwise Move / Sail (clamped to map border if clicked outside unexplored edge!)
	bridge.issue_move_units(packed, tile.x, tile.y)
	renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))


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
			_add_action_button(
				_format_action_label(str(binfo["label"])),
				func() -> void: _begin_build_ghost(idx, fp),
				str(binfo.get("icon", "")),
				str(binfo.get("tip", ""))
			)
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
				_add_action_button(chip_lbl, func() -> void: bridge.issue_cancel_train(bid, cancel_idx), _unit_kind_to_icon(qname), "Klick bricht letzte Einheit dieser Gruppe ab (100% Erstattung)")
				grp_start = grp_end + 1
		elif qlen > 0:
			_add_action_button("Abbruch\n(100% Zur.)", func() -> void: bridge.issue_cancel_train(bid, 0), "cmd_delete", "Bricht aktuelles Training ab und erstattet Rohstoffe")
		match bkind:
			"TownCenter":
				_add_action_button(_format_action_label("Bewohner\n50N [V]"), func() -> void: bridge.issue_train_unit(bid, 0), "unit_villager", "Dorfbewohner (50 Nahrung) — Sammelt, jagt & baut")
				_add_action_button(_format_action_label("Zeitalter +\n[U]"), func() -> void: bridge.issue_advance_age(bid), "cmd_next", "Nächstes Zeitalter erforschen (500N / 800N / 1000N+800G)")
			"Barracks":
				_add_action_button("Keule\n50N", func() -> void: bridge.issue_train_unit(bid, 1), "unit_clubman", "Keulenträger (50 Nahrung, Steinzeit)")
				_add_action_button("Axtkämpfer\n50N", func() -> void: bridge.issue_train_unit(bid, 2), "unit_axeman", "Axtkämpfer (50 Nahrung, Werkzeugzeit)")
				_add_action_button("Schleuderer\n30N 30H", func() -> void: bridge.issue_train_unit(bid, 7), "unit_slinger", "Steinschleuderer (30N 30H, Werkzeugzeit — gut gegen Bogenschützen)")
				_add_action_button("Schwert\n35N 15G", func() -> void: bridge.issue_train_unit(bid, 5), "unit_swordsman", "Schwertkämpfer (35N 15G, Bronzezeit)")
			"ArcheryRange":
				_add_action_button("Bogen\n40N 20H", func() -> void: bridge.issue_train_unit(bid, 3), "unit_bowman", "Bogenschütze (40N 20H, Werkzeugzeit)")
				_add_action_button("Komposit\n40N 20H 15G", func() -> void: bridge.issue_train_unit(bid, 12), "unit_composite_bowman", "Kompositbogen (40N 20H 15G, Bronzezeit)")
				_add_action_button("Wagen-Bog.\n40N 70H", func() -> void: bridge.issue_train_unit(bid, 14), "unit_chariot_archer", "Streitwagen-Bogenschütze (40N 70H, benötigt Rad)")
				_add_action_button("Ber. Bogen\n50N 70G", func() -> void: bridge.issue_train_unit(bid, 15), "unit_horse_archer", "Berittener Bogenschütze (50N 70G, Eisenzeit)")
			"Stable":
				_add_action_button("Späher\n80N", func() -> void: bridge.issue_train_unit(bid, 4), "unit_scout", "Späher (80 Nahrung, Werkzeugzeit — schnell & hohe Sicht)")
				_add_action_button("Streitwagen\n40N 60H", func() -> void: bridge.issue_train_unit(bid, 13), "unit_chariot", "Streitwagen (40N 60H, benötigt Rad)")
				_add_action_button("Kavallerie\n70N 80G", func() -> void: bridge.issue_train_unit(bid, 6), "unit_cavalry", "Kavallerie (70N 80G, Bronzezeit)")
				_add_action_button("Elefant\n170N 40G", func() -> void: bridge.issue_train_unit(bid, 16), "unit_war_elephant", "Kriegselefant (170N 40G, Eisenzeit — Flächenschaden!)")
			"Dock":
				hint_label.text = "Hafen: Fischerboote, Handelsboote & Kriegsschiffe!"
				_add_action_button("Fischerboot\n50H", func() -> void: bridge.issue_train_unit(bid, 17), "unit_fishing_boat", "Fischerboot (50 Holz, Steinzeit)")
				_add_action_button("Handelsboot\n100H", func() -> void: bridge.issue_train_unit(bid, 18), "unit_trade_boat", "Handelsboot (100 Holz, Werkzeugzeit — Goldhandel zwischen Häfen)")
				_add_action_button("Galeere\n135H", func() -> void: bridge.issue_train_unit(bid, 19), "unit_war_galley", "Kriegsgaleere (135 Holz, Werkzeugzeit)")
				_add_action_button("Trireme\n135H 50G", func() -> void: bridge.issue_train_unit(bid, 20), "unit_trireme", "Trireme (135H 50G, Bronzezeit)")
				_add_action_button("Transport\n150H", func() -> void: bridge.issue_train_unit(bid, 21), "unit_transport_ship", "Transportschiff (150 Holz — fasst 5 Landeinheiten)")
			"Academy":
				_add_action_button("Hoplit\n35N 30G", func() -> void: bridge.issue_train_unit(bid, 8), "unit_hoplite", "Hoplit-Phalanx (35N 30G, Bronzezeit — stark gegen Kavallerie)")
			"Temple":
				_add_action_button("Priester\n125G", func() -> void: bridge.issue_train_unit(bid, 9), "unit_priest", "Priester (125 Gold — Heilen & Wololo-Bekehrung)")
				_add_tech_button(bid, 11, "Medicine", "Medizin\n150G", my_techs, "cmd_heal")
				_add_tech_button(bid, 25, "Mysticism", "Mystik\n120G", my_techs, "unit_priest")
				_add_tech_button(bid, 26, "Monotheism", "Monotheism.\n350G", my_techs, "bldg_temple")
			"SiegeWorkshop":
				_add_action_button("Katapult\n180H 80G", func() -> void: bridge.issue_train_unit(bid, 10), "unit_catapult", "Katapult (180H 80G — Flächenschaden gegen Gebäude & Gruppen)")
				_add_action_button("Ballista\n150H 80G", func() -> void: bridge.issue_train_unit(bid, 11), "unit_ballista", "Ballista (150H 80G — schnelle Bolzen)")
			"StoragePit":
				_add_tech_button(bid, 3, "HuntingDogs", "Jagdhunde\n75N", my_techs, "res_gazelle")
				_add_tech_button(bid, 0, "Toolworking", "Werkzeug +2\n120N", my_techs, "stat_attack")
				_add_tech_button(bid, 12, "Metalworking", "Metall +2\n200N 120G", my_techs, "stat_attack")
				_add_tech_button(bid, 13, "Metallurgy", "Metallurg. +3\n300N 180G", my_techs, "stat_attack")
				_add_tech_button(bid, 1, "LeatherArmor", "Leder +2\n100N", my_techs, "stat_armor")
				_add_tech_button(bid, 14, "ScaleArmor", "Schuppen +2\n150N 80G", my_techs, "stat_armor")
				_add_tech_button(bid, 15, "ChainMail", "Kette +2\n220N 140G", my_techs, "stat_armor")
				_add_tech_button(bid, 2, "BronzeShield", "Br.-Schild\n150N 80G", my_techs, "stat_shield")
				_add_tech_button(bid, 16, "IronShield", "Ei.-Schild\n220N 160G", my_techs, "stat_shield")
			"Market":
				hint_label.text = "Marktplatz: Handeln & Wirtschafts-/Rad-Techs."
				_add_action_button("100H→Gold", func() -> void: bridge.issue_market_trade(1, 2, 100), "res_wood", "Verkauft 100 Holz für Gold")
				_add_action_button("100N→Gold", func() -> void: bridge.issue_market_trade(0, 2, 100), "res_food", "Verkauft 100 Nahrung für Gold")
				_add_action_button("Kaufe 100N", func() -> void: bridge.issue_market_trade(2, 0, 100), "res_gold", "Kauft 100 Nahrung mit Gold")
				_add_action_button("Kaufe 100H", func() -> void: bridge.issue_market_trade(2, 1, 100), "res_gold", "Kauft 100 Holz mit Gold")
				_add_tech_button(bid, 4, "Woodworking", "Holzfäll.\n120N 75H", my_techs, "res_wood")
				_add_tech_button(bid, 19, "Artisanship", "Handwerk\n170N 150H", my_techs, "res_wood")
				_add_tech_button(bid, 5, "Domestication", "Domestik.\n200N 50H", my_techs, "bldg_farm")
				_add_tech_button(bid, 18, "Plow", "Pflug\n250N 75H", my_techs, "bldg_farm")
				_add_tech_button(bid, 6, "GoldMining", "Goldabbau\n120N 100H", my_techs, "res_gold")
				_add_tech_button(bid, 7, "StoneMining", "Steinabbau\n120N 100H", my_techs, "res_stone")
				_add_tech_button(bid, 17, "Wheel", "Rad (+30%)\n175N 75H", my_techs, "unit_chariot")
				_add_tech_button(bid, 20, "Coinage", "Münzwesen\n100N 100G", my_techs, "res_gold")
			"Granary":
				_add_tech_button(bid, 8, "GuardTower", "Wachturm+\n200N 100S", my_techs, "bldg_watch_tower")
				_add_tech_button(bid, 21, "BallistaTower", "Ballistaturm\n300N 200S", my_techs, "bldg_watch_tower")
				_add_tech_button(bid, 9, "MediumWall", "Mittl. Mauer\n180N 100S", my_techs, "bldg_stone_wall")
				_add_tech_button(bid, 22, "FortifiedWall", "Festungsm.\n300N 175S", my_techs, "bldg_stone_wall")
			"GovernmentCenter":
				_add_tech_button(bid, 10, "Architecture", "Architektur\n150N 175H", my_techs, "bldg_government_center")
				_add_tech_button(bid, 24, "Writing", "Schrift\n200N", my_techs, "bldg_government_center")
				_add_tech_button(bid, 23, "Engineering", "Ingenieur\n200N 120H", my_techs, "unit_catapult")
			"WatchTower":
				hint_label.text = "Wachturm: Verteidigt automatisch gegen Gegner in Reichweite."
			"Wonder":
				hint_label.text = "Weltwunder! Verteidige es bis zum Ablauf des Countdowns!"
			_:
				hint_label.text = "Wirtschafts-/Verteidigungsgebäude."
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
			hint_label.text = "[.] Freier Arbeiter | [H] Basis | [Enter] Chat | [F11] FPS-Insights"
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


func _style_hud_action_button(btn: Button, icon_key: String, tip: String) -> void:
	if not icon_key.is_empty():
		var tex := theme_loader.get_icon(icon_key)
		if tex != null:
			btn.icon = tex
			btn.expand_icon = true
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	if not tip.is_empty():
		btn.tooltip_text = tip
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", 15 if _is_touch_ui else 12)
	if not _is_touch_ui:
		if theme_loader.is_original():
			btn.add_theme_stylebox_override("normal", _make_button_style(Color(0.84, 0.75, 0.56, 0.98), Color(0.42, 0.31, 0.16, 1.0), 2, 6, 4))
			btn.add_theme_stylebox_override("hover", _make_button_style(Color(0.92, 0.84, 0.65, 1.0), Color(0.58, 0.42, 0.18, 1.0), 2, 6, 4))
			btn.add_theme_stylebox_override("pressed", _make_button_style(Color(0.72, 0.62, 0.44, 1.0), Color(0.32, 0.22, 0.10, 1.0), 2, 6, 4))
			btn.add_theme_color_override("font_color", Color(0.14, 0.09, 0.04))
			btn.add_theme_color_override("font_hover_color", Color(0.08, 0.05, 0.02))
			btn.add_theme_color_override("font_pressed_color", Color(0.10, 0.06, 0.02))
		else:
			btn.add_theme_stylebox_override("normal", _make_button_style(Color(0.16, 0.13, 0.10, 0.95), Color(0.64, 0.52, 0.28, 0.90), 1, 6, 4))
			btn.add_theme_stylebox_override("hover", _make_button_style(Color(0.24, 0.19, 0.13, 0.98), Color(0.90, 0.74, 0.38, 1.0), 1, 6, 4))
			btn.add_theme_color_override("font_color", Color(0.95, 0.91, 0.82))


func _add_tech_button(bid: int, tech_idx: int, tech_name: String, label: String, researched: Array, icon_key: String = "") -> void:
	var done := researched.has(tech_name)
	var btn := Button.new()
	btn.text = ("✓ " + label.split("\n")[0]) if done else label
	btn.disabled = done
	btn.custom_minimum_size = Vector2(154, 62) if _is_touch_ui else Vector2(138, 46)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_hud_action_button(btn, icon_key, "Technologie: %s" % tech_name)
	if _is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.pressed.connect(func() -> void:
		bridge.issue_research_tech(bid, tech_idx)
		audio_mgr.play_sfx("UnitSelect")
	)
	action_grid.add_child(btn)


func _add_action_button(label: String, callback: Callable, icon_key: String = "", tooltip: String = "") -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(154, 62) if _is_touch_ui else Vector2(138, 46)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_hud_action_button(btn, icon_key, tooltip)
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
	_add_setup_dropdown(grid, "Cheats erlauben:", "cheats_enabled", ["Ja (Original & Modern)", "Nein (Fair-Play)"], 0)
	_add_setup_dropdown(grid, "Weltgenerator:", "map_generator", ["Original AoE (1997)", "Modern (Multi-Noise)"], 0 if theme_loader.is_original() else 1)
	_add_setup_dropdown(grid, "Auto-Feld erlauben:", "auto_reseed_allowed", ["Ja (Modern QoL)", "Nein (Original / MP Fair)"], 0)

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
		"cheats_enabled": (_setup_opts["cheats_enabled"] as OptionButton).selected == 0,
		"map_generator": (_setup_opts["map_generator"] as OptionButton).selected,
		"auto_reseed_allowed": (_setup_opts["auto_reseed_allowed"] as OptionButton).selected == 0,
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
			var st_defs := [
				[0, "Verbündet", Color(0.14, 0.44, 0.20, 0.98), Color(0.45, 0.96, 0.52, 1.0)],
				[1, "Neutral", Color(0.46, 0.34, 0.10, 0.98), Color(0.98, 0.80, 0.34, 1.0)],
				[2, "Feindlich", Color(0.50, 0.14, 0.14, 0.98), Color(1.0, 0.42, 0.38, 1.0)],
			]
			var cur_idx := 0 if cur_st == "Ally" else (1 if cur_st == "Neutral" else 2)
			for sd in st_defs:
				var sidx: int = int(sd[0])
				var sname: String = str(sd[1])
				var active := (sidx == cur_idx)
				var sb_btn := Button.new()
				sb_btn.text = ("● " + sname) if active else sname
				sb_btn.custom_minimum_size = Vector2(90 if _is_touch_ui else 76, 42 if _is_touch_ui else 28)
				if active:
					sb_btn.add_theme_stylebox_override("normal", _make_button_style(sd[2], sd[3], 2, 6, 4))
					sb_btn.add_theme_stylebox_override("hover", _make_button_style(sd[2], sd[3], 2, 6, 4))
					sb_btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
				else:
					sb_btn.add_theme_stylebox_override("normal", _make_button_style(Color(0.14, 0.12, 0.10, 0.85), Color(0.36, 0.32, 0.26, 0.80), 1, 6, 4))
					sb_btn.add_theme_color_override("font_color", Color(0.72, 0.70, 0.65))
				sb_btn.pressed.connect(func() -> void:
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
	audio_mgr.play_sfx("UnitSelect")


func _sync_theme_everywhere() -> void:
	var lbl := theme_loader.theme_display_label()
	theme_btn.text = _compact_theme_btn_label()
	if _mobile_theme_btn != null:
		_mobile_theme_btn.text = lbl
	if _menu_theme_btn != null:
		_menu_theme_btn.text = "Grafik-%s" % lbl
	if _menu_intro_btn != null:
		_menu_intro_btn.visible = _has_intro_video()
		_menu_intro_btn.text = "▶  Original Intro-Video (1997)" if theme_loader.is_original() else "▶  Enhanced HQ Intro-Video"
	if _menu_badge_lbl != null:
		var src_hint := ""
		if theme_loader.is_original():
			src_hint = " [Externes BYOA-Paket]" if theme_loader.original_assets_is_external else " [Eingebettet]"
		_menu_badge_lbl.text = "Aktives Grafik- & Audio-Paket: %s%s" % [lbl.replace("Theme: ", ""), src_hint]
	var themes := theme_loader.available_themes()
	var idx := themes.find(theme_loader.active_theme)
	if _settings_theme_opt != null and idx >= 0:
		_settings_theme_opt.selected = idx
	if _theme_quick_gfx_opt != null and idx >= 0:
		_theme_quick_gfx_opt.selected = idx
	if _theme_quick_sfx_opt != null:
		_theme_quick_sfx_opt.selected = 0 if audio_mgr.sfx_theme == ThemeLoader.THEME_ORIGINAL else 1
	if _settings_sfx_opt != null:
		_settings_sfx_opt.selected = 0 if audio_mgr.sfx_theme == ThemeLoader.THEME_ORIGINAL else 1
	if _theme_quick_music_opt != null:
		_theme_quick_music_opt.selected = 0 if audio_mgr.music_theme == ThemeLoader.THEME_ORIGINAL else 1
	if _settings_music_opt != null:
		_settings_music_opt.selected = 0 if audio_mgr.music_theme == ThemeLoader.THEME_ORIGINAL else 1
	var hud_idx := 0 if theme_loader.hud_style == "auto" else (1 if theme_loader.hud_style == "original_1997" else 2)
	if _theme_quick_hud_opt != null:
		_theme_quick_hud_opt.selected = hud_idx
	if _settings_hud_opt != null:
		_settings_hud_opt.selected = hud_idx
	_refresh_track_labels()
	if renderer != null:
		renderer.invalidate_chunks()
	if minimap != null:
		minimap.is_original_theme = theme_loader.is_original()
		minimap.queue_redraw()
	_apply_hud_theme_styling()
	_rebuild_action_panel(true)
	_refresh_menu_backdrops()


func _refresh_track_labels() -> void:
	var tlabel := audio_mgr.current_track_label()
	if _theme_quick_track_lbl != null:
		_theme_quick_track_lbl.text = "♪ " + tlabel
	if _settings_track_lbl != null:
		_settings_track_lbl.text = "♪ " + tlabel


func _on_music_pressed() -> void:
	var on := audio_mgr.toggle_music()
	music_btn.text = "♪:AN" if on else "♪:AUS"
	if _mobile_music_btn != null:
		_mobile_music_btn.text = "Musik: AN" if on else "Musik: AUS"
	_refresh_track_labels()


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
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
	hdr.add_child(title)

	_mp_pill_lbl = Label.new()
	_mp_pill_lbl.text = "● Nicht verbunden"
	_mp_pill_lbl.add_theme_font_size_override("font_size", 12)
	_mp_pill_lbl.add_theme_color_override("font_color", Color(0.82, 0.65, 0.55))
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
	step1_hdr.add_theme_font_size_override("font_size", 14)
	step1_hdr.add_theme_color_override("font_color", Color(0.95, 0.88, 0.68))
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

	_mp_remember_chk = CheckButton.new()
	_mp_remember_chk.text = "Zugangsdaten verschlüsselt merken"
	_mp_remember_chk.button_pressed = bool(prefs.get("remember", true))
	_mp_auth_view.add_child(_mp_remember_chk)

	var auth_btns := HBoxContainer.new()
	auth_btns.add_theme_constant_override("separation", 10)
	_mp_auth_view.add_child(auth_btns)

	var login_btn := Button.new()
	login_btn.text = "▶  Verbinden & Einloggen"
	login_btn.custom_minimum_size = Vector2(0, 40)
	login_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	login_btn.add_theme_stylebox_override("normal", _make_card_style(Color(0.36, 0.25, 0.09, 0.96), Color(1.0, 0.84, 0.40, 1.0), 2, 6))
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
	auth_tip.add_theme_font_size_override("font_size", 12)
	auth_tip.add_theme_color_override("font_color", Color(0.75, 0.73, 0.66))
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
	_mp_account_lbl.add_theme_color_override("font_color", Color(0.68, 0.92, 0.68))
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
	list_lbl.add_theme_font_size_override("font_size", 14)
	list_lbl.add_theme_color_override("font_color", Color(0.95, 0.88, 0.68))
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
	_mp_empty_lobbies_lbl.add_theme_font_size_override("font_size", 12)
	_mp_empty_lobbies_lbl.add_theme_color_override("font_color", Color(0.76, 0.73, 0.65))
	_mp_browser_view.add_child(_mp_empty_lobbies_lbl)

	_mp_join_btn = Button.new()
	_mp_join_btn.text = "➡  Ausgewählter Lobby beitreten (oder Doppelklick)"
	_mp_join_btn.custom_minimum_size = Vector2(0, 38)
	_mp_join_btn.add_theme_stylebox_override("normal", _make_card_style(Color(0.14, 0.36, 0.18, 0.96), Color(0.45, 0.90, 0.50, 1.0), 2, 6))
	_mp_join_btn.pressed.connect(_on_join_lobby_pressed)
	_mp_browser_view.add_child(_mp_join_btn)

	_mp_browser_view.add_child(HSeparator.new())

	var cr_lbl := Label.new()
	cr_lbl.text = "+ Neue Lobby erstellen:"
	cr_lbl.add_theme_font_size_override("font_size", 14)
	cr_lbl.add_theme_color_override("font_color", Color(0.95, 0.88, 0.68))
	_mp_browser_view.add_child(cr_lbl)

	var cr_grid := GridContainer.new()
	cr_grid.columns = 4
	cr_grid.add_theme_constant_override("h_separation", 8)
	cr_grid.add_theme_constant_override("v_separation", 6)
	_mp_browser_view.add_child(cr_grid)

	var add_cr_lbl := func(t: String) -> void:
		var l := Label.new()
		l.text = t
		l.add_theme_font_size_override("font_size", 12)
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

	var chk_row := HBoxContainer.new()
	chk_row.add_theme_constant_override("separation", 10)
	_mp_browser_view.add_child(chk_row)

	_mp_create_fill_ai_chk = CheckButton.new()
	_mp_create_fill_ai_chk.text = "Mit KI auffüllen"
	_mp_create_fill_ai_chk.tooltip_text = "Füllt freie Plätze beim Start mit KI-Gegnern (z.B. 2v2 Koop gegen KI!)"
	_mp_create_fill_ai_chk.button_pressed = false
	chk_row.add_child(_mp_create_fill_ai_chk)

	_mp_create_autofarm_chk = CheckButton.new()
	_mp_create_autofarm_chk.text = "Auto-Feld"
	_mp_create_autofarm_chk.button_pressed = true
	chk_row.add_child(_mp_create_autofarm_chk)

	_mp_create_cheats_chk = CheckButton.new()
	_mp_create_cheats_chk.text = "Cheats"
	_mp_create_cheats_chk.button_pressed = true
	chk_row.add_child(_mp_create_cheats_chk)

	var create_btn := Button.new()
	create_btn.text = "+  Neue Lobby erstellen"
	create_btn.custom_minimum_size = Vector2(0, 38)
	create_btn.add_theme_stylebox_override("normal", _make_card_style(Color(0.36, 0.25, 0.09, 0.96), Color(1.0, 0.84, 0.40, 1.0), 2, 6))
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
	_mp_room_title_lbl.add_theme_font_size_override("font_size", 16)
	_mp_room_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.48))
	_mp_room_view.add_child(_mp_room_title_lbl)

	_mp_room_info_lbl = Label.new()
	_mp_room_info_lbl.text = ""
	_mp_room_info_lbl.add_theme_font_size_override("font_size", 12)
	_mp_room_info_lbl.add_theme_color_override("font_color", Color(0.80, 0.78, 0.70))
	_mp_room_view.add_child(_mp_room_info_lbl)

	var slots_frame := PanelContainer.new()
	slots_frame.add_theme_stylebox_override("panel", _make_card_style(Color(0.06, 0.055, 0.048, 0.95), Color(0.45, 0.36, 0.20, 0.90), 1, 6))
	_mp_room_view.add_child(slots_frame)

	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 10)
	sm.add_theme_constant_override("margin_right", 10)
	sm.add_theme_constant_override("margin_top", 8)
	sm.add_theme_constant_override("margin_bottom", 8)
	slots_frame.add_child(sm)

	_mp_room_slots_box = VBoxContainer.new()
	_mp_room_slots_box.add_theme_constant_override("separation", 5)
	sm.add_child(_mp_room_slots_box)

	var my_row := HBoxContainer.new()
	my_row.add_theme_constant_override("separation", 8)
	_mp_room_view.add_child(my_row)

	var my_lbl := Label.new()
	my_lbl.text = "Dein Platz:"
	my_lbl.add_theme_font_size_override("font_size", 13)
	my_row.add_child(my_lbl)

	_mp_room_civ_opt = OptionButton.new()
	_mp_room_civ_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in _civ_catalog:
		_mp_room_civ_opt.add_item(str(c.get("name", "Volk")))
	if _mp_room_civ_opt.item_count == 0:
		for nm in ["Griechen", "Römer", "Ägypter", "Babylonier", "Assyrer", "Minoer", "Hethiter", "Phönizier", "Sumerer", "Perser", "Shang", "Yamato", "Choson", "Makedonen", "Karthager", "Palmyra"]:
			_mp_room_civ_opt.add_item(nm)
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
	bot_lbl.add_theme_font_size_override("font_size", 12)
	_mp_bot_bar.add_child(bot_lbl)

	_mp_bot_diff_opt = OptionButton.new()
	for bd in ["Sehr Leicht", "Leicht", "Mittel", "Schwer", "Sehr Schwer"]:
		_mp_bot_diff_opt.add_item(bd)
	_mp_bot_diff_opt.selected = 1
	_mp_bot_bar.add_child(_mp_bot_diff_opt)

	_mp_bot_civ_opt = OptionButton.new()
	_mp_bot_civ_opt.add_item("Zufall")
	for c in _civ_catalog:
		_mp_bot_civ_opt.add_item(str(c.get("name", "Volk")))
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
		var civ_arg := (_mp_bot_civ_opt.selected - 1) if _mp_bot_civ_opt.selected > 0 else -1
		bridge.add_lobby_bot(_mp_bot_diff_opt.selected, civ_arg, _mp_bot_team_opt.selected + 1)
	)
	_mp_bot_bar.add_child(add_bot_btn)

	_mp_room_hint_lbl = Label.new()
	_mp_room_hint_lbl.text = ""
	_mp_room_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mp_room_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mp_room_hint_lbl.add_theme_font_size_override("font_size", 13)
	_mp_room_hint_lbl.add_theme_color_override("font_color", Color(0.95, 0.86, 0.52))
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
	_mp_room_ready_btn.add_theme_stylebox_override("normal", _make_card_style(Color(0.14, 0.40, 0.18, 0.96), Color(0.46, 0.95, 0.52, 1.0), 2, 6))
	_mp_room_ready_btn.pressed.connect(_on_toggle_ready_pressed)
	room_btns.add_child(_mp_room_ready_btn)

	_mp_room_start_btn = Button.new()
	_mp_room_start_btn.text = "▶  Match jetzt starten"
	_mp_room_start_btn.custom_minimum_size = Vector2(0, 42)
	_mp_room_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mp_room_start_btn.add_theme_stylebox_override("normal", _make_card_style(Color(0.38, 0.26, 0.08, 0.96), Color(1.0, 0.86, 0.38, 1.0), 2, 6))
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
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.add_theme_color_override("font_color", Color(0.84, 0.82, 0.74))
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
			_mp_pill_lbl.add_theme_color_override("font_color", Color(0.82, 0.62, 0.55))
		elif _mp_local_user_id < 0:
			_mp_pill_lbl.text = "● Verbunden (Anmelden...)"
			_mp_pill_lbl.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
		elif _mp_in_lobby:
			_mp_pill_lbl.text = "● In Lobby (%s)" % _mp_local_username
			_mp_pill_lbl.add_theme_color_override("font_color", Color(0.50, 0.95, 0.55))
		else:
			_mp_pill_lbl.text = "● Online: %s" % _mp_local_username
			_mp_pill_lbl.add_theme_color_override("font_color", Color(0.55, 0.90, 0.70))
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
	if _mp_create_fill_ai_chk != null:
		mp_cfg["fill_with_ai"] = _mp_create_fill_ai_chk.button_pressed
	if _mp_create_autofarm_chk != null:
		mp_cfg["auto_reseed_allowed"] = _mp_create_autofarm_chk.button_pressed
	if _mp_create_cheats_chk != null:
		mp_cfg["cheats_enabled"] = _mp_create_cheats_chk.button_pressed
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


func _send_my_lobby_slot_update() -> void:
	if _mp_syncing_slot_ui or not _mp_in_lobby:
		return
	var civ_idx := _mp_room_civ_opt.selected if _mp_room_civ_opt != null else -1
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
	var lid: String = str(l.get("lobby_id", ""))
	var is_host: bool = (_mp_local_user_id >= 0 and _mp_local_user_id == _mp_lobby_host_id)

	if _mp_room_title_lbl != null:
		_mp_room_title_lbl.text = "★  %s   [ID: %s]" % [str(cfg.get("name", "Lobby")), lid]
	if _mp_room_info_lbl != null:
		_mp_room_info_lbl.text = "Karte: %s (%s)  ·  Plätze: %d/%d  ·  KI auffüllen: %s  ·  Auto-Feld: %s" % [
			str(cfg.get("map_type", "Inland")),
			str(cfg.get("map_size", "Medium")),
			slots.size(),
			max_p,
			"AN" if fill_ai else "AUS",
			"AN" if bool(cfg.get("auto_reseed_allowed", true)) else "AUS",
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
			name_l.add_theme_color_override("font_color", Color(1.0, 0.92, 0.62) if is_me else (Color(0.68, 0.86, 1.0) if is_ai_slot else Color(0.92, 0.90, 0.84)))
			row.add_child(name_l)

			var meta_l := Label.new()
			meta_l.text = "%s · %s · Team %d" % [str(s.get("civ", "Greek")), str(s.get("color", "Blue")), int(s.get("team", i + 1))]
			meta_l.add_theme_font_size_override("font_size", 12)
			meta_l.add_theme_color_override("font_color", Color(0.78, 0.78, 0.74))
			row.add_child(meta_l)

			var r_l := Label.new()
			r_l.text = "✓ Bereit" if r else "… Wartet"
			r_l.add_theme_color_override("font_color", Color(0.45, 0.95, 0.52) if r else Color(0.98, 0.78, 0.35))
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
			empty_l.add_theme_font_size_override("font_size", 12)
			empty_l.add_theme_color_override("font_color", Color(0.55, 0.54, 0.50))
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
		const CIV_ENUM_NAMES := ["Greek", "Roman", "Egyptian", "Babylonian", "Assyrian", "Minoan", "Hittite", "Phoenician", "Sumerian", "Persian", "Shang", "Yamato", "Choson", "Macedonian", "Carthaginian", "Palmyran"]
		var ci := CIV_ENUM_NAMES.find(str(slot.get("civ", "Greek")))
		if ci >= 0 and ci < _mp_room_civ_opt.item_count:
			_mp_room_civ_opt.selected = ci
	if _mp_room_color_opt != null:
		const COL_ENUM_NAMES := ["Blue", "Red", "Yellow", "Brown", "Orange", "Green", "Grey", "Teal"]
		var coli := COL_ENUM_NAMES.find(str(slot.get("color", "Blue")))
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
	if _autofarm_btn != null: _autofarm_btn.visible = false
	if _settings_btn != null: _settings_btn.visible = false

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
	add_menu_btn.call("Statistik / Aufgeben", func() -> void:
		_mobile_menu_panel.visible = false
		_open_summary_panel()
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
	var map_h := clampf(bottom_h - 24.0, 148.0, 176.0)
	minimap.custom_minimum_size = Vector2(clampf(map_h * 1.65, 220.0, 290.0), map_h)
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
	for modal in [_setup_panel, _diplo_panel, _tech_panel, _cheat_panel, _settings_panel, _summary_panel, mp_panel]:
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

	# Authentic AoE 1997 Resource Icon Bar (Wood, Food, Gold, Stone, Pop, Age, Clock/Score)
	_res_bar = HBoxContainer.new()
	_res_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_bar.add_theme_constant_override("separation", 10 if not _is_touch_ui else 6)
	top_bar.add_child(_res_bar)
	top_bar.move_child(_res_bar, 0)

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
		_res_bar.add_child(slot)

	var age_lbl := Label.new()
	age_lbl.text = "Steinzeit"
	age_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	age_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	age_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	age_lbl.add_theme_font_size_override("font_size", 15)
	_res_bar.add_child(age_lbl)
	_res_val_labels["age"] = age_lbl

	var clk_lbl := Label.new()
	clk_lbl.text = "00:00"
	clk_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	clk_lbl.add_theme_font_size_override("font_size", 13)
	_res_bar.add_child(clk_lbl)
	_res_val_labels["clock"] = clk_lbl

	tech_btn.text = "Tech"
	diplo_btn.text = "Diplo"
	music_btn.text = "♪:AN"
	new_game_btn.text = "Setup"
	mp_toggle_btn.text = "MP"
	_update_speed_button_label()

	_autofarm_btn = Button.new()
	_autofarm_btn.text = "Feld:AN"
	_autofarm_btn.tooltip_text = "Weizenfelder automatisch neu aussäen (Modern QoL — in Setup/MP sperrbar)"
	_autofarm_btn.pressed.connect(_on_autofarm_toggled)
	top_bar.add_child(_autofarm_btn)
	top_bar.move_child(_autofarm_btn, tech_btn.get_index())

	_settings_btn = Button.new()
	_settings_btn.text = "Menü ⚙"
	_settings_btn.tooltip_text = "Einstellungen, FPS-Insights [F11], Statistik & Hauptmenü [F10]"
	_settings_btn.pressed.connect(_on_settings_pressed)
	top_bar.add_child(_settings_btn)

	_theme_drop_btn = Button.new()
	_theme_drop_btn.text = "▾"
	_theme_drop_btn.tooltip_text = "Grafik, SFX, Musik & HUD separat steuern"
	_theme_drop_btn.custom_minimum_size = Vector2(26, 0)
	_theme_drop_btn.pressed.connect(func() -> void:
		if _theme_quick_panel != null:
			_theme_quick_panel.visible = not _theme_quick_panel.visible
			if _theme_quick_panel.visible:
				_refresh_track_labels()
	)
	top_bar.add_child(_theme_drop_btn)
	top_bar.move_child(_theme_drop_btn, theme_btn.get_index() + 1)

	for b in [idle_btn, speed_btn, pause_btn, _autofarm_btn, tech_btn, diplo_btn, theme_btn, _theme_drop_btn, music_btn, new_game_btn, mp_toggle_btn, _settings_btn]:
		if b != null:
			b.add_theme_font_size_override("font_size", 13)


func _build_selection_portrait_card() -> void:
	_sel_portrait_row = HBoxContainer.new()
	_sel_portrait_row.add_theme_constant_override("separation", 8)
	left_info.add_child(_sel_portrait_row)
	left_info.move_child(_sel_portrait_row, 0)

	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(56, 56)
	frame.add_theme_stylebox_override("panel", _make_card_style(Color(0.06, 0.05, 0.04, 0.96), Color(0.55, 0.42, 0.22, 1.0), 2, 3))
	_sel_portrait_row.add_child(frame)

	_sel_portrait = TextureRect.new()
	_sel_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sel_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_sel_portrait)

	var stat_col := VBoxContainer.new()
	stat_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_col.add_theme_constant_override("separation", 4)
	_sel_portrait_row.add_child(stat_col)

	_sel_hp_bar = ProgressBar.new()
	_sel_hp_bar.min_value = 0.0
	_sel_hp_bar.max_value = 100.0
	_sel_hp_bar.value = 100.0
	_sel_hp_bar.show_percentage = false
	_sel_hp_bar.custom_minimum_size = Vector2(0, 10)
	_sel_hp_bar.add_theme_stylebox_override("background", _make_card_style(Color(0.18, 0.05, 0.05, 1.0), Color(0.35, 0.28, 0.16, 1.0), 1, 2))
	_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(Color(0.18, 0.82, 0.24, 1.0), Color(0.35, 0.96, 0.40, 1.0), 0, 2))
	stat_col.add_child(_sel_hp_bar)

	_sel_stats_lbl = Label.new()
	_sel_stats_lbl.text = ""
	_sel_stats_lbl.add_theme_font_size_override("font_size", 12)
	_sel_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	stat_col.add_child(_sel_stats_lbl)


func _refresh_selection_portrait() -> void:
	if _sel_portrait == null or _sel_portrait_row == null:
		return
	if not renderer.selected_unit_ids.is_empty():
		var uid := renderer.selected_unit_ids[0]
		for u in _latest_snapshot.get("units", []):
			if int(u["id"]) == uid:
				_sel_portrait_row.visible = true
				var ikey := _unit_kind_to_icon(str(u["kind"]))
				_sel_portrait.texture = theme_loader.get_icon(ikey)
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(u["hp"])
				var mhp := maxi(int(u["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				var role_txt := ""
				if str(u["kind"]) == "Villager":
					role_txt = " (%s)" % _villager_role_label(str(u.get("villager_role", "Default")))
				var carry_txt := ""
				if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
					carry_txt = " | Trägt %d %s" % [int(u["carry_amount"]), str(u["carrying"])]
				_sel_stats_lbl.text = "%s%s\nHP %d/%d%s" % [str(u["kind"]), role_txt, hp, mhp, carry_txt]
				return
	elif renderer.selected_building_id >= 0:
		for b in _latest_snapshot.get("buildings", []):
			if int(b["id"]) == renderer.selected_building_id:
				_sel_portrait_row.visible = true
				_sel_portrait.texture = theme_loader.get_icon(_building_kind_to_icon(str(b["kind"])))
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(b["hp"])
				var mhp := maxi(int(b["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				_sel_stats_lbl.text = "%s\nHP %d/%d | Bau %d%%" % [_building_german_name(str(b["kind"])), hp, mhp, int(b.get("build_percent", 100))]
				return
	_sel_portrait_row.visible = false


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


func _apply_hud_theme_styling() -> void:
	var orig := theme_loader.is_sandstone_hud()
	if orig:
		# Authentic 1997 Age of Empires Sandstone / Papyrus HUD palette!
		top_bar_bg.color = Color(0.83, 0.74, 0.56, 0.98)
		bottom_bar.add_theme_stylebox_override("panel", _make_card_style(Color(0.80, 0.70, 0.52, 0.98), Color(0.42, 0.30, 0.14, 1.0), 3, 2))
		for k in _res_val_labels:
			(_res_val_labels[k] as Label).add_theme_color_override("font_color", Color(0.12, 0.08, 0.03))
		selection_label.add_theme_color_override("font_color", Color(0.12, 0.07, 0.02))
		hint_label.add_theme_color_override("font_color", Color(0.24, 0.17, 0.08))
		if _sel_stats_lbl != null:
			_sel_stats_lbl.add_theme_color_override("font_color", Color(0.14, 0.09, 0.03))
		for b in [idle_btn, speed_btn, pause_btn, _autofarm_btn, tech_btn, diplo_btn, theme_btn, _theme_drop_btn, music_btn, new_game_btn, mp_toggle_btn, _settings_btn]:
			if b != null and not _is_touch_ui:
				b.add_theme_stylebox_override("normal", _make_button_style(Color(0.76, 0.66, 0.48, 0.98), Color(0.42, 0.30, 0.14, 1.0), 2, 7, 3))
				b.add_theme_stylebox_override("hover", _make_button_style(Color(0.88, 0.79, 0.60, 1.0), Color(0.55, 0.38, 0.16, 1.0), 2, 7, 3))
				b.add_theme_color_override("font_color", Color(0.12, 0.07, 0.02))
				b.add_theme_color_override("font_hover_color", Color(0.05, 0.03, 0.01))
	else:
		# Sleek dark ancient bronze-gold palette for 0 A.D. / Enhanced HQ / Classic Pixel
		top_bar_bg.color = Color(0.10, 0.085, 0.068, 0.96)
		bottom_bar.add_theme_stylebox_override("panel", _make_card_style(Color(0.10, 0.085, 0.068, 0.96), Color(0.70, 0.56, 0.30, 1.0), 2, 4))
		for k in _res_val_labels:
			(_res_val_labels[k] as Label).add_theme_color_override("font_color", Color(0.96, 0.91, 0.78))
		selection_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.55))
		hint_label.add_theme_color_override("font_color", Color(0.80, 0.77, 0.70))
		if _sel_stats_lbl != null:
			_sel_stats_lbl.add_theme_color_override("font_color", Color(0.92, 0.89, 0.80))
		for b in [idle_btn, speed_btn, pause_btn, _autofarm_btn, tech_btn, diplo_btn, theme_btn, _theme_drop_btn, music_btn, new_game_btn, mp_toggle_btn, _settings_btn]:
			if b != null and not _is_touch_ui:
				b.add_theme_stylebox_override("normal", _make_button_style(Color(0.17, 0.14, 0.10, 0.95), Color(0.62, 0.50, 0.28, 0.90), 1, 7, 3))
				b.add_theme_stylebox_override("hover", _make_button_style(Color(0.26, 0.21, 0.14, 0.98), Color(0.88, 0.72, 0.36, 1.0), 1, 7, 3))
				b.add_theme_color_override("font_color", Color(0.95, 0.92, 0.84))
				b.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.88))


func _build_discreet_chat_bar() -> void:
	_chat_bar_panel = PanelContainer.new()
	_chat_bar_panel.visible = false
	_chat_bar_panel.anchor_left = 0.0
	_chat_bar_panel.anchor_right = 0.0
	_chat_bar_panel.anchor_top = 1.0
	_chat_bar_panel.anchor_bottom = 1.0
	_chat_bar_panel.offset_left = 12.0
	_chat_bar_panel.offset_right = 560.0
	_chat_bar_panel.offset_top = -254.0
	_chat_bar_panel.offset_bottom = -188.0
	_chat_bar_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.05, 0.94), Color(0.78, 0.62, 0.32, 0.95), 2, 5))
	canvas_layer.add_child(_chat_bar_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	_chat_bar_panel.add_child(v)

	_chat_preview_lbl = Label.new()
	_chat_preview_lbl.visible = false
	_chat_preview_lbl.add_theme_font_size_override("font_size", 12)
	_chat_preview_lbl.add_theme_color_override("font_color", Color(0.62, 0.92, 1.0))
	v.add_child(_chat_preview_lbl)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)

	var lbl := Label.new()
	lbl.text = "Chat:"
	lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48))
	h.add_child(lbl)

	_chat_bar_input = LineEdit.new()
	_chat_bar_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_bar_input.placeholder_text = "Nachricht oder Taunt (1–25) eingeben… [Enter]"
	_chat_bar_input.text_changed.connect(func(txt: String) -> void:
		var t := txt.strip_edges()
		if t.is_valid_int():
			var tid := int(t)
			if TAUNT_TEXTS.has(tid):
				_chat_preview_lbl.text = "Taunt #%d: „%s“" % [tid, str(TAUNT_TEXTS[tid])]
				_chat_preview_lbl.visible = true
				return
		_chat_preview_lbl.visible = false
	)
	_chat_bar_input.text_submitted.connect(func(txt: String) -> void:
		_submit_cheat_code(txt)
		_chat_bar_input.text = ""
		_chat_preview_lbl.visible = false
		_chat_bar_panel.visible = false
		_chat_last_msg_ms = Time.get_ticks_msec()
		_sync_chat_feed_layout()
	)
	h.add_child(_chat_bar_input)

	var ok_b := Button.new()
	ok_b.text = "Senden"
	ok_b.pressed.connect(func() -> void:
		_submit_cheat_code(_chat_bar_input.text)
		_chat_bar_input.text = ""
		_chat_preview_lbl.visible = false
		_chat_bar_panel.visible = false
		_chat_last_msg_ms = Time.get_ticks_msec()
		_sync_chat_feed_layout()
	)
	h.add_child(ok_b)


func _open_discreet_chat_bar() -> void:
	if _chat_bar_panel == null or _chat_bar_input == null:
		return
	_close_all_modals()
	_chat_bar_panel.visible = true
	_chat_bar_input.text = ""
	if _chat_preview_lbl != null:
		_chat_preview_lbl.visible = false
	_sync_chat_feed_layout()
	if _chat_feed_panel != null:
		_chat_feed_panel.visible = true
	_chat_bar_input.grab_focus()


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
	if _settings_debug_chk != null and _settings_debug_chk.button_pressed != enabled:
		_settings_debug_chk.set_pressed_no_signal(enabled)


func _update_debug_insights(delta: float) -> void:
	if _debug_lbl == null:
		return
	var fps := Engine.get_frames_per_second()
	var frame_ms := delta * 1000.0
	var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var u_cnt: int = _latest_snapshot.get("units", []).size()
	var b_cnt: int = _latest_snapshot.get("buildings", []).size()
	var r_cnt: int = _latest_snapshot.get("resources", []).size()
	var mgen := str(_latest_snapshot.get("map_generator", "ModernNoise"))
	_debug_lbl.text = "PERFORMANCE INSIGHTS [F11]\nFPS: %d  (%.1f ms/Frame)\nDraw: %.2f ms | Snap: %.2f ms\nChunks: %d sichtbar / %d Cache (%d neu)\nEntities: %d gez. (U:%d B:%d R:%d)\nSim-Tick: %d | Zoom: %.2fx\nMap: %dx%d (%s)\nTheme: %s | RAM: %.1f MB" % [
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

	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	_chat_feed_panel.add_child(m)

	_chat_feed_scroll = ScrollContainer.new()
	_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(_chat_feed_scroll)

	_chat_feed_lbl = RichTextLabel.new()
	_chat_feed_lbl.bbcode_enabled = true
	_chat_feed_lbl.fit_content = true
	_chat_feed_lbl.scroll_active = false
	_chat_feed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_lbl.add_theme_font_size_override("normal_font_size", 14)
	_chat_feed_scroll.add_child(_chat_feed_lbl)


func _sync_chat_feed_layout() -> void:
	if _chat_feed_panel == null or _chat_feed_scroll == null or _chat_feed_lbl == null:
		return
	var expanded := _is_chat_bar_open()
	if expanded:
		_chat_feed_panel.anchor_top = 1.0
		_chat_feed_panel.anchor_bottom = 1.0
		_chat_feed_panel.offset_top = -510.0
		_chat_feed_panel.offset_bottom = -260.0
		_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
		_chat_feed_lbl.scroll_active = true
		_chat_feed_lbl.fit_content = false
		_chat_feed_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		_chat_feed_panel.anchor_top = 0.0
		_chat_feed_panel.anchor_bottom = 0.0
		_chat_feed_panel.offset_top = 48.0
		_chat_feed_panel.offset_bottom = 178.0
		_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_lbl.scroll_active = false
		_chat_feed_lbl.fit_content = true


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

	var bar := PanelContainer.new()
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_top = -54.0
	bar.offset_bottom = 0.0
	bar.add_theme_stylebox_override("panel", _make_card_style(Color(0.04, 0.03, 0.02, 0.78), Color(0.76, 0.60, 0.30, 0.8), 1, 0))
	_intro_layer.add_child(bar)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 24)
	bar.add_child(hbox)

	var hint := Label.new()
	hint.text = "AGE OF EMPIRES (1997) — ORIGINAL INTRO   |   Beliebige Taste / Klick / Tippen zum Überspringen"
	hint.add_theme_color_override("font_color", Color(0.95, 0.88, 0.68))
	hbox.add_child(hint)

	var skip_btn := Button.new()
	skip_btn.text = "Überspringen >>"
	skip_btn.pressed.connect(_finish_intro_video)
	hbox.add_child(skip_btn)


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
	skip_lbl.text = "Beliebige Taste / Klick zum sofortigen Überspringen"
	skip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	skip_lbl.add_theme_font_size_override("font_size", 13)
	skip_lbl.add_theme_color_override("font_color", Color(0.75, 0.70, 0.58))
	vbox.add_child(skip_lbl)


func _build_main_menu_screen() -> void:
	_menu_layer = Control.new()
	_menu_layer.visible = false
	_menu_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_layer.add_child(_menu_layer)

	var fallback_bg := ColorRect.new()
	fallback_bg.color = Color(0.08, 0.06, 0.04, 1.0)
	fallback_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_layer.add_child(fallback_bg)

	_menu_bg = TextureRect.new()
	_menu_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_menu_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_menu_layer.add_child(_menu_bg)

	var scrim := ColorRect.new()
	scrim.color = Color(0.04, 0.03, 0.02, 0.36)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_layer.add_child(scrim)

	var card := PanelContainer.new()
	_menu_card = card
	card.anchor_left = 0.06
	card.anchor_right = 0.06
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.offset_left = 0.0
	card.offset_right = 430.0
	card.offset_top = -255.0
	card.offset_bottom = 255.0
	card.add_theme_stylebox_override("panel", _make_card_style(Color(0.09, 0.07, 0.05, 0.90), Color(0.84, 0.68, 0.34, 1.0), 2, 10))
	_menu_layer.add_child(card)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 18)
	card.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	m.add_child(vbox)

	var title := Label.new()
	title.text = "AGE OF EMPIRES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.44))
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "1997 Classic & Rise of Rome — Rust + Godot Remake"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Color(0.88, 0.82, 0.68))
	vbox.add_child(sub)

	_menu_badge_lbl = Label.new()
	var init_src_hint := ""
	if theme_loader.is_original():
		init_src_hint = " [Externes BYOA-Paket]" if theme_loader.original_assets_is_external else " [Eingebettet]"
	_menu_badge_lbl.text = "Aktives Grafik- & Audio-Paket: %s%s" % [theme_loader.theme_display_label().replace("Theme: ", ""), init_src_hint]
	_menu_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_badge_lbl.add_theme_font_size_override("font_size", 13)
	_menu_badge_lbl.add_theme_color_override("font_color", Color(0.68, 0.88, 0.65))
	vbox.add_child(_menu_badge_lbl)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var mk_btn := func(txt: String, cb: Callable, primary: bool = false) -> Button:
		var b := Button.new()
		b.text = txt
		b.custom_minimum_size = Vector2(0, 48 if _is_touch_ui else 42)
		if primary:
			b.add_theme_stylebox_override("normal", _make_card_style(Color(0.36, 0.25, 0.09, 0.96), Color(1.0, 0.84, 0.40, 1.0), 2, 6))
		b.pressed.connect(func() -> void:
			audio_mgr.play_sfx("UnitSelect")
			cb.call()
		)
		vbox.add_child(b)
		return b

	mk_btn.call("⚔  Einzelspieler / Gefecht (Setup)", func() -> void:
		_close_all_modals()
		_setup_panel.visible = true
		_sync_modal_backdrop()
	, true)

	mk_btn.call("💾  Spiel laden", func() -> void:
		_open_save_load_panel(false)
	)

	mk_btn.call("★  Multiplayer-Lobby", func() -> void:
		_close_all_modals()
		mp_panel.visible = true
		_refresh_mp_view_visibility()
		if _mp_connected and _mp_local_user_id >= 0 and not _mp_in_lobby:
			bridge.request_lobbies()
		_sync_modal_backdrop()
	)

	mk_btn.call("📊  Statistiken & Verlauf", func() -> void:
		_open_history_panel()
	)

	_menu_theme_btn = mk_btn.call("Grafik-%s" % theme_loader.theme_display_label(), func() -> void:
		_on_theme_pressed()
	)

	mk_btn.call("⚙  Einstellungen (Audio & QoL)", func() -> void:
		_close_all_modals()
		_on_settings_pressed()
	)

	_menu_intro_btn = mk_btn.call("▶  Original Intro-Video (1997)" if theme_loader.is_original() else "▶  Enhanced HQ Intro-Video", func() -> void:
		_enter_intro_video(true)
	)
	_menu_intro_btn.visible = _has_intro_video()

	mk_btn.call("✕  Beenden", func() -> void:
		get_tree().quit()
	)

	var footer := Label.new()
	footer.text = "Deterministischer Rust-Core (20 Hz) • 3D-Hügel • 16 Völker • Original & Moderne Cheats"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD
	footer.add_theme_font_size_override("font_size", 11)
	footer.add_theme_color_override("font_color", Color(0.70, 0.65, 0.56))
	vbox.add_child(footer)

	_refresh_menu_backdrops()


func _refresh_menu_backdrops() -> void:
	if _menu_bg != null:
		_menu_bg.texture = theme_loader.get_menu_backdrop("menu")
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
	title.text = "Chat, Original-1997 & Moderne Cheats + Taunts [Enter]"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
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
	_cheat_status_lbl.add_theme_font_size_override("font_size", 13)
	_cheat_status_lbl.add_theme_color_override("font_color", Color(0.82, 0.78, 0.66))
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
		lbl.add_theme_color_override("font_color", Color(0.95, 0.82, 0.48))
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

	add_section.call("Original AoE (1997) Klassiker:", [
		["PEPPERONI PIZZA", "+1000 Nahrung"],
		["WOODSTOCK", "+1000 Holz"],
		["COINAGE", "+1000 Gold"],
		["QUARRY", "+1000 Stein"],
		["BIGDADDY", "Raketen-Auto"],
		["PHOTON MAN", "Laser-Soldat"],
		["E=MC2 TROOPER", "Atom-Soldat"],
		["HOYOHOYO", "Turbo-Priester"],
		["STEROIDS", "Sofort-Bau/Train"],
		["NO FOG", "Nebel AUS"],
		["REVEAL MAP", "Karte zeigen"],
		["BIG BERTHA", "Mega-Katapulte"],
		["ICBM", "100-Reichw. Ballista"],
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
	close.text = "Schließen [Esc]"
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
	_settings_panel = _make_modal_panel(365.0, 285.0)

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
	title.text = "Einstellungen & Menü"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
	vbox.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 7)
	vbox.add_child(grid)

	var m_lbl := Label.new()
	m_lbl.text = "Musik-Lautstärke:"
	grid.add_child(m_lbl)
	_settings_music_slider = HSlider.new()
	_settings_music_slider.min_value = 0.0
	_settings_music_slider.max_value = 1.0
	_settings_music_slider.step = 0.05
	_settings_music_slider.value = audio_mgr.music_volume_linear
	_settings_music_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_music_slider.value_changed.connect(func(v: float) -> void:
		audio_mgr.set_music_volume_linear(v)
		_save_encrypted_settings()
	)
	grid.add_child(_settings_music_slider)

	var s_lbl := Label.new()
	s_lbl.text = "Soundeffekt-Lautstärke:"
	grid.add_child(s_lbl)
	_settings_sfx_slider = HSlider.new()
	_settings_sfx_slider.min_value = 0.0
	_settings_sfx_slider.max_value = 1.0
	_settings_sfx_slider.step = 0.05
	_settings_sfx_slider.value = audio_mgr.sfx_volume_linear
	_settings_sfx_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_sfx_slider.value_changed.connect(func(v: float) -> void:
		audio_mgr.set_sfx_volume_linear(v)
		_save_encrypted_settings()
	)
	grid.add_child(_settings_sfx_slider)

	var t_lbl := Label.new()
	t_lbl.text = "Grafik-Paket:"
	grid.add_child(t_lbl)
	_settings_theme_opt = OptionButton.new()
	_settings_theme_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for tkey in theme_loader.available_themes():
		match tkey:
			ThemeLoader.THEME_ORIGINAL: _settings_theme_opt.add_item("Original AoE (1997)")
			ThemeLoader.THEME_0AD: _settings_theme_opt.add_item("0 A.D. Ancient")
			ThemeLoader.THEME_HQ: _settings_theme_opt.add_item("Enhanced HQ (Nano Banana)")
			_: _settings_theme_opt.add_item("Classic Pixel")
	_settings_theme_opt.item_selected.connect(func(idx: int) -> void:
		var list := theme_loader.available_themes()
		if idx >= 0 and idx < list.size():
			theme_loader.set_theme(list[idx])
			_sync_theme_everywhere()
			_save_encrypted_settings()
			audio_mgr.play_sfx("UnitSelect")
	)
	grid.add_child(_settings_theme_opt)

	var sfx_lbl := Label.new()
	sfx_lbl.text = "SFX-Stil:"
	grid.add_child(sfx_lbl)
	_settings_sfx_opt = OptionButton.new()
	_settings_sfx_opt.add_item("Original 1997")
	_settings_sfx_opt.add_item("Modern / 0 A.D.")
	_settings_sfx_opt.item_selected.connect(func(idx: int) -> void:
		audio_mgr.set_sfx_theme(ThemeLoader.THEME_ORIGINAL if idx == 0 else ThemeLoader.THEME_0AD)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	grid.add_child(_settings_sfx_opt)

	var mus_lbl := Label.new()
	mus_lbl.text = "Musik-Stil:"
	grid.add_child(mus_lbl)
	_settings_music_opt = OptionButton.new()
	_settings_music_opt.add_item("Original 1997")
	_settings_music_opt.add_item("Modern / 0 A.D.")
	_settings_music_opt.item_selected.connect(func(idx: int) -> void:
		audio_mgr.set_music_theme(ThemeLoader.THEME_ORIGINAL if idx == 0 else ThemeLoader.THEME_0AD)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	grid.add_child(_settings_music_opt)

	var hud_lbl := Label.new()
	hud_lbl.text = "HUD-Stil:"
	grid.add_child(hud_lbl)
	_settings_hud_opt = OptionButton.new()
	_settings_hud_opt.add_item("Auto (passend zum Theme)")
	_settings_hud_opt.add_item("Original Sandstein (1997)")
	_settings_hud_opt.add_item("Modern Dunkel")
	_settings_hud_opt.item_selected.connect(func(idx: int) -> void:
		theme_loader.hud_style = "auto" if idx == 0 else ("original_1997" if idx == 1 else "modern_dark")
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	grid.add_child(_settings_hud_opt)

	var trk_row := HBoxContainer.new()
	trk_row.add_theme_constant_override("separation", 6)
	vbox.add_child(trk_row)
	_settings_track_lbl = Label.new()
	_settings_track_lbl.text = "♪ -"
	_settings_track_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_track_lbl.add_theme_font_size_override("font_size", 12)
	_settings_track_lbl.add_theme_color_override("font_color", Color(0.86, 0.82, 0.68))
	trk_row.add_child(_settings_track_lbl)
	var prev_b := Button.new()
	prev_b.text = "⏮"
	prev_b.pressed.connect(func() -> void:
		audio_mgr.prev_music_track()
		_refresh_track_labels()
	)
	trk_row.add_child(prev_b)
	var play_b := Button.new()
	play_b.text = "⏯"
	play_b.pressed.connect(_on_music_pressed)
	trk_row.add_child(play_b)
	var next_b := Button.new()
	next_b.text = "⏭ Nächster Titel"
	next_b.pressed.connect(func() -> void:
		audio_mgr.next_music_track()
		_refresh_track_labels()
	)
	trk_row.add_child(next_b)

	_settings_autofarm_chk = CheckButton.new()
	_settings_autofarm_chk.text = "Weizenfelder automatisch neu aussäen (Auto-Farm QoL)"
	_settings_autofarm_chk.button_pressed = true
	_settings_autofarm_chk.toggled.connect(func(on: bool) -> void:
		if bridge.has_active_world():
			bridge.issue_set_auto_reseed_farms(on)
	)
	vbox.add_child(_settings_autofarm_chk)

	_settings_debug_chk = CheckButton.new()
	_settings_debug_chk.text = "Performance- & Debug-Insights anzeigen [F11]"
	_settings_debug_chk.button_pressed = _debug_overlay_visible
	_settings_debug_chk.toggled.connect(func(on: bool) -> void:
		_set_debug_overlay(on)
		_save_encrypted_settings()
	)
	vbox.add_child(_settings_debug_chk)

	var byoa_lbl := Label.new()
	byoa_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	byoa_lbl.add_theme_font_size_override("font_size", 11)
	if theme_loader.has_original_assets:
		byoa_lbl.text = "Original-1997-Assets: %s" % theme_loader.original_assets_source_label()
		byoa_lbl.add_theme_color_override("font_color", Color(0.65, 0.90, 0.65))
	else:
		byoa_lbl.text = "Original-1997-Assets nicht gefunden. Lege 'original_assets/' neben die App."
		byoa_lbl.add_theme_color_override("font_color", Color(0.88, 0.80, 0.56))
	vbox.add_child(byoa_lbl)

	_settings_ingame_box = VBoxContainer.new()
	_settings_ingame_box.add_theme_constant_override("separation", 6)
	vbox.add_child(_settings_ingame_box)

	# Singleplayer in-game actions
	_settings_sp_box = HBoxContainer.new()
	_settings_sp_box.add_theme_constant_override("separation", 6)
	_settings_ingame_box.add_child(_settings_sp_box)
	var sp_save_b := Button.new()
	sp_save_b.text = "Speichern"
	sp_save_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_save_b.pressed.connect(func() -> void: _open_save_load_panel(true))
	_settings_sp_box.add_child(sp_save_b)
	var sp_load_b := Button.new()
	sp_load_b.text = "Laden"
	sp_load_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_load_b.pressed.connect(func() -> void: _open_save_load_panel(false))
	_settings_sp_box.add_child(sp_load_b)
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
	sp_res_b.pressed.connect(func() -> void:
		_settings_panel.visible = false
		if bridge.has_active_world():
			bridge.issue_resign()
			bridge.step_local_sandbox()
			_fetch_snapshot()
			_summary_shown_for_match = true
			_open_summary_panel()
	)
	_settings_sp_box.add_child(sp_res_b)
	var sp_menu_b := Button.new()
	sp_menu_b.text = "Hauptmenü"
	sp_menu_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_menu_b.pressed.connect(func() -> void:
		_close_all_modals()
		_set_app_screen(AppScreen.MAIN_MENU)
	)
	_settings_sp_box.add_child(sp_menu_b)

	# Multiplayer in-game actions
	_settings_mp_box = HBoxContainer.new()
	_settings_mp_box.add_theme_constant_override("separation", 6)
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
	mp_res_b.text = "Aufgeben & Statistik"
	mp_res_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_res_b.pressed.connect(func() -> void:
		_settings_panel.visible = false
		if bridge.has_active_world():
			bridge.issue_resign()
			_summary_shown_for_match = true
			_open_summary_panel()
	)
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

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 8)
	vbox.add_child(bottom_row)

	if _has_intro_video():
		var intro_btn := Button.new()
		intro_btn.text = "Intro abspielen"
		intro_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		intro_btn.pressed.connect(func() -> void: _enter_intro_video(true))
		bottom_row.add_child(intro_btn)

	var close := Button.new()
	close.text = "Schließen"
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(func() -> void:
		_settings_panel.visible = false
		_sync_modal_backdrop()
	)
	bottom_row.add_child(close)

	_sync_theme_everywhere()


func _on_settings_pressed() -> void:
	if _settings_panel == null:
		return
	var opening := not _settings_panel.visible
	_close_all_modals()
	if _settings_ingame_box != null:
		var in_game := (_app_screen == AppScreen.IN_GAME)
		_settings_ingame_box.visible = in_game
		if _settings_sp_box != null:
			_settings_sp_box.visible = in_game and not bridge.is_multiplayer_active()
		if _settings_mp_box != null:
			_settings_mp_box.visible = in_game and bridge.is_multiplayer_active()
	_refresh_track_labels()
	_settings_panel.visible = opening
	_sync_modal_backdrop()


func _on_autofarm_toggled() -> void:
	var me := _local_player_dict()
	var cur := bool(me.get("auto_reseed_farms", true))
	bridge.issue_set_auto_reseed_farms(not cur)
	audio_mgr.play_sfx("UnitSelect")


# ---------------------------------------------------------------------------
# Modern Post-Game Statistics & Cheat Audit Log Screen
# ---------------------------------------------------------------------------

func _build_summary_panel() -> void:
	_summary_panel = _make_modal_panel(500.0, 315.0)

	_summary_bg = TextureRect.new()
	_summary_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_summary_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_summary_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_summary_bg.modulate = Color(1.0, 1.0, 1.0, 0.18)
	_summary_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary_panel.add_child(_summary_bg)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_summary_panel.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	m.add_child(vbox)

	_summary_header_lbl = Label.new()
	_summary_header_lbl.text = "GEFECHTS-ZUSAMMENFASSUNG"
	_summary_header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_header_lbl.add_theme_font_size_override("font_size", 24)
	_summary_header_lbl.add_theme_color_override("font_color", Color(0.98, 0.85, 0.44))
	vbox.add_child(_summary_header_lbl)

	_summary_sub_lbl = Label.new()
	_summary_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_sub_lbl.add_theme_color_override("font_color", Color(0.86, 0.82, 0.72))
	vbox.add_child(_summary_sub_lbl)

	_summary_tabs = TabContainer.new()
	_summary_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_summary_tabs)

	# Tab 1: Verlaufskurven (Original AoE 1 Timeline Chart!)
	var chart_tab := VBoxContainer.new()
	chart_tab.name = "Verlaufskurven"
	chart_tab.add_theme_constant_override("separation", 6)
	_summary_tabs.add_child(chart_tab)

	var m_row := HBoxContainer.new()
	m_row.add_theme_constant_override("separation", 8)
	chart_tab.add_child(m_row)
	var mlbl := Label.new()
	mlbl.text = "Kennzahl:"
	m_row.add_child(mlbl)
	_summary_metric_opt = OptionButton.new()
	for md in ["Gesamtpunkte", "Wirtschaft", "Militär", "Technologie", "Bevölkerung", "Rohstoffe gesamt"]:
		_summary_metric_opt.add_item(md)
	_summary_metric_opt.item_selected.connect(func(_i: int) -> void: _update_summary_chart())
	m_row.add_child(_summary_metric_opt)

	_summary_chart = StatsChartScript.new()
	_summary_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary_chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_chart.custom_minimum_size = Vector2(0, 260)
	chart_tab.add_child(_summary_chart)

	# Tab 2: Detaillierte Tabelle
	var table_tab := VBoxContainer.new()
	table_tab.name = "Detaillierte Tabelle"
	_summary_tabs.add_child(table_tab)
	_summary_stats_rtl = RichTextLabel.new()
	_summary_stats_rtl.bbcode_enabled = true
	_summary_stats_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	table_tab.add_child(_summary_stats_rtl)

	# Tab 3: Cheat-Protokoll
	var cheat_tab := VBoxContainer.new()
	cheat_tab.name = "Cheat-Protokoll"
	_summary_tabs.add_child(cheat_tab)
	_summary_cheats_rtl = RichTextLabel.new()
	_summary_cheats_rtl.bbcode_enabled = true
	_summary_cheats_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cheat_tab.add_child(_summary_cheats_rtl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var sum_btn_style := _make_card_style(Color(0.20, 0.16, 0.10, 0.96), Color(0.84, 0.68, 0.34, 0.95), 1, 6)

	_summary_return_lobby_btn = Button.new()
	_summary_return_lobby_btn.text = "↩ Zurück in die Lobby"
	_summary_return_lobby_btn.custom_minimum_size = Vector2(0, 38)
	_summary_return_lobby_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_return_lobby_btn.add_theme_stylebox_override("normal", _make_card_style(Color(0.14, 0.34, 0.18, 0.96), Color(0.46, 0.95, 0.52, 1.0), 2, 6))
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
	_summary_rematch_btn.custom_minimum_size = Vector2(0, 38)
	_summary_rematch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_rematch_btn.add_theme_stylebox_override("normal", sum_btn_style)
	_summary_rematch_btn.pressed.connect(func() -> void:
		_summary_panel.visible = false
		_setup_panel.visible = true
		_sync_modal_backdrop()
	)
	btn_row.add_child(_summary_rematch_btn)

	var main_menu_btn := Button.new()
	main_menu_btn.text = "Hauptmenü"
	main_menu_btn.custom_minimum_size = Vector2(0, 38)
	main_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_menu_btn.add_theme_stylebox_override("normal", sum_btn_style)
	main_menu_btn.pressed.connect(func() -> void:
		_close_all_modals()
		_set_app_screen(AppScreen.MAIN_MENU)
	)
	btn_row.add_child(main_menu_btn)

	var view_map_btn := Button.new()
	view_map_btn.text = "Karte ansehen"
	view_map_btn.custom_minimum_size = Vector2(0, 38)
	view_map_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_map_btn.add_theme_stylebox_override("normal", sum_btn_style)
	view_map_btn.pressed.connect(func() -> void:
		_summary_panel.visible = false
		_sync_modal_backdrop()
	)
	btn_row.add_child(view_map_btn)


func _open_summary_panel() -> void:
	if _summary_panel == null:
		return
	_close_all_modals()
	_refresh_summary_panel()
	var is_mp := bridge.is_multiplayer_active()
	if _summary_return_lobby_btn != null:
		_summary_return_lobby_btn.visible = is_mp
	if _summary_rematch_btn != null:
		_summary_rematch_btn.visible = not is_mp
	_summary_panel.visible = true
	_sync_modal_backdrop()


func _update_summary_chart() -> void:
	if _summary_chart == null or _summary_metric_opt == null:
		return
	const METRICS := ["score", "economy_score", "military_score", "tech_score", "population", "resources_total"]
	var m_idx := clampi(_summary_metric_opt.selected, 0, METRICS.size() - 1)
	_summary_chart.set_data(_cached_summary.get("timeline", []), _cached_summary.get("players", []), METRICS[m_idx])


func _age_index_label(idx: int) -> String:
	match idx:
		0: return "Steinzeit"
		1: return "Werkzeugzeit"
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
	if summary.is_empty():
		_summary_header_lbl.text = "GEFECHTS-STATISTIK"
		_summary_sub_lbl.text = "Keine laufende Partie vorhanden."
		_summary_stats_rtl.text = ""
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
		_summary_header_lbl.add_theme_color_override("font_color", Color(0.45, 0.98, 0.55) if local_won else Color(1.0, 0.45, 0.38))
	elif local_defeated:
		_summary_header_lbl.text = "AUFGEGEBEN — GEFECHTS-ZUSAMMENFASSUNG"
		_summary_header_lbl.add_theme_color_override("font_color", Color(1.0, 0.52, 0.38))
	else:
		_summary_header_lbl.text = "ZWISCHENSTAND & GEFECHTS-STATISTIK"
		_summary_header_lbl.add_theme_color_override("font_color", Color(0.98, 0.85, 0.44))

	_summary_sub_lbl.text = "Spieldauer: %02d:%02d   |   Spieler: %d   |   Cheats: %d" % [mm, ss, players.size(), cheats.size()]
	_update_summary_chart()

	var max_score := 1
	for p in players:
		max_score = maxi(max_score, int(p.get("score", 0)))

	var lines: Array[String] = []
	for p in players:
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
		var techs := int(p.get("techs_researched", 0))
		var p_vil := int(p.get("peak_villagers", 0))
		var p_arm := int(p.get("peak_army", 0))
		var trib := int(p.get("tribute_sent", 0))
		var ch := int(p.get("cheats_count", 0))
		var fg := int(p.get("food_gathered", 0))
		var wg := int(p.get("wood_gathered", 0))
		var gg := int(p.get("gold_gathered", 0))
		var sg := int(p.get("stone_gathered", 0))
		var total_res := int(p.get("resources_gathered", fg + wg + gg + sg))

		var bar_len := clampi(int(round(float(score) / float(max_score) * 16.0)), 1, 16)
		var bar := "█".repeat(bar_len) + "░".repeat(16 - bar_len)
		var crown := "[color=#ffd95c]★[/color] " if won else "   "
		var cheat_badge := ("[color=#ffb84d]⚠ %d Cheat(s)[/color]" % ch) if ch > 0 else "[color=#66ee88]✓ Fair-Play[/color]"

		lines.append("%s[b]%s[/b] (%s | %s) — [color=#8fd3ff]%s[/color] [b]%d Pkt[/b] | %s" % [crown, uname, civ, age_txt, bar, score, cheat_badge])
		lines.append("      Punkte: Wirtsch. %d · Militär %d · Tech %d · Rel. %d  |  Zeitalter: W %s / B %s / E %s" % [
			ec_s, mil_s, tch_s, rel_s,
			_fmt_opt_time(p.get("tool_age_secs")),
			_fmt_opt_time(p.get("bronze_age_secs")),
			_fmt_opt_time(p.get("iron_age_secs")),
		])
		lines.append("      Rohstoffe: %d (N:%d H:%d G:%d S:%d) | K/D: %d/%d | Bekehrt: %d | Max Bew./Armee: %d/%d | Geb.: %d/%d | Techs: %d | Tribut: %d" % [
			total_res, fg, wg, gg, sg, kills, losses, conv, p_vil, p_arm, b_built, b_razed, techs, trib
		])
	_summary_stats_rtl.text = "\n".join(lines)

	if cheats.is_empty():
		_summary_cheats_rtl.text = "[color=#66ee88][b]✓ Ehrenhaftes Gefecht — Es wurden keine Cheats eingesetzt![/b][/color]"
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
			var cat_col := "#ffbe55" if cat.contains("Original") else "#78d8ff"
			clines.append("[color=#b5ad9c][%02d:%02d][/color]  [b]%s[/b]  [color=%s][%s][/color]  [b][color=#ffe066]%s[/color][/b]  →  %s" % [
				cmm, css, pname, cat_col, cat, code, eff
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
	_theme_quick_panel.offset_left = -330.0
	_theme_quick_panel.offset_right = -12.0
	_theme_quick_panel.offset_top = 42.0
	_theme_quick_panel.offset_bottom = 264.0
	_theme_quick_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.055, 0.96), Color(0.84, 0.68, 0.34, 0.98), 2, 8))
	canvas_layer.add_child(_theme_quick_panel)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 10)
	_theme_quick_panel.add_child(m)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)

	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 5)
	v.add_child(g)

	var lg := Label.new(); lg.text = "Grafik:"; g.add_child(lg)
	_theme_quick_gfx_opt = OptionButton.new()
	_theme_quick_gfx_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for tkey in theme_loader.available_themes():
		match tkey:
			ThemeLoader.THEME_ORIGINAL: _theme_quick_gfx_opt.add_item("Original 1997")
			ThemeLoader.THEME_0AD: _theme_quick_gfx_opt.add_item("0 A.D. Ancient")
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
	_theme_quick_sfx_opt.add_item("Original 1997")
	_theme_quick_sfx_opt.add_item("Modern / 0 A.D.")
	_theme_quick_sfx_opt.item_selected.connect(func(idx: int) -> void:
		audio_mgr.set_sfx_theme(ThemeLoader.THEME_ORIGINAL if idx == 0 else ThemeLoader.THEME_0AD)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	g.add_child(_theme_quick_sfx_opt)

	var lm := Label.new(); lm.text = "Musik:"; g.add_child(lm)
	_theme_quick_music_opt = OptionButton.new()
	_theme_quick_music_opt.add_item("Original 1997")
	_theme_quick_music_opt.add_item("Modern / 0 A.D.")
	_theme_quick_music_opt.item_selected.connect(func(idx: int) -> void:
		audio_mgr.set_music_theme(ThemeLoader.THEME_ORIGINAL if idx == 0 else ThemeLoader.THEME_0AD)
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	g.add_child(_theme_quick_music_opt)

	var lh := Label.new(); lh.text = "HUD:"; g.add_child(lh)
	_theme_quick_hud_opt = OptionButton.new()
	_theme_quick_hud_opt.add_item("Auto")
	_theme_quick_hud_opt.add_item("Sandstein (1997)")
	_theme_quick_hud_opt.add_item("Modern Dunkel")
	_theme_quick_hud_opt.item_selected.connect(func(idx: int) -> void:
		theme_loader.hud_style = "auto" if idx == 0 else ("original_1997" if idx == 1 else "modern_dark")
		_sync_theme_everywhere()
		_save_encrypted_settings()
	)
	g.add_child(_theme_quick_hud_opt)

	_theme_quick_track_lbl = Label.new()
	_theme_quick_track_lbl.text = "♪ -"
	_theme_quick_track_lbl.add_theme_font_size_override("font_size", 11)
	_theme_quick_track_lbl.add_theme_color_override("font_color", Color(0.88, 0.84, 0.70))
	v.add_child(_theme_quick_track_lbl)

	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 6)
	v.add_child(tr)
	var b_prev := Button.new(); b_prev.text = "⏮"; b_prev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_prev.pressed.connect(func() -> void: audio_mgr.prev_music_track(); _refresh_track_labels())
	tr.add_child(b_prev)
	var b_play := Button.new(); b_play.text = "⏯"; b_play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_play.pressed.connect(_on_music_pressed)
	tr.add_child(b_play)
	var b_next := Button.new(); b_next.text = "⏭ Titel"; b_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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


func _show_toast(msg: String) -> void:
	if _is_touch_ui:
		_show_touch_toast(msg)
		return
	if _desktop_toast_panel == null or _desktop_toast_lbl == null:
		return
	_desktop_toast_lbl.text = msg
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
	t.add_theme_font_size_override("font_size", 17)
	t.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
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
	row.add_child(save_b)

	var load_b := Button.new()
	load_b.text = "Laden"
	load_b.pressed.connect(func() -> void:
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
	row.add_child(load_b)

	_save_status_lbl = Label.new()
	_save_status_lbl.add_theme_font_size_override("font_size", 12)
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
	if save_mode:
		_save_name_input.text = "aoe_%s" % Time.get_date_string_from_system()
		_save_status_lbl.text = "Aktuelles Gefecht speichern."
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
	t.add_theme_font_size_override("font_size", 20)
	t.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
	v.add_child(t)

	_history_offline_lbl = Label.new()
	_history_offline_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_history_offline_lbl.add_theme_color_override("font_color", Color(0.75, 0.90, 0.72))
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
	t.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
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
	_pwd_status_lbl.add_theme_font_size_override("font_size", 12)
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
		"hud_style": theme_loader.hud_style,
		"music_vol": audio_mgr.music_volume_linear,
		"sfx_vol": audio_mgr.sfx_volume_linear,
		"debug_overlay": _debug_overlay_visible,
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
