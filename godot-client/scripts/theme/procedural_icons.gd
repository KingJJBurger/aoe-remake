extends RefCounted

## Crisp 33x23 stat icons matching the original 1997 INTERFAC.DRS #50731 dark-framed style
## for stats without a separate CD bitmap (HP, Tempo, Sichtweite) and as fallback for non-original themes.
static func _make_procedural_stat_icon(icon_key: String) -> ImageTexture:
	var w := 33
	var h := 23
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.05, 0.04, 0.03, 0.96))
	var px_set := func(x: int, y: int, c: Color) -> void:
		if x >= 0 and x < w and y >= 0 and y < h:
			img.set_pixel(x, y, c)
	var fill_r := func(x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
		for yy in range(maxi(0, y0), mini(h, y1)):
			for xx in range(maxi(0, x0), mini(w, x1)):
				img.set_pixel(xx, yy, c)
	match icon_key:
		"stat_hp":
			# Vivid ruby heart icon (Lebenspunkte)
			var red := Color(0.88, 0.16, 0.16, 1.0)
			var hi := Color(1.0, 0.48, 0.44, 1.0)
			var dk := Color(0.55, 0.06, 0.06, 1.0)
			for yy in range(3, 20):
				for xx in range(7, 26):
					var nx := (float(xx) - 16.0) / 7.5
					var ny := -(float(yy) - 11.5) / 7.2
					var eq := pow(nx * nx + ny * ny - 0.82, 3.0) - nx * nx * ny * ny * ny * 1.15
					if eq <= 0.0:
						var col := hi if (nx < -0.15 and ny > 0.15) else (dk if (nx > 0.35 or ny < -0.35) else red)
						px_set.call(xx, yy, col)
		"stat_speed":
			# Golden winged boot / swift chevrons (Bewegungstempo)
			var gold := Color(0.95, 0.78, 0.24, 1.0)
			var hi := Color(1.0, 0.94, 0.62, 1.0)
			var br := Color(0.68, 0.46, 0.14, 1.0)
			for off_x in [5, 13, 21]:
				for dy in range(-6, 7):
					var sx: int = off_x + (6 - absi(dy))
					px_set.call(sx, 11 + dy, br)
					px_set.call(sx + 1, 11 + dy, gold)
					px_set.call(sx + 2, 11 + dy, hi if dy <= 0 else gold)
					px_set.call(sx + 3, 11 + dy, br)
		"stat_los":
			# Crisp golden-iris eye icon (Sichtweite)
			var rim := Color(0.86, 0.76, 0.56, 1.0)
			var scl := Color(0.95, 0.93, 0.86, 1.0)
			var iris := Color(0.24, 0.62, 0.92, 1.0)
			var pup := Color(0.06, 0.08, 0.12, 1.0)
			for yy in range(4, 19):
				for xx in range(4, 29):
					var dx := (float(xx) - 16.0) / 11.5
					var dy := (float(yy) - 11.0) / 6.2
					var d := dx * dx + dy * dy
					if d <= 1.0 and absf(dy) <= (1.0 - absf(dx)) * 1.15:
						var rd := sqrt((float(xx) - 16.0) * (float(xx) - 16.0) + (float(yy) - 11.0) * (float(yy) - 11.0))
						if rd <= 2.2:
							px_set.call(xx, yy, pup)
						elif rd <= 4.6:
							px_set.call(xx, yy, iris)
						elif d >= 0.78:
							px_set.call(xx, yy, rim)
						else:
							px_set.call(xx, yy, scl)
		"stat_range":
			# Red/white bullseye target with arrow (Reichweite fallback)
			var wht := Color(0.94, 0.92, 0.88, 1.0)
			var red := Color(0.86, 0.18, 0.16, 1.0)
			for yy in range(3, 20):
				for xx in range(6, 25):
					var d := sqrt((float(xx) - 14.0) * (float(xx) - 14.0) + (float(yy) - 11.0) * (float(yy) - 11.0))
					if d <= 2.5:
						px_set.call(xx, yy, red)
					elif d <= 5.0:
						px_set.call(xx, yy, wht)
					elif d <= 7.8:
						px_set.call(xx, yy, red)
			for i in range(11):
				px_set.call(14 + i, 11 - i / 2, Color(0.82, 0.66, 0.34, 1.0))
		"stat_attack":
			# Silver sword fallback
			fill_r.call(10, 10, 27, 13, Color(0.84, 0.88, 0.94, 1.0))
			fill_r.call(8, 6, 10, 17, Color(0.86, 0.68, 0.24, 1.0))
			fill_r.call(4, 10, 8, 13, Color(0.54, 0.34, 0.16, 1.0))
		"stat_armor":
			# Steel breastplate fallback
			fill_r.call(10, 4, 23, 19, Color(0.72, 0.76, 0.82, 1.0))
			fill_r.call(14, 4, 19, 7, Color(0.05, 0.04, 0.03, 1.0))
		"stat_shield":
			# Bronze shield fallback
			for yy in range(3, 20):
				for xx in range(8, 25):
					var d := sqrt((float(xx) - 16.0) * (float(xx) - 16.0) + (float(yy) - 11.0) * (float(yy) - 11.0))
					if d <= 8.0:
						px_set.call(xx, yy, Color(0.82, 0.62, 0.26, 1.0) if d > 2.2 else Color(0.96, 0.84, 0.44, 1.0))
		"stat_time":
			# Hourglass fallback
			var g := Color(0.88, 0.76, 0.42, 1.0)
			fill_r.call(10, 3, 23, 5, g)
			fill_r.call(10, 18, 23, 20, g)
			for dy in range(1, 7):
				fill_r.call(10 + dy, 4 + dy, 23 - dy, 5 + dy, Color(0.78, 0.72, 0.56, 1.0))
				fill_r.call(10 + dy, 18 - dy, 23 - dy, 19 - dy, g)
		_:
			return null
	return ImageTexture.create_from_image(img)


## Returns an Age- and Civilization-Culture-specific building icon (framed 64x64 preview in the player's architecture & color).
static func get_building_icon(loader, icon_key: String, age_idx: int, civ_name: String, player_slot: int = 0, tier_override: int = -1) -> Texture2D:
	if not loader.BLDG_ICON_TO_SPRITE_ID.has(icon_key):
		return loader.get_icon(icon_key)
	var sprite_id: int = int(loader.BLDG_ICON_TO_SPRITE_ID[icon_key])
	var age_clamped := clampi(age_idx, 0, 3)
	if sprite_id == 210 and tier_override >= 0:
		age_clamped = clampi(tier_override + 1, 1, 3)
	elif sprite_id == 207 and tier_override >= 0:
		age_clamped = clampi(tier_override + 1, 1, 3)
	var style = loader.civ_arch_style(civ_name) if not civ_name.is_empty() else "greek"
	var pslot := clampi(player_slot, 0, 7)
	var ckey := "bico:%s:%s:a%d:t%d:p%d:%s" % [loader.active_theme, style, age_clamped, tier_override, pslot, icon_key]
	if loader._icon_cache.has(ckey):
		return loader._icon_cache[ckey]

	# 1. Prefer explicit extracted CD culture/age icon if present (`icons/arch/<style>/<icon_key>_age<0..3>.png`)
	if loader.is_original() and not loader.original_assets_root.is_empty():
		var ext_rel := "icons/arch/%s/%s_age%d.png" % [style, icon_key, age_clamped]
		var ext_p = loader._resolve_orig_file(ext_rel)
		if FileAccess.file_exists(ext_p):
			var ext_tex = loader._load_png_texture(ext_p)
			if ext_tex != null:
				loader._icon_cache[ckey] = ext_tex
				return ext_tex

	# 2. Compose crisp 64x64 framed icon directly from the exact Age & Civilization building sprite!
	var stem: String = str(loader.SPRITE_STEMS.get(sprite_id, ""))
	var src_img: Image = null
	var is_orig_raw := false

	if loader.is_original() and not loader.original_assets_root.is_empty() and not stem.is_empty():
		# Authentic EMPIRES.DAT: Watch Tower (207) uses universal watch (age1) -> sentry (age2) -> civ-specific Guard/Ballista Tower (age3)!
		var use_arch := (
			(sprite_id == 207 and age_clamped >= 3)
			or (sprite_id != 207 and (age_clamped >= 2 or sprite_id in [205, 206, 211, 212, 213, 214, 215]))
		)
		var cand_rels: PackedStringArray = []
		if sprite_id == 210:
			# Use iconic wall tower/pillar frame (`f2`) for crisp square wall icon!
			if age_clamped >= 2:
				var arch_age := 3 if age_clamped >= 3 else 2
				cand_rels.append("arch/%s/building_stone_wall_age%d_f2.png" % [style, arch_age])
			cand_rels.append("building_stone_wall_age%d_f2.png" % age_clamped)
		if use_arch:
			var arch_age := 3 if age_clamped >= 3 else 2
			cand_rels.append("arch/%s/%s_age%d.png" % [style, stem, arch_age])
		cand_rels.append("%s_age%d.png" % [stem, age_clamped])
		cand_rels.append("%s.png" % stem)
		for rel in cand_rels:
			var fp = loader._resolve_orig_file(rel)
			if FileAccess.file_exists(fp):
				src_img = loader._load_png_image(fp)
				if src_img != null:
					is_orig_raw = true
					break
	elif loader.active_theme == loader.THEME_HQ and not stem.is_empty():
		for rel in ["%s_age%d.png" % [stem, age_clamped], "%s.png" % stem]:
			var fp: String = "res://assets/themes/hq/" + str(rel)
			src_img = loader._load_png_image(fp)
			if src_img != null:
				break

	if src_img != null:
		var composed = loader._compose_building_icon(src_img, pslot, is_orig_raw)
		if composed != null:
			loader._icon_cache[ckey] = composed
			return composed

	var fb = loader.get_icon(icon_key)
	loader._icon_cache[ckey] = fb
	return fb


static func _compose_building_icon(loader, src: Image, player_slot: int, is_orig_raw: bool) -> ImageTexture:
	var work := src.duplicate() as Image
	if work == null or work.is_empty():
		return null
	if work.is_compressed():
		work.decompress()
	if work.get_format() != Image.FORMAT_RGBA8:
		work.convert(Image.FORMAT_RGBA8)

	var w := work.get_width()
	var h := work.get_height()
	var pal_ramp: Array = []
	if is_orig_raw:
		var pals = loader.get_player_palettes()
		if pals.size() > player_slot:
			pal_ramp = pals[player_slot]

	# Decode player-color alpha 245..254 (10 PAL 50500 shades) -> real team RGB & compute tight opaque bounding box!
	var min_x := w
	var min_y := h
	var max_x := -1
	var max_y := -1
	for py in range(h):
		for px in range(w):
			var c := work.get_pixel(px, py)
			var a8 := int(round(c.a * 255.0))
			if is_orig_raw and a8 >= 245 and a8 <= 254:
				var shade := a8 - 245
				var pc := Color(0.22, 0.45, 0.88, 1.0)
				if pal_ramp.size() > shade and pal_ramp[shade] is Array and pal_ramp[shade].size() >= 3:
					var rgb: Array = pal_ramp[shade]
					pc = Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0, 1.0)
				work.set_pixel(px, py, pc)
				a8 = 255
			elif is_orig_raw and a8 > 0 and a8 < 220:
				# Soften ground shadow alpha slightly inside icon frame
				work.set_pixel(px, py, Color(c.r, c.g, c.b, c.a * 0.45))
			if a8 >= 225:
				if px < min_x: min_x = px
				if px > max_x: max_x = px
				if py < min_y: min_y = py
				if py > max_y: max_y = py

	if max_x < min_x or max_y < min_y:
		return null

	var crop := work.get_region(Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1))
	const SZ := 64
	var out := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	# Warm ancient parchment-slate vignette background matching classic 1997 building icon cards
	for y in range(SZ):
		var vy := float(y) / float(SZ - 1)
		for x in range(SZ):
			var vx := float(x) / float(SZ - 1)
			var dx := (vx - 0.5) * 1.4
			var dy := (vy - 0.45) * 1.4
			var vig := clampf(1.0 - (dx * dx + dy * dy) * 0.42, 0.55, 1.0)
			var base := Color(0.26 * vig, 0.22 * vig, 0.16 * vig, 1.0)
			if y == 0 or x == 0:
				base = Color(0.58, 0.48, 0.30, 1.0)
			elif y == SZ - 1 or x == SZ - 1:
				base = Color(0.11, 0.08, 0.05, 1.0)
			out.set_pixel(x, y, base)

	# Fit building crop cleanly inside 56x56 inner area (preserving aspect ratio!)
	var max_dim := 56.0
	var sc := minf(max_dim / float(maxi(crop.get_width(), 1)), max_dim / float(maxi(crop.get_height(), 1)))
	var nw := maxi(1, int(round(float(crop.get_width()) * sc)))
	var nh := maxi(1, int(round(float(crop.get_height()) * sc)))
	crop.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	var ox := (SZ - nw) / 2
	var oy := (SZ - nh) / 2 + 1
	out.blend_rect(crop, Rect2i(0, 0, nw, nh), Vector2i(ox, oy))
	return ImageTexture.create_from_image(out)


