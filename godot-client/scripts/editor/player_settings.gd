extends RefCounted

## Keeps player selectors, starting resources and per-player rules in sync.
const EditorView := preload("res://scripts/editor/editor_view.gd")
const ScenarioDocument := preload("res://scripts/editor/scenario_document.gd")

var view: EditorView
var document: ScenarioDocument


func _init(p_view: EditorView, p_document: ScenarioDocument) -> void:
	view = p_view
	document = p_document
	view.stock_owner_changed.connect(refresh_stockpile_inputs)
	view.stock_changed.connect(_on_stockpile_changed)
	view.rule_requested.connect(add_rule)


static func rule_label(rule: Dictionary) -> String:
	var reward := "Teamsieg" if rule.effect == "Victory" else "+%d %s" % [rule.amount, EditorView.EFFECTS[rule.effect]]
	return "%s ≥ %d → %s" % [EditorView.CONDITIONS[rule.condition], rule.threshold, reward]


func rebuild_formation_list() -> void:
	if view.formation == null:
		return
	var prev := view.formation.selected
	view.formation.clear()
	view.formation.add_item("Gelände und Rohstoffe")
	view.formation.set_item_metadata(0, Vector2i(-1, -1))
	var labels := {
		109: "Dorfzentrum", 83: "Arbeiter", 70: "Haus", 162: "Haus",
		299: "Späher", 17: "Transporter", 12: "Kaserne", 79: "Turm", 45: "Hafen",
	}
	for owner in document.data.players.size():
		var counts := {}
		for j in document.data.players[owner].size():
			var kind := int(document.data.players[owner][j][0])
			var lname: String = labels.get(kind, "Obj #%d" % kind)
			counts[lname] = counts.get(lname, 0) + 1
			view.formation.add_item("Spieler %d · %s %d" % [owner + 1, lname, counts[lname]])
			view.formation.set_item_metadata(view.formation.item_count - 1, Vector2i(owner, j))
	view.formation.selected = clampi(prev, 0, view.formation.item_count - 1)
	if view.brush != null:
		view.brush.disabled = (view.formation.selected != 0) or view.place_mode
	if view.radius != null:
		view.radius.disabled = (view.formation.selected != 0) or view.place_mode


func rebuild_player_selectors() -> void:
	var pcount: int = document.data.players.size()
	if view._place_owner_opt != null:
		var prev := view._place_owner_opt.selected
		view._place_owner_opt.clear()
		for i in range(pcount):
			view._place_owner_opt.add_item("Spieler %d" % (i + 1))
		view._place_owner_opt.selected = clampi(prev, 0, maxi(pcount - 1, 0))
	if view._stock_owner_opt != null:
		var prev2 := view._stock_owner_opt.selected
		view._stock_owner_opt.clear()
		for i in range(pcount):
			view._stock_owner_opt.add_item("Spieler %d" % (i + 1))
		view._stock_owner_opt.selected = clampi(prev2, 0, maxi(pcount - 1, 0))
	if view.rule_slot != null:
		var prev3 := view.rule_slot.selected
		view.rule_slot.clear()
		view.rule_slot.add_item("Alle Spieler einzeln")
		for i in range(pcount):
			view.rule_slot.add_item("Spieler %d" % (i + 1))
		view.rule_slot.selected = clampi(prev3, 0, pcount)


func refresh_stockpile_inputs() -> void:
	if view._stock_owner_opt == null or view._stock_spins.size() < 4:
		return
	var pi := clampi(view._stock_owner_opt.selected, 0, maxi(document.data.players.size() - 1, 0))
	var sp: Array = document.data.get("stockpiles", [])
	var row: Array = sp[pi] if pi < sp.size() else [200, 200, 0, 0]
	for i in range(4):
		view._stock_spins[i].set_value_no_signal(float(row[i]))


func _on_stockpile_changed(res_idx: int, value: int) -> void:
	if view._stock_owner_opt == null:
		return
	var pi := clampi(view._stock_owner_opt.selected, 0, maxi(document.data.players.size() - 1, 0))
	var sp: Array = document.data.get("stockpiles", [])
	while sp.size() <= pi:
		sp.append([200, 200, 0, 0])
	sp[pi][res_idx] = maxi(0, value)
	document.data["stockpiles"] = sp


func add_rule() -> void:
	if document.rules.size() >= 24:
		view.status.text = "Maximal 24 Regeln pro Karte."
		return
	document.rules.append({
		"slot": view.rule_slot.selected,
		"condition": EditorView.CONDITIONS.keys()[view.rule_condition.selected],
		"threshold": int(view.rule_threshold.value),
		"effect": EditorView.EFFECTS.keys()[view.rule_effect.selected],
		"amount": int(view.rule_amount.value) if view.rule_effect.selected else 0,
	})
	refresh_rules()
	view._apply_editor_layout()


func refresh_rules() -> void:
	if view.rule_toggle == null or view.rule_list == null:
		return
	view.rule_toggle.text = "Eigene Regeln (%d)  ▾" % document.rules.size()
	for child in view.rule_list.get_children():
		child.queue_free()
	for i in document.rules.size():
		var row := HBoxContainer.new()
		view.rule_list.add_child(row)
		var slot_i := clampi(int(document.rules[i].slot), 0, maxi(view.rule_slot.item_count - 1, 0))
		var who := view.rule_slot.get_item_text(slot_i) if view.rule_slot.item_count > 0 else "Alle"
		var lbl := view._label(row, who + "\n" + rule_label(document.rules[i]))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var remove := Button.new()
		remove.text = "×"
		remove.tooltip_text = "Regel entfernen"
		remove.set_meta("_square_btn", true)
		remove.custom_minimum_size = Vector2(34, 34)
		remove.pressed.connect(remove_rule.bind(i))
		row.add_child(remove)


func remove_rule(index: int) -> void:
	document.rules.remove_at(index)
	refresh_rules()
	view._apply_editor_layout()
