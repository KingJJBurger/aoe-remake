class_name IsoRenderer
extends Node2D

## Frustum-culled Isometric Renderer (Original AoE 1997 / 0 A.D. Ancient / Enhanced HQ / Classic Pixel):
## - True 3D-feeling Hills & Elevation (ELEV_STEP vertical offset + sunlit/shaded slope facets + accurate hill clicking!)
## - Age-evolving Building Architecture (Stone -> Tool -> Bronze -> Iron)
## - 3-State Fog of War & Shroud + Shallows River Fords
## - Real 4x4 Animated Sprite Sheets (Idle, Walk, Action, Death) incl. BigDaddy, Photon Man & Nuke Trooper
## - Decaying Corpses, Construction Scaffolding, Building Fire/Smoke VFX, Laser/Rocket/Nuke Projectiles!

const TILE_W := 64.0
const TILE_H := 32.0
const HALF_W := 32.0
const HALF_H := 16.0
const ELEV_STEP := 11.0

var bridge: AoeGameBridge
var theme_loader: ThemeLoader
var camera: Camera2D

var map_width: int = 0
var map_height: int = 0
var map_tiles: PackedByteArray = PackedByteArray()
var map_elevation: PackedByteArray = PackedByteArray()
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
var _command_markers: Array[Dictionary] = []


func add_command_marker(world_pos: Vector2, color: Color) -> void:
	_command_markers.append({
		"pos": world_pos,
		"color": color,
		"age": 0.0,
		"duration": 0.55,
	})


static func tile_to_iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * HALF_W, (tx + ty) * HALF_H)


static func iso_to_tile(world_pos: Vector2) -> Vector2i:
	var tx: float = (world_pos.x / HALF_W + world_pos.y / HALF_H) * 0.5
	var ty: float = (world_pos.y / HALF_H - world_pos.x / HALF_W) * 0.5
	return Vector2i(int(floor(tx)), int(floor(ty)))


func elevation_at(tx: int, ty: int) -> int:
	if map_elevation.is_empty() or tx < 0 or ty < 0 or tx >= map_width or ty >= map_height:
		return 0
	var idx := ty * map_width + tx
	if idx < 0 or idx >= map_elevation.size():
		return 0
	return map_elevation[idx]


func elevation_at_f(tx: float, ty: float) -> float:
	if map_elevation.is_empty() or map_width <= 0 or map_height <= 0:
		return 0.0
	var x0 := clampi(int(floor(tx)), 0, map_width - 1)
	var y0 := clampi(int(floor(ty)), 0, map_height - 1)
	var x1 := clampi(x0 + 1, 0, map_width - 1)
	var y1 := clampi(y0 + 1, 0, map_height - 1)
	var fx := clampf(tx - float(x0), 0.0, 1.0)
	var fy := clampf(ty - float(y0), 0.0, 1.0)
	var e00 := float(elevation_at(x0, y0))
	var e10 := float(elevation_at(x1, y0))
	var e01 := float(elevation_at(x0, y1))
	var e11 := float(elevation_at(x1, y1))
	return lerpf(lerpf(e00, e10, fx), lerpf(e01, e11, fx), fy)


func tile_to_iso_elevated(tx: float, ty: float) -> Vector2:
	var base := tile_to_iso(tx, ty)
	base.y -= elevation_at_f(tx, ty) * ELEV_STEP
	return base


## Elevation-aware isometric picking: tests from highest hill level (3) down to valley (0)
## so clicking on a hilltop selects the exact elevated tile!
func iso_to_tile_elevated(world_pos: Vector2) -> Vector2i:
	for elev in range(3, -1, -1):
		var adj := Vector2(world_pos.x, world_pos.y + float(elev) * ELEV_STEP)
		var cand := iso_to_tile(adj)
		if cand.x >= 0 and cand.y >= 0 and cand.x < map_width and cand.y < map_height:
			if elevation_at(cand.x, cand.y) == elev:
				return cand
	return iso_to_tile(world_pos)


