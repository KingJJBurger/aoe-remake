extends RefCounted

## Requests are synchronous. The coordinator handles transitions, while
## dialogs register themselves here and share the same visibility query.
signal screen_requested(screen: int)
signal backdrop_requested
signal close_requested
signal map_sync_requested
signal center_requested
signal skirmish_requested
signal confinement_requested

var layer: CanvasLayer
var modals: Array[Control] = []
var base_sizes: Dictionary = {}


func any_modal_open() -> bool:
	for modal in modals:
		if modal.visible:
			return true
	return false


func make_modal_panel(half_w: float, half_h: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.visible = false
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -half_w
	p.offset_right = half_w
	p.offset_top = -half_h
	p.offset_bottom = half_h
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.09, 0.08, 0.96)
	sb.border_color = Color(0.76, 0.62, 0.34, 1.0)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	p.add_theme_stylebox_override("panel", sb)
	p.visibility_changed.connect(backdrop_requested.emit)
	modals.append(p)
	base_sizes[p] = Vector2(half_w, half_h)
	layer.add_child(p)
	return p
