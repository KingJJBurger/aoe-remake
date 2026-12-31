extends RefCounted

const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")

const TECH_EFFECTS := {
	"SmallWall": "Schaltet den Mauerbau frei", "WatchTower": "Schaltet den Turmbau frei",
	"MediumWall": "+100 LP für Mauern", "FortifiedWall": "+100 LP für Mauern",
	"SentryTower": "Türme +50 LP, +1 Angriff und +1 Reichweite",
	"GuardTower": "Türme +50 LP, +2 Angriff und +1 Reichweite", "BallistaTower": "Türme schießen alle 3 s mit 20 Angriff",
	"Toolworking": "+2 Nahkampfangriff", "Metalworking": "+2 Nahkampfangriff", "Metallurgy": "+3 Nahkampfangriff",
	"BronzeShield": "+1 Fernkampfrüstung für Infanterie", "IronShield": "+1 Fernkampfrüstung für Infanterie",
	"TowerShield": "+1 Geschossrüstung für Infanterie, Schleuderer und Akademieeinheiten", "HuntingDogs": "Schnellere Jagd",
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
	"Medicine": "Verdoppelt die Heilung durch Priester",
	"Astrology": "Priester bekehren ihre Ziele schneller",
	"Polytheism": "Priester bewegen sich 40 % schneller",
	"Afterlife": "+3 Reichweite für Priester",
	"Jihad": "Dorfbewohner +40 LP, +7 Angriff, +0,3 Felder/s, −8 Traglast",
	"Martyrdom": "Einen Priester opfern, um eine feindliche Einheit in Reichweite sofort zu bekehren. Priester sind immun.",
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
	"ArmoredElephant": "18 Angriff, +2 Nahkampf- und +1 Geschossrüstung, Bonus gegen Mauern und Türme",
	"Phalanx": "Hopliten erhalten +3 Angriff und +2 Rüstung",
	"Centurion": "Rüstet Phalanxen zu Zenturionen auf",
	"CatapultUpgrade": "Steinschleudern erhalten +10 Angriff, +2 Reichweite und +1 Streuradius",
	"HeavyCatapult": "Katapulte erhalten +75 LP und +1 Reichweite",
	"Helepolis": "Ballisten erhalten +1 Reichweite und schießen doppelt so oft",
	"HeavyHorseArcher": "Berittene Bogenschützen erhalten +30 LP, +1 Angriff und +0,3 Felder/s"
}

var session: GameSession
var views: SceneViews


func _init(p_session: GameSession, p_views: SceneViews) -> void:
	session = p_session
	views = p_views


func cost_text(cost: Dictionary, deficit := false, compact := false) -> String:
	var keys := ["food", "wood", "gold", "stone"]
	var labels := ["N", "H", "G", "S"] if compact else [" Nahrung", " Holz", " Gold", " Stein"]
	var me = session.local_player_dict() if deficit else {}
	var parts: Array[String] = []
	for i in range(keys.size()):
		var amount := int(cost.get(keys[i], 0)) - int(me.get(keys[i], 0))
		if amount > 0:
			parts.append(str(amount) + str(labels[i]))
	return " ".join(parts) if compact else " · ".join(parts)


func production_detail(row: Dictionary) -> String:
	var lines: Array[String] = []
	if not row.get("choices", []).is_empty():
		lines.append("Zwei verschiedene Gebäude fertigstellen (%d/2)" % mini(2, row.built.size()))
		var choices: Array[String] = []
		for kind in row.choices:
			choices.append(("✓ " if row.built.has(kind) else "") + UiFormat.building_german_name(str(kind)))
		lines.append(" · ".join(choices))
	elif row.has("unit") and row.has("hp"):
		lines.append_array(UiFormat.format_unit_stat_lines(
			str(int(row.get("hp", 0))),
			int(row.get("attack", 0)),
			int(row.get("armor", 0)),
			int(row.get("ranged_armor", 0)),
			int(row.get("reload_ms", 0)),
			int(row.get("range_milli", 0)),
			int(row.get("speed_milli", 0)),
			int(row.get("los", 0))
		))
		if row.unit == "Slinger":
			lines.append("+2 gegen Bogenschützen, +7 gegen Mauern und Türme. Steinabbau und Belagerungskunst erhöhen Angriff und Reichweite.")
		elif row.unit == "CamelRider":
			lines.append("+8 gegen Kundschafter, Kavallerie und berittene Bogenschützen, +4 gegen Streitwagen")
	elif row.has("tech"):
		var key := str(row.tech)
		var effect := str(TECH_EFFECTS.get(key, ""))
		if key.begins_with("Leather") or key.begins_with("Scale") or key.begins_with("Chain"):
			effect = "+2 Rüstung für diese Truppengattung"
		if not effect.is_empty():
			lines.append(effect)
		if row.get("ror", false):
			lines.append("Rise of Rome")
		elif row.get("custom", false):
			lines.append("Erweiterung des Remakes")
	if row.status != "MissingTech" and not row.missing.is_empty() and row.status != "Done":
		lines.append("Benötigt " + " + ".join(row.missing))
	return "\n".join(lines)


