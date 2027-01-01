extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const ScenarioDocument := preload("res://scripts/editor/scenario_document.gd")

const COLORS := {
	0: "91a458", 1: "245a8b", 2: "dbbc79", 3: "70afc3", 4: "70afc3",
	6: "cfac6d", 10: "315735", 11: "9c8353", 13: "46622e", 19: "305536", 20: "476a33", 22: "133262",
}
const MARKERS := {
	59: "e56352", 66: "ffde42", 102: "ddd9cd", 53: "97e4ff", 52: "97e4ff",
	80: "79bfc8", 365: "1c4529", 366: "1c4529", 367: "1c4529",
	65: "f3b46b", 48: "bba592", 126: "d9843b", 1: "4f8f52", 158: "d6d2c4", 159: "67e8f9",
	# Original 1997 Gaia Class 14 decorations
	168: "5d8a3c", 167: "5d8a3c", 170: "5d8a3c", 171: "5d8a3c", 172: "5d8a3c",
	173: "5d8a3c", 174: "5d8a3c", 175: "5d8a3c", 176: "5d8a3c", 177: "5d8a3c",
	178: "a89852", 179: "a89852", 180: "a89852",
	164: "3b7d3b", 165: "3b7d3b", 166: "3b7d3b", 169: "3b7d3b",
	181: "e8e2d0", 182: "e8e2d0", 183: "e8e2d0", 106: "e8e2d0",
	191: "6e583c", 187: "6e583c", 188: "6e583c", 189: "6e583c", 190: "6e583c",
	186: "8f8578", 304: "8f8578", 305: "8f8578", 306: "8f8578",
	307: "7d8476", 184: "7d8476", 314: "8c8b85", 332: "7c766d",
	343: "6b4e34",
	340: "b8aa8c", 28: "b8aa8c", 54: "b8aa8c", 55: "b8aa8c", 29: "a68b60", 30: "a68b60",
}

var entries: Array[Dictionary] = []


## Public Interface: Register or override a custom brush in the editor toolbar.
func register_brush(id: String, spec: Dictionary) -> void:
	var entry := {
		"id": id,
		"label": str(spec.get("label", id)),
		"kind": str(spec.get("kind", "terrain")),
		"terrain": int(spec.get("terrain", -1)),
		"object": int(spec.get("object", 0)),
		"elev_delta": int(spec.get("elev_delta", 0)),
		"color": spec.get("color", Color("82734e")),
	}
	for i in range(entries.size()):
		if str(entries[i]["id"]) == id:
			entries[i] = entry
			return
	entries.append(entry)


## Public Interface: Return all registered brushes.
func get_registered_brushes() -> Array[Dictionary]:
	if entries.is_empty():
		init_defaults()
	var out: Array[Dictionary] = []
	for b in entries:
		out.append(b.duplicate(true))
	return out


