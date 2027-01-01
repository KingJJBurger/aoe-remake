extends RefCounted

const RendererStateScript := preload("res://scripts/renderer/renderer_state.gd")

var canvas: RendererStateScript


func _init(renderer: RendererStateScript) -> void:
	canvas = renderer


## Exact Genie Engine 12-frame flat BORDER.DRS selector (`0..11`).
## Maps 4 cardinal edges (`NW=(tx-1,ty)`, `NE=(tx,ty-1)`, `SE=(tx+1,ty)`, `SW=(tx,ty+1)`)
## and 4 outer diagonal corners (`N, E, S, W`) to the exact verified SLP frame index.
func _pick_border_frame(tx: int, ty: int, match_set: Array[int]) -> int:
	var nw := match_set.has(canvas.tile_type_at(tx - 1, ty))
	var ne := match_set.has(canvas.tile_type_at(tx, ty - 1))
	var se := match_set.has(canvas.tile_type_at(tx + 1, ty))
	var sw := match_set.has(canvas.tile_type_at(tx, ty + 1))

	if ne and se: return 4
	if se and sw: return 5
	if nw and ne: return 6
	if nw and sw: return 7
	if se: return 8
	if nw: return 9
	if ne: return 10
	if sw: return 11

	# Outer diagonal tips (when no cardinal edge borders `other`)
	if match_set.has(canvas.tile_type_at(tx + 1, ty - 1)): return 0  # East tip
	if match_set.has(canvas.tile_type_at(tx + 1, ty + 1)): return 1  # South tip
	if match_set.has(canvas.tile_type_at(tx - 1, ty - 1)): return 2  # North tip
	if match_set.has(canvas.tile_type_at(tx - 1, ty + 1)): return 3  # West tip
	return -1


## Exact verified BORDER.DRS 20000 selector for Sand/Beach (`tid == 2`) bordering Water (`tid in [3, 6]`).
## Drawn on the Beach/Sand tile so navigable Water tiles stay 100% pure blue water (ships never overlap sand!).
## Returns `-2` when 3+ or opposite cardinal edges face water (handled by `_blit_multi_shore_tile`).
func _pick_beach_water_frame(tx: int, ty: int, water_set: Array[int]) -> int:
	var nw := water_set.has(canvas.tile_type_at(tx - 1, ty))
	var ne := water_set.has(canvas.tile_type_at(tx, ty - 1))
	var se := water_set.has(canvas.tile_type_at(tx + 1, ty))
	var sw := water_set.has(canvas.tile_type_at(tx, ty + 1))
	var cnt := int(nw) + int(ne) + int(se) + int(sw)

	if cnt >= 3 or (nw and se) or (ne and sw):
		return -2
	if cnt == 2:
		if nw and sw: return 0  # Water NW+SW, rounded Sand cape East
		if nw and ne: return 1  # Water NW+NE, rounded Sand cape South
		if se and sw: return 2  # Water SE+SW, rounded Sand cape North
		if ne and se: return 3  # Water NE+SE, rounded Sand cape West
	if cnt == 1:
		if nw: return 8   # Straight coast: Water NW, Sand SE
		if se: return 9   # Straight coast: Water SE, Sand NW
		if sw: return 10  # Straight coast: Water SW, Sand NE
		if ne: return 11  # Straight coast: Water NE, Sand SW

	# Concave inner bay corners (zero cardinal water edges, single diagonal water neighbor)
	if water_set.has(canvas.tile_type_at(tx - 1, ty + 1)): return 4  # West bay corner
	if water_set.has(canvas.tile_type_at(tx - 1, ty - 1)): return 5  # North bay corner
	if water_set.has(canvas.tile_type_at(tx + 1, ty + 1)): return 6  # South bay corner
	if water_set.has(canvas.tile_type_at(tx + 1, ty - 1)): return 7  # East bay corner
	return -1


## Exact verified BORDER.DRS 20004 selector for Sand (`tid == 2`) bordering Shallows (`tid == 5`).
## Unlike 20000, 20004 frames 4..7 are adjacent 2-edge corners and 8..11 are 1-edge straights.
## Returns `-2` when 3+ or opposite cardinal edges face shallows (handled by `_blit_multi_shore_tile`).
func _pick_shallows_sand_frame(tx: int, ty: int, match_set: Array[int]) -> int:
	var nw := match_set.has(canvas.tile_type_at(tx - 1, ty))
	var ne := match_set.has(canvas.tile_type_at(tx, ty - 1))
	var se := match_set.has(canvas.tile_type_at(tx + 1, ty))
	var sw := match_set.has(canvas.tile_type_at(tx, ty + 1))
	var cnt := int(nw) + int(ne) + int(se) + int(sw)

	if cnt >= 3 or (nw and se) or (ne and sw):
		return -2
	if ne and se: return 4
	if se and sw: return 5
	if nw and ne: return 6
	if nw and sw: return 7
	if nw: return 8
	if se: return 9
	if sw: return 10
	if ne: return 11
	return -1


