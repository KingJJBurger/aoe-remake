extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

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


var _pwd_panel: PanelContainer:
	get: return ui.dialogs.pwd_panel
	set(value): ui.dialogs.pwd_panel = value
var _pwd_cur_input: LineEdit
var _pwd_new_input: LineEdit
var _pwd_status_lbl: Label:
	get: return ui.dialogs.pwd_status_lbl
	set(value): ui.dialogs.pwd_status_lbl = value
var _pwd_forced: bool:
	get: return ui.dialogs.pwd_forced
	set(value): ui.dialogs.pwd_forced = value
func _build_password_panel() -> void:
	_pwd_panel = navigation.make_modal_panel(230.0, 150.0)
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
		session.bridge.change_password(_pwd_cur_input.text, _pwd_new_input.text)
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
		navigation.backdrop_requested.emit()
	)
	row.add_child(cancel_b)


func _open_password_panel(forced: bool) -> void:
	if _pwd_panel == null:
		return
	_pwd_forced = forced
	_pwd_cur_input.text = views.pass_input.text if forced else ""
	_pwd_new_input.text = ""
	_pwd_status_lbl.text = "Dein Passwort wurde vom Admin zurückgesetzt — bitte jetzt neu festlegen!" if forced else ""
	_pwd_panel.visible = true
	navigation.backdrop_requested.emit()
