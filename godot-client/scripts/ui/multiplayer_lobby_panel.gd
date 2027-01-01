extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")
const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")

var ui: UiContext
var session: GameSession
var views: SceneViews
var navigation: UiNavigation
var ui_theme_provider: UiThemeProviderScript:
	get: return views.ui_theme_provider


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews, p_navigation: UiNavigation) -> void:
	ui = p_ui
	session = p_session
	views = p_views
	navigation = p_navigation


var _mp_room_ror_enabled: bool = true
var _known_lobbies: Array = []
var _mp_local_username: String = ""
var _mp_local_stats: String = ""
var _mp_connected_url: String = ""
var _mp_pending_auth: String = ""  # "", "login", "register"
var _mp_lobby_host_id: int = -1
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
var _mp_room_info_lbl: Label
var _mp_room_slots_box: VBoxContainer
var _mp_room_civ_opt: OptionButton
var _mp_room_color_opt: OptionButton
var _mp_room_team_opt: OptionButton
var _mp_room_ready_btn: Button
var _mp_room_start_btn: Button
var _mp_room_hint_lbl: Label
var _mp_syncing_slot_ui: bool = false
var _mp_remember_chk: Button
var _mp_bot_bar: HBoxContainer
var _mp_bot_diff_opt: OptionButton
var _mp_bot_civ_opt: OptionButton
var _mp_bot_team_opt: OptionButton
var _mp_must_change_pwd: bool = false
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
var _mp_create_seed_input: LineEdit
func _load_mp_prefs() -> Dictionary:
	if FileAccess.file_exists(GameSession.CREDS_ENC_PATH):
		var f := FileAccess.open_encrypted_with_pass(GameSession.CREDS_ENC_PATH, FileAccess.READ, GameSession.ENC_KEY)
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
		"server_url": views.server_input.text.strip_edges(),
		"username": views.user_input.text.strip_edges(),
		"password": views.pass_input.text if remember else "",
		"remember": remember,
	}
	var f := FileAccess.open_encrypted_with_pass(GameSession.CREDS_ENC_PATH, FileAccess.WRITE, GameSession.ENC_KEY)
	if f != null:
		f.store_string(JSON.stringify(data))


