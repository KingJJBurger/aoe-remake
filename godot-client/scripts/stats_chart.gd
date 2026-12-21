class_name StatsChart
extends Control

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

	var pad_l := 52.0
	var pad_r := 18.0
	var pad_t := 24.0
	var pad_b := 36.0
	var plot_w := w - pad_l - pad_r
	var plot_h := h - pad_t - pad_b

	# Background & frame
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.045, 0.038, 0.96), true)
	draw_rect(Rect2(pad_l, pad_t, plot_w, plot_h), Color(0.09, 0.08, 0.065, 1.0), true)

	var font := ThemeDB.fallback_font
	var fsize := 11

	if timeline.is_empty():
		draw_string(font, Vector2(pad_l + 20.0, pad_t + plot_h * 0.5), "Noch keine Verlaufsdaten vorhanden (Proben alle 30 Sekunden).", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.78, 0.74, 0.64))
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
		draw_line(Vector2(pad_l, y), Vector2(pad_l + plot_w, y), Color(0.32, 0.28, 0.20, 0.50), 1.0)
		var val_lbl := str(int(round(max_v * frac)))
		draw_string(font, Vector2(6.0, y + 4.0), val_lbl, HORIZONTAL_ALIGNMENT_LEFT, int(pad_l - 10.0), fsize, Color(0.82, 0.78, 0.68))

	# Vertical time gridlines & X labels
	for ti in range(5):
		var frac := float(ti) / 4.0
		var x := pad_l + frac * plot_w
		draw_line(Vector2(x, pad_t), Vector2(x, pad_t + plot_h), Color(0.32, 0.28, 0.20, 0.40), 1.0)
		var secs := int(round(max_t * frac))
		var t_str := "%02d:%02d" % [secs / 60, secs % 60]
		draw_string(font, Vector2(x - 16.0, h - 14.0), t_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.82, 0.78, 0.68))

	# Plot each player polyline
	var leg_x := pad_l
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
			draw_polyline(pts, col, 2.4, true)
		elif pts.size() == 1:
			draw_circle(pts[0], 3.5, col)

		# Legend chip along top
		var pname := str(p.get("username", "P%d" % (pid + 1)))
		if pname.length() > 16:
			pname = pname.substr(0, 15) + "…"
		if leg_x + 115.0 < w:
			draw_rect(Rect2(leg_x, 6.0, 10.0, 10.0), col, true)
			draw_string(font, Vector2(leg_x + 14.0, 15.0), pname, HORIZONTAL_ALIGNMENT_LEFT, 105, 11, Color(0.95, 0.92, 0.84))
			leg_x += minf(122.0, float(pname.length()) * 7.2 + 26.0)