## Returns an intuitive 64x64 composite Market trade icon showing Source Resource (top-left) -> Golden Arrow -> Target Resource (bottom-right).
static func get_trade_icon(loader, from_res: String, to_res: String) -> Texture2D:
	var ckey := "trade:%s:%s:%s" % ["hd" if loader.is_original_hd() else "sd", from_res, to_res]
	if loader._icon_cache.has(ckey):
		return loader._icon_cache[ckey]
	var tex = loader._compose_trade_icon(from_res, to_res)
	loader._icon_cache[ckey] = tex
	return tex


static func _resource_icon_image(loader, res_name: String) -> Image:
	var t = loader.get_icon("res_" + res_name)
	if t != null:
		var im = t.get_image()
		if im != null and not im.is_empty():
			var dup := im.duplicate() as Image
			if dup.is_compressed():
				dup.decompress()
			if dup.get_format() != Image.FORMAT_RGBA8:
				dup.convert(Image.FORMAT_RGBA8)
			# Flood-fill out solid pure-black outer background from INTERFAC.DRS#50731 resource strips
			var rw := dup.get_width()
			var rh := dup.get_height()
			var visited := PackedByteArray()
			visited.resize(rw * rh)
			var queue: Array[Vector2i] = []
			for x in range(rw):
				queue.append(Vector2i(x, 0))
				queue.append(Vector2i(x, rh - 1))
			for y in range(1, rh - 1):
				queue.append(Vector2i(0, y))
				queue.append(Vector2i(rw - 1, y))
			var q_head := 0
			while q_head < queue.size():
				var p := queue[q_head]
				q_head += 1
				var idx := p.y * rw + p.x
				if visited[idx] != 0:
					continue
				visited[idx] = 1
				var c := dup.get_pixel(p.x, p.y)
				if c.a < 0.05 or (c.r < 0.045 and c.g < 0.045 and c.b < 0.045):
					dup.set_pixel(p.x, p.y, Color(0.0, 0.0, 0.0, 0.0))
					if p.x > 0: queue.append(Vector2i(p.x - 1, p.y))
					if p.x + 1 < rw: queue.append(Vector2i(p.x + 1, p.y))
					if p.y > 0: queue.append(Vector2i(p.x, p.y - 1))
					if p.y + 1 < rh: queue.append(Vector2i(p.x, p.y + 1))
			return dup
	# Crisp procedural fallback badge when 1997 icons aren't loaded (Pixel / HQ standalone)
	var img := Image.create(32, 24, false, Image.FORMAT_RGBA8)
	var col := Color(0.85, 0.75, 0.25, 1.0)
	match res_name:
		"wood": col = Color(0.58, 0.34, 0.14, 1.0)
		"food": col = Color(0.84, 0.24, 0.18, 1.0)
		"gold": col = Color(0.96, 0.78, 0.16, 1.0)
		"stone": col = Color(0.66, 0.68, 0.72, 1.0)
	for y in range(2, 22):
		for x in range(2, 30):
			var edge := (x == 2 or x == 29 or y == 2 or y == 21)
			img.set_pixel(x, y, col.darkened(0.45) if edge else col.lightened(0.12 if y < 10 else -0.08))
	return img


