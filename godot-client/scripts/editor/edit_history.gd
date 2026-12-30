extends RefCounted

const ScenarioDocument := preload("res://scripts/editor/scenario_document.gd")

signal changed
signal tiles_changed
signal objects_changed(rebuild_list: bool)

var document: ScenarioDocument
var history: Array[Dictionary] = []
var redo_stack: Array[Dictionary] = []


func _init(p_document: ScenarioDocument) -> void:
	document = p_document


func remember(change: Dictionary) -> void:
	history.append(change)
	redo_stack.clear()
	if history.size() > 40:
		history.pop_front()
	changed.emit()


func undo() -> void:
	if history.is_empty():
		return
	var change: Dictionary = history.pop_back()
	if change.has("object"):
		var which: Vector2i = change.object
		var cur: Array = document.data.players[which.x][which.y].duplicate()
		document.data.players[which.x][which.y] = change.before.duplicate()
		redo_stack.append({"object": which, "before": change.before, "after": cur})
		document.protect_starts()
		objects_changed.emit(false)
	elif change.has("added_object"):
		var which: Vector2i = change.added_object
		if which.x < document.data.players.size() and which.y < document.data.players[which.x].size():
			document.data.players[which.x].remove_at(which.y)
		redo_stack.append(change)
		document.protect_starts()
		objects_changed.emit(true)
	elif change.has("removed_object"):
		var which: Vector2i = change.removed_object
		document.data.players[which.x].insert(mini(which.y, document.data.players[which.x].size()), change.obj.duplicate())
		redo_stack.append(change)
		document.protect_starts()
		objects_changed.emit(true)
	else:
		var tiles: Dictionary = change.get("tiles", change)
		var redo_tiles := {}
		for i in tiles:
			redo_tiles[i] = [int(document.data.terrain[i]), int(document.data.height[i]), document.cells.get(i, []).duplicate()]
			document.data.terrain[i] = tiles[i][0]
			document.data.height[i] = tiles[i][1]
			document.cells[i] = tiles[i][2].duplicate()
		redo_stack.append({"tiles": redo_tiles})
		tiles_changed.emit()
	changed.emit()


func redo() -> void:
	if redo_stack.is_empty():
		return
	var change: Dictionary = redo_stack.pop_back()
	if change.has("object"):
		var which: Vector2i = change.object
		var cur: Array = document.data.players[which.x][which.y].duplicate()
		document.data.players[which.x][which.y] = change.after.duplicate()
		history.append({"object": which, "before": cur, "after": change.after})
		document.protect_starts()
		objects_changed.emit(false)
	elif change.has("added_object"):
		var which: Vector2i = change.added_object
		document.data.players[which.x].insert(mini(which.y, document.data.players[which.x].size()), change.obj.duplicate())
		history.append(change)
		document.protect_starts()
		objects_changed.emit(true)
	elif change.has("removed_object"):
		var which: Vector2i = change.removed_object
		if which.x < document.data.players.size() and which.y < document.data.players[which.x].size():
			document.data.players[which.x].remove_at(which.y)
		history.append(change)
		document.protect_starts()
		objects_changed.emit(true)
	else:
		var tiles: Dictionary = change.get("tiles", change)
		var undo_tiles := {}
		for i in tiles:
			undo_tiles[i] = [int(document.data.terrain[i]), int(document.data.height[i]), document.cells.get(i, []).duplicate()]
			document.data.terrain[i] = tiles[i][0]
			document.data.height[i] = tiles[i][1]
			document.cells[i] = tiles[i][2].duplicate()
		history.append({"tiles": undo_tiles})
		tiles_changed.emit()
	changed.emit()
