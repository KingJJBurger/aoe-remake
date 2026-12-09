class_name IsoRenderer
extends Node2D

## Frustum-culled isometric pixel-art renderer (OpenGL 3 / Compatibility friendly).
## Reads ONLY immutable snapshots from `AoeGameBridge`; zero simulation state lives here.

const TILE_W := 64.0
const TILE_H := 32.0
const HALF_W := 32.0
const HALF_H := 16.0

var bridge: AoeGameBridge
var theme_loader: ThemeLoader
var camera: Camera2D

var map_width: int = 0
var map_height: int = 0
var map_tiles: PackedByteArray = PackedByteArray()
var snapshot: Dictionary = {}
var selected_unit_ids: Array[int] = []
var drag_box_active: bool = false
var drag_box_rect: Rect2 = Rect2()


static func tile_to_iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * HALF_W, (tx + ty) * HALF_H)


static func iso_to_tile(world_pos: Vector2) -> Vector2i:
	var tx: float = (world_pos.x / HALF_W + world_pos.y / HALF_H) * 0.5
	var ty: float = (world_pos.y / HALF_H - world_pos.x / HALF_W) * 0.5
	return Vector2i(int(floor(tx)), int(floor(ty)))


func set_map_data(w: int, h: int, tiles: PackedByteArray) -> void:
	map_width = w
	map_height = h
	map_tiles = tiles
	queue_redraw()


func update_snapshot(new_snapshot: Dictionary) -> void:
	snapshot = new_snapshot
	queue_redraw()


func _draw() -> void:
	if bridge == null or theme_loader == null or map_width <= 0 or map_height <= 0:
		return

	# Frustum-cull visible tile bounding box for high FPS on XL (256x256) maps and older GPUs
	var vis_rect := _visible_world_rect()
	var corners := [
		iso_to_tile(vis_rect.position),
		iso_to_tile(vis_rect.position + Vector2(vis_rect.size.x, 0)),
		iso_to_tile(vis_rect.position + Vector2(0, vis_rect.size.y)),
		iso_to_tile(vis_rect.position + vis_rect.size),
	]
	var min_x: int = clampi(mini(mini(corners[0].x, corners[1].x), mini(corners[2].x, corners[3].x)) - 2, 0, map_width - 1)
	var max_x: int = clampi(maxi(maxi(corners[0].x, corners[1].x), maxi(corners[2].x, corners[3].x)) + 2, 0, map_width - 1)
	var min_y: int = clampi(mini(mini(corners[0].y, corners[1].y), mini(corners[2].y, corners[3].y)) - 2, 0, map_height - 1)
	var max_y: int = clampi(maxi(maxi(corners[0].y, corners[1].y), maxi(corners[2].y, corners[3].y)) + 2, 0, map_height - 1)

	# 1. Draw visible isometric ground tiles
	for ty in range(min_y, max_y + 1):
		var row_off := ty * map_width
		for tx in range(min_x, max_x + 1):
			var tid: int = map_tiles[row_off + tx]
			var entry := theme_loader.get_tile_texture(bridge, tid)
			if entry.is_empty():
				continue
			var pivot: Vector2 = entry["pivot"]
			var screen_pos: Vector2 = tile_to_iso(float(tx), float(ty)) - pivot
			draw_texture(entry["texture"], screen_pos)

	if snapshot.is_empty():
		return

	# Build player color lookup
	var player_colors: Dictionary = {}
	for p in snapshot.get("players", []):
		player_colors[int(p["player_id"])] = p.get("color_rgb", [200, 200, 200])

	# 2. Draw resources (culled)
	for r in snapshot.get("resources", []):
		var t: Dictionary = r["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x or tx > max_x or ty < min_y or ty > max_y:
			continue
		var sprite_id := _sprite_enum_to_id(str(r["sprite"]))
		var entry := theme_loader.get_sprite_texture(bridge, sprite_id, [180, 180, 180])
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var pos: Vector2 = tile_to_iso(float(tx) + 0.5, float(ty) + 0.5) - pivot
			draw_texture(entry["texture"], pos)

	# 3. Draw buildings (culled)
	for b in snapshot.get("buildings", []):
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 3 or tx > max_x + 3 or ty < min_y - 3 or ty > max_y + 3:
			continue
		var fp := float(b.get("footprint", 2))
		var col: Array = player_colors.get(int(b["owner"]), [200, 200, 200])
		var sprite_id := _sprite_enum_to_id(str(b["sprite"]))
		var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var pos: Vector2 = tile_to_iso(float(tx) + fp * 0.5, float(ty) + fp * 0.5) - pivot
			draw_texture(entry["texture"], pos)
			_draw_hp_bar(pos + Vector2(12, 4), 40.0, int(b["hp"]), int(b["max_hp"]))

	# 4. Draw units + selection circles
	for u in snapshot.get("units", []):
		var ux: float = float(u["pos_x_milli"]) / 1000.0
		var uy: float = float(u["pos_y_milli"]) / 1000.0
		if ux < min_x - 2 or ux > max_x + 2 or uy < min_y - 2 or uy > max_y + 2:
			continue
		var uid: int = int(u["id"])
		var world_p := tile_to_iso(ux, uy)
		if selected_unit_ids.has(uid):
			draw_arc(world_p, 11.0, 0.0, TAU, 16, Color(0.2, 1.0, 0.35), 1.5)
		var col: Array = player_colors.get(int(u["owner"]), [200, 200, 200])
		var sprite_id := _sprite_enum_to_id(str(u["sprite"]))
		var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			draw_texture(entry["texture"], world_p - pivot)
			_draw_hp_bar(world_p + Vector2(-10, -32), 20.0, int(u["hp"]), int(u["max_hp"]))

	# 5. Box-select rectangle
	if drag_box_active:
		draw_rect(drag_box_rect, Color(0.25, 0.9, 0.35, 0.18), true)
		draw_rect(drag_box_rect, Color(0.35, 1.0, 0.45, 0.9), false, 1.5)


func _draw_hp_bar(pos: Vector2, width: float, hp: int, max_hp: int) -> void:
	if max_hp <= 0 or hp >= max_hp:
		return
	var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
	draw_rect(Rect2(pos, Vector2(width, 3.0)), Color(0.15, 0.05, 0.05), true)
	draw_rect(Rect2(pos, Vector2(width * ratio, 3.0)), Color(0.2, 0.9, 0.25), true)


func _visible_world_rect() -> Rect2:
	if camera == null:
		return Rect2(-640, -360, 1280, 720)
	var vp_size := get_viewport_rect().size / camera.zoom
	return Rect2(camera.position - vp_size * 0.5, vp_size)


func _sprite_enum_to_id(name_str: String) -> int:
	match name_str:
		"UnitVillager": return 100
		"UnitClubman": return 101
		"UnitAxeman": return 102
		"UnitBowman": return 103
		"UnitScout": return 104
		"UnitSwordsman": return 105
		"UnitCavalry": return 106
		"BuildingTownCenter": return 200
		"BuildingHouse": return 201
		"BuildingGranary": return 202
		"BuildingStoragePit": return 203
		"BuildingBarracks": return 204
		"BuildingArcheryRange": return 205
		"BuildingStable": return 206
		"BuildingWatchTower": return 207
		"ResourceBerryBush": return 300
		"ResourceTree": return 301
		"ResourceGoldMine": return 302
		"ResourceStoneMine": return 303
		_: return 100
