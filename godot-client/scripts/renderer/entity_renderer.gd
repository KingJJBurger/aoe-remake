extends RefCounted

const RendererStateScript := preload("res://scripts/renderer/renderer_state.gd")

var canvas: RendererStateScript


func _init(renderer: RendererStateScript) -> void:
	canvas = renderer


# Original clips run on the continuous simulation clock (smooth 60 FPS, freezes cleanly on pause!).
func _clip_frame(sheet: Dictionary, state: int, uid: int, fallback_fps: float, speed_ratio: float = 1.0, anim_key: String = "") -> int:
	var sim_ms := canvas._sim_anim_time_ms
	if not anim_key.is_empty():
		var prev_anim := str(canvas._unit_anim_state_prev.get(uid, ""))
		if prev_anim != anim_key:
			canvas._unit_anim_state_prev[uid] = anim_key
			canvas._unit_anim_start_ms[uid] = sim_ms
	if sheet["state_frames"].is_empty():
		var eff_fps := fallback_fps * (speed_ratio if state == 1 else 1.0)
		return int(floor(canvas._anim_time * eff_fps + float(uid) * 0.73)) % int(sheet["cols"])
	var count := int(sheet["state_frames"][state])
	var duration := maxi(1, int(sheet["frame_ms"][state]))
	var delay := int(sheet["replay_ms"][state])
	var cycle_ms := maxi(1, count * duration + delay)
	var elapsed := 0
	if state == 1:
		# EMPIRES.DAT F61 (`speed_mult`): scale Walk stride speed proportionally to effective unit speed!
		var spm_arr: Array = sheet.get("speed_mult", [])
		var spm := float(spm_arr[1]) if spm_arr.size() > 1 else 1.0
		var ratio := clampf(speed_ratio, 0.45, 2.40) if spm > 0.05 else 1.0
		var prev_ms := float(canvas._unit_walk_last_ms.get(uid, -1.0))
		var acc_ms := float(canvas._unit_walk_phase_ms.get(uid, float((uid * 137) % cycle_ms)))
		var dt_ms := sim_ms - prev_ms
		if prev_ms >= 0.0 and dt_ms >= 0.0 and dt_ms <= 2000.0:
			acc_ms = fmod(acc_ms + dt_ms * ratio, float(cycle_ms))
		elif prev_ms < 0.0 or dt_ms < 0.0:
			acc_ms = fmod(sim_ms * ratio + float(uid * 137), float(cycle_ms))
		canvas._unit_walk_last_ms[uid] = sim_ms
		canvas._unit_walk_phase_ms[uid] = acc_ms
		elapsed = int(acc_ms)
	elif state == 2 and not anim_key.is_empty():
		# Start Gather / Build / Heal / Convert cleanly on frame 0 when entering the action state!
		var start_ms := float(canvas._unit_anim_start_ms.get(uid, sim_ms))
		elapsed = maxi(0, int(sim_ms - start_ms))
	else:
		elapsed = int(sim_ms) + uid * 137
	var phase := elapsed % cycle_ms
	return int(phase / duration) if phase < count * duration else 0