static func _draw_thick_seg(img: Image, p0: Vector2, p1: Vector2, radius: float, col: Color) -> void:
	var dist := maxf(p0.distance_to(p1), 1.0)
	var steps := int(ceil(dist * 2.5))
	var w := img.get_width()
	var h := img.get_height()
	var r_int := int(ceil(radius))
	var r2 := radius * radius
	for s in range(steps + 1):
		var pt := p0.lerp(p1, float(s) / float(steps))
		var cx := int(round(pt.x))
		var cy := int(round(pt.y))
		for dy in range(-r_int, r_int + 1):
			for dx in range(-r_int, r_int + 1):
				if float(dx * dx + dy * dy) <= r2:
					var xx := cx + dx
					var yy := cy + dy
					if xx >= 0 and xx < w and yy >= 0 and yy < h:
						img.set_pixel(xx, yy, col)


static func _compose_trade_icon(loader, from_res: String, to_res: String) -> ImageTexture:
	const SZ := 64
	var out := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	# Warm dark recessed tile with subtle diagonal split tint
	for y in range(SZ):
		for x in range(SZ):
			var upper_left := (x + y) < SZ
			var bg := Color(0.22, 0.18, 0.13, 1.0) if upper_left else Color(0.14, 0.12, 0.08, 1.0)
			if y == 0 or x == 0:
				bg = Color(0.64, 0.52, 0.30, 1.0)
			elif y == SZ - 1 or x == SZ - 1:
				bg = Color(0.08, 0.06, 0.04, 1.0)
			out.set_pixel(x, y, bg)

	var src_im = loader._resource_icon_image(from_res)
	var dst_im = loader._resource_icon_image(to_res)

	# Place Source Resource at Top-Left (max 34x26)
	if src_im != null:
		var s1 := minf(34.0 / float(maxi(src_im.get_width(), 1)), 26.0 / float(maxi(src_im.get_height(), 1)))
		var w1 := maxi(1, int(round(float(src_im.get_width()) * s1)))
		var h1 := maxi(1, int(round(float(src_im.get_height()) * s1)))
		src_im.resize(w1, h1, Image.INTERPOLATE_LANCZOS)
		out.blend_rect(src_im, Rect2i(0, 0, w1, h1), Vector2i(3 + (34 - w1) / 2, 4 + (26 - h1) / 2))

	# Place Target Resource at Bottom-Right (max 34x26)
	if dst_im != null:
		var s2 := minf(34.0 / float(maxi(dst_im.get_width(), 1)), 26.0 / float(maxi(dst_im.get_height(), 1)))
		var w2 := maxi(1, int(round(float(dst_im.get_width()) * s2)))
		var h2 := maxi(1, int(round(float(dst_im.get_height()) * s2)))
		dst_im.resize(w2, h2, Image.INTERPOLATE_LANCZOS)
		out.blend_rect(dst_im, Rect2i(0, 0, w2, h2), Vector2i(27 + (34 - w2) / 2, 34 + (26 - h2) / 2))

	# Overlaid bold diagonal golden arrow (Top-Left -> Bottom-Right) with crisp dark outline!
	var a0 := Vector2(21.0, 22.0)
	var a1 := Vector2(41.0, 41.0)
	var head_l := Vector2(29.0, 41.0)
	var head_t := Vector2(41.0, 29.0)
	var outline := Color(0.05, 0.03, 0.01, 1.0)
	var fill := Color(1.0, 0.88, 0.24, 1.0)
	var hi := Color(1.0, 0.98, 0.72, 1.0)
	# Dark outline pass
	_draw_thick_seg(out, a0, a1, 4.4, outline)
	_draw_thick_seg(out, a1, head_l, 4.2, outline)
	_draw_thick_seg(out, a1, head_t, 4.2, outline)
	_draw_thick_seg(out, head_l, head_t, 3.8, outline)
	# Bright gold fill pass
	_draw_thick_seg(out, a0, a1, 2.4, fill)
	_draw_thick_seg(out, a1, head_l, 2.2, fill)
	_draw_thick_seg(out, a1, head_t, 2.2, fill)
	_draw_thick_seg(out, head_l, head_t, 2.2, fill)
	# Fill arrowhead center & specular highlight
	_draw_thick_seg(out, Vector2(36.0, 36.0), a1, 2.8, fill)
	_draw_thick_seg(out, a0 + Vector2(1.0, -0.5), a1 - Vector2(3.0, 3.0), 0.9, hi)

	return ImageTexture.create_from_image(out)