## Composites water/surf edges cleanly onto a base Sand tile when 3+ or opposite edges border Water/Shallows
## (e.g. 1-tile sandbars, narrow peninsulas, or tiny islands) so shorelines never break into cutoff half-moons.
func _blit_multi_shore_tile(
	img: Image,
	water_anim_img: Image,
	dst_pos: Vector2i,
	base_sand_img: Image,
	base_sand_r: Rect2i,
	brd_atlas: Dictionary,
	brd_anim: Dictionary,
	edge_flags: Array[bool],
	tag_shallow: bool,
) -> bool:
	if base_sand_img != null:
		img.blend_rect(base_sand_img, base_sand_r, dst_pos)
	if brd_atlas.is_empty():
		return false
	var bimg: Image = brd_atlas["image"]
	var bcols: int = int(brd_atlas["cols"])
	var bcw: int = int(brd_atlas["cell_w"])
	var bch: int = int(brd_atlas["cell_h"])
	var has_anim := not brd_anim.is_empty()
	var aimg: Image = brd_anim.get("image", null) if has_anim else null
	var acols: int = int(brd_anim.get("cols", 6)) if has_anim else 6
	var acw: int = int(brd_anim.get("cell_w", 65)) if has_anim else 65
	var ach: int = int(brd_anim.get("cell_h", 49)) if has_anim else 49
	var iw := img.get_width()
	var ih := img.get_height()
	var wrote_anim := false
	# Cardinal straight-shore frame indices in both BORDER 20000 and 20004: [NW=8, NE=11, SE=9, SW=10]
	var edge_frames: Array[int] = [8, 11, 9, 10]
	for ei in range(4):
		if not edge_flags[ei]:
			continue
		var fi := edge_frames[ei]
		var sx0 := (fi % bcols) * bcw
		var sy0 := (fi / bcols) * bch
		var ax0 := (fi % acols) * acw
		var ay0 := (fi / acols) * ach
		var py0 := maxi(0, dst_pos.y)
		var py1 := mini(ih, dst_pos.y + 33)
		var px0 := maxi(0, dst_pos.x)
		var px1 := mini(iw, dst_pos.x + 65)
		for py in range(py0, py1):
			var ly := py - dst_pos.y
			for px in range(px0, px1):
				var lx := px - dst_pos.x
				var sc := bimg.get_pixel(sx0 + lx, sy0 + ly)
				if sc.a < 0.5:
					continue
				# Copy water + surf + foam pixels while skipping warm dry-sand half of the straight tile
				if sc.r > sc.b + 0.14 and sc.r > 0.52:
					continue
				img.set_pixel(px, py, sc)
				if water_anim_img != null and aimg != null and fi < int(brd_anim["count"]):
					var ac := aimg.get_pixel(ax0 + lx, ay0 + ly)
					if ac.a > 0.5:
						if tag_shallow and ac.b > 0.5:
							water_anim_img.set_pixel(px, py, Color(ac.r, 1.0, ac.b, 1.0))
						else:
							water_anim_img.set_pixel(px, py, ac)
						wrote_anim = true
	return wrote_anim


## Rasterizes a single textured triangle with UV coordinates inside a 65x33 isometric tile diamond.
func _raster_textured_tri(
	img: Image,
	p0: Vector2, uv0: Vector2,
	p1: Vector2, uv1: Vector2,
	p2: Vector2, uv2: Vector2,
	src_img: Image,
	src_r: Rect2i,
	shade: float,
) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	var min_x := maxi(0, int(floor(minf(p0.x, minf(p1.x, p2.x)))))
	var max_x := mini(iw - 1, int(ceil(maxf(p0.x, maxf(p1.x, p2.x)))))
	var min_y := maxi(0, int(floor(minf(p0.y, minf(p1.y, p2.y)))))
	var max_y := mini(ih - 1, int(ceil(maxf(p0.y, maxf(p1.y, p2.y)))))
	var denom := (p1.y - p2.y) * (p0.x - p2.x) + (p2.x - p1.x) * (p0.y - p2.y)
	if absf(denom) < 0.001:
		return
	var inv_d := 1.0 / denom
	var sw := src_r.size.x - 1
	var sh := src_r.size.y - 1
	var fb_col := src_img.get_pixel(src_r.position.x + (sw >> 1), src_r.position.y + (sh >> 1))
	for py in range(min_y, max_y + 1):
		var fy := float(py) + 0.5
		for px in range(min_x, max_x + 1):
			var fx := float(px) + 0.5
			var w0 := ((p1.y - p2.y) * (fx - p2.x) + (p2.x - p1.x) * (fy - p2.y)) * inv_d
			if w0 < -0.02:
				continue
			var w1 := ((p2.y - p0.y) * (fx - p2.x) + (p0.x - p2.x) * (fy - p2.y)) * inv_d
			if w1 < -0.02:
				continue
			var w2 := 1.0 - w0 - w1
			if w2 < -0.02:
				continue
			var u := clampf(w0 * uv0.x + w1 * uv1.x + w2 * uv2.x, 0.0, 1.0)
			var v := clampf(w0 * uv0.y + w1 * uv1.y + w2 * uv2.y, 0.0, 1.0)
			var sx := src_r.position.x + clampi(int(round(32.0 + (u - v) * 31.0)), 0, sw)
			var sy := src_r.position.y + clampi(int(round((u + v) * 15.5)), 0, sh)
			var c := src_img.get_pixel(sx, sy)
			if c.a < 0.5:
				c = fb_col
			img.set_pixel(px, py, Color(
				clampf(c.r * shade, 0.0, 1.0),
				clampf(c.g * shade, 0.0, 1.0),
				clampf(c.b * shade, 0.0, 1.0),
				1.0
			))


## Computes directional 1997 AoE 1 hill facet lighting from per-triangle (dh/du, dh/dv) gradients.
func _slope_facet_shade(dh_du: float, dh_dv: float) -> float:
	# Isometric screen-right = +u - v, screen-down = +u + v; sunlight from NW illuminates SE-rising slopes
	var dh_dx := dh_du - dh_dv
	var dh_dy := dh_du + dh_dv
	return clampf(1.0 + dh_dx * 0.22 + dh_dy * 0.16, 0.62, 1.28)