func _process(delta: float) -> void:
	_anim_time += delta
	if not _command_markers.is_empty():
		var kept: Array[Dictionary] = []
		for m in _command_markers:
			m["age"] = float(m["age"]) + delta
			if float(m["age"]) < float(m["duration"]):
				kept.append(m)
		_command_markers = kept
	queue_redraw()


func set_map_data(w: int, h: int, tiles: PackedByteArray, elevation: PackedByteArray = PackedByteArray()) -> void:
	map_width = w
	map_height = h
	map_tiles = tiles
	map_elevation = elevation
	fog_grid = PackedByteArray()
	snapshot = {}
	queue_redraw()


func update_state(new_snapshot: Dictionary, new_fog: PackedByteArray) -> void:
	snapshot = new_snapshot
	if new_fog.size() == map_width * map_height:
		fog_grid = new_fog
	else:
		fog_grid = PackedByteArray()


func _fog_at(tx: int, ty: int) -> int:
	if fog_grid.is_empty() or tx < 0 or ty < 0 or tx >= map_width or ty >= map_height:
		return 2
	var idx := ty * map_width + tx
	if idx < 0 or idx >= fog_grid.size():
		return 2
	return fog_grid[idx]


func _draw() -> void:
	if bridge == null or theme_loader == null or map_width <= 0 or map_height <= 0:
		return

	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if theme_loader.is_smooth_filtered() else CanvasItem.TEXTURE_FILTER_NEAREST

	var vis_rect := _visible_world_rect()
	var corners := [
		iso_to_tile(vis_rect.position),
		iso_to_tile(vis_rect.position + Vector2(vis_rect.size.x, 0)),
		iso_to_tile(vis_rect.position + Vector2(0, vis_rect.size.y)),
		iso_to_tile(vis_rect.position + vis_rect.size),
	]
	var min_x: int = clampi(mini(mini(corners[0].x, corners[1].x), mini(corners[2].x, corners[3].x)) - 4, 0, map_width - 1)
	var max_x: int = clampi(maxi(maxi(corners[0].x, corners[1].x), maxi(corners[2].x, corners[3].x)) + 4, 0, map_width - 1)
	var min_y: int = clampi(mini(mini(corners[0].y, corners[1].y), mini(corners[2].y, corners[3].y)) - 4, 0, map_height - 1)
	var max_y: int = clampi(maxi(maxi(corners[0].y, corners[1].y), maxi(corners[2].y, corners[3].y)) + 6, 0, map_height - 1)

	# 1. Ground tiles with 3D Hills (vertical elevation lift + sunlit/shadowed slope shading!)
	if map_tiles.size() < map_width * map_height:
		return
	for ty in range(min_y, max_y + 1):
		var row_off := ty * map_width
		for tx in range(min_x, max_x + 1):
			var fog_val := _fog_at(tx, ty)
			if fog_val == 0:
				continue
			var tile_idx := row_off + tx
			if tile_idx < 0 or tile_idx >= map_tiles.size():
				continue
			var tid: int = map_tiles[tile_idx]
			var entry := theme_loader.get_tile_texture(bridge, tid)
			if entry.is_empty():
				continue
			var elev := elevation_at(tx, ty)
			var e_n := elevation_at(tx, ty - 1)
			var e_s := elevation_at(tx, ty + 1)
			var e_w := elevation_at(tx - 1, ty)
			var e_e := elevation_at(tx + 1, ty)

			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			var center_iso: Vector2 = tile_to_iso(float(tx), float(ty)) - Vector2(0.0, float(elev) * ELEV_STEP)

			# Draw shaded cliff-skirt walls beneath elevated tiles dropping toward lower SE/SW neighbors!
			if elev > e_s:
				var drop_s := float(elev - e_s) * ELEV_STEP + 2.0
				var p_left := center_iso + Vector2(-HALF_W, 0.0)
				var p_bot := center_iso + Vector2(0.0, HALF_H)
				var cliff_sw := PackedVector2Array([
					p_left, p_bot, p_bot + Vector2(0.0, drop_s), p_left + Vector2(0.0, drop_s)
				])
				var sw_col := Color(0.28, 0.25, 0.18, 1.0) if fog_val == 2 else Color(0.14, 0.15, 0.18, 1.0)
				draw_colored_polygon(cliff_sw, sw_col)
			if elev > e_e:
				var drop_e := float(elev - e_e) * ELEV_STEP + 2.0
				var p_right := center_iso + Vector2(HALF_W, 0.0)
				var p_bot := center_iso + Vector2(0.0, HALF_H)
				var cliff_se := PackedVector2Array([
					p_bot, p_right, p_right + Vector2(0.0, drop_e), p_bot + Vector2(0.0, drop_e)
				])
				var se_col := Color(0.42, 0.36, 0.26, 1.0) if fog_val == 2 else Color(0.20, 0.20, 0.24, 1.0)
				draw_colored_polygon(cliff_se, se_col)

			# Directional hill slope lighting (NW sunlight highlights facing slopes, SE slopes darker)
			var slope_light := 1.0 + clampf(float((e_w - e_e) + (e_n - e_s)) * 0.08 + float(elev) * 0.035, -0.18, 0.18)
			var tint := Color(slope_light, slope_light, slope_light, 1.0) if fog_val == 2 else Color(0.50 * slope_light, 0.54 * slope_light, 0.64 * slope_light, 1.0)
			if tid == 3 and fog_val == 2:
				var shimmer := 0.96 + 0.04 * sin(_anim_time * 2.2 + float(tx) * 0.7 + float(ty) * 0.5)
				tint = Color(shimmer, shimmer, 1.0, 1.0)

			draw_texture_rect(entry["texture"], Rect2(center_iso - pivot, draw_size), false, tint)

			# Subtle ridge highlight line on hill crests so elevation tiers read cleanly
			if elev > e_n or elev > e_w:
				var crest_col := Color(1.0, 0.96, 0.80, 0.18 if fog_val == 2 else 0.08)
				if elev > e_n:
					draw_line(center_iso + Vector2(0.0, -HALF_H), center_iso + Vector2(HALF_W, 0.0), crest_col, 1.3)
				if elev > e_w:
					draw_line(center_iso + Vector2(-HALF_W, 0.0), center_iso + Vector2(0.0, -HALF_H), crest_col, 1.3)

			if fog_val == 1:
				var fog_poly := PackedVector2Array([
					center_iso + Vector2(0.0, -HALF_H),
					center_iso + Vector2(HALF_W, 0.0),
					center_iso + Vector2(0.0, HALF_H),
					center_iso + Vector2(-HALF_W, 0.0),
				])
				draw_colored_polygon(fog_poly, Color(0.06, 0.09, 0.16, 0.42))

	if snapshot.is_empty():
		return

	var player_colors: Dictionary = {}
	for p in snapshot.get("players", []):
		player_colors[int(p["player_id"])] = p.get("color_rgb", [200, 200, 200])

	# 2. Flat walkable Farms & fallen Corpses beneath living units
	for b in snapshot.get("buildings", []):
		if str(b["kind"]) != "Farm":
			continue
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 3 or tx > max_x + 3 or ty < min_y - 3 or ty > max_y + 3:
			continue
		var fog_val := maxi(_fog_at(tx + 1, ty + 1), 1)
		var fog_tint := Color.WHITE if fog_val == 2 else Color(0.52, 0.56, 0.66, 1.0)
		_draw_building(b, player_colors, fog_tint)

	for c in snapshot.get("corpses", []):
		var cx: float = float(c["pos_x_milli"]) / 1000.0
		var cy: float = float(c["pos_y_milli"]) / 1000.0
		if cx < min_x - 2 or cx > max_x + 2 or cy < min_y - 2 or cy > max_y + 2:
			continue
		_draw_corpse(c, player_colors)

	# 3. Y-sorted draw queue for upright entities
	var draw_items: Array[Dictionary] = []

	for r in snapshot.get("resources", []):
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
		var fog_tint := Color.WHITE if fog_val == 2 else Color(0.52, 0.56, 0.66, 1.0)
		match item["kind"]:
			"resource":
				_draw_resource(item["data"], fog_tint)
			"artifact":
				_draw_artifact(item["data"], fog_tint)
			"building":
				_draw_building(item["data"], player_colors, fog_tint)
			"unit":
				_draw_unit(item["data"], player_colors)

	# 4. Rally Point Flag
	if selected_building_id >= 0:
		for b in snapshot.get("buildings", []):
			if int(b["id"]) == selected_building_id and b.get("rally_point") != null:
				var rp: Dictionary = b["rally_point"]
				var rpos := tile_to_iso_elevated(float(rp["x"]) + 0.5, float(rp["y"]) + 0.5)
				draw_line(rpos, rpos + Vector2(0, -24), Color(0.95, 0.85, 0.3), 2.0)
				draw_polygon(
					PackedVector2Array([rpos + Vector2(0, -24), rpos + Vector2(14, -19), rpos + Vector2(0, -14)]),
					PackedColorArray([Color(0.25, 0.85, 1.0)])
				)
				break

	# 5. Projectiles (Arrows, Stones, Catapult Boulders, Ballista Bolts, Laser, Rocket, Nuke!)
	for proj in snapshot.get("projectiles", []):
		var px := float(proj["pos_x_milli"]) / 1000.0
		var py := float(proj["pos_y_milli"]) / 1000.0
		var tx_p := float(proj["target_x_milli"]) / 1000.0
		var ty_p := float(proj["target_y_milli"]) / 1000.0
		var p_pos := tile_to_iso_elevated(px, py) + Vector2(0, -18)
		var t_pos := tile_to_iso_elevated(tx_p, ty_p) + Vector2(0, -14)
		var dir := (t_pos - p_pos).normalized()
		if dir.length() < 0.01:
			dir = Vector2.RIGHT
		match str(proj.get("kind", "Arrow")):
			"Laser":
				draw_line(p_pos - dir * 32.0, p_pos + dir * 12.0, Color(0.15, 0.92, 1.0, 0.45), 7.0)
				draw_line(p_pos - dir * 28.0, p_pos + dir * 10.0, Color(0.85, 1.0, 1.0, 0.98), 2.8)
			"Rocket":
				draw_line(p_pos - dir * 26.0, p_pos, Color(1.0, 0.55, 0.12, 0.55), 5.5)
				draw_line(p_pos - dir * 14.0, p_pos + dir * 6.0, Color(1.0, 0.92, 0.35, 1.0), 3.0)
				draw_circle(p_pos + dir * 6.0, 3.8, Color(1.0, 0.25, 0.1, 1.0))
			"Nuke":
				draw_circle(p_pos, 16.0, Color(1.0, 0.65, 0.10, 0.35))
				draw_circle(p_pos, 9.0, Color(1.0, 0.92, 0.45, 0.85))
				draw_circle(p_pos, 4.5, Color(1.0, 1.0, 1.0, 1.0))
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

	# 5b. Command target pulse markers
	for m in _command_markers:
		var pos: Vector2 = m["pos"]
		var col: Color = m["color"]
		var t_norm := clampf(float(m["age"]) / maxf(float(m["duration"]), 0.01), 0.0, 1.0)
		var alpha := (1.0 - t_norm) * 0.92
		var rx := lerpf(8.0, 30.0, t_norm)
		var ry := rx * 0.5
		var diamond := PackedVector2Array([
			pos + Vector2(0.0, -ry),
			pos + Vector2(rx, 0.0),
			pos + Vector2(0.0, ry),
			pos + Vector2(-rx, 0.0),
			pos + Vector2(0.0, -ry),
		])
		draw_polyline(diamond, Color(col.r, col.g, col.b, alpha), 2.5, true)

	# 6. Build Ghost & Selection Box
	if build_ghost_kind >= 0:
		_draw_build_ghost()

	if drag_box_active:
		draw_rect(drag_box_rect, Color(0.25, 0.9, 0.35, 0.18), true)
		draw_rect(drag_box_rect, Color(0.35, 1.0, 0.45, 0.95), false, 2.4)