func _draw_corpse(c: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary) -> void:
	var ux: float = float(c["pos_x_milli"]) / 1000.0
	var uy: float = float(c["pos_y_milli"]) / 1000.0
	var world_p := canvas.tile_to_iso_elevated(ux, uy)
	var pct: float = clampf(float(c.get("progress_pct", 50)) / 100.0, 0.0, 1.0)
	var fade := clampf(1.0 - maxf(0.0, (pct - 0.72) / 0.28), 0.0, 1.0)
	var sprite_id := canvas._sprite_enum_to_id(str(c["sprite"]))
	var facing_left: bool = bool(c.get("facing_left", false))
	var owner_id: int = int(c["owner"])
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8))
	var is_orig := canvas.theme_loader.is_original()
	var tier := int(c.get("upgrade_tier", 0))
	var elapsed_ms := int(c.get("elapsed_ms", 0))
	var is_animal := sprite_id in [304, 305, 309, 313]

	# 1. Harvested Animal Skeleton (`ds_gazel`/`ds_eleph`/`ds_lion`/`ds_gator` final skeleton frame!)
	if is_animal:
		var dsheet := canvas.theme_loader.get_decay_sheet(sprite_id, 0)
		if not dsheet.is_empty():
			var dframes := maxi(1, int(dsheet.get("frames", 4)))
			var row_idx := 1
			var flip_x := 1.0 if facing_left else -1.0
			canvas.draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
			canvas._draw_sheet_frame(dsheet, row_idx, dframes - 1, Color(1.0, 1.0, 1.0, fade))
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return
		# Stylized skeleton fallback for non-original themes
		canvas.draw_set_transform(world_p, 0.0, Vector2(1.0, 0.55))
		canvas.draw_arc(Vector2(-4, 0), 8.0, 0.0, TAU, 10, Color(0.92, 0.90, 0.82, fade * 0.85), 2.2)
		canvas.draw_line(Vector2(-10, -2), Vector2(10, 2), Color(0.95, 0.93, 0.86, fade * 0.9), 2.5)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	# 2. Soldier / Villager / Siege: play full Death animation (`d_*`), then authentic `ds_*` rotting -> skeleton decay!
	var sheet := canvas.theme_loader.get_unit_sheet(sprite_id, tier)
	var dsheet_u := canvas.theme_loader.get_decay_sheet(sprite_id, tier) if is_orig else {}
	var death_dur_ms := 900
	if not sheet.is_empty() and not sheet["state_frames"].is_empty():
		death_dur_ms = int(sheet["state_frames"][3]) * maxi(1, int(sheet["frame_ms"][3]))

	if not dsheet_u.is_empty() and elapsed_ms >= death_dur_ms:
		var dframes := maxi(1, int(dsheet_u.get("frames", 6)))
		# Advance through the 6 rotting->skeleton stages (or 3 siege wreckage stages) over the corpse lifetime
		var decay_frac := clampf((pct - 0.08) / 0.78, 0.0, 1.0)
		var dcol := clampi(int(floor(decay_frac * float(dframes))), 0, dframes - 1)
		var drow := 1
		var dflip := 1.0 if facing_left else -1.0
		var dmod := canvas._encode_pcol_modulate(p_slot, Color(1.0, 0.98, 0.96, fade), is_orig)
		canvas.draw_set_transform(world_p, 0.0, Vector2(dflip, 1.0))
		canvas._draw_sheet_frame(dsheet_u, drow, dcol, dmod)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	if not sheet.is_empty():
		var col_idx := mini(int(pct * 4.0), int(sheet["cols"]) - 1)
		if not sheet["state_frames"].is_empty():
			col_idx = mini(elapsed_ms / maxi(1, int(sheet["frame_ms"][3])), int(sheet["state_frames"][3]) - 1)
		var angles: int = int(sheet.get("angles", 1))
		var row_idx := 3 * angles + (1 if angles == 5 else 0)
		var flip_x := (1.0 if facing_left else -1.0) if angles == 5 else (-1.0 if facing_left else 1.0)
		var cmod := canvas._encode_pcol_modulate(p_slot, Color(1.0, 0.95, 0.95, fade), is_orig)
		canvas.draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
		canvas._draw_sheet_frame(sheet, row_idx, col_idx, cmod)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var flip_x := -1.0 if facing_left else 1.0
		var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
		var entry := canvas.theme_loader.get_sprite_texture(canvas.bridge, sprite_id, col_arr)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			canvas.draw_set_transform(world_p, 1.4 * minf(pct * 2.0, 1.0) * flip_x, Vector2(flip_x, 1.0))
			canvas.draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color(0.8, 0.7, 0.7, fade))
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_resource(r: Dictionary, tint: Color) -> void:
	var rid := int(r["id"])
	var is_huntable: bool = bool(r.get("is_huntable", false))
	var rx: float = float(r.get("pos_x_milli", int(r["tile"]["x"]) * 1000 + 500)) / 1000.0
	var ry: float = float(r.get("pos_y_milli", int(r["tile"]["y"]) * 1000 + 500)) / 1000.0
	if is_huntable:
		var rp: Vector2 = canvas.interp_wildlife_pos(rid, Vector2(rx, ry))
		rx = rp.x
		ry = rp.y
	var world_p := canvas.tile_to_iso_elevated(rx, ry)
	var sprite_id := canvas._sprite_enum_to_id(str(r["sprite"]))
	var alive: bool = bool(r.get("alive", false))
	var hp: int = int(r.get("hp", 0))
	var max_hp: int = int(r.get("max_hp", 0))

	var hl_col := canvas._entity_highlight_color("resource", rid)
	if hl_col.a > 0.01:
		var hr := 28.0 if sprite_id == 305 else 21.0
		canvas.draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
		canvas.draw_arc(Vector2.ZERO, hr, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.75), 4.2)
		canvas.draw_arc(Vector2.ZERO, hr, 0.0, TAU, 22, hl_col, 2.5)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Dead huntable animal carcass -> authentic 4-stage meat-to-skeleton butcher frames (`ds_*`)!
	if is_huntable and not alive:
		var dsheet := canvas.theme_loader.get_decay_sheet(sprite_id, 0)
		if not dsheet.is_empty():
			var fdir_d := int(r.get("facing_dir", 1))
			var mapped_d := canvas._facing_to_5angle(fdir_d)
			var rem_meat := int(r.get("remaining", 0))
			var init_meat := 300 if sprite_id == 305 else (150 if sprite_id == 304 else 100)
			var dframes := maxi(1, int(dsheet.get("frames", 4)))
			var meat_stage := 0
			if rem_meat <= 0:
				meat_stage = dframes - 1
			else:
				var used_ratio := clampf(1.0 - float(rem_meat) / float(maxi(init_meat, 1)), 0.0, 0.99)
				# Frames 0..2 = meat progressively butchered; frame 3 = clean skeleton when depleted
				meat_stage = clampi(int(floor(used_ratio * float(maxi(dframes - 1, 1)))), 0, maxi(dframes - 2, 0))
			canvas.draw_set_transform(world_p, 0.0, Vector2(float(mapped_d.y), 1.0))
			canvas._draw_sheet_frame(dsheet, mapped_d.x, meat_stage, tint)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return

	# Animated 5-direction Gazelles, Elephants, Lions & Crocodiles (calm Walk vs active Run/Leap!)
	if is_huntable:
		var raw_anim := int(r.get("anim_state", 0 if alive else 3))
		var is_sprinting := alive and raw_anim == 4
		var wsheet := canvas.theme_loader.get_wildlife_run_sheet(sprite_id) if is_sprinting else {}
		if wsheet.is_empty():
			wsheet = canvas.theme_loader.get_wildlife_sheet(sprite_id)
		if not wsheet.is_empty():
			var state_idx := 1 if is_sprinting else clampi(raw_anim, 0, 3)
			var fdir := int(r.get("facing_dir", 1))
			var mapped := canvas._facing_to_5angle(fdir)
			var angles: int = int(wsheet.get("angles", 5))
			var row_idx := state_idx * angles + mapped.x
			var flip_x := float(mapped.y)
			var cols: int = int(wsheet["cols"])
			var col_idx := cols - 1 if wsheet["state_frames"].is_empty() else int(wsheet["state_frames"][state_idx]) - 1
			if alive:
				var fps := 10.5 if is_sprinting else (6.5 if state_idx == 1 else (7.0 if state_idx == 2 else 2.2))
				col_idx = _clip_frame(wsheet, state_idx, rid, fps)
			var pivot: Vector2 = wsheet["pivot"]
			canvas.draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
			canvas._draw_sheet_frame(wsheet, row_idx, col_idx, tint)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			if alive and max_hp > 0 and hp < max_hp:
				var bar_w := 30.0 if sprite_id == 305 else 22.0
				var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
				var bar_col := (Color(0.14, 0.66, 1.0) if ratio > 0.5 else (Color(0.95, 0.82, 0.22) if ratio > 0.25 else Color(0.98, 0.48, 0.08))) if canvas.colorblind_mode else (Color(0.28, 0.88, 0.34) if ratio > 0.5 else (Color(0.96, 0.74, 0.18) if ratio > 0.25 else Color(0.95, 0.25, 0.2)))
				_draw_bar(world_p + Vector2(-bar_w * 0.5, -pivot.y - 6.0), bar_w, ratio, bar_col)
			return

	var entry: Dictionary = {}
	if canvas.theme_loader.is_original():
		if sprite_id == 314:
			var wfx := canvas.theme_loader.get_fx_strip("whale_swim")
			if not wfx.is_empty():
				var wcnt := int(wfx["count"])
				var widx := floori(canvas.whale_phase_ms(int(canvas.snapshot.get("tick", 0)), rid) / 90.0)
				if widx >= wcnt:
					return
				canvas._draw_fx_frame(wfx, widx, world_p, tint)
				return
		if sprite_id == 310:
			var stump_stems := ["resource_tree_stump", "resource_tree_stump_1", "resource_tree_stump_2", "resource_tree_stump_3"]
			entry = canvas.theme_loader.get_named_original_sprite(stump_stems[rid % stump_stems.size()], 310)
		elif sprite_id == 302:
			var gold_stems := [
				"resource_gold_mine", "resource_gold_mine_1", "resource_gold_mine_2",
				"resource_gold_mine_3", "resource_gold_mine_4", "resource_gold_mine_5",
				"resource_gold_mine_6",
			]
			var tx_g := int(floor(rx))
			var ty_g := int(floor(ry))
			entry = canvas.theme_loader.get_named_original_sprite(gold_stems[posmod(rid * 31 + tx_g * 17 + ty_g * 13, gold_stems.size())], 302)
		elif sprite_id == 303:
			var stone_stems := [
				"resource_stone_mine", "resource_stone_mine_1", "resource_stone_mine_2",
				"resource_stone_mine_3", "resource_stone_mine_4", "resource_stone_mine_5",
				"resource_stone_mine_6",
			]
			var tx_s := int(floor(rx))
			var ty_s := int(floor(ry))
			entry = canvas.theme_loader.get_named_original_sprite(stone_stems[posmod(rid * 31 + tx_s * 17 + ty_s * 13, stone_stems.size())], 303)
		elif sprite_id == 301:
			var tx_i := int(floor(rx))
			var ty_i := int(floor(ry))
			var ttype := canvas.tile_type_at(tx_i, ty_i)
			var elev := canvas.elevation_at(tx_i, ty_i)
			var tree_stem := "resource_tree"
			if ttype == 2:
				var palms := ["resource_tree_palm1", "resource_tree_palm2", "resource_tree_palm3", "resource_tree_palm4"]
				tree_stem = palms[rid % palms.size()]
			elif elev >= 2:
				var pines := ["resource_tree_pine1", "resource_tree_pine2", "resource_tree_pine3", "resource_tree_pine4"]
				tree_stem = pines[rid % pines.size()]
			else:
				var oaks := ["resource_tree_oak1", "resource_tree_oak2", "resource_tree_oak3", "resource_tree_oak4", "resource_tree_oak5"]
				tree_stem = oaks[rid % oaks.size()]
			entry = canvas.theme_loader.get_named_original_sprite(tree_stem, 301)
	if entry.is_empty():
		entry = canvas.theme_loader.get_sprite_texture(canvas.bridge, sprite_id, [180, 180, 180])
	if entry.is_empty():
		return
	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	if sprite_id != 306 and sprite_id != 310 and not canvas.theme_loader.is_original() and canvas.video_show_shadows:
		canvas.draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
		canvas.draw_circle(Vector2.ZERO, draw_size.x * 0.28, Color(0, 0, 0, 0.24 * tint.r))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if is_huntable and not alive:
		# Fallen carcass fallback for non-original themes (tilted + slightly tinted)
		canvas.draw_set_transform(world_p, 1.25, Vector2(1.0, 0.85))
		canvas.draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color(tint.r * 0.78, tint.g * 0.65, tint.b * 0.62, 1.0))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var bob := sin(canvas._anim_time * 3.0 + float(int(r["id"]))) * 2.0 if (is_huntable or sprite_id == 306) else 0.0
		var flip_h := -1.0 if (is_huntable and int(r.get("facing_dir", 1)) in [3, 4, 5]) else 1.0
		canvas.draw_set_transform(world_p + Vector2(0, bob), 0.0, Vector2(flip_h, 1.0))
		canvas.draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, tint)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if is_huntable and alive and max_hp > 0 and hp < max_hp:
			var bar_w := 30.0 if sprite_id == 305 else 22.0
			var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
			var bar_col := (Color(0.14, 0.66, 1.0) if ratio > 0.5 else Color(0.98, 0.48, 0.08)) if canvas.colorblind_mode else (Color(0.28, 0.88, 0.34) if ratio > 0.5 else Color(0.95, 0.30, 0.22))
			_draw_bar(world_p + Vector2(-bar_w * 0.5, -pivot.y - 6.0), bar_w, ratio, bar_col)


