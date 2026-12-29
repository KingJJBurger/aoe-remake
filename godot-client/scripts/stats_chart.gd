class_name StatsChart
extends Control

const UiThemeProviderScript = preload("res://scripts/ui_theme_provider.gd")

## Interactive Post-Game Score & Economy Curve Chart (inspired by Original AoE 1 Timeline!).
## Renders smooth multi-player color-coded polylines, grid lines, legend, and time axis.

const SERIES_COLORS: Array[Color] = [
	Color(0.28, 0.56, 1.0),
	Color(0.95, 0.30, 0.26),
	Color(0.98, 0.84, 0.22),
	Color(0.76, 0.52, 0.32),
	Color(1.0, 0.58, 0.16),
	Color(0.26, 0.86, 0.42),
	Color(0.72, 0.75, 0.80),
	Color(0.20, 0.86, 0.88),
]

var timeline: Array = []
var players: Array = []
var metric: String = "score"  # "score", "economy_score", "military_score", "tech_score", "population", "resources_total"
var ui_scale: float = 1.0
var is_light_theme: bool = false


func set_light_theme(light: bool) -> void:
	if is_light_theme != light:
		is_light_theme = light
		queue_redraw()


func set_ui_scale(new_scale: float) -> void:
	var clamped := clampf(new_scale, 0.60, 3.00)
	if absf(clamped - ui_scale) > 0.01:
		ui_scale = clamped
		queue_redraw()


func set_data(new_timeline: Array, new_players: Array, new_metric: String) -> void:
	timeline = new_timeline
	players = new_players
	metric = new_metric
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 80.0 or h < 60.0:
		return

	var sc := clampf(ui_scale, 0.60, 3.00)
	var fsize := int(round(15.0 * sc))
	var pad_l := roundf(62.0 * sc)
	var pad_r := roundf(22.0 * sc)
	var pad_t := roundf(32.0 * sc)
	var pad_b := roundf(40.0 * sc)
	var plot_w := maxf(w - pad_l - pad_r, 40.0)
	var plot_h := maxf(h - pad_t - pad_b, 40.0)

	# Background & frame (Light sandstone vs Dark)
	var bg_outer := Color(0.92, 0.86, 0.72, 0.99) if is_light_theme else Color(0.05, 0.045, 0.038, 0.96)
	var bg_plot := Color(0.97, 0.93, 0.83, 1.0) if is_light_theme else Color(0.09, 0.08, 0.065, 1.0)
	var grid_col := Color(0.56, 0.46, 0.30, 0.48) if is_light_theme else Color(0.32, 0.28, 0.20, 0.50)
	var txt_col := UiThemeProviderScript.color_for(UiThemeProviderScript.ROLE_TEXT_PRIMARY, is_light_theme)
	var axis_col := UiThemeProviderScript.color_for(UiThemeProviderScript.ROLE_TEXT_SECONDARY, is_light_theme)
	draw_rect(Rect2(Vector2.ZERO, size), bg_outer, true)
	draw_rect(Rect2(pad_l, pad_t, plot_w, plot_h), bg_plot, true)

	var font := ThemeDB.fallback_font

	if timeline.is_empty():
		draw_string(font, Vector2(pad_l + 20.0, pad_t + plot_h * 0.5), "Noch keine Verlaufsdaten vorhanden (Proben alle 30 Sekunden).", HORIZONTAL_ALIGNMENT_LEFT, int(plot_w - 30.0), int(round(16.0 * sc)), axis_col)
		return

	var max_t: float = maxf(float(timeline[timeline.size() - 1].get("time_secs", 30)), 30.0)
	var max_v: float = 10.0
	for sample in timeline:
		for pt in sample.get("players", []):
			max_v = maxf(max_v, float(pt.get(metric, 0)))
	# Round max_v nicely upward
	max_v = ceil(max_v / 10.0) * 10.0

	# Horizontal gridlines & Y labels
	for gi in range(5):
		var frac := float(gi) / 4.0
		var y := pad_t + plot_h - frac * plot_h
		draw_line(Vector2(pad_l, y), Vector2(pad_l + plot_w, y), grid_col, 1.0)
		var val_lbl := str(int(round(max_v * frac)))
		draw_string(font, Vector2(6.0, y + float(fsize) * 0.35), val_lbl, HORIZONTAL_ALIGNMENT_LEFT, int(pad_l - 10.0), fsize, axis_col)

	# Vertical time gridlines & X labels
	for ti in range(5):
		var frac := float(ti) / 4.0
		var x := pad_l + frac * plot_w
		draw_line(Vector2(x, pad_t), Vector2(x, pad_t + plot_h), Color(grid_col.r, grid_col.g, grid_col.b, grid_col.a * 0.8), 1.0)
		var secs := int(round(max_t * frac))
		var t_str := "%02d:%02d" % [secs / 60, secs % 60]
		draw_string(font, Vector2(clampf(x - 20.0 * sc, pad_l - 6.0, w - 52.0 * sc), h - roundf(12.0 * sc)), t_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, axis_col)

	# Plot each player polyline
	var leg_x := pad_l
	var sw_sz := roundf(12.0 * sc)
	for p_idx in range(players.size()):
		var p: Dictionary = players[p_idx]
		var pid: int = int(p.get("player_id", p_idx))
		var col := SERIES_COLORS[p_idx % SERIES_COLORS.size()]
		var pts := PackedVector2Array()
		for sample in timeline:
			var t_val := float(sample.get("time_secs", 0))
			var found_v := -1.0
			for pt in sample.get("players", []):
				if int(pt.get("player_id", -1)) == pid:
					found_v = float(pt.get(metric, 0))
					break
			if found_v >= 0.0:
				var px := pad_l + (t_val / max_t) * plot_w
				var py := pad_t + plot_h - (found_v / max_v) * plot_h
				pts.append(Vector2(px, py))
		if pts.size() >= 2:
			draw_polyline(pts, col, 2.6, true)
		elif pts.size() == 1:
			draw_circle(pts[0], 3.8, col)

		# Legend chip along top (zooms cleanly with ui_scale!)
		var pname := str(p.get("username", "P%d" % (pid + 1)))
		if pname.length() > 16:
			pname = pname.substr(0, 15) + "…"
		var item_w := maxf(float(pname.length()) * 8.6 * sc + sw_sz + 20.0 * sc, 96.0 * sc)
		if leg_x + item_w < w:
			draw_rect(Rect2(leg_x, roundf(8.0 * sc), sw_sz, sw_sz), col, true)
			draw_string(font, Vector2(leg_x + sw_sz + 5.0 * sc, roundf(8.0 * sc) + sw_sz * 0.92), pname, HORIZONTAL_ALIGNMENT_LEFT, int(item_w - sw_sz), fsize, txt_col)
			leg_x += item_w