## Rasterizes a 17-slope Genie Engine tile quad (N, E, S, W) along its exact crease diagonal
## with distinct per-triangle sunlight shading (authentic 1997 sculpted hill transitions!).
func _blit_sloped_quad_into_image(
	img: Image,
	pN: Vector2, pE: Vector2, pS: Vector2, pW: Vector2,
	hN: float, hE: float, hS: float, hW: float,
	src_img: Image,
	src_r: Rect2i,
) -> void:
	if absf(hN - hS) > absf(hW - hE):
		# Crease along W-E diagonal (u + v = 1): Forms 1, 2, 11, 12, 13, 14
		var shade_nw := _slope_facet_shade(hE - hN, hW - hN)
		var shade_se := _slope_facet_shade(hS - hW, hS - hE)
		_raster_textured_tri(img, pN, Vector2(0.0, 0.0), pE, Vector2(1.0, 0.0), pW, Vector2(0.0, 1.0), src_img, src_r, shade_nw)
		_raster_textured_tri(img, pW, Vector2(0.0, 1.0), pE, Vector2(1.0, 0.0), pS, Vector2(1.0, 1.0), src_img, src_r, shade_se)
	else:
		# Crease along N-S diagonal (u = v): Forms 3, 4, 9, 10, 15, 16 & planar ramps 5..8
		var shade_ne := _slope_facet_shade(hE - hN, hS - hE)
		var shade_sw := _slope_facet_shade(hS - hW, hW - hN)
		_raster_textured_tri(img, pN, Vector2(0.0, 0.0), pE, Vector2(1.0, 0.0), pS, Vector2(1.0, 1.0), src_img, src_r, shade_ne)
		_raster_textured_tri(img, pN, Vector2(0.0, 0.0), pS, Vector2(1.0, 1.0), pW, Vector2(0.0, 1.0), src_img, src_r, shade_sw)


