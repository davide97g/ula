extends RefCounted
## Neon Run UI look: near-black glass panels with a skewed lime/cyan edge, wide techno
## titles (Michroma), italic condensed body (Saira), mono numbers (Share Tech Mono).
## Also keeps the constant/func names radio_ui.gd (copied from Ciamioncino) expects.

const BG := Color(0.02, 0.025, 0.04)
const PANEL := Color(0.03, 0.04, 0.06, 0.86)
const PANEL_HI := Color(0.07, 0.09, 0.13, 0.92)
const LIME := Color("#c8ff1a")
const CYAN := Color("#19e3ff")
const MAGENTA := Color("#ff2bb4")
const ORANGE := Color("#ff6a1a")
const WHITE := Color("#f2f4f8")
const DIM := Color("#8a93a6")
const RED := Color("#ff3048")

# radio_ui.gd compatibility (Ciamioncino names -> neon palette)
const CREAM := PANEL_HI
const CREAM_DARK := Color(0.1, 0.13, 0.18, 0.95)
const CREAM_DEEP := Color(0.06, 0.08, 0.11, 1.0)
const BORDER := Color(0.19, 0.89, 1.0, 0.45)
const INK := WHITE
const INK_SOFT := DIM
const TERRACOTTA := LIME
const SAGE := Color("#3cff8a")
const SHADOW := Color(0, 0, 0, 0.6)

const FONT_DIR := "res://assets/fonts/"
static var _fonts := {}
static var _theme: Theme


static func font(family: String, weight := 600, italic := false, width := 100) -> Font:
	var key := "%s:%d:%s:%d" % [family, weight, italic, width]
	if _fonts.has(key):
		return _fonts[key]
	var map := {"Nunito": "Saira", "Fredoka": "Michroma"}
	family = map.get(family, family)
	var file := family
	if family == "Saira" and italic:
		file = "Saira-Italic"
	var path := FONT_DIR + file + ("-Regular" if family in ["Michroma", "RussoOne", "ShareTechMono"] else "") + ".ttf"
	var f: Font = ThemeDB.fallback_font
	if ResourceLoader.exists(path):
		var base: FontFile = load(path)
		var fv := FontVariation.new()
		fv.base_font = base
		if family == "Saira":
			var ts := TextServerManager.get_primary_interface()
			fv.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): width}
		var jp: Font = load(FONT_DIR + "NotoSansJP.ttf")
		fv.fallbacks = [jp]
		f = fv
	_fonts[key] = f
	return f


static func title_font() -> Font:
	return font("Michroma")


static func body_font() -> Font:
	return font("Saira", 600, true, 90)


static func num_font() -> Font:
	return font("ShareTechMono")


static func heavy_font() -> Font:
	return font("Saira", 850, true, 75)


static func box(bg: Color, radius := 0, border := 0, border_col := BORDER, margin := 10.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border)
	s.border_color = border_col
	s.set_content_margin_all(margin)
	s.anti_aliasing = true
	return s


## Skewed panel: hard corners, accent bar on the left edge, slight skew.
static func panel_box(accent := CYAN) -> StyleBoxFlat:
	var s := box(PANEL, 0, 0, accent, 18.0)
	s.border_width_left = 4
	s.border_color = accent
	s.skew = Vector2(-0.12, 0)
	s.shadow_color = Color(0, 0, 0, 0.5)
	s.shadow_size = 12
	s.expand_margin_left = 6
	return s


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = 22
	t.set_stylebox("panel", "Panel", panel_box())
	t.set_stylebox("panel", "PanelContainer", panel_box())
	t.set_type_variation("Card", "PanelContainer")
	t.set_stylebox("panel", "Card", box(Color(1, 1, 1, 0.04), 0, 0, BORDER, 12.0))
	t.set_color("font_color", "Label", WHITE)
	t.set_type_variation("Title", "Label")
	t.set_font("font", "Title", title_font())
	t.set_font_size("font_size", "Title", 34)
	t.set_color("font_color", "Title", WHITE)
	t.set_type_variation("Big", "Label")
	t.set_font("font", "Big", heavy_font())
	t.set_font_size("font_size", "Big", 26)
	t.set_type_variation("Section", "Label")
	t.set_font("font", "Section", title_font())
	t.set_font_size("font_size", "Section", 14)
	t.set_color("font_color", "Section", CYAN)
	t.set_type_variation("Muted", "Label")
	t.set_color("font_color", "Muted", DIM)
	t.set_type_variation("Accent", "Label")
	t.set_color("font_color", "Accent", LIME)
	t.set_font("font", "Accent", heavy_font())
	# Buttons: skewed slabs, lime fill on focus/hover.
	var normal := box(Color(0.05, 0.06, 0.09, 0.9), 0, 0, BORDER, 12.0)
	normal.skew = Vector2(-0.18, 0)
	normal.content_margin_left = 22
	normal.content_margin_right = 22
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = LIME
	var pressed := hover.duplicate() as StyleBoxFlat
	pressed.bg_color = CYAN
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.05, 0.05, 0.06, 0.5)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("focus", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_color("font_color", "Button", WHITE)
	t.set_color("font_hover_color", "Button", BG)
	t.set_color("font_focus_color", "Button", BG)
	t.set_color("font_pressed_color", "Button", BG)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.3))
	t.set_font("font", "Button", heavy_font())
	t.set_font_size("font_size", "Button", 24)
	var sl := box(Color(1, 1, 1, 0.1), 0, 0, BORDER, 0)
	sl.content_margin_top = 3
	sl.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", sl)
	var fill := box(LIME, 0, 0, BORDER, 0)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	_theme = t
	return t


static func no_focus(root: Node) -> void:
	for n in root.find_children("*", "Control", true, false):
		if n is BaseButton or n is Slider:
			(n as Control).focus_mode = Control.FOCUS_NONE


static func label(text: String, variation := "", size := 0) -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	if size > 0:
		l.add_theme_font_size_override("font_size", size)
	return l


static func money(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "." + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + "¥ " + s + out
