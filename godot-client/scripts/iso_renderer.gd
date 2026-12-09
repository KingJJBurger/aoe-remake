class_name IsoRenderer
extends Node2D

## Frustum-culled HQ / Classic Pixel Isometric Renderer with:
## - 3-State Fog of War & Shroud
## - Painter's Algorithm Y-sorting (with walkable Farms rendered beneath units)
## - Animations (Walk, Gather, Build, Attack, Heal, Convert) + Facing flip
## - Arrows, Sling Stones, Catapult Boulders, Ballista Bolts, Rally Flags & Artifacts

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
var fog_grid: PackedByteArray = PackedByteArray()
var snapshot: Dictionary = {}
var selected_unit_ids: Array[int] = []
var selected_building_id: int = -1

var drag_box_active: bool = false
var drag_box_rect: Rect2 = Rect2()

var build_ghost_kind: int = -1
var build_ghost_footprint: int = 2
var build_ghost_tile: Vector2i = Vector2i.ZERO
var build_ghost_valid: bool = false

var _anim_time: float = 0.0


static func tile_to_iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * HALF_W, (tx + ty) * HALF_H)


static func iso_to_tile(world_pos: Vector2) -> Vector2i:
	var tx: float = (world_pos.x / HALF_W + world_pos.y / HALF_H) * 0.5
	var ty: float = (world_pos.y / HALF_H - world_pos.x / HALF_W) * 0.5
	return Vector2i(int(floor(tx)), int(floor(ty)))


func _process(delta: float) -> void:
	_anim_time += delta
	queue_redraw()


func set_map_data(w: int, h: int, tiles: PackedByteArray) -> void:
	map_width = w
	map_height = h
	map_tiles = tiles
	queue_redraw()


func update_state(new_snapshot: Dictionary, new_fog: PackedByteArray) -> void:
	snapshot = new_snapshot
	fog_grid = new_fog


func _fog_at(tx: int, ty: int) -> int:
	if fog_grid.is_empty() or tx < 0 or ty < 0 or tx >= map_width or ty >= map_height:
		return 2
	return fog_grid[ty * map_width + tx]


