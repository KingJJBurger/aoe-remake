extends RefCounted

const PLAYER_COLORS := [
	Color("3b82f6"), Color("ef4444"), Color("facc15"), Color("a855f7"),
	Color("f97316"), Color("06b6d4"), Color("22c55e"), Color("ec4899"),
]


static func projection(size: Vector2, side: int, zoom: float, focus_point: Vector2) -> Transform2D:
	var unit := minf(size.x * 0.48, size.y * 0.93) / side * zoom
	var axis := Vector2(unit, unit * 0.5)
	return Transform2D(axis, Vector2(-axis.x, axis.y),
		size * 0.5 - Vector2(0, side * axis.y) - focus_point * zoom)


static func draw_map(
	surface: Control, texture: ImageTexture, proj: Transform2D, data: Dictionary,
	side: int, hover_tile: Vector2i, r: int, place_mode: bool,
	formation: OptionButton, hud_zoom: float,
) -> void:
	surface.draw_set_transform_matrix(proj)
	surface.draw_texture(texture, Vector2.ZERO)
	surface.draw_set_transform_matrix(Transform2D.IDENTITY)

	# Draw brush footprint preview when hovering map
	if hover_tile.x >= 0 and hover_tile.x < side and hover_tile.y >= 0 and hover_tile.y < side:
		var x0 := float(maxi(0, hover_tile.x - r))
		var y0 := float(maxi(0, hover_tile.y - r))
		var x1 := float(mini(side, hover_tile.x + r + 1))
		var y1 := float(mini(side, hover_tile.y + r + 1))
		var poly := PackedVector2Array([
			proj * Vector2(x0, y0),
			proj * Vector2(x1, y0),
			proj * Vector2(x1, y1),
			proj * Vector2(x0, y1),
			proj * Vector2(x0, y0),
		])
		var prev_col := Color(0.45, 0.95, 1.0, 0.90) if place_mode else Color(1.0, 0.95, 0.55, 0.85)
		surface.draw_polyline(poly, prev_col, maxf(1.5, 2.0 * hud_zoom))

	# Draw player start markers scaled cleanly with HUD zoom
	var badge_r := roundf(11.0 * clampf(hud_zoom, 0.80, 1.65))
	var badge_fs := int(round(14.0 * clampf(hud_zoom, 0.80, 1.65)))
	for i in data.players.size():
		var group: Array = data.players[i]
		if group.is_empty():
			continue
		var pcol: Color = PLAYER_COLORS[i % PLAYER_COLORS.size()]
		var start: Array = group[0]
		for obj in group:
			surface.draw_circle(proj * Vector2(obj[1] + 0.5, obj[2] + 0.5), maxf(3.0, 3.2 * hud_zoom), pcol)
		for o in group:
			if int(o[0]) == 109:
				start = o
				break
		var point := proj * Vector2(start[1] + 0.5, start[2] + 0.5)
		surface.draw_circle(point, badge_r, Color("172427"))
		surface.draw_arc(point, badge_r, 0, TAU, 30, pcol, maxf(2.0, 2.2 * hud_zoom))
		surface.draw_string(ThemeDB.fallback_font, point + Vector2(-badge_fs * 0.30, badge_fs * 0.36), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, badge_fs)

	if formation != null and formation.selected > 0:
		var which: Vector2i = formation.get_selected_metadata()
		if which.x >= 0 and which.x < data.players.size() and which.y >= 0 and which.y < data.players[which.x].size():
			var obj: Array = data.players[which.x][which.y]
			surface.draw_arc(proj * Vector2(obj[1] + 0.5, obj[2] + 0.5), badge_r + 5.0, 0, TAU, 40, Color.WHITE, 2.2)


static func map_image(side: int, data: Dictionary, cells: Dictionary, colors: Dictionary, markers: Dictionary) -> Image:
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	for i in side * side:
		var color := Color(colors.get(int(data.terrain[i]), "82734e"))
		for kind in cells.get(i, []):
			if markers.has(kind):
				color = Color(markers[kind])
		var h_val := float(data.height[i])
		img.set_pixel(i % side, i / side, color.lightened(h_val * 0.045))
	return img
