extends RefCounted

const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")

var session: GameSession
var views: SceneViews


func _init(p_session: GameSession, p_views: SceneViews) -> void:
	session = p_session
	views = p_views


func is_tile_explored(tile: Vector2i) -> bool:
	return views.renderer.fog_grid.is_empty() or views.renderer.fog_at(tile.x, tile.y) > 0


func is_tile_visible(tile: Vector2i) -> bool:
	return views.renderer.fog_grid.is_empty() or views.renderer.fog_at(tile.x, tile.y) == 2


func selected_artifact_ids() -> Array[int]:
	var out: Array[int] = []
	for a in session.latest_snapshot.get("artifacts", []):
		if views.renderer.selected_unit_ids.has(int(a["id"])):
			out.append(int(a["id"]))
	return out


func selected_unit_ids_of(kind_name: String) -> Array[int]:
	var out: Array[int] = []
	for u in session.latest_snapshot.get("units", []):
		if views.renderer.selected_unit_ids.has(int(u["id"])) and str(u["kind"]) == kind_name:
			out.append(int(u["id"]))
	return out


func is_idle_worker(unit: Dictionary, local_pid: int) -> bool:
	return int(unit.owner) == local_pid and unit.kind in ["Villager", "FishingBoat"] and bool(unit.get("is_idle", false))


func selected_villager_ids() -> Array[int]:
	return selected_unit_ids_of("Villager")


func touch_resource_hit_radius() -> float:
	return clampf(50.0 / maxf(views.camera.zoom.x, 0.45), 40.0, 74.0)


func touch_unit_hit_radius() -> float:
	return clampf(38.0 / maxf(views.camera.zoom.x, 0.45), 28.0, 62.0)