func _draw_corpse(c: Dictionary, player_colors: Dictionary) -> void:
	var ux: float = float(c["pos_x_milli"]) / 1000.0
	var uy: float = float(c["pos_y_milli"]) / 1000.0
	var world_p := tile_to_iso_elevated(ux, uy)
	var pct: float = clampf(float(c.get("progress_pct", 50)) / 100.0, 0.0, 1.0)
	var fade := clampf(1.0 - maxf(0.0, (pct - 0.55) / 0.45), 0.0, 1.0)
	var sprite_id := _sprite_enum_to_id(str(c["sprite"]))
	var flip_x := -1.0 if bool(c.get("facing_left", false)) else 1.0

	var sheet := theme_loader.get_unit_sheet(sprite_id)
	if not sheet.is_empty():
		var col_idx := mini(int(pct * 4.0), 3)
		var fw: float = float(sheet["frame_w"])
		var fh: float = float(sheet["frame_h"])
		var src := Rect2(col_idx * fw, 3.0 * fh, fw, fh)
		var pivot: Vector2 = sheet["pivot"]
		var draw_size: Vector2 = sheet["draw_size"]
		draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
		draw_texture_rect_region(sheet["texture"], Rect2(-pivot, draw_size), src, Color(1.0, 0.95, 0.95, fade))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var col_arr: Array = player_colors.get(int(c["owner"]), [200, 200, 200])
		var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col_arr)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			draw_set_transform(world_p, 1.4 * minf(pct * 2.0, 1.0) * flip_x, Vector2(flip_x, 1.0))
			draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color(0.8, 0.7, 0.7, fade))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_resource(r: Dictionary, tint: Color) -> void:
	var t: Dictionary = r["tile"]
	var world_p := tile_to_iso_elevated(float(t["x"]) + 0.5, float(t["y"]) + 0.5)
	var sprite_id := _sprite_enum_to_id(str(r["sprite"]))
	var entry := theme_loader.get_sprite_texture(bridge, sprite_id, [180, 180, 180])
	if entry.is_empty():
		return
	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	if sprite_id != 306 and not theme_loader.is_original():
		draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, draw_size.x * 0.28, Color(0, 0, 0, 0.24 * tint.r))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var bob := sin(_anim_time * 3.0 + float(int(r["id"]))) * 2.0 if (bool(r.get("is_huntable", false)) or sprite_id == 306) else 0.0
	draw_texture_rect(entry["texture"], Rect2(world_p - pivot + Vector2(0, bob), draw_size), false, tint)


