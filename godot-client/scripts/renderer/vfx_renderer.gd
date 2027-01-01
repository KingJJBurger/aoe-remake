extends RefCounted

const RendererStateScript := preload("res://scripts/renderer/renderer_state.gd")

var canvas: RendererStateScript


func _init(renderer: RendererStateScript) -> void:
	canvas = renderer


func _draw_build_ghost() -> void:
	# Multi-tile click-to-click wall line preview with live corner/direction alignment!
	if canvas.build_ghost_kind == 10 and not canvas.wall_preview_tiles.is_empty():
		var combined_walls := canvas._wall_tile_set.duplicate()
		for wt_p in canvas.wall_preview_tiles:
			combined_walls[wt_p] = true
		var my_age := 1
		var my_civ := "Greek"
		var local_pid := canvas.bridge.get_local_player_id() if canvas.bridge != null else 0
		for pl in canvas.snapshot.get("players", []):
			if int(pl.get("player_id", -1)) == local_pid:
				my_civ = str(pl.get("civ", "Greek"))
				var ptechs: Array = pl.get("techs", [])
				my_age = 3 if ptechs.has("FortifiedWall") else (2 if ptechs.has("MediumWall") else 1)
				break
		for wi in range(canvas.wall_preview_tiles.size()):
			var wt := canvas.wall_preview_tiles[wi]
			var w_ok := wi < canvas.wall_preview_valid.size() and canvas.wall_preview_valid[wi] != 0
			var wcol := (Color(0.18, 0.72, 1.0, 0.55) if w_ok else Color(1.0, 0.52, 0.0, 0.62)) if canvas.colorblind_mode else (Color(0.25, 1.0, 0.4, 0.55) if w_ok else Color(1.0, 0.25, 0.25, 0.55))
			var c := canvas.tile_to_iso_elevated(float(wt.x), float(wt.y))
			var poly := PackedVector2Array([
				c + Vector2(0, -canvas.HALF_H),
				c + Vector2(canvas.HALF_W, 0),
				c + Vector2(0, canvas.HALF_H),
				c + Vector2(-canvas.HALF_W, 0),
			])
			canvas.draw_colored_polygon(poly, wcol)
			var hx_neg := combined_walls.has(Vector2i(wt.x - 1, wt.y))
			var hx_pos := combined_walls.has(Vector2i(wt.x + 1, wt.y))
			var hy_neg := combined_walls.has(Vector2i(wt.x, wt.y - 1))
			var hy_pos := combined_walls.has(Vector2i(wt.x, wt.y + 1))
			var hx := hx_neg or hx_pos
			var hy := hy_neg or hy_pos
			var wvar := 1 if (hx_neg and hx_pos and not hy) else (0 if (hy_neg and hy_pos and not hx) else 2)
			var w_entry := canvas.theme_loader.get_wall_texture(canvas.bridge, my_age, [100, 180, 255], my_civ, wvar)
			if not w_entry.is_empty():
				var wpiv: Vector2 = w_entry["pivot"]
				var wsz: Vector2 = w_entry["draw_size"]
				var wtint := Color(0.6, 1.0, 0.65, 0.74) if w_ok else Color(1.0, 0.45, 0.45, 0.74)
				canvas.draw_texture_rect(w_entry["texture"], Rect2(c - wpiv, wsz), false, wtint)
			if wt == canvas.wall_anchor_tile:
				canvas.draw_polyline(PackedVector2Array([poly[0], poly[1], poly[2], poly[3], poly[0]]), Color(1.0, 0.90, 0.25, 0.98), 2.8)
		return

	var fp := canvas.build_ghost_footprint
	var col := (Color(0.18, 0.72, 1.0, 0.55) if canvas.build_ghost_valid else Color(1.0, 0.52, 0.0, 0.62)) if canvas.colorblind_mode else (Color(0.25, 1.0, 0.4, 0.55) if canvas.build_ghost_valid else Color(1.0, 0.25, 0.25, 0.55))
	for dy in range(fp):
		for dx in range(fp):
			var c := canvas.tile_to_iso_elevated(float(canvas.build_ghost_tile.x + dx), float(canvas.build_ghost_tile.y + dy))
			var poly := PackedVector2Array([
				c + Vector2(0, -canvas.HALF_H),
				c + Vector2(canvas.HALF_W, 0),
				c + Vector2(0, canvas.HALF_H),
				c + Vector2(-canvas.HALF_W, 0),
			])
			canvas.draw_colored_polygon(poly, col)

	var sprite_id := 200 + canvas.build_ghost_kind
	var my_age := 0
	var my_civ := "Greek"
	var my_col: Array = [100, 180, 255]
	var my_slot := 0
	var my_techs: Array = []
	var local_pid := canvas.bridge.get_local_player_id() if canvas.bridge != null else 0
	for pl in canvas.snapshot.get("players", []):
		if int(pl.get("player_id", -1)) == local_pid:
			my_civ = str(pl.get("civ", "Greek"))
			my_col = pl.get("color_rgb", [100, 180, 255])
			my_slot = int(pl.get("color_id", local_pid % 8))
			my_techs = pl.get("techs", [])
			match str(pl.get("age", "Stone")):
				"Tool": my_age = 1
				"Bronze": my_age = 2
				"Iron": my_age = 3
				_: my_age = 0
			break
	var entry: Dictionary
	if canvas.build_ghost_kind == 7:
		var tower_tier := 3 if my_techs.has("BallistaTower") else (2 if my_techs.has("GuardTower") else (1 if my_techs.has("SentryTower") else 0))
		entry = canvas.theme_loader.get_tower_texture(canvas.bridge, tower_tier, my_col, my_civ)
	else:
		entry = canvas.theme_loader.get_building_texture(canvas.bridge, sprite_id, my_age, my_col, my_civ)
	if not entry.is_empty():
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		var center_off := float(fp - 1) * 0.5
		var center := canvas.tile_to_iso_elevated(float(canvas.build_ghost_tile.x) + center_off, float(canvas.build_ghost_tile.y) + center_off)
		var g_tint := Color(0.6, 1.0, 0.65, 0.72) if canvas.build_ghost_valid else Color(1.0, 0.45, 0.45, 0.72)
		var g_mod := canvas._encode_pcol_modulate(my_slot, g_tint, canvas.theme_loader.is_original())
		canvas.draw_texture_rect(entry["texture"], Rect2(center - pivot, draw_size), false, g_mod)