func _bake_terrain_chunk(cx: int, cy: int) -> Dictionary:
	var b := canvas._chunk_bounds(cx, cy)
	var x0: int = b["x0"]
	var y0: int = b["y0"]
	var cw: int = b["cw"]
	var ch: int = b["ch"]
	var origin: Vector2i = b["origin"]
	var img := Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var is_orig := canvas.theme_loader.is_original()
	var ter_atlases: Dictionary = {}
	var ter_anim_atlases: Dictionary = {}
	var brd_water_sand: Dictionary = {}
	var brd_shallows_sand: Dictionary = {}
	var brd_water_sand_anim: Dictionary = {}
	var brd_shallows_sand_anim: Dictionary = {}
	var brd_grass_sand: Dictionary = {}
	var brd_grass_dirt: Dictionary = {}
	var brd_sand_overlay: Dictionary = {}
	var brd_deep_water: Dictionary = {}
	var brd_deep_water_anim: Dictionary = {}
	if is_orig:
		for tid in canvas.TERRAIN_ATLAS_KEYS:
			ter_atlases[tid] = canvas.theme_loader.get_terrain_atlas(canvas.TERRAIN_ATLAS_KEYS[tid])
		ter_anim_atlases[3] = canvas.theme_loader.get_terrain_anim_atlas("water")
		ter_anim_atlases[5] = canvas.theme_loader.get_terrain_anim_atlas("shallows")
		ter_anim_atlases[6] = canvas.theme_loader.get_terrain_anim_atlas("deep_water")
		brd_water_sand = canvas.theme_loader.get_border_atlas("water_sand")
		brd_shallows_sand = canvas.theme_loader.get_border_atlas("shallows_sand")
		brd_water_sand_anim = canvas.theme_loader.get_border_anim_atlas("water_sand")
		brd_shallows_sand_anim = canvas.theme_loader.get_border_anim_atlas("shallows_sand")
		brd_grass_sand = canvas.theme_loader.get_border_atlas("grass_sand")
		brd_grass_dirt = canvas.theme_loader.get_border_atlas("grass_dirt")
		brd_sand_overlay = canvas.theme_loader.get_border_atlas("sand_overlay")
		brd_deep_water = canvas.theme_loader.get_border_atlas("deep_water")
		brd_deep_water_anim = canvas.theme_loader.get_border_anim_atlas("deep_water")

	var water_anim_img: Image = null
	var has_water_anim := false
	var shallows_ov: Dictionary = canvas.theme_loader.get_shallows_overlay() if is_orig else {}
	var shallows_tiles: Array[Vector4i] = []  # (tx, ty, center_x, center_y)
	var land_tids: Array[int] = [0, 1, 2, 4]
	var grass_tids: Array[int] = [0, 4]
	var water_tids: Array[int] = [3, 6]
	var shallows_tids: Array[int] = [5]

	# Paint back-to-front along isometric diagonal (lx + ly) so hills naturally overlap behind!
	for diag in range(cw + ch - 1):
		var lx_start := maxi(0, diag - (ch - 1))
		var lx_end := mini(cw - 1, diag)
		for lx in range(lx_start, lx_end + 1):
			var ly := diag - lx
			var tx := x0 + lx
			var ty := y0 + ly
			var tid := canvas.tile_type_at(tx, ty)
			var is_water := (tid == 3 or tid == 5 or tid == 6)
			var hN := 0.0 if is_water else canvas.corner_elev(tx, ty)
			var hE := 0.0 if is_water else canvas.corner_elev(tx + 1, ty)
			var hS := 0.0 if is_water else canvas.corner_elev(tx + 1, ty + 1)
			var hW := 0.0 if is_water else canvas.corner_elev(tx, ty + 1)
			var has_slope := absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01
			var is_sloped := has_slope and not canvas.video_fast_slopes

			var center_x := (tx - ty) * int(canvas.HALF_W) - origin.x
			var base_y := (tx + ty) * int(canvas.HALF_H) - origin.y
			var center_y := base_y - int(round(hN * canvas.ELEV_STEP))
			var dst_pos := Vector2i(center_x - 32, center_y - 16)

			# Resolve tile source image & rect first so 3D hill slopes inherit real sand/grass texture!
			var src_img: Image = null
			var src_r := Rect2i(0, 0, 65, 33)
			var anim_img: Image = null
			var anim_r := Rect2i(0, 0, 65, 33)
			var anim_dst_pos := dst_pos
			var tile_dst_pos := dst_pos
			var orig_slope_used := false
			var multi_shore_used := false
			var brd_tag_shallow := false

			if is_orig:
				var brd_atlas: Dictionary = {}
				var brd_anim: Dictionary = {}
				var brd_frame := -1
				if (tid == 2 or (not is_sloped and land_tids.has(tid))) and not brd_water_sand.is_empty():
					var wf := _pick_beach_water_frame(tx, ty, water_tids)
					if wf == -2:
						if water_anim_img == null and not brd_water_sand_anim.is_empty():
							water_anim_img = Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
							water_anim_img.fill(Color(0, 0, 0, 0))
						var satlas: Dictionary = ter_atlases.get(2, {})
						var sand_base: Image = satlas.get("image", null)
						var s_r := Rect2i(0, 0, 65, 33)
						if not satlas.is_empty():
							var sfidx := (tx % 3) + (ty % 3) * 3
							var scols: int = int(satlas["cols"])
							s_r = Rect2i((sfidx % scols) * int(satlas["cell_w"]), (sfidx / scols) * int(satlas["cell_h"]), 65, 33)
						var wflags: Array[bool] = [
							water_tids.has(canvas.tile_type_at(tx - 1, ty)),
							water_tids.has(canvas.tile_type_at(tx, ty - 1)),
							water_tids.has(canvas.tile_type_at(tx + 1, ty)),
							water_tids.has(canvas.tile_type_at(tx, ty + 1)),
						]
						if _blit_multi_shore_tile(img, water_anim_img, dst_pos, sand_base, s_r, brd_water_sand, brd_water_sand_anim, wflags, false):
							has_water_anim = true
						multi_shore_used = true
					elif wf >= 0:
						brd_frame = wf
						brd_atlas = brd_water_sand
						brd_anim = brd_water_sand_anim
						if wf == 0:
							# BORDER.DRS 20000 frame 0 has hotspot (-1, 0) & width 64
							tile_dst_pos = dst_pos + Vector2i(1, 0)

				if not multi_shore_used and brd_frame < 0 and tid == 2 and not brd_shallows_sand.is_empty():
					var sf := _pick_shallows_sand_frame(tx, ty, shallows_tids)
					if sf == -2:
						if water_anim_img == null and not brd_shallows_sand_anim.is_empty():
							water_anim_img = Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
							water_anim_img.fill(Color(0, 0, 0, 0))
						var satlas2: Dictionary = ter_atlases.get(2, {})
						var sand_base2: Image = satlas2.get("image", null)
						var s_r2 := Rect2i(0, 0, 65, 33)
						if not satlas2.is_empty():
							var sfidx2 := (tx % 3) + (ty % 3) * 3
							var scols2: int = int(satlas2["cols"])
							s_r2 = Rect2i((sfidx2 % scols2) * int(satlas2["cell_w"]), (sfidx2 / scols2) * int(satlas2["cell_h"]), 65, 33)
						var sflags: Array[bool] = [
							shallows_tids.has(canvas.tile_type_at(tx - 1, ty)),
							shallows_tids.has(canvas.tile_type_at(tx, ty - 1)),
							shallows_tids.has(canvas.tile_type_at(tx + 1, ty)),
							shallows_tids.has(canvas.tile_type_at(tx, ty + 1)),
						]
						if _blit_multi_shore_tile(img, water_anim_img, dst_pos, sand_base2, s_r2, brd_shallows_sand, brd_shallows_sand_anim, sflags, true):
							has_water_anim = true
						multi_shore_used = true
					elif sf >= 0:
						brd_frame = sf
						brd_atlas = brd_shallows_sand
						brd_anim = brd_shallows_sand_anim
						brd_tag_shallow = true

				if not multi_shore_used and brd_frame < 0 and tid == 2 and brd_sand_overlay.is_empty() and not brd_grass_sand.is_empty():
					brd_frame = _pick_border_frame(tx, ty, grass_tids)
					if brd_frame >= 0:
						brd_atlas = brd_grass_sand
				elif not multi_shore_used and brd_frame < 0 and tid == 1 and not brd_grass_dirt.is_empty():
					brd_frame = _pick_border_frame(tx, ty, grass_tids)
					if brd_frame >= 0:
						brd_atlas = brd_grass_dirt

				if not multi_shore_used and brd_frame >= 0 and not brd_atlas.is_empty():
					var bcols: int = brd_atlas["cols"]
					var bcw: int = brd_atlas["cell_w"]
					var bch: int = brd_atlas["cell_h"]
					src_img = brd_atlas["image"]
					var b_w := 64 if (brd_atlas == brd_water_sand and brd_frame == 0) else 65
					src_r = Rect2i((brd_frame % bcols) * bcw, (brd_frame / bcols) * bch, b_w, 33)
					if not brd_anim.is_empty() and brd_frame < int(brd_anim["count"]):
						anim_img = brd_anim["image"]
						anim_r = Rect2i((brd_frame % int(brd_anim["cols"])) * int(brd_anim["cell_w"]), (brd_frame / int(brd_anim["cols"])) * int(brd_anim["cell_h"]), 65, 33)
				elif not multi_shore_used:
					var tatlas: Dictionary = ter_atlases.get(tid, {})
					if tatlas.is_empty() and tid == 6:
						tatlas = ter_atlases.get(3, {})
					if not tatlas.is_empty():
						var tcols: int = tatlas["cols"]
						var tcw: int = tatlas["cell_w"]
						var tch: int = tatlas["cell_h"]
						var tcount: int = int(tatlas["count"])
						# Authentic 1997 TERRAIN.DRS hand-drawn pre-shaded 16 slope tiles (frames 9..24)!
						if is_sloped and not is_water and tcount >= 25:
							var min_h := minf(minf(hN, hE), minf(hS, hW))
							var max_h := maxf(maxf(hN, hE), maxf(hS, hW))
							if absf((max_h - min_h) - 1.0) < 0.05:
								var smask := (
									(8 if hN > min_h + 0.5 else 0)
									| (4 if hE > min_h + 0.5 else 0)
									| (2 if hS > min_h + 0.5 else 0)
									| (1 if hW > min_h + 0.5 else 0)
								)
								if canvas.SLOPE_MASK_TO_FRAME.has(smask):
									var sp: Array = canvas.SLOPE_MASK_TO_FRAME[smask]
									var sfi: int = int(sp[0])
									var top_y: int = int(sp[1])
									var sdst := Vector2i(center_x - 32, base_y - int(round(min_h * canvas.ELEV_STEP)) + top_y)
									var sr := Rect2i((sfi % tcols) * tcw, (sfi / tcols) * tch, 65, 49)
									img.blend_rect(tatlas["image"], sr, sdst)
									orig_slope_used = true
						if not orig_slope_used:
							# Water (3), Shallows (5) and DeepWater (6) atlases only have 4 flat 65x33 frames (2x2);
							# frames 4..8 are sloped half-tiles (65x17 / 65x49) which caused black triangles!
							var flat_side := 2 if is_water else 3
							var fidx := (tx % flat_side) + (ty % flat_side) * flat_side
							if fidx >= tcount:
								fidx = 0
							src_img = tatlas["image"]
							src_r = Rect2i((fidx % tcols) * tcw, (fidx / tcols) * tch, 65, 33)
							if is_water:
								var ta: Dictionary = ter_anim_atlases.get(tid, {})
								if ta.is_empty() and tid == 6:
									ta = ter_anim_atlases.get(3, {})
								if not ta.is_empty() and fidx < int(ta["count"]):
									anim_img = ta["image"]
									anim_r = Rect2i((fidx % int(ta["cols"])) * int(ta["cell_w"]), (fidx / int(ta["cols"])) * int(ta["cell_h"]), 65, 33)

			if anim_img != null:
				if water_anim_img == null:
					water_anim_img = Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
					water_anim_img.fill(Color(0, 0, 0, 0))
				water_anim_img.blend_rect(anim_img, anim_r, anim_dst_pos)
				if tid == 5 or brd_tag_shallow or tid == 6:
					var g_tag := 1.0 if (tid == 5 or brd_tag_shallow) else 0.5
					var ax0 := maxi(0, anim_dst_pos.x)
					var ay0 := maxi(0, anim_dst_pos.y)
					var ax1 := mini(b["w"], anim_dst_pos.x + 65)
					var ay1 := mini(b["h"], anim_dst_pos.y + 33)
					for py in range(ay0, ay1):
						for px in range(ax0, ax1):
							var wc := water_anim_img.get_pixel(px, py)
							if wc.a > 0.5 and wc.b > 0.5:
								water_anim_img.set_pixel(px, py, Color(wc.r, g_tag, wc.b, 1.0))
				has_water_anim = true

			if not orig_slope_used and not multi_shore_used and src_img == null:
				var timg := canvas.theme_loader.get_tile_image(canvas.bridge, tid)
				if timg != null:
					src_img = timg
					src_r = Rect2i(0, 0, timg.get_width(), timg.get_height())

			if not orig_slope_used and not multi_shore_used and src_img != null:
				if is_sloped:
					var pN := Vector2(float(center_x), float(base_y) - 16.0 - hN * canvas.ELEV_STEP)
					var pE := Vector2(float(center_x) + 32.0, float(base_y) - hE * canvas.ELEV_STEP)
					var pS := Vector2(float(center_x), float(base_y) + 16.0 - hS * canvas.ELEV_STEP)
					var pW := Vector2(float(center_x) - 32.0, float(base_y) - hW * canvas.ELEV_STEP)
					_blit_sloped_quad_into_image(img, pN, pE, pS, pW, hN, hE, hS, hW, src_img, src_r)
				else:
					# Fallback darkening only when running an older Original asset pack missing atlas_ter_deep_water.png
					var deep_atlas_entry: Dictionary = ter_atlases.get(6, {})
					var fallback_dark_deep: bool = is_orig and tid == 6 and deep_atlas_entry.is_empty()
					if fallback_dark_deep:
						var dw0 := maxi(0, tile_dst_pos.x)
						var dh0 := maxi(0, tile_dst_pos.y)
						var dw1 := mini(b["w"], tile_dst_pos.x + src_r.size.x)
						var dh1 := mini(b["h"], tile_dst_pos.y + src_r.size.y)
						for dpy in range(dh0, dh1):
							var sy := src_r.position.y + (dpy - tile_dst_pos.y)
							for dpx in range(dw0, dw1):
								var sx := src_r.position.x + (dpx - tile_dst_pos.x)
								var sc := src_img.get_pixel(sx, sy)
								if sc.a > 0.5:
									img.set_pixel(dpx, dpy, Color(sc.r * 0.78, sc.g * 0.84, sc.b * 0.96, 1.0))
					else:
						img.blend_rect(src_img, src_r, tile_dst_pos)
					if tid == 5:
						shallows_tiles.append(Vector4i(tx, ty, center_x, center_y))

				if not is_orig and not is_sloped:
					var nb_offsets := [
						Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1)
					]
					for off in nb_offsets:
						var ntid := canvas.tile_type_at(tx + off.x, ty + off.y)
						if ntid != tid and ntid > tid:
							var nimg := canvas.theme_loader.get_tile_image(canvas.bridge, ntid)
							if nimg != null:
								var strip_r := Rect2i(
									0 if off.x < 0 or off.y > 0 else 28,
									0 if off.x < 0 or off.y < 0 else 14,
									36, 18
								)
								img.blend_rect(nimg, strip_r, dst_pos + strip_r.position)

			# Transparent per-edge BORDER.DRS overlays (works for ANY 1..4 neighbor edge combination!):
			# - BORDER.DRS 20006 (b_dwtr): smooth organic Deep Water (6) <-> Coastal Water (3) edges + anim!
			# - BORDER.DRS 20002 (b_gd):   smooth organic Sand/Beach (2) <-> Grass/Forest/Dirt edges!
			if is_orig and not is_sloped and not orig_slope_used and not multi_shore_used:
				if (tid == 3 or tid == 5) and not brd_deep_water.is_empty():
					var dw_img: Image = brd_deep_water["image"]
					var dw_aimg: Image = brd_deep_water_anim.get("image", null) if not brd_deep_water_anim.is_empty() else null
					var dw_edges: Array[bool] = [
						canvas.tile_type_at(tx - 1, ty) == 6,
						canvas.tile_type_at(tx, ty - 1) == 6,
						canvas.tile_type_at(tx, ty + 1) == 6,
						canvas.tile_type_at(tx + 1, ty) == 6,
					]
					for ei in range(4):
						if not dw_edges[ei]:
							continue
						var ov_r := Rect2i(ei * 65, 0, 65, 33)
						img.blend_rect(dw_img, ov_r, dst_pos)
						if dw_aimg != null:
							if water_anim_img == null:
								water_anim_img = Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
								water_anim_img.fill(Color(0, 0, 0, 0))
							water_anim_img.blend_rect(dw_aimg, ov_r, dst_pos)
							var dx0 := maxi(0, dst_pos.x)
							var dy0 := maxi(0, dst_pos.y)
							var dx1 := mini(b["w"], dst_pos.x + 65)
							var dy1 := mini(b["h"], dst_pos.y + 33)
							for py in range(dy0, dy1):
								for px in range(dx0, dx1):
									var wc := water_anim_img.get_pixel(px, py)
									if wc.a > 0.5 and wc.b > 0.5 and wc.g < 0.25:
										water_anim_img.set_pixel(px, py, Color(wc.r, 0.5, wc.b, 1.0))
							has_water_anim = true
				elif (tid == 0 or tid == 1 or tid == 4) and not brd_sand_overlay.is_empty():
					var so_img: Image = brd_sand_overlay["image"]
					var so_edges: Array[bool] = [
						canvas.tile_type_at(tx - 1, ty) == 2,
						canvas.tile_type_at(tx, ty - 1) == 2,
						canvas.tile_type_at(tx, ty + 1) == 2,
						canvas.tile_type_at(tx + 1, ty) == 2,
					]
					for ei in range(4):
						if so_edges[ei]:
							img.blend_rect(so_img, Rect2i(ei * 65, 0, 65, 33), dst_pos)

	# Pass 2: Authentic Shallows / Wasserfurt visual markers (Original 1997 GRAPHICS.DRS SLP 596 sandbars & reeds,
	# or sculpted sandy shoals & stepping stones for 0 A.D. / HQ / Pixel themes) so fords are unmistakable!
	if not shallows_tiles.is_empty():
		var iw := img.get_width()
		var ih := img.get_height()
		if is_orig and not shallows_ov.is_empty():
			var ov_img: Image = shallows_ov["image"]
			var ov_cw: int = int(shallows_ov["cell_w"])
			var ov_frames: Array = shallows_ov["frames"]
			var ov_cnt: int = mini(int(shallows_ov["count"]), ov_frames.size())
			if ov_cnt > 0:
				var edge_pool := [0, 5, 3, 6, 1]
				var mid_pool := [3, 6, 4, 1, 2, 3, 6]
				for st in shallows_tiles:
					var stx := st.x
					var sty := st.y
					var near_land := (
						land_tids.has(canvas.tile_type_at(stx - 1, sty))
						or land_tids.has(canvas.tile_type_at(stx + 1, sty))
						or land_tids.has(canvas.tile_type_at(stx, sty - 1))
						or land_tids.has(canvas.tile_type_at(stx, sty + 1))
					)
					var hval: int = absi((stx * 73856093) ^ (sty * 19349663))
					var fi: int = int(edge_pool[hval % edge_pool.size()]) if near_land else int(mid_pool[hval % mid_pool.size()])
					fi = clampi(fi, 0, ov_cnt - 1)
					var fm: Dictionary = ov_frames[fi]
					var fw := int(fm["w"])
					var fh := int(fm["h"])
					var hx := int(fm["hx"])
					var hy := int(fm["hy"])
					var dst := Vector2i(st.z - hx, st.w - hy)
					img.blend_rect(ov_img, Rect2i(fi * ov_cw, 0, fw, fh), dst)
					# Clear water-wave shimmer pixels directly over golden sandbar/reed pixels so sandbars stay crisp!
					if water_anim_img != null:
						var x_a := maxi(0, dst.x)
						var y_a := maxi(0, dst.y)
						var x_b := mini(iw, dst.x + fw)
						var y_b := mini(ih, dst.y + fh)
						for py in range(y_a, y_b):
							var sy := py - dst.y
							for px in range(x_a, x_b):
								var sx := fi * ov_cw + (px - dst.x)
								var oc := ov_img.get_pixel(sx, sy)
								if oc.a > 0.5 and (oc.r > oc.b * 0.95 or oc.g > oc.b * 1.05):
									water_anim_img.set_pixel(px, py, Color(0, 0, 0, 0))
		else:
			# Non-1997 themes (0 A.D. / HQ / Pixel): paint warm sandy stepping-stone shoals & light-cyan foam ripples!
			var sand_hi := Color(0.84, 0.75, 0.54, 0.88)
			var sand_lo := Color(0.68, 0.60, 0.42, 0.78)
			var foam_col := Color(0.82, 0.94, 0.98, 0.70)
			for st in shallows_tiles:
				var hval: int = absi((st.x * 73856093) ^ (st.y * 19349663))
				for p_i in range(3):
					var ox := ((hval >> (p_i * 4)) % 25) - 12
					var oy := ((hval >> (p_i * 4 + 2)) % 11) - 5
					var rx := 7 + ((hval + p_i) % 5)
					var ry := maxi(3, rx / 2)
					var pcx := st.z + ox
					var pcy := st.w + oy
					for dy in range(-ry, ry + 1):
						var py := pcy + dy
						if py < 0 or py >= ih:
							continue
						for dx in range(-rx, rx + 1):
							var px := pcx + dx
							if px < 0 or px >= iw:
								continue
							var d2 := (float(dx) / float(rx)) * (float(dx) / float(rx)) + (float(dy) / float(ry)) * (float(dy) / float(ry))
							if d2 <= 0.65:
								img.set_pixel(px, py, sand_hi)
							elif d2 <= 0.95:
								img.set_pixel(px, py, sand_lo)
							elif d2 <= 1.25 and dy < 0:
								img.set_pixel(px, py, foam_col)

	var tex := ImageTexture.create_from_image(img)
	var chunk_dict := {
		"tex": tex,
		"origin": Vector2(origin.x, origin.y),
		"last_used": canvas._frame_counter,
	}
	if has_water_anim and water_anim_img != null:
		chunk_dict["water_anim_tex"] = ImageTexture.create_from_image(water_anim_img)
	return chunk_dict


