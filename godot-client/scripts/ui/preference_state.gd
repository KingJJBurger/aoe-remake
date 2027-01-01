extends RefCounted

## Shared settings, update and theme state. Contains no controller references.

const HUD_ZOOM_MAX := 2.00
const HUD_ZOOM_MIN := 0.60
var colorblind_mode: bool = false
var language: String = "de"
var keybindings: Dictionary = {}
var rebinding_action: String = ""
var resign_confirm_panel: PanelContainer
var settings_autofarm_btn: Button
var settings_autofarm_on: bool = true
var settings_byoa_lbl: Label
var settings_chunk_budget_slider: Control
var settings_colorblind_btn: Button
var settings_debug_btn: Button
var settings_edge_scroll_slider: Control
var settings_wasd_scroll_slider: Control
var settings_hud_opt: OptionButton
var settings_hud_zoom_slider: Control
var settings_language_opt: OptionButton
var settings_music_opt: OptionButton
var settings_music_slider: Control
var settings_panel: PanelContainer
var settings_pl_0ad_btn: Button
var settings_pl_1997_btn: Button
var settings_pl_pixel_btn: Button
var settings_pl_shuffle_btn: Button
var settings_play_btn: Button
var settings_sfx_opt: OptionButton
var settings_sfx_slider: Control
var settings_tabs: TabContainer
var settings_theme_opt: OptionButton
var settings_track_lbl: Label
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

const GITHUB_REPO := "KingJJBurger/aoe-remake"
var last_release_markdown: String = ""
var latest_release_url: String = ""
var update_check_btn: Button
var update_dl_btn: Button
var update_notes_rtl: RichTextLabel
var update_progress: ProgressBar
var update_status_lbl: Label

var last_built_theme_zoom: float = -1.0


func get_keybind(action: String) -> int:
	return int(keybindings.get(action, DEFAULT_KEYBINDINGS.get(action, 0)))