func _draw() -> void:
	if bridge == null or theme_loader == null or map_width <= 0 or map_height <= 0:
		return

	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if theme_loader.is_hq() else CanvasItem.TEXTURE_FILTER_NEAREST

	var vis_rect := _visible_world_rect()
	var corners := [
		iso_to_tile(vis_rect.position),
		iso_to_tile(vis_rect.position + Vector2(vis_rect.size.x, 0)),
		iso_to_tile(vis_rect.position + Vector2(0, vis_rect.size.y)),
		iso_to_tile(vis_rect.position + vis_rect.size),
	]
	var min_x: int = clampi(mini(mini(corners[0].x, corners[1].x), mini(corners[2].x, corners[3].x)) - 3, 0, map_width - 1)
	var max_x: int = clampi(maxi(maxi(corners[0].x, corners[1].x), maxi(corners[2].x, corners[3].x)) + 3, 0, map_width - 1)
	var min_y: int = clampi(mini(mini(corners[0].y, corners[1].y), mini(corners[2].y, corners[3].y)) - 3, 0, map_height - 1)
	var max_y: int = clampi(maxi(maxi(corners[0].y, corners[1].y), maxi(corners[2].y, corners[3].y)) + 3, 0, map_height - 1)

	# 1. Ground tiles (Fog of War: Unexplored = omitted dark shroud)
	for ty in range(min_y, max_y + 1):
		var row_off := ty * map_width
		for tx in range(min_x, max_x + 1):
			var fog_val := _fog_at(tx, ty)
			if fog_val == 0:
				continue
			var tid: int = map_tiles[row_off + tx]
			var entry := theme_loader.get_tile_texture(bridge, tid)
			if entry.is_empty():
				continue
			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			var screen_pos: Vector2 = tile_to_iso(float(tx), float(ty)) - pivot
			var tint := Color.WHITE if fog_val == 2 else Color(0.42, 0.44, 0.50, 1.0)
			draw_texture_rect(entry["texture"], Rect2(screen_pos, draw_size), false, tint)

	if snapshot.is_empty():
		return

	var player_colors: Dictionary = {}
	for p in snapshot.get("players", []):
		player_colors[int(p["player_id"])] = p.get("color_rgb", [200, 200, 200])

	# 2. Draw flat walkable Farms first so units stand ON TOP of wheat fields
	for b in snapshot.get("buildings", []):
		if str(b["kind"]) != "Farm":
			continue
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 3 or tx > max_x + 3 or ty < min_y - 3 or ty > max_y + 3:
			continue
		var fog_val := maxi(_fog_at(tx + 1, ty + 1), 1)
		var fog_tint := Color.WHITE if fog_val == 2 else Color(0.45, 0.47, 0.54, 1.0)
		_draw_building(b, player_colors, fog_tint)

	# 3. Collect all upright entities into a Y-sorted draw queue
	var draw_items: Array[Dictionary] = []

	for r in snapshot.get("resources", []):
		# Farm plots are already drawn as the Farm building above
		if str(r.get("sprite", "")) == "ResourceFarmPlot":
			continue
		var t: Dictionary = r["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 1 or tx > max_x + 1 or ty < min_y - 1 or ty > max_y + 1:
			continue
		var fog_val := _fog_at(tx, ty)
		if fog_val == 0:
			continue
		draw_items.append({
			"kind": "resource",
			"depth": float(tx + ty),
			"fog": fog_val,
			"data": r,
		})

	for a in snapshot.get("artifacts", []):
		var t: Dictionary = a["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 2 or tx > max_x + 2 or ty < min_y - 2 or ty > max_y + 2:
			continue
		draw_items.append({
			"kind": "artifact",
			"depth": float(tx + ty),
			"fog": maxi(_fog_at(tx, ty), 1),
			"data": a,
		})

	for b in snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm":
			continue
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 4 or tx > max_x + 4 or ty < min_y - 4 or ty > max_y + 4:
			continue
		var fp := int(b.get("footprint", 2))
		var fog_val := _fog_at(tx + fp / 2, ty + fp / 2)
		draw_items.append({
			"kind": "building",
			"depth": float(tx + ty) + float(fp) * 0.6,
			"fog": maxi(fog_val, 1),
			"data": b,
		})

	for u in snapshot.get("units", []):
		var ux: float = float(u["pos_x_milli"]) / 1000.0
		var uy: float = float(u["pos_y_milli"]) / 1000.0
		if ux < min_x - 2 or ux > max_x + 2 or uy < min_y - 2 or uy > max_y + 2:
			continue
		draw_items.append({
			"kind": "unit",
			"depth": ux + uy,
			"fog": 2,
			"data": u,
		})

	draw_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["depth"] < b["depth"])

	for item in draw_items:
		var fog_val: int = int(item["fog"])
		var fog_tint := Color.WHITE if fog_val == 2 else Color(0.45, 0.47, 0.54, 1.0)
		match item["kind"]:
			"resource":
				_draw_resource(item["data"], fog_tint)
			"artifact":
				_draw_artifact(item["data"], fog_tint)
			"building":
				_draw_building(item["data"], player_colors, fog_tint)
			"unit":
				_draw_unit(item["data"], player_colors)

	# 4. Draw Rally Point Flag if selected building has one
	if selected_building_id >= 0:
		for b in snapshot.get("buildings", []):
			if int(b["id"]) == selected_building_id and b.get("rally_point") != null:
				var rp: Dictionary = b["rally_point"]
				var rpos := tile_to_iso(float(rp["x"]) + 0.5, float(rp["y"]) + 0.5)
				draw_line(rpos, rpos + Vector2(0, -24), Color(0.95, 0.85, 0.3), 2.0)
				draw_polygon(
					PackedVector2Array([rpos + Vector2(0, -24), rpos + Vector2(14, -19), rpos + Vector2(0, -14)]),
					PackedColorArray([Color(0.25, 0.85, 1.0)])
				)
				break

	# 5. Draw Projectiles (Arrows, Stones, Catapult Boulders, Ballista Bolts)
	for proj in snapshot.get("projectiles", []):
		var p_pos := tile_to_iso(float(proj["pos_x_milli"]) / 1000.0, float(proj["pos_y_milli"]) / 1000.0) + Vector2(0, -18)
		var t_pos := tile_to_iso(float(proj["target_x_milli"]) / 1000.0, float(proj["target_y_milli"]) / 1000.0) + Vector2(0, -14)
		var dir := (t_pos - p_pos).normalized()
		if dir.length() < 0.01:
			dir = Vector2.RIGHT
		match str(proj.get("kind", "Arrow")):
			"Boulder":
				draw_line(p_pos - dir * 18.0, p_pos, Color(0.85, 0.78, 0.65, 0.42), 5.0)
				draw_circle(p_pos, 6.5, Color(0.58, 0.56, 0.52, 1.0))
				draw_circle(p_pos + Vector2(-1.5, -1.5), 2.5, Color(0.82, 0.80, 0.76, 1.0))
			"Bolt":
				var tail := p_pos - dir * 18.0
				var tip := p_pos + dir * 7.0
				draw_line(tail, tip, Color(0.35, 0.24, 0.14, 1.0), 3.0)
				draw_circle(tip, 3.0, Color(0.92, 0.95, 1.0, 1.0))
			"Stone":
				draw_circle(p_pos, 3.2, Color(0.68, 0.68, 0.72, 1.0))
			_:
				var tail := p_pos - dir * 13.0
				var tip := p_pos + dir * 5.0
				draw_line(tail - dir * 8.0, tail, Color(1.0, 0.95, 0.75, 0.45), 1.5)
				draw_line(tail, tip, Color(0.48, 0.30, 0.14, 1.0), 2.2)
				draw_circle(tip, 2.2, Color(0.92, 0.94, 0.98, 1.0))

	# 6. Build Ghost & Selection Box
	if build_ghost_kind >= 0:
		_draw_build_ghost()

	if drag_box_active:
		draw_rect(drag_box_rect, Color(0.25, 0.9, 0.35, 0.16), true)
		draw_rect(drag_box_rect, Color(0.35, 1.0, 0.45, 0.92), false, 1.8)


func _draw_resource(r: Dictionary, tint: Color) -> void:
	var t: Dictionary = r["tile"]
	var world_p := tile_to_iso(float(t["x"]) + 0.5, float(t["y"]) + 0.5)
	var sprite_id := _sprite_enum_to_id(str(r["sprite"]))
	var entry := theme_loader.get_sprite_texture(bridge, sprite_id, [180, 180, 180])
	if entry.is_empty():
		return
	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	if sprite_id != 306: # No ground shadow under swimming fish
		draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, draw_size.x * 0.28, Color(0, 0, 0, 0.24 * tint.r))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var bob := sin(_anim_time * 3.0 + float(int(r["id"]))) * 2.0 if (bool(r.get("is_huntable", false)) or sprite_id == 306) else 0.0
	draw_texture_rect(entry["texture"], Rect2(world_p - pivot + Vector2(0, bob), draw_size), false, tint)


