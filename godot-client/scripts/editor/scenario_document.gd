extends RefCounted

## Mutable scenario data. No dependency on widgets, file dialogs or the scene tree.
const VALID_SIDES := [48, 72, 96, 120, 144, 200]
const GOALS := {
	"Standard": "Normale Siegbedingung",
	"Bronze": "Zuerst Bronzezeit erreichen",
	"Iron": "Zuerst Eisenzeit erreichen",
	"Food": "5.000 Nahrung sammeln",
	"Gold": "2.000 Gold sammeln",
	"Kills": "20 Gegner besiegen",
}

var data: Dictionary = {}
var source_id: String = ""
var side: int = 96
var rules: Array = []
var protected_cells := {}
var cells := {}


## Public Interface: Create a clean, Rust-valid blank scenario dictionary (48..200, 2..8 players).
static func create_blank_template(side_len: int = 96, player_count: int = 2, base_terrain: int = 0, title: String = "Neue Karte") -> Dictionary:
	var s := side_len if side_len in VALID_SIDES else 96
	var pcount := clampi(player_count, 2, 8)
	var total := s * s
	var terrain := PackedInt32Array()
	terrain.resize(total)
	terrain.fill(base_terrain)
	var height := PackedInt32Array()
	height.resize(total)
	height.fill(0)

	var players: Array = []
	var stockpiles: Array = []
	var cameras: Array = []
	var gaia: Array = []
	var cx := float(s) * 0.5
	var cy := float(s) * 0.5
	var ring_r := float(s) * 0.32

	for i in range(pcount):
		var ang := TAU * float(i) / float(pcount) - PI * 0.25
		var px := clampi(int(round(cx + cos(ang) * ring_r)), 8, s - 9)
		var py := clampi(int(round(cy + sin(ang) * ring_r)), 8, s - 9)
		# Ensure dry land island around start if base_terrain is Water (1)
		if base_terrain == 1:
			for dy in range(-8, 9):
				for dx in range(-8, 9):
					if dx * dx + dy * dy <= 58:
						var tx := clampi(px + dx, 1, s - 2)
						var ty := clampi(py + dy, 1, s - 2)
						terrain[ty * s + tx] = 0 if (dx * dx + dy * dy <= 42) else 6
		var group: Array = [
			[109, px, py],
			[83, clampi(px + 2, 1, s - 2), clampi(py + 2, 1, s - 2)],
			[83, clampi(px - 2, 1, s - 2), clampi(py + 2, 1, s - 2)],
			[83, clampi(px, 1, s - 2), clampi(py + 3, 1, s - 2)],
		]
		players.append(group)
		stockpiles.append([200, 200, 0, 0])
		cameras.append([px, py])
		# Starter resources near each base (berries, gold, stone, small wood cluster)
		for bo in [Vector2i(4, -3), Vector2i(5, -3), Vector2i(4, -2), Vector2i(5, -2)]:
			gaia.append([59, clampi(px + bo.x, 1, s - 2), clampi(py + bo.y, 1, s - 2)])
		for go in [Vector2i(-5, -3), Vector2i(-6, -3), Vector2i(-5, -2)]:
			gaia.append([66, clampi(px + go.x, 1, s - 2), clampi(py + go.y, 1, s - 2)])
		for so in [Vector2i(-5, 4), Vector2i(-4, 4)]:
			gaia.append([102, clampi(px + so.x, 1, s - 2), clampi(py + so.y, 1, s - 2)])
		for wo in [Vector2i(5, 4), Vector2i(6, 4), Vector2i(5, 5), Vector2i(6, 5), Vector2i(7, 5)]:
			var wx := clampi(px + wo.x, 1, s - 2)
			var wy := clampi(py + wo.y, 1, s - 2)
			terrain[wy * s + wx] = 10
			gaia.append([365, wx, wy])

	return {
		"title": title,
		"source": "",
		"side": s,
		"goal": "Standard",
		"triggers": [],
		"terrain": Array(terrain),
		"height": Array(height),
		"gaia": gaia,
		"players": players,
		"stockpiles": stockpiles,
		"diplomacy": [],
		"cameras": cameras,
	}