func _draw_ruin(rn: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary, tint: Color) -> void:
	var rt: Dictionary = rn["tile"]
	var world_p := canvas.tile_to_iso_elevated(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
	var owner_val = rn.get("owner", null)
	var is_owned := owner_val != null
	var owner_id: int = int(owner_val) if is_owned else -1
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8)) if is_owned else 0
	var team_col := Color(0.86, 0.80, 0.66)
	if is_owned:
		var col_arr: Array = player_colors.get(owner_id, [220, 195, 95])
		team_col = Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	canvas.draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
	canvas.draw_arc(Vector2.ZERO, 20.0, 0.0, TAU, 20, Color(team_col.r, team_col.g, team_col.b, 0.88 if is_owned else 0.48), 2.4)
	var rn_hl := canvas._entity_highlight_color("ruin", int(rn.get("id", -1)))
	if rn_hl.a > 0.01:
		canvas.draw_arc(Vector2.ZERO, 24.5, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.78), 4.2)
		canvas.draw_arc(Vector2.ZERO, 24.5, 0.0, TAU, 22, rn_hl, 2.6)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var stem := "map_ruin" if is_owned else "map_ruin_gaia"
	var rdict := canvas.theme_loader.get_named_original_sprite(stem, 311)
	if not rdict.is_empty() and rdict.get("texture") != null:
		var tex: Texture2D = rdict["texture"]
		var hx := float(rdict.get("anchor_x", float(tex.get_width()) * 0.5))
		var hy := float(rdict.get("anchor_y", float(tex.get_height()) * 0.72))
		var rmod := canvas._encode_pcol_modulate(p_slot, tint, is_owned) if canvas.theme_loader.is_original() else tint
		canvas.draw_texture(tex, world_p - Vector2(hx, hy), rmod)
	else:
		canvas.draw_rect(Rect2(world_p - Vector2(12, 20), Vector2(24, 22)), team_col * tint)


func _draw_artifact(a: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary, tint: Color) -> void:
	var aid: int = int(a["id"])
	var ax: float = float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
	var ay: float = float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
	var ap: Vector2 = canvas.interp_artifact_pos(aid, Vector2(ax, ay))
	var world_p := canvas.tile_to_iso_elevated(ap.x, ap.y)
	var is_orig := canvas.theme_loader.is_original()
	var owner_val = a.get("owner", null)
	var is_owned := owner_val != null
	var owner_id: int = int(owner_val) if is_owned else -1
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8)) if is_owned else 0
	var team_col := Color(0.95, 0.85, 0.35)
	if is_owned:
		var col_arr: Array = player_colors.get(owner_id, [235, 195, 50])
		team_col = Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)

	# Ground ring (team color when captured, golden glow when neutral, green ring when selected!)
	canvas.draw_set_transform(world_p + Vector2(0, 1), 0.0, Vector2(1.0, 0.5))
	var ring_r := 18.0
	if is_owned:
		canvas.draw_arc(Vector2.ZERO, ring_r, 0.0, TAU, 20, Color(team_col.r, team_col.g, team_col.b, 0.86), 2.2)
	else:
		var pulse := 0.75 + 0.25 * sin(canvas._anim_time * 4.0)
		canvas.draw_circle(Vector2.ZERO, ring_r * pulse, Color(1.0, 0.86, 0.25, 0.22))
	if canvas.selected_unit_ids.has(aid):
		canvas.draw_arc(Vector2.ZERO, ring_r + 3.8, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.78), 4.2)
		canvas.draw_arc(Vector2.ZERO, ring_r + 3.8, 0.0, TAU, 22, Color(0.22, 0.86, 1.0, 0.98) if canvas.colorblind_mode else Color(0.25, 1.0, 0.4, 0.98), 2.6)
	var art_hl := canvas._entity_highlight_color("artifact", aid)
	if art_hl.a > 0.01:
		canvas.draw_arc(Vector2.ZERO, ring_r + 6.5, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.78), 4.2)
		canvas.draw_arc(Vector2.ZERO, ring_r + 6.5, 0.0, TAU, 22, art_hl, 2.6)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var moving: bool = bool(a.get("moving", false))
	var roll_bob := sin(canvas._anim_time * 12.0 + float(aid)) * 1.4 if moving else 0.0
	var fdir: int = int(a.get("facing_dir", 1))

	if is_orig:
		var asheet := canvas.theme_loader.get_artifact_sheet(is_owned)
		if not asheet.is_empty():
			var mapped := canvas._facing_to_5angle(fdir)
			var row_idx := mapped.x
			var flip_x := float(mapped.y)
			var amod := canvas._encode_pcol_modulate(p_slot, tint, is_owned)
			canvas.draw_set_transform(world_p + Vector2(0.0, roll_bob), 0.0, Vector2(flip_x, 1.0))
			canvas._draw_sheet_frame(asheet, row_idx, 0, amod)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return

	var col_rgb: Array = player_colors.get(owner_id, [235, 195, 50]) if is_owned else [235, 195, 50]
	var entry := canvas.theme_loader.get_sprite_texture(canvas.bridge, 308, col_rgb)
	if not entry.is_empty():
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		canvas.draw_texture_rect(entry["texture"], Rect2(world_p + Vector2(0.0, roll_bob) - pivot, draw_size), false, tint)