func _draw_artifact(a: Dictionary, tint: Color) -> void:
	var t: Dictionary = a["tile"]
	var world_p := tile_to_iso(float(t["x"]) + 0.5, float(t["y"]) + 0.5)
	var pulse := 0.7 + 0.3 * sin(_anim_time * 4.0)
	draw_circle(world_p + Vector2(0, -14), 22.0 * pulse, Color(1.0, 0.86, 0.25, 0.22))
	var entry := theme_loader.get_sprite_texture(bridge, 308, [235, 195, 50])
	if not entry.is_empty():
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		draw_texture_rect(entry["texture"], Rect2(world_p - pivot, draw_size), false, tint)


func _draw_building(b: Dictionary, player_colors: Dictionary, fog_tint: Color) -> void:
	var t: Dictionary = b["tile"]
	var fp := float(b.get("footprint", 2))
	var bid: int = int(b["id"])
	var owner_id: int = int(b["owner"])
	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	var world_p := tile_to_iso(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)

	if bid == selected_building_id:
		var r := fp * 22.0
		var poly := PackedVector2Array([
			world_p + Vector2(0, -r * 0.5),
			world_p + Vector2(r, 0),
			world_p + Vector2(0, r * 0.5),
			world_p + Vector2(-r, 0),
			world_p + Vector2(0, -r * 0.5),
		])
		draw_polyline(poly, Color(0.25, 1.0, 0.4, 0.95), 2.2)

	var sprite_id := _sprite_enum_to_id(str(b["sprite"]))
	var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col_arr)
	if entry.is_empty():
		return

	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	var build_pct: int = int(b.get("build_percent", 100))

	var tint := fog_tint
	var eff_size := draw_size
	if build_pct < 100:
		tint = Color(fog_tint.r * 0.85, fog_tint.g * 0.80, fog_tint.b * 0.65, 0.72)
		var prog := clampf(float(build_pct) / 100.0, 0.25, 1.0)
		eff_size = Vector2(draw_size.x, draw_size.y * prog)

	var top_left := Vector2(world_p.x - pivot.x, world_p.y - (eff_size.y - (draw_size.y - pivot.y)))
	draw_texture_rect(entry["texture"], Rect2(top_left, eff_size), false, tint)

	if str(b["kind"]) != "Farm" and str(b["kind"]) != "StoneWall":
		var crest := world_p + Vector2(0, fp * 9.0)
		var diamond := PackedVector2Array([
			crest + Vector2(0, -6),
			crest + Vector2(7, 0),
			crest + Vector2(0, 6),
			crest + Vector2(-7, 0),
		])
		draw_colored_polygon(diamond, team_col)
		draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]), Color(0.92, 0.80, 0.45, 0.95), 1.4)

	var bar_pos := world_p + Vector2(-26, -pivot.y + 2)
	if build_pct < 100:
		_draw_bar(bar_pos, 52.0, float(build_pct) / 100.0, Color(0.95, 0.76, 0.18))
	else:
		_draw_hp_bar(bar_pos, 52.0, int(b["hp"]), int(b["max_hp"]))
		var qlen: int = int(b.get("queue_len", 0))
		if qlen > 0:
			var tpct := float(b.get("train_percent", 0)) / 100.0
			_draw_bar(bar_pos + Vector2(0, 5), 52.0, tpct, Color(0.22, 0.72, 1.0))


