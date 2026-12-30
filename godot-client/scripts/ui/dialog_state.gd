extends RefCounted

## Shared dialog, lobby and postgame state. Contains no controller references.

var assets_import_cancel: bool = false
var assets_import_panel: PanelContainer
var assets_import_prog_panel: PanelContainer
var assets_import_thread: Thread
var assets_stage_dst: FileAccess
var assets_stage_src: FileAccess

var pwd_forced: bool = false
var pwd_panel: PanelContainer
var pwd_status_lbl: Label

var save_panel: PanelContainer

var history_chart: Control
var history_panel: PanelContainer

var cheat_panel: PanelContainer

var diplo_panel: PanelContainer

var tech_panel: PanelContainer
var tech_title_lbl: Label

var postgame_bar: PanelContainer
var replay_bar_panel: PanelContainer
var replay_paused: bool = false
var summary_bg: TextureRect
var summary_chart: Control
var summary_header_lbl: Label
var summary_panel: PanelContainer
var summary_shown_for_match: bool = false
var summary_sub_lbl: Label

var mp_connected: bool = false
var mp_in_lobby: bool = false
var mp_local_user_id: int = -1
var mp_room_title_lbl: Label
var mp_slots_frame: PanelContainer
var mp_title_lbl: Label

var scenario_editor: Control
var setup_panel: PanelContainer

var loading_layer: Control
var menu_badge_lbl: Label
var menu_bot_left: HBoxContainer
var menu_corner_top_right: HBoxContainer
var menu_intro_btn: Button
var menu_layer: Control
var menu_theme_btn: Button
var menu_update_btn: Button

var offline_profile: Dictionary = {}