func _draw_soaring_birds(min_x: int, max_x: int, min_y: int, max_y: int, is_orig: bool) -> void:
	if canvas.map_width <= 8 or canvas.map_height <= 8:
		return
	var eagle_sheet := canvas.theme_loader.get_eagle_5dir_sheet() if is_orig else {}
	var eagle_fx := canvas.theme_loader.get_fx_strip("eagle") if (is_orig and eagle_sheet.is_empty()) else {}
	for bi in range(4):
		var speed := 0.24 + float(bi) * 0.05
		var angle := canvas._anim_time * speed + float(bi) * 1.57
		var cx := float(canvas.map_width) * (0.25 + 0.18 * float(bi % 3)) + cos(angle) * 14.0
		var cy := float(canvas.map_height) * (0.28 + 0.22 * float((bi + 1) % 3)) + sin(angle * 0.85) * 12.0
		if cx < float(min_x - 2) or cx > float(max_x + 2) or cy < float(min_y - 2) or cy > float(max_y + 2):
			continue
		if canvas._fog_at(int(floor(cx)), int(floor(cy))) == 0:
			continue
		var ground_p := canvas.tile_to_iso_elevated(cx, cy)
		var sky_p := ground_p + Vector2(0.0, -78.0)
		# Compute exact instantaneous isometric screen velocity so the eagle always faces its true flight heading!
		var dcx := -sin(angle) * 14.0 * speed
		var dcy := cos(angle * 0.85) * 12.0 * speed * 0.85
		var vx := (dcx - dcy) * canvas.HALF_W
		var vy := (dcx + dcy) * canvas.HALF_H
		var heading := atan2(vy, vx)
		var dir8 := posmod(int(round(heading / (PI * 0.25))), 8)
		var mapped := canvas._facing_to_5angle(dir8)
		# Soft ground shadow beneath gliding bird
		canvas.draw_set_transform(ground_p, 0.0, Vector2(1.0, 0.5))
		canvas.draw_circle(Vector2.ZERO, 6.5, Color(0.0, 0.0, 0.0, 0.16))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if not eagle_sheet.is_empty():
			var ecnt := maxi(1, int(eagle_sheet.get("frames", 12)))
			var eidx := int(floor(canvas._anim_time * 9.0 + float(bi) * 2.3)) % ecnt
			canvas.draw_set_transform(sky_p, 0.0, Vector2(float(mapped.y), 1.0))
			canvas._draw_sheet_frame(eagle_sheet, mapped.x, eidx, Color(1, 1, 1, 0.94))
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif not eagle_fx.is_empty():
			var ecnt := int(eagle_fx["count"])
			var eidx := int(floor(canvas._anim_time * 9.0 + float(bi) * 2.3)) % maxi(ecnt, 1)
			canvas.draw_set_transform(sky_p, 0.0, Vector2(float(mapped.y), 1.0))
			canvas._draw_fx_frame(eagle_fx, eidx, Vector2.ZERO, Color(1, 1, 1, 0.94))
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			var flap := sin(canvas._anim_time * 8.0 + float(bi) * 1.9) * 4.5
			canvas.draw_set_transform(sky_p, heading + PI * 0.5, Vector2.ONE)
			canvas.draw_polyline(PackedVector2Array([
				Vector2(-9.0, flap),
				Vector2(-2.0, -2.5),
				Vector2(0.0, -5.0),
				Vector2(2.0, -2.5),
				Vector2(9.0, flap),
			]), Color(0.18, 0.14, 0.10, 0.85), 2.0, true)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_building(b: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary, player_civs: Dictionary, fog_tint: Color) -> void:
	var t: Dictionary = b["tile"]
	var fp := float(b.get("footprint", 2))
	var bid: int = int(b["id"])
	var owner_id: int = int(b["owner"])
	var owner_age: int = int(b.get("owner_age", 0))
	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8))
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	# Exact geometric center of fp x fp tiles (each tile (tx,ty) is centered at tile_to_iso(tx,ty))
	var center_off := (fp - 1.0) * 0.5
	var world_p := canvas.tile_to_iso_elevated(float(t["x"]) + center_off, float(t["y"]) + center_off)
	var is_orig := canvas.theme_loader.is_original()

	var rx_d := fp * canvas.HALF_W
	var ry_d := fp * canvas.HALF_H
	var hl_col := canvas._entity_highlight_color("building", bid)
	if bid == canvas.selected_building_id or hl_col.a > 0.01:
		var poly := PackedVector2Array([
			world_p + Vector2(0, -ry_d),
			world_p + Vector2(rx_d, 0),
			world_p + Vector2(0, ry_d),
			world_p + Vector2(-rx_d, 0),
			world_p + Vector2(0, -ry_d),
		])
		canvas.draw_polyline(poly, Color(0.0, 0.0, 0.0, 0.72), 4.2)
		var ring_col := hl_col if hl_col.a > 0.01 else (Color(0.22, 0.86, 1.0, 0.96) if canvas.colorblind_mode else Color(0.25, 1.0, 0.4, 0.96))
		canvas.draw_polyline(poly, ring_col, 2.4)

	var sprite_id := canvas._sprite_enum_to_id(str(b["sprite"]))
	var owner_civ: String = str(player_civs.get(owner_id, "Greek"))
	var bkind := str(b["kind"])
	var entry: Dictionary
	var wall_has_x := false
	var wall_has_y := false
	if bkind == "StoneWall":
		var wx: int = int(t["x"])
		var wy: int = int(t["y"])
		var wx_neg := canvas._wall_tile_set.has(Vector2i(wx - 1, wy))
		var wx_pos := canvas._wall_tile_set.has(Vector2i(wx + 1, wy))
		var wy_neg := canvas._wall_tile_set.has(Vector2i(wx, wy - 1))
		var wy_pos := canvas._wall_tile_set.has(Vector2i(wx, wy + 1))
		wall_has_x = wx_neg or wx_pos
		wall_has_y = wy_neg or wy_pos
		# Authentic AoE 1997: only interior straight segments (neighbors on BOTH opposite sides of one axis)
		# use frames 0/1; corners, junctions, isolated walls, AND free start/end caps use pillar frame 2!
		var wall_variant := 1 if (wx_neg and wx_pos and not wall_has_y) else (0 if (wy_neg and wy_pos and not wall_has_x) else 2)
		var wall_tier := int(b.get("upgrade_tier", -1))
		var wall_age := clampi(wall_tier + 1, 1, 3) if wall_tier >= 0 else clampi(owner_age, 1, 3)
		entry = canvas.theme_loader.get_wall_texture(canvas.bridge, wall_age, col_arr, owner_civ, wall_variant)
	elif bkind == "WatchTower":
		var tower_tier := int(b.get("upgrade_tier", 0))
		entry = canvas.theme_loader.get_tower_texture(canvas.bridge, tower_tier, col_arr, owner_civ)
	else:
		entry = canvas.theme_loader.get_building_texture(canvas.bridge, sprite_id, owner_age, col_arr, owner_civ)
	if entry.is_empty():
		return

	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	var build_pct: int = int(b.get("build_percent", 100))

	if build_pct < 100 and bkind != "Farm":
		# Authentic 4-stage construction site (NO double-drawn squashed/stretching finished building!)
		var stage := clampi(int(build_pct / 25), 0, 3)
		var cstage: Dictionary = canvas.theme_loader.get_construction_stage(bkind, int(fp), stage) if is_orig else {}
		if not cstage.is_empty():
			var cpiv: Vector2 = cstage["pivot"]
			var csz: Vector2 = cstage["draw_size"]
			var cmod := canvas._encode_pcol_modulate(p_slot, fog_tint, is_orig)
			canvas.draw_texture_rect(cstage["texture"], Rect2(world_p - cpiv, csz), false, cmod)
		else:
			# Clean non-original construction site: foundation + staged timber scaffolding
			var fnd := canvas.theme_loader.get_sprite_texture(canvas.bridge, 299, col_arr)
			if not fnd.is_empty():
				var fpiv: Vector2 = fnd["pivot"]
				var fsz: Vector2 = fnd["draw_size"]
				canvas.draw_texture_rect(fnd["texture"], Rect2(world_p - fpiv, fsz), false, fog_tint)
			var scaf_h := (12.0 + float(stage) * 14.0) * maxf(fp * 0.5, 0.8)
			var w_scaf := fp * 14.0
			var wood_col := Color(0.56, 0.39, 0.20, 0.95) * fog_tint
			canvas.draw_line(world_p + Vector2(-w_scaf, 4.0), world_p + Vector2(-w_scaf, -scaf_h), wood_col, 3.0)
			canvas.draw_line(world_p + Vector2(w_scaf, 4.0), world_p + Vector2(w_scaf, -scaf_h), wood_col, 3.0)
			if stage >= 1:
				canvas.draw_line(world_p + Vector2(-w_scaf, -scaf_h * 0.5), world_p + Vector2(w_scaf, -scaf_h * 0.5), wood_col, 2.5)
			if stage >= 2:
				canvas.draw_line(world_p + Vector2(0.0, 8.0), world_p + Vector2(0.0, -scaf_h * 1.05), wood_col, 3.0)
				canvas.draw_line(world_p + Vector2(-w_scaf, -scaf_h), world_p + Vector2(w_scaf, -scaf_h), wood_col, 2.5)
			if stage >= 3:
				canvas.draw_colored_polygon(PackedVector2Array([
					world_p + Vector2(-w_scaf, -scaf_h * 0.95),
					world_p + Vector2(0.0, -scaf_h * 1.25),
					world_p + Vector2(w_scaf, -scaf_h * 0.95),
					world_p + Vector2(0.0, -scaf_h * 0.68),
				]), Color(0.68, 0.52, 0.32, 0.78) * fog_tint)
	else:
		var bmod := canvas._encode_pcol_modulate(p_slot, fog_tint, is_orig)
		canvas.draw_texture_rect(entry["texture"], Rect2(world_p - pivot, draw_size), false, bmod)

	# Authentic 1997 Fire & Smoke flames on damaged buildings!
	var hp := int(b["hp"])
	var max_hp := int(b["max_hp"])
	if build_pct >= 100 and max_hp > 0 and hp < int(max_hp * 0.75):
		var hp_ratio := float(hp) / float(max_hp)
		if is_orig:
			var fire_key := "fire_xl" if hp_ratio < 0.20 else ("fire_large" if hp_ratio < 0.35 else ("fire_med" if hp_ratio < 0.55 else "fire_small"))
			var fire_fx := canvas.theme_loader.get_fx_strip(fire_key)
			if fire_fx.is_empty():
				fire_fx = canvas.theme_loader.get_fx_strip("fire_large")
			var smoke_fx := canvas.theme_loader.get_fx_strip("smoke")
			var flame_offsets: Array[Vector2] = [Vector2(0.0, -pivot.y * 0.35)]
			if hp_ratio < 0.52:
				flame_offsets.append(Vector2(-fp * 9.0, -pivot.y * 0.18))
			if hp_ratio < 0.32:
				flame_offsets.append(Vector2(fp * 9.0, -pivot.y * 0.22))
			if hp_ratio < 0.18:
				flame_offsets.append(Vector2(0.0, -pivot.y * 0.58))
			for fi in range(flame_offsets.size()):
				var fpos := world_p + flame_offsets[fi]
				if not smoke_fx.is_empty():
					var scnt := int(smoke_fx["count"])
					var sidx := int(floor(canvas._anim_time * 7.0 + float(bid * 3 + fi * 5))) % maxi(scnt, 1)
					canvas._draw_fx_frame(smoke_fx, sidx, fpos + Vector2(0.0, -18.0), Color(fog_tint.r, fog_tint.g, fog_tint.b, 0.72))
				if not fire_fx.is_empty():
					var fcnt := int(fire_fx["count"])
					var fidx := int(floor(canvas._anim_time * 13.0 + float(bid * 5 + fi * 7))) % maxi(fcnt, 1)
					canvas._draw_fx_frame(fire_fx, fidx, fpos, fog_tint)
		else:
			var flames := 3 if hp_ratio < 0.25 else (2 if hp_ratio < 0.48 else 1)
			for fi in range(flames):
				var fph := canvas._anim_time * 7.5 + float(bid + fi * 3)
				var fx_off := (-16.0 + float(fi) * 16.0) if flames >= 3 else (-12.0 + float(fi) * 24.0)
				var fpos := world_p + Vector2(fx_off, -pivot.y * 0.42 + sin(fph) * 3.0)
				canvas.draw_circle(fpos + Vector2(sin(fph * 0.6) * 4.5, -16.0 - abs(sin(fph * 0.5)) * 10.0), 9.0, Color(0.16, 0.14, 0.13, 0.46))
				canvas.draw_circle(fpos, 6.8 + sin(fph * 1.4) * 1.8, Color(1.0, 0.40, 0.06, 0.88))
				canvas.draw_circle(fpos + Vector2(0, -3), 3.8, Color(1.0, 0.90, 0.26, 0.94))

	if not is_orig and str(b["kind"]) != "Farm" and str(b["kind"]) != "StoneWall":
		var crest := world_p + Vector2(0, fp * 9.0)
		var diamond := PackedVector2Array([
			crest + Vector2(0, -6),
			crest + Vector2(7, 0),
			crest + Vector2(0, 6),
			crest + Vector2(-7, 0),
		])
		canvas.draw_colored_polygon(diamond, team_col)
		canvas.draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]), Color(0.92, 0.80, 0.45, 0.95), 1.4)

	var bar_pos := world_p + Vector2(-26, -pivot.y + 2)
	if build_pct < 100:
		_draw_bar(bar_pos, 52.0, float(build_pct) / 100.0, Color(0.95, 0.76, 0.18))
	else:
		_draw_hp_bar(bar_pos, 52.0, hp, max_hp)
		var qlen: int = int(b.get("queue_len", 0))
		if qlen > 0:
			var tpct := float(b.get("train_percent", 0)) / 100.0
			_draw_bar(bar_pos + Vector2(0, 5), 52.0, tpct, Color(0.22, 0.72, 1.0))