func _draw_artifact(a: Dictionary, tint: Color) -> void:
	var t: Dictionary = a["tile"]
	var world_p := tile_to_iso_elevated(float(t["x"]) + 0.5, float(t["y"]) + 0.5)
	var pulse := 0.7 + 0.3 * sin(_anim_time * 4.0)
	draw_circle(world_p + Vector2(0, -14), 22.0 * pulse, Color(1.0, 0.86, 0.25, 0.24))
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
	var owner_age: int = int(b.get("owner_age", 0))
	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	var world_p := tile_to_iso_elevated(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)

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
	var entry := theme_loader.get_building_texture(bridge, sprite_id, owner_age, col_arr)
	if entry.is_empty():
		return

	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	var build_pct: int = int(b.get("build_percent", 100))

	if build_pct < 100 and str(b["kind"]) != "Farm":
		var fnd := theme_loader.get_sprite_texture(bridge, 299, col_arr)
		if not fnd.is_empty():
			var fpiv: Vector2 = fnd["pivot"]
			var fsz: Vector2 = fnd["draw_size"]
			draw_texture_rect(fnd["texture"], Rect2(world_p - fpiv, fsz), false, fog_tint)

	var tint := fog_tint
	var eff_size := draw_size
	if build_pct < 100:
		tint = Color(fog_tint.r * 0.88, fog_tint.g * 0.84, fog_tint.b * 0.72, 0.78)
		var prog := clampf(float(build_pct) / 100.0, 0.25, 1.0)
		eff_size = Vector2(draw_size.x, draw_size.y * prog)

	var top_left := Vector2(world_p.x - pivot.x, world_p.y - (eff_size.y - (draw_size.y - pivot.y)))
	draw_texture_rect(entry["texture"], Rect2(top_left, eff_size), false, tint)

	var hp := int(b["hp"])
	var max_hp := int(b["max_hp"])
	if build_pct >= 100 and max_hp > 0 and hp < int(max_hp * 0.65):
		var flames := 2 if hp < int(max_hp * 0.35) else 1
		for fi in range(flames):
			var fph := _anim_time * 7.0 + float(bid + fi * 3)
			var fpos := world_p + Vector2(-14.0 + float(fi) * 26.0, -pivot.y * 0.45 + sin(fph) * 3.0)
			draw_circle(fpos + Vector2(sin(fph * 0.6) * 4.0, -14.0 - abs(sin(fph * 0.5)) * 8.0), 8.0, Color(0.18, 0.16, 0.15, 0.42))
			draw_circle(fpos, 6.0 + sin(fph * 1.4) * 1.5, Color(1.0, 0.42, 0.08, 0.85))
			draw_circle(fpos + Vector2(0, -3), 3.4, Color(1.0, 0.88, 0.25, 0.92))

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
		_draw_hp_bar(bar_pos, 52.0, hp, max_hp)
		var qlen: int = int(b.get("queue_len", 0))
		if qlen > 0:
			var tpct := float(b.get("train_percent", 0)) / 100.0
			_draw_bar(bar_pos + Vector2(0, 5), 52.0, tpct, Color(0.22, 0.72, 1.0))