func init_defaults() -> void:
	entries.clear()
	var defs: Array[Dictionary] = [
		{"id": "grass", "label": "Gras", "kind": "terrain", "terrain": 0, "object": 0, "color": Color(COLORS[0])},
		{"id": "water", "label": "Wasser", "kind": "terrain", "terrain": 1, "object": 0, "color": Color(COLORS[1])},
		{"id": "sand", "label": "Sand", "kind": "terrain", "terrain": 6, "object": 0, "color": Color(COLORS[6])},
		{"id": "shallows", "label": "Furt", "kind": "terrain", "terrain": 4, "object": 80, "color": Color(COLORS[4])},
		{"id": "forest", "label": "Wald", "kind": "terrain", "terrain": 10, "object": 365, "color": Color(COLORS[10])},
		{"id": "berries", "label": "Beeren", "kind": "gaia", "terrain": -1, "object": 59, "color": Color(MARKERS[59])},
		{"id": "gold", "label": "Gold", "kind": "gaia", "terrain": -1, "object": 66, "color": Color(MARKERS[66])},
		{"id": "stone", "label": "Stein", "kind": "gaia", "terrain": -1, "object": 102, "color": Color(MARKERS[102])},
		{"id": "fish", "label": "Fisch", "kind": "gaia", "terrain": 1, "object": 53, "color": Color(MARKERS[53])},
		{"id": "clear", "label": "Entfernen", "kind": "clear", "terrain": -1, "object": 0, "color": Color("6a7280")},
		{"id": "dirt", "label": "Erde / Steppe", "kind": "terrain", "terrain": 11, "object": 0, "color": Color(COLORS[11])},
		{"id": "elev_up", "label": "Höhe +1 (Hügel)", "kind": "elev", "terrain": -1, "object": 0, "elev_delta": 1, "color": Color("d4c49a")},
		{"id": "elev_down", "label": "Höhe −1 (Tal)", "kind": "elev", "terrain": -1, "object": 0, "elev_delta": -1, "color": Color("6b624b")},
		{"id": "elev_flat", "label": "Ebnen (Höhe 0)", "kind": "elev", "terrain": -1, "object": 0, "elev_delta": -99, "color": Color("9b9582")},
		{"id": "gazelle", "label": "Gazelle", "kind": "gaia", "terrain": -1, "object": 65, "color": Color(MARKERS[65])},
		{"id": "elephant", "label": "Elefant", "kind": "gaia", "terrain": -1, "object": 48, "color": Color(MARKERS[48])},
		{"id": "lion", "label": "Löwe", "kind": "gaia", "terrain": -1, "object": 126, "color": Color(MARKERS[126])},
		{"id": "ruin", "label": "Ruine", "kind": "gaia", "terrain": -1, "object": 158, "color": Color(MARKERS[158])},
		{"id": "artifact", "label": "Artefakt", "kind": "gaia", "terrain": -1, "object": 159, "color": Color(MARKERS[159])},
		{"id": "crocodile", "label": "Krokodil", "kind": "gaia", "terrain": -1, "object": 1, "color": Color(MARKERS[1])},
		{"id": "decor_grass", "label": "Deko: Grasbüschel", "kind": "gaia", "terrain": -1, "object": 168, "variants": [168, 167, 170, 171, 172, 173, 174, 175, 176, 177], "color": Color(MARKERS[168])},
		{"id": "decor_desert", "label": "Deko: Wüstenstrauch", "kind": "gaia", "terrain": -1, "object": 178, "variants": [178, 179, 180], "color": Color(MARKERS[178])},
		{"id": "decor_cactus", "label": "Deko: Kaktus", "kind": "gaia", "terrain": -1, "object": 164, "variants": [164, 165, 166, 169], "color": Color(MARKERS[164])},
		{"id": "decor_bones", "label": "Deko: Skelett / Knochen", "kind": "gaia", "terrain": -1, "object": 181, "variants": [181, 182, 183, 106], "color": Color(MARKERS[181])},
		{"id": "decor_crack", "label": "Deko: Bodenriss", "kind": "gaia", "terrain": -1, "object": 191, "variants": [191, 187, 188, 189, 190], "color": Color(MARKERS[191])},
		{"id": "decor_rock", "label": "Deko: Felsen", "kind": "gaia", "terrain": -1, "object": 186, "variants": [186, 304, 307, 184, 314, 332], "color": Color(MARKERS[186])},
		{"id": "decor_dead_tree", "label": "Deko: Toter Baum", "kind": "gaia", "terrain": -1, "object": 343, "color": Color(MARKERS[343])},
		{"id": "decor_path", "label": "Deko: Stein-/Erdpfad", "kind": "gaia", "terrain": -1, "object": 340, "variants": [340, 28, 54, 55, 29, 30], "color": Color(MARKERS[340])},
		{"id": "deep_water", "label": "Tiefwasser", "kind": "terrain", "terrain": 22, "object": 0, "color": Color(COLORS[22])},
	]
	for d in defs:
		d["label"] = L10n.t("brush." + str(d["id"]), [], str(d["label"]))
		entries.append(d)


## Paints a brush (index into `entries`) with radius `r` (0=1x1, 1=3x3, 2=5x5, 3=7x7).
func paint(document: ScenarioDocument, stroke: Dictionary, center: Vector2i, tool: int, r: int) -> bool:
	if entries.is_empty():
		init_defaults()
	if tool < 0 or tool >= entries.size():
		return false
	var spec: Dictionary = entries[tool]
	var kind: String = str(spec["kind"])
	var terr: int = int(spec["terrain"])
	var obj_id: int = int(spec["object"])
	var variants: Array = spec.get("variants", [])
	var elev_delta: int = int(spec.get("elev_delta", 0))

	for y in range(maxi(0, center.y - r), mini(document.side, center.y + r + 1)):
		for x in range(maxi(0, center.x - r), mini(document.side, center.x + r + 1)):
			var i := y * document.side + x
			if document.protected_cells.has(i):
				continue
			if not stroke.has(i):
				stroke[i] = [int(document.data.terrain[i]), int(document.data.height[i]), document.cells.get(i, []).duplicate()]
			if kind == "elev":
				if int(document.data.terrain[i]) in [1, 4, 22]:
					document.data.height[i] = 0
				elif elev_delta <= -90:
					document.data.height[i] = 0
				else:
					document.data.height[i] = clampi(int(document.data.height[i]) + elev_delta, 0, 8)
				continue
			if terr >= 0:
				document.data.terrain[i] = terr
			elif int(document.data.terrain[i]) in [1, 4, 10, 22]:
				document.data.terrain[i] = 0
			if int(document.data.terrain[i]) in [1, 4, 22]:
				document.data.height[i] = 0
			if obj_id == 0:
				document.cells[i] = []
			elif not variants.is_empty():
				document.cells[i] = [int(variants[posmod(x * 7 + y * 13, variants.size())])]
			else:
				document.cells[i] = [obj_id]
	return true
