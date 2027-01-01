class_name ClassicSlider
extends Control

## Minecraft-inspired recessed dark button-slider with bright raised button thumb
## and centered text label, adapted to both AoE 1997 Sandstone and Modern Dark themes.

signal value_changed(new_value: float)
signal drag_ended(final_value: float)

var min_value: float = 0.0
var max_value: float = 1.0
var step: float = 0.05
var value: float = 0.5
var label_prefix: String = ""
var value_formatter: Callable = Callable()
var is_sandstone: bool = true

var _dragging: bool = false
var _hovered: bool = false
var _drag_changed: bool = false
var _touch_pending: bool = false
var _touch_id: int = -1
var _touch_start: Vector2 = Vector2.ZERO


func _init() -> void:
	custom_minimum_size = Vector2(180, 32)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL


func set_value_no_signal(v: float) -> void:
	value = _snap(v)
	queue_redraw()


func set_theme_style(sandstone: bool, ui_scale: float = 1.0) -> void:
	is_sandstone = sandstone
	var sc := clampf(ui_scale, 0.60, 3.00)
	custom_minimum_size = Vector2(180.0, roundf(34.0 * sc))
	queue_redraw()


func _snap(v: float) -> float:
	var c := clampf(v, min_value, max_value)
	if step > 0.0:
		c = min_value + roundf((c - min_value) / step) * step
		c = clampf(c, min_value, max_value)
	return c


func _ratio() -> float:
	var span := maxf(max_value - min_value, 0.0001)
	return clampf((value - min_value) / span, 0.0, 1.0)


func _display_text() -> String:
	var val_str := ""
	if value_formatter.is_valid():
		val_str = str(value_formatter.call(value))
	else:
		val_str = "%d%%" % int(round(_ratio() * 100.0))
	if label_prefix.is_empty():
		return val_str
	return "%s: %s" % [label_prefix, val_str]


func _update_from_x(local_x: float) -> void:
	var thumb_w := clampf(size.y * 0.48, 12.0, 34.0)
	var usable := maxf(size.x - thumb_w, 1.0)
	var t := clampf((local_x - thumb_w * 0.5) / usable, 0.0, 1.0)
	var nv := _snap(min_value + t * (max_value - min_value))
	if absf(nv - value) > 0.0001:
		value = nv
		_drag_changed = true
		value_changed.emit(value)
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_changed = false
				_update_from_x(mb.position.x)
				accept_event()
			elif _dragging:
				_dragging = false
				_update_from_x(mb.position.x)
				drag_ended.emit(value)
				queue_redraw()
				accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_update_from_x(mm.position.x)
		accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			# Defer claiming the touch until we know whether the user swipes horizontally (slider)
			# or vertically (parent ScrollContainer)!
			_touch_pending = true
			_touch_id = st.index
			_touch_start = st.position
			_dragging = false
			_drag_changed = false
		elif st.index == _touch_id:
			if _touch_pending:
				_touch_pending = false
				_touch_id = -1
				_update_from_x(st.position.x)
				drag_ended.emit(value)
				queue_redraw()
				accept_event()
			elif _dragging:
				_dragging = false
				_touch_id = -1
				_update_from_x(st.position.x)
				drag_ended.emit(value)
				queue_redraw()
				accept_event()
			else:
				_touch_id = -1
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index != _touch_id:
			return
		if _touch_pending:
			var dx := absf(sd.position.x - _touch_start.x)
			var dy := absf(sd.position.y - _touch_start.y)
			if dy > 10.0 and dy > dx * 1.15:
				# Vertical swipe -> hand over to parent ScrollContainer without accepting!
				_touch_pending = false
				_dragging = false
				_touch_id = -1
				return
			if dx > 10.0 and dx >= dy:
				_touch_pending = false
				_dragging = true
				_drag_changed = false
				_update_from_x(sd.position.x)
				accept_event()
		elif _dragging:
			_update_from_x(sd.position.x)
			accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovered = true
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = false
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if rect.size.x < 4.0 or rect.size.y < 4.0:
		return

	# Minecraft-style recessed darker button track + bright raised button thumb
	var track_bg: Color
	var track_border: Color
	var track_inner_dark: Color
	var thumb_bg: Color
	var thumb_hi: Color
	var thumb_lo: Color
	var thumb_border: Color
	var text_col: Color
	var shadow_col: Color

	if is_sandstone:
		track_bg = Color(0.34, 0.26, 0.16, 0.98)
		track_border = Color(0.14, 0.09, 0.04, 1.0)
		track_inner_dark = Color(0.22, 0.16, 0.09, 0.95)
		thumb_bg = Color(0.90, 0.80, 0.61, 1.0)
		thumb_hi = Color(0.99, 0.94, 0.82, 1.0)
		thumb_lo = Color(0.55, 0.42, 0.25, 1.0)
		thumb_border = Color(0.18, 0.11, 0.04, 1.0)
		text_col = Color(0.99, 0.95, 0.85, 1.0)
		shadow_col = Color(0.08, 0.04, 0.01, 0.92)
	else:
		track_bg = Color(0.09, 0.08, 0.07, 0.98)
		track_border = Color(0.46, 0.37, 0.20, 1.0)
		track_inner_dark = Color(0.04, 0.035, 0.03, 0.95)
		thumb_bg = Color(0.48, 0.38, 0.22, 1.0)
		thumb_hi = Color(0.84, 0.70, 0.40, 1.0)
		thumb_lo = Color(0.22, 0.16, 0.09, 1.0)
		thumb_border = Color(0.92, 0.78, 0.44, 1.0)
		text_col = Color(0.98, 0.95, 0.88, 1.0)
		shadow_col = Color(0.0, 0.0, 0.0, 0.92)

	# 1. Recessed darker track
	draw_rect(rect, track_bg, true)
	# Subtle recessed top/left inner shadow
	draw_rect(Rect2(2, 2, rect.size.x - 4, 2), track_inner_dark, true)
	draw_rect(Rect2(2, 2, 2, rect.size.y - 4), track_inner_dark, true)
	draw_rect(rect, track_border, false, 2.0)

	# 2. Raised button-styled thumb grabber
	var thumb_w := clampf(rect.size.y * 0.48, 12.0, 34.0)
	var tx := _ratio() * maxf(rect.size.x - thumb_w, 0.0)
	var trect := Rect2(tx, 0.0, thumb_w, rect.size.y)
	draw_rect(trect, thumb_bg, true)
	# 3D bevel highlight (top/left) & shadow (bottom/right)
	draw_rect(Rect2(trect.position.x + 2, trect.position.y + 2, trect.size.x - 4, 2), thumb_hi, true)
	draw_rect(Rect2(trect.position.x + 2, trect.position.y + 2, 2, trect.size.y - 4), thumb_hi, true)
	draw_rect(Rect2(trect.position.x + 2, trect.end.y - 4, trect.size.x - 4, 2), thumb_lo, true)
	draw_rect(Rect2(trect.end.x - 4, trect.position.y + 2, 2, trect.size.y - 4), thumb_lo, true)
	draw_rect(trect, thumb_border, false, 2.0)

	# 3. Centered crisp label text with drop shadow
	var font := get_theme_default_font()
	var fs := maxi(get_theme_default_font_size(), 13)
	if font != null:
		var txt := _display_text()
		var tsz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		var ascent := font.get_ascent(fs)
		var pos := Vector2((rect.size.x - tsz.x) * 0.5, (rect.size.y - tsz.y) * 0.5 + ascent)
		draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, shadow_col)
		draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, text_col)