func _draw_unit(u: Dictionary, player_colors: Dictionary) -> void:
	var uid: int = int(u["id"])
	var owner_id: int = int(u["owner"])
	var ux: float = float(u["pos_x_milli"]) / 1000.0
	var uy: float = float(u["pos_y_milli"]) / 1000.0
	var world_p := tile_to_iso(ux, uy)

	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	var anim := str(u.get("anim_state", "Idle"))
	var facing_left: bool = bool(u.get("facing_left", false))

	var phase := _anim_time * 10.0 + float(uid) * 1.37
	var bob_y := 0.0
	var tilt := 0.0
	var lunge_x := 0.0
	match anim:
		"Walk":
			bob_y = -abs(sin(phase)) * 4.5
			tilt = sin(phase) * 0.06
		"Gather", "Build":
			tilt = sin(phase * 1.4) * 0.18 * (-1.0 if facing_left else 1.0)
			bob_y = -abs(sin(phase * 1.4)) * 2.0
		"Attack":
			var strike := maxf(0.0, sin(phase * 1.6))
			lunge_x = strike * 5.0 * (-1.0 if facing_left else 1.0)
			tilt = strike * 0.22 * (-1.0 if facing_left else 1.0)
		"Heal", "Convert":
			bob_y = -3.0 + sin(phase * 0.8) * 2.5
		_:
			bob_y = sin(phase * 0.3) * 0.8

	draw_set_transform(world_p + Vector2(0, 1), 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 12.0, Color(0, 0, 0, 0.34))
	draw_arc(Vector2.ZERO, 12.0, 0.0, TAU, 18, Color(team_col.r, team_col.g, team_col.b, 0.72), 2.0)
	if selected_unit_ids.has(uid):
		draw_arc(Vector2.ZERO, 15.5, 0.0, TAU, 20, Color(0.25, 1.0, 0.4, 0.98), 2.4)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Priest Heal / Convert aura rings
	if anim == "Heal":
		draw_circle(world_p + Vector2(0, -24), 18.0 + sin(phase) * 4.0, Color(0.2, 0.95, 0.45, 0.25))
	elif anim == "Convert":
		draw_circle(world_p + Vector2(0, -24), 20.0 + sin(phase) * 5.0, Color(1.0, 0.85, 0.2, 0.30))

	var sprite_id := _sprite_enum_to_id(str(u["sprite"]))
	var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col_arr)
	if not entry.is_empty():
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		var flip_x := -1.0 if facing_left else 1.0
		draw_set_transform(world_p + Vector2(lunge_x, bob_y), tilt, Vector2(flip_x, 1.0))
		draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		if anim == "Attack" and sin(phase * 1.6) > 0.72:
			draw_circle(world_p + Vector2(14.0 * flip_x, -26.0), 4.5, Color(1.0, 0.85, 0.3, 0.85))
		elif (anim == "Gather" or anim == "Build") and sin(phase * 1.4) > 0.78:
			draw_circle(world_p + Vector2(11.0 * flip_x, -20.0), 3.0, Color(0.95, 0.82, 0.52, 0.85))

		_draw_hp_bar(world_p + Vector2(-14, -draw_size.y - 4), 28.0, int(u["hp"]), int(u["max_hp"]))


