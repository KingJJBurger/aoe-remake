class_name UiThemeProvider
extends RefCounted

## Centralized Light / Dark UI Theme Provider for Age of Empires 1 Remake.
## Knows for every asset pack / graphics theme whether its dialog & menu surfaces are
## Light (e.g. Original 1997 / Original 1997 HD sandstone parchment) or Dark (e.g. 0 A.D. Ancient,
## Enhanced HQ, Classic Pixel) and supplies high-contrast semantic text & surface colors across
## all menus, lobbies, editors, tooltips, and status panels.

enum Tone {
	DARK = 0,
	LIGHT = 1,
}

# Semantic text & UI roles
const ROLE_TEXT_PRIMARY := "text_primary"
const ROLE_TEXT_SECONDARY := "text_secondary"
const ROLE_TEXT_MUTED := "text_muted"
const ROLE_TEXT_HEADING := "text_heading"
const ROLE_TEXT_SUBHEADING := "text_subheading"
const ROLE_TEXT_ACCENT := "text_accent"
const ROLE_TEXT_INFO := "text_info"
const ROLE_TEXT_SUCCESS := "text_success"
const ROLE_TEXT_WARNING := "text_warning"
const ROLE_TEXT_DANGER := "text_danger"

# Menus and recessed cards stay dark even when dialogs use light sandstone.
# The HUD bar and tooltip instead follow the local civilization's material.
const ROLE_OVERLAY_HEADING := "overlay_heading"
const ROLE_OVERLAY_SUBHEADING := "overlay_subheading"
const ROLE_OVERLAY_PRIMARY := "overlay_primary"
const ROLE_OVERLAY_SECONDARY := "overlay_secondary"
const ROLE_OVERLAY_MUTED := "overlay_muted"
const ROLE_OVERLAY_INFO := "overlay_info"
const ROLE_OVERLAY_BADGE := "overlay_badge"
const ROLE_HEALTH_VALUE := "health_value"
const ROLE_HUD_ON_DARK := "hud_on_dark"
const ROLE_HUD_ON_LIGHT := "hud_on_light"

# Per-asset tone registry: defines whether each graphics asset pack uses a Light or Dark UI.
const DEFAULT_ASSET_TONES := {
	"original_1997": Tone.LIGHT,
	"original_1997_hd": Tone.LIGHT,
	"0ad_ancient": Tone.DARK,
	"enhanced_hq": Tone.DARK,
	"pixel_classic": Tone.DARK,
}

static var _registered_asset_tones: Dictionary = {}

var active_asset: String = "0ad_ancient"
var hud_style_override: String = "auto"
var tone: int = Tone.DARK
var colorblind: bool = false


## Allows registering or overriding the Light/Dark UI tone for an asset pack at runtime.
static func register_asset_tone(asset_key: String, is_light_theme: bool) -> void:
	_registered_asset_tones[asset_key] = Tone.LIGHT if is_light_theme else Tone.DARK


## Returns Tone.LIGHT or Tone.DARK for a given asset pack and optional HUD style override.
static func resolve_tone(asset_key: String, hud_style: String = "auto") -> int:
	if hud_style == "original_1997":
		return Tone.LIGHT
	if hud_style == "modern_dark":
		return Tone.DARK
	if _registered_asset_tones.has(asset_key):
		return int(_registered_asset_tones[asset_key])
	if DEFAULT_ASSET_TONES.has(asset_key):
		return int(DEFAULT_ASSET_TONES[asset_key])
	return Tone.DARK


static func resolve_is_light(asset_key: String, hud_style: String = "auto") -> bool:
	return resolve_tone(asset_key, hud_style) == Tone.LIGHT


## Returns true if the authentic 1997 in-game stone/wood HUD bar for `civ_name` is dark
## (Babylonian dark lions or Asian dark wood), false for bright Egyptian sandstone / Greek marble.
static func is_civ_hud_bar_dark(civ_name: String) -> bool:
	match civ_name:
		"Babylonian", "Hittite", "Persian", "Palmyran", "Shang", "Yamato", "Choson":
			return true
		_:
			return false


func sync_from(theme_loader, p_colorblind: bool = false) -> void:
	colorblind = p_colorblind
	if theme_loader != null:
		active_asset = theme_loader.active_theme
		hud_style_override = theme_loader.hud_style
	tone = resolve_tone(active_asset, hud_style_override)


func set_tone_direct(is_light_theme: bool, p_colorblind: bool = false) -> void:
	tone = Tone.LIGHT if is_light_theme else Tone.DARK
	colorblind = p_colorblind


func is_light() -> bool:
	return tone == Tone.LIGHT


func is_dark() -> bool:
	return tone == Tone.DARK


func tone_name() -> String:
	return "light" if is_light() else "dark"


## Returns the semantic Color for `role` adapted to the active Light or Dark theme (+ colorblind mode).
func color(role: String) -> Color:
	return color_for(role, is_light(), colorblind)


## Returns `#rrggbb` hex string for BBCode `[color=...]` tags in RichTextLabel.
func hex(role: String) -> String:
	return "#" + color(role).to_html(false)


