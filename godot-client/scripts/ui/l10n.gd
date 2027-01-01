extends RefCounted

## Central Localization Provider backed by Godot 4's native TranslationServer.
## Loads `res://assets/i18n/translations.csv` at runtime into Translation resources
## so DE/EN switching works identically in Editor, Headless CI, Desktop, and Android APK
## without relying on pre-imported `.translation` sidecar caches.

const CSV_PATH := "res://assets/i18n/translations.csv"
const SUPPORTED_LOCALES := ["de", "en"]

static var _loaded: bool = false
static var _locale: String = "de"
static var _tables: Dictionary = {"de": {}, "en": {}}


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_tables = {"de": {}, "en": {}}
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	if f == null:
		push_warning("L10n: Could not open %s" % CSV_PATH)
		return
	var header := f.get_csv_line()
	var locales: Array[String] = []
	for i in range(1, header.size()):
		var loc := str(header[i]).strip_edges().to_lower()
		locales.append(loc)
		if not _tables.has(loc):
			_tables[loc] = {}
	var tr_objs: Dictionary = {}
	for loc in locales:
		var tr_obj := Translation.new()
		tr_obj.locale = loc
		tr_objs[loc] = tr_obj
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.is_empty():
			continue
		var key := str(row[0]).strip_edges()
		if key.is_empty() or key.begins_with("#"):
			continue
		for i in range(locales.size()):
			var loc := locales[i]
			var val := str(row[i + 1]) if (i + 1) < row.size() else ""
			val = val.replace("\\n", "\n")
			(_tables[loc] as Dictionary)[key] = val
			(tr_objs[loc] as Translation).add_message(key, val)
	for loc in locales:
		TranslationServer.add_translation(tr_objs[loc])
	TranslationServer.set_locale(_locale)


static func set_locale(loc: String) -> bool:
	ensure_loaded()
	var norm := loc.strip_edges().to_lower()
	if norm.begins_with("en"):
		norm = "en"
	else:
		norm = "de"
	var changed := (norm != _locale)
	_locale = norm
	TranslationServer.set_locale(_locale)
	return changed


static func get_locale() -> String:
	ensure_loaded()
	return _locale


static func is_english() -> bool:
	return get_locale() == "en"


static func t(key: String, args: Array = [], fallback: String = "") -> String:
	ensure_loaded()
	var tbl: Dictionary = _tables.get(_locale, {})
	var text := ""
	if tbl.has(key):
		text = str(tbl[key])
	else:
		var ts := TranslationServer.translate(key)
		if ts != key:
			text = ts
		elif (_tables.get("de", {}) as Dictionary).has(key):
			text = str((_tables["de"] as Dictionary)[key])
		elif not fallback.is_empty():
			text = fallback
		else:
			text = key
	if args.is_empty():
		return text
	return text % args


static func _camel_to_snake(s: String) -> String:
	var out := ""
	for i in range(s.length()):
		var ch := s[i]
		var low := ch.to_lower()
		if ch != low and i > 0 and s[i - 1] != "_" and s[i - 1] == s[i - 1].to_lower():
			out += "_"
		out += low
	return out


static func age_name(age_str: String) -> String:
	match age_str:
		"Stone", "Altsteinzeit", "Stone Age": return t("age.stone")
		"Tool", "Jungsteinzeit", "Tool Age": return t("age.tool")
		"Bronze", "Bronzezeit", "Bronze Age": return t("age.bronze")
		"Iron", "Eisenzeit", "Iron Age": return t("age.iron")
		_: return age_str


static func age_short(age_str: String) -> String:
	match age_str:
		"Stone", "Altsteinzeit", "Stone Age": return t("age_short.stone")
		"Tool", "Jungsteinzeit", "Tool Age": return t("age_short.tool")
		"Bronze", "Bronzezeit", "Bronze Age": return t("age_short.bronze")
		"Iron", "Eisenzeit", "Iron Age": return t("age_short.iron")
		_: return age_str


static func civ_name(civ_str: String) -> String:
	var key := "civ.%s" % _camel_to_snake(civ_str.strip_edges())
	return t(key, [], civ_str)


static func building_name(bkind: String) -> String:
	var key := "bldg.%s" % _camel_to_snake(bkind.strip_edges())
	return t(key, [], bkind)


static func unit_name(ukind: String, tier_key: String = "") -> String:
	if not tier_key.is_empty():
		var resolved := t(tier_key, [], "")
		if not resolved.is_empty() and resolved != tier_key:
			return resolved
	var key := "unit.%s" % _camel_to_snake(ukind.strip_edges())
	return t(key, [], ukind)


static func tech_name(tech_id: String, fallback: String = "") -> String:
	if tech_id.is_empty():
		return fallback
	return t("tech.%s" % tech_id, [], fallback if not fallback.is_empty() else tech_id)


static func tech_effect(tech_id: String) -> String:
	if tech_id.begins_with("Leather") or tech_id.begins_with("Scale") or tech_id.begins_with("Chain"):
		return t("tech_fx.armor_generic")
	return t("tech_fx.%s" % tech_id, [], "")


static func resource_name(rkind: String) -> String:
	match rkind:
		"Food", "Berries", "Meat", "Fish": return t("res.food")
		"Wood": return t("res.wood")
		"Gold": return t("res.gold")
		"Stone": return t("res.stone")
		_: return rkind


static func villager_role_name(role_str: String) -> String:
	var key := "role.%s" % _camel_to_snake(role_str.strip_edges())
	return t(key, [], t("role.default"))