func draw_effects(min_x: int, max_x: int, min_y: int, max_y: int, is_orig: bool, player_colors: Dictionary) -> void:
	# 4. Rally Point Flag (authentic 1997 waving flag in Original theme!)
	if canvas.selected_building_id >= 0:
		for b in canvas.snapshot.get("buildings", []):
			if int(b["id"]) == canvas.selected_building_id and b.get("rally_point") != null:
				var rp: Dictionary = b["rally_point"]
				var rpos := canvas.tile_to_iso_elevated(float(rp["x"]) + 0.5, float(rp["y"]) + 0.5)
				var rf_fx := canvas.theme_loader.get_fx_strip("rally_flag") if is_orig else {}
				if not rf_fx.is_empty():
					var f_cnt := int(rf_fx["count"])
					var fi := int(floor(canvas._anim_time * 8.0)) % maxi(f_cnt, 1)
					canvas._draw_fx_frame(rf_fx, fi, rpos, Color.WHITE)
				else:
					canvas.draw_line(rpos, rpos + Vector2(0, -24), Color(0.95, 0.85, 0.3), 2.0)
					canvas.draw_polygon(
						PackedVector2Array([rpos + Vector2(0, -24), rpos + Vector2(14, -19), rpos + Vector2(0, -14)]),
						PackedColorArray([Color(0.25, 0.85, 1.0)])
					)
				break

	# 5. Projectiles (Authentic 1997 SLPs + Ground Shadows 709 s_abolt, 710 s_arrow, 711 s_cbolt!)
	var boulder_fx := canvas.theme_loader.get_fx_strip("proj_boulder") if is_orig else {}
	var boulder_flame_fx := canvas.theme_loader.get_fx_strip("proj_boulder_flame") if is_orig else {}
	var arrow_fx := canvas.theme_loader.get_fx_strip("proj_arrow") if is_orig else {}
	var arrow_flame_fx := canvas.theme_loader.get_fx_strip("proj_arrow_flame") if is_orig else {}
	var bolt_fx := canvas.theme_loader.get_fx_strip("proj_bolt") if is_orig else {}
	var bolt_flame_fx := canvas.theme_loader.get_fx_strip("proj_bolt_flame") if is_orig else {}
	var spear_fx := canvas.theme_loader.get_fx_strip("proj_spear") if is_orig else {}
	var rocket_fx := canvas.theme_loader.get_fx_strip("proj_rocket") if is_orig else {}
	var laser_fx := canvas.theme_loader.get_fx_strip("proj_laser") if is_orig else {}
	var shadow_arrow_fx := canvas.theme_loader.get_fx_strip("proj_shadow_arrow") if is_orig else {}
	var shadow_bolt_fx := canvas.theme_loader.get_fx_strip("proj_shadow_bolt") if is_orig else {}
	var shadow_boulder_fx := canvas.theme_loader.get_fx_strip("proj_shadow_boulder") if is_orig else {}
	for proj in canvas.snapshot.get("projectiles", []):
		var raw_p := Vector2(float(proj["pos_x_milli"]) / 1000.0, float(proj["pos_y_milli"]) / 1000.0)
		var ip_p: Vector2 = canvas.interp_proj_pos(int(proj["id"]), raw_p)
		var px: float = ip_p.x
		var py: float = ip_p.y
		if px < min_x - 3 or px > max_x + 3 or py < min_y - 3 or py > max_y + 3:
			continue
		var tx_p := float(proj["target_x_milli"]) / 1000.0
		var ty_p := float(proj["target_y_milli"]) / 1000.0
		var sx_p := float(proj.get("start_x_milli", int(proj["pos_x_milli"]))) / 1000.0
		var sy_p := float(proj.get("start_y_milli", int(proj["pos_y_milli"]))) / 1000.0
		var is_flaming: bool = bool(proj.get("flaming", false))
		var pkind := str(proj.get("kind", "Arrow"))

		var base_p := canvas.tile_to_iso_elevated(px, py)
		var s_pos := canvas.tile_to_iso_elevated(sx_p, sy_p)
		var t_pos_ground := canvas.tile_to_iso_elevated(tx_p, ty_p)
		var total_dist := maxf(s_pos.distance_to(t_pos_ground), 1.0)
		var travel_frac := clampf(s_pos.distance_to(base_p) / total_dist, 0.0, 1.0)
		var arc_h := 0.0
		match pkind:
			"Boulder": arc_h = clampf(total_dist * 0.28, 30.0, 96.0)
			"Arrow", "Stone", "Spear": arc_h = clampf(total_dist * 0.12, 8.0, 30.0)
			"Bolt": arc_h = clampf(total_dist * 0.05, 4.0, 12.0)
		var arc_y := -sin(travel_frac * PI) * arc_h
		var p_pos := base_p + Vector2(0.0, -16.0 + arc_y)
		# Instantaneous tangent along parabolic trajectory (tilts up on launch, dips down on impact!)
		var arc_vel := (t_pos_ground - s_pos) + Vector2(0.0, -cos(travel_frac * PI) * PI * arc_h)
		var dir := arc_vel.normalized()
		if dir.length() < 0.01:
			dir = Vector2.RIGHT
		var anim_f3 := int(floor(canvas._anim_time * 16.0 + px * 2.0 + py * 3.0)) % 3

		# Authentic 1997 ground shadows (SLP 709 s_abolt, 710 s_arrow, 711 s_cbolt) projected onto terrain at base_p
		if canvas.video_show_shadows:
			var ground_dir := (t_pos_ground - s_pos).normalized()
			if ground_dir.length() < 0.01:
				ground_dir = Vector2.RIGHT
			match pkind:
				"Boulder":
					if not shadow_boulder_fx.is_empty():
						var sbcnt := int(shadow_boulder_fx["count"])
						var sbidx := int(floor(canvas._anim_time * 18.0 + px * 3.0)) % maxi(sbcnt, 1)
						canvas._draw_fx_frame(shadow_boulder_fx, sbidx, base_p, Color.WHITE)
					else:
						canvas.draw_set_transform(base_p, 0.0, Vector2(1.0, 0.5))
						canvas.draw_circle(Vector2.ZERO, 6.0, Color(0.0, 0.0, 0.0, 0.28))
						canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				"Bolt":
					if not shadow_bolt_fx.is_empty():
						var sbidx := int(round(fposmod(atan2(ground_dir.y, ground_dir.x), TAU) / TAU * 8.0)) % 8
						sbidx = clampi(sbidx, 0, maxi(int(shadow_bolt_fx["count"]) - 1, 0))
						canvas._draw_fx_frame(shadow_bolt_fx, sbidx, base_p, Color.WHITE)
				"Arrow", "Spear":
					if not shadow_arrow_fx.is_empty():
						var sa_flip := -1.0 if ground_dir.x > 0.0 else 1.0
						var sa_t := acos(clampf(ground_dir.y, -1.0, 1.0)) / PI
						var saidx := clampi(int(round(sa_t * float(int(shadow_arrow_fx["count"]) - 1))), 0, maxi(int(shadow_arrow_fx["count"]) - 1, 0))
						canvas.draw_set_transform(base_p, 0.0, Vector2(sa_flip, 1.0))
						canvas._draw_fx_frame(shadow_arrow_fx, saidx, Vector2.ZERO, Color.WHITE)
						canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		match pkind:
			"Laser":
				if not laser_fx.is_empty():
					var lang := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 8.0)) % 8
					var lidx := clampi(lang * 2 + (int(floor(canvas._anim_time * 20.0)) % 2), 0, maxi(int(laser_fx["count"]) - 1, 0))
					canvas._draw_fx_frame(laser_fx, lidx, p_pos, Color.WHITE)
				else:
					canvas.draw_line(p_pos - dir * 32.0, p_pos + dir * 12.0, Color(0.15, 0.92, 1.0, 0.45), 7.0)
					canvas.draw_line(p_pos - dir * 28.0, p_pos + dir * 10.0, Color(0.85, 1.0, 1.0, 0.98), 2.8)
			"Rocket":
				if not rocket_fx.is_empty():
					var r_flip := -1.0 if dir.x > 0.0 else 1.0
					var r_t := acos(clampf(dir.y, -1.0, 1.0)) / PI
					var ridx := clampi(int(round(r_t * float(int(rocket_fx["count"]) - 1))), 0, maxi(int(rocket_fx["count"]) - 1, 0))
					canvas.draw_set_transform(p_pos, 0.0, Vector2(r_flip, 1.0))
					canvas._draw_fx_frame(rocket_fx, ridx, Vector2.ZERO, Color.WHITE)
					canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				else:
					canvas.draw_line(p_pos - dir * 26.0, p_pos, Color(1.0, 0.55, 0.12, 0.55), 5.5)
					canvas.draw_line(p_pos - dir * 14.0, p_pos + dir * 6.0, Color(1.0, 0.92, 0.35, 1.0), 3.0)
					canvas.draw_circle(p_pos + dir * 6.0, 3.8, Color(1.0, 0.25, 0.1, 1.0))
			"Nuke":
				canvas.draw_circle(p_pos, 16.0, Color(1.0, 0.65, 0.10, 0.35))
				canvas.draw_circle(p_pos, 9.0, Color(1.0, 0.92, 0.45, 0.85))
				canvas.draw_circle(p_pos, 4.5, Color(1.0, 1.0, 1.0, 1.0))
			"Boulder":
				# Authentic 1997 catapult rock / flaming boulder (SLP 360 droprock / SLP 461 flamrock; ground shadow drawn above!)
				var bfx := boulder_flame_fx if (is_flaming and not boulder_flame_fx.is_empty()) else boulder_fx
				if not bfx.is_empty():
					var bcnt := int(bfx["count"])
					var bidx := int(floor(canvas._anim_time * 18.0 + px * 3.0)) % maxi(bcnt, 1)
					canvas._draw_fx_frame(bfx, bidx, p_pos, Color.WHITE)
				else:
					if is_flaming:
						canvas.draw_circle(p_pos, 9.0, Color(1.0, 0.42, 0.05, 0.48))
						canvas.draw_circle(p_pos, 6.2, Color(1.0, 0.76, 0.16, 0.96))
						canvas.draw_circle(p_pos, 3.2, Color(1.0, 0.96, 0.72, 1.0))
					else:
						canvas.draw_circle(p_pos, 6.2, Color(0.56, 0.54, 0.50, 1.0))
						canvas.draw_circle(p_pos + Vector2(-1.5, -1.5), 2.2, Color(0.82, 0.80, 0.76, 1.0))
			"Bolt":
				if is_flaming and not bolt_flame_fx.is_empty():
					# Authentic SLP 265 bolt_flm: 5 mirrored angles (S->SW->W->NW->N) x 3 flame frames
					var b_flip := -1.0 if dir.x > 0.0 else 1.0
					var b_t := acos(clampf(dir.y, -1.0, 1.0)) / PI
					var b_ang := clampi(int(round(b_t * 4.0)), 0, 4)
					var bidx := clampi(b_ang * 3 + anim_f3, 0, maxi(int(bolt_flame_fx["count"]) - 1, 0))
					canvas.draw_set_transform(p_pos, 0.0, Vector2(b_flip, 1.0))
					canvas._draw_fx_frame(bolt_flame_fx, bidx, Vector2.ZERO, Color.WHITE)
					canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				elif not bolt_fx.is_empty():
					# Authentic SLP 242 arr_bolt: 8 full compass angles (0=E clockwise)
					var bidx := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 8.0)) % 8
					bidx = clampi(bidx, 0, maxi(int(bolt_fx["count"]) - 1, 0))
					canvas._draw_fx_frame(bolt_fx, bidx, p_pos, Color.WHITE)
				else:
					var tail := p_pos - dir * 19.0
					var tip := p_pos + dir * 8.0
					if is_flaming:
						canvas.draw_line(tail, tip, Color(0.55, 0.30, 0.12, 1.0), 3.0)
						canvas.draw_circle(tip, 4.4, Color(1.0, 0.48, 0.08, 0.85))
						canvas.draw_circle(tip, 2.5, Color(1.0, 0.94, 0.36, 1.0))
					else:
						canvas.draw_line(tail, tip, Color(0.35, 0.24, 0.14, 1.0), 3.0)
						canvas.draw_circle(tip, 3.0, Color(0.92, 0.95, 1.0, 1.0))
			"Spear":
				if not spear_fx.is_empty():
					# Authentic SLP 608 spear: 32 full compass angles (0=E clockwise)
					var sidx := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 32.0)) % 32
					sidx = clampi(sidx, 0, maxi(int(spear_fx["count"]) - 1, 0))
					canvas._draw_fx_frame(spear_fx, sidx, p_pos, Color.WHITE)
				else:
					var tail := p_pos - dir * 16.0
					var tip := p_pos + dir * 7.0
					canvas.draw_line(tail, tip, Color(0.54, 0.36, 0.18, 1.0), 2.5)
					canvas.draw_circle(tip, 2.5, Color(0.88, 0.86, 0.80, 1.0))
			"Stone":
				canvas.draw_circle(p_pos, 3.2, Color(0.68, 0.68, 0.72, 1.0))
			_:
				if is_flaming and not arrow_flame_fx.is_empty():
					# Authentic SLP 252 arw_flm: 32 full compass angles (0=E clockwise) x 3 flame frames
					var a_ang := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 32.0)) % 32
					var aidx := clampi(a_ang * 3 + anim_f3, 0, maxi(int(arrow_flame_fx["count"]) - 1, 0))
					canvas._draw_fx_frame(arrow_flame_fx, aidx, p_pos, Color.WHITE)
				elif not arrow_fx.is_empty():
					# Authentic SLP 243 arrow: 37 mirrored angles (S->SW->W->NW->N)
					var a_flip := -1.0 if dir.x > 0.0 else 1.0
					var a_t := acos(clampf(dir.y, -1.0, 1.0)) / PI
					var aidx := clampi(int(round(a_t * float(int(arrow_fx["count"]) - 1))), 0, maxi(int(arrow_fx["count"]) - 1, 0))
					canvas.draw_set_transform(p_pos, 0.0, Vector2(a_flip, 1.0))
					canvas._draw_fx_frame(arrow_fx, aidx, Vector2.ZERO, Color.WHITE)
					canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				else:
					var tail := p_pos - dir * 13.0
					var tip := p_pos + dir * 6.0
					if is_flaming:
						canvas.draw_line(tail, tip, Color(0.62, 0.32, 0.12, 1.0), 2.2)
						canvas.draw_circle(tip, 3.8, Color(1.0, 0.48, 0.06, 0.90))
						canvas.draw_circle(tip, 2.0, Color(1.0, 0.94, 0.38, 1.0))
					else:
						canvas.draw_line(tail - dir * 8.0, tail, Color(1.0, 0.95, 0.75, 0.45), 1.5)
						canvas.draw_line(tail, tip, Color(0.48, 0.30, 0.14, 1.0), 2.2)
						canvas.draw_circle(tip, 2.2, Color(0.92, 0.94, 0.98, 1.0))

	# 5a. Catapult impact explosions (Original SLP 409 `explo2` or blast ring fallback!)
	var explo_fx := canvas.theme_loader.get_fx_strip("explosion_cata") if is_orig else {}
	for ex in canvas._explosions:
		var epos: Vector2 = ex["pos"]
		var en := clampf(float(ex["age"]) / maxf(float(ex["duration"]), 0.01), 0.0, 1.0)
		if not explo_fx.is_empty():
			var ecnt := int(explo_fx["count"])
			var ei := clampi(int(floor(en * float(ecnt))), 0, maxi(ecnt - 1, 0))
			canvas._draw_fx_frame(explo_fx, ei, epos, Color(1.0, 1.0, 1.0, 1.0 - en * 0.2))
		else:
			var r_ex := lerpf(10.0, 38.0, en)
			canvas.draw_circle(epos, r_ex * 0.75, Color(1.0, 0.52, 0.12, (1.0 - en) * 0.55))
			canvas.draw_arc(epos, r_ex, 0.0, TAU, 18, Color(1.0, 0.85, 0.30, (1.0 - en) * 0.92), 3.0)

	# 5b. Command target pulse markers (authentic 1997 converging red arrows in Original theme!)
	var mc_fx := canvas.theme_loader.get_fx_strip("move_click") if is_orig else {}
	for m in canvas._command_markers:
		var pos: Vector2 = m["pos"]
		var col: Color = m["color"]
		var t_norm := clampf(float(m["age"]) / maxf(float(m["duration"]), 0.01), 0.0, 1.0)
		if not mc_fx.is_empty():
			var f_cnt := int(mc_fx["count"])
			var fi := clampi(int(floor(t_norm * float(f_cnt))), 0, maxi(f_cnt - 1, 0))
			canvas._draw_fx_frame(mc_fx, fi, pos, Color(1.0, 1.0, 1.0, 1.0 - t_norm * 0.25))
		else:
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
			canvas.draw_polyline(diamond, Color(col.r, col.g, col.b, alpha), 2.5, true)

	# 5c. Active Team Signal Flares (pulsing golden/team isometric beacons!)
	for fl in canvas.snapshot.get("flares", []):
		var ft: Dictionary = fl["tile"]
		var fx: float = float(ft["x"]) + 0.5
		var fy: float = float(ft["y"]) + 0.5
		if fx < min_x - 3 or fx > max_x + 3 or fy < min_y - 3 or fy > max_y + 3:
			continue
		var fpos := canvas.tile_to_iso_elevated(fx, fy)
		var fl_owner := int(fl.get("player_id", 0))
		var rgb: Array = player_colors.get(fl_owner, [255, 220, 60])
		var fcol := Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0)
		var pulse := fmod(canvas._anim_time * 2.2, 1.0)
		for ring_i in range(2):
			var rp := fmod(pulse + float(ring_i) * 0.5, 1.0)
			var rx := lerpf(10.0, 44.0, rp)
			var ry := rx * 0.5
			var alpha := (1.0 - rp) * 0.92
			var fpoly := PackedVector2Array([
				fpos + Vector2(0.0, -ry),
				fpos + Vector2(rx, 0.0),
				fpos + Vector2(0.0, ry),
				fpos + Vector2(-rx, 0.0),
				fpos + Vector2(0.0, -ry),
			])
			canvas.draw_polyline(fpoly, Color(fcol.r, fcol.g, fcol.b, alpha), 3.0, true)
		canvas.draw_line(fpos, fpos + Vector2(0.0, -48.0), Color(1.0, 0.95, 0.45, 0.85), 2.5)
		canvas.draw_circle(fpos + Vector2(0.0, -48.0), 5.0 + sin(canvas._anim_time * 9.0) * 1.6, Color(1.0, 0.92, 0.30, 0.95))

	# 6. Build Ghost & Selection Box
	if canvas.build_ghost_kind >= 0:
		_draw_build_ghost()

	if canvas.drag_box_active:
		canvas.draw_rect(canvas.drag_box_rect, Color(0.25, 0.9, 0.35, 0.18), true)
		canvas.draw_rect(canvas.drag_box_rect, Color(0.35, 1.0, 0.45, 0.95), false, 2.4)