func _draw_unit(u: Dictionary, player_colors: Dictionary) -> void:
	var uid: int = int(u["id"])
	var owner_id: int = int(u["owner"])
	var ux: float = float(u["pos_x_milli"]) / 1000.0
	var uy: float = float(u["pos_y_milli"]) / 1000.0
	var world_p := tile_to_iso_elevated(ux, uy)

	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	var anim := str(u.get("anim_state", "Idle"))
	var facing_left: bool = bool(u.get("facing_left", false))
	var sprite_id := _sprite_enum_to_id(str(u["sprite"]))
	var is_ship := sprite_id >= 117 and sprite_id <= 121
	var flip_x := -1.0 if facing_left else 1.0

	var phase := _anim_time * 9.0 + float(uid) * 1.37

	draw_set_transform(world_p + Vector2(0, 1), 0.0, Vector2(1.0, 0.5))
	var ring_r := 20.0 if (is_ship or sprite_id == 116 or sprite_id == 122) else 12.0
	if is_ship:
		var wake := ring_r + 3.0 + sin(_anim_time * 4.0 + float(uid)) * 2.5
		draw_arc(Vector2.ZERO, wake, 0.0, TAU, 20, Color(0.85, 0.95, 1.0, 0.45), 1.8)
	else:
		draw_circle(Vector2.ZERO, ring_r, Color(0, 0, 0, 0.34))
	draw_arc(Vector2.ZERO, ring_r, 0.0, TAU, 18, Color(team_col.r, team_col.g, team_col.b, 0.78), 2.2)
	if selected_unit_ids.has(uid):
		draw_arc(Vector2.ZERO, ring_r + 3.8, 0.0, TAU, 22, Color(0.25, 1.0, 0.4, 0.98), 2.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if anim == "Heal":
		draw_circle(world_p + Vector2(0, -24), 18.0 + sin(phase) * 4.0, Color(0.2, 0.95, 0.45, 0.25))
	elif anim == "Convert":
		draw_circle(world_p + Vector2(0, -24), 20.0 + sin(phase) * 5.0, Color(1.0, 0.85, 0.2, 0.32))

	var sheet := theme_loader.get_unit_sheet(sprite_id)
	var hp_bar_y := 46.0
	if not sheet.is_empty():
		var row_idx := 0
		var fps := 2.4
		match anim:
			"Walk":
				row_idx = 1
				fps = 8.0
			"Attack", "Gather", "Build", "Heal", "Convert":
				row_idx = 2
				fps = 7.5
			_:
				row_idx = 0
				fps = 2.2
		var col_idx := int(floor(_anim_time * fps + float(uid) * 0.73)) % int(sheet["cols"])
		var fw: float = float(sheet["frame_w"])
		var fh: float = float(sheet["frame_h"])
		var src := Rect2(col_idx * fw, row_idx * fh, fw, fh)
		var pivot: Vector2 = sheet["pivot"]
		var draw_size: Vector2 = sheet["draw_size"]
		hp_bar_y = pivot.y
		draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
		draw_texture_rect_region(sheet["texture"], Rect2(-pivot, draw_size), src, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var bob_y := 0.0
		var tilt := 0.0
		var lunge_x := 0.0
		if is_ship:
			bob_y = sin(_anim_time * 3.2 + float(uid)) * 2.5
			tilt = sin(_anim_time * 2.1 + float(uid)) * 0.04
		else:
			match anim:
				"Walk":
					bob_y = -abs(sin(phase)) * 4.5
					tilt = sin(phase) * 0.06
				"Gather", "Build":
					tilt = sin(phase * 1.4) * 0.18 * flip_x
					bob_y = -abs(sin(phase * 1.4)) * 2.0
				"Attack":
					var strike := maxf(0.0, sin(phase * 1.6))
					lunge_x = strike * 5.0 * flip_x
					tilt = strike * 0.22 * flip_x
				"Heal", "Convert":
					bob_y = -3.0 + sin(phase * 0.8) * 2.5
				_:
					bob_y = sin(phase * 0.3) * 0.8

		var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col_arr)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			hp_bar_y = pivot.y
			draw_set_transform(world_p + Vector2(lunge_x, bob_y), tilt, Vector2(flip_x, 1.0))
			draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color.WHITE)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if anim == "Attack" and sin(phase * 1.6) > 0.72:
		draw_circle(world_p + Vector2(14.0 * flip_x, -26.0), 4.5, Color(1.0, 0.85, 0.3, 0.85))
	elif (anim == "Gather" or anim == "Build") and sin(phase * 1.4) > 0.78:
		draw_circle(world_p + Vector2(11.0 * flip_x, -20.0), 3.0, Color(0.95, 0.82, 0.52, 0.85))

	var passengers := int(u.get("passengers", 0))
	if passengers > 0:
		for pi in range(passengers):
			draw_circle(world_p + Vector2(-12.0 + float(pi) * 6.0, -hp_bar_y - 10.0), 2.5, Color(0.25, 0.95, 1.0, 0.95))

	_draw_hp_bar(world_p + Vector2(-14, -hp_bar_y - 4), 28.0, int(u["hp"]), int(u["max_hp"]))


func _draw_build_ghost() -> void:
	var fp := build_ghost_footprint
	var col := Color(0.25, 1.0, 0.4, 0.55) if build_ghost_valid else Color(1.0, 0.25, 0.25, 0.55)
	for dy in range(fp):
		for dx in range(fp):
			var c := tile_to_iso_elevated(float(build_ghost_tile.x + dx), float(build_ghost_tile.y + dy))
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
		var center := tile_to_iso_elevated(float(build_ghost_tile.x) + float(fp) * 0.5, float(build_ghost_tile.y) + float(fp) * 0.5)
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
		"UnitCompositeBowman": return 112
		"UnitChariot": return 113
		"UnitChariotArcher": return 114
		"UnitHorseArcher": return 115
		"UnitWarElephant": return 116
		"UnitFishingBoat": return 117
		"UnitTradeBoat": return 118
		"UnitWarGalley": return 119
		"UnitTrireme": return 120
		"UnitTransportShip": return 121
		"UnitBigDaddy": return 122
		"UnitPhotonMan": return 123
		"UnitNukeTrooper": return 124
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
		"BuildingDock": return 216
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