func _draw_build_ghost() -> void:
	var fp := build_ghost_footprint
	var col := Color(0.25, 1.0, 0.4, 0.55) if build_ghost_valid else Color(1.0, 0.25, 0.25, 0.55)
	for dy in range(fp):
		for dx in range(fp):
			var c := tile_to_iso(float(build_ghost_tile.x + dx), float(build_ghost_tile.y + dy))
			var poly := PackedVector2Array([
				c + Vector2(0, -HALF_H),
				c + Vector2(HALF_W, 0),
				c + Vector2(0, HALF_H),
				c + Vector2(-HALF_W, 0),
			])
			draw_colored_polygon(poly, col)

	var sprite_id := 200 + build_ghost_kind
	var entry := theme_loader.get_sprite_texture(bridge, sprite_id, [100, 180, 255])
	if not entry.is_empty():
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		var center := tile_to_iso(float(build_ghost_tile.x) + float(fp) * 0.5, float(build_ghost_tile.y) + float(fp) * 0.5)
		var g_tint := Color(0.6, 1.0, 0.65, 0.72) if build_ghost_valid else Color(1.0, 0.45, 0.45, 0.72)
		draw_texture_rect(entry["texture"], Rect2(center - pivot, draw_size), false, g_tint)


func _draw_hp_bar(pos: Vector2, width: float, hp: int, max_hp: int) -> void:
	if max_hp <= 0 or hp >= max_hp:
		return
	var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var col := Color(0.2, 0.92, 0.28) if ratio > 0.45 else Color(0.95, 0.25, 0.2)
	_draw_bar(pos, width, ratio, col)


func _draw_bar(pos: Vector2, width: float, ratio: float, fill_col: Color) -> void:
	draw_rect(Rect2(pos, Vector2(width, 4.0)), Color(0.08, 0.08, 0.08, 0.85), true)
	draw_rect(Rect2(pos, Vector2(width * clampf(ratio, 0.0, 1.0), 4.0)), fill_col, true)


func _visible_world_rect() -> Rect2:
	if camera == null:
		return Rect2(-683, -400, 1366, 800)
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
		"UnitSlinger": return 107
		"UnitHoplite": return 108
		"UnitPriest": return 109
		"UnitCatapult": return 110
		"UnitBallista": return 111
		"BuildingTownCenter": return 200
		"BuildingHouse": return 201
		"BuildingGranary": return 202
		"BuildingStoragePit": return 203
		"BuildingBarracks": return 204
		"BuildingArcheryRange": return 205
		"BuildingStable": return 206
		"BuildingWatchTower": return 207
		"BuildingMarket": return 208
		"BuildingFarm": return 209
		"BuildingStoneWall": return 210
		"BuildingTemple": return 211
		"BuildingAcademy": return 212
		"BuildingSiegeWorkshop": return 213
		"BuildingGovernmentCenter": return 214
		"BuildingWonder": return 215
		"ResourceBerryBush": return 300
		"ResourceTree": return 301
		"ResourceGoldMine": return 302
		"ResourceStoneMine": return 303
		"ResourceGazelle": return 304
		"ResourceElephant": return 305
		"ResourceFish": return 306
		"ResourceFarmPlot": return 307
		"MapArtifact": return 308
		_: return 100