func _draw_unit(u: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary) -> void:
	var uid: int = int(u["id"])
	var owner_id: int = int(u["owner"])
	var ux: float = float(u["pos_x_milli"]) / 1000.0
	var uy: float = float(u["pos_y_milli"]) / 1000.0
	var up: Vector2 = canvas.interp_unit_pos(uid, Vector2(ux, uy))
	var world_p := canvas.tile_to_iso_elevated(up.x, up.y)

	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8))
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	var anim := str(u.get("anim_state", "Idle"))
	var facing_left: bool = bool(u.get("facing_left", false))
	var facing_dir: int = int(u.get("facing_dir", 1))
	var sprite_id := canvas._sprite_enum_to_id(str(u["sprite"]))
	var is_ship := (sprite_id >= 117 and sprite_id <= 121) or sprite_id == 133
	var is_orig := canvas.theme_loader.is_original()
	var flip_x := -1.0 if facing_left else 1.0

	var phase := canvas._anim_time * 9.0 + float(uid) * 1.37

	var ring_r := canvas._unit_selection_radius(sprite_id)
	var is_selected := canvas._selected_unit_set.has(uid)
	var u_hl := canvas._entity_highlight_color("unit", uid)
	if is_selected or u_hl.a > 0.01 or (not canvas._far_zoom_lod and (is_ship or not is_orig)):
		canvas.draw_set_transform(world_p + Vector2(0, 1), 0.0, Vector2(1.0, 0.5))
		if is_ship and not canvas._far_zoom_lod:
			var wake := ring_r + 3.0 + sin(canvas._anim_time * 4.0 + float(uid)) * 2.5
			canvas.draw_arc(Vector2.ZERO, wake, 0.0, TAU, 20, Color(0.85, 0.95, 1.0, 0.45), 1.8)
		elif not is_orig and not canvas._far_zoom_lod and canvas.video_show_shadows:
			canvas.draw_circle(Vector2.ZERO, ring_r, Color(0, 0, 0, 0.34))
		if not is_orig and not canvas._far_zoom_lod:
			canvas.draw_arc(Vector2.ZERO, ring_r, 0.0, TAU, 18, Color(team_col.r, team_col.g, team_col.b, 0.78), 2.2)
		if is_selected:
			var sel_r := ring_r + 2.5
			canvas.draw_arc(Vector2.ZERO, sel_r, 0.0, TAU, 26, Color(0.0, 0.0, 0.0, 0.78), 4.4)
			canvas.draw_arc(Vector2.ZERO, sel_r, 0.0, TAU, 26, Color(0.22, 0.86, 1.0, 0.98) if canvas.colorblind_mode else Color(0.25, 1.0, 0.4, 0.98), 2.6)
		if u_hl.a > 0.01:
			var h_r := ring_r + (5.5 if is_selected else 2.5)
			canvas.draw_arc(Vector2.ZERO, h_r, 0.0, TAU, 26, Color(0.0, 0.0, 0.0, 0.78), 4.4)
			canvas.draw_arc(Vector2.ZERO, h_r, 0.0, TAU, 26, u_hl, 2.8)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if anim == "Heal":
		canvas.draw_circle(world_p + Vector2(0, -24), 18.0 + sin(phase) * 4.0, Color(0.2, 0.95, 0.45, 0.25))
	elif anim == "Convert":
		canvas.draw_circle(world_p + Vector2(0, -24), 20.0 + sin(phase) * 5.0, Color(1.0, 0.85, 0.2, 0.32))

	var carry_amt := int(u.get("carry_amount", 0))
	var carrying_raw = u.get("carrying", null)
	var carrying_kind := str(carrying_raw) if carrying_raw != null else ""
	var is_carrying_visual := carry_amt > 0 and not carrying_kind.is_empty() and carrying_kind != "null" and anim != "Gather" and anim != "Build" and anim != "Attack"

	var sheet: Dictionary = {}
	if sprite_id == 100:
		var vrole := str(u.get("villager_role", "Default"))
		if is_carrying_visual and is_orig:
			sheet = canvas.theme_loader.get_villager_carry_sheet(carrying_kind, vrole)
		else:
			sheet = canvas.theme_loader.get_villager_sheet(vrole)
	else:
		sheet = canvas.theme_loader.get_unit_sheet(sprite_id, int(u.get("upgrade_tier", 0)))

	var hp_bar_y := 46.0
	if not sheet.is_empty():
		var state_idx := 0
		var fps := 2.4
		match anim:
			"Walk":
				state_idx = 1
				fps = 8.0
			"Attack", "Gather", "Build", "Heal", "Convert":
				state_idx = 2
				fps = 7.5
			_:
				state_idx = 0
				fps = 2.2
		var angles: int = int(sheet.get("angles", 1))
		var col_idx := -1
		# Sync Attack animations strictly to the unit's attack cooldown (1 throw/swing per shot,
		# then return cleanly to Idle pose during reload — fixes catapult/ballista/archer multi-fire loops!).
		var atk_cd_ms := int(u.get("attack_cooldown_ms", 0))
		if anim == "Attack" and atk_cd_ms > 0:
			var atk_elapsed := int(u.get("attack_elapsed_ms", 0))
			if not sheet["state_frames"].is_empty():
				var atk_count := int(sheet["state_frames"][2])
				var atk_dur := maxi(1, int(sheet["frame_ms"][2]))
				var clip_ms := atk_count * atk_dur
				if atk_elapsed >= clip_ms and atk_cd_ms > clip_ms:
					state_idx = 0
					col_idx = 0
				elif atk_cd_ms < clip_ms:
					col_idx = clampi(int((atk_elapsed * atk_count) / maxi(1, atk_cd_ms)), 0, atk_count - 1)
				else:
					col_idx = clampi(int(atk_elapsed / atk_dur), 0, atk_count - 1)
			else:
				var atk_cols := maxi(1, int(sheet["cols"]))
				var clip_ms := mini(atk_cd_ms, 800)
				if atk_elapsed >= clip_ms and atk_cd_ms > clip_ms:
					state_idx = 0
					col_idx = 0
				else:
					col_idx = clampi(int((atk_elapsed * atk_cols) / maxi(1, clip_ms)), 0, atk_cols - 1)
		var row_idx := state_idx
		if angles == 5:
			var mapped := canvas._facing_to_5angle(facing_dir)
			row_idx = state_idx * 5 + mapped.x
			flip_x = float(mapped.y)
		else:
			flip_x = -1.0 if facing_left else 1.0
		if col_idx < 0:
			if sprite_id == 100 and is_carrying_visual and anim != "Walk":
				# Carry SLPs (c_wood, c_gold, c_stone, c_meat, c_berry, c_fish) only contain walking frames:
				# freeze cleanly on frame 0 whenever the worker is standing still!
				col_idx = 0
			else:
				var spd_ratio := float(u.get("walk_speed_ratio_milli", 1000)) / 1000.0
				col_idx = _clip_frame(sheet, state_idx, uid, fps, spd_ratio, anim)
		var pivot: Vector2 = sheet["pivot"]
		hp_bar_y = pivot.y
		var umod := canvas._encode_pcol_modulate(p_slot, Color.WHITE, is_orig)
		canvas.draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
		canvas._draw_sheet_frame(sheet, row_idx, col_idx, umod)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var bob_y := 0.0
		var tilt := 0.0
		var lunge_x := 0.0
		if is_ship:
			bob_y = sin(canvas._anim_time * 3.2 + float(uid)) * 2.5
			tilt = sin(canvas._anim_time * 2.1 + float(uid)) * 0.04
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

		var entry := canvas.theme_loader.get_sprite_texture(canvas.bridge, sprite_id, col_arr)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			hp_bar_y = pivot.y
			canvas.draw_set_transform(world_p + Vector2(lunge_x, bob_y), tilt, Vector2(flip_x, 1.0))
			canvas.draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color.WHITE)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Visual carried-resource bundle for non-original themes (Original 1997 uses authentic SLP carry sheets!)
	if sprite_id == 100 and is_carrying_visual and not is_orig:
		var bundle_col := Color(0.85, 0.35, 0.25)
		match carrying_kind:
			"Wood": bundle_col = Color(0.55, 0.34, 0.16)
			"Gold": bundle_col = Color(0.98, 0.84, 0.14)
			"Stone": bundle_col = Color(0.72, 0.74, 0.78)
		var bpos := world_p + Vector2(7.0 * flip_x, -16.0)
		canvas.draw_circle(bpos, 4.5, Color(0.08, 0.06, 0.04, 0.85))
		canvas.draw_circle(bpos, 3.4, bundle_col)

	if not canvas.theme_loader.is_original():
		if anim == "Attack" and sin(phase * 1.6) > 0.72:
			canvas.draw_circle(world_p + Vector2(14.0 * flip_x, -26.0), 4.5, Color(1.0, 0.85, 0.3, 0.85))
		elif (anim == "Gather" or anim == "Build") and sin(phase * 1.4) > 0.78:
			canvas.draw_circle(world_p + Vector2(11.0 * flip_x, -20.0), 3.0, Color(0.95, 0.82, 0.52, 0.85))

	var passengers := int(u.get("passengers", 0))
	if passengers > 0:
		for pi in range(passengers):
			canvas.draw_circle(world_p + Vector2(-12.0 + float(pi) * 6.0, -hp_bar_y - 10.0), 2.5, Color(0.25, 0.95, 1.0, 0.95))

	_draw_hp_bar(world_p + Vector2(-14, -hp_bar_y - 4), 28.0, int(u["hp"]), int(u["max_hp"]))