func validate_scenario(title: String) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	if side not in VALID_SIDES:
		errors.append("Ungültige Kartengröße %d (erlaubt: 48, 72, 96, 120, 144, 200)." % side)
	var n := side * side
	if data.get("terrain", []).size() != n:
		errors.append("Terrain-Länge stimmt nicht mit %d×%d überein." % [side, side])
	if data.get("height", []).size() != n:
		errors.append("Höhenkarten-Länge stimmt nicht mit %d×%d überein." % [side, side])
	else:
		for h in data.height:
			if int(h) < 0 or int(h) > 8:
				errors.append("Höhenwert außerhalb 0..8 gefunden.")
				break
	var players_arr: Array = data.get("players", [])
	if players_arr.size() < 2 or players_arr.size() > 8:
		errors.append("Spieleranzahl muss zwischen 2 und 8 liegen (aktuell: %d)." % players_arr.size())
	for pi in range(players_arr.size()):
		var grp: Array = players_arr[pi]
		var has_core := false
		for obj in grp:
			var k := int(obj[0])
			var ox := int(obj[1])
			var oy := int(obj[2])
			if k in [83, 109]:
				has_core = true
			if ox < 0 or ox >= side or oy < 0 or oy >= side:
				errors.append("Spieler %d hat Objekt außerhalb der Karte (%d,%d)." % [pi + 1, ox, oy])
		if not has_core:
			errors.append("Spieler %d benötigt mindestens ein Dorfzentrum oder einen Arbeiter." % (pi + 1))
	if rules.size() > 24:
		errors.append("Maximal 24 Regeln erlaubt (aktuell: %d)." % rules.size())
	if title.strip_edges().is_empty():
		warnings.append("Kein Kartentitel gesetzt.")
	var gaia_count := 0
	for k in cells:
		gaia_count += cells[k].size()
	if gaia_count == 0:
		warnings.append("Keine Rohstoffe/Wälder (Gaia) auf der Karte platziert.")
	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"stats": {
			"side": side,
			"players": players_arr.size(),
			"gaia": gaia_count,
			"triggers": rules.size(),
		},
	}


func export_scenario_dict(title: String, goal_key: String) -> Dictionary:
	var out := data.duplicate(true)
	out["side"] = side
	out["title"] = title
	if str(out["title"]).is_empty():
		out["title"] = "Eigene Karte"
	out["source"] = source_id
	out["terrain"] = Array(PackedInt32Array(data.terrain))
	out["height"] = Array(PackedInt32Array(data.height))
	var p_clean: Array = []
	for group in data.players:
		var g_clean: Array = []
		for obj in group:
			g_clean.append(Array(PackedInt32Array(obj)))
		p_clean.append(g_clean)
	out["players"] = p_clean
	var sp_clean: Array = []
	for sp in data.get("stockpiles", []):
		if sp is Array and sp.size() >= 4:
			sp_clean.append([int(sp[0]), int(sp[1]), int(sp[2]), int(sp[3])])
	if sp_clean.size() == p_clean.size():
		out["stockpiles"] = sp_clean
	out["goal"] = goal_key
	var trig_clean: Array = []
	for r in rules:
		trig_clean.append({
			"slot": int(r.slot),
			"condition": str(r.condition),
			"threshold": int(r.threshold),
			"effect": str(r.effect),
			"amount": int(r.amount),
		})
	out["triggers"] = trig_clean
	var gaia_out: Array = []
	for i in cells:
		for kind in cells[i]:
			gaia_out.append([int(kind), int(i) % side, int(i) / side])
	out["gaia"] = gaia_out
	return out


func load_template(template: Dictionary) -> void:
	data = template.duplicate(true)
	side = int(data.get("side", 96))
	source_id = str(data.get("source", "")).get_file()
	cells.clear()
	rules.clear()
	for o in data.get("gaia", []):
		var key := int(o[2]) * side + int(o[1])
		if not cells.has(key):
			cells[key] = []
		cells[key].append(int(o[0]))
	# Normalize stockpiles so every player slot has [food, wood, gold, stone]
	var sp: Array = data.get("stockpiles", [])
	if sp.size() < data.players.size():
		var fixed_sp: Array = []
		for i in range(data.players.size()):
			if i < sp.size() and sp[i] is Array and sp[i].size() >= 4:
				fixed_sp.append([int(sp[i][0]), int(sp[i][1]), int(sp[i][2]), int(sp[i][3])])
			else:
				fixed_sp.append([200, 200, 0, 0])
		data["stockpiles"] = fixed_sp
	for rule in data.get("triggers", []):
		rules.append({
			"slot": int(rule.slot),
			"condition": str(rule.condition),
			"threshold": int(rule.threshold),
			"effect": str(rule.effect),
			"amount": int(rule.amount),
		})
	protect_starts()


func protect_starts() -> void:
	protected_cells.clear()
	for group in data.players:
		for o in group:
			var x := int(o[1])
			var y := int(o[2])
			for row in range(maxi(0, y - 2), mini(side, y + 3)):
				for col in range(maxi(0, x - 2), mini(side, x + 3)):
					protected_cells[row * side + col] = true