func production_icon(row: Dictionary) -> String:
	if row.has("unit"):
		return UiFormat.unit_kind_to_icon(str(row.unit))
	return str(row.icon)


func production_rows(bid: int) -> Array:
	var parsed = JSON.parse_string(session.bridge.get_production_json(bid))
	return parsed if parsed is Array else []


func production_status(row: Dictionary) -> String:
	match str(row.status):
		"Ready": return "Bereit"
		"Done": return "Erforscht"
		"Running": return "In Forschung"
		"Unavailable": return "Für dieses Volk gesperrt"
		"Population": return "Bevölkerungsgrenze erreicht"
		"MissingAge": return "Ab " + UiFormat.age_label(str(row.age))
		"MissingTech": return "Benötigt " + " + ".join(row.missing)
		"MissingBuildings":
			if not row.choices.is_empty() and row.built.size() < 2:
				return "Noch %d Gebäudetypen nötig" % (2 - row.built.size()) if row.built.is_empty() else "Noch ein Gebäudetyp nötig"
			return "Benötigt " + UiFormat.building_german_name(str(row.building))
		"Busy": return "Gebäude belegt"
		"DifferentUnit": return "Erst laufende Ausbildung abschließen oder abbrechen"
		"QueueFull": return "Warteschlange voll"
		"Unaffordable": return "Es fehlen " + cost_text(row.cost, true)
	return ""


func production_tip(row: Dictionary) -> String:
	var title := str(row.name)
	if int(row.index) == -1 and not session.is_touch_ui:
		title += " [U]"
	var lines: Array[String] = [title, "%s  ·  %s s" % [cost_text(row.cost), str(row.seconds).trim_suffix(".0")]]
	var detail := production_detail(row)
	if not detail.is_empty():
		lines.append(detail)
	if int(row.get("queued", 0)) > 0:
		lines.append("In Ausbildung: 1 · Wartend: %d" % (int(row.queued) - 1))
	lines.append(production_status(row))
	if row.status not in ["Ready", "Done", "Running", "Unaffordable"]:
		var deficit := cost_text(row.cost, true)
		if not deficit.is_empty():
			lines.append("Es fehlen " + deficit)
	return "\n".join(lines)


func resolve_hud_icon(icon_key: String, owner_id: int = -1) -> Texture2D:
	if icon_key.is_empty():
		return null
	if icon_key.begins_with("bldg_"):
		var p: Dictionary = session.local_player_dict()
		if owner_id >= 0:
			for cand in session.latest_snapshot.get("players", []):
				if int(cand.get("player_id", -1)) == owner_id:
					p = cand
					break
		var age_i := UiFormat.age_str_to_idx(str(p.get("age", "Stone")))
		var civ_s := str(p.get("civ", "Greek"))
		var p_slot := int(p.get("color_id", p.get("color_slot", int(p.get("player_id", 0)) % 8)))
		var tier_ov := -1
		if icon_key == "bldg_watch_tower":
			var ptechs: Array = p.get("techs", [])
			tier_ov = 3 if ptechs.has("BallistaTower") else (2 if ptechs.has("GuardTower") else (1 if ptechs.has("SentryTower") else 0))
		elif icon_key == "bldg_stone_wall":
			var ptechs: Array = p.get("techs", [])
			tier_ov = 2 if ptechs.has("FortifiedWall") else (1 if ptechs.has("MediumWall") else 0)
		return views.theme_loader.get_building_icon(icon_key, age_i, civ_s, p_slot, tier_ov)
	return views.theme_loader.get_icon(icon_key)
