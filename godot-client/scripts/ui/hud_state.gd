extends RefCounted

## Shared HUD, input and chat state. Contains no controller references.

var bot_left_orig_wrap: PanelContainer
var bot_mid_margin: MarginContainer
var bot_mid_orig_bg: Control
var debug_overlay_visible: bool = false
var minimap_orig_frame: Control
var orig_bot_right_tex: ImageTexture
var pause_overlay_panel: PanelContainer
var res_icon_rects: Dictionary = {}  # key -> TextureRect
var res_val_labels: Dictionary = {}  # "wood","food","gold","stone","pop","age","clock" -> Label
var sel_hp_lbl: Label
var sel_portrait: TextureRect
var sel_title_lbl: Label
var settings_btn: Button
var theme_drop_btn: Button
var theme_quick_gfx_opt: OptionButton
var theme_quick_hud_opt: OptionButton
var theme_quick_music_opt: OptionButton
var theme_quick_panel: PanelContainer
var theme_quick_play_btn: Button
var theme_quick_sfx_opt: OptionButton
var theme_quick_track_lbl: Label
var top_btn_bar: HBoxContainer
var light_hud_surface := false

var mobile_base_btn: Button
var mobile_chat_btn: Button
var mobile_menu_btn: Button
var mobile_music_btn: Button
var mobile_theme_btn: Button
var safe_inset_left: float = 0.0
var safe_inset_right: float = 0.0
var safe_inset_top: float = 0.0
var safe_inset_bottom: float = 0.0
var toast_hide_at_ms: int = 0
var touch_attack_btn: Button
var touch_confirm_bar: PanelContainer
var touch_deselect_btn: Button
var touch_toast_panel: PanelContainer

var command_mode: String = ""  # "", "attack_move", "patrol", "unload", "rally", "flare"
var delete_confirm_until_ms: int = 0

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
var chat_bar_panel: PanelContainer
var chat_cmds_btn: Button
var chat_cmds_panel: PanelContainer
var chat_feed_lbl: RichTextLabel
var chat_feed_panel: PanelContainer
var chat_last_msg_ms: int = 0


func is_chat_bar_open() -> bool:
	return chat_bar_panel != null and chat_bar_panel.visible
