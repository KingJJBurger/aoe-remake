extends RefCounted


static func format_replay_time(total_secs: int) -> String:
	var s := maxi(0, total_secs)
	var h := s / 3600
	var m := (s % 3600) / 60
	var sec := s % 60
	if h > 0:
		return "%d:%02d:%02d" % [h, m, sec]
	return "%02d:%02d" % [m, sec]


static func age_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Altsteinzeit"
		"Tool": return "Jungsteinzeit"
		"Bronze": return "Bronzezeit"
		"Iron": return "Eisenzeit"
		_: return age_str


static func age_short_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Stein"
		"Tool": return "Werkz."
		"Bronze": return "Bronze"
		"Iron": return "Eisen"
		_: return age_str


static func make_card_style(bg: Color, border: Color, border_w: int = 2, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


static func unit_kind_to_icon(ukind: String) -> String:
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


static func building_german_name(bkind: String) -> String:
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


static func progress_text(order: Dictionary) -> String:
	var left := int(order.remaining)
	return "%d%% · %d s" % [floori(100.0 * (1.0 - float(left) / maxf(1, order.total))), ceili(left / 20.0)]


static func fmt_de_num(val: float) -> String:
	var rounded := snappedf(val, 0.1)
	if absf(rounded - roundf(rounded)) < 0.05:
		return str(int(roundf(rounded)))
	return ("%.1f" % rounded).replace(".", ",")


static func format_unit_stat_lines(hp_val: String, atk: int, armor: int, r_armor: int, reload_ms: int, range_milli: int, speed_milli: int = 0, los_val: int = 0) -> Array[String]:
	var lines: Array[String] = []
	if not hp_val.is_empty():
		lines.append("@stat:stat_hp|Lebenspunkte|%s" % hp_val)
	if atk > 0:
		lines.append("@stat:stat_attack|Angriff|%d" % atk)
	lines.append("@stat:stat_armor|Abwehr|%d" % armor)
	lines.append("@stat:stat_shield|Schild|%d" % r_armor)
	if atk > 0 and reload_ms > 0:
		lines.append("@stat:stat_time|Schlagfolge|%s s" % fmt_de_num(float(reload_ms) / 1000.0))
	if range_milli > 1500:
		lines.append("@stat:stat_range|Reichweite|%s" % fmt_de_num(float(range_milli) / 1000.0))
	if speed_milli > 0:
		lines.append("@stat:stat_speed|Tempo|%s" % fmt_de_num(float(speed_milli) / 1000.0))
	if los_val > 0:
		lines.append("@stat:stat_los|Sichtweite|%d" % los_val)
	return lines


static func strip_stat_tags(raw_tip: String) -> String:
	var out: Array[String] = []
	for ln in raw_tip.split("\n"):
		if ln.begins_with("@stat:"):
			var p := ln.substr(6).split("|")
			if p.size() >= 3:
				out.append("%s: %s" % [p[1], p[2]])
			continue
		out.append(ln)
	return "\n".join(out)


static func make_button_style(bg: Color, border: Color, border_w: int = 2, pad_x: int = 12, pad_y: int = 8) -> StyleBoxFlat:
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


static func age_str_to_idx(age_s: String) -> int:
	match age_s:
		"Tool": return 1
		"Bronze": return 2
		"Iron": return 3
		_: return 0