func _evict_lru_chunks_if_needed() -> void:
	if canvas._terrain_chunks.size() <= canvas.MAX_CACHED_CHUNKS:
		return
	var oldest_key := Vector2i(-1, -1)
	var oldest_frame := canvas._frame_counter
	for k in canvas._terrain_chunks:
		var lu: int = int(canvas._terrain_chunks[k]["last_used"])
		if lu < oldest_frame:
			oldest_frame = lu
			oldest_key = k
	if oldest_key.x >= 0:
		canvas._terrain_chunks.erase(oldest_key)
		canvas._fog_chunks.erase(oldest_key)


func _draw_cliff(cl: Dictionary, tint: Color) -> void:
	var clx: int = int(cl["x"])
	var cly: int = int(cl["y"])
	var world_p := canvas.tile_to_iso_elevated(float(clx) + 0.5, float(cly) + 0.5)
	if canvas.theme_loader.is_original():
		var cliff_stems := [
			"cliff_1", "cliff_2", "cliff_3", "cliff_4", "cliff_5",
			"cliff_6", "cliff_7", "cliff_8", "cliff_9", "cliff_10",
		]
		var cstem: String = cliff_stems[posmod(clx * 7 + cly * 13, cliff_stems.size())]
		var cdict := canvas.theme_loader.get_named_original_sprite(cstem, 303)
		if cdict.is_empty() or cdict.get("texture") == null:
			var fallback_stems := ["cliff_1", "cliff_2", "cliff_3", "cliff_4"]
			cdict = canvas.theme_loader.get_named_original_sprite(fallback_stems[posmod(clx * 7 + cly * 13, fallback_stems.size())], 303)
		if not cdict.is_empty() and cdict.get("texture") != null:
			var cpiv: Vector2 = cdict["pivot"]
			var csz: Vector2 = cdict["draw_size"]
			canvas.draw_texture_rect(cdict["texture"], Rect2(world_p - cpiv, csz), false, tint)
			return
	# Stylized rock ridge fallback for non-original themes
	var base := world_p + Vector2(0, 6)
	var rock_top := PackedVector2Array([
		base + Vector2(-24, -10),
		base + Vector2(-6, -24),
		base + Vector2(18, -18),
		base + Vector2(26, -6),
		base + Vector2(4, 2),
	])
	var rock_face := PackedVector2Array([
		base + Vector2(-24, -10),
		base + Vector2(4, 2),
		base + Vector2(26, -6),
		base + Vector2(22, 10),
		base + Vector2(-4, 14),
		base + Vector2(-26, 4),
	])
	canvas.draw_colored_polygon(rock_face, Color(0.36, 0.32, 0.27, 0.96) * tint)
	canvas.draw_colored_polygon(rock_top, Color(0.56, 0.50, 0.42, 0.98) * tint)