static func color_for(role: String, light_mode: bool, cb_mode: bool = false) -> Color:
	match role:
		ROLE_OVERLAY_HEADING:
			return Color(1.0, 0.88, 0.48)
		ROLE_OVERLAY_SUBHEADING:
			return Color(0.99, 0.92, 0.70)
		ROLE_OVERLAY_PRIMARY:
			return Color(0.94, 0.90, 0.80)
		ROLE_OVERLAY_SECONDARY:
			return Color(0.88, 0.84, 0.74)
		ROLE_OVERLAY_MUTED:
			return Color(0.75, 0.70, 0.58)
		ROLE_OVERLAY_INFO:
			return Color(0.74, 0.96, 1.0)
		ROLE_OVERLAY_BADGE:
			return Color(0.84, 0.90, 0.78)
		ROLE_HEALTH_VALUE:
			return Color(1.0, 1.0, 1.0)
		ROLE_HUD_ON_DARK:
			return Color(0.97, 0.93, 0.80)
		ROLE_HUD_ON_LIGHT:
			return Color(0.05, 0.02, 0.0)
		ROLE_TEXT_PRIMARY:
			return Color(0.06, 0.03, 0.01) if light_mode else Color(0.96, 0.92, 0.84)
		ROLE_TEXT_SECONDARY:
			return Color(0.24, 0.16, 0.08) if light_mode else Color(0.84, 0.80, 0.72)
		ROLE_TEXT_MUTED:
			return Color(0.38, 0.29, 0.18) if light_mode else Color(0.62, 0.59, 0.53)
		ROLE_TEXT_HEADING:
			return Color(0.30, 0.12, 0.02) if light_mode else Color(0.98, 0.86, 0.46)
		ROLE_TEXT_SUBHEADING:
			return Color(0.26, 0.14, 0.04) if light_mode else Color(0.95, 0.88, 0.66)
		ROLE_TEXT_ACCENT:
			return Color(0.52, 0.16, 0.02) if light_mode else Color(1.0, 0.91, 0.56)
		ROLE_TEXT_INFO:
			return Color(0.06, 0.28, 0.58) if light_mode else Color(0.64, 0.88, 1.0)
		ROLE_TEXT_SUCCESS:
			if cb_mode:
				return Color(0.04, 0.35, 0.76) if light_mode else Color(0.32, 0.80, 1.0)
			return Color(0.05, 0.42, 0.12) if light_mode else Color(0.42, 0.95, 0.52)
		ROLE_TEXT_WARNING:
			return Color(0.62, 0.26, 0.02) if light_mode else Color(0.98, 0.80, 0.36)
		ROLE_TEXT_DANGER:
			if cb_mode:
				return Color(0.68, 0.30, 0.0) if light_mode else Color(1.0, 0.68, 0.16)
			return Color(0.64, 0.06, 0.03) if light_mode else Color(1.0, 0.46, 0.38)
		_:
			return Color(0.06, 0.03, 0.01) if light_mode else Color(0.96, 0.92, 0.84)


## Binds a Label to a semantic role and immediately applies the active theme color.
## Re-running `apply_to_tree()` on theme switches updates all bound labels automatically.
func bind_label(lbl: Label, role: String) -> Label:
	if lbl == null:
		return null
	lbl.set_meta("_theme_role", role)
	lbl.add_theme_color_override("font_color", color(role))
	return lbl


## Binds a RichTextLabel's default text color to a semantic role.
func bind_richtext(rtl: RichTextLabel, role: String = ROLE_TEXT_PRIMARY) -> RichTextLabel:
	if rtl == null:
		return null
	rtl.set_meta("_theme_role", role)
	rtl.add_theme_color_override("default_color", color(role))
	return rtl


## Recursively updates every Label and RichTextLabel inside `node` so text contrast always matches
## the active Light/Dark theme — both for explicitly role-bound controls and any legacy overrides.
func apply_to_tree(node: Node) -> void:
	if node == null or node.has_meta("_keep_custom_color"):
		return
	if node is Label:
		var lbl := node as Label
		if lbl.has_meta("_theme_role"):
			lbl.add_theme_color_override("font_color", color(str(lbl.get_meta("_theme_role"))))
		elif lbl.has_theme_color_override("font_color"):
			var c := lbl.get_theme_color("font_color")
			var lum := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
			if is_light() and lum > 0.52:
				if not lbl.has_meta("_orig_dark_col"):
					lbl.set_meta("_orig_dark_col", c)
				lbl.add_theme_color_override("font_color", _remap_light_fallback(c))
			elif is_dark():
				if lbl.has_meta("_orig_dark_col"):
					lbl.add_theme_color_override("font_color", lbl.get_meta("_orig_dark_col"))
				elif lum < 0.38:
					lbl.add_theme_color_override("font_color", color(ROLE_TEXT_PRIMARY))
	elif node is RichTextLabel:
		var rtl := node as RichTextLabel
		if rtl.has_meta("_theme_role"):
			rtl.add_theme_color_override("default_color", color(str(rtl.get_meta("_theme_role"))))
	for ch in node.get_children():
		apply_to_tree(ch)


func _remap_light_fallback(c: Color) -> Color:
	if c.g > c.r * 1.15 and c.g > c.b * 1.15:
		return color(ROLE_TEXT_SUCCESS)
	if c.b > c.r * 1.15 and c.b > c.g * 0.95:
		return color(ROLE_TEXT_INFO)
	if c.r > c.g * 1.35 and c.r > c.b * 1.35:
		return color(ROLE_TEXT_DANGER)
	if absf(c.r - c.g) < 0.08 and absf(c.g - c.b) < 0.08:
		return color(ROLE_TEXT_SECONDARY)
	return color(ROLE_TEXT_HEADING)
