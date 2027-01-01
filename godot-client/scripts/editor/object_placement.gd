extends RefCounted

const ScenarioDocument := preload("res://scripts/editor/scenario_document.gd")
const EditHistory := preload("res://scripts/editor/edit_history.gd")

var document: ScenarioDocument
var edits: EditHistory


func _init(p_document: ScenarioDocument, p_edits: EditHistory) -> void:
	document = p_document
	edits = p_edits


func place(owner_idx: int, kind: int, tile: Vector2i) -> bool:
	if owner_idx < 0 or owner_idx >= document.data.players.size():
		return false
	var ship := kind == 17
	var dock := kind == 45
	var w := _width(kind)
	var rect := Rect2i(tile - Vector2i.ONE * (w / 2), Vector2i.ONE * w)
	if not Rect2i(0, 0, document.side, document.side).encloses(rect):
		return false
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * document.side + x
			if not dock and ((int(document.data.terrain[i]) in [1, 22]) != ship):
				return false
			if not document.cells.get(i, []).is_empty():
				return false
	var new_obj := [kind, tile.x, tile.y]
	document.data.players[owner_idx].append(new_obj)
	var new_idx: int = int(document.data.players[owner_idx].size()) - 1
	edits.remember({"added_object": Vector2i(owner_idx, new_idx), "obj": new_obj.duplicate()})
	document.protect_starts()
	return true


func remove(which: Vector2i) -> bool:
	var grp: Array = document.data.players[which.x]
	var obj: Array = grp[which.y]
	# Guarantee player retains at least one Town Center (109) or Villager (83)
	var core_count := 0
	for o in grp:
		if int(o[0]) in [83, 109]:
			core_count += 1
	if int(obj[0]) in [83, 109] and core_count <= 1:
		return false
	edits.remember({"removed_object": which, "obj": obj.duplicate()})
	grp.remove_at(which.y)
	document.protect_starts()
	return true


func move(which: Vector2i, tile: Vector2i) -> bool:
	var obj: Array = document.data.players[which.x][which.y]
	var ship := int(obj[0]) == 17
	var width := _width(int(obj[0]))
	var rect := Rect2i(tile - Vector2i.ONE * (width / 2), Vector2i.ONE * width)
	if not Rect2i(0, 0, document.side, document.side).encloses(rect):
		return false
	var level := int(document.data.height[tile.y * document.side + tile.x])
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * document.side + x
			if (int(document.data.terrain[i]) == 1) != ship or not document.cells.get(i, []).is_empty():
				return false
			if width > 1 and (int(document.data.height[i]) != level or int(document.data.terrain[i]) in [3, 4]):
				return false
	for owner in document.data.players.size():
		for j in document.data.players[owner].size():
			if which == Vector2i(owner, j):
				continue
			var other: Array = document.data.players[owner][j]
			var sz_o := _width(int(other[0]))
			var corner := Vector2i(int(other[1]), int(other[2])) - Vector2i.ONE * (sz_o / 2)
			if rect.intersects(Rect2i(corner, Vector2i.ONE * sz_o)):
				return false
	edits.remember({"object": which, "before": obj.duplicate(), "after": [obj[0], tile.x, tile.y]})
	obj[1] = tile.x
	obj[2] = tile.y
	document.protect_starts()
	return true


func _width(kind: int) -> int:
	if kind in [109, 12, 45]:
		return 3
	if kind in [70, 162, 79]:
		return 2
	return 1