func draw_terrain(min_x: int, max_x: int, min_y: int, max_y: int, vis_rect: Rect2, is_orig: bool) -> Array[Vector2i]:
	# 1. Chunked 16x16 GPU-baked Terrain & Dirty-Checked Fog with true screen-space frustum culling (~50% fewer chunks!)
	var min_cx := min_x / canvas.CHUNK_SIZE
	var max_cx := max_x / canvas.CHUNK_SIZE
	var min_cy := min_y / canvas.CHUNK_SIZE
	var max_cy := max_y / canvas.CHUNK_SIZE

	# Bucket-sort visible chunks back-to-front by (cx + cy) without lambda overhead
	var min_cd := min_cx + min_cy
	var max_cd := max_cx + max_cy
	var chunk_buckets: Array = []
	chunk_buckets.resize(max_cd - min_cd + 1)
	for cy in range(min_cy, max_cy + 1):
		var y0 := cy * canvas.CHUNK_SIZE
		var ch := mini(canvas.CHUNK_SIZE, canvas.map_height - y0)
		for cx in range(min_cx, max_cx + 1):
			var x0 := cx * canvas.CHUNK_SIZE
			var cw := mini(canvas.CHUNK_SIZE, canvas.map_width - x0)
			var c_ox := float((x0 - (y0 + ch - 1)) * int(canvas.HALF_W) - 36)
			var c_mx := float(((x0 + cw - 1) - y0) * int(canvas.HALF_W) + 36)
			var c_oy := float((x0 + y0) * int(canvas.HALF_H) - int(canvas.ELEV_STEP * canvas.MAX_ELEV_LEVEL) - 24)
			var c_my := float(((x0 + cw - 1) + (y0 + ch - 1)) * int(canvas.HALF_H) + 56)
			if c_mx < vis_rect.position.x or c_ox > vis_rect.end.x or c_my < vis_rect.position.y or c_oy > vis_rect.end.y:
				continue
			var bi := (cx + cy) - min_cd
			if chunk_buckets[bi] == null:
				chunk_buckets[bi] = [Vector2i(cx, cy)]
			else:
				(chunk_buckets[bi] as Array).append(Vector2i(cx, cy))

	var visible_chunks: Array[Vector2i] = []
	for b_arr in chunk_buckets:
		if b_arr != null:
			for ckey in (b_arr as Array):
				visible_chunks.append(ckey)

	# Pass 0: Draw fully unexplored ("solid") shroud polygons first so an elevated unexplored chunk
	# can never overdraw explored terrain in northern neighbor chunks.
	var fog_t0 := Time.get_ticks_usec()
	var terrain_draw_queue: Array = []
	for ckey in visible_chunks:
		var fog_entry: Dictionary = canvas.fog_pass._get_or_update_fog_chunk(ckey.x, ckey.y)
		if fog_entry["mode"] == "solid":
			canvas.draw_colored_polygon(fog_entry["poly"], Color(0.02, 0.03, 0.05, 1.0))
			canvas.perf_chunks_drawn += 1
		else:
			terrain_draw_queue.append([ckey, fog_entry])
	var fog_us := Time.get_ticks_usec() - fog_t0

	# Pass 1: Draw explored/mixed terrain chunks and GPU-mesh fog overlays back-to-front.
	for item in terrain_draw_queue:
		var ckey: Vector2i = item[0]
		var fog_entry: Dictionary = item[1]
		var tchunk: Dictionary = canvas._terrain_chunks.get(ckey, {})
		if tchunk.is_empty():
			if canvas.perf_chunks_baked_last < maxi(1, canvas.video_chunk_budget):
				tchunk = _bake_terrain_chunk(ckey.x, ckey.y)
				canvas._terrain_chunks[ckey] = tchunk
				canvas.perf_chunks_baked_last += 1
				_evict_lru_chunks_if_needed()
			else:
				continue
		else:
			tchunk["last_used"] = canvas._frame_counter

		canvas.draw_texture(tchunk["tex"], tchunk["origin"])
		if is_orig and canvas.video_water_anim and tchunk.has("water_anim_tex"):
			canvas.draw_texture(tchunk["water_anim_tex"], tchunk["origin"], Color(1.0, 2.0, 1.0, 1.0))
		canvas.perf_chunks_drawn += 1

		var fmode := str(fog_entry["mode"])
		if fmode == "mesh":
			var ft_draw := Time.get_ticks_usec()
			var fmesh: ArrayMesh = fog_entry.get("mesh", null)
			if fmesh != null:
				canvas.draw_mesh(fmesh, null)
			if not canvas._far_zoom_lod:
				var edges: Array = fog_entry.get("edges", [])
				if not edges.is_empty():
					var te_f: ImageTexture = canvas._te_fog_tex
					var te_s: ImageTexture = canvas._te_shroud_tex
					for ed in edges:
						var tex_e: ImageTexture = te_s if bool(ed[0]) else te_f
						if tex_e != null:
							canvas.draw_texture_rect_region(tex_e, ed[1], ed[2])
			fog_us += Time.get_ticks_usec() - ft_draw
		elif fmode == "tex":
			canvas.draw_texture(fog_entry["tex"], fog_entry["origin"])
	canvas.perf_fog_ms = float(fog_us) / 1000.0

	canvas.perf_chunks_cached = canvas._terrain_chunks.size()

	canvas._wall_tile_set.clear()
	for wb in canvas.snapshot.get("buildings", []):
		if str(wb.get("kind", "")) == "StoneWall":
			var wbt: Dictionary = wb["tile"]
			canvas._wall_tile_set[Vector2i(int(wbt["x"]), int(wbt["y"]))] = true

	# 1b. Gentle animated water wave crests & shimmer for non-original themes (skipped when far zoomed out!)
	if not is_orig and canvas.video_water_anim and not canvas._far_zoom_lod:
		var wave_stride := 2 if (canvas.camera != null and canvas.camera.zoom.x < 0.65) else 1
		var wave_col_a := Color(0.62, 0.80, 0.98, 0.20)
		var wave_col_b := Color(0.75, 0.90, 1.0, 0.14)
		var wt := canvas._anim_time
		var wy := min_y
		while wy <= max_y:
			var wx := min_x
			while wx <= max_x:
				var wtid := canvas.tile_type_at(wx, wy)
				if (wtid == 3 or wtid == 5 or wtid == 6) and canvas._fog_at(wx, wy) > 0:
					var wpos := canvas.tile_to_iso(float(wx), float(wy))
					if vis_rect.has_point(wpos):
						var phase := wt * 1.85 + float(wx) * 0.72 + float(wy) * 0.51
						var s_val := sin(phase)
						if s_val > 0.18:
							var drift := cos(phase * 0.8) * 5.0
							var half_len := 7.0 + s_val * 5.0
							var alpha := clampf((s_val - 0.18) * 0.26, 0.0, 0.24)
							var wcol := Color(wave_col_a.r, wave_col_a.g, wave_col_a.b, alpha) if (wtid == 3 or wtid == 6) else Color(wave_col_b.r, wave_col_b.g, wave_col_b.b, alpha * 1.15)
							canvas.draw_line(wpos + Vector2(drift - half_len, -1.0 + s_val * 1.5), wpos + Vector2(drift + half_len, -1.0 + s_val * 1.5), wcol, 1.4)
				wx += wave_stride
			wy += wave_stride

	return visible_chunks
