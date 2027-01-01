class_name UiThemeManager
extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")

## Strictly separated, modular UI Theme builder for Age of Empires 1 Remake.
## Guarantees zero theme bleed between Original 1997 Sandstone and Modern Dark (0 A.D. / HQ / Pixel):
## - Complete styling for Button, OptionButton, MenuButton, PopupMenu, CheckButton, LineEdit,
##   ItemList, TabContainer, PanelContainer, Label, RichTextLabel, ProgressBar, Tooltip,
##   VScrollBar and HScrollBar (including carved 1997 Sandstone scrollbars!).
## - Authentic 1997 Hover Feedback: exact uniform absolute-pixel outward expansion (+3px on all
##   4 sides) via StyleBox expand_margin — zero brightness change, zero text distortion!
## - Centralized Red-Green Colorblindness (Deuteranopia / Protanopia) palette helpers.

const HOVER_EXPAND_PX := 3.0


static func make_flat(bg: Color, border: Color, border_w: int = 2, pad_x: int = 10, pad_y: int = 5, radius: int = 4, expand_px: float = 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if expand_px > 0.0:
		sb.expand_margin_left = expand_px
		sb.expand_margin_right = expand_px
		sb.expand_margin_top = expand_px
		sb.expand_margin_bottom = expand_px
	return sb


static func make_tex(tex: Texture2D, mod: Color, margin: int = 5, pad_x: int = 10, pad_y: int = 5, expand_px: float = 0.0) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.modulate_color = mod
	sb.set_texture_margin_all(margin)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if expand_px > 0.0:
		sb.expand_margin_left = expand_px
		sb.expand_margin_right = expand_px
		sb.expand_margin_top = expand_px
		sb.expand_margin_bottom = expand_px
	return sb


static func build_theme(is_sandstone: bool, hud_zoom: float, is_touch: bool, theme_loader: ThemeLoader) -> Dictionary:
	if is_sandstone:
		return _build_1997_sandstone_theme(hud_zoom, is_touch, theme_loader)
	return _build_modern_dark_theme(hud_zoom, is_touch)


static func _build_1997_sandstone_theme(hud_zoom: float, is_touch: bool, theme_loader: ThemeLoader) -> Dictionary:
	var th := Theme.new()
	# Unified baseline font size across ALL modals, popups, HUDs & startscreen (>= 16px on desktop, scaled by hud_zoom!)
	var base_fs := int(round((17.0 if is_touch else 16.0) * hud_zoom))
	th.default_font_size = base_fs

	var font_col := Color(0.06, 0.03, 0.01)
	var font_dim := Color(0.32, 0.24, 0.15)
	var accent_col := Color(0.40, 0.26, 0.11, 1.0)
	var b_tex := theme_loader.get_hud_texture("hud_btn_1997") if theme_loader != null else null
	var bp_tex := theme_loader.get_hud_texture("hud_btn_1997_pressed") if theme_loader != null else null

	# Warm bright sandstone dialog panel
	var panel_sb := make_flat(Color(0.91, 0.84, 0.69, 0.99), Color(0.38, 0.25, 0.11, 1.0), 3, 12, 12, 4)
	var inner_sb := make_flat(Color(0.96, 0.92, 0.81, 0.99), Color(0.44, 0.31, 0.15, 1.0), 2, 8, 5, 3)

	var btn_n: StyleBox
	var btn_h: StyleBox
	var btn_p: StyleBox
	var btn_f: StyleBox
	if b_tex != null:
		# Authentic 1997 design: hover has IDENTICAL brightness as normal, expanding uniformly by +3px on ALL sides!
		btn_n = make_tex(b_tex, Color(1.12, 1.08, 0.99, 1.0), 5, 10, 5, 0.0)
		btn_h = make_tex(b_tex, Color(1.12, 1.08, 0.99, 1.0), 5, 10, 5, HOVER_EXPAND_PX)
		btn_f = make_tex(b_tex, Color(1.12, 1.08, 0.99, 1.0), 5, 10, 5, 0.0)
		btn_p = make_tex(bp_tex if bp_tex != null else b_tex, Color(0.94, 0.88, 0.78, 1.0), 5, 10, 5, 0.0)
	else:
		btn_n = make_flat(Color(0.88, 0.79, 0.60, 0.99), accent_col, 2, 10, 5, 3, 0.0)
		btn_h = make_flat(Color(0.88, 0.79, 0.60, 0.99), accent_col, 2, 10, 5, 3, HOVER_EXPAND_PX)
		btn_f = btn_n
		btn_p = make_flat(Color(0.76, 0.66, 0.48, 1.0), Color(0.28, 0.18, 0.08, 1.0), 2, 10, 5, 3, 0.0)
	var btn_dis := make_flat(Color(0.74, 0.68, 0.56, 0.72), Color(0.46, 0.38, 0.26, 0.70), 1, 10, 5, 3)

	for cls in ["Button", "OptionButton", "MenuButton"]:
		th.set_stylebox("normal", cls, btn_n)
		th.set_stylebox("hover", cls, btn_h)
		th.set_stylebox("pressed", cls, btn_p)
		th.set_stylebox("hover_pressed", cls, btn_p)
		th.set_stylebox("focus", cls, btn_f)
		th.set_stylebox("disabled", cls, btn_dis)
		th.set_color("font_color", cls, font_col)
		th.set_color("font_hover_color", cls, font_col)
		th.set_color("font_pressed_color", cls, font_col)
		th.set_color("font_hover_pressed_color", cls, font_col)
		th.set_color("font_focus_color", cls, font_col)
		th.set_color("font_disabled_color", cls, font_dim)
		th.set_font_size("font_size", cls, base_fs)
	# Modular TextToggleButton variation: state is shown strictly via "AN"/"AUS" text (never permanently sunken!)
	th.set_type_variation("TextToggleButton", "Button")
	th.set_stylebox("normal", "TextToggleButton", btn_n)
	th.set_stylebox("hover", "TextToggleButton", btn_h)
	th.set_stylebox("pressed", "TextToggleButton", btn_n)
	th.set_stylebox("hover_pressed", "TextToggleButton", btn_h)
	th.set_stylebox("focus", "TextToggleButton", btn_f)
	th.set_stylebox("disabled", "TextToggleButton", btn_dis)
	th.set_color("font_color", "TextToggleButton", font_col)
	th.set_color("font_hover_color", "TextToggleButton", font_col)
	th.set_color("font_pressed_color", "TextToggleButton", font_col)
	th.set_color("font_hover_pressed_color", "TextToggleButton", font_col)
	th.set_color("font_focus_color", "TextToggleButton", font_col)
	th.set_color("font_disabled_color", "TextToggleButton", font_dim)
	th.set_font_size("font_size", "TextToggleButton", base_fs)
	for cls in ["CheckButton", "CheckBox"]:
		th.set_stylebox("normal", cls, btn_n)
		th.set_stylebox("hover", cls, btn_h)
		th.set_stylebox("pressed", cls, btn_n)
		th.set_stylebox("hover_pressed", cls, btn_h)
		th.set_stylebox("focus", cls, btn_f)
		th.set_stylebox("disabled", cls, btn_dis)
		th.set_color("font_color", cls, font_col)
		th.set_color("font_hover_color", cls, font_col)
		th.set_color("font_pressed_color", cls, font_col)
		th.set_color("font_hover_pressed_color", cls, font_col)
		th.set_color("font_focus_color", cls, font_col)
		th.set_color("font_disabled_color", cls, font_dim)
		th.set_font_size("font_size", cls, base_fs)

	# PopupMenu (OptionButton dropdowns!) strictly matching 1997 Sandstone
	var pop_panel := make_flat(Color(0.93, 0.87, 0.73, 0.99), Color(0.36, 0.24, 0.10, 1.0), 2, 6, 6, 3)
	var pop_hover := make_flat(Color(0.78, 0.67, 0.47, 1.0), Color(0.36, 0.24, 0.10, 1.0), 1, 6, 4, 2)
	var pop_sep := StyleBoxLine.new()
	pop_sep.color = Color(0.50, 0.38, 0.22, 0.85)
	pop_sep.thickness = 1
	th.set_stylebox("panel", "PopupMenu", pop_panel)
	th.set_stylebox("hover", "PopupMenu", pop_hover)
	th.set_stylebox("separator", "PopupMenu", pop_sep)
	th.set_color("font_color", "PopupMenu", font_col)
	th.set_color("font_hover_color", "PopupMenu", Color(0.02, 0.01, 0.0))
	th.set_color("font_disabled_color", "PopupMenu", font_dim)
	th.set_color("font_accelerator_color", "PopupMenu", Color(0.36, 0.22, 0.08))
	th.set_font_size("font_size", "PopupMenu", int(round((18.0 if is_touch else 16.0) * hud_zoom)))

	# Authentic 1997 Carved Sandstone Scrollbars (tactile 14px VScrollBar & HScrollBar!)
	var vsb_track := make_flat(Color(0.46, 0.36, 0.23, 0.98), Color(0.22, 0.14, 0.06, 1.0), 2, 7, 2, 2)
	var hsb_track := make_flat(Color(0.46, 0.36, 0.23, 0.98), Color(0.22, 0.14, 0.06, 1.0), 2, 2, 7, 2)
	var vsb_grab: StyleBox
	var vsb_grab_hi: StyleBox
	var vsb_grab_pr: StyleBox
	var hsb_grab: StyleBox
	var hsb_grab_hi: StyleBox
	var hsb_grab_pr: StyleBox
	if b_tex != null:
		vsb_grab = make_tex(b_tex, Color(1.10, 1.04, 0.94, 1.0), 4, 6, 4, 0.0)
		vsb_grab_hi = make_tex(b_tex, Color(1.10, 1.04, 0.94, 1.0), 4, 6, 4, 1.5)
		vsb_grab_pr = make_tex(bp_tex if bp_tex != null else b_tex, Color(0.92, 0.85, 0.72, 1.0), 4, 6, 4, 0.0)
		hsb_grab = make_tex(b_tex, Color(1.10, 1.04, 0.94, 1.0), 4, 4, 6, 0.0)
		hsb_grab_hi = make_tex(b_tex, Color(1.10, 1.04, 0.94, 1.0), 4, 4, 6, 1.5)
		hsb_grab_pr = make_tex(bp_tex if bp_tex != null else b_tex, Color(0.92, 0.85, 0.72, 1.0), 4, 4, 6, 0.0)
	else:
		vsb_grab = make_flat(Color(0.88, 0.78, 0.58, 1.0), Color(0.28, 0.18, 0.08, 1.0), 2, 6, 4, 2)
		vsb_grab_hi = make_flat(Color(0.88, 0.78, 0.58, 1.0), Color(0.24, 0.15, 0.06, 1.0), 2, 6, 4, 2, 1.5)
		vsb_grab_pr = make_flat(Color(0.74, 0.63, 0.44, 1.0), Color(0.22, 0.14, 0.05, 1.0), 2, 6, 4, 2)
		hsb_grab = make_flat(Color(0.88, 0.78, 0.58, 1.0), Color(0.28, 0.18, 0.08, 1.0), 2, 4, 6, 2)
		hsb_grab_hi = make_flat(Color(0.88, 0.78, 0.58, 1.0), Color(0.24, 0.15, 0.06, 1.0), 2, 4, 6, 2, 1.5)
		hsb_grab_pr = make_flat(Color(0.74, 0.63, 0.44, 1.0), Color(0.22, 0.14, 0.05, 1.0), 2, 4, 6, 2)
	th.set_stylebox("scroll", "VScrollBar", vsb_track)
	th.set_stylebox("scroll_focus", "VScrollBar", vsb_track)
	th.set_stylebox("grabber", "VScrollBar", vsb_grab)
	th.set_stylebox("grabber_highlight", "VScrollBar", vsb_grab_hi)
	th.set_stylebox("grabber_pressed", "VScrollBar", vsb_grab_pr)
	th.set_stylebox("scroll", "HScrollBar", hsb_track)
	th.set_stylebox("scroll_focus", "HScrollBar", hsb_track)
	th.set_stylebox("grabber", "HScrollBar", hsb_grab)
	th.set_stylebox("grabber_highlight", "HScrollBar", hsb_grab_hi)
	th.set_stylebox("grabber_pressed", "HScrollBar", hsb_grab_pr)

	# Inputs, Lists, Tabs, Labels, Tooltips
	th.set_stylebox("normal", "LineEdit", inner_sb)
	th.set_stylebox("focus", "LineEdit", make_flat(Color(0.99, 0.96, 0.88, 1.0), Color(0.56, 0.36, 0.12, 1.0), 2, 8, 5, 3))
	th.set_color("font_color", "LineEdit", font_col)
	th.set_color("font_placeholder_color", "LineEdit", font_dim)
	th.set_color("caret_color", "LineEdit", font_col)

	var list_hover := make_flat(Color(0.84, 0.74, 0.54, 1.0), Color(0.36, 0.24, 0.10, 1.0), 1, 6, 4, 2)
	var list_sel := make_flat(Color(0.76, 0.63, 0.40, 1.0), Color(0.30, 0.19, 0.07, 1.0), 2, 6, 4, 2)
	var list_sel_hover := make_flat(Color(0.72, 0.58, 0.35, 1.0), Color(0.24, 0.14, 0.05, 1.0), 2, 6, 4, 2)
	th.set_stylebox("panel", "ItemList", inner_sb)
	th.set_stylebox("hovered", "ItemList", list_hover)
	th.set_stylebox("selected", "ItemList", list_sel)
	th.set_stylebox("selected_focus", "ItemList", list_sel)
	th.set_stylebox("hovered_selected", "ItemList", list_sel_hover)
	th.set_stylebox("hovered_selected_focus", "ItemList", list_sel_hover)
	th.set_color("font_color", "ItemList", font_col)
	th.set_color("font_hovered_color", "ItemList", Color(0.02, 0.01, 0.0))
	th.set_color("font_selected_color", "ItemList", Color(0.02, 0.01, 0.0))
	th.set_color("font_hovered_selected_color", "ItemList", Color(0.02, 0.01, 0.0))

	th.set_stylebox("panel", "PanelContainer", panel_sb)
	th.set_stylebox("tab_selected", "TabContainer", btn_p)
	th.set_stylebox("tab_unselected", "TabContainer", btn_n)
	th.set_stylebox("tab_hovered", "TabContainer", btn_h)
	th.set_stylebox("panel", "TabContainer", inner_sb)
	th.set_color("font_selected_color", "TabContainer", font_col)
	th.set_color("font_unselected_color", "TabContainer", font_dim)
	th.set_color("font_hovered_color", "TabContainer", font_col)

	th.set_stylebox("panel", "TooltipPanel", make_flat(Color(0.95, 0.89, 0.75, 0.99), Color(0.36, 0.24, 0.10, 1.0), 2, 10, 6, 4))
	th.set_color("font_color", "TooltipLabel", font_col)
	th.set_font_size("font_size", "TooltipLabel", int(round(16.0 * hud_zoom)))

	th.set_color("font_color", "Label", font_col)
	th.set_color("default_color", "RichTextLabel", font_col)
	th.set_font_size("font_size", "Label", base_fs)
	th.set_font_size("font_size", "LineEdit", base_fs)
	th.set_font_size("font_size", "ItemList", base_fs)
	th.set_font_size("font_size", "TabContainer", base_fs)
	th.set_font_size("font_size", "TabBar", base_fs)
	th.set_font_size("normal_font_size", "RichTextLabel", base_fs)
	th.set_font_size("bold_font_size", "RichTextLabel", base_fs)

	return {"theme": th, "panel_sb": panel_sb, "inner_sb": inner_sb, "btn_n": btn_n, "btn_h": btn_h, "btn_p": btn_p}


static func _build_modern_dark_theme(hud_zoom: float, is_touch: bool) -> Dictionary:
	var th := Theme.new()
	var base_fs := int(round((17.0 if is_touch else 16.0) * hud_zoom))
	th.default_font_size = base_fs

	var font_col := Color(0.96, 0.92, 0.84)
	var font_dim := Color(0.58, 0.54, 0.48)
	var accent_col := Color(0.82, 0.66, 0.34, 1.0)

	var panel_sb := make_flat(Color(0.10, 0.088, 0.072, 0.97), accent_col, 2, 12, 12, 6)
	var inner_sb := make_flat(Color(0.065, 0.058, 0.050, 0.98), Color(0.56, 0.44, 0.24, 0.95), 2, 8, 5, 4)
	var btn_n := make_flat(Color(0.17, 0.14, 0.11, 0.96), Color(0.70, 0.56, 0.30, 0.95), 2, 10, 6, 4)
	var btn_h := make_flat(Color(0.27, 0.21, 0.15, 0.98), Color(0.96, 0.80, 0.40, 1.0), 2, 10, 6, 4)
	var btn_p := make_flat(Color(0.36, 0.28, 0.16, 1.0), Color(1.0, 0.88, 0.48, 1.0), 2, 10, 6, 4)
	var btn_dis := make_flat(Color(0.14, 0.13, 0.12, 0.62), Color(0.36, 0.32, 0.26, 0.65), 1, 10, 6, 4)

	for cls in ["Button", "OptionButton", "MenuButton", "CheckButton", "CheckBox"]:
		th.set_stylebox("normal", cls, btn_n)
		th.set_stylebox("hover", cls, btn_h)
		th.set_stylebox("pressed", cls, btn_p)
		th.set_stylebox("hover_pressed", cls, btn_p)
		th.set_stylebox("focus", cls, btn_h)
		th.set_stylebox("disabled", cls, btn_dis)
		th.set_color("font_color", cls, font_col)
		th.set_color("font_hover_color", cls, Color(1.0, 0.98, 0.90))
		th.set_color("font_pressed_color", cls, Color(1.0, 0.95, 0.78))
		th.set_color("font_hover_pressed_color", cls, Color(1.0, 0.95, 0.78))
		th.set_color("font_focus_color", cls, font_col)
		th.set_color("font_disabled_color", cls, font_dim)
		th.set_font_size("font_size", cls, base_fs)
	th.set_type_variation("TextToggleButton", "Button")
	th.set_stylebox("normal", "TextToggleButton", btn_n)
	th.set_stylebox("hover", "TextToggleButton", btn_h)
	th.set_stylebox("pressed", "TextToggleButton", btn_n)
	th.set_stylebox("hover_pressed", "TextToggleButton", btn_h)
	th.set_stylebox("focus", "TextToggleButton", btn_h)
	th.set_stylebox("disabled", "TextToggleButton", btn_dis)
	th.set_color("font_color", "TextToggleButton", font_col)
	th.set_color("font_hover_color", "TextToggleButton", Color(1.0, 0.98, 0.90))
	th.set_color("font_pressed_color", "TextToggleButton", font_col)
	th.set_color("font_hover_pressed_color", "TextToggleButton", Color(1.0, 0.98, 0.90))
	th.set_color("font_focus_color", "TextToggleButton", font_col)
	th.set_color("font_disabled_color", "TextToggleButton", font_dim)
	th.set_font_size("font_size", "TextToggleButton", base_fs)

	# PopupMenu (OptionButton dropdowns!) strictly matching Modern Dark
	var pop_panel := make_flat(Color(0.11, 0.095, 0.078, 0.99), accent_col, 2, 6, 6, 4)
	var pop_hover := make_flat(Color(0.28, 0.22, 0.14, 1.0), Color(0.94, 0.78, 0.38, 1.0), 1, 6, 4, 3)
	var pop_sep := StyleBoxLine.new()
	pop_sep.color = Color(0.45, 0.36, 0.22, 0.75)
	pop_sep.thickness = 1
	th.set_stylebox("panel", "PopupMenu", pop_panel)
	th.set_stylebox("hover", "PopupMenu", pop_hover)
	th.set_stylebox("separator", "PopupMenu", pop_sep)
	th.set_color("font_color", "PopupMenu", font_col)
	th.set_color("font_hover_color", "PopupMenu", Color(1.0, 0.96, 0.80))
	th.set_color("font_disabled_color", "PopupMenu", font_dim)
	th.set_font_size("font_size", "PopupMenu", int(round((18.0 if is_touch else 16.0) * hud_zoom)))

	# Modern Dark Scrollbars (VScrollBar & HScrollBar)
	var sb_track := make_flat(Color(0.06, 0.055, 0.048, 0.95), Color(0.28, 0.22, 0.14, 0.90), 1, 2, 2, 3)
	var sb_grab := make_flat(Color(0.44, 0.35, 0.20, 0.96), Color(0.76, 0.60, 0.32, 0.95), 1, 3, 3, 3)
	var sb_grab_hi := make_flat(Color(0.62, 0.49, 0.26, 1.0), Color(0.95, 0.80, 0.42, 1.0), 1, 3, 3, 3)
	var sb_grab_pr := make_flat(Color(0.76, 0.60, 0.30, 1.0), Color(1.0, 0.88, 0.50, 1.0), 1, 3, 3, 3)
	for scls in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", scls, sb_track)
		th.set_stylebox("scroll_focus", scls, sb_track)
		th.set_stylebox("grabber", scls, sb_grab)
		th.set_stylebox("grabber_highlight", scls, sb_grab_hi)
		th.set_stylebox("grabber_pressed", scls, sb_grab_pr)

	th.set_stylebox("normal", "LineEdit", inner_sb)
	th.set_stylebox("focus", "LineEdit", btn_h)
	th.set_color("font_color", "LineEdit", font_col)
	th.set_color("font_placeholder_color", "LineEdit", font_dim)
	th.set_color("caret_color", "LineEdit", Color(1.0, 0.88, 0.48))

	var dk_list_hover := make_flat(Color(0.24, 0.19, 0.13, 0.98), Color(0.78, 0.62, 0.32, 0.95), 1, 6, 4, 2)
	var dk_list_sel := make_flat(Color(0.32, 0.24, 0.13, 1.0), Color(0.94, 0.78, 0.38, 1.0), 2, 6, 4, 2)
	var dk_list_sel_hover := make_flat(Color(0.38, 0.29, 0.15, 1.0), Color(1.0, 0.86, 0.46, 1.0), 2, 6, 4, 2)
	th.set_stylebox("panel", "ItemList", inner_sb)
	th.set_stylebox("hovered", "ItemList", dk_list_hover)
	th.set_stylebox("selected", "ItemList", dk_list_sel)
	th.set_stylebox("selected_focus", "ItemList", dk_list_sel)
	th.set_stylebox("hovered_selected", "ItemList", dk_list_sel_hover)
	th.set_stylebox("hovered_selected_focus", "ItemList", dk_list_sel_hover)
	th.set_color("font_color", "ItemList", font_col)
	th.set_color("font_hovered_color", "ItemList", Color(1.0, 0.97, 0.88))
	th.set_color("font_selected_color", "ItemList", Color(1.0, 0.96, 0.82))
	th.set_color("font_hovered_selected_color", "ItemList", Color(1.0, 0.99, 0.90))

	th.set_stylebox("panel", "PanelContainer", panel_sb)
	th.set_stylebox("tab_selected", "TabContainer", btn_p)
	th.set_stylebox("tab_unselected", "TabContainer", btn_n)
	th.set_stylebox("tab_hovered", "TabContainer", btn_h)
	th.set_stylebox("panel", "TabContainer", inner_sb)
	th.set_color("font_selected_color", "TabContainer", font_col)
	th.set_color("font_unselected_color", "TabContainer", font_dim)
	th.set_color("font_hovered_color", "TabContainer", Color(1.0, 0.96, 0.84))

	th.set_stylebox("panel", "TooltipPanel", make_flat(Color(0.09, 0.08, 0.065, 0.97), accent_col, 2, 10, 6, 4))
	th.set_color("font_color", "TooltipLabel", font_col)
	th.set_font_size("font_size", "TooltipLabel", int(round(16.0 * hud_zoom)))

	th.set_color("font_color", "Label", font_col)
	th.set_color("default_color", "RichTextLabel", font_col)
	th.set_font_size("font_size", "Label", base_fs)
	th.set_font_size("font_size", "LineEdit", base_fs)
	th.set_font_size("font_size", "ItemList", base_fs)
	th.set_font_size("font_size", "TabContainer", base_fs)
	th.set_font_size("font_size", "TabBar", base_fs)
	th.set_font_size("normal_font_size", "RichTextLabel", base_fs)
	th.set_font_size("bold_font_size", "RichTextLabel", base_fs)

	return {"theme": th, "panel_sb": panel_sb, "inner_sb": inner_sb, "btn_n": btn_n, "btn_h": btn_h, "btn_p": btn_p}


## Removes any stale direct StyleBox/Color overrides on buttons inside a tree so switching themes
## never leaks 1997 sandstone pressed/focus states into Modern Dark (or vice versa)!
static func clear_stale_control_overrides(node: Node) -> void:
	if node is BaseButton:
		var b := node as BaseButton
		if not b.has_meta("_keep_custom_style"):
			for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
				b.remove_theme_stylebox_override(st)
			for col in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
				b.remove_theme_color_override(col)
			b.scale = Vector2.ONE
		if b is OptionButton:
			var pop := (b as OptionButton).get_popup()
			if pop != null:
				pop.theme = null
	for ch in node.get_children():
		clear_stale_control_overrides(ch)


## Wires the authentic UI click SFX once to every interactive UI control under `root`
## (Buttons, OptionButtons, Tabs, ItemLists). Skips any node carrying `_no_auto_ui_sfx`.
static func wire_button_click_sfx(node: Node, play_cb: Callable) -> void:
	if node.has_meta("_no_auto_ui_sfx"):
		return
	if node is BaseButton and not node.has_meta("_ui_sfx_wired"):
		node.set_meta("_ui_sfx_wired", true)
		(node as BaseButton).pressed.connect(play_cb)
		if node is OptionButton:
			(node as OptionButton).item_selected.connect(func(_idx: int) -> void: play_cb.call())
	elif node is TabContainer and not node.has_meta("_ui_sfx_wired"):
		node.set_meta("_ui_sfx_wired", true)
		(node as TabContainer).tab_clicked.connect(func(_tab: int) -> void: play_cb.call())
	elif node is TabBar and not node.has_meta("_ui_sfx_wired"):
		node.set_meta("_ui_sfx_wired", true)
		(node as TabBar).tab_clicked.connect(func(_tab: int) -> void: play_cb.call())
	elif node is ItemList and not node.has_meta("_ui_sfx_wired"):
		node.set_meta("_ui_sfx_wired", true)
		(node as ItemList).item_selected.connect(func(_idx: int) -> void: play_cb.call())
	for ch in node.get_children():
		wire_button_click_sfx(ch, play_cb)


# ---------------------------------------------------------------------------
# Unified Modular Text Toggle Buttons ("<Label>: AN" / "<Label>: AUS")
# ---------------------------------------------------------------------------

## Creates a theme-unified text toggle button (no legacy switch icon — always shows "AN" / "AUS" in text!).
## Works identically across Settings, Multiplayer, Playlists, and both 1997 Sandstone & Modern Dark themes.
static func create_toggle_button(prefix: String, initial_on: bool, on_changed: Callable = Callable(), tip: String = "") -> Button:
	var btn := Button.new()
	btn.toggle_mode = true
	btn.theme_type_variation = &"TextToggleButton"
	btn.set_meta("_toggle_prefix", prefix)
	btn.set_pressed_no_signal(initial_on)
	refresh_toggle_text(btn)
	if not tip.is_empty():
		btn.tooltip_text = tip
	btn.toggled.connect(func(pressed: bool) -> void:
		refresh_toggle_text(btn)
		if on_changed.is_valid():
			on_changed.call(pressed)
	)
	return btn


static func set_toggle_state(btn: Button, is_on: bool, emit_signal: bool = false) -> void:
	if btn == null:
		return
	if emit_signal:
		btn.button_pressed = is_on
	else:
		btn.set_pressed_no_signal(is_on)
	refresh_toggle_text(btn)


static func refresh_toggle_text(btn: Button) -> void:
	if btn == null:
		return
	var prefix := L10n.t(str(btn.get_meta("_l10n_toggle"))) if btn.has_meta("_l10n_toggle") else str(btn.get_meta("_toggle_prefix", ""))
	var state_txt := L10n.t("common.on") if btn.button_pressed else L10n.t("common.off")
	if prefix.is_empty():
		btn.text = state_txt
	else:
		btn.text = "%s: %s" % [prefix, state_txt]


# ---------------------------------------------------------------------------
# Colorblind-Safe (Red-Green Deuteranopia / Protanopia) Semantic Palette
# ---------------------------------------------------------------------------

static func unaffordable_border(is_sandstone: bool, colorblind: bool) -> Color:
	if colorblind:
		# High-contrast vivid Cobalt / Electric Cyan-Blue instead of Red!
		return Color(0.05, 0.36, 0.88, 1.0) if is_sandstone else Color(0.18, 0.72, 1.0, 1.0)
	return Color(0.72, 0.16, 0.10, 1.0) if is_sandstone else Color(0.88, 0.28, 0.20, 1.0)


static func unaffordable_bg(is_sandstone: bool, colorblind: bool) -> Color:
	if colorblind:
		return Color(0.76, 0.86, 0.97, 0.97) if is_sandstone else Color(0.09, 0.20, 0.34, 0.95)
	return Color(0.88, 0.70, 0.60, 0.97) if is_sandstone else Color(0.28, 0.12, 0.10, 0.94)


static func unaffordable_badge(colorblind: bool) -> Color:
	return Color(0.24, 0.78, 1.0, 1.0) if colorblind else Color(1.0, 0.32, 0.24, 1.0)


static func status_ok_color(is_sandstone: bool, colorblind: bool) -> Color:
	if colorblind:
		return Color(0.04, 0.35, 0.76, 1.0) if is_sandstone else Color(0.32, 0.80, 1.0, 1.0)
	return Color(0.06, 0.44, 0.14, 1.0) if is_sandstone else Color(0.42, 0.96, 0.52, 1.0)


static func status_danger_color(is_sandstone: bool, colorblind: bool) -> Color:
	if colorblind:
		return Color(0.68, 0.30, 0.0, 1.0) if is_sandstone else Color(1.0, 0.68, 0.16, 1.0)
	return Color(0.64, 0.06, 0.03, 1.0) if is_sandstone else Color(1.0, 0.46, 0.38, 1.0)


static func hp_bar_color(ratio: float, colorblind: bool) -> Color:
	if colorblind:
		if ratio > 0.5:
			return Color(0.12, 0.62, 0.96, 1.0)
		elif ratio > 0.25:
			return Color(0.95, 0.82, 0.22, 1.0)
		return Color(0.96, 0.46, 0.08, 1.0)
	if ratio > 0.5:
		return Color(0.22, 0.84, 0.28, 1.0)
	elif ratio > 0.25:
		return Color(0.96, 0.74, 0.18, 1.0)
	return Color(0.94, 0.24, 0.18, 1.0)


# ---------------------------------------------------------------------------
# Native Touch Scrolling Helper (applies to every ScrollContainer subtree)
# ---------------------------------------------------------------------------

static func _configure_touch_scroll_node(node: Node) -> void:
	if node == null or node is ScrollBar or node is ScrollContainer:
		return
	if node is Control:
		var c := node as Control
		if c.mouse_filter == Control.MOUSE_FILTER_STOP:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
		if c is BaseButton:
			(c as BaseButton).action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	if not node.has_meta("_touch_scroll_child_hook"):
		node.set_meta("_touch_scroll_child_hook", true)
		node.child_entered_tree.connect(_configure_touch_scroll_node)
	for ch in node.get_children():
		_configure_touch_scroll_node(ch)


static func enable_touch_scroll(root: Node, is_touch: bool = true) -> void:
	if not is_touch or root == null:
		return
	if root is ScrollContainer:
		var sc := root as ScrollContainer
		sc.scroll_deadzone = 16
		if not sc.has_meta("_touch_scroll_wired"):
			sc.set_meta("_touch_scroll_wired", true)
			sc.child_entered_tree.connect(_configure_touch_scroll_node)
		for ch in sc.get_children():
			_configure_touch_scroll_node(ch)
		return
	for ch in root.get_children():
		enable_touch_scroll(ch, is_touch)