func _draw_hp_bar(pos: Vector2, width: float, hp: int, max_hp: int) -> void:
	if max_hp <= 0 or hp >= max_hp:
		return
	var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var col := (Color(0.14, 0.66, 1.0) if ratio > 0.45 else Color(0.98, 0.48, 0.08)) if canvas.colorblind_mode else (Color(0.2, 0.92, 0.28) if ratio > 0.45 else Color(0.95, 0.25, 0.2))
	_draw_bar(pos, width, ratio, col)


func _draw_bar(pos: Vector2, width: float, ratio: float, fill_col: Color) -> void:
	canvas.draw_rect(Rect2(pos, Vector2(width, 4.0)), Color(0.08, 0.08, 0.08, 0.85), true)
	canvas.draw_rect(Rect2(pos, Vector2(width * clampf(ratio, 0.0, 1.0), 4.0)), fill_col, true)


func draw_entities(min_x: int, max_x: int, min_y: int, max_y: int, vis_rect_ent: Rect2, visible_chunks: Array[Vector2i], is_orig: bool, player_colors: Dictionary, player_color_slots: Dictionary, player_civs: Dictionary) -> void:
	var dim_tint := Color(0.52, 0.56, 0.66, 1.0)

	# 2. Flat walkable Farms, spatially-cached Tree Stumps & fallen Corpses beneath living units
	for b in canvas.snapshot.get("buildings", []):
		if str(b["kind"]) != "Farm":
			continue
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 3 or tx > max_x + 3 or ty < min_y - 3 or ty > max_y + 3:
			continue
		if not vis_rect_ent.has_point(canvas.tile_to_iso(float(tx + 1), float(ty + 1))):
			continue
		var fog_val := maxi(canvas._fog_at(tx + 1, ty + 1), 1)
		var fog_tint := Color.WHITE if fog_val == 2 else dim_tint
		_draw_building(b, player_colors, player_color_slots, player_civs, fog_tint)
		canvas.perf_entities_drawn += 1

	for ckey in visible_chunks:
		if is_orig:
			var g_decors: Array = canvas._decor_ground_by_chunk.get(ckey, [])
			for gd in g_decors:
				var dwp: Vector2 = gd["world_p"]
				if not vis_rect_ent.has_point(dwp):
					continue
				var dfog := canvas._fog_at(int(gd["tx"]), int(gd["ty"]))
				if dfog == 0:
					continue
				canvas.draw_texture_rect(gd["tex"], gd["rect"], false, Color.WHITE if dfog == 2 else dim_tint)
				canvas.perf_entities_drawn += 1
		var stumps: Array = canvas._stumps_by_chunk.get(ckey, [])
		for st in stumps:
			var wp: Vector2 = st["world_p"]
			if not vis_rect_ent.has_point(wp):
				continue
			var fog_val := canvas._fog_at(int(st["tx"]), int(st["ty"]))
			if fog_val == 0:
				continue
			canvas.draw_texture_rect(st["tex"], st["rect"], false, Color.WHITE if fog_val == 2 else dim_tint)
			canvas.perf_entities_drawn += 1

	for c in canvas.snapshot.get("corpses", []):
		var cx: float = float(c["pos_x_milli"]) / 1000.0
		var cy: float = float(c["pos_y_milli"]) / 1000.0
		if cx < min_x - 2 or cx > max_x + 2 or cy < min_y - 2 or cy > max_y + 2:
			continue
		if not vis_rect_ent.has_point(canvas.tile_to_iso(cx, cy)):
			continue
		_draw_corpse(c, player_colors, player_color_slots)
		canvas.perf_entities_drawn += 1

	# 2b. Walkable Building Rubble debris (`Rubble_1x1/2x2/3x3`) rendered flat on terrain
	for rb in canvas.snapshot.get("rubble", []):
		var rt: Dictionary = rb["tile"]
		var fp := int(rb.get("footprint", 2))
		var rx := float(rt["x"]) + float(fp - 1) * 0.5
		var ry := float(rt["y"]) + float(fp - 1) * 0.5
		if rx < min_x - 3 or rx > max_x + 3 or ry < min_y - 3 or ry > max_y + 3:
			continue
		var rp := canvas.tile_to_iso_elevated(rx, ry)
		if not vis_rect_ent.has_point(rp):
			continue
		var rstem := "rubble_1x1" if fp <= 1 else ("rubble_3x3" if fp >= 3 else "rubble_2x2")
		var rdict := canvas.theme_loader.get_named_original_sprite(rstem, 312)
		if not rdict.is_empty() and rdict.get("texture") != null:
			var rtex: Texture2D = rdict["texture"]
			var rhx := float(rdict.get("anchor_x", float(rtex.get_width()) * 0.5))
			var rhy := float(rdict.get("anchor_y", float(rtex.get_height()) * 0.65))
			canvas.draw_texture(rtex, rp - Vector2(rhx, rhy), Color(0.90, 0.88, 0.84, 0.92))
		else:
			canvas.draw_circle(rp, float(fp) * 9.0, Color(0.38, 0.34, 0.28, 0.72))

	# 3. Frustum-culled O(N) Depth-Bucket Sorted draw queue (ZERO sort_custom GDScript lambda calls!)
	var min_depth_b := (min_x + min_y - 8) * 2
	var max_depth_b := (max_x + max_y + 12) * 2
	var num_buckets := maxi(max_depth_b - min_depth_b + 1, 1)
	var depth_buckets: Array = []
	depth_buckets.resize(num_buckets)
	var queued_count := 0

	# Static trees/gold/stone/berries from spatial chunk cache (0 full-map scans, 0 sprite lookups!)
	for ckey in visible_chunks:
		var sres: Array = canvas._static_res_by_chunk.get(ckey, [])
		for sr in sres:
			var wp: Vector2 = sr["world_p"]
			if not vis_rect_ent.has_point(wp):
				continue
			var fog_val := canvas._fog_at(int(sr["tx"]), int(sr["ty"]))
			if fog_val == 0:
				continue
			var bi := clampi(int(float(sr["depth"]) * 2.0) - min_depth_b, 0, num_buckets - 1)
			var entry_item := {"kind": 0, "fog": fog_val, "data": sr}
			if depth_buckets[bi] == null:
				depth_buckets[bi] = [entry_item]
			else:
				(depth_buckets[bi] as Array).append(entry_item)
			queued_count += 1
		if is_orig:
			var t_decors: Array = canvas._decor_tall_by_chunk.get(ckey, [])
			for td in t_decors:
				var twp: Vector2 = td["world_p"]
				if not vis_rect_ent.has_point(twp):
					continue
				var tfog := canvas._fog_at(int(td["tx"]), int(td["ty"]))
				if tfog == 0:
					continue
				var tbi := clampi(int(float(td["depth"]) * 2.0) - min_depth_b, 0, num_buckets - 1)
				var t_entry := {"kind": 7, "fog": tfog, "data": td}
				if depth_buckets[tbi] == null:
					depth_buckets[tbi] = [t_entry]
				else:
					(depth_buckets[tbi] as Array).append(t_entry)
				queued_count += 1

	# Dynamic resources (animated wildlife, whales, bobbing fish)
	for r in canvas._dynamic_resources:
		var rx: float = float(r.get("pos_x_milli", int(r["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ry: float = float(r.get("pos_y_milli", int(r["tile"]["y"]) * 1000 + 500)) / 1000.0
		if bool(r.get("is_huntable", false)):
			var ip_r: Vector2 = canvas.interp_wildlife_pos(int(r["id"]), Vector2(rx, ry))
			rx = ip_r.x
			ry = ip_r.y
		if rx < min_x - 2 or rx > max_x + 2 or ry < min_y - 2 or ry > max_y + 2:
			continue
		if not vis_rect_ent.has_point(canvas.tile_to_iso(rx, ry)):
			continue
		var fog_val := canvas._fog_at(int(floor(rx)), int(floor(ry)))
		if fog_val == 0:
			continue
		var bi := clampi(int((rx + ry) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 1, "fog": fog_val, "data": r}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for cl in canvas.snapshot.get("cliffs", []):
		var clx: int = int(cl["x"])
		var cly: int = int(cl["y"])
		if clx < min_x - 2 or clx > max_x + 2 or cly < min_y - 2 or cly > max_y + 2:
			continue
		if not vis_rect_ent.has_point(canvas.tile_to_iso(float(clx) + 0.5, float(cly) + 0.5)):
			continue
		var cfog := canvas._fog_at(clx, cly)
		if cfog == 0:
			continue
		var bi := clampi(int((float(clx + cly) + 0.4) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 2, "fog": cfog, "data": cl}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for a in canvas.snapshot.get("artifacts", []):
		var ax: float = float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay: float = float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		var ip_a: Vector2 = canvas.interp_artifact_pos(int(a["id"]), Vector2(ax, ay))
		ax = ip_a.x
		ay = ip_a.y
		if ax < min_x - 2 or ax > max_x + 2 or ay < min_y - 2 or ay > max_y + 2:
			continue
		if not vis_rect_ent.has_point(canvas.tile_to_iso(ax, ay)):
			continue
		var afog := canvas._fog_at(int(floor(ax)), int(floor(ay)))
		if afog == 0:
			continue
		var bi := clampi(int((ax + ay) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 3, "fog": afog, "data": a}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for rn in canvas.snapshot.get("ruins", []):
		var rt: Dictionary = rn["tile"]
		var rx := float(rt["x"]) + 0.5
		var ry := float(rt["y"]) + 0.5
		if rx < min_x - 2 or rx > max_x + 2 or ry < min_y - 2 or ry > max_y + 2:
			continue
		if not vis_rect_ent.has_point(canvas.tile_to_iso(rx, ry)):
			continue
		var rnfog := canvas._fog_at(int(rt["x"]), int(rt["y"]))
		if rnfog == 0:
			continue
		var bi := clampi(int((rx + ry) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 4, "fog": rnfog, "data": rn}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for b in canvas.snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm":
			continue
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 4 or tx > max_x + 4 or ty < min_y - 4 or ty > max_y + 4:
			continue
		var fp := int(b.get("footprint", 2))
		var center_off := float(fp - 1) * 0.5
		if not vis_rect_ent.has_point(canvas.tile_to_iso(float(tx) + center_off, float(ty) + center_off)):
			continue
		var fog_val := canvas._fog_at(tx + fp / 2, ty + fp / 2)
		var bi := clampi(int((float(tx + ty) + float(fp - 1)) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 5, "fog": maxi(fog_val, 1), "data": b}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for u in canvas.snapshot.get("units", []):
		var uid_q: int = int(u["id"])
		var raw_u := Vector2(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		var ip_u: Vector2 = canvas.interp_unit_pos(uid_q, raw_u)
		var ux: float = ip_u.x
		var uy: float = ip_u.y
		if ux < min_x - 2 or ux > max_x + 2 or uy < min_y - 2 or uy > max_y + 2:
			continue
		if not vis_rect_ent.has_point(canvas.tile_to_iso(ux, uy)):
			continue
		var bi := clampi(int((ux + uy) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 6, "fog": 2, "data": u}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	canvas.perf_entities_drawn += queued_count

	for bucket in depth_buckets:
		if bucket == null:
			continue
		for item in (bucket as Array):
			var fog_val: int = int(item["fog"])
			var fog_tint := Color.WHITE if fog_val == 2 else dim_tint
			match int(item["kind"]):
				0:
					# Ultra-fast pre-resolved static resource draw (1 single draw_texture_rect call!)
					var sr: Dictionary = item["data"]
					var sr_wp: Vector2 = sr["world_p"]
					var sr_hl := canvas._entity_highlight_color("resource", int(sr.get("id", -1)))
					if sr_hl.a > 0.01:
						canvas.draw_set_transform(sr_wp + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
						canvas.draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 20, Color(0.0, 0.0, 0.0, 0.72), 4.0)
						canvas.draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 20, sr_hl, 2.4)
						canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
					if not is_orig and not canvas._far_zoom_lod and canvas.video_show_shadows:
						canvas.draw_set_transform(sr_wp + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
						canvas.draw_circle(Vector2.ZERO, float(sr["shadow_r"]), Color(0, 0, 0, 0.24 * fog_tint.r))
						canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
					canvas.draw_texture_rect(sr["tex"], sr["rect"], false, fog_tint)
				1:
					_draw_resource(item["data"], fog_tint)
				2:
					canvas.terrain._draw_cliff(item["data"], fog_tint)
				3:
					_draw_artifact(item["data"], player_colors, player_color_slots, fog_tint)
				4:
					_draw_ruin(item["data"], player_colors, player_color_slots, fog_tint)
				5:
					_draw_building(item["data"], player_colors, player_color_slots, player_civs, fog_tint)
				6:
					_draw_unit(item["data"], player_colors, player_color_slots)
				7:
					var td_item: Dictionary = item["data"]
					canvas.draw_texture_rect(td_item["tex"], td_item["rect"], false, fog_tint)

	# 3b. Soaring atmospheric Eagles / Birds gliding smoothly across explored sky!
	if canvas.video_soaring_birds:
		_draw_soaring_birds(min_x, max_x, min_y, max_y, is_orig)