func _build_multiplayer_panel() -> void:
	var prefs := _load_mp_prefs()
	var default_url := str(prefs.get("server_url", views.server_input.text if views.server_input != null else "ws://192.168.178.11:7777/ws"))
	if default_url.is_empty():
		default_url = "ws://192.168.178.11:7777/ws"
	var default_user := str(prefs.get("username", ""))

	# Replace legacy bare scene children with our clean 3-step Multiplayer UI
	for ch in views.mp_panel.get_children():
		views.mp_panel.remove_child(ch)
		ch.queue_free()

	views.mp_panel.anchor_left = 0.5
	views.mp_panel.anchor_top = 0.5
	views.mp_panel.anchor_right = 0.5
	views.mp_panel.anchor_bottom = 0.5
	views.mp_panel.offset_left = -335.0
	views.mp_panel.offset_top = -275.0
	views.mp_panel.offset_right = 335.0
	views.mp_panel.offset_bottom = 275.0
	views.mp_panel.add_theme_stylebox_override("panel", UiFormat.make_card_style(Color(0.09, 0.08, 0.07, 0.97), Color(0.86, 0.70, 0.34, 1.0), 2, 10))

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 14)
	m.add_theme_constant_override("margin_bottom", 14)
	views.mp_panel.add_child(m)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	m.add_child(root)

	# Header Row: Title + Live Status Pill
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	root.add_child(hdr)

	var title := Label.new()
	L10n.bind_text(title, "mp.title")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", int(round(20.0 * session.hud_zoom)))
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	ui.dialogs.mp_title_lbl = title
	hdr.add_child(title)

	_mp_pill_lbl = Label.new()
	_mp_pill_lbl.text = L10n.t("mp.pill_offline")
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
	L10n.bind_text(step1_hdr, "mp.step1")
	ui_theme_provider.bind_label(step1_hdr, UiThemeProviderScript.ROLE_TEXT_SUBHEADING)
	_mp_auth_view.add_child(step1_hdr)

	var auth_grid := GridContainer.new()
	auth_grid.columns = 2
	auth_grid.add_theme_constant_override("h_separation", 12)
	auth_grid.add_theme_constant_override("v_separation", 8)
	_mp_auth_view.add_child(auth_grid)

	var lbl_srv := Label.new()
	L10n.bind_text(lbl_srv, "mp.srv_addr")
	auth_grid.add_child(lbl_srv)
	views.server_input = LineEdit.new()
	views.server_input.text = default_url
	views.server_input.placeholder_text = "ws://<server-ip>:7777/ws"
	views.server_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_grid.add_child(views.server_input)

	var lbl_usr := Label.new()
	L10n.bind_text(lbl_usr, "mp.username")
	auth_grid.add_child(lbl_usr)
	views.user_input = LineEdit.new()
	views.user_input.text = default_user
	L10n.bind_placeholder(views.user_input, "mp.username_ph")
	views.user_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_grid.add_child(views.user_input)

	var lbl_pwd := Label.new()
	L10n.bind_text(lbl_pwd, "mp.password")
	auth_grid.add_child(lbl_pwd)
	views.pass_input = LineEdit.new()
	L10n.bind_placeholder(views.pass_input, "mp.password_ph")
	views.pass_input.text = str(prefs.get("password", ""))
	views.pass_input.secret = true
	views.pass_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	views.pass_input.text_submitted.connect(func(_t: String) -> void: _on_login_pressed())
	auth_grid.add_child(views.pass_input)

	_mp_remember_chk = UiThemeManagerScript.create_toggle_button(
		L10n.t("mp.remember"),
		bool(prefs.get("remember", true)),
		Callable(),
		L10n.t("mp.remember_tip")
	)
	L10n.bind_toggle(_mp_remember_chk, "mp.remember")
	L10n.bind_tooltip(_mp_remember_chk, "mp.remember_tip")
	_mp_auth_view.add_child(_mp_remember_chk)

	var auth_btns := HBoxContainer.new()
	auth_btns.add_theme_constant_override("separation", 10)
	_mp_auth_view.add_child(auth_btns)

	var login_btn := Button.new()
	L10n.bind_text(login_btn, "mp.login_btn")
	login_btn.custom_minimum_size = Vector2(0, 40)
	login_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	login_btn.pressed.connect(_on_login_pressed)
	auth_btns.add_child(login_btn)

	var reg_btn := Button.new()
	L10n.bind_text(reg_btn, "mp.reg_btn")
	reg_btn.custom_minimum_size = Vector2(0, 40)
	reg_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reg_btn.pressed.connect(_on_register_pressed)
	auth_btns.add_child(reg_btn)

	var auth_tip := Label.new()
	L10n.bind_text(auth_tip, "mp.auth_tip")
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
	L10n.bind_text(hist_btn, "mp.hist_btn")
	hist_btn.pressed.connect(func() -> void: ui.events.open_history_panel_requested.emit())
	acct_row.add_child(hist_btn)

	var pwd_btn := Button.new()
	L10n.bind_text(pwd_btn, "mp.pwd_btn")
	pwd_btn.pressed.connect(func() -> void: ui.events.open_password_panel_requested.emit(false))
	acct_row.add_child(pwd_btn)

	var logout_btn := Button.new()
	L10n.bind_text(logout_btn, "mp.logout_btn")
	logout_btn.pressed.connect(_on_mp_disconnect_pressed)
	acct_row.add_child(logout_btn)

	var list_hdr := HBoxContainer.new()
	_mp_browser_view.add_child(list_hdr)

	var list_lbl := Label.new()
	L10n.bind_text(list_lbl, "mp.open_lobbies")
	list_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui_theme_provider.bind_label(list_lbl, UiThemeProviderScript.ROLE_TEXT_SUBHEADING)
	list_hdr.add_child(list_lbl)

	views.lobby_list = ItemList.new()
	views.lobby_list.custom_minimum_size = Vector2(0, 115)
	views.lobby_list.item_activated.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _known_lobbies.size():
			_join_lobby_by_index(idx)
	)
	_mp_browser_view.add_child(views.lobby_list)

	_mp_empty_lobbies_lbl = Label.new()
	L10n.bind_text(_mp_empty_lobbies_lbl, "mp.no_lobbies")
	_mp_empty_lobbies_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(_mp_empty_lobbies_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	_mp_browser_view.add_child(_mp_empty_lobbies_lbl)

	_mp_join_btn = Button.new()
	L10n.bind_text(_mp_join_btn, "mp.join_btn")
	_mp_join_btn.custom_minimum_size = Vector2(0, 38)
	_mp_join_btn.pressed.connect(_on_join_lobby_pressed)
	_mp_browser_view.add_child(_mp_join_btn)

	_mp_browser_view.add_child(HSeparator.new())

	var cr_lbl := Label.new()
	L10n.bind_text(cr_lbl, "mp.create_hdr")
	ui_theme_provider.bind_label(cr_lbl, UiThemeProviderScript.ROLE_TEXT_SUBHEADING)
	_mp_browser_view.add_child(cr_lbl)

	var cr_grid := GridContainer.new()
	cr_grid.columns = 4
	cr_grid.add_theme_constant_override("h_separation", 8)
	cr_grid.add_theme_constant_override("v_separation", 6)
	_mp_browser_view.add_child(cr_grid)

	var add_cr_lbl := func(key: String) -> void:
		var l := Label.new()
		L10n.bind_text(l, key)
		cr_grid.add_child(l)

	add_cr_lbl.call("mp.name_lbl")
	_mp_create_name_input = LineEdit.new()
	L10n.bind_placeholder(_mp_create_name_input, "mp.name_ph")
	_mp_create_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_name_input)

	add_cr_lbl.call("mp.slots_lbl")
	_mp_create_players_opt = OptionButton.new()
	for pc in [2, 3, 4, 6, 8]:
		_mp_create_players_opt.add_item(L10n.t("common.players_n", [pc]), pc)
	_mp_create_players_opt.selected = 2  # 4 Spieler
	_mp_create_players_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_players_opt)

	add_cr_lbl.call("mp.size_lbl")
	_mp_create_size_opt = OptionButton.new()
	var mp_size_keys := ["map_size.0", "map_size.1", "map_size.2", "map_size.3", "map_size.4", "map_size.5", "map_size.6"]
	for sk in mp_size_keys:
		_mp_create_size_opt.add_item(L10n.t(sk))
	L10n.bind_option_keys(_mp_create_size_opt, mp_size_keys)
	_mp_create_size_opt.selected = 1
	_mp_create_size_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_size_opt)

	add_cr_lbl.call("mp.map_lbl")
	_mp_create_type_opt = OptionButton.new()
	var mp_type_keys := ["map_type.0", "map_type.1", "map_type.2", "map_type.3", "map_type.4", "map_type.5", "map_type.6", "map_type.7", "map_type.8"]
	for tk in mp_type_keys:
		_mp_create_type_opt.add_item(L10n.t(tk))
	L10n.bind_option_keys(_mp_create_type_opt, mp_type_keys)
	_mp_create_type_opt.selected = 1
	_mp_create_type_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_type_opt)

	add_cr_lbl.call("mp.gen_lbl")
	_mp_create_gen_opt = OptionButton.new()
	_mp_create_gen_opt.add_item(L10n.t("map_gen.0"))
	_mp_create_gen_opt.add_item(L10n.t("map_gen.1"))
	L10n.bind_option_keys(_mp_create_gen_opt, ["map_gen.0", "map_gen.1"])
	_mp_create_gen_opt.selected = 0
	_mp_create_gen_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_gen_opt)

	add_cr_lbl.call("mp.ai_diff_lbl")
	_mp_create_ai_diff_opt = OptionButton.new()
	var mp_diff_keys := ["diff.0", "diff.1", "diff.2", "diff.3", "diff.4"]
	for dk in mp_diff_keys:
		_mp_create_ai_diff_opt.add_item(L10n.t(dk))
	L10n.bind_option_keys(_mp_create_ai_diff_opt, mp_diff_keys)
	_mp_create_ai_diff_opt.selected = 1
	_mp_create_ai_diff_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_ai_diff_opt)

	add_cr_lbl.call("mp.age_lbl")
	_mp_create_age_opt = OptionButton.new()
	var mp_age_keys := ["start_age.0", "start_age.1", "start_age.2", "start_age.3", "start_age.4", "start_age.5"]
	for ak in mp_age_keys:
		_mp_create_age_opt.add_item(L10n.t(ak))
	L10n.bind_option_keys(_mp_create_age_opt, mp_age_keys)
	_mp_create_age_opt.selected = 0
	_mp_create_age_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_age_opt)

	add_cr_lbl.call("mp.res_lbl")
	_mp_create_res_opt = OptionButton.new()
	var mp_res_keys := ["start_res.0", "start_res.1", "start_res.2", "start_res.3", "start_res.4"]
	for rk in mp_res_keys:
		_mp_create_res_opt.add_item(L10n.t(rk))
	L10n.bind_option_keys(_mp_create_res_opt, mp_res_keys)
	_mp_create_res_opt.selected = 0
	_mp_create_res_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_res_opt)

	add_cr_lbl.call("mp.vic_lbl")
	_mp_create_victory_opt = OptionButton.new()
	var mp_vic_keys := ["victory.0", "victory.1", "victory.2", "victory.3"]
	for vk in mp_vic_keys:
		_mp_create_victory_opt.add_item(L10n.t(vk))
	L10n.bind_option_keys(_mp_create_victory_opt, mp_vic_keys)
	_mp_create_victory_opt.selected = 0
	_mp_create_victory_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_victory_opt)

	add_cr_lbl.call("mp.rev_lbl")
	_mp_create_reveal_opt = OptionButton.new()
	var mp_rev_keys := ["reveal.0", "reveal.1", "reveal.2"]
	for rvk in mp_rev_keys:
		_mp_create_reveal_opt.add_item(L10n.t(rvk))
	L10n.bind_option_keys(_mp_create_reveal_opt, mp_rev_keys)
	_mp_create_reveal_opt.selected = 0
	_mp_create_reveal_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_reveal_opt)

	add_cr_lbl.call("mp.spd_lbl")
	_mp_create_speed_opt = OptionButton.new()
	var mp_spd_keys := ["speed.0", "speed.1", "speed.2"]
	for spk in mp_spd_keys:
		_mp_create_speed_opt.add_item(L10n.t(spk))
	L10n.bind_option_keys(_mp_create_speed_opt, mp_spd_keys)
	_mp_create_speed_opt.selected = 1
	_mp_create_speed_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_speed_opt)

	add_cr_lbl.call("mp.pop_lbl")
	_mp_create_pop_opt = OptionButton.new()
	for pl in [25, 50, 75, 100, 150, 200]:
		_mp_create_pop_opt.add_item("%d" % pl, pl)
	_mp_create_pop_opt.selected = 2
	_mp_create_pop_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_pop_opt)

	add_cr_lbl.call("mp.seed_lbl")
	_mp_create_seed_input = LineEdit.new()
	L10n.bind_placeholder(_mp_create_seed_input, "mp.seed_ph")
	_mp_create_seed_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr_grid.add_child(_mp_create_seed_input)

	var chk_row := HBoxContainer.new()
	chk_row.add_theme_constant_override("separation", 8)
	_mp_browser_view.add_child(chk_row)

	_mp_create_fill_ai_chk = UiThemeManagerScript.create_toggle_button(L10n.t("mp.fill_ai"), false)
	L10n.bind_toggle(_mp_create_fill_ai_chk, "mp.fill_ai")
	_mp_create_fill_ai_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_fill_ai_chk)

	_mp_create_autofarm_chk = UiThemeManagerScript.create_toggle_button(L10n.t("mp.autofarm"), true)
	L10n.bind_toggle(_mp_create_autofarm_chk, "mp.autofarm")
	_mp_create_autofarm_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_autofarm_chk)

	_mp_create_cheats_chk = UiThemeManagerScript.create_toggle_button(L10n.t("mp.cheats"), true)
	L10n.bind_toggle(_mp_create_cheats_chk, "mp.cheats")
	_mp_create_cheats_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_cheats_chk)

	_mp_create_fixed_pos_chk = UiThemeManagerScript.create_toggle_button(L10n.t("mp.fixed_pos"), false)
	L10n.bind_toggle(_mp_create_fixed_pos_chk, "mp.fixed_pos")
	_mp_create_fixed_pos_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_fixed_pos_chk)

	_mp_create_full_tech_chk = UiThemeManagerScript.create_toggle_button(L10n.t("mp.all_techs"), false)
	L10n.bind_toggle(_mp_create_full_tech_chk, "mp.all_techs")
	_mp_create_full_tech_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_full_tech_chk)

	_mp_create_ror_chk = UiThemeManagerScript.create_toggle_button("RoR", true, Callable(), L10n.t("setup.ror_tip"))
	L10n.bind_tooltip(_mp_create_ror_chk, "setup.ror_tip")
	_mp_create_ror_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_ror_chk)

	_mp_create_custom_chk = UiThemeManagerScript.create_toggle_button(L10n.t("setup.custom_ext"), true, Callable(), L10n.t("setup.custom_tip"))
	L10n.bind_toggle(_mp_create_custom_chk, "setup.custom_ext")
	L10n.bind_tooltip(_mp_create_custom_chk, "setup.custom_tip")
	_mp_create_custom_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_row.add_child(_mp_create_custom_chk)

	var create_btn := Button.new()
	L10n.bind_text(create_btn, "mp.create_btn")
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

	ui.dialogs.mp_room_title_lbl = Label.new()
	L10n.bind_text(ui.dialogs.mp_room_title_lbl, "mp.room_title")
	ui.dialogs.mp_room_title_lbl.add_theme_font_size_override("font_size", int(round(18.0 * session.hud_zoom)))
	ui_theme_provider.bind_label(ui.dialogs.mp_room_title_lbl, UiThemeProviderScript.ROLE_TEXT_HEADING)
	_mp_room_view.add_child(ui.dialogs.mp_room_title_lbl)

	_mp_room_info_lbl = Label.new()
	_mp_room_info_lbl.text = ""
	_mp_room_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(_mp_room_info_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	_mp_room_view.add_child(_mp_room_info_lbl)

	ui.dialogs.mp_slots_frame = PanelContainer.new()
	_mp_room_view.add_child(ui.dialogs.mp_slots_frame)

	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 10)
	sm.add_theme_constant_override("margin_right", 10)
	sm.add_theme_constant_override("margin_top", 8)
	sm.add_theme_constant_override("margin_bottom", 8)
	ui.dialogs.mp_slots_frame.add_child(sm)

	_mp_room_slots_box = VBoxContainer.new()
	_mp_room_slots_box.add_theme_constant_override("separation", 5)
	sm.add_child(_mp_room_slots_box)

	var my_row := HBoxContainer.new()
	my_row.add_theme_constant_override("separation", 8)
	_mp_room_view.add_child(my_row)

	var my_lbl := Label.new()
	L10n.bind_text(my_lbl, "mp.your_slot")
	my_row.add_child(my_lbl)

	_mp_room_civ_opt = OptionButton.new()
	_mp_room_civ_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_populate_civ_option(_mp_room_civ_opt, true, false)
	_mp_room_civ_opt.item_selected.connect(func(_i: int) -> void: _send_my_lobby_slot_update())
	my_row.add_child(_mp_room_civ_opt)

	_mp_room_color_opt = OptionButton.new()
	var col_keys := ["color.0", "color.1", "color.2", "color.3", "color.4", "color.5", "color.6", "color.7"]
	for ck in col_keys:
		_mp_room_color_opt.add_item(L10n.t(ck))
	L10n.bind_option_keys(_mp_room_color_opt, col_keys)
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
	L10n.bind_text(bot_lbl, "mp.bot_lbl")
	_mp_bot_bar.add_child(bot_lbl)

	_mp_bot_diff_opt = OptionButton.new()
	for dk in mp_diff_keys:
		_mp_bot_diff_opt.add_item(L10n.t(dk))
	L10n.bind_option_keys(_mp_bot_diff_opt, mp_diff_keys)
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
	L10n.bind_text(add_bot_btn, "mp.add_bot")
	add_bot_btn.pressed.connect(func() -> void:
		var civ_arg := _mp_bot_civ_opt.get_selected_id() if _mp_bot_civ_opt.selected >= 0 else -1
		session.bridge.add_lobby_bot(_mp_bot_diff_opt.selected, civ_arg, _mp_bot_team_opt.selected + 1)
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
	L10n.bind_text(leave_btn, "mp.leave_lobby")
	leave_btn.custom_minimum_size = Vector2(0, 42)
	leave_btn.pressed.connect(_on_leave_lobby_pressed)
	room_btns.add_child(leave_btn)

	_mp_room_ready_btn = Button.new()
	L10n.bind_text(_mp_room_ready_btn, "mp.ready_btn")
	_mp_room_ready_btn.custom_minimum_size = Vector2(0, 42)
	_mp_room_ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mp_room_ready_btn.pressed.connect(_on_toggle_ready_pressed)
	room_btns.add_child(_mp_room_ready_btn)

	_mp_room_start_btn = Button.new()
	L10n.bind_text(_mp_room_start_btn, "mp.start_match")
	_mp_room_start_btn.custom_minimum_size = Vector2(0, 42)
	_mp_room_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mp_room_start_btn.pressed.connect(_on_start_match_pressed)
	room_btns.add_child(_mp_room_start_btn)

	# Bottom Status + Close
	root.add_child(HSeparator.new())
	var bot := HBoxContainer.new()
	bot.add_theme_constant_override("separation", 10)
	root.add_child(bot)

	views.status_label = Label.new()
	views.status_label.text = L10n.t("mp.status_ready")
	views.status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	views.status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(views.status_label, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	bot.add_child(views.status_label)

	var close_btn := Button.new()
	L10n.bind_text(close_btn, "common.close")
	close_btn.pressed.connect(_on_toggle_mp_pressed)
	bot.add_child(close_btn)

	_refresh_mp_view_visibility()


func _refresh_mp_view_visibility() -> void:
	if _mp_auth_view == null:
		return
	var logged_in := (ui.dialogs.mp_connected and ui.dialogs.mp_local_user_id >= 0)
	_mp_auth_view.visible = not logged_in
	_mp_browser_view.visible = logged_in and not ui.dialogs.mp_in_lobby
	_mp_room_view.visible = logged_in and ui.dialogs.mp_in_lobby
	if _mp_pill_lbl != null:
		if not ui.dialogs.mp_connected:
			_mp_pill_lbl.text = L10n.t("mp.pill_offline")
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_DANGER)
		elif ui.dialogs.mp_local_user_id < 0:
			_mp_pill_lbl.text = L10n.t("mp.pill_connecting")
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
		elif ui.dialogs.mp_in_lobby:
			_mp_pill_lbl.text = L10n.t("mp.pill_in_lobby", [_mp_local_username])
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
		else:
			_mp_pill_lbl.text = L10n.t("mp.pill_online", [_mp_local_username])
			ui_theme_provider.bind_label(_mp_pill_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	if _mp_account_lbl != null and logged_in:
		_mp_account_lbl.text = L10n.t("mp.logged_in_as", [_mp_local_username, _mp_local_stats])


func _begin_mp_auth(mode: String) -> void:
	var url = views.server_input.text.strip_edges()
	var uname = views.user_input.text.strip_edges()
	var pwd = views.pass_input.text
	if url.is_empty() or (not url.begins_with("ws://") and not url.begins_with("wss://")):
		views.status_label.text = "Bitte gültige Server-Adresse eingeben (z.B. ws://192.168.178.11:7777/ws)."
		return
	if uname.length() < 3:
		views.status_label.text = "Spielername muss mindestens 3 Zeichen lang sein."
		return
	if pwd.length() < 6:
		views.status_label.text = "Passwort muss mindestens 6 Zeichen lang sein."
		return
	_save_mp_prefs()
	if ui.dialogs.mp_connected and _mp_connected_url == url and session.bridge.is_server_connected():
		_mp_pending_auth = ""
		views.status_label.text = "Sende %s für %s..." % ["Anmeldung" if mode == "login" else "Registrierung", uname]
		if mode == "login":
			session.bridge.login_user(uname, pwd)
		else:
			session.bridge.register_user(uname, pwd)
	else:
		ui.dialogs.mp_connected = false
		ui.dialogs.mp_local_user_id = -1
		ui.dialogs.mp_in_lobby = false
		_mp_pending_auth = mode
		_mp_connected_url = url
		views.status_label.text = "Verbinde mit %s ..." % url
		if not session.bridge.connect_server(url):
			_mp_pending_auth = ""
			views.status_label.text = "Fehler: Ungültige Server-URL (%s)." % url


func _on_connect_pressed() -> void:
	_begin_mp_auth("login")


func _on_register_pressed() -> void:
	_begin_mp_auth("register")


func _on_login_pressed() -> void:
	_begin_mp_auth("login")


func _on_mp_disconnect_pressed() -> void:
	session.bridge.disconnect_server()
	ui.dialogs.mp_connected = false
	ui.dialogs.mp_local_user_id = -1
	_mp_local_username = ""
	ui.dialogs.mp_in_lobby = false
	_mp_current_lobby = {}
	_mp_pending_auth = ""
	_known_lobbies = []
	views.lobby_list.clear()
	views.status_label.text = "Verbindung getrennt."
	_refresh_mp_view_visibility()


func _on_refresh_lobbies_pressed() -> void:
	views.status_label.text = "Aktualisiere offene Lobbys..."
	session.bridge.request_lobbies()


func _try_mp_auto_login() -> void:
	# Automatically check connection & log in on startup if saved credentials exist (skip in headless tests)
	if DisplayServer.get_name() == "headless" or not session.screenshot_path.is_empty():
		return
	var prefs := _load_mp_prefs()
	var url := str(prefs.get("server_url", "")).strip_edges()
	var uname := str(prefs.get("username", "")).strip_edges()
	var pwd := str(prefs.get("password", ""))
	if url.is_empty() or (not url.begins_with("ws://") and not url.begins_with("wss://")):
		return
	if uname.length() < 3 or pwd.length() < 6:
		return
	if views.server_input != null:
		views.server_input.text = url
	if views.user_input != null:
		views.user_input.text = uname
	if views.pass_input != null:
		views.pass_input.text = pwd
	ui.dialogs.mp_connected = false
	ui.dialogs.mp_local_user_id = -1
	ui.dialogs.mp_in_lobby = false
	_mp_pending_auth = "login"
	_mp_connected_url = url
	if views.status_label != null:
		views.status_label.text = "Automatische Anmeldung bei %s..." % url
	session.bridge.connect_server(url)


func _on_create_lobby_pressed() -> void:
	ui.events.read_setup_from_ui_requested.emit()
	var mp_cfg = session.current_setup.duplicate(true)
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
	views.status_label.text = "Erstelle Lobby '%s'..." % custom_name
	session.bridge.create_lobby_json(custom_name, JSON.stringify(mp_cfg))


func _join_lobby_by_index(idx: int) -> void:
	if idx < 0 or idx >= _known_lobbies.size():
		return
	var lid := str(_known_lobbies[idx].get("lobby_id", ""))
	if lid.is_empty():
		return
	views.status_label.text = "Trete Lobby '%s' bei..." % str(_known_lobbies[idx].get("name", lid))
	session.bridge.join_lobby(lid)


func _on_join_lobby_pressed() -> void:
	if _known_lobbies.is_empty():
		views.status_label.text = "Keine offene Lobby gefunden — erstelle unten eine neue oder klicke auf 'Aktualisieren'!"
		return
	var sel = views.lobby_list.get_selected_items()
	if sel.size() > 0:
		_join_lobby_by_index(sel[0])
	elif _known_lobbies.size() == 1:
		# Super intuitive: if there is exactly 1 open lobby, join it directly!
		_join_lobby_by_index(0)
	else:
		views.status_label.text = "Bitte klicke zuerst eine Lobby in der Liste an (oder Doppelklick)."


func _on_leave_lobby_pressed() -> void:
	session.bridge.leave_lobby()
	ui.dialogs.mp_in_lobby = false
	_mp_current_lobby = {}
	_mp_local_ready = false
	views.status_label.text = "Lobby verlassen."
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
	for i in range(session.civ_catalog.size()):
		var c: Dictionary = session.civ_catalog[i]
		if str(c.get("enum_name", "")) == enum_name or str(c.get("name", "")) == enum_name:
			return int(c.get("id", i))
	return FALLBACK_CIV_ENUMS.find(enum_name)


func _civ_display_name(enum_name: String) -> String:
	var loc := L10n.civ_name(enum_name)
	if not loc.is_empty() and loc != enum_name:
		return loc
	var cid := _civ_enum_to_id(enum_name)
	if cid >= 0 and cid < FALLBACK_CIV_ENUMS.size():
		return L10n.civ_name(FALLBACK_CIV_ENUMS[cid])
	if cid >= 0 and cid < session.civ_catalog.size():
		return str(session.civ_catalog[cid].get("name", enum_name))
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
		return L10n.color_name(idx)
	return enum_name


func _populate_civ_option(opt: OptionButton, include_ror: bool, include_random: bool = false) -> void:
	if opt == null:
		return
	var prev_id := opt.get_selected_id() if opt.selected >= 0 and opt.item_count > 0 else (-1 if include_random else 0)
	opt.clear()
	if include_random:
		opt.add_item(L10n.t("common.random"), -1)
	if not session.civ_catalog.is_empty():
		for i in range(session.civ_catalog.size()):
			var c: Dictionary = session.civ_catalog[i]
			var cid := int(c.get("id", i))
			var is_ror := bool(c.get("is_ror", cid >= 12))
			if is_ror and not include_ror:
				continue
			var enum_k := str(c.get("enum_name", FALLBACK_CIV_ENUMS[cid] if cid >= 0 and cid < FALLBACK_CIV_ENUMS.size() else ""))
			opt.add_item(L10n.civ_name(enum_k) if not enum_k.is_empty() else str(c.get("name", "Civ")), cid)
	else:
		var max_count := FALLBACK_CIV_ENUMS.size() if include_ror else 12
		for cid in range(max_count):
			opt.add_item(L10n.civ_name(FALLBACK_CIV_ENUMS[cid]), cid)
	var restored := opt.get_item_index(prev_id)
	if restored >= 0:
		opt.selected = restored
	elif opt.item_count > 0:
		opt.selected = 0


func _send_my_lobby_slot_update() -> void:
	if _mp_syncing_slot_ui or not ui.dialogs.mp_in_lobby:
		return
	var civ_idx := _mp_room_civ_opt.get_selected_id() if (_mp_room_civ_opt != null and _mp_room_civ_opt.selected >= 0) else -1
	var col_idx := _mp_room_color_opt.selected if _mp_room_color_opt != null else -1
	var team_num := _mp_room_team_opt.get_selected_id() if _mp_room_team_opt != null else -1
	var is_host := (ui.dialogs.mp_local_user_id >= 0 and ui.dialogs.mp_local_user_id == _mp_lobby_host_id)
	session.bridge.update_lobby_slot(civ_idx, col_idx, team_num, true if is_host else _mp_local_ready)


func _on_start_match_pressed() -> void:
	if not ui.dialogs.mp_in_lobby or ui.dialogs.mp_local_user_id < 0 or ui.dialogs.mp_local_user_id != _mp_lobby_host_id:
		views.status_label.text = "Nur der Lobby-Host kann das Match starten."
		return
	views.status_label.text = "Starte Multiplayer-Match..."
	session.bridge.start_match()


func _on_toggle_mp_pressed() -> void:
	var opening = not views.mp_panel.visible
	navigation.close_requested.emit()
	views.mp_panel.visible = opening
	if opening:
		_refresh_mp_view_visibility()
		if ui.dialogs.mp_connected and ui.dialogs.mp_local_user_id >= 0 and not ui.dialogs.mp_in_lobby:
			session.bridge.request_lobbies()
	navigation.backdrop_requested.emit()


func _render_mp_room(l: Dictionary) -> void:
	_mp_current_lobby = l
	ui.dialogs.mp_in_lobby = true
	_mp_lobby_host_id = int(l.get("host_user_id", -1))
	var cfg: Dictionary = l.get("config", {})
	var slots: Array = l.get("slots", [])
	var max_p: int = int(cfg.get("max_players", 4))
	var fill_ai: bool = bool(cfg.get("fill_with_ai", false))
	var room_ror: bool = bool(cfg.get("ror_techs", true))
	var lid: String = str(l.get("lobby_id", ""))
	var is_host: bool = (ui.dialogs.mp_local_user_id >= 0 and ui.dialogs.mp_local_user_id == _mp_lobby_host_id)

	var expected_civ_count := 16 if room_ror else 12
	if _mp_room_ror_enabled != room_ror or (_mp_room_civ_opt != null and _mp_room_civ_opt.item_count != expected_civ_count):
		_mp_room_ror_enabled = room_ror
		_mp_syncing_slot_ui = true
		_populate_civ_option(_mp_room_civ_opt, room_ror, false)
		_populate_civ_option(_mp_bot_civ_opt, room_ror, true)
		_mp_syncing_slot_ui = false

	if ui.dialogs.mp_room_title_lbl != null:
		ui.dialogs.mp_room_title_lbl.text = "★  %s   [ID: %s]" % [str(cfg.get("name", "Lobby")), lid]
	if _mp_room_info_lbl != null:
		var spd_label := "1.5x"
		match str(cfg.get("game_speed", "Normal")):
			"Slow": spd_label = "1.0x"
			"Fast": spd_label = "2.0x"
		_mp_room_info_lbl.text = "Karte: %s (%s)  ·  Tempo: %s  ·  Plätze: %d/%d  ·  KI auffüllen: %s  ·  Auto-Feld: %s  ·  RoR: %s" % [
			str(cfg.get("map_type", "Inland")),
			str(cfg.get("map_size", "Medium")),
			spd_label,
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
			var is_me := (uid == ui.dialogs.mp_local_user_id)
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
				rm_btn.pressed.connect(func() -> void: session.bridge.remove_lobby_bot(rm_idx))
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
			ui.dialogs.mp_connected = true
			views.status_label.text = "Mit Server verbunden!"
			_refresh_mp_view_visibility()
			if not _mp_pending_auth.is_empty():
				var mode := _mp_pending_auth
				_mp_pending_auth = ""
				var uname = views.user_input.text.strip_edges()
				var pwd = views.pass_input.text
				views.status_label.text = "Verbunden — sende %s..." % ("Login" if mode == "login" else "Registrierung")
				if mode == "login":
					session.bridge.login_user(uname, pwd)
				else:
					session.bridge.register_user(uname, pwd)
		elif ev_name == "disconnected":
			ui.dialogs.mp_connected = false
			ui.dialogs.mp_local_user_id = -1
			ui.dialogs.mp_in_lobby = false
			_mp_pending_auth = ""
			_mp_current_lobby = {}
			_known_lobbies = []
			if views.lobby_list != null:
				views.lobby_list.clear()
			var reason := str(parsed.get("reason", ""))
			views.status_label.text = "Verbindung getrennt%s" % (": " + reason if not reason.is_empty() else ".")
			_refresh_mp_view_visibility()
		else:
			views.status_label.text = "Netzwerk: %s %s" % [ev_name, str(parsed.get("reason", ""))]
	elif parsed.has("AuthOk"):
		var auth_obj: Dictionary = parsed["AuthOk"]
		var prof: Dictionary = auth_obj["profile"]
		ui.dialogs.mp_local_user_id = int(prof.get("user_id", -1))
		_mp_local_username = str(prof.get("username", "Spieler"))
		_mp_must_change_pwd = bool(auth_obj.get("must_change_password", false))
		_mp_local_stats = "(S:%d / N:%d)" % [int(prof.get("wins", 0)), int(prof.get("losses", 0))]
		ui.dialogs.mp_in_lobby = false
		views.status_label.text = "Erfolgreich angemeldet als %s!" % _mp_local_username
		ui.events.migrate_offline_stats_if_needed_requested.emit(_mp_local_username)
		_refresh_mp_view_visibility()
		session.bridge.request_lobbies()
		if _mp_must_change_pwd:
			ui.events.open_password_panel_requested.emit(true)
	elif parsed.has("PasswordChanged"):
		_mp_must_change_pwd = false
		ui.dialogs.pwd_forced = false
		if ui.dialogs.pwd_status_lbl != null:
			ui.dialogs.pwd_status_lbl.text = "✓ Passwort erfolgreich geändert!"
		if ui.dialogs.pwd_panel != null:
			ui.dialogs.pwd_panel.visible = false
		navigation.backdrop_requested.emit()
		ui.events.toast_requested.emit("Passwort wurde erfolgreich geändert!")
	elif parsed.has("OfflineStatsSynced"):
		var synced: Dictionary = parsed["OfflineStatsSynced"]
		_mp_local_stats = "(S:%d / N:%d)" % [int(synced.get("wins", 0)), int(synced.get("losses", 0))]
		_refresh_mp_view_visibility()
		ui.events.toast_requested.emit("Offline-Statistiken wurden mit deinem Konto synchronisiert!")
	elif parsed.has("MatchHistory"):
		ui.events.populate_history_panel_requested.emit(parsed["MatchHistory"])
	elif parsed.has("Kicked"):
		var k_reason := str(parsed["Kicked"].get("reason", "Vom Admin entfernt."))
		ui.dialogs.mp_in_lobby = false
		_mp_current_lobby = {}
		views.status_label.text = "Entfernt: %s" % k_reason
		ui.events.toast_requested.emit("Vom Server getrennt: %s" % k_reason)
		if session.app_screen == GameSession.AppScreen.IN_GAME:
			navigation.close_requested.emit()
			navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
	elif parsed.has("ServerNotice"):
		var n_msg := str(parsed["ServerNotice"].get("message", ""))
		if not n_msg.is_empty():
			ui.events.toast_requested.emit("Server-Hinweis: %s" % n_msg)
			views.status_label.text = "Server: %s" % n_msg
	elif parsed.has("LobbyList"):
		_known_lobbies = parsed["LobbyList"]
		views.lobby_list.clear()
		for l in _known_lobbies:
			var host_n := str(l.get("host_username", "?"))
			var mtype := str(l.get("map_type", "Inland"))
			var msize := str(l.get("map_size", "Medium"))
			var lid := str(l.get("lobby_id", ""))
			views.lobby_list.add_item("%s  |  Host: %s  |  %d/%d Spieler  |  %s · %s  [%s]" % [
				str(l.get("name", "Match")), host_n, int(l.get("current_players", 1)), int(l.get("max_players", 4)), mtype, msize, lid
			])
		if _mp_empty_lobbies_lbl != null:
			_mp_empty_lobbies_lbl.visible = _known_lobbies.is_empty()
		if _mp_join_btn != null:
			_mp_join_btn.disabled = _known_lobbies.is_empty()
		if _known_lobbies.size() == 1:
			views.lobby_list.select(0)
	elif parsed.has("LobbyUpdated"):
		var l: Dictionary = parsed["LobbyUpdated"]
		_render_mp_room(l)
		views.status_label.text = "Lobby aktualisiert (%d Spieler im Warteraum)." % l.get("slots", []).size()
	elif parsed.has("LobbyLeft"):
		ui.dialogs.mp_in_lobby = false
		_mp_current_lobby = {}
		_mp_local_ready = false
		views.status_label.text = "Zurück in der Lobby-Übersicht."
		_refresh_mp_view_visibility()
	elif parsed.has("MatchStarted"):
		ui.dialogs.mp_in_lobby = false
		session.paused = false
		session.paused_by_menu = false
		var m_init = parsed["MatchStarted"]
		if m_init is Dictionary:
			match str(m_init.get("game_speed", "Normal")):
				"Slow": session.speed_idx = 0
				"Fast": session.speed_idx = 2
				_: session.speed_idx = 1
		ui.events.update_speed_button_label_requested.emit()
		navigation.close_requested.emit()
		views.banner_label.visible = false
		ui.dialogs.summary_shown_for_match = false
		if not ui.preferences.settings_autofarm_on and session.bridge.has_active_world():
			session.bridge.issue_set_auto_reseed_farms(false)
		navigation.screen_requested.emit(GameSession.AppScreen.IN_GAME)
		navigation.map_sync_requested.emit()
		navigation.center_requested.emit()
		views.status_label.text = "Multiplayer-Match aktiv!"
	elif parsed.has("MatchEnded"):
		session.fetch_snapshot()
		if not ui.dialogs.summary_shown_for_match:
			ui.dialogs.summary_shown_for_match = true
			ui.events.open_summary_panel_requested.emit()
	elif parsed.has("Error"):
		var err_code := str(parsed["Error"].get("code", ""))
		var err_msg := str(parsed["Error"].get("message", "Unknown error"))
		var loc_msg := L10n.server_error(err_code, err_msg)
		if err_code == "BANNED":
			var ban_txt := L10n.t("err.BANNED", [err_msg])
			views.status_label.text = ban_txt
			ui.events.toast_requested.emit(ban_txt)
		else:
			var err_txt := L10n.t("err.generic", [loc_msg])
			views.status_label.text = err_txt
			if ui.dialogs.pwd_panel != null and ui.dialogs.pwd_panel.visible and ui.dialogs.pwd_status_lbl != null:
				ui.dialogs.pwd_status_lbl.text = err_txt
