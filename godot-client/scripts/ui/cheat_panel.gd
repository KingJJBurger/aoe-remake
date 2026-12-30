extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")

var ui: UiContext
var session: GameSession
var views: SceneViews
var navigation: UiNavigation
var peers: UiPeers
var ui_theme_provider: UiThemeProviderScript:
	get: return views.ui_theme_provider


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews, p_navigation: UiNavigation, p_peers: UiPeers) -> void:
	ui = p_ui
	session = p_session
	views = p_views
	navigation = p_navigation
	peers = p_peers


var _cheat_panel: PanelContainer:
	get: return ui.dialogs.cheat_panel
	set(value): ui.dialogs.cheat_panel = value
var _cheat_input: LineEdit
var _cheat_status_lbl: Label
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

func _build_cheat_panel() -> void:
	_cheat_panel = navigation.make_modal_panel(410.0, 260.0)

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
	title.text = "Chat, Original-1997 & Moderne Cheats + Taunts" if session.is_touch_ui else "Chat, Original-1997 & Moderne Cheats + Taunts [Enter]"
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
		g.columns = 3 if session.is_touch_ui else 4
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
			b.custom_minimum_size = Vector2(0, 44 if session.is_touch_ui else 38)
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
	close.text = "Schließen" if session.is_touch_ui else "Schließen [Esc]"
	close.pressed.connect(func() -> void: _cheat_panel.visible = false)
	vbox.add_child(close)


func _on_cheat_panel_pressed() -> void:
	if _cheat_panel == null:
		return
	var opening := not _cheat_panel.visible
	navigation.close_requested.emit()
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
			session.bridge.issue_send_taunt(tid)
			views.audio_mgr.play_taunt(tid)
			if _cheat_status_lbl != null:
				_cheat_status_lbl.text = "Taunt #%d: %s" % [tid, str(peers.chat_ui.TAUNT_TEXTS.get(tid, ""))]
			return
	var upper := trimmed.to_upper()
	var is_cheat := KNOWN_CHEATS.has(upper) or upper.begins_with("KILL ")
	if is_cheat:
		session.bridge.issue_trigger_cheat(trimmed)
		views.audio_mgr.play_sfx("CheatActivated")
		if _cheat_status_lbl != null:
			_cheat_status_lbl.text = "Befehl ausgeführt."
	else:
		session.bridge.issue_chat_message(trimmed)
		peers.chat_ui._chat_last_msg_ms = Time.get_ticks_msec()
		if _cheat_status_lbl != null:
			_cheat_status_lbl.text = "Nachricht gesendet."


# ---------------------------------------------------------------------------
# Modern Settings Dialog (Audio Volumes, Theme, Auto-Farm, Intro, Main Menu)
# ---------------------------------------------------------------------------
