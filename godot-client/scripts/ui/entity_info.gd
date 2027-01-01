extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const SelectionQueries := preload("res://scripts/ui/selection_queries.gd")

var session: GameSession
var views: SceneViews
var selection: SelectionQueries


func _init(p_session: GameSession, p_views: SceneViews, p_selection: SelectionQueries) -> void:
	session = p_session
	views = p_views
	selection = p_selection


func describe_entity_at(world_pos: Vector2, touch_mode: bool = false) -> String:
	var tile = views.renderer.iso_to_tile_elevated(world_pos)
	# Never leak terrain, hills, units, resources, artifacts, or buildings inside unexplored black shroud!
	if not selection.is_tile_explored(tile):
		var visible: Dictionary = views.renderer.find_nearest_static_resource(world_pos, 0.0, tile)
		return static_resource_tip(visible, touch_mode) if not visible.is_empty() else ""
	var local_team = session.local_player_team()
	var unit_r = selection.touch_unit_hit_radius() if touch_mode else 26.0
	var res_r = selection.touch_resource_hit_radius() if touch_mode else 32.0
	for u in session.latest_snapshot.get("units", []):
		var u_tx := int(floor(float(u["pos_x_milli"]) / 1000.0))
		var u_ty := int(floor(float(u["pos_y_milli"]) / 1000.0))
		var enemy = session.player_team(int(u["owner"])) != local_team
		if enemy and not selection.is_tile_visible(Vector2i(u_tx, u_ty)):
			continue
		var upos = views.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			if not touch_mode:
				views.renderer.hovered_entity = {
					"kind": "unit",
					"id": int(u["id"]),
					"color": Color(1.0, 0.28, 0.22, 0.95) if enemy else Color(0.95, 0.95, 0.45, 0.85),
				}
			var suffix := (" | @enemy:" + L10n.t("ent.enemy") if touch_mode else " | @hint:" + L10n.t("ent.attack_convert_hint")) if enemy else ""
			var extra := ""
			if int(u.get("passengers", 0)) > 0:
				extra += " | " + L10n.t("ent.passengers", [int(u["passengers"])])
			if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
				extra += " | " + L10n.t("ent.carrying", [int(u["carry_amount"]), L10n.resource_name(str(u["carrying"]))])
			if str(u["kind"]) == "Priest":
				extra += " | " + L10n.t("ent.faith", [int(round(float(u.get("faith", 1000)) / 10.0))])
			var uname := L10n.unit_name(str(u["kind"]), str(u.get("unit_tier_key", "")))
			var stance_lbl := L10n.stance_name(str(u.get("stance", "Aggressive")))
			var u_lines: Array[String] = ["%s (%s)%s%s" % [uname, stance_lbl, extra, suffix]]
			u_lines.append_array(UiFormat.format_unit_stat_lines(
				"%d / %d" % [int(u["hp"]), int(u["max_hp"])],
				int(u.get("attack", 0)),
				int(u.get("armor", 0)),
				int(u.get("ranged_armor", 0)),
				int(u.get("reload_ms", 0)),
				int(u.get("range_milli", 0)),
				int(u.get("speed_milli", 0))
			))
			var res_txt := "\n".join(u_lines)
			return UiFormat.strip_stat_tags(res_txt) if touch_mode else res_txt

	# 1. Dynamic resources (wildlife, fish, whales, farms — tiny list!)
	for r in session.latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
		var sp := str(r.get("sprite", ""))
		var r_is_hunt := bool(r.get("is_huntable", false))
		if (r_is_hunt and not selection.is_tile_visible(r_tile)) or (not r_is_hunt and not selection.is_tile_explored(r_tile)):
			continue
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos = views.renderer.tile_to_iso_elevated(rx, ry)
		var is_farm_hit := sp == "ResourceFarmPlot" and absi(tile.x - int(rt["x"])) <= 1 and absi(tile.y - int(rt["y"])) <= 1
		if is_farm_hit or rpos.distance_to(world_pos) <= res_r or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
			var r_alive := bool(r.get("alive", false))
			if not touch_mode and sp != "ResourceTreeStump":
				var is_predator := r_alive and sp in ["ResourceLion", "ResourceCrocodile", "ResourceElephant"]
				views.renderer.hovered_entity = {
					"kind": "resource",
					"id": int(r["id"]),
					"color": Color(1.0, 0.34, 0.22, 0.95) if is_predator else Color(1.0, 0.86, 0.28, 0.92),
				}
			return format_resource_hover_desc(int(r["id"]), sp, str(r.get("kind", "")), int(r.get("remaining", 0)), r_alive, int(r.get("hp", 0)), int(r.get("max_hp", 0)))

	# 2. Static resources via O(1) spatial chunk lookup (eliminates 5,000+ per-frame tree scan on huge maps!)
	var sr = views.renderer.find_nearest_static_resource(world_pos, res_r, tile)
	if not sr.is_empty():
		return static_resource_tip(sr, touch_mode)

	for a in session.latest_snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		if not selection.is_tile_explored(Vector2i(int(floor(ax)), int(floor(ay)))):
			continue
		var apos = views.renderer.tile_to_iso_elevated(ax, ay)
		if apos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				views.renderer.hovered_entity = {"kind": "artifact", "id": int(a["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var a_owner = a.get("owner", null)
			if a_owner == null:
				return L10n.t("ent.artifact_neutral")
			var owner_pid := int(a_owner)
			var owner_name := L10n.t("ent.player_n", [owner_pid + 1])
			for p in session.latest_snapshot.get("players", []):
				if int(p["player_id"]) == owner_pid:
					owner_name = str(p.get("username", owner_name))
					break
			if owner_pid == session.bridge.get_local_player_id():
				return L10n.t("ent.artifact_own", [owner_name])
			return L10n.t("ent.artifact_other", [owner_name])

	for rn in session.latest_snapshot.get("ruins", []):
		var rnt: Dictionary = rn["tile"]
		var rnpos = views.renderer.tile_to_iso_elevated(float(rnt["x"]) + 0.5, float(rnt["y"]) + 0.5)
		if rnpos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				views.renderer.hovered_entity = {"kind": "ruin", "id": int(rn["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var rn_owner = rn.get("owner", null)
			if rn_owner == null:
				return L10n.t("ent.ruin_neutral")
			var r_pid := int(rn_owner)
			var r_name := L10n.t("ent.player_n", [r_pid + 1])
			for p in session.latest_snapshot.get("players", []):
				if int(p["player_id"]) == r_pid:
					r_name = str(p.get("username", r_name))
					break
			return L10n.t("ent.ruin_owner", [r_name])

	for b in session.latest_snapshot.get("buildings", []):
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos = views.renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var enemy = session.player_team(int(b["owner"])) != local_team
			if not touch_mode:
				views.renderer.hovered_entity = {
					"kind": "building",
					"id": int(b["id"]),
					"color": Color(1.0, 0.28, 0.22, 0.95) if enemy else Color(0.95, 0.90, 0.35, 0.85),
				}
			var hint := ""
			if not touch_mode:
				hint = " | @hint:" + L10n.t("ent.attack_hint") if enemy else (" | @hint:" + L10n.t("ent.repair_hint") if int(b["hp"]) < int(b["max_hp"]) else "")
			elif enemy:
				hint = " | @enemy:" + L10n.t("ent.enemy")
			var b_txt := "%s (HP %d/%d)%s" % [L10n.building_name(str(b["kind"])), int(b["hp"]), int(b["max_hp"]), hint]
			return UiFormat.strip_stat_tags(b_txt) if touch_mode else b_txt

	var ttype = views.renderer.tile_type_at(tile.x, tile.y)
	if ttype == 5:
		return L10n.t("ent.shallows")

	var elev = views.renderer.elevation_at(tile.x, tile.y)
	if elev > 0:
		return L10n.t("ent.hill", [elev])

	return ""


func format_resource_hover_desc(r_id: int, sp: String, r_kind: String, fallback_rem: int, r_alive: bool, r_hp: int, r_mhp: int) -> String:
	var live_rem = session.bridge.get_resource_remaining(r_id)
	var rem = live_rem if live_rem >= 0 else fallback_rem
	match sp:
		"ResourceBerryBush": return L10n.t("ent.res.berry", [rem])
		"ResourceGazelle":
			return L10n.t("ent.res.gazelle_alive", [r_hp, r_mhp, rem]) if r_alive else L10n.t("ent.res.gazelle_dead", [rem])
		"ResourceElephant":
			return L10n.t("ent.res.elephant_alive", [r_hp, r_mhp, rem]) if r_alive else L10n.t("ent.res.elephant_dead", [rem])
		"ResourceLion":
			return L10n.t("ent.res.lion_alive", [r_hp, r_mhp, rem]) if r_alive else L10n.t("ent.res.lion_dead", [rem])
		"ResourceCrocodile":
			return L10n.t("ent.res.croc_alive", [r_hp, r_mhp, rem]) if r_alive else L10n.t("ent.res.croc_dead", [rem])
		"ResourceFish": return L10n.t("ent.res.fish", [rem])
		"ResourceWhale": return L10n.t("ent.res.whale", [rem])
		"ResourceFarmPlot": return L10n.t("ent.res.farm", [rem])
		"ResourceTree": return L10n.t("ent.res.tree", [rem])
		"ResourceTreeStump": return L10n.t("ent.res.stump")
		"ResourceGoldMine": return L10n.t("ent.res.gold", [rem])
		"ResourceStoneMine": return L10n.t("ent.res.stone", [rem])
		_: return "%s (%d)" % [L10n.resource_name(r_kind), rem]


func static_resource_tip(sr: Dictionary, touch_mode: bool) -> String:
	var sr_sp := str(sr.get("sprite", ""))
	var sr_id := int(sr.get("id", -1))
	if not touch_mode and sr_sp != "ResourceTreeStump" and sr_id >= 0:
		views.renderer.hovered_entity = {
			"kind": "resource",
			"id": sr_id,
			"color": Color(1.0, 0.86, 0.28, 0.92),
		}
	return format_resource_hover_desc(sr_id, sr_sp, str(sr.get("kind", "")), int(sr.get("remaining", 0)), false, 0, 0)