## Crisp monochrome 3-bar menu icon (white on transparent) tinted via Button icon_*_color overrides.
static func make_menu_icon(px: int = 24) -> ImageTexture:
	var sz := maxi(px, 16)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var pad_x := float(sz) * 0.18
	var bar_r := maxf(1.25, float(sz) * 0.075)
	var white := Color(1.0, 1.0, 1.0, 1.0)
	for frac: float in [0.27, 0.50, 0.73]:
		var y: float = float(sz) * frac
		_draw_thick_seg(img, Vector2(pad_x, y), Vector2(float(sz) - pad_x, y), bar_r, white)
	return ImageTexture.create_from_image(img)


## Crisp monochrome speech-bubble chat icon (white on transparent) tinted via Button icon_*_color overrides.
static func make_chat_icon(px: int = 24) -> ImageTexture:
	var sz := maxi(px, 16)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var s := float(sz)
	var white := Color(1.0, 1.0, 1.0, 1.0)
	var x0 := int(round(s * 0.14))
	var x1 := int(round(s * 0.86))
	var y0 := int(round(s * 0.16))
	var y1 := int(round(s * 0.68))
	var corner := maxi(2, int(round(s * 0.11)))
	# Rounded speech bubble body
	for py in range(y0, y1 + 1):
		for px_i in range(x0, x1 + 1):
			var dx := 0
			var dy := 0
			if px_i < x0 + corner:
				dx = (x0 + corner) - px_i
			elif px_i > x1 - corner:
				dx = px_i - (x1 - corner)
			if py < y0 + corner:
				dy = (y0 + corner) - py
			elif py > y1 - corner:
				dy = py - (y1 - corner)
			if dx * dx + dy * dy <= corner * corner:
				img.set_pixel(px_i, py, white)
	# Bubble tail pointing down-left
	var tail_top := y1 - 1
	var tail_bot := int(round(s * 0.86))
	var tail_left := int(round(s * 0.24))
	var tail_right := int(round(s * 0.44))
	var span_y := maxf(1.0, float(tail_bot - tail_top))
	for py in range(tail_top, tail_bot + 1):
		var t := float(py - tail_top) / span_y
		var rx := int(round(lerpf(float(tail_right), float(tail_left), t)))
		for px_i in range(tail_left, maxi(tail_left, rx) + 1):
			if px_i >= 0 and px_i < sz and py >= 0 and py < sz:
				img.set_pixel(px_i, py, white)
	# Two subtle horizontal text cutout lines inside bubble for clear readability
	var cutout := Color(0.0, 0.0, 0.0, 0.0)
	var lx0 := int(round(s * 0.28))
	var lx1 := int(round(s * 0.72))
	var lx1_short := int(round(s * 0.58))
	var line_h := maxi(1, int(round(s * 0.065)))
	var ly1 := int(round(s * 0.34))
	var ly2 := int(round(s * 0.50))
	for dy in range(line_h):
		for px_i in range(lx0, lx1 + 1):
			img.set_pixel(px_i, ly1 + dy, cutout)
		for px_i in range(lx0, lx1_short + 1):
			img.set_pixel(px_i, ly2 + dy, cutout)
	return ImageTexture.create_from_image(img)