static func stance_name(stance_str: String) -> String:
	var key := "stance.%s" % _camel_to_snake(stance_str.strip_edges())
	return t(key, [], stance_str)


static func command_mode_name(mode_str: String) -> String:
	var key := "cmd.%s" % mode_str.strip_edges().to_lower()
	return t(key, [], mode_str.to_upper())


static func taunt_text(num: int) -> String:
	return t("taunt.%d" % num, [], "")


static func prereq_key_label(pkey: String, fallback: String = "") -> String:
	if pkey.is_empty():
		return fallback
	if pkey == "civ_unavailable":
		return t("prod.unavailable")
	if pkey.begins_with("bldg:"):
		return building_name(pkey.substr(5))
	if pkey.begins_with("tech:"):
		var tid := pkey.substr(5)
		return t("prod.prereq_tech_granary", [tech_name(tid)])
	return fallback if not fallback.is_empty() else pkey


static func production_row_name(row: Dictionary) -> String:
	if row.has("unit"):
		return unit_name(str(row["unit"]), str(row.get("unit_tier_key", "")))
	if row.get("tech") != null and not str(row.get("tech", "")).is_empty():
		return tech_name(str(row["tech"]), str(row.get("name", "")))
	if row.get("advance_age") != null and not str(row.get("advance_age", "")).is_empty():
		return age_name(str(row["advance_age"]))
	return str(row.get("name", ""))


static func server_error(code: String, fallback: String = "") -> String:
	if code.is_empty():
		return fallback
	return t("err.%s" % code, [], fallback if not fallback.is_empty() else code)


static func color_name(idx: int) -> String:
	return t("color.%d" % clampi(idx, 0, 7))


static func bind_text(ctrl: Control, key: String, args: Array = []) -> void:
	if ctrl == null:
		return
	ctrl.set_meta("_l10n_text", [key, args])
	var txt := t(key, args)
	if ctrl is Label:
		(ctrl as Label).text = txt
	elif ctrl is Button:
		(ctrl as Button).text = txt


static func bind_placeholder(le: LineEdit, key: String) -> void:
	if le == null:
		return
	le.set_meta("_l10n_placeholder", key)
	le.placeholder_text = t(key)


static func bind_tooltip(ctrl: Control, key: String) -> void:
	if ctrl == null:
		return
	ctrl.set_meta("_l10n_tooltip", key)
	ctrl.tooltip_text = t(key)


static func bind_toggle(btn: Button, key: String) -> void:
	if btn == null:
		return
	btn.set_meta("_l10n_toggle", key)
	btn.set_meta("_toggle_prefix", t(key))
	btn.text = "%s: %s" % [t(key), t("common.on") if btn.button_pressed else t("common.off")]


static func bind_option_keys(opt: OptionButton, keys: Array) -> void:
	if opt == null:
		return
	opt.set_meta("_l10n_opt_keys", keys)
	var prev := opt.selected
	for i in range(mini(opt.item_count, keys.size())):
		var k := str(keys[i])
		if not k.is_empty():
			opt.set_item_text(i, t(k))
	if prev >= 0 and prev < opt.item_count:
		opt.selected = prev
	opt.tooltip_text = opt.text


static func bind_tab_keys(tc: TabContainer, keys: Array) -> void:
	if tc == null:
		return
	tc.set_meta("_l10n_tab_keys", keys)
	for i in range(mini(tc.get_tab_count(), keys.size())):
		tc.set_tab_title(i, t(str(keys[i])))


static func bind_slider_prefix(slider: Control, key: String) -> void:
	if slider == null:
		return
	slider.set_meta("_l10n_slider_prefix", key)
	slider.set("label_prefix", t(key))
	slider.queue_redraw()


static func refresh_tree(root: Node) -> void:
	if root == null:
		return
	if root is Control:
		var c := root as Control
		if c.has_meta("_l10n_toggle") and c is Button:
			var b := c as Button
			var base := t(str(c.get_meta("_l10n_toggle")))
			b.set_meta("_toggle_prefix", base)
			b.text = "%s: %s" % [base, t("common.on") if b.button_pressed else t("common.off")]
		elif c.has_meta("_l10n_text"):
			var spec: Array = c.get_meta("_l10n_text")
			var txt := t(str(spec[0]), spec[1] as Array)
			if c is Label:
				(c as Label).text = txt
			elif c is Button:
				(c as Button).text = txt
		if c.has_meta("_l10n_placeholder") and c is LineEdit:
			(c as LineEdit).placeholder_text = t(str(c.get_meta("_l10n_placeholder")))
		if c.has_meta("_l10n_tooltip"):
			c.tooltip_text = t(str(c.get_meta("_l10n_tooltip")))
		if c.has_meta("_l10n_opt_keys") and c is OptionButton:
			var opt := c as OptionButton
			var keys: Array = c.get_meta("_l10n_opt_keys")
			for i in range(mini(opt.item_count, keys.size())):
				var k := str(keys[i])
				if not k.is_empty():
					opt.set_item_text(i, t(k))
			opt.tooltip_text = opt.text
		if c.has_meta("_l10n_tab_keys") and c is TabContainer:
			var tc := c as TabContainer
			var tkeys: Array = c.get_meta("_l10n_tab_keys")
			for i in range(mini(tc.get_tab_count(), tkeys.size())):
				tc.set_tab_title(i, t(str(tkeys[i])))
		if c.has_meta("_l10n_slider_prefix"):
			c.set("label_prefix", t(str(c.get_meta("_l10n_slider_prefix"))))
			c.queue_redraw()
	for ch in root.get_children():
		refresh_tree(ch)
